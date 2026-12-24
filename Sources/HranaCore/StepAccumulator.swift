/// Turns smooth slider travel into whole steps, for sliders that switch tabs or zoom.
public struct StepAccumulator: Sendable {
    public var stepSize: Double
    private var rest = 0.0
    public init(stepSize: Double) { self.stepSize = stepSize }
    public mutating func add(_ delta: Double) -> Int {
        // Small movements back must count too, or a trembling finger would never complete a step.
        rest += delta
        let steps = Int(rest / stepSize + (rest < 0 ? -1e-9 : 1e-9))
        rest -= Double(steps) * stepSize
        return steps
    }
}
