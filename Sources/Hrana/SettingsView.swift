import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
import HranaCore

@MainActor
final class AppState: ObservableObject {
    @Published var trusted = false
    @Published var showsWelcome = false
    var controller: PadController?
}

struct SettingsView: View {
    enum Page: Hashable { case layout(UUID), options }
    @ObservedObject var store: Store
    @ObservedObject var state: AppState
    @State var page: Page?
    @State private var removing: Layout?

    var body: some View {
        NavigationSplitView {
            List(selection: $page) {
                Section("Layouts") {
                    Label("Everywhere", systemImage: "globe").tag(Page.layout(store.config.general.id))
                    ForEach(store.config.apps) { layout in
                        Label { Text(layout.name) } icon: { AppIcon(bundleID: layout.bundleID) }
                            .tag(Page.layout(layout.id))
                            .contextMenu { Button("Remove", role: .destructive) { removing = layout } }
                    }
                    AddAppMenu(taken: Set(store.config.apps.compactMap(\.bundleID)), add: addApp, addFromFile: importLayout)
                }
                Section("App") { Label("Settings", systemImage: "gearshape").tag(Page.options) }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } detail: {
            VStack(spacing: 0) {
                if !state.trusted { AccessBanner { state.showsWelcome = true } }
                if let problem = store.problem {
                    Banner(symbol: "exclamationmark.triangle.fill", text: problem) { Button("Close") { store.problem = nil } }
                }
                detail
            }
        }
        .toolbar {
            // Always there, so the title bar keeps its height on every page.
            ToolbarItem { Toggle("Enabled", isOn: $store.config.enabled).toggleStyle(.switch).controlSize(.small)
                .help(store.config.enabled ? Text("Turn Hrana off") : Text("Turn Hrana on")) }
        }
        .frame(minWidth: 760, minHeight: 620)
        .confirmationDialog("Remove the layout \(removing?.title ?? "")?", isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } },
                            presenting: removing) { layout in
            Button("Remove", role: .destructive) { remove(layout.id) }
        } message: { _ in Text("Its buttons and shapes will be removed too. The app will use the layout Everywhere.") }
        .sheet(isPresented: $state.showsWelcome) { WelcomeView(store: store, state: state) }
        .onAppear { if page == nil { page = .layout(store.config.general.id) } }
    }

    @ViewBuilder private var detail: some View {
        switch page {
        case .options: OptionsView(config: $store.config) { state.showsWelcome = true }
        case .layout(let id):
            if let binding = binding(for: id) {
                LayoutEditor(layout: binding, general: store.config.general, config: store.config, controller: state.controller, canTeach: state.trusted,
                             remove: binding.wrappedValue.bundleID == nil ? nil : { removing = binding.wrappedValue })
                    .id(id)
            } else { Color.clear }
        case nil: Color.clear.onAppear { page = .layout(store.config.general.id) }
        }
    }

    private func binding(for id: UUID) -> Binding<Layout>? {
        if id == store.config.general.id { return $store.config.general }
        guard let current = store.config.apps.first(where: { $0.id == id }) else { return nil }
        // Looked up by identity each time, because the list can change under an open editor.
        return Binding { store.config.apps.first { $0.id == id } ?? current } set: { new in
            if let i = store.config.apps.firstIndex(where: { $0.id == id }) { store.config.apps[i] = new }
        }
    }

    private func addApp(_ url: URL) {
        guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else {
            store.problem = String(localized: "This is not an app.")
            return
        }
        if let existing = store.config.apps.first(where: { $0.bundleID == id }) { page = .layout(existing.id); return }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        var layout = (Template.suggested(for: id)?.layout ?? store.config.general).copy(name: name, bundleID: id)
        layout.shapes = []
        insert(layout)
    }

    private func insert(_ layout: Layout) {
        store.config.apps.append(layout)
        store.config.apps.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        page = .layout(layout.id)
    }

    private func remove(_ id: UUID) {
        if page == .layout(id) { page = .layout(store.config.general.id) }
        store.config.apps.removeAll { $0.id == id }
    }

    private func importLayout() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.prompt = String(localized: "Import")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let layout = try ConfigFile.importLayout(from: url) { Keyboard.label(keyCode: $0.keyCode, flags: CGEventFlags(rawValue: $0.flags)) }
            if !layout.customActions.isEmpty {
                guard Self.importAlert(for: layout).runModal() == .alertFirstButtonReturn else { return }
            }
            if let id = layout.bundleID {
                if let old = store.config.apps.first(where: { $0.bundleID == id }) {
                    guard confirmReplace(old.title) else { return }
                    store.config.apps.removeAll { $0.bundleID == id }
                }
                insert(layout)
            } else {
                guard confirmReplace(layout.title) else { return }
                store.config.general = layout
                page = .layout(layout.id)
            }
        } catch { store.problem = String(localized: "This file cannot be imported. It is not a layout from Hrana.") }
    }

    /// A file from someone else can open, type or run things; show them before it is used.
    static func importAlert(for layout: Layout) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = String(localized: "This layout contains actions chosen by its author")
        alert.informativeText = String(localized: "Import the layout only if you understand and trust these actions:")
            + "\n" + String(localized: "Number of actions: \(layout.customActions.count)")
            + (layout.bundleID.map { "\n" + String(localized: "For the app: \($0.visible)") } ?? "")
        alert.accessoryView = list(layout.customActions.map { "• \($0.kind.title): \(($0.key?.label ?? $0.value ?? "").visible)" })
        alert.addButton(withTitle: String(localized: "Import"))
        alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
        return alert
    }

    /// All of the text, however long, in a view that scrolls.
    private static func list(_ lines: [String]) -> NSView {
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 0, y: 0, width: 420, height: 180)
        scroll.borderType = .bezelBorder
        // Always there, so it is clear when the list goes on.
        scroll.scrollerStyle = .legacy
        scroll.autohidesScrollers = false
        if let text = scroll.documentView as? NSTextView {
            text.string = lines.joined(separator: "\n")
            text.isEditable = false
            text.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            text.textContainerInset = NSSize(width: 4, height: 6)
        }
        return scroll
    }

    private func confirmReplace(_ name: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "Replace the layout \(name)?")
        alert.informativeText = String(localized: "Its current buttons, sliders and shapes will be lost.")
        alert.addButton(withTitle: String(localized: "Replace")).hasDestructiveAction = true
        alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
        return alert.runModal() == .alertFirstButtonReturn
    }
}

