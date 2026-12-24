import SwiftUI
import HranaCore

/// Shown on the first start: the permission, then a try of each part of the trackpad.
struct WelcomeView: View {
    @ObservedObject var store: Store
    @ObservedObject var state: AppState
    @State var done: Set<Practice> = []
    @Environment(\.dismiss) private var dismiss
    private static let layout = Config().general

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Your trackpad has edges").font(.title.weight(.semibold))
                Text("While you hold a key, the sides of the trackpad become sliders, the top becomes buttons and the middle reads shapes you draw. Without the key it points and clicks as usual.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if state.trusted { practice } else { permission }
            Spacer(minLength: 0)
            HStack {
                if state.trusted {
                    Text("While this window is in front, buttons and shapes do not run anything.").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button(state.trusted && done.count == Practice.allCases.count ? "Done" : "Later") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(width: 580, height: 600)
        .onAppear { state.controller?.practice = { done.insert($0) } }
        .onDisappear { state.controller?.practice = nil }
    }

    private var permission: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("First, macOS needs your permission").font(.headline)
            Text("Hrana has to see which key you hold and keep the pointer still. macOS calls this permission \(Permission.name). It is a powerful one: it lets an app read and control input. Hrana never connects to the internet and does not store what you type.")
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(Permission.steps.enumerated()), id: \.offset) { i, step in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\(i + 1)").font(.callout.weight(.semibold).monospacedDigit()).foregroundStyle(Color.hrana)
                            Text(step).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                Spacer(minLength: 0)
                if Permission.isManual {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
                        .onDrag { NSItemProvider(contentsOf: Bundle.main.bundleURL) ?? NSItemProvider() }
                        .help("Drag into the list in System Settings")
                }
            }
            Button("Open System Settings", action: Permission.request).controlSize(.large)
            Text("Is Hrana in the list, but this page is still here? Remove it from the list with − and add it again. This can happen after an update.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var practice: some View {
        VStack(alignment: .leading, spacing: 16) {
            PadView(layout: Self.layout, geometry: Self.layout.geometry(drawEnabled: true), selection: nil)
                .frame(width: 340).aspectRatio(PadGeometry.aspect, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
            Picker("Hold this key and try:", selection: $store.config.holdKey) {
                ForEach(HoldKey.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .fixedSize().font(.headline)
            VStack(alignment: .leading, spacing: 10) {
                row(.slider, "Slide a finger along the right edge to change the volume")
                row(.button, "Rest a finger on a button at the top, then lift it")
                row(.shape, "Draw a circle in the middle")
            }
        }
    }

    private func row(_ part: Practice, _ text: LocalizedStringKey) -> some View {
        Label { Text(text) } icon: {
            Image(systemName: done.contains(part) ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done.contains(part) ? AnyShapeStyle(Color.hrana) : AnyShapeStyle(.secondary))
        }
        .accessibilityValue(done.contains(part) ? Text("done") : Text("missing"))
    }
}
