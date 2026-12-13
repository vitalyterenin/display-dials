import AppKit
import Testing
@testable import DisplayDials

@MainActor
struct BrightnessTests {
    private func media(_ code: Int, state: Int = 10, repeatKey: Bool = false, subtype: Int16 = 8) -> NSEvent {
        NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, subtype: subtype,
            data1: (code << 16) | (state << 8) | (repeatKey ? 1 : 0), data2: -1)!
    }

    @Test func onlyBrightnessMediaKeysAreHandled() throws {
        #expect(BrightnessKey(media(2))?.step == 1)
        #expect(BrightnessKey(media(3))?.step == -1)
        #expect(BrightnessKey(media(0)) == nil)
        #expect(BrightnessKey(media(2, state: 9)) == nil)
        #expect(BrightnessKey(media(2, subtype: 7)) == nil)
        let f1 = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
            isARepeat: false, keyCode: 122))
        #expect(BrightnessKey(f1) == nil)
    }

    @Test func routesEachRepeatToPointerAndPairsReleases() throws {
        var router = BrightnessRouter()
        var ids: [UInt32] = []
        func route(_ event: NSEvent, _ screen: UInt32?, _ flags: NSEvent.ModifierFlags = []) -> Bool {
            router.handle(BrightnessKey(event)!, modifiers: flags, externalID: screen) { id, delta in
                #expect(delta == -1)
                ids.append(id)
            }
        }
        #expect(!route(media(3), nil))
        #expect(!route(media(3, state: 11), 32))
        #expect(!route(media(3), 32, .option))
        #expect(!route(media(3, repeatKey: true), 32))
        #expect(route(media(3), 32))
        #expect(route(media(3, repeatKey: true), 41))
        #expect(route(media(3, state: 11), nil))
        #expect(!route(media(3), nil))
        #expect(route(media(3, repeatKey: true), 41))
        #expect(!route(media(3, repeatKey: true), nil))
        #expect(!route(media(3, state: 11), 41))
        #expect(ids == [32, 41, 41])
    }

    @Test func matchPortExactly() {
        let proxy = "IOService:/dcpext0/abc/dispext0:dcpav-service-epic:0/DCPAVServiceProxy"
        #expect(DDCMonitor.matches(location: "IOService:/dispext0@123/IOMobileFramebufferShim", proxy: proxy))
        #expect(!DDCMonitor.matches(location: "IOService:/dispext1@123/IOMobileFramebufferShim", proxy: proxy))
        #expect(!DDCMonitor.matches(location: "", proxy: proxy))
    }

    @Test func verifyDDCPacketsAndClampToMonitorRange() throws {
        var bytes: [UInt8] = [0x6e, 0x88, 2, 0, 0x10, 0, 1, 0, 0, 128]
        bytes.append(bytes.reduce(0x50, ^))
        let level = try #require(DDCMonitor.decode(bytes))
        #expect(level.adjusted(by: 1) == 144)
        #expect(level.adjusted(by: 32) == 256)
        #expect(level.adjusted(by: -32) == 0)
        bytes[1] = 0x51
        #expect(DDCMonitor.decode(bytes) == level)
        bytes[9] = 37
        #expect(DDCMonitor.decode(bytes) == nil)
        bytes[4] = 0x12
        bytes[10] = bytes.prefix(10).reduce(0x50, ^)
        #expect(DDCMonitor.decode(bytes) == nil)
        #expect(DDCMonitor.decode([]) == nil)
        #expect(BrightnessLevel(current: 0, maximum: 5).adjusted(by: 1) == 1)
    }

    @Test func softwareFadeRetargetsFromDisplayedLevelWithoutJumping() {
        var fade = BrightnessTransition()
        func adjust(_ steps: Int, at time: Double) -> Bool { fade.adjust(steps, at: time) }
        func advance(at time: Double) -> Bool { fade.advance(at: time) }
        #expect(adjust(-1, at: 0))
        #expect(!advance(at: 0.05))
        #expect(fade.level < 1 && fade.level > 15.0 / 16)
        let first = fade.level
        #expect(adjust(-1, at: 0.05))
        #expect(fade.steps == 2 && fade.level == first)
        #expect(!advance(at: 0.09))
        let second = fade.level
        #expect(second < first)
        #expect(adjust(2, at: 0.09))
        #expect(fade.level == second)
        #expect(!advance(at: 0.11))
        #expect(fade.level > second && fade.level < 1)
        #expect(advance(at: 0.30))
        #expect(fade.level == 1)
    }

    @Test func fadeReachesBlackAndDoesNotRestartOnExcessRepeats() {
        var fade = BrightnessTransition()
        func adjust(_ steps: Int, at time: Double) -> Bool { fade.adjust(steps, at: time) }
        func advance(at time: Double) -> Bool { fade.advance(at: time) }
        #expect(adjust(-32, at: 0))
        #expect(!adjust(-1, at: 0.1))
        #expect(advance(at: BrightnessTransition.duration))
        #expect(fade.level == 0)
        #expect(adjust(1, at: 1))
        #expect(advance(at: 1.2))
        #expect(fade.level == 1.0 / 16)
    }

    @Test func gammaPreservesCalibrationAndRecognizesReplacementTables() {
        let table = GammaTable(red: [0, 0.3, 1], green: [0, 0.2, 0.9], blue: [0, 0.1, 0.8])
        let half = table.scaled(to: 0.5)
        #expect(half == GammaTable(red: [0, 0.15, 0.5], green: [0, 0.1, 0.45], blue: [0, 0.05, 0.4]))
        let black = table.scaled(to: 0)
        #expect(!black.usable)
        #expect(black.red + black.green + black.blue == Array(repeating: Float(0), count: 9))
        #expect(table.scaled(to: 1) == table)
        #expect(half.matches(table.scaled(to: 0.5001)))
        #expect(!half.matches(table))
        #expect(!half.matches(nil))
    }
}