struct AppIcon: View {
    var bundleID: String?
    var body: some View {
        if let bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 18, height: 18)
        } else {
            Image(systemName: "app.dashed")
        }
    }
}

private struct AddAppMenu: View {
    var taken: Set<String>
    var add: (URL) -> Void
    var addFromFile: () -> Void

    var body: some View {
        Menu {
            ForEach(running, id: \.processIdentifier) { app in
                Button(app.localizedName ?? "?") { if let url = app.bundleURL { add(url) } }
            }
            Divider()
            Button("Other app…", action: choose)
            Button("Import from file…", action: addFromFile)
        } label: { Label("Add app", systemImage: "plus") }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
    }

    private var running: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0 != .current && !taken.contains($0.bundleIdentifier ?? "") && $0.bundleURL != nil }
            .sorted { ($0.localizedName ?? "").localizedStandardCompare($1.localizedName ?? "") == .orderedAscending }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = String(localized: "Add")
        if panel.runModal() == .OK, let url = panel.url { add(url) }
    }
}

struct Banner<Trailing: View>: View {
    var symbol: String
    var text: String
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Color.hrana)
            Text(text).lineLimit(4)
            Spacer(minLength: 12)
            trailing
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(Color.hrana.opacity(0.13))
    }
}

private struct AccessBanner: View {
    var request: () -> Void
    var body: some View {
        Banner(symbol: "hand.raised.fill",
               text: String(localized: "Hrana does nothing until you allow it in System Settings (\(Permission.name)).")) {
            Button("Set up…", action: request)
        }
    }
}

// MARK: Layout

struct LayoutEditor: View {
    @Binding var layout: Layout
    var general: Layout
    var config: Config
    var controller: PadController?
    var canTeach: Bool
    var remove: (() -> Void)?
    @State var part: PadPart? = .draw
    @State private var teaching = false
    @State private var template: Template?
    @State private var removingShape: ShapeSetting?
    @State private var exportProblem: String?

