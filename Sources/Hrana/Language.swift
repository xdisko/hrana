import AppKit

/// The language of the app: the same as the Mac, or one chosen in the settings.
enum Language: String {
    case system, english = "en", slovak = "sk"
    private static let key = "AppleLanguages"

    /// macOS reads this value from the app's own settings when the app starts.
    static var chosen: Language {
        get {
            let own = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) }
            return (own?[key] as? [String])?.first.flatMap { Language(rawValue: String($0.prefix { $0 != "-" })) } ?? .system
        }
        set {
            if newValue == .system { UserDefaults.standard.removeObject(forKey: key) } else { UserDefaults.standard.set([newValue.rawValue], forKey: key) }
        }
    }
    static let atLaunch = chosen

    /// Waits for this copy to end, then opens the app again.
    @MainActor static func restart() {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", "while kill -0 \"$0\" 2>/dev/null; do sleep 0.1; done; open \"$1\"",
                           String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        guard (try? shell.run()) != nil else { return }
        NSApp.terminate(nil)
    }
}
