import AppKit
import CMultitouch
import HranaCore

/// Delivers finger positions on the main thread and keeps up with trackpads coming and going.
@MainActor
final class Trackpad {
    static let shared = Trackpad()
    var onFrame: ((UInt64, [Contact], Double) -> Void)?
    /// The devices were opened again, so a gesture in progress will not get its end.
    var onRestart: (() -> Void)?
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var isStarted = false
    /// The driver may block while a device is going away; that must not stop the app.
    private nonisolated static let queue = DispatchQueue(label: "local.hrana.trackpad", qos: .userInteractive)

    func start() {
        guard !isStarted else { return }
        isStarted = true
        restart()
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            // The driver needs a moment after sleep before it lists its devices again.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { MainActor.assumeIsolated { Trackpad.shared.restart() } }
        }
        let timer = Timer(timeInterval: 5, repeats: true) { _ in
            Self.queue.async {
                guard HRTrackpadsChanged() else { return }
                DispatchQueue.main.async { MainActor.assumeIsolated { Trackpad.shared.restart() } }
            }
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func restart() {
        guard isStarted else { return }
        onRestart?()
        Self.queue.async {
            _ = HRTrackpadsStart { device, contacts, count in
                // Called on the driver's thread. 3 and 4 are the states with a finger really on the glass.
                var fingers: [Contact] = []
                if let contacts, count > 0 {
                    for c in UnsafeBufferPointer(start: contacts, count: Int(count)) where c.state == 3 || c.state == 4 {
                        fingers.append(Contact(id: Int(c.identifier), x: Double(c.normalized.position.x), y: Double(c.normalized.position.y)))
                    }
                }
                let time = ProcessInfo.processInfo.systemUptime
                DispatchQueue.main.async { MainActor.assumeIsolated { Trackpad.shared.onFrame?(device, fingers, time) } }
            }
        }
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        timer?.invalidate()
        timer = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        Self.queue.async { HRTrackpadsStop() }
    }

    /// 3 is a light tick, 6 a stronger one.
    func tick(_ device: UInt64?, strong: Bool = false) {
        Self.queue.async {
            if let device, HRTrackpadTick(device, strong ? 6 : 3) { return }
            DispatchQueue.main.async {
                NSHapticFeedbackManager.defaultPerformer.perform(strong ? .levelChange : .alignment, performanceTime: .now)
            }
        }
    }
}