    var body: some View {
        VStack(spacing: 0) {
            PadView(layout: layout, geometry: layout.geometry(drawEnabled: true), selection: part) { part = $0 }
                .frame(maxWidth: 480).aspectRatio(PadGeometry.aspect, contentMode: .fit)
                .padding(.horizontal, 24).padding(.vertical, 18)
            Form {
                switch part {
                case .slider(let edge): sliderSection(edge)
                case .button(let id): buttonSection(id)
                case .draw, nil: drawSections
                }
            }
            .formStyle(.grouped)
        }
        .navigationTitle(layout.title)
        .toolbar { toolbar }
        .sheet(isPresented: $teaching) {
            TeachSheet(controller: controller, holdKey: config.holdKey, existing: config.shapes(for: layout)) { layout.shapes.append($0) }
        }
        .alert("Export failed", isPresented: Binding { exportProblem != nil } set: { if !$0 { exportProblem = nil } }) {} message: {
            Text(exportProblem ?? "")
        }
        .confirmationDialog("Use the template \(template?.title ?? "")?", isPresented: Binding { template != nil } set: { if !$0 { template = nil } },
                            presenting: template) { template in
            Button("Use template") { apply(template) }
        } message: { _ in Text("It replaces the sliders and buttons. Shapes stay.") }
        .confirmationDialog("Remove the shape \(removingShape?.title ?? "")?", isPresented: Binding { removingShape != nil } set: { if !$0 { removingShape = nil } },
                            presenting: removingShape) { shape in
            Button("Remove", role: .destructive) { layout.shapes.removeAll { $0.id == shape.id } }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            Button { addButton() } label: { Label("Add button", systemImage: "plus.rectangle.on.rectangle") }
                .disabled(layout.buttons.count >= Layout.maxButtons)
                .help("Add a button to the top edge")
            Menu {
                ForEach(Template.all) { template in
                    Button { self.template = template } label: { Label(template.title, systemImage: template.symbol) }
                }
            } label: { Label("Templates", systemImage: "square.grid.2x2") }
            .help("Replace the sliders and buttons with a template")
            Menu {
                Button("Export to file…", action: export)
                if let remove { Divider(); Button("Remove layout", role: .destructive, action: remove) }
            } label: { Label("More", systemImage: "ellipsis.circle") }
        }
    }

