import HranaCore

extension ActionCategory {
    var title: String {
        switch self {
        case .media: String(localized: "Media")
        case .screen: String(localized: "Display & capture")
        case .mac: String(localized: "System")
        case .windows: String(localized: "Windows & desktops")
        case .editing: String(localized: "Edit")
        case .tabs: String(localized: "Tabs")
        case .open: String(localized: "Open")
        case .other: String(localized: "Custom")
        }
    }
}

extension ActionKind {
    private var info: (title: String, symbol: String) {
        switch self {
        case .none: (String(localized: "Nothing"), "circle.slash")
        case .playPause: (String(localized: "Play / Pause"), "playpause.fill")
        case .nextTrack: (String(localized: "Next track"), "forward.fill")
        case .previousTrack: (String(localized: "Previous track"), "backward.fill")
        case .volumeUp: (String(localized: "Volume up"), "speaker.plus.fill")
        case .volumeDown: (String(localized: "Volume down"), "speaker.minus.fill")
        case .mute: (String(localized: "Mute"), "speaker.slash.fill")
        case .brightnessUp: (String(localized: "Brightness up"), "sun.max.fill")
        case .brightnessDown: (String(localized: "Brightness down"), "sun.min.fill")
        case .sleepDisplay: (String(localized: "Sleep display"), "moon.fill")
        case .lockScreen: (String(localized: "Lock screen"), "lock.fill")
        case .screenshotArea: (String(localized: "Capture area"), "camera.viewfinder")
        case .screenshotPanel: (String(localized: "Screenshot toolbar"), "camera.on.rectangle")
        case .missionControl: ("Mission Control", "rectangle.3.group")
        case .appWindows: (String(localized: "App windows"), "macwindow.on.rectangle")
        case .showDesktop: (String(localized: "Show desktop"), "menubar.dock.rectangle")
        case .spotlight: (String(localized: "Search (⌘Space)"), "magnifyingglass")
        case .desktopLeft: (String(localized: "Desktop to the left"), "arrow.left.to.line")
        case .desktopRight: (String(localized: "Desktop to the right"), "arrow.right.to.line")
        case .copy: (String(localized: "Copy"), "doc.on.doc")
        case .paste: (String(localized: "Paste"), "doc.on.clipboard")
        case .cut: (String(localized: "Cut"), "scissors")
        case .undo: (String(localized: "Undo"), "arrow.uturn.backward")
        case .redo: (String(localized: "Redo"), "arrow.uturn.forward")
        case .selectAll: (String(localized: "Select All"), "selection.pin.in.out")
        case .find: (String(localized: "Find"), "text.magnifyingglass")
        case .save: (String(localized: "Save"), "square.and.arrow.down")
        case .newTab: (String(localized: "New tab"), "plus.square")
        case .closeTab: (String(localized: "Close tab"), "xmark.square")
        case .reopenTab: (String(localized: "Reopen tab"), "clock.arrow.circlepath")
        case .nextTab: (String(localized: "Next tab"), "chevron.right.square")
        case .previousTab: (String(localized: "Previous tab"), "chevron.left.square")
        case .back: (String(localized: "Back"), "chevron.left")
        case .forward: (String(localized: "Forward"), "chevron.right")
        case .reload: (String(localized: "Reload"), "arrow.clockwise")
        case .newWindow: (String(localized: "New window"), "macwindow.badge.plus")
        case .minimize: (String(localized: "Minimize"), "minus.rectangle")
        case .fullScreen: (String(localized: "Full screen"), "arrow.up.left.and.arrow.down.right")
        case .lastApp: (String(localized: "Last app"), "arrow.left.arrow.right.square")
        case .open: (String(localized: "App, file or link"), "arrow.up.forward.app")
        case .shortcut: (String(localized: "Run a Shortcut"), "square.2.layers.3d.fill")
        case .keystroke: (String(localized: "Keyboard shortcut"), "keyboard")
        case .text: (String(localized: "Type text"), "character.cursor.ibeam")
        }
    }
    var title: String { info.title }
    var symbol: String { info.symbol }
}

extension Action {
    /// Short enough for a button on the pad.
    var label: String {
        switch kind {
        case .keystroke: return key?.label ?? kind.title
        case .shortcut: return value.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Shortcut")
        case .text: return value.flatMap { $0.isEmpty ? nil : String(localized: "“\(String($0.prefix(12)))”") } ?? kind.title
        case .open:
            guard let value, !value.isEmpty else { return String(localized: "Open") }
            guard value.hasPrefix("/") || value.hasPrefix("~") else {
                return value.replacingOccurrences(of: "https://", with: "")
            }
            let name = value.split(separator: "/").last.map(String.init) ?? value
            return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
        default: return kind.title
        }
    }
    var symbol: String { kind.symbol }
}

extension SliderKind {
    var title: String {
        switch self {
        case .none: String(localized: "Off")
        case .volume: String(localized: "Volume")
        case .brightness: String(localized: "Brightness")
        case .keyboardLight: String(localized: "Keyboard backlight")
        case .seek: String(localized: "Seek in a video")
        case .scroll: String(localized: "Scroll")
        case .zoom: String(localized: "Zoom")
        case .tabs: String(localized: "Switch tabs")
        case .desktops: String(localized: "Switch desktops")
        case .undoRedo: String(localized: "Undo and redo")
        case .custom: String(localized: "Two actions of your own")
        }
    }
    var symbol: String {
        switch self {
        case .none: "circle.slash"
        case .volume: "speaker.wave.2.fill"
        case .brightness: "sun.max.fill"
        case .keyboardLight: "light.max"
        case .seek: "goforward"
        case .scroll: "arrow.up.and.down"
        case .zoom: "plus.magnifyingglass"
        case .tabs: "square.on.square"
        case .desktops: "rectangle.split.3x1"
        case .undoRedo: "arrow.uturn.backward"
        case .custom: "slider.horizontal.3"
        }
    }
}

extension Edge {
    var title: String {
        switch self { case .left: String(localized: "Left edge"); case .right: String(localized: "Right edge"); case .bottom: String(localized: "Bottom edge") }
    }
}

extension HoldKey {
    var title: String {
        switch self {
        case .rightCommand: String(localized: "Right ⌘")
        case .leftCommand: String(localized: "Left ⌘")
        case .rightOption: String(localized: "Right ⌥")
        case .leftOption: String(localized: "Left ⌥")
        case .rightControl: String(localized: "Right ⌃")
        case .leftControl: String(localized: "Left ⌃")
        case .rightShift: String(localized: "Right ⇧")
        case .function: "fn 🌐"
        }
    }
    var inSentence: String { title.prefix(1).lowercased() + title.dropFirst() }
}

// SwiftUI has types with the same names; in this app these always mean ours.
typealias Edge = HranaCore.Edge
typealias Layout = HranaCore.Layout

extension HranaCore.Layout {
    /// The layout for all apps has a fixed name; the others are named after their app.
    var title: String { bundleID == nil ? String(localized: "Everywhere") : name }
}
extension Template {
    var title: String { String(localized: String.LocalizationValue(layout.name)) }
}
extension ShapeSetting {
    private static let builtIn = Set(Config().general.shapes.map(\.name))
    /// The built-in names are translated when shown, a name the person chose stays as it is.
    var title: String {
        get { !renamed && Self.builtIn.contains(name) ? String(localized: String.LocalizationValue(name)) : name }
        set {
            guard newValue != title else { return }
            name = String(newValue.prefix(60)); renamed = true
        }
    }
}
