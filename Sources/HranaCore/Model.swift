import Foundation

public struct KeyCombo: Codable, Hashable, Sendable {
    public var keyCode: UInt16
    /// CGEventFlags raw value, limited to ⌃⌥⇧⌘.
    public var flags: UInt64
    /// What to show, e.g. "⇧⌘T", as recorded on the user's keyboard.
    public var label: String
    public init(keyCode: UInt16, flags: UInt64, label: String) {
        self.keyCode = keyCode; self.flags = flags & Self.modifiers; self.label = label
    }
    /// ⇧, ⌃, ⌥ and ⌘. A file could contain others.
    private static let modifiers: UInt64 = 0x1E0000

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(keyCode: try c.decode(UInt16.self, forKey: .keyCode), flags: try c.decode(UInt64.self, forKey: .flags),
                  label: try c.decode(String.self, forKey: .label))
    }
}

extension String {
    /// For text from a stranger: whatever breaks a line, reverses the text, covers its surroundings or cannot be seen
    /// is written out, so nothing can hide in it.
    public var visible: String {
        var out = "", spaces = 0, marks = 0
        func endSpaces() {
            out += spaces > 3 ? "‹\(spaces)×␣›" : String(repeating: " ", count: spaces)
            spaces = 0
        }
        for scalar in unicodeScalars {
            if scalar == " " { spaces += 1; marks = 0; continue }
            endSpaces()
            let category = scalar.properties.generalCategory
            marks = category == .nonspacingMark ? marks + 1 : 0
            switch scalar {
            case "\n", "\r": out += "⏎"
            case "\t": out += "⇥"
            default:
                let hidden = switch category {
                case .control, .format, .lineSeparator, .paragraphSeparator, .spaceSeparator, .privateUse, .unassigned, .enclosingMark: true
                default: scalar.properties.isDefaultIgnorableCodePoint || scalar == "\u{2800}" || marks > 2
                }
                if hidden { out += "‹" + String(scalar.value, radix: 16, uppercase: true) + "›" } else { out.unicodeScalars.append(scalar) }
            }
        }
        endSpaces()
        return out
    }
    /// A name from a file, on one line.
    var asName: String { String(split(whereSeparator: \.isNewline).joined(separator: " ").prefix(60)) }
}

public enum ActionCategory: String, CaseIterable, Sendable {
    case windows, tabs, media, editing, screen, mac, open, other
}

public enum ActionKind: String, Codable, CaseIterable, Sendable {
    case none
    case playPause, nextTrack, previousTrack, volumeUp, volumeDown, mute
    case brightnessUp, brightnessDown, sleepDisplay, lockScreen, screenshotArea, screenshotPanel
    case missionControl, appWindows, showDesktop, spotlight, desktopLeft, desktopRight
    case copy, paste, cut, undo, redo, selectAll, find, save
    case newTab, closeTab, reopenTab, nextTab, previousTab, back, forward, reload
    case newWindow, minimize, fullScreen, lastApp
    case open, shortcut
    case keystroke, text

    public var category: ActionCategory? {
        switch self {
        case .none: nil
        case .playPause, .nextTrack, .previousTrack, .volumeUp, .volumeDown, .mute: .media
        case .brightnessUp, .brightnessDown, .screenshotArea, .screenshotPanel: .screen
        case .missionControl, .appWindows, .showDesktop, .desktopLeft, .desktopRight,
             .newWindow, .minimize, .fullScreen, .lastApp: .windows
        case .spotlight, .sleepDisplay, .lockScreen: .mac
        case .copy, .paste, .cut, .undo, .redo, .selectAll, .find, .save: .editing
        case .newTab, .closeTab, .reopenTab, .nextTab, .previousTab, .back, .forward, .reload: .tabs
        case .open, .shortcut: .open
        case .keystroke, .text: .other
        }
    }
}

public struct Action: Codable, Hashable, Sendable {
    public var kind: ActionKind
    /// A path or link for `open`, a name for `shortcut`, the words for `text`.
    public var value: String?
    public var key: KeyCombo?
    public init(_ kind: ActionKind, value: String? = nil, key: KeyCombo? = nil) {
        self.kind = kind; self.value = value; self.key = key
    }
    public static let none = Action(.none)

