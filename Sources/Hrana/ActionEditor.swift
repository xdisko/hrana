import AppKit
import SwiftUI
import UniformTypeIdentifiers
import HranaCore

/// Picks an action and, for the kinds that need it, its details.
struct ActionEditor: View {
    @Binding var action: Action

    var body: some View {
        LabeledContent("Action") {
            Menu {
                Button { set(.none) } label: { Label(ActionKind.none.title, systemImage: ActionKind.none.symbol) }
                ForEach(ActionCategory.allCases, id: \.self) { category in
                    Menu(category.title) {
                        ForEach(ActionKind.allCases.filter { $0.category == category }, id: \.self) { kind in
                            Button { set(kind) } label: { Label(kind.title, systemImage: kind.symbol) }
                        }
                    }
                }
            } label: {
                Label(action.kind.title, systemImage: action.kind.symbol)
            }
            .fixedSize()
        }
        switch action.kind {
        case .keystroke:
            LabeledContent("Shortcut") { KeyRecorder(key: $action.key) }
        case .text:
            TextField("Text", text: value, prompt: Text("What to type"), axis: .vertical).lineLimit(1...4)
        case .open:
            TextField("Path or link", text: value, prompt: Text("https:// or a file"))
            LabeledContent("") { Button("Choose an app, file or folder…", action: chooseFile) }
        case .shortcut:
            ShortcutPicker(name: value)
        default: EmptyView()
        }
    }

    private var value: Binding<String> { Binding { action.value ?? "" } set: { action.value = $0 } }

    private func set(_ kind: ActionKind) {
        if kind != action.kind { action = Action(kind) }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = String(localized: "Choose")
        if panel.runModal() == .OK, let url = panel.url { action.value = url.path }
    }
}

private struct ShortcutPicker: View {
    @Binding var name: String
    @State private var names: [String]?

    var body: some View {
        Picker("Shortcut", selection: $name) {
            Text("Choose a shortcut").tag("")
            if !name.isEmpty, names?.contains(name) != true { Text(name).tag(name) }
            ForEach(names ?? [], id: \.self) { Text($0).tag($0) }
        }
        .task { names = await Self.load() }
    }

    private static func load() async -> [String] {
        await Task.detached {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["list"]
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return [] }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            var seen = Set<String>()
            return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init).filter { seen.insert($0).inserted }
        }.value
    }
}

struct KeyRecorder: View {
    @Binding var key: KeyCombo?
    @ObservedObject private var recording = KeyRecording.shared
    @State private var id = UUID()

    var body: some View {
        Button(recording.owner == id ? String(localized: "Press the keys… (⎋ cancels)") : key?.label ?? String(localized: "Record shortcut")) {
            if recording.owner == id { recording.stop() } else { recording.start(for: id) { key = $0 } }
        }
        .onDisappear { if recording.owner == id { recording.stop() } }
    }
}

/// Only one shortcut is recorded at a time, and any click or leaving the window ends it.
@MainActor
private final class KeyRecording: ObservableObject {
    static let shared = KeyRecording()
    @Published private(set) var owner: UUID?
    private var monitor: Any?
    private var observer: NSObjectProtocol?

    func start(for id: UUID, done: @escaping (KeyCombo) -> Void) {
        stop()
        owner = id
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard event.type == .keyDown else {
                // After the click, so that the button itself can still turn recording off.
                DispatchQueue.main.async { if self?.owner == id { self?.stop() } }
                return event
            }
            let flags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
                .intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl])
            if event.keyCode != 53 || !flags.isEmpty {
                done(KeyCombo(keyCode: event.keyCode, flags: flags.rawValue, label: Keyboard.label(keyCode: event.keyCode, flags: flags)))
            }
            self?.stop()
            return nil
        }
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let observer { NotificationCenter.default.removeObserver(observer) }
        monitor = nil
        observer = nil
        if owner != nil { owner = nil }
    }
}
