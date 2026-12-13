import AppKit
import IOKit.hidsystem

struct BrightnessKey: Equatable {
    let code: Int
    let isDown: Bool
    let isRepeat: Bool
    var step: Int { code == NX_KEYTYPE_BRIGHTNESS_UP ? 1 : -1 }

    init?(_ event: NSEvent) {
        guard event.type == .systemDefined, event.subtype.rawValue == NX_SUBTYPE_AUX_CONTROL_BUTTONS else { return nil }
        code = event.data1 >> 16
        guard code == NX_KEYTYPE_BRIGHTNESS_UP || code == NX_KEYTYPE_BRIGHTNESS_DOWN else { return nil }
        let state = (event.data1 >> 8) & 0xff
        guard state == NX_KEYDOWN || state == NX_KEYUP else { return nil }
        isDown = state == NX_KEYDOWN
        isRepeat = event.data1 & 1 != 0
    }
}

struct BrightnessRouter {
    // Send the release to macOS if it received any part of the press.
    private var captured: Set<Int> = []
    private var modified: Set<Int> = []

    mutating func handle(_ key: BrightnessKey, modifiers: NSEvent.ModifierFlags,
                         externalID: CGDirectDisplayID?, adjust: (CGDirectDisplayID, Int) -> Void) -> Bool {
        if !key.isDown {
            modified.remove(key.code)
            return captured.remove(key.code) != nil
        }
        if !key.isRepeat {
            captured.insert(key.code)
            modified.remove(key.code)
        }
        if !modifiers.intersection([.command, .control, .option, .shift]).isEmpty {
            modified.insert(key.code)
        }
        guard !modified.contains(key.code), let externalID else {
            captured.remove(key.code)
            return false
        }
        adjust(externalID, key.step)
        return true
    }
}

@MainActor
final class BrightnessKeys: NSObject {
    private var tap: CFMachPort?
    private var router = BrightnessRouter()
    private var displays: [CGDirectDisplayID: ExternalBrightness] = [:]
    private static let disabledKey = "BrightnessKeysDisabled"
    var enabled: Bool { !UserDefaults.standard.bool(forKey: Self.disabledKey) }
    var active: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }
    var dimmedCount: Int { displays.values.filter { $0.dimming.isDimmed }.count }

    var gammaCount: Int { displays.values.filter { $0.dimming.usesGamma }.count }

    func start() {
        NotificationCenter.default.addObserver(self, selector: #selector(resetDisplays),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(retry),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        retry()
    }

    @objc func retry() {
        guard enabled, !active, AXIsProcessTrusted() else { return }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: true)
            return
        }
        // Subscribe only to system-defined events. Ordinary key presses never enter the tap.
        let mask: CGEventMask = 1 << NSEvent.EventType.systemDefined.rawValue
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, context in
                guard let context else { return .passUnretained(event) }
                let handled = MainActor.assumeIsolated {
                    let keys = Unmanaged<BrightnessKeys>.fromOpaque(context).takeUnretainedValue()
                    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                        keys.router = BrightnessRouter()
                        keys.retry()
                        return false
                    }
                    guard let nsEvent = NSEvent(cgEvent: event) else { return false }
                    return keys.handle(nsEvent, at: NSEvent.mouseLocation)
                }
                return handled ? nil : .passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        tap = port
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    func handle(_ event: NSEvent, at point: CGPoint) -> Bool {
        guard let key = BrightnessKey(event) else { return false }
        let screen = NSScreen.screens.first { $0.frame.contains(point) }
        let id = screen?.externalBrightnessID
        return router.handle(key, modifiers: event.modifierFlags, externalID: id) { id, step in
            let display = displays[id] ?? ExternalBrightness(id: id)
            displays[id] = display
            display.adjust(step)
        }
    }

    func setEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(!enabled, forKey: Self.disabledKey)
        if enabled { retry() } else { removeTap() }
    }

    func stop() {
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        removeTap()
    }

    private func removeTap() {
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        router = BrightnessRouter()
        resetDisplays()
    }

    @objc private func resetDisplays() {
        for display in displays.values { display.reset() }
        displays.removeAll()
    }
}

extension NSScreen {
    var externalBrightnessID: CGDirectDisplayID? {
        guard let id = deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID,
              CGDisplayIsBuiltin(id) == 0, CGDisplayIsInMirrorSet(id) == 0 else { return nil }
        return id
    }
}