    /// Only what this kind of action really uses. The label of a shortcut is made again, because a file can claim anything.
    func cleaned(label: (KeyCombo) -> String) -> Action {
        switch kind {
        case .keystroke: Action(kind, key: key.map { KeyCombo(keyCode: $0.keyCode, flags: $0.flags, label: label($0)) })
        case .open, .shortcut, .text: Action(kind, value: value)
        default: Action(kind)
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try Lenient(decoder, CodingKeys.self)
        kind = c.value(.kind, .none)
        value = c.optional(.value)
        key = c.optional(.key)
    }
}

public enum SliderKind: String, Codable, CaseIterable, Sendable {
    case none, volume, brightness, keyboardLight, seek, scroll, zoom, tabs, desktops, undoRedo, custom
    /// Smooth sliders have a level; the rest move in steps.
    public var stepSize: Double? {
        switch self {
        case .none, .volume, .brightness, .keyboardLight, .scroll: nil
        case .seek: 0.06
        case .zoom, .undoRedo, .custom: 0.10
        case .tabs: 0.12
        case .desktops: 0.25
        }
    }
}

public struct SliderSetting: Codable, Hashable, Sendable {
    public var kind: SliderKind
    /// Only for `custom`: what one step up (or right) and one step down (or left) do.
    public var up: Action
    public var down: Action
    public init(_ kind: SliderKind, up: Action = .none, down: Action = .none) {
        self.kind = kind; self.up = up; self.down = down
    }
    public init(from decoder: Decoder) throws {
        let c = try Lenient(decoder, CodingKeys.self)
        kind = c.value(.kind, .none)
        up = c.value(.up, .none)
        down = c.value(.down, .none)
    }
}

public struct PadButton: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var action: Action
    public init(_ action: Action) { self.action = action }
    public init(from decoder: Decoder) throws {
        let c = try Lenient(decoder, CodingKeys.self)
        id = c.value(.id, UUID())
        action = c.value(.action, .none)
    }
}

public struct ShapeSetting: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var name: String
    /// The person chose the name; built-in names are translated when shown.
    public var renamed = false
    public var samples: [[Point]]
    public var action: Action
    /// What a new drawing is compared with.
    public var drawings: [[Point]] { SampleShapes.variants(of: samples) }
    public init(name: String, samples: [[Point]], action: Action) {
        self.name = name; self.samples = samples; self.action = action
    }
    public init(from decoder: Decoder) throws {
        let c = try Lenient(decoder, CodingKeys.self)
        id = c.value(.id, UUID())
        name = String(c.value(.name, "Shape").prefix(60))
        renamed = c.value(.renamed, false)
        // A shape is nothing without its drawings. The limits keep a foreign file from slowing recognition down.
        samples = try c.container.decode([[Point]].self, forKey: .samples).prefix(10).map { Array($0.prefix(2000)) }
        action = c.value(.action, .none)
    }
}

public struct Layout: Codable, Hashable, Identifiable, Sendable {
    public static let maxButtons = 8

    public var id = UUID()
    public var name: String
    /// Nil for the layout used everywhere else.
    public var bundleID: String?
    public var left: SliderSetting
    public var right: SliderSetting
    public var bottom: SliderSetting
    public var buttons: [PadButton]
    public var shapes: [ShapeSetting]
    /// Shapes of the general layout keep working in this app.
    public var inheritsShapes = true

    public init(name: String, bundleID: String? = nil, left: SliderKind, right: SliderKind, bottom: SliderKind = .none,
                buttons: [ActionKind], shapes: [ShapeSetting] = []) {
        self.name = name; self.bundleID = bundleID
        self.left = SliderSetting(left); self.right = SliderSetting(right); self.bottom = SliderSetting(bottom)
        self.buttons = buttons.map { PadButton(Action($0)) }
        self.shapes = shapes
    }

    public init(from decoder: Decoder) throws {
        let c = try Lenient(decoder, CodingKeys.self)
        id = c.value(.id, UUID())
        name = String(try c.container.decode(String.self, forKey: .name).prefix(60))
        bundleID = c.optional(.bundleID)
        left = c.value(.left, SliderSetting(.none))
        right = c.value(.right, SliderSetting(.none))
        bottom = c.value(.bottom, SliderSetting(.none))
        buttons = Array(c.list(.buttons).prefix(Self.maxButtons))
        shapes = Array(c.list(.shapes).prefix(100))
        inheritsShapes = c.value(.inheritsShapes, true)
    }

