import Foundation

/// Compares one-stroke drawings by the average gap between matching points.
/// Size, place on the pad and (except for lines) proportions do not matter; rotation does, so a swipe up is not a swipe right.
public enum ShapeRecognizer {
    static let samples = 48
    /// Largest average gap, as a fraction of the drawing's size, that still counts as the same shape.
    public static let threshold = 0.13
    /// The best shape must beat the runner-up by this factor, otherwise nothing runs.
    static let margin = 0.82

    public struct Match<ID: Hashable>: Equatable {
        public let id: ID
        public let distance: Double
    }

    public static func match<ID: Hashable>(_ stroke: [Point], in shapes: [(id: ID, samples: [[Point]])]) -> Match<ID>? {
        guard let input = normalize(stroke) else { return nil }
        let ranked = shapes.compactMap { shape -> Match<ID>? in
            let distances = shape.samples.compactMap { normalize($0) }.map { distance(input, $0) }
            return distances.min().map { Match(id: shape.id, distance: $0) }
        }.sorted { $0.distance < $1.distance }
        guard let best = ranked.first, best.distance <= threshold else { return nil }
        if ranked.count > 1, best.distance > ranked[1].distance * margin { return nil }
        return best
    }

    /// Nil when either drawing is too short to compare.
    public static func distance(between a: [Point], and b: [Point]) -> Double? {
        guard let a = normalize(a), let b = normalize(b) else { return nil }
        return distance(a, b)
    }

    struct Normalized {
        var points: [Point]
        var closed: Bool
        /// Stretched to a square, because people draw the same shape flat or narrow. Nil for lines.
        var square: [Point]?
    }

    static func normalize(_ stroke: [Point], trimming: Bool = true) -> Normalized? {
        guard stroke.count >= 2 else { return nil }
        let scaled = stroke.map { Point($0.x * PadGeometry.aspect, $0.y) }
        var points = resample(scaled, count: samples)
        guard points.count == samples else { return nil }
        let xs = points.map(\.x), ys = points.map(\.y)
        let width = xs.max()! - xs.min()!, height = ys.max()! - ys.min()!
        let size = max(width, height)
        guard size > 0.03 else { return nil }
        let cx = (xs.max()! + xs.min()!) / 2, cy = (ys.max()! + ys.min()!) / 2
        points = points.map { Point(($0.x - cx) / size, ($0.y - cy) / size) }
        guard min(width, height) / size > 0.35 else { return Normalized(points: points, closed: false) }
        // Hands often draw past the start of a circle. Cut the overlap off where the stroke passes the start again.
        let tail = samples * 3 / 4
        if trimming, let meet = (tail..<samples).min(by: { points[$0].distance(to: points[0]) < points[$1].distance(to: points[0]) }),
           meet < samples - 1, points[meet].distance(to: points[0]) < 0.2 {
            return normalize(points[...meet].map { Point($0.x / PadGeometry.aspect, $0.y) }, trimming: false)
        }
        let square = points.map { Point($0.x * size / width, $0.y * size / height) }
        return Normalized(points: points, closed: points[0].distance(to: points[samples - 1]) < 0.45, square: square)
    }

    static func distance(_ a: Normalized, _ b: Normalized) -> Double {
        var plain = gap(a.points, b.points)
        if let a = a.square, let b = b.square { plain = min(plain, gap(a, b)) }
        guard a.closed, b.closed else { return plain }
        // A closed shape is the same wherever it starts and whichever way it goes round.
        var best = plain
        for candidate in [b.points, b.points.reversed()] {
            for shift in stride(from: 0, to: samples, by: 2) {
                best = min(best, gap(a.points, Array(candidate[shift...] + candidate[..<shift])))
            }
        }
        return best
    }

    private static func gap(_ a: [Point], _ b: [Point]) -> Double {
        zip(a, b).reduce(0) { $0 + $1.0.distance(to: $1.1) } / Double(a.count)
    }

    static func resample(_ points: [Point], count: Int) -> [Point] {
        var lengths = [0.0]
        for i in 1..<points.count { lengths.append(lengths[i - 1] + points[i - 1].distance(to: points[i])) }
        guard let total = lengths.last, total > 0 else { return [] }
        var result: [Point] = []
        var i = 1
        for n in 0..<count {
            let target = total * Double(n) / Double(count - 1)
            while i < points.count - 1, lengths[i] < target { i += 1 }
            let segment = lengths[i] - lengths[i - 1]
            let t = segment > 0 ? min(1, max(0, (target - lengths[i - 1]) / segment)) : 0
            let a = points[i - 1], b = points[i]
            result.append(Point(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t))
        }
        return result
    }
}

/// Ready-made drawings, in trackpad coordinates.
public enum SampleShapes {
    private static func line(_ corners: [(Double, Double)]) -> [Point] {
        // Corners are given in square units; undo the aspect the recognizer applies.
        ShapeRecognizer.resample(corners.map { Point(0.5 + $0.0 * 0.5 / PadGeometry.aspect, 0.25 + $0.1 * 0.5) }, count: 32)
    }
    public static let circle: [Point] = (0...32).map {
        let a = Double.pi / 2 + Double($0) / 32 * 2 * .pi
        return Point(0.5 + 0.25 * cos(a) / PadGeometry.aspect, 0.5 + 0.25 * sin(a))
    }
    public static let tick = line([(0, 0.4), (0.35, 0), (1, 1)])
    public static let zed = line([(0, 1), (1, 1), (0, 0), (1, 0)])

    /// Hands draw these two in many ways. A layout stores only the plain drawing; the others are added when comparing.
    static func variants(of samples: [[Point]]) -> [[Point]] {
        switch samples {
        case [tick]: samples + ticks
        case [zed]: samples + zeds
        default: samples
        }
    }
    private static let ticks = [0.15, 0.3, 0.45].flatMap { turn in [0.25, 0.5, 0.75].map { line([(0, $0), (turn, 0), (1, 1)]) } }
    private static let zeds = [-0.2, 0, 0.2].flatMap { tilt in
        [(-0.1, 0.8), (0, 1), (0, 1.25), (0.2, 0.8), (0.25, 1), (0.3, 1.25)].map { line([(0, 1 - tilt), (1, 1), ($0.0, 0), ($0.1, tilt)]) }
    }
    public static let up = line([(0, 0), (0, 1)])
    public static let down = line([(0, 1), (0, 0)])
    public static let left = line([(1, 0.5), (0, 0.5)])
    public static let right = line([(0, 0.5), (1, 0.5)])
    public static let caret = line([(0, 0), (0.5, 1), (1, 0)])
    public static let ell = line([(0, 1), (0, 0), (0.7, 0)])
}
