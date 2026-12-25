import AppKit
import Carbon.HIToolbox
import HranaCore

/// Sends key presses and other input. Everything carries a mark so our own event tap lets it through.
enum Keyboard {
    static let mark: Int64 = 0x4852414E41 // "HRANA"
    // A private source keeps the physically held key out of what we send.
    private static let source: CGEventSource? = {
        let s = CGEventSource(stateID: .privateState)
        s?.userData = mark
        return s
    }()

    static func press(_ keyCode: UInt16, _ flags: CGEventFlags = []) {
        for down in [true, false] { send(keyCode, down: down, flags.union(builtIn(keyCode))) }
    }

    /// Tab switchers wait for Control to be released, so it has to go down and up like on a real keyboard.
    static func pressHoldingControl(_ keyCode: UInt16, _ flags: CGEventFlags) {
        send(UInt16(kVK_Control), down: true, .maskControl)
        press(keyCode, flags)
        send(UInt16(kVK_Control), down: false, [])
    }

    private static func send(_ keyCode: UInt16, down: Bool, _ flags: CGEventFlags) {
        guard let e = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down) else { return }
        e.flags = flags
        e.setIntegerValueField(.eventSourceUserData, value: mark)
        e.post(tap: .cghidEventTap)
    }

    /// Real arrows and function keys carry these flags, and system shortcuts look for them.
    private static func builtIn(_ keyCode: UInt16) -> CGEventFlags {
        switch Int(keyCode) {
        case kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow: [.maskSecondaryFn, .maskNumericPad]
        case kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown, kVK_ForwardDelete, kVK_Help,
             kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12,
             kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20: .maskSecondaryFn
        default: []
        }
    }

    /// Presses the key that types `character` on the current layout, so ⌘Z stays ⌘Z on a Slovak keyboard.
    /// Returns false when the layout has no such key without modifiers.
    @discardableResult
    static func press(character: Character, _ flags: CGEventFlags) -> Bool {
        guard let code = keyCode(for: character) else { return false }
        press(code, flags)
        return true
    }

    static func type(_ text: String) {
        // Events carry a limited number of characters each.
        var chunk: [UInt16] = []
        func flush() {
            guard !chunk.isEmpty else { return }
            for down in [true, false] {
                guard let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { return }
                e.flags = []
                e.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                e.setIntegerValueField(.eventSourceUserData, value: mark)
                e.post(tap: .cghidEventTap)
            }
            chunk = []
        }
        for character in text {
            if character.isNewline { flush(); press(UInt16(kVK_Return)); continue }
            let units = Array(String(character).utf16)
            if chunk.count + units.count > 16 { flush() }
            chunk += units
        }
        flush()
    }

    static func scroll(pixels: Int32, horizontal: Bool = false) {
        guard pixels != 0, let e = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
                                           wheel1: horizontal ? 0 : pixels, wheel2: horizontal ? pixels : 0, wheel3: 0) else { return }
        e.flags = []
        e.setIntegerValueField(.eventSourceUserData, value: mark)
        e.post(tap: .cghidEventTap)
    }

    /// Play, next, volume… as sent by the keys above the numbers.
    static func media(_ key: Int32) {
        for down in [true, false] {
            let state = down ? 0xA : 0xB
            let e = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                                       timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                                       data1: Int(key) << 16 | state << 8, data2: -1)?.cgEvent
            e?.setIntegerValueField(.eventSourceUserData, value: mark)
            e?.post(tap: .cghidEventTap)
        }
    }

    private static func layoutData() -> Data? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        return Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
    }

    static func character(for keyCode: UInt16) -> String? { layoutData().flatMap { character(for: keyCode, in: $0) } }

    private static func character(for keyCode: UInt16, in layout: Data) -> String? {
        layout.withUnsafeBytes { raw -> String? in
            guard let pointer = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            var dead: UInt32 = 0, length = 0, units = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(pointer, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &units)
            return status == noErr && length > 0 ? String(utf16CodeUnits: units, count: length) : nil
        }
    }

    private static func keyCode(for wanted: Character) -> UInt16? {
        guard let layout = layoutData() else { return nil }
        return (0..<UInt16(51)).first { character(for: $0, in: layout) == String(wanted) }
    }

    static func label(keyCode: UInt16, flags: CGEventFlags) -> String {
        let named: [Int: String] = [
            kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: String(localized: "Space"), kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
            kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
            kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
            kVK_ANSI_KeypadEnter: "⌤", kVK_ANSI_KeypadClear: "⌧",
        ]
        var text = ""
        if flags.contains(.maskControl) { text += "⌃" }
        if flags.contains(.maskAlternate) { text += "⌥" }
        if flags.contains(.maskShift) { text += "⇧" }
        if flags.contains(.maskCommand) { text += "⌘" }
        return text + (named[Int(keyCode)] ?? character(for: keyCode).flatMap { $0.visible == $0 ? $0.uppercased() : nil } ?? String(localized: "key \(Int(keyCode))"))
    }
}

extension Keyboard {
    /// The arrows skip 5 or 10 seconds in nearly every player. VLC wants ⌥⌘ with them for 10 seconds.
    static func seek(forward: Bool) {
        let key = UInt16(forward ? kVK_RightArrow : kVK_LeftArrow)
        let isVLC = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "org.videolan.vlc"
        press(key, isVLC ? [.maskCommand, .maskAlternate] : [])
    }

    /// The keypad's + and − mean zoom on every layout, but some apps only know the main keys.
    static func zoom(in zoomIn: Bool) {
        if zoomIn {
            // "+" is ⇧= on US keyboards, where apps take plain ⌘= too.
            if !press(character: "+", .maskCommand) && !press(character: "=", .maskCommand) {
                press(UInt16(kVK_ANSI_KeypadPlus), .maskCommand)
            }
        } else if !press(character: "-", .maskCommand) {
            press(UInt16(kVK_ANSI_KeypadMinus), .maskCommand)
        }
    }
}
