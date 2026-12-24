import Foundation

public struct Point: Codable, Hashable, Sendable {
    public var x, y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    public func distance(to other: Point) -> Double { hypot(x - other.x, y - other.y) }
}

/// One finger on the trackpad. Coordinates run 0...1 from the bottom left.
public struct Contact: Equatable, Sendable {
    public var id: Int
    public var position: Point
    public init(id: Int, x: Double, y: Double) { self.id = id; position = Point(x, y) }
}

public enum Edge: String, Codable, CaseIterable, Sendable { case left, right, bottom }

public enum Zone: Equatable, Sendable {
    case slider(Edge)
    case button(Int)
    case draw
}

/// Where the parts of the pad are.
public struct PadGeometry: Equatable, Sendable {
    /// Trackpad width divided by its height.
    public static let aspect = 1.6

    public var edges: Set<Edge>
    public var buttonCount: Int
    public var drawEnabled: Bool
    public var sideWidth = 0.10
    public var topHeight = 0.18
    public var bottomHeight = 0.14

    public init(edges: Set<Edge>, buttonCount: Int, drawEnabled: Bool) {
        self.edges = edges
        self.buttonCount = max(0, buttonCount)
        self.drawEnabled = drawEnabled
    }

    /// Horizontal span shared by the buttons and the bottom slider.
    public var innerX: ClosedRange<Double> {
        (edges.contains(.left) ? sideWidth : 0)...(edges.contains(.right) ? 1 - sideWidth : 1)
    }

    public func buttonIndex(x: Double) -> Int? {
        guard buttonCount > 0 else { return nil }
        let span = innerX
        let t = (x - span.lowerBound) / (span.upperBound - span.lowerBound)
        return min(buttonCount - 1, max(0, Int(floor(t * Double(buttonCount)))))
    }

    public func zone(at p: Point) -> Zone? {
        if edges.contains(.left), p.x < sideWidth { return .slider(.left) }
        if edges.contains(.right), p.x > 1 - sideWidth { return .slider(.right) }
        if buttonCount > 0, p.y > 1 - topHeight, let i = buttonIndex(x: p.x) { return .button(i) }
        if edges.contains(.bottom), p.y < bottomHeight { return .slider(.bottom) }
        return drawEnabled ? .draw : nil
    }
}
