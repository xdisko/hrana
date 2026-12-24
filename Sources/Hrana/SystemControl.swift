import AppKit
import AudioToolbox
import CMultitouch
import CoreAudio

/// Volume of the current output device, 0...1. Nil when the device has no software volume.
enum Volume {
    private static var device: AudioDeviceID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return status == noErr && id != 0 ? id : nil
    }
    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    static var level: Double? {
        get {
            guard let device else { return nil }
            var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
            var settable = DarwinBoolean(false)
            guard AudioObjectIsPropertySettable(device, &a, &settable) == noErr, settable.boolValue else { return nil }
            var value = Float32(0), size = UInt32(MemoryLayout<Float32>.size)
            return AudioObjectGetPropertyData(device, &a, 0, nil, &size, &value) == noErr ? Double(value) : nil
        }
        set {
            guard let newValue, let device else { return }
            var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
            var value = Float32(min(1, max(0, newValue)))
            AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
            if value > 0, muted == true { muted = false }
        }
    }
    static var muted: Bool? {
        get {
            guard let device else { return nil }
            var a = address(kAudioDevicePropertyMute)
            guard AudioObjectHasProperty(device, &a) else { return nil }
            var value = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
            return AudioObjectGetPropertyData(device, &a, 0, nil, &size, &value) == noErr ? value != 0 : nil
        }
        set {
            guard let newValue, let device else { return }
            var a = address(kAudioDevicePropertyMute)
            var value: UInt32 = newValue ? 1 : 0
            AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        }
    }
}

/// Brightness of the display under the pointer, or of the built-in one.
enum Brightness {
    private static var display: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &count) == .success else { return nil }
        let active = ids.prefix(Int(count))
        let pointer = CGEvent(source: nil)?.location ?? .zero
        let ordered = active.filter { CGDisplayBounds($0).contains(pointer) } + active.filter { CGDisplayIsBuiltin($0) != 0 }
        var value: Float = 0
        return ordered.first { HRBrightnessGet($0, &value) }
    }
    static var level: Double? {
        get {
            guard let display else { return nil }
            var value: Float = 0
            return HRBrightnessGet(display, &value) ? Double(value) : nil
        }
        set {
            guard let newValue, let display else { return }
            _ = HRBrightnessSet(display, Float(min(1, max(0, newValue))))
        }
    }
}

/// Backlight of the built-in keyboard, through the private CoreBrightness client.
enum KeyboardLight {
    private static let client: NSObject? = {
        dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY)
        return (NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type)?.init()
    }()
    private static let keyboard: UInt64? = {
        let selector = NSSelectorFromString("copyKeyboardBacklightIDs")
        guard let client, client.responds(to: selector),
              let ids = client.perform(selector)?.takeRetainedValue() as? [NSNumber] else { return nil }
        return ids.first?.uint64Value
    }()
    private typealias Getter = @convention(c) (NSObject, Selector, UInt64) -> Float
    private typealias Setter = @convention(c) (NSObject, Selector, Float, UInt64) -> Bool

    static var level: Double? {
        get {
            let selector = NSSelectorFromString("brightnessForKeyboard:")
            guard let client, let keyboard, client.responds(to: selector) else { return nil }
            return Double(unsafeBitCast(client.method(for: selector), to: Getter.self)(client, selector, keyboard))
        }
        set {
            let selector = NSSelectorFromString("setBrightness:forKeyboard:")
            guard let newValue, let client, let keyboard, client.responds(to: selector) else { return }
            _ = unsafeBitCast(client.method(for: selector), to: Setter.self)(client, selector, Float(min(1, max(0, newValue))), keyboard)
        }
    }
}

/// Writes levels off the main thread and skips the ones a newer value has already replaced,
/// because a Bluetooth speaker can take longer than one finger movement.
final class LevelWriter: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.hrana.levels", qos: .userInteractive)
    private let lock = NSLock()
    private var pending: (() -> Void)?

    func write(_ value: Double, _ set: @escaping (Double) -> Void) {
        let isFirst = lock.withLock {
            defer { pending = { set(value) } }
            return pending == nil
        }
        guard isFirst else { return }
        queue.async { [self] in
            let work = lock.withLock { defer { pending = nil }; return pending }
            work?()
        }
    }
}

/// Mission Control and its relatives, through the Dock.
enum Dock {
    private typealias Send = @convention(c) (CFString, Int32) -> Int32
    private static let send: Send? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockSendNotification")
        .map { unsafeBitCast($0, to: Send.self) }
    static func missionControl() { _ = send?("com.apple.expose.awake" as CFString, 0) }
    static func appWindows() { _ = send?("com.apple.expose.front.awake" as CFString, 0) }
    static func showDesktop() { _ = send?("com.apple.showdesktop.awake" as CFString, 0) }
}
