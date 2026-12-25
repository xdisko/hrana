import AppKit
import HranaCore

/// The parts of the trackpad a newcomer tries in the introduction.
enum Practice: CaseIterable { case slider, button, shape }

/// Joins the held key, the fingers, the actions and the on-screen indicator.
@MainActor
final class PadController {
    private let store: Store
    private let hud: HUD
    private let runner = ActionRunner()
    private let tap = InputTap()

    private var engine = GestureEngine(geometry: PadGeometry(edges: [], buttonCount: 0, drawEnabled: false))
    private var layout = Layout.standard
    private var shapes: [ShapeSetting] = []
    private var device: UInt64?
    /// The held key took part in a shortcut; wait until it is released.
    private var suspended = false
    private var keyIsDown = false
    /// Set when the key goes down and kept until it goes up.
    private var mode = Mode.normal
    private enum Mode { case normal, teach, practice }
    private var frozenAt: CGPoint?
    /// Moving fingers would wake the screen again, so it goes to sleep only after the key is released.
    private var sleepPending = false
    private var watchdog: Timer?
    private let writer = LevelWriter()

    // The slider being moved.
    private var level: Double?
    private var steps = StepAccumulator(stepSize: 0.1)
    private var scrollRest = 0.0

    /// While set, every drawing goes here and the rest of the pad is off.
    var teach: (([Point]) -> Void)? { didSet { checkMode() } }
    /// While set, the built-in layout is used, and buttons and shapes are only reported here.
    var practice: ((Practice) -> Void)? { didSet { checkMode() } }
    /// Replaced only by the check in DebugCheck.swift.
    var isInFront: () -> Bool = { NSApp.isActive }
    var isRunning: Bool { tap.isRunning }
    var isHolding: Bool { engine.isActive }

