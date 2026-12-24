import SwiftUI
import HranaCore

enum PadPart: Hashable {
    case slider(Edge)
    case button(UUID)
    case draw
}

/// A picture of the trackpad with its parts. Used on screen and, with `select`, as the editor in Settings.
struct PadView: View {
    var layout: Layout
    var geometry: PadGeometry
    var finger: Point?
    var content: HUDContent?
    var selection: PadPart?
    var select: ((PadPart) -> Void)?

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            // In the editor, parts that are off still show, so they can be picked.
            let shown = select == nil ? geometry.edges : Set(Edge.allCases)
            let side = w * geometry.sideWidth, top = h * geometry.topHeight, bottom = h * geometry.bottomHeight
            let left = shown.contains(.left) ? side : 0, right = shown.contains(.right) ? side : 0
            let innerWidth = w - left - right
            let count = max(1, layout.buttons.count)

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(white: 0.09))

                if shown.contains(.left) { slider(.left).frame(width: side, height: h) }
                if shown.contains(.right) { slider(.right).frame(width: side, height: h).offset(x: w - side) }
                if shown.contains(.bottom) {
                    slider(.bottom).frame(width: innerWidth, height: bottom).offset(x: left, y: h - bottom)
                }
                draw
                    .frame(width: innerWidth, height: h - top - (shown.contains(.bottom) ? bottom : 0))
                    .offset(x: left, y: top)
                ForEach(Array(layout.buttons.prefix(select == nil ? geometry.buttonCount : Layout.maxButtons).enumerated()), id: \.element.id) { i, button in
                    part(.button(button.id), lit: hover == i) {
                        VStack(spacing: 2) {
                            Image(systemName: button.action.symbol).font(.system(size: 13, weight: .semibold))
                            if count <= 4 { Text(button.action.label).font(.system(size: 9)).lineLimit(1).minimumScaleFactor(0.75) }
                        }
                    }
                    .help(button.action.label)
                    .frame(width: innerWidth / CGFloat(count), height: top)
                    .offset(x: left + innerWidth / CGFloat(count) * CGFloat(i))
                }
                if let stroke {
                    StrokeShape(points: stroke)
                        .stroke(Color.hrana, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                }
                if let finger {
                    Circle().fill(.white.opacity(0.9)).frame(width: 16, height: 16)
                        .position(x: finger.x * w, y: (1 - finger.y) * h)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.16)))
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    private var hover: Int? { if case .buttons(_, let hover)? = content { hover } else { nil } }
    private var stroke: [Point]? {
        switch content {
        case .stroke(let p), .recognized(let p, _, _), .noMatch(let p): p
        default: nil
        }
    }

    private func slider(_ edge: Edge) -> some View {
        let setting = layout[edge]
        var level: Double?
        var active = false
        if case .slider(let kind, let value, _)? = content, kind == setting.kind { level = value; active = true }
        return part(.slider(edge), lit: active && level == nil) {
            ZStack(alignment: edge == .bottom ? .leading : .bottom) {
                if let level {
                    GeometryReader { g in
                        Color.hrana.opacity(0.85)
                            .frame(width: edge == .bottom ? g.size.width * level : nil, height: edge == .bottom ? nil : g.size.height * level)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge == .bottom ? .leading : .bottom)
                    }
                }
                Image(systemName: setting.kind == .none ? "plus" : setting.kind.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .opacity(setting.kind == .none ? 0.35 : 1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .help("\(edge.title): \(setting.kind.title)")
    }

    private var draw: some View {
        part(.draw, lit: false) {
            Group {
                if case .recognized(_, _, let action)? = content {
                    Label(action.label, systemImage: action.symbol).font(.system(size: 14, weight: .semibold))
                } else if case .noMatch? = content {
                    Text("No match").font(.system(size: 14, weight: .semibold))
                } else if let hover, layout.buttons.indices.contains(hover) {
                    VStack(spacing: 3) {
                        Text(layout.buttons[hover].action.label).font(.system(size: 14, weight: .semibold))
                        Text("Lift to run, slide away to cancel").font(.system(size: 10)).opacity(0.55)
                    }
                    .lineLimit(1)
                } else if case .slider(let kind, let level, _)? = content {
                    Text(level.map { "\(kind.title) \($0.formatted(.percent.precision(.fractionLength(0))))" } ?? kind.title).font(.system(size: 14, weight: .semibold))
                } else if stroke == nil, finger == nil, geometry.drawEnabled || select != nil {
                    Label("Drawing", systemImage: "scribble").font(.system(size: 12)).opacity(0.45)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: stroke == nil ? .center : .bottom)
            .padding(8)
        }
    }

    @ViewBuilder
    private func part<Content: View>(_ id: PadPart, lit: Bool, @ViewBuilder content: () -> Content) -> some View {
        let chosen = selection == id
        let body = content()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(lit ? .black : .white)
            .background(lit ? Color.hrana : id == .draw ? .clear : .white.opacity(0.07))
            .overlay(Rectangle().strokeBorder(chosen ? Color.hrana : .white.opacity(0.07), lineWidth: chosen ? 2 : 0.5))
            .contentShape(Rectangle())
        if let select {
            Button { select(id) } label: { body }.buttonStyle(.plain).accessibilityLabel(name(of: id))
                .accessibilityAddTraits(chosen ? .isSelected : [])
        } else {
            body
        }
    }

    private func name(of part: PadPart) -> String {
        switch part {
        case .slider(let edge): "\(edge.title): \(layout[edge].kind.title)"
        case .button(let id): String(localized: "Button: \(layout.buttons.first { $0.id == id }?.action.label ?? "")")
        case .draw: String(localized: "Drawing")
        }
    }
}
