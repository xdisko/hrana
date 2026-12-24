import AppKit

/// The one permission Hrana needs. Apple has renamed it twice, and since macOS 27.3 an app cannot ask for it.
enum Permission {
    private static func isAtLeast(_ major: Int, _ minor: Int) -> Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0))
    }
    /// The app must be added to the list by hand.
    static let isManual = isAtLeast(27, 3)

    /// As the page in System Settings is called on this Mac.
    static let name = isManual ? "System & App Protection Override"
        : isAtLeast(27, 0) ? "Device Control and Data Access" : String(localized: "Accessibility")

    static let steps: [String] = isManual ? [
        String(localized: "Open System Settings › Privacy & Security › \(name)."),
        String(localized: "Click + under the list and add Hrana. You can drag the icon from here."),
        String(localized: "Choose Override System Protections. Access to single apps is not enough, because the trackpad works everywhere."),
        String(localized: "Read and confirm the warnings, then approve with Touch ID or your password."),
    ] : [
        String(localized: "Open System Settings › Privacy & Security › \(name)."),
        String(localized: "Turn on the switch next to Hrana."),
    ]

    /// The first time macOS shows its own question; later, and since 27.3 always, only the settings page can help.
    @MainActor static func request() {
        let asked = "askedForPermission"
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if isManual || UserDefaults.standard.bool(forKey: asked),
           let page = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(page)
        }
        UserDefaults.standard.set(true, forKey: asked)
    }
}
