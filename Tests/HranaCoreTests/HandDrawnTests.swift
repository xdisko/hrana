import Testing
@testable import HranaCore

/// People draw ticks and Zs in very different proportions: flat, narrow, slanted, with round corners.
@Suite struct HandDrawnTests {
    private let builtIn: [(id: String, samples: [[Point]])] = [
        ("circle", [SampleShapes.circle]), ("tick", SampleShapes.variants(of: [SampleShapes.tick])), ("zed", SampleShapes.variants(of: [SampleShapes.zed])),
    ]

    /// Corners in square units; `round` cuts the corners like a quick finger does.
    private func stroke(_ corners: [(Double, Double)], width: Double, height: Double, round: Int) -> [Point] {
        var points = ShapeRecognizer.resample(corners.map { Point($0.0 * width, $0.1 * height) }, count: 40)
        for _ in 0..<round {
            points = points.indices.map { i in
                let a = points[max(0, i - 1)], b = points[i], c = points[min(points.count - 1, i + 1)]
                return Point((a.x + b.x + c.x) / 3, (a.y + b.y + c.y) / 3)
            }
        }
        return points.map { Point(0.2 + $0.x / PadGeometry.aspect, 0.2 + $0.y) }
    }

    private func misses(_ id: String, _ strokes: [(String, [Point])]) -> [String] {
        strokes.compactMap { name, points in
            let found = ShapeRecognizer.match(points, in: builtIn)?.id
            return found == id ? nil : "\(name): \(found ?? "nothing")"
        }
    }

    @Test func ticks() {
        var strokes: [(String, [Point])] = []
        for turn in [0.15, 0.25, 0.35, 0.45] { for left in [0.25, 0.4, 0.55, 0.7] { for shape in [(0.6, 0.45), (0.6, 0.3), (0.35, 0.5), (0.5, 0.5)] { for round in [0, 6] {
            strokes.append(("turn \(turn) left \(left) size \(shape) round \(round)",
                            stroke([(0, left), (turn, 0), (1, 1)], width: shape.0, height: shape.1, round: round)))
        } } } }
        let bad = misses("tick", strokes)
        #expect(bad.isEmpty, "\(bad.count) of \(strokes.count): \(bad.prefix(12))")
    }

    @Test func zeds() {
        var strokes: [(String, [Point])] = []
        for tilt in [-0.2, -0.1, 0, 0.1, 0.2] { for back in [-0.1, 0, 0.15, 0.3] { for end in [0.8, 1, 1.2] { for shape in [(0.6, 0.4), (0.7, 0.3), (0.35, 0.5), (0.5, 0.5)] { for round in [0, 6] {
            strokes.append(("tilt \(tilt) back \(back) end \(end) size \(shape) round \(round)",
                            stroke([(0, 1 - tilt), (1, 1), (back, 0), (end, tilt)], width: shape.0, height: shape.1, round: round)))
        } } } } }
        let bad = misses("zed", strokes)
        // The flattest and most slanted ones look like other shapes.
        #expect(Double(bad.count) < Double(strokes.count) * 0.03, "\(bad.count) of \(strokes.count): \(bad.prefix(12))")
    }
}
