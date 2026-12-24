import Testing
@testable import HranaCore

private func engine(edges: Set<Edge> = [.left, .right], buttons: Int = 3, draw: Bool = true) -> GestureEngine {
    var e = GestureEngine(geometry: PadGeometry(edges: edges, buttonCount: buttons, drawEnabled: draw))
    e.activate()
    return e
}
private func at(_ x: Double, _ y: Double, id: Int = 1) -> [Contact] { [Contact(id: id, x: x, y: y)] }

@Suite struct EngineTests {
    @Test func inactiveDoesNothing() {
        var e = GestureEngine(geometry: PadGeometry(edges: [.left], buttonCount: 3, drawEnabled: true))
        #expect(e.update(at(0.05, 0.5), time: 0).isEmpty)
        #expect(!e.holdsPointer)
        #expect(e.pressed().swallow == false)
    }

    @Test func sliderTravelAddsUp() {
        var e = engine()
        #expect(e.update(at(0.95, 0.2), time: 0).isEmpty)
        #expect(e.holdsPointer && !e.ownsInput)
        #expect(e.update(at(0.95, 0.22), time: 0.02) == [.sliderBegan(.right)])
        var total = 0.0
        for i in 1...40 {
            for case .sliderMoved(.right, let d) in e.update(at(0.95, 0.22 + Double(i) * 0.01), time: 0.02 + Double(i) * 0.01) { total += d }
        }
        #expect(abs(total - 0.5) < 1e-9)
        #expect(e.ownsInput)
        #expect(e.update([], time: 1) == [.sliderEnded(.right)])
        #expect(!e.holdsPointer)
    }

    @Test func bottomSliderIsHorizontal() {
        var e = engine(edges: [.bottom])
        _ = e.update(at(0.3, 0.05), time: 0)
        #expect(e.update(at(0.35, 0.05), time: 0.1) == [.sliderBegan(.bottom)])
    }

    @Test func tapPressesButtonOnce() {
        var e = engine()
        #expect(e.update(at(0.5, 0.95), time: 0) == [.buttonHover(1)])
        #expect(e.update([], time: 0.1) == [.buttonPressed(1)])
        #expect(e.update([], time: 0.2).isEmpty)
    }

    @Test func physicalPressFiresOnceAndIsSwallowed() {
        var e = engine()
        _ = e.update(at(0.15, 0.95), time: 0)
        let result = e.pressed()
        #expect(result.swallow)
        #expect(result.events == [.buttonPressed(0)])
        #expect(e.update(at(0.15, 0.95), time: 0.1).isEmpty)
        #expect(e.update([], time: 0.2).isEmpty)
    }

    @Test func pressingAgainWithoutLifting() {
        var e = engine()
        _ = e.update(at(0.85, 0.95), time: 0)
        for _ in 0..<3 {
            let result = e.pressed()
            #expect(result.swallow)
            #expect(result.events == [.buttonPressed(2)])
            #expect(e.holdsPointer)
        }
        #expect(e.update([], time: 0.5).isEmpty)
    }

    @Test func hoverFollowsFingerAndLeavingCancels() {
        var e = engine(draw: false)
        _ = e.update(at(0.15, 0.95), time: 0)
        #expect(e.update(at(0.85, 0.95), time: 0.1) == [.buttonHover(2)])
        #expect(e.update(at(0.85, 0.5), time: 0.2) == [.buttonHover(nil)])
        #expect(e.update([], time: 0.3) == [.cancelled])
    }

    @Test func restingOnButtonTooLongDoesNothing() {
        var e = engine()
        _ = e.update(at(0.5, 0.95), time: 0)
        #expect(e.update([], time: 3) == [.cancelled])
    }

    @Test func twoFingersBelongToTheMac() {
        var e = engine()
        let two = [Contact(id: 1, x: 0.4, y: 0.5), Contact(id: 2, x: 0.6, y: 0.5)]
        #expect(e.update(two, time: 0).isEmpty)
        #expect(!e.holdsPointer)
        // Lifting one of them must not start a drawing.
        #expect(e.update(at(0.4, 0.5), time: 0.1).isEmpty)
        #expect(!e.holdsPointer)
        #expect(e.update([], time: 0.2).isEmpty)
        _ = e.update(at(0.4, 0.5), time: 0.3)
        #expect(e.holdsPointer)
    }

    @Test func lateSecondFingerCancelsBeforeEngaging() {
        var e = engine()
        _ = e.update(at(0.5, 0.5), time: 0)
        #expect(e.update(at(0.5, 0.5) + at(0.7, 0.5, id: 2), time: 0.05) == [.cancelled])
        #expect(!e.holdsPointer)
    }

    @Test func palmDoesNotStopARunningSlider() {
        var e = engine()
        _ = e.update(at(0.95, 0.2), time: 0)
        _ = e.update(at(0.95, 0.3), time: 0.3)
        let events = e.update(at(0.95, 0.4) + at(0.5, 0.1, id: 2), time: 0.4)
        #expect(events.count == 1)
        #expect(e.holdsPointer)
    }

    @Test func middleTapPassesThrough() {
        var e = engine()
        _ = e.update(at(0.5, 0.5), time: 0)
        let result = e.pressed()
        #expect(!result.swallow)
        #expect(!e.holdsPointer)
    }

