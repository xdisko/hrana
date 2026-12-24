import SwiftUI
import HranaCore

enum HUDContent: Equatable {
    case slider(SliderKind, level: Double?, step: Int)
    case buttons([Action], hover: Int?)
    case stroke([Point])
    case recognized([Point], name: String, action: Action)
    case noMatch([Point])
}

@MainActor
final class HUDModel: ObservableObject {
    @Published var content: HUDContent?
    @Published var visible = false
    @Published var finger: Point?
    @Published var layout = Layout.standard
    @Published var geometry = PadGeometry(edges: [], buttonCount: 0, drawEnabled: false)
    @Published var style = HUDStyle.small
}

/// The indicator on screen. Never takes clicks or focus.
@MainActor
final class HUD {
    let model = HUDModel()
    private var panel: NSPanel?
    private var place = HUDPlace.bottom
    private var keyHeld = false
    private var hideWork: DispatchWorkItem?
    private var padWork: DispatchWorkItem?
    private static let size = NSSize(width: 460, height: 330)

    func keyDown(layout: Layout, geometry: PadGeometry, config: Config) {
        keyHeld = true
        model.layout = layout
        model.geometry = geometry
        model.style = config.hudStyle
        model.finger = nil
        place = config.hudPlace
        padWork?.cancel()
        // A result that is still fading out may finish on its own.
        if config.hudStyle != .pad, model.visible { return }
        model.content = nil
        guard config.hudStyle == .pad else { return }
        hideWork?.cancel()
        hideWork = nil
        // Wait a moment, so that ordinary shortcuts do not flash the pad.
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.appear() } }
        padWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    func keyUp() {
        keyHeld = false
        padWork?.cancel()
        model.finger = nil
        if hideWork == nil { finish(after: 0) }
    }

    func finger(_ p: Point?) {
        if model.style == .pad, model.finger != p { model.finger = p }
    }

    func show(_ content: HUDContent) {
        guard model.style != .off else { return }
        hideWork?.cancel()
        hideWork = nil
        if model.content != content { model.content = content }
        appear()
    }

    func finish(after delay: Double) {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.hideWork = nil
                if self.model.style == .pad, self.keyHeld { self.model.content = nil; return }
                self.disappear()
            }
        }
        hideWork = work
        if delay == 0 { work.perform() } else { DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work) }
    }

    private func appear() {
        let panel = self.panel ?? makePanel()
        if !panel.isVisible || !model.visible {
            panel.setFrameOrigin(origin())
            panel.orderFrontRegardless()
        }
        if !model.visible { withAnimation(.spring(duration: 0.22)) { model.visible = true } }
    }

    private func disappear() {
        guard model.visible else { return }
        withAnimation(.easeOut(duration: 0.18)) { model.visible = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.model.visible else { return }
                self.panel?.orderOut(nil)
                self.model.content = nil
            }
        }
    }

    private func origin() -> NSPoint {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? .zero
        var p = NSPoint(x: area.midX - Self.size.width / 2, y: area.minY + 24)
        if place == .pointer {
            p = NSPoint(x: mouse.x - Self.size.width / 2, y: mouse.y + 20)
            p.x = min(max(p.x, area.minX), area.maxX - Self.size.width)
            if p.y + Self.size.height > area.maxY { p.y = max(area.minY, mouse.y - Self.size.height - 20) }
        }
        return p
    }

    private func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        // ⌘H in our settings must not hide the indicator too.
        p.canHide = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.contentView = NSHostingView(rootView: HUDView(model: model))
        panel = p
        return p
    }
}

struct HUDView: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        VStack {
            Spacer(minLength: 0)
            Group {
                if model.style == .pad { pad } else if let content = model.content { small(content) }
            }
            .environment(\.colorScheme, .dark)
            .scaleEffect(model.visible ? 1 : 0.94, anchor: .bottom)
            .opacity(model.visible ? 1 : 0)
            .padding(24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var pad: some View {
        PadView(layout: model.layout, geometry: model.geometry, finger: model.finger, content: model.content)
            .frame(width: 360, height: 225)
            .shadow(color: .black.opacity(0.35), radius: 16, y: 6)
    }

    @ViewBuilder private func small(_ content: HUDContent) -> some View {
        switch content {
        case .slider(let kind, let level, let step): SliderPill(kind: kind, level: level, step: step)
        case .buttons(let actions, let hover): ButtonRow(actions: actions, hover: hover)
        case .stroke(let path): StrokeCard(path: path, state: .drawing)
        case .recognized(let path, let name, let action): StrokeCard(path: path, state: .recognized(name, action))
        case .noMatch(let path): StrokeCard(path: path, state: .unknown)
        }
    }
}

private struct Card: ViewModifier {
    var radius: CGFloat
    func body(content: Content) -> some View {
        content
            .background(Color(white: 0.09).opacity(0.94), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.white.opacity(0.12)))
            .shadow(color: .black.opacity(0.35), radius: 16, y: 6)
    }
}

