import Foundation
import Testing
@testable import HranaCore

private let all: [(id: String, samples: [[Point]])] = [
    ("circle", [SampleShapes.circle]), ("tick", SampleShapes.variants(of: [SampleShapes.tick])), ("zed", SampleShapes.variants(of: [SampleShapes.zed])),
    ("up", [SampleShapes.up]), ("down", [SampleShapes.down]), ("left", [SampleShapes.left]),
    ("right", [SampleShapes.right]), ("caret", [SampleShapes.caret]), ("ell", [SampleShapes.ell]),
]

/// A shaky, moved and resized version, like a real hand would draw.
private func wobble(_ points: [Point], using rng: inout SplitMix) -> [Point] {
    let scale = Double.random(in: 0.5...1.1, using: &rng), stretch = Double.random(in: 0.88...1.12, using: &rng)
    let angle = Double.random(in: -0.14...0.14, using: &rng)
    let dx = Double.random(in: -0.1...0.1, using: &rng), dy = Double.random(in: -0.1...0.1, using: &rng)
    return points.map {
        let x = ($0.x - 0.5) * 1.6 * scale * stretch, y = ($0.y - 0.5) * scale
        let n = { (r: inout SplitMix) in Double.random(in: -0.008...0.008, using: &r) }
        return Point(0.5 + dx + (x * cos(angle) - y * sin(angle)) / 1.6 + n(&rng), 0.5 + dy + x * sin(angle) + y * cos(angle) + n(&rng))
    }
}
struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

@Suite struct ShapeTests {
    @Test func shakyDrawingsAreRecognized() {
        var rng = SplitMix(state: 7), right = 0, wrong = 0, total = 0
        for _ in 0..<200 {
            for shape in all {
                total += 1
                if let m = ShapeRecognizer.match(wobble(shape.samples[0], using: &rng), in: all) {
                    if m.id == shape.id { right += 1 } else { wrong += 1 }
                }
            }
        }
        #expect(wrong == 0, "wrong \(wrong) of \(total)")
        #expect(Double(right) / Double(total) > 0.95, "right \(right) of \(total)")
    }

    @Test func circleWorksFromAnyStartAndDirection() {
        for start in 0..<8 {
            for direction in [1.0, -1.0] {
                let stroke = (0...40).map { i -> Point in
                    let a = Double(start) * .pi / 4 + direction * Double(i) / 40 * 2 * .pi
                    return Point(0.4 + 0.2 * cos(a) / 1.6, 0.5 + 0.2 * sin(a))
                }
                #expect(ShapeRecognizer.match(stroke, in: all)?.id == "circle")
            }
        }
    }

    @Test func circleMayStopEarlyOrGoTooFar() {
        for degrees in stride(from: 315.0, through: 425, by: 10) {
            for start in 0..<8 {
                let stroke = (0...50).map { i -> Point in
                    let a = Double(start) * .pi / 4 - Double(i) / 50 * degrees * .pi / 180
                    return Point(0.4 + 0.2 * cos(a) / 1.6, 0.5 + 0.2 * sin(a))
                }
                #expect(ShapeRecognizer.match(stroke, in: all)?.id == "circle", "\(degrees)° from \(start)")
            }
        }
    }

    @Test func scribblesDoNothing() {
        var rng = SplitMix(state: 3), hits = 0
        for _ in 0..<300 {
            let stroke = (0..<12).map { _ in Point(.random(in: 0.2...0.8, using: &rng), .random(in: 0.2...0.8, using: &rng)) }
            if ShapeRecognizer.match(stroke, in: all) != nil { hits += 1 }
        }
        #expect(hits == 0)
    }

    @Test func tooShortIsIgnored() {
        #expect(ShapeRecognizer.match([Point(0.5, 0.5)], in: all) == nil)
        #expect(ShapeRecognizer.match([Point(0.5, 0.5), Point(0.5, 0.5)], in: all) == nil)
        #expect(ShapeRecognizer.match([], in: all) == nil)
    }
}
