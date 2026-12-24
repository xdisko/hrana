import SwiftUI
import HranaCore

/// Learns a shape from three drawings made on the trackpad.
struct TeachSheet: View {
    var controller: PadController?
    var holdKey: HoldKey
    var existing: [ShapeSetting]
    var add: (ShapeSetting) -> Void
    @Environment(\.dismiss) private var dismiss
    @State var samples: [[Point]] = []
    @State private var name = ""
    @State private var action = Action(.missionControl)
    @State private var note: String?

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    HStack(spacing: 12) {
                        ForEach(0..<3, id: \.self) { i in
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(white: 0.09))
                                if samples.indices.contains(i) {
                                    StrokeShape(points: samples[i], fit: true)
                                        .stroke(Color.hrana, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                                        .padding(18)
                                } else {
                                    Text("\(i + 1)").font(.title2.weight(.semibold)).foregroundStyle(.white.opacity(0.35))
                                }
                            }
                            .frame(height: 96)
                            .accessibilityElement()
                            .accessibilityLabel("Drawing \(i + 1)")
                            .accessibilityValue(samples.indices.contains(i) ? Text("done") : Text("missing"))
                        }
                    }
                    if let note { Label(note, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                } header: {
                    Text(samples.count < 3 ? "Hold \(holdKey.inSentence) and draw the shape in one stroke, three times" : "The shape is ready")
                } footer: {
                    if !samples.isEmpty { Button("Start over") { samples = []; note = nil } }
                }
                Section {
                    TextField("Name", text: $name, prompt: Text("For example, Star"))
                    ActionEditor(action: $action)
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add shape") {
                    let trimmed = name.trimmingCharacters(in: .whitespaces)
                    var shape = ShapeSetting(name: "", samples: samples, action: action)
                    shape.title = trimmed.isEmpty ? String(localized: "My shape") : trimmed
                    add(shape)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction).disabled(samples.count < 3)
            }
            .padding(16)
        }
        .frame(width: 480, height: 430)
        .onAppear { controller?.teach = learn }
        .onDisappear { controller?.teach = nil }
    }

    private func learn(_ path: [Point]) {
        guard samples.count < 3 else { return }
        if let first = samples.first {
            guard let gap = ShapeRecognizer.distance(between: first, and: path), gap <= ShapeRecognizer.threshold * 1.3 else {
                note = String(localized: "This does not match your first drawing. Try again.")
                return
            }
        } else {
            guard ShapeRecognizer.distance(between: path, and: path) != nil else {
                note = String(localized: "The shape is too small. Draw it bigger.")
                return
            }
            if let twin = existing.first(where: { shape in
                shape.drawings.contains { ShapeRecognizer.distance(between: $0, and: path).map { $0 < ShapeRecognizer.threshold } ?? false }
            }) {
                note = String(localized: "This is too similar to the shape \(twin.title), so Hrana could confuse them. Draw a different one.")
                return
            }
        }
        note = nil
        samples.append(path)
    }
}
