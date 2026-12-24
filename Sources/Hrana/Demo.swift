#if DEBUG
import AppKit
import SwiftUI
import HranaCore

/// `Hrana --demo <folder>`: saves the frames of the animation in the README, drawn by the app's own indicator.
/// `scripts/make-demo.sh` turns them into docs/demo.gif.
@MainActor
enum Demo {
    private struct Frame { var finger: Point? = nil, content: HUDContent? = nil, caption: String, held = true }
    static let framesPerSecond = 15

    static func run() {
        let folder = URL(fileURLWithPath: CommandLine.arguments.last ?? ".")
        let model = HUDModel(), layout = Config().general, size = NSSize(width: 640, height: 400)
        model.style = .pad; model.visible = true; model.layout = layout
        model.geometry = layout.geometry(drawEnabled: true)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -5000, y: -5000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: DemoView(model: model, caption: "", held: false))
        window.contentView = host
        window.setContentSize(size)
        window.orderFrontRegardless()
        for (i, frame) in frames(layout).enumerated() {
            model.finger = frame.finger; model.content = frame.content
            host.rootView = DemoView(model: model, caption: frame.caption, held: frame.held)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
            save(host, to: folder.appendingPathComponent(String(format: "%04d.png", i)))
        }
        window.close()
        settings(folder)
    }

    /// The settings window with its title bar, for the README.
    private static func settings(_ folder: URL) {
        let store = Store(url: nil), state = AppState()
        state.trusted = true
        for (id, name) in [("com.apple.Safari", "Safari"), ("com.apple.finder", "Finder"), ("com.apple.Music", "Music")] {
            if let template = Template.suggested(for: id) { store.config.apps.append(template.layout.copy(name: name, bundleID: id)) }
        }
        for (name, dark) in [("settings-light", false), ("settings-dark", true)] {
            let host = NSHostingController(rootView: SettingsView(store: store, state: state))
            host.sizingOptions = []
            let window = NSWindow(contentViewController: host)
            window.title = "Hrana"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 860, height: 720))
            window.setFrameOrigin(NSPoint(x: -5000, y: -5000))
            window.orderFrontRegardless()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 1))
            if let view = window.contentView?.superview { save(view, to: folder.appendingPathComponent(name + ".png")) }
            window.close()
        }
    }

    private static func save(_ view: NSView, to file: URL) {
        let size = view.bounds.size
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: file)
    }

    private static func frames(_ layout: Layout) -> [Frame] {
        var all: [Frame] = []
        func add(_ seconds: Double, _ frame: (Double) -> Frame) {
            let n = Int(seconds * Double(framesPerSecond))
            for i in 0..<n { all.append(frame(Double(i) / Double(max(1, n - 1)))) }
        }
        func smooth(_ t: Double) -> Double { t * t * (3 - 2 * t) }
        let edge = "Slide along an edge", top = "Lift on a button", middle = "Draw a shape"
        add(0.7) { _ in Frame(caption: edge) }
        add(2.2) { t in
            let up = smooth(min(1, t * 1.6)) - 0.45 * smooth(max(0, t * 1.6 - 1) / 0.6)
            return Frame(finger: Point(0.95, 0.25 + 0.55 * up), content: .slider(.volume, level: 0.2 + 0.6 * up, step: 0), caption: edge)
        }
        add(0.5) { _ in Frame(caption: top) }
        let actions = layout.buttons.map(\.action)
        add(1.7) { t in
            let x = 0.24 + 0.52 * smooth(min(1, t * 1.4))
            return Frame(finger: Point(x, 0.92), content: .buttons(actions, hover: min(actions.count - 1, Int((x - 0.1) / 0.8 * Double(actions.count)))), caption: top)
        }
        add(0.6) { _ in Frame(caption: middle) }
        let circle = SampleShapes.circle
        add(1.3) { t in
            let n = max(2, Int(smooth(t) * Double(circle.count)))
            return Frame(finger: circle[n - 1], content: .stroke(Array(circle[..<n])), caption: middle)
        }
        let shape = layout.shapes[0]
        add(1.3) { _ in Frame(content: .recognized(circle, name: shape.title, action: shape.action), caption: middle) }
        add(0.9) { _ in Frame(caption: "Key up, pointer back", held: false) }
        return all
    }
}

private struct DemoView: View {
    @ObservedObject var model: HUDModel
    var caption: String
    var held: Bool

    var body: some View {
        VStack(spacing: 26) {
            PadView(layout: model.layout, geometry: model.geometry, finger: model.finger, content: model.content)
                .frame(width: 432, height: 270).opacity(held ? 1 : 0.35)
            HStack(spacing: 14) {
                Text(verbatim: "right ⌘").font(.system(size: 15, weight: .semibold))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .foregroundStyle(held ? .black : .white.opacity(0.6))
                    .background(held ? Color.hrana : Color(white: 0.22), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text(verbatim: caption).font(.system(size: 17, weight: .medium)).foregroundStyle(.white)
            }
            .frame(width: 432, alignment: .leading)
        }
        .frame(width: 640, height: 400)
        .background(Color(white: 0.16))
        .environment(\.colorScheme, .dark)
        .transaction { $0.animation = nil }
    }
}
#endif
