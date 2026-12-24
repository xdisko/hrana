import AppKit
import SwiftUI
import HranaCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let store = Store(url: Store.defaultURL)
    private let state = AppState()
    private lazy var controller = PadController(store: store, hud: HUD())
    private var statusItem: NSStatusItem?
    private var window: NSWindow?
    private var accessTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        state.controller = controller
        NSApp.mainMenu = Self.mainMenu()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "hand.draw", accessibilityDescription: "Hrana")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item

        checkAccess()
        let welcomed = "welcomed"
        if !state.trusted || !UserDefaults.standard.bool(forKey: welcomed) {
            UserDefaults.standard.set(true, forKey: welcomed)
            state.showsWelcome = true
        }
        if state.showsWelcome || store.problem != nil { showSettings() }
        // Access can be given or taken away at any time while we run.
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkAccess() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        accessTimer = timer
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stop()
        store.saveNow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    private func checkAccess() {
        let allowed = AXIsProcessTrusted()
        if allowed, !controller.isRunning { _ = controller.start() }
        if !allowed { controller.stop() }
        let working = allowed && controller.isRunning
        if state.trusted != working {
            state.trusted = working
            // The introduction goes on with practice, which needs our window in front.
            if working, state.showsWelcome { showSettings() }
        }
        statusItem?.button?.appearsDisabled = !working || !store.config.enabled
    }

    // MARK: Menu bar

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let hint = state.trusted ? String(localized: "Hold \(store.config.holdKey.inSentence) and use the trackpad") : String(localized: "Permission needed: \(Permission.name)")
        menu.addItem(withTitle: hint, action: nil, keyEquivalent: "").isEnabled = false
        menu.addItem(.separator())
        let toggle = menu.addItem(withTitle: String(localized: "Enabled"), action: #selector(toggleEnabled), keyEquivalent: "")
        toggle.state = store.config.enabled ? .on : .off
        toggle.target = self
        menu.addItem(withTitle: String(localized: "Settings…"), action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Quit Hrana"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc private func toggleEnabled() {
        store.config.enabled.toggle()
        checkAccess()
    }

    // MARK: Settings window

    @objc func showSettings() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(store: store, state: state))
            // The window decides the size; otherwise a tall page grows past it and slides out at the top.
            host.sizingOptions = []
            let w = NSWindow(contentViewController: host)
            w.contentMinSize = NSSize(width: 760, height: 620)
            w.title = "Hrana"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.setContentSize(NSSize(width: 860, height: 740))
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
        }
        NSApp.setActivationPolicy(.regular)
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        store.saveNow()
        NSApp.setActivationPolicy(.accessory)
    }

    /// Needed for copy, paste and undo to work in the text fields.
    private static func mainMenu() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [(String, Selector, String)]) {
            let menu = NSMenu(title: title)
            for (name, action, key) in items { menu.addItem(withTitle: name, action: action, keyEquivalent: key) }
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        add("Hrana", [(String(localized: "Hide Hrana"), #selector(NSApplication.hide(_:)), "h"),
                      (String(localized: "Quit Hrana"), #selector(NSApplication.terminate(_:)), "q")])
        add(String(localized: "Edit"), [(String(localized: "Undo"), Selector(("undo:")), "z"), (String(localized: "Redo"), Selector(("redo:")), "Z"),
                       (String(localized: "Cut"), #selector(NSText.cut(_:)), "x"), (String(localized: "Copy"), #selector(NSText.copy(_:)), "c"),
                       (String(localized: "Paste"), #selector(NSText.paste(_:)), "v"), (String(localized: "Select All"), #selector(NSText.selectAll(_:)), "a")])
        add(String(localized: "Window"), [(String(localized: "Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m"),
                     (String(localized: "Close"), #selector(NSWindow.performClose(_:)), "w")])
        return main
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    #if DEBUG
    if CommandLine.arguments.contains("--check") { DebugCheck.run(); exit(0) }
    if CommandLine.arguments.contains("--demo") { Demo.run(); exit(0) }
    #endif
    // A second copy would fight the first one over the pointer.
    if let id = Bundle.main.bundleIdentifier,
       let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != .current }) {
        other.activate()
        exit(0)
    }
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
