import AppKit
import HranaCore

/// Watches the held key and keeps clicks, scrolling and pointer movement from the Mac while the pad uses them.
///
/// Every click and key of the whole Mac passes through here, so it runs on its own thread: a busy settings
/// window or a slow audio device must not hold them up. Decisions use a small copy of the pad's state;
/// everything else is handed to the main thread, in order.
final class InputTap: @unchecked Sendable {
    // Set once before `start`, called on the main thread.
    @MainActor var onFlags: ((UInt64) -> Void)?
    /// A normal key went down, so the held key is part of a shortcut.
    @MainActor var onKeyDown: ((UInt64) -> Void)?
    /// The trackpad was pressed.
    @MainActor var onPress: (() -> Void)?
    /// The system switched the tap off for a moment, so a key release may have been missed.
    @MainActor var onInterrupted: (() -> Void)?
    /// The permission is gone or the system keeps switching the tap off.
    @MainActor var onLost: (() -> Void)?

    private struct State {
        /// Clicks and scrolling belong to the pad.
        var ownsInput = false
        /// The pointer must stay where it is.
        var holdsPointer = false
        /// One click before this time is the echo of a tap on a button.
        var echoUntil = 0.0
        var keyMask: UInt64 = 0
    }
    private let lock = NSLock()
    private var state = State()

    private var tap: CFMachPort?
    // Used on the tap's thread only.
    private var swallowedButtons: Set<Int> = []
    private var interruptions: [Double] = []

    /// One thread for the life of the app; the empty port keeps its run loop alive between taps.
    private static let runLoop: CFRunLoop = {
        let ready = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var loop: CFRunLoop!
        let thread = Thread {
            RunLoop.current.add(Port(), forMode: .common)
            loop = CFRunLoopGetCurrent()
            ready.signal()
            while true { CFRunLoopRun() }
        }
        thread.name = "Hrana input"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return loop
    }()

    @MainActor var isRunning: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    @MainActor func start() -> Bool {
        if isRunning { return true }
        stop()
        let types: [CGEventType] = [.flagsChanged, .keyDown, .mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged,
                                    .rightMouseDown, .rightMouseUp, .rightMouseDragged, .scrollWheel]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let callback: CGEventTapCallBack = { _, type, event, info in
            guard let info else { return Unmanaged.passUnretained(event) }
            let keep = Unmanaged<InputTap>.fromOpaque(info).takeUnretainedValue().handle(type, event)
            return keep ? nil : Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        lock.withLock { tap = port }
        CFRunLoopAddSource(Self.runLoop, CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    @MainActor func stop() {
        guard let port = tap else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        CFMachPortInvalidate(port) // Also takes it off the run loop.
        lock.withLock { tap = nil; state.ownsInput = false; state.holdsPointer = false }
    }

    /// Tells the tap what belongs to the pad from now on.
    @MainActor func update(ownsInput: Bool, holdsPointer: Bool, keyMask: UInt64) {
        lock.withLock {
            state.ownsInput = ownsInput
            state.holdsPointer = holdsPointer
            state.keyMask = keyMask
        }
    }
    /// With tap to click, the click arrives just after the finger is lifted from a button.
    @MainActor func ignoreEcho() {
        let until = ProcessInfo.processInfo.systemUptime + 0.3
        lock.withLock { state.echoUntil = until }
    }

    // MARK: On the tap's thread

    /// Returns true to keep the event from the rest of the system.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            interrupted()
            return false
        }
        if event.getIntegerValueField(.eventSourceUserData) == Keyboard.mark { return false }

        switch type {
        case .flagsChanged:
            let flags = event.flags.rawValue
            // Give everything back at once when the key goes up, even if the main thread is busy.
            lock.withLock { if flags & state.keyMask == 0 { state.ownsInput = false; state.holdsPointer = false } }
            onMain { $0.onFlags?(flags) }
            return false
        case .keyDown:
            let flags = event.flags.rawValue
            onMain { $0.onKeyDown?(flags) }
            return false
        case .mouseMoved:
            return lock.withLock { state.holdsPointer }
        case .scrollWheel:
            // Let the end of an earlier scroll through, or its app would wait for it.
            let ended = event.getIntegerValueField(.scrollWheelEventScrollPhase) & (4 | 8) != 0
                || event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 3
            return !ended && lock.withLock { state.ownsInput }
        case .leftMouseDown, .rightMouseDown:
            let now = ProcessInfo.processInfo.systemUptime
            let (keep, echo) = lock.withLock {
                let echo = type == .leftMouseDown && now < state.echoUntil
                if echo { state.echoUntil = 0 }
                return (state.ownsInput || echo, echo)
            }
            if !echo { onMain { $0.onPress?() } }
            if keep { swallowedButtons.insert(button(type)) }
            return keep
        case .leftMouseUp, .rightMouseUp:
            return swallowedButtons.remove(button(type)) != nil
        case .leftMouseDragged, .rightMouseDragged:
            return swallowedButtons.contains(button(type))
        default:
            return false
        }
    }

    private func interrupted() {
        swallowedButtons = []
        let now = ProcessInfo.processInfo.systemUptime
        interruptions = interruptions.filter { now - $0 < 10 } + [now]
        // Turning it back on without the permission could freeze the input of the whole Mac.
        if AXIsProcessTrusted(), interruptions.count < 3 {
            if let tap = lock.withLock({ tap }) { CGEvent.tapEnable(tap: tap, enable: true) }
            onMain { $0.onInterrupted?() }
        } else {
            interruptions = []
            onMain { $0.onLost?() }
        }
    }

    private func onMain(_ work: @escaping @MainActor (InputTap) -> Void) {
        DispatchQueue.main.async { MainActor.assumeIsolated { work(self) } }
    }
    private func button(_ type: CGEventType) -> Int {
        switch type { case .rightMouseDown, .rightMouseUp, .rightMouseDragged: 1; default: 0 }
    }
}
