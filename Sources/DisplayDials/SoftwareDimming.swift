import AppKit

/// Retarget from the last displayed frame, accumulating key repeats against the destination.
struct BrightnessTransition {
    private(set) var steps = 0
    private(set) var level = 1.0
    private var startLevel = 1.0
    private var startTime = 0.0
    static let duration = 0.16

    mutating func adjust(_ delta: Int, at time: TimeInterval) -> Bool {
        let next = min(16, max(0, steps - delta))
        guard next != steps else { return false }
        steps = next
        startLevel = level
        startTime = time
        return true
    }

    mutating func advance(at time: TimeInterval) -> Bool {
        let target = 1 - Double(steps) / 16
        let progress = min(1, max(0, (time - startTime) / Self.duration))
        let remaining = 1 - progress
        level = target + (startLevel - target) * remaining * remaining
        return progress >= 1
    }
}

struct GammaTable: Equatable {
    let red: [Float]
    let green: [Float]
    let blue: [Float]

    static func read(_ id: CGDirectDisplayID) -> GammaTable? {
        let capacity = CGDisplayGammaTableCapacity(id)
        guard capacity > 1, capacity <= 65536 else { return nil }
        var count: UInt32 = 0
        var r = [Float](repeating: 0, count: Int(capacity)), g = r, b = r
        guard CGGetDisplayTransferByTable(id, capacity, &r, &g, &b, &count) == .success,
              count > 1, count <= capacity else { return nil }
        return GammaTable(red: Array(r.prefix(Int(count))), green: Array(g.prefix(Int(count))),
                          blue: Array(b.prefix(Int(count))))
    }

    var usable: Bool {
        [red, green, blue].allSatisfy { channel in
            channel.allSatisfy(\.isFinite) && (channel.last ?? 0) > 0
        }
    }

    // Some displays round samples when reading back a table. A larger difference
    // indicates an external change, which we must preserve.
    func matches(_ other: GammaTable?) -> Bool {
        guard let other else { return false }
        func close(_ a: [Float], _ b: [Float]) -> Bool {
            a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) <= 1.0 / 1023 }
        }
        return close(red, other.red) && close(green, other.green) && close(blue, other.blue)
    }

    func scaled(to level: Double) -> GammaTable {
        let factor = Float(level)
        return GammaTable(red: red.map { $0 * factor }, green: green.map { $0 * factor },
                          blue: blue.map { $0 * factor })
    }

    func apply(to id: CGDirectDisplayID) -> Bool {
        CGSetDisplayTransferByTable(id, UInt32(red.count), red, green, blue) == .success
    }
}

/// Scale the original per-display transfer table so the cursor follows the same fade.
/// A window is a last resort for HDR and displays that reject color-table control.
@MainActor
final class SoftwareDimming: NSObject {
    private let id: CGDirectDisplayID
    private var transition = BrightnessTransition()
    private var original: GammaTable?
    private var applied: GammaTable?
    private var shade: NSWindow?
    private var stopClock: (() -> Void)?

    var isDimmed: Bool { transition.steps > 0 || applied != nil || shade != nil }
    var usesGamma: Bool { applied != nil }

    init(id: CGDirectDisplayID) { self.id = id }

    func adjust(_ delta: Int) {
        guard let screen = NSScreen.screens.first(where: { $0.externalBrightnessID == id }) else { return }
        guard transition.adjust(delta, at: CACurrentMediaTime()) else { return }
        // A running display link will pick up the new target on its next frame.
        guard stopClock == nil else { return }
        if let applied, !applied.matches(GammaTable.read(id)) {
            // Another utility or a profile change replaced our table.
            original = nil
            self.applied = nil
        }
        if original == nil, shade == nil, screen.maximumExtendedDynamicRangeColorComponentValue <= 1,
           let table = GammaTable.read(id), table.usable {
            original = table
        }
        if #available(macOS 14.0, *) {
            let link = screen.displayLink(target: self, selector: #selector(frame))
            link.add(to: .main, forMode: .common)
            stopClock = { link.invalidate() }
        } else {
            let timer = Timer(timeInterval: 1.0 / 60, target: self, selector: #selector(frame),
                              userInfo: nil, repeats: true)
            RunLoop.main.add(timer, forMode: .common)
            stopClock = { timer.invalidate() }
        }
    }

    @objc private func frame() {
        guard let screen = NSScreen.screens.first(where: { $0.externalBrightnessID == id }) else {
            reset()
            return
        }
        let done = transition.advance(at: CACurrentMediaTime())
        if done {
            stopClock?()
            stopClock = nil
            if transition.steps == 0 {
                reset()
                return
            }
        }
        if let original {
            let table = original.scaled(to: transition.level)
            if table.apply(to: id) {
                applied = table
                return
            }
            restoreGamma()
        }
        if shade == nil {
            let window = NSWindow(contentRect: screen.frame, styleMask: .borderless,
                                  backing: .buffered, defer: false)
            window.backgroundColor = .black
            window.isOpaque = false
            window.ignoresMouseEvents = true
            window.hasShadow = false
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.setFrame(screen.frame, display: false)
            shade = window
        }
        shade?.alphaValue = 1 - transition.level
        shade?.orderFrontRegardless()
    }

    private func restoreGamma() {
        // Never reset all displays or overwrite a table installed by another app.
        if let original, let applied, CGDisplayIsOnline(id) != 0, applied.matches(GammaTable.read(id)) {
            _ = original.apply(to: id)
        }
        original = nil
        applied = nil
    }

    func reset() {
        stopClock?()
        stopClock = nil
        restoreGamma()
        shade?.orderOut(nil)
        shade = nil
        transition = BrightnessTransition()
    }
}