    init(store: Store, hud: HUD) {
        self.store = store
        self.hud = hud
        tap.onFlags = { [weak self] in self?.flagsChanged($0) }
        tap.onKeyDown = { [weak self] flags in
            guard let self, flags & self.store.config.holdKey.mask != 0 else { return }
            // Arrows and F keys carry the fn flag even when fn is up.
            guard self.keyIsDown || self.store.config.holdKey != .function else { return }
            self.suspend()
        }
        tap.onPress = { [weak self] in self?.pressed() }
        tap.onInterrupted = { [weak self] in self?.checkKey() }
        tap.onLost = { [weak self] in self?.stop() }
        // Falling asleep or switching users can hide the release of the key.
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.suspended = false; self?.keyIsDown = false; self?.release() }
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkMode() }
        }
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkMode() }
            }
        }
    }

    func start() -> Bool {
        guard tap.start() else { return false }
        Trackpad.shared.onFrame = { [weak self] in self?.frame(device: $0, contacts: $1, time: $2) }
        Trackpad.shared.onRestart = { [weak self] in
            guard let self else { return }
            handle(engine.cancel())
            device = nil
        }
        Trackpad.shared.start()
        return true
    }

    func stop() {
        suspended = false
        keyIsDown = false
        release()
        tap.stop()
        Trackpad.shared.stop()
    }

    // MARK: Key

    func flagsChanged(_ flags: UInt64) {
        let key = store.config.holdKey
        keyIsDown = flags & key.mask != 0
        guard keyIsDown else { suspended = false; release(finishing: true); return }
        guard key.isHeldAlone(flags: flags) else { suspend(); return }
        guard !suspended, !engine.isActive, store.config.enabled || wantedMode != .normal else { return }
        // In the middle of a drag the finger belongs to the Mac.
        guard !CGEventSource.buttonState(.hidSystemState, button: .left),
              !CGEventSource.buttonState(.hidSystemState, button: .right) else { return }

        mode = wantedMode
        layout = mode == .practice ? Config().general : store.config.layout(for: frontApp)
        shapes = mode == .practice ? layout.shapes : store.config.shapes(for: layout)
        engine.geometry = mode == .teach ? PadGeometry(edges: [], buttonCount: 0, drawEnabled: true)
            : layout.geometry(drawEnabled: !shapes.isEmpty)
        engine.fullTravel = 0.8 / store.config.sensitivity
        engine.activate()
        hud.keyDown(layout: layout, geometry: engine.geometry, config: store.config)
        watchKey()
    }

    private var frontApp: String? { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }

    /// Teaching and practice need our window in front; elsewhere the pad works as usual.
    private var wantedMode: Mode {
        if teach != nil, isInFront() { return .teach }
        // The permission is given in System Settings, and people try the pad right after that.
        if practice != nil, isInFront() || frontApp == "com.apple.systempreferences" { return .practice }
        return .normal
    }

    /// What started as practice must not go on as the real thing, or the other way round.
    private func checkMode() {
        if engine.isActive, mode != wantedMode { suspend() }
    }

    /// A release can get lost, for example when a password field takes over the keyboard.
    private func watchKey() {
        guard watchdog == nil else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkKey() }
        }
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
    }

    private func checkKey() {
        guard engine.isActive || suspended else { return }
        let flags = CGEventSource.flagsState(.hidSystemState).rawValue
        if flags & store.config.holdKey.mask == 0 { suspended = false; keyIsDown = false; release(finishing: true) }
    }

    private func suspend() {
        guard !suspended else { return }
        suspended = true
        watchKey()
        release()
    }

    /// `finishing` is for a plain release of the key: what the finger was doing still counts.
    private func release(finishing: Bool = false) {
        // While suspended, keep watching for the release.
        if !suspended { watchdog?.invalidate(); watchdog = nil }
        guard engine.isActive else { sleepPending = false; return }
        let events = engine.deactivate(finishing: finishing, time: ProcessInfo.processInfo.systemUptime)
        expectEcho(events)
        handle(events)
        hud.keyUp()
        if finishing, sleepPending { sleepSoon() }
        sleepPending = false
    }

    // MARK: Fingers

    func frame(device id: UInt64, contacts: [Contact], time: Double) {
        // With two trackpads, the one that started the gesture finishes it.
        if id != device {
            guard !contacts.isEmpty, !engine.holdsPointer else { return }
            device = id
        }
        let wasBusy = engine.holdsPointer
        let events = engine.update(contacts, time: time)
        // Without the key the engine only remembers whether a finger is down.
        guard engine.isActive else { return }
        expectEcho(events)
        handle(events)
        // Lifting the finger after a click brings no event of its own.
        if wasBusy, !engine.holdsPointer, events.isEmpty { hud.finish(after: 0.3) }
        hud.finger(contacts.count == 1 ? contacts[0].position : nil)
    }

    private func expectEcho(_ events: [PadEvent]) {
        if events.contains(where: { if case .buttonPressed = $0 { true } else { false } }) { tap.ignoreEcho() }
    }

    private func pressed() { handle(engine.pressed().events) }

    private func handle(_ events: [PadEvent]) {
        for event in events { handle(event) }
        updatePointer()
    }

    private func handle(_ event: PadEvent) {
        switch event {
        case .sliderBegan(let edge): beginSlider(edge)
        case .sliderMoved(let edge, let delta): moveSlider(edge, by: delta)
        case .sliderEnded(let edge):
            hud.finish(after: 0.6)
            if mode == .practice, edge == .right { practice?(.slider) }
        case .buttonHover(let index):
            if index != nil { tick() }
            hud.show(.buttons(layout.buttons.map(\.action), hover: index))
        case .buttonPressed(let index):
            guard layout.buttons.indices.contains(index) else { return }
            tick(strong: true)
            hud.show(.buttons(layout.buttons.map(\.action), hover: index))
            hud.finish(after: 0.5)
            if mode == .practice { practice?(.button) } else { perform(layout.buttons[index].action) }
        case .strokeMoved(let path): hud.show(.stroke(path))
        case .strokeEnded(let path): finishStroke(path)
        case .cancelled: hud.finish(after: 0)
        }
    }

    private func finishStroke(_ path: [Point]) {
        if mode == .teach {
            tick(strong: true)
            hud.finish(after: 0.2)
            teach?(path)
            return
        }
        guard let match = ShapeRecognizer.match(path, in: shapes.map { ($0.id, $0.drawings) }),
              let shape = shapes.first(where: { $0.id == match.id }) else {
            hud.show(.noMatch(path))
            hud.finish(after: 0.6)
            return
        }
        tick(strong: true)
        hud.show(.recognized(path, name: shape.title, action: shape.action))
        hud.finish(after: 0.8)
        if mode == .practice {
            if shape.id == shapes.first?.id { practice?(.shape) }
        } else { perform(shape.action) }
    }

    /// Lets go of the pointer first; some actions take a moment to start.
    private func perform(_ action: Action) {
        if action.kind == .sleepDisplay {
            if engine.isActive { sleepPending = true } else { sleepSoon() }
            return
        }
        DispatchQueue.main.async { [runner] in runner.run(action) }
    }
    private func sleepSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [runner] in runner.run(Action(.sleepDisplay)) }
    }

    // MARK: Sliders

    private func currentLevel(_ kind: SliderKind) -> Double? {
        switch kind {
        case .volume: Volume.muted == true ? 0 : Volume.level
        case .brightness: Brightness.level
        case .keyboardLight: KeyboardLight.level
        default: nil
        }
    }

    private func beginSlider(_ edge: Edge) {
        let kind = layout[edge].kind
        level = currentLevel(kind)
        scrollRest = 0
        // Devices without a readable level get the same steps as the keyboard's own keys.
        steps = StepAccumulator(stepSize: kind.stepSize ?? 1.0 / 16)
        tick()
        hud.show(.slider(kind, level: level, step: 0))
    }

    private func moveSlider(_ edge: Edge, by delta: Double) {
        let setting = layout[edge]
        if let old = level {
            let new = min(1, max(0, old + delta))
            level = new
            guard new != old else { return }
            switch setting.kind {
            case .volume: writer.write(new) { Volume.level = $0 }
            case .brightness: writer.write(new) { Brightness.level = $0 }
            default: writer.write(new) { KeyboardLight.level = $0 }
            }
            if new == 0 || new == 1 { tick(strong: true) } else if Int(new * 20) != Int(old * 20) { tick() }
            hud.show(.slider(setting.kind, level: new, step: 0))
            return
        }
        if setting.kind == .scroll {
            scrollRest += delta * 1800
            let pixels = Int32(scrollRest)
            scrollRest -= Double(pixels)
            Keyboard.scroll(pixels: pixels, horizontal: edge == .bottom)
            hud.show(.slider(.scroll, level: nil, step: delta > 0 ? 1 : -1))
            return
        }
        let count = steps.add(delta)
        guard count != 0 else { return }
        for _ in 0..<min(abs(count), 5) { step(setting, forward: count > 0) }
        tick()
        hud.show(.slider(setting.kind, level: nil, step: count.signum()))
    }

    private func step(_ setting: SliderSetting, forward: Bool) {
        switch setting.kind {
        case .volume: runner.run(Action(forward ? .volumeUp : .volumeDown))
        case .brightness: runner.run(Action(forward ? .brightnessUp : .brightnessDown))
        case .keyboardLight: Keyboard.media(forward ? NX_KEYTYPE_ILLUMINATION_UP : NX_KEYTYPE_ILLUMINATION_DOWN)
        case .seek: Keyboard.seek(forward: forward)
        case .zoom: Keyboard.zoom(in: forward)
        case .tabs: runner.run(Action(forward ? .nextTab : .previousTab))
        case .desktops: runner.run(Action(forward ? .desktopRight : .desktopLeft))
        case .undoRedo: runner.run(Action(forward ? .redo : .undo))
        case .custom: runner.run(forward ? setting.up : setting.down)
        case .none, .scroll: break
        }
    }

    // MARK: Pointer and feel

    private func updatePointer() {
        tap.update(ownsInput: engine.ownsInput, holdsPointer: engine.holdsPointer, keyMask: store.config.holdKey.mask)
        guard engine.holdsPointer else {
            if frozenAt != nil {
                frozenAt = nil
                CGAssociateMouseAndMouseCursorPosition(1)
            }
            return
        }
        let now = CGEvent(source: nil)?.location ?? .zero
        guard let frozenAt else {
            frozenAt = now
            CGAssociateMouseAndMouseCursorPosition(0)
            return
        }
        // If the system moved it anyway, put it back.
        if hypot(now.x - frozenAt.x, now.y - frozenAt.y) > 1 { CGWarpMouseCursorPosition(frozenAt) }
    }

    private func tick(strong: Bool = false) {
        if store.config.haptics { Trackpad.shared.tick(device, strong: strong) }
    }
}