    /// Everything in the layout that opens, types or presses something chosen by its author.
    public var customActions: [Action] {
        let all = buttons.map(\.action) + shapes.map(\.action) + Edge.allCases.filter { self[$0].kind == .custom }.flatMap { [self[$0].up, self[$0].down] }
        return all.filter { [.open, .shortcut, .keystroke, .text].contains($0.kind) }
    }

    public subscript(edge: Edge) -> SliderSetting {
        get { switch edge { case .left: left; case .right: right; case .bottom: bottom } }
        set { switch edge { case .left: left = newValue; case .right: right = newValue; case .bottom: bottom = newValue } }
    }

    public func geometry(drawEnabled: Bool) -> PadGeometry {
        PadGeometry(edges: Set(Edge.allCases.filter { self[$0].kind != .none }),
                    buttonCount: min(buttons.count, Self.maxButtons), drawEnabled: drawEnabled)
    }

    public static let standard = Layout(
        name: "Everywhere", left: .brightness, right: .volume, buttons: [.previousTrack, .playPause, .nextTrack],
        shapes: [
            ShapeSetting(name: "Circle", samples: [SampleShapes.circle], action: Action(.missionControl)),
            ShapeSetting(name: "Tick", samples: [SampleShapes.tick], action: Action(.spotlight)),
            ShapeSetting(name: "Z", samples: [SampleShapes.zed], action: Action(.undo)),
        ])

    /// A copy with fresh identifiers, for templates and imported files.
    public func copy(name: String, bundleID: String?) -> Layout {
        var c = self
        c.id = UUID(); c.name = name; c.bundleID = bundleID
        c.buttons = buttons.prefix(Self.maxButtons).map { PadButton($0.action) }
        for i in c.shapes.indices { c.shapes[i].id = UUID() }
        return c
    }

    /// A layout from a file, without anything that would not be seen in the list of its actions.
    func cleaned(label: (KeyCombo) -> String) -> Layout {
        var c = copy(name: name.asName, bundleID: bundleID)
        for i in c.buttons.indices { c.buttons[i].action = c.buttons[i].action.cleaned(label: label) }
        for i in c.shapes.indices {
            c.shapes[i].name = c.shapes[i].name.asName
            c.shapes[i].action = c.shapes[i].action.cleaned(label: label)
        }
        for edge in Edge.allCases {
            let own = c[edge].kind == .custom
            c[edge].up = own ? c[edge].up.cleaned(label: label) : .none
            c[edge].down = own ? c[edge].down.cleaned(label: label) : .none
        }
        return c
    }
}

public enum HoldKey: String, Codable, CaseIterable, Sendable {
    case rightCommand, leftCommand, rightOption, leftOption, rightControl, leftControl, rightShift, function

    /// Device-dependent modifier bit in CGEventFlags.
    public var mask: UInt64 {
        switch self {
        case .leftControl: 0x1
        case .leftCommand: 0x8
        case .rightCommand: 0x10
        case .rightShift: 0x4
        case .leftOption: 0x20
        case .rightOption: 0x40
        case .rightControl: 0x2000
        case .function: 0x800000
        }
    }
    static let allMasks: UInt64 = 0x1 | 0x2 | 0x4 | 0x8 | 0x10 | 0x20 | 0x40 | 0x2000 | 0x800000

    /// Held, and nothing else with it: ⇧⌘ or ⌥⌘ is a shortcut in the making.
    public func isHeldAlone(flags: UInt64) -> Bool { flags & Self.allMasks == mask }
}

public enum HUDStyle: String, Codable, CaseIterable, Sendable { case small, pad, off }
public enum HUDPlace: String, Codable, CaseIterable, Sendable { case bottom, pointer }

public struct Config: Codable, Equatable, Sendable {
    public var enabled = true
    public var holdKey = HoldKey.rightCommand
    public var hudStyle = HUDStyle.pad
    public var hudPlace = HUDPlace.bottom
    public var haptics = true
    /// 1 = most of the pad's height for the whole range; 2 = half of that.
    public var sensitivity = 1.0
    public var general = Layout.standard
    public var apps: [Layout] = []

    public init() {}

