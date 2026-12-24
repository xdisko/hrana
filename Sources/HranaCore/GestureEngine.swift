import Foundation

public enum PadEvent: Equatable, Sendable {
    case sliderBegan(Edge)
    case sliderMoved(Edge, delta: Double)
    case sliderEnded(Edge)
    case buttonHover(Int?)
    case buttonPressed(Int)
    case strokeMoved([Point])
    case strokeEnded([Point])
    case cancelled
}

/// Turns raw finger positions into pad events. Knows nothing about macOS, so it can be tested on its own.
public struct GestureEngine {
    public var geometry: PadGeometry
    /// Finger travel, as a fraction of the pad, that moves a slider from empty to full.
    public var fullTravel = 0.8

    /// True while the pointer must stay still.
    public var holdsPointer: Bool { gesture != nil }
    /// True while a click or scroll belongs to the pad and not to the Mac.
    public var ownsInput: Bool {
        guard let g = gesture else { return false }
        if case .button = g.zone { return true }
        return g.engaged
    }
    public private(set) var isActive = false

    private struct Gesture {
        var id: Int
        var zone: Zone
        var start: Point
        var last: Point
        var startTime: Double
        /// Where the finger is now.
        var position: Point
        var engaged = false
        var hover: Int?
        /// A button was already pressed by a click, so lifting the finger must not press it again.
        var clicked = false
        var path: [Point]
    }
    private var gesture: Gesture?
    /// Set after a gesture is refused or finished; clears once every finger is lifted.
    private var blocked = false
    /// A finger was on the pad before the key went down. It was probably moving the pointer.
    private var resting = false

    private static let sliderThreshold = 0.015
    private static let drawThreshold = 0.035
    private static let secondFingerGrace = 0.12
    private static let maxPressTime = 1.0
    private static let maxTapTime = 0.4

    public init(geometry: PadGeometry) { self.geometry = geometry }

    public mutating func activate() {
        guard !isActive else { return }
        isActive = true
        gesture = nil
        blocked = false
    }

    /// The key was released or something else was pressed. With `finishing`, a drawing or a quick tap
    /// still counts: the key often goes up a moment before the finger.
    public mutating func deactivate(finishing: Bool = false, time: Double = 0) -> [PadEvent] {
        guard isActive else { return [] }
        isActive = false
        resting = gesture != nil || blocked
        if finishing, let g = gesture {
            var finished = false
            switch g.zone {
            case .draw: finished = g.engaged
            case .button: finished = !g.clicked && g.hover != nil && time - g.startTime <= Self.maxTapTime
            case .slider: break
            }
            if finished {
                gesture = nil
                return finish(g, time: time)
            }
        }
        return cancel()
    }

    public mutating func cancel() -> [PadEvent] {
        blocked = true
        guard let g = gesture else { return [] }
        gesture = nil
        if case .slider(let edge) = g.zone, g.engaged { return [.sliderEnded(edge)] }
        return [.cancelled]
    }

    public mutating func update(_ contacts: [Contact], time: Double) -> [PadEvent] {
        guard isActive else {
            resting = !contacts.isEmpty
            return []
        }

        guard var g = gesture else {
            if contacts.isEmpty { blocked = false; resting = false; return [] }
            guard !blocked else { return [] }
            guard contacts.count == 1, let zone = geometry.zone(at: contacts[0].position) else {
                blocked = true
                return []
            }
            // Resting on an edge and then pressing the key is a fair way to start a slider, but not a button.
            if resting {
                guard case .slider = zone else { blocked = true; return [] }
            }
            let p = contacts[0].position
            var new = Gesture(id: contacts[0].id, zone: zone, start: p, last: p, startTime: time, position: p, path: [p])
            defer { gesture = new }
            if case .button(let i) = zone { new.hover = i; return [.buttonHover(i)] }
            return []
        }

        // Two fingers belong to the Mac, unless a one-finger gesture was already well under way.
        if contacts.count > 1, !g.engaged || time - g.startTime < Self.secondFingerGrace {
            return cancel()
        }
        // The driver sometimes loses a finger and finds it again under a new number.
        if contacts.count == 1, contacts[0].id != g.id, contacts[0].position.distance(to: g.position) < 0.06 { g.id = contacts[0].id }
        guard let p = contacts.first(where: { $0.id == g.id })?.position else {
            gesture = nil
            blocked = !contacts.isEmpty
            return finish(g, time: time)
        }

        g.position = p
        var events: [PadEvent] = []
        switch g.zone {
        case .slider(let edge):
            let horizontal = edge == .bottom
            func along(_ q: Point) -> Double { horizontal ? q.x : q.y }
            func across(_ q: Point) -> Double { horizontal ? q.y / PadGeometry.aspect : q.x * PadGeometry.aspect }
            if !g.engaged {
                let forward = abs(along(p) - along(g.start)), sideways = abs(across(p) - across(g.start))
                if forward >= Self.sliderThreshold, forward > sideways {
                    g.engaged = true
                    g.last = p
                    events.append(.sliderBegan(edge))
                } else if sideways > 0.06 {
                    // Moving away from the edge: this is a drawing that happened to start there.
                    guard geometry.drawEnabled else { return cancel() }
                    g.zone = .draw
                    g.engaged = true
                    g.path = [g.start, p]
                    events.append(.strokeMoved(g.path))
                }
            } else {
                let delta = (along(p) - along(g.last)) / fullTravel
                if delta != 0 { events.append(.sliderMoved(edge, delta: delta)) }
                g.last = p
            }
        case .button:
            let inside = p.y > 1 - geometry.topHeight - 0.05
            extend(&g.path, to: p)
            if !inside, !g.clicked, geometry.drawEnabled {
                // Moving down out of the buttons: a drawing that happened to start there.
                g.zone = .draw
                g.engaged = true
                g.hover = nil
                events.append(.strokeMoved(g.path))
                break
            }
            let hover = inside ? geometry.buttonIndex(x: p.x) : nil
            if hover != g.hover {
                g.hover = hover
                events.append(.buttonHover(hover))
            }
        case .draw:
            extend(&g.path, to: p)
            if !g.engaged, g.start.distance(to: p) >= Self.drawThreshold { g.engaged = true }
            if g.engaged { events.append(.strokeMoved(g.path)) }
        }
        gesture = g
        return events
    }

    /// The trackpad was pressed down. Returns whether the click belongs to the pad.
    public mutating func pressed() -> (swallow: Bool, events: [PadEvent]) {
        guard isActive, let g = gesture else { return (false, []) }
        if case .button = g.zone {
            // The finger may stay and press again, e.g. to skip several tracks.
            gesture?.clicked = true
            return (true, g.hover.map { [.buttonPressed($0)] } ?? [])
        }
        if g.engaged { return (true, []) }
        // A click without movement is the Mac's own click; so is a drag that follows it.
        return (false, cancel())
    }

    /// Skips tiny movements: a finger held still trembles, and that would add length to the drawing.
    private func extend(_ path: inout [Point], to p: Point) {
        if path.last.map({ $0.distance(to: p) > 0.008 }) ?? true { path.append(p) }
    }

    private func finish(_ g: Gesture, time: Double) -> [PadEvent] {
        switch g.zone {
        case .slider(let edge):
            return [g.engaged ? .sliderEnded(edge) : .cancelled]
        case .button:
            if g.clicked { return [] }
            if let hover = g.hover, time - g.startTime <= Self.maxPressTime { return [.buttonPressed(hover)] }
            return [.cancelled]
        case .draw:
            return [g.engaged ? .strokeEnded(g.path) : .cancelled]
        }
    }
}
