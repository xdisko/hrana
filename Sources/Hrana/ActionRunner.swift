import AppKit
import Carbon.HIToolbox
import HranaCore

@MainActor
final class ActionRunner {
    /// Apps in the order they were last in front, newest first.
    private var recentApps: [NSRunningApplication] = []
    private var observer: NSObjectProtocol?

    init() {
        if let front = NSWorkspace.shared.frontmostApplication { recentApps = [front] }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                self.recentApps.removeAll { $0 == app || $0.isTerminated }
                self.recentApps.insert(app, at: 0)
            }
        }
    }

    func run(_ action: Action) {
        let command = CGEventFlags.maskCommand
        let commandShift: CGEventFlags = [.maskCommand, .maskShift]
        switch action.kind {
        case .none: break
        case .playPause: Keyboard.media(NX_KEYTYPE_PLAY)
        case .nextTrack: Keyboard.media(NX_KEYTYPE_NEXT)
        case .previousTrack: Keyboard.media(NX_KEYTYPE_PREVIOUS)
        case .volumeUp: Keyboard.media(NX_KEYTYPE_SOUND_UP)
        case .volumeDown: Keyboard.media(NX_KEYTYPE_SOUND_DOWN)
        case .mute: Keyboard.media(NX_KEYTYPE_MUTE)
        case .brightnessUp: Keyboard.media(NX_KEYTYPE_BRIGHTNESS_UP)
        case .brightnessDown: Keyboard.media(NX_KEYTYPE_BRIGHTNESS_DOWN)
        case .sleepDisplay: launch("/usr/bin/pmset", ["displaysleepnow"])
        case .lockScreen: Keyboard.press(character: "q", [.maskControl, .maskCommand])
        // System shortcuts go by key position, not by letter.
        case .screenshotArea: Keyboard.press(UInt16(kVK_ANSI_4), commandShift)
        case .screenshotPanel: open("/System/Applications/Utilities/Screenshot.app")
        case .missionControl: Dock.missionControl()
        case .appWindows: Dock.appWindows()
        case .showDesktop: Dock.showDesktop()
        case .spotlight: Keyboard.press(UInt16(kVK_Space), command)
        case .desktopLeft: Keyboard.press(UInt16(kVK_LeftArrow), .maskControl)
        case .desktopRight: Keyboard.press(UInt16(kVK_RightArrow), .maskControl)
        case .copy: Keyboard.press(character: "c", command)
        case .paste: Keyboard.press(character: "v", command)
        case .cut: Keyboard.press(character: "x", command)
        case .undo: Keyboard.press(character: "z", command)
        case .redo: Keyboard.press(character: "z", commandShift)
        case .selectAll: Keyboard.press(character: "a", command)
        case .find: Keyboard.press(character: "f", command)
        case .save: Keyboard.press(character: "s", command)
        case .newTab: Keyboard.press(character: "t", command)
        case .closeTab: Keyboard.press(character: "w", command)
        case .reopenTab: Keyboard.press(character: "t", commandShift)
        case .nextTab: switchTab(forward: true)
        case .previousTab: switchTab(forward: false)
        case .back: if !Keyboard.press(character: "[", command) { Keyboard.press(UInt16(kVK_LeftArrow), command) }
        case .forward: if !Keyboard.press(character: "]", command) { Keyboard.press(UInt16(kVK_RightArrow), command) }
        case .reload: Keyboard.press(character: "r", command)
        case .newWindow: Keyboard.press(character: "n", command)
        case .minimize: Keyboard.press(character: "m", command)
        case .fullScreen: Keyboard.press(character: "f", [.maskControl, .maskCommand])
        case .lastApp: activatePreviousApp()
        case .open: open(action.value)
        case .shortcut:
            if let name = action.value, !name.isEmpty { launch("/usr/bin/shortcuts", ["run", name]) }
        case .keystroke:
            if let key = action.key { Keyboard.press(key.keyCode, CGEventFlags(rawValue: key.flags)) }
        case .text:
            if let text = action.value { Keyboard.type(text) }
        }
    }

    /// ⌃Tab goes to the neighbouring tab in most apps, but some jump to the last used one instead.
    private func switchTab(forward: Bool) {
        switch NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "" {
        case "app.zen-browser.zen", "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly":
            Keyboard.press(UInt16(forward ? kVK_PageDown : kVK_PageUp), .maskControl)
        case "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.todesktop.230313mzl4w4u92":
            Keyboard.press(UInt16(forward ? kVK_RightArrow : kVK_LeftArrow), [.maskCommand, .maskAlternate])
        default:
            Keyboard.pressHoldingControl(UInt16(kVK_Tab), forward ? .maskControl : [.maskControl, .maskShift])
        }
    }

    private func activatePreviousApp() {
        let front = NSWorkspace.shared.frontmostApplication
        let previous = recentApps.first { $0 != front && !$0.isTerminated && $0.activationPolicy == .regular }
        guard let url = previous?.bundleURL else { return }
        // Going through NSWorkspace works even though we are not the front app.
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private func open(_ value: String?) {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return }
        if value.hasPrefix("/") || value.hasPrefix("~") {
            NSWorkspace.shared.open(URL(fileURLWithPath: (value as NSString).expandingTildeInPath), configuration: NSWorkspace.OpenConfiguration())
        } else if let url = URL(string: value.contains(":") ? value : "https://" + value) {
            NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    private func launch(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { NSLog("Hrana: could not run %@: %@", path, error.localizedDescription) }
    }
}