    public init(from decoder: Decoder) throws {
        // Settings added in later versions fall back to their defaults.
        let c = try Lenient(decoder, CodingKeys.self)
        let d = Config()
        enabled = c.value(.enabled, d.enabled)
        holdKey = c.value(.holdKey, d.holdKey)
        hudStyle = c.value(.hudStyle, d.hudStyle)
        hudPlace = c.value(.hudPlace, d.hudPlace)
        haptics = c.value(.haptics, d.haptics)
        sensitivity = min(3, max(0.5, c.value(.sensitivity, d.sensitivity)))
        general = c.value(.general, d.general)
        apps = c.list(.apps)
    }

    public func layout(for bundleID: String?) -> Layout {
        guard let bundleID else { return general }
        return apps.first { $0.bundleID == bundleID } ?? general
    }

    /// Shapes that work in a layout: its own first, then the general ones it does not redefine.
    public func shapes(for layout: Layout) -> [ShapeSetting] {
        guard layout.bundleID != nil, layout.inheritsShapes else { return layout.shapes }
        let own = layout.shapes
        return own + general.shapes.filter { g in
            !own.contains { o in
                o.samples.contains { a in g.samples.contains { b in
                    ShapeRecognizer.distance(between: a, and: b).map { $0 < ShapeRecognizer.threshold } ?? false
                } }
            }
        }
    }
}

public struct Template: Identifiable, Sendable {
    public var id: String { layout.name }
    public var symbol: String
    public var layout: Layout
    /// Apps this template is suggested for.
    public var bundleIDs: [String]

    init(_ name: String, _ symbol: String, for bundleIDs: [String] = [], left: SliderKind, right: SliderKind,
         bottom: SliderKind = .none, _ buttons: ActionKind...) {
        self.symbol = symbol
        self.bundleIDs = bundleIDs
        layout = Layout(name: name, left: left, right: right, bottom: bottom, buttons: buttons)
    }

    public static let all: [Template] = [
        Template("Basics", "slider.vertical.3", left: .brightness, right: .volume, .previousTrack, .playPause, .nextTrack),
        Template("Web browser", "safari", for: ["com.apple.Safari", "app.zen-browser.zen", "org.mozilla.firefox", "com.google.Chrome"],
                 left: .zoom, right: .scroll, bottom: .tabs, .back, .forward, .reload, .newTab, .closeTab, .reopenTab),
        Template("Player", "music.note", for: ["com.apple.Music", "com.spotify.client", "com.apple.TV"],
                 left: .brightness, right: .volume, .previousTrack, .playPause, .nextTrack, .mute),
        Template("Video", "play.rectangle",
                 for: ["com.nuvio.media.desktop", "com.colliderli.iina", "org.videolan.vlc"],
                 left: .brightness, right: .volume, bottom: .seek, .previousTrack, .playPause, .nextTrack, .mute, .fullScreen),
        Template("Finder", "folder", for: ["com.apple.finder"], left: .zoom, right: .scroll, bottom: .tabs,
                 .back, .forward, .newTab, .newWindow),
        Template("Documents", "text.cursor", for: ["com.apple.Notes", "com.apple.iWork.Pages", "com.microsoft.Word", "com.apple.TextEdit"],
                 left: .brightness, right: .scroll, bottom: .undoRedo, .copy, .paste, .undo, .redo, .find, .save),
        Template("Code editor", "chevron.left.forwardslash.chevron.right",
                 for: ["com.apple.dt.Xcode", "com.microsoft.VSCode"], left: .zoom, right: .scroll, bottom: .undoRedo,
                 .undo, .redo, .find, .save, .copy, .paste),
        Template("Terminal", "terminal", for: ["com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty"],
                 left: .zoom, right: .scroll, bottom: .tabs, .copy, .paste, .newTab, .closeTab, .find),
        Template("Chat", "bubble.left.and.bubble.right",
                 for: ["com.apple.MobileSMS", "com.anthropic.claudefordesktop", "com.openai.chat"],
                 left: .zoom, right: .scroll, .copy, .paste, .undo, .newWindow),
        Template("Windows & desktops", "macwindow.on.rectangle", left: .desktops, right: .volume, bottom: .tabs,
                 .missionControl, .appWindows, .showDesktop, .lastApp, .minimize, .fullScreen),
        Template("Screen capture", "camera.viewfinder", left: .brightness, right: .volume, .screenshotArea, .screenshotPanel, .copy),
        Template("Bare minimum", "circle.dashed", left: .none, right: .volume, .playPause),
    ]
    public static func suggested(for bundleID: String) -> Template? { all.first { $0.bundleIDs.contains(bundleID) } }
}
