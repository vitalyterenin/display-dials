import AppKit

/// One in-flight hardware transaction per screen. Accumulate repeats while the bus is busy.
@MainActor
final class ExternalBrightness {
    private let id: CGDirectDisplayID
    private let hardware: @Sendable (CGDirectDisplayID, Int) -> Bool
    private var pending = 0
    private var work: Task<Void, Never>?
    private var softwareOnly = false
    let dimming: SoftwareDimming

    init(id: CGDirectDisplayID,
         hardware: @escaping @Sendable (CGDirectDisplayID, Int) -> Bool = DisplayBrightness.adjust) {
        self.id = id
        dimming = SoftwareDimming(id: id)
        self.hardware = hardware
    }

    func adjust(_ steps: Int) {
        if softwareOnly {
            dimming.adjust(steps)
            return
        }
        pending = min(32, max(-32, pending + steps))
        guard work == nil, pending != 0 else { return }
        let delta = pending
        pending = 0
        work = Task.detached(priority: .userInitiated) { [weak self, hardware, id] in
            guard !Task.isCancelled else { return }
            let success = hardware(id, delta)
            guard !Task.isCancelled else { return }
            await self?.finish(success: success, steps: delta)
        }
    }

    private func finish(success: Bool, steps: Int) {
        guard work != nil else { return }
        work = nil
        if !success {
            // Avoid repeating a failed DDC probe on every excursion from full brightness.
            softwareOnly = true
            dimming.adjust(steps)
        }
        let next = pending
        pending = 0
        if next != 0 { adjust(next) }
    }

    func reset() {
        work?.cancel()
        work = nil
        pending = 0
        softwareOnly = false
        dimming.reset()
    }
}