    @Test func drawing() {
        var e = engine()
        _ = e.update(at(0.3, 0.3), time: 0)
        _ = e.update(at(0.4, 0.4), time: 0.1)
        #expect(e.pressed().swallow)
        guard case .strokeEnded(let path)? = e.update([], time: 0.2).first else { Issue.record("no stroke"); return }
        #expect(path.count == 2)
    }

    @Test func swipeFromEdgeInwardsIsADrawing() {
        var e = engine()
        _ = e.update(at(0.05, 0.5), time: 0)
        #expect(e.update(at(0.12, 0.505), time: 0.1).count == 1)
        guard case .strokeEnded? = e.update([], time: 0.2).first else { Issue.record("no stroke"); return }
    }

    @Test func drawingMayStartInTheButtons() {
        var e = engine(), path: [Point] = []
        let big = SampleShapes.circle.map { Point(0.5 + ($0.x - 0.5) * 1.5, 0.5 + ($0.y - 0.5) * 1.5) }
        for (i, p) in big.enumerated() { _ = e.update(at(p.x, p.y), time: Double(i) * 0.02) }
        for case .strokeEnded(let p) in e.update([], time: 0.7) { path = p }
        #expect(ShapeRecognizer.match(path, in: [(id: 1, samples: [SampleShapes.circle])]) != nil)
    }

    @Test func fingerRestingBeforeTheKey() {
        for (x, y, starts) in [(0.5, 0.95, false), (0.5, 0.5, false), (0.95, 0.5, true)] {
            var e = GestureEngine(geometry: PadGeometry(edges: [.left, .right], buttonCount: 3, drawEnabled: true))
            _ = e.update(at(x, y), time: 0)
            e.activate()
            _ = e.update(at(x, y), time: 0.1)
            #expect(e.holdsPointer == starts)
            #expect(!e.update([], time: 0.2).contains(.buttonPressed(1)))
            _ = e.update(at(x, y), time: 0.3)
            #expect(e.holdsPointer)
        }
    }

    @Test func fingerWithNewNumberGoesOn() {
        var e = engine()
        _ = e.update(at(0.5, 0.95), time: 0)
        #expect(e.update(at(0.505, 0.95, id: 2), time: 0.1).isEmpty)
        #expect(e.update([], time: 0.2) == [.buttonPressed(1)])
    }

    @Test func slantedStrokeFromTheEdgeIsADrawing() {
        var e = engine()
        for i in 0...10 { _ = e.update(at(0.05 + Double(i) * 0.02, 0.5 + Double(i) * 0.02), time: Double(i) * 0.01) }
        guard case .strokeEnded? = e.update([], time: 0.2).first else { Issue.record("no stroke"); return }
    }

    @Test func keyMayGoUpJustBeforeTheFinger() {
        var e = engine()
        _ = e.update(at(0.4, 0.4), time: 0)
        _ = e.update(at(0.5, 0.5), time: 0.1)
        guard case .strokeEnded? = e.deactivate(finishing: true, time: 0.2).first else { Issue.record("no stroke"); return }
        _ = e.update([], time: 0.3)
        e.activate()
        _ = e.update(at(0.5, 0.95), time: 1)
        #expect(e.deactivate(finishing: true, time: 1.1) == [.buttonPressed(1)])
        _ = e.update([], time: 1.2)
        e.activate()
        _ = e.update(at(0.5, 0.95), time: 2)
        #expect(e.deactivate(finishing: true, time: 2.6) == [.cancelled])
    }

    @Test func releasingKeyEndsSliderAndDropsDrawing() {
        var e = engine()
        _ = e.update(at(0.95, 0.2), time: 0)
        _ = e.update(at(0.95, 0.3), time: 0.1)
        #expect(e.deactivate() == [.sliderEnded(.right)])
        #expect(!e.holdsPointer)
        _ = e.update([], time: 0.5)
        e.activate()
        _ = e.update(at(0.4, 0.4), time: 1)
        _ = e.update(at(0.5, 0.5), time: 1.1)
        #expect(e.deactivate() == [.cancelled])
    }

    @Test func disabledPartsStayTheMacs() {
        var e = engine(edges: [], buttons: 0, draw: false)
        for p in [(0.02, 0.5), (0.98, 0.5), (0.5, 0.98), (0.5, 0.5)] {
            _ = e.update(at(p.0, p.1), time: 0)
            #expect(!e.holdsPointer)
            _ = e.update([], time: 0.1)
        }
    }

    @Test func buttonsFillTheSpaceBetweenSliders() {
        let g = PadGeometry(edges: [.left, .right], buttonCount: 8, drawEnabled: true)
        #expect(g.zone(at: Point(0.101, 0.99)) == .button(0))
        #expect(g.zone(at: Point(0.899, 0.99)) == .button(7))
        #expect(g.zone(at: Point(0.05, 0.99)) == .slider(.left))
    }

    @Test func steps() {
        var s = StepAccumulator(stepSize: 0.1)
        #expect(s.add(0.25) == 2)
        #expect(s.add(0.06) == 1)
        #expect(s.add(-0.05) == 0)
        #expect(s.add(-0.06) == -1)
        var exact = StepAccumulator(stepSize: 0.1)
        #expect(exact.add(0.3) == 3)
    }

    @Test func tremblingFingerStillSteps() {
        var rng = SplitMix(state: 5), s = StepAccumulator(stepSize: 0.12), total = 0, last = 0.0
        for i in 1...1000 {
            let position = Double(i) * 0.001 + Double.random(in: -0.003...0.003, using: &rng)
            total += s.add(position - last)
            last = position
        }
        #expect(total == 8)
    }
}