private struct SliderPill: View {
    var kind: SliderKind
    var level: Double?
    var step: Int

    private var symbol: String {
        guard kind == .volume, let level else { return kind.symbol }
        return level == 0 ? "speaker.slash.fill" : level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(width: 26)
            if let level {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.16))
                        Capsule().fill(Color.hrana).frame(width: max(8, g.size.width * level))
                    }
                }
                .frame(width: 210, height: 8)
                Text("\(Int((level * 100).rounded()))")
                    .font(.system(size: 15, weight: .semibold)).monospacedDigit().frame(width: 34, alignment: .trailing)
            } else {
                Text(kind.title).font(.system(size: 14, weight: .medium))
                HStack(spacing: 6) {
                    Image(systemName: "minus").foregroundStyle(step < 0 ? Color.hrana : .white.opacity(0.3))
                    Image(systemName: "plus").foregroundStyle(step > 0 ? Color.hrana : .white.opacity(0.3))
                }
                .font(.system(size: 14, weight: .bold))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20).frame(height: 52)
        .modifier(Card(radius: 26))
    }
}

private struct ButtonRow: View {
    var actions: [Action]
    var hover: Int?

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(Array(actions.enumerated()), id: \.offset) { i, action in
                    Image(systemName: action.symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(i == hover ? .black : .white.opacity(0.75))
                        .frame(maxWidth: 64, minHeight: 40)
                        .background(i == hover ? Color.hrana : .white.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
            }
            VStack(spacing: 2) {
                Text(hover.flatMap { actions.indices.contains($0) ? actions[$0].label : nil } ?? ActionKind.none.title)
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                Text("Lift to run, slide away to cancel")
                    .font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
            }
            .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: CGFloat(max(actions.count, 3)) * 70 + 24)
        .modifier(Card(radius: 22))
    }
}

private struct StrokeCard: View {
    enum State: Equatable { case drawing, recognized(String, Action), unknown }
    var path: [Point]
    var state: State

    var body: some View {
        VStack(spacing: 10) {
            StrokeShape(points: path)
                .stroke(state == .unknown ? Color.white.opacity(0.45) : .hrana,
                        style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .frame(width: 176, height: 110)
            switch state {
            case .drawing: Text("Drawing…").foregroundStyle(.white.opacity(0.6))
            case .unknown: Text("No match").foregroundStyle(.white.opacity(0.75))
            case .recognized(_, let action): Label(action.label, systemImage: action.symbol).foregroundStyle(.white)
            }
        }
        .font(.system(size: 14, weight: .semibold)).lineLimit(1)
        .padding(18)
        .modifier(Card(radius: 26))
    }
}

/// A drawing in trackpad coordinates, stretched over the given rectangle.
struct StrokeShape: Shape {
    var points: [Point]
    /// Zooms in on the drawing instead of showing the whole pad.
    var fit = false

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard !points.isEmpty else { return path }
        var place: (Point) -> CGPoint = { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.maxY - $0.y * rect.height) }
        if fit {
            let xs = points.map { $0.x * PadGeometry.aspect }, ys = points.map(\.y)
            let size = max(xs.max()! - xs.min()!, ys.max()! - ys.min()!, 0.01)
            let cx = (xs.max()! + xs.min()!) / 2, cy = (ys.max()! + ys.min()!) / 2, side = min(rect.width, rect.height)
            place = { CGPoint(x: rect.midX + ($0.x * PadGeometry.aspect - cx) / size * side, y: rect.midY - ($0.y - cy) / size * side) }
        }
        path.addLines(points.map(place))
        return path
    }
}

extension Color {
    static let hrana = Color(red: 0.98, green: 0.72, blue: 0.27)
}