    @ViewBuilder private func sliderSection(_ edge: Edge) -> some View {
        Section(edge.title) {
            Picker("Controls", selection: Binding { layout[edge].kind } set: { layout[edge].kind = $0 }) {
                ForEach(SliderKind.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            if layout[edge].kind == .none {
                Text("An edge that is off behaves like the rest of the trackpad.").foregroundStyle(.secondary)
            }
        }
        if layout[edge].kind == .custom {
            Section(edge == .bottom ? "Each step right" : "Each step up") {
                ActionEditor(action: Binding { layout[edge].up } set: { layout[edge].up = $0 }).id("\(edge)-up")
            }
            Section(edge == .bottom ? "Each step left" : "Each step down") {
                ActionEditor(action: Binding { layout[edge].down } set: { layout[edge].down = $0 }).id("\(edge)-down")
            }
        }
    }

    @ViewBuilder private func buttonSection(_ id: UUID) -> some View {
        if let index = layout.buttons.firstIndex(where: { $0.id == id }) {
            Section("Button \(index + 1) of \(layout.buttons.count)") {
                ActionEditor(action: Binding {
                    layout.buttons.first { $0.id == id }?.action ?? .none
                } set: { new in
                    if let i = layout.buttons.firstIndex(where: { $0.id == id }) { layout.buttons[i].action = new }
                }).id(id)
                HStack {
                    Button { layout.buttons.swapAt(index, index - 1) } label: { Label("Move left", systemImage: "arrow.left") }
                        .disabled(index == 0)
                    Button { layout.buttons.swapAt(index, index + 1) } label: { Label("Move right", systemImage: "arrow.right") }
                        .disabled(index == layout.buttons.count - 1)
                    Spacer()
                    Button("Remove", role: .destructive) { part = .draw; layout.buttons.remove(at: index) }
                }
            }
        }
    }

    @ViewBuilder private var drawSections: some View {
        Section {
            if layout.shapes.isEmpty { Text("No shapes here yet.").foregroundStyle(.secondary) }
            ForEach(layout.shapes) { shape in
                DisclosureGroup {
                    TextField("Name", text: binding(shape.id, \.title, shape.title))
                    ActionEditor(action: binding(shape.id, \.action, shape.action))
                    LabeledContent("") {
                        Button("Remove shape", role: .destructive) { removingShape = shape }
                    }
                } label: { ShapeRow(shape: shape) }
            }
            Button { teaching = true } label: { Label("Teach a new shape…", systemImage: "scribble") }
                .disabled(!canTeach)
        } header: { Text("Drawn shapes") }
        if layout.bundleID != nil {
            Section {
                Toggle("Also use the shapes from Everywhere", isOn: $layout.inheritsShapes)
                if layout.inheritsShapes {
                    ForEach(general.shapes) { ShapeRow(shape: $0).opacity(0.6) }
                }
            }
        }
    }

    private func binding<T>(_ id: UUID, _ path: WritableKeyPath<ShapeSetting, T>, _ fallback: T) -> Binding<T> {
        Binding { layout.shapes.first { $0.id == id }?[keyPath: path] ?? fallback } set: { new in
            if let i = layout.shapes.firstIndex(where: { $0.id == id }) { layout.shapes[i][keyPath: path] = new }
        }
    }

    private func addButton() {
        let button = PadButton(Action(.playPause))
        layout.buttons.append(button)
        part = .button(button.id)
    }

    /// Replaces sliders and buttons; the drawings someone taught the app stay.
    private func apply(_ template: Template) {
        let new = template.layout.copy(name: layout.name, bundleID: layout.bundleID)
        layout.left = new.left
        layout.right = new.right
        layout.bottom = new.bottom
        layout.buttons = new.buttons
        part = .draw
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Hrana – \(layout.title).json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try ConfigFile.exportLayout(layout, to: url) } catch { exportProblem = error.localizedDescription }
    }
}

private struct ShapeRow: View {
    var shape: ShapeSetting
    var body: some View {
        HStack(spacing: 12) {
            StrokeShape(points: shape.samples.first ?? [], fit: true)
                .stroke(Color.hrana, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .padding(7).frame(width: 34, height: 34)
                .background(Color(white: 0.09), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(shape.title)
            Spacer()
            Label(shape.action.label, systemImage: shape.action.symbol).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

// MARK: Options

struct OptionsView: View {
    @Binding var config: Config
    var showWelcome: () -> Void = {}
    @State private var language = Language.chosen
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var loginProblem: String?

    var body: some View {
        Form {
            Section("Trackpad") {
                Picker("Key to hold", selection: $config.holdKey) {
                    ForEach(HoldKey.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                LabeledContent("Slider sensitivity") {
                    HStack {
                        Slider(value: $config.sensitivity, in: 0.5...3).frame(width: 180).labelsHidden()
                            .accessibilityLabel("Slider sensitivity")
                        Text("\(config.sensitivity, specifier: "%.1f")×").monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
                Toggle("Haptic feedback", isOn: $config.haptics)
            }
            Section("On screen") {
                Picker("Show", selection: $config.hudStyle) {
                    Text("Whole trackpad").tag(HUDStyle.pad)
                    Text("Small indicator").tag(HUDStyle.small)
                    Text("Nothing").tag(HUDStyle.off)
                }
                Picker("Position", selection: $config.hudPlace) {
                    Text("Bottom center").tag(HUDPlace.bottom)
                    Text("Next to the pointer").tag(HUDPlace.pointer)
                }
                .disabled(config.hudStyle == .off)
            }
            Section("App") {
                Picker("Language", selection: $language) {
                    Text("Same as the Mac").tag(Language.system)
                    Text(verbatim: "English").tag(Language.english)
                    Text(verbatim: "Slovenčina").tag(Language.slovak)
                }
                .onChange(of: language) { Language.chosen = language }
                if language != Language.atLaunch {
                    LabeledContent("The language changes after a restart.") { Button("Restart Hrana", action: Language.restart) }
                }
                Toggle("Open at login", isOn: Binding { atLogin } set: { setAtLogin($0) })
                if let loginProblem { Text(loginProblem).foregroundStyle(.orange) }
                LabeledContent("Introduction") { Button("Show again", action: showWelcome) }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        // It can also be turned off in System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            atLogin = SMAppService.mainApp.status == .enabled
            if atLogin { loginProblem = nil }
        }
    }

    private func setAtLogin(_ on: Bool) {
        loginProblem = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { loginProblem = String(localized: "Could not change this: \(error.localizedDescription)") }
        let status = SMAppService.mainApp.status
        if status == .requiresApproval { loginProblem = String(localized: "Allow Hrana in System Settings › General › Login Items & Extensions.") }
        atLogin = status == .enabled
    }
}
