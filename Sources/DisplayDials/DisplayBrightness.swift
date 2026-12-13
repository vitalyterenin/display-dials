import CoreGraphics
import Foundation
import IOKit

struct BrightnessLevel: Equatable {
    let current: Int
    let maximum: Int

    func adjusted(by steps: Int) -> Int {
        let increment = max(1, Int((Double(maximum) / 16).rounded()))
        return min(maximum, max(0, current + steps * increment))
    }
}

/// Access private entry points only when present. The display work runs off the event tap.
private func symbol<T>(_ framework: String, _ name: String, as type: T.Type) -> T? {
    guard let library = dlopen(framework, RTLD_LAZY), let address = dlsym(library, name) else { return nil }
    return unsafeBitCast(address, to: T.self)
}

enum DisplayBrightness {
    private static let services = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
    private static let get = symbol(services, "DisplayServicesGetBrightness",
                                    as: (@convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32).self)
    private static let set = symbol(services, "DisplayServicesSetBrightness",
                                    as: (@convention(c) (UInt32, Float) -> Int32).self)

    static func nativeLevel(_ id: CGDirectDisplayID) -> Float? {
        var value: Float = 0
        guard let get, get(id, &value) == 0, (0...1).contains(value) else { return nil }
        return value
    }

    static func adjust(_ id: CGDirectDisplayID, steps: Int) -> Bool {
        guard CGDisplayIsActive(id) != 0, CGDisplayIsBuiltin(id) == 0,
              CGDisplayIsInMirrorSet(id) == 0 else { return false }
        if let value = nativeLevel(id), let set {
            guard !Task.isCancelled else { return false }
            return set(id, min(1, max(0, value + Float(steps) / 16))) == 0
        }
        guard let monitor = DDCMonitor(id), let level = monitor.read() else { return false }
        let target = level.adjusted(by: steps)
        return target == level.current || monitor.write(target)
    }
}

/// DDC/CI luminance (VCP 0x10) over Apple Silicon's IOAVService.
/// Packet transport adapted from AppleSiliconDDC (see THIRD_PARTY_NOTICES.md).
struct DDCMonitor {
    private typealias Transfer = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> Int32
    private static let iokit = "/System/Library/Frameworks/IOKit.framework/IOKit"
    private static let send = symbol(iokit, "IOAVServiceWriteI2C", as: Transfer.self)
    private static let receive = symbol(iokit, "IOAVServiceReadI2C", as: Transfer.self)
    private static let create = symbol(iokit, "IOAVServiceCreateWithService",
        as: (@convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?).self)
    private static let info = symbol("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay",
        "CoreDisplay_DisplayCreateInfoDictionary", as: (@convention(c) (UInt32) -> Unmanaged<CFDictionary>?).self)

    private let service: CFTypeRef
    private let id: CGDirectDisplayID

    // The framebuffer and its DCP proxy belong to separate IORegistry branches.
    // Match the exact port node (e.g. dispext0), never the order or model name.
    static func matches(location: String, proxy: String) -> Bool {
        let parts = location.split(separator: "/")
        guard parts.count >= 2, let port = parts.dropLast().last?.split(separator: "@").first,
              port.hasPrefix("disp") else { return false }
        return proxy.split(separator: "/").dropLast().last?.hasPrefix("\(port):dcpav-service-epic:") == true
    }

    init?(_ id: CGDirectDisplayID) {
        guard CGDisplayIsBuiltin(id) == 0, let info = Self.info?(id)?.takeRetainedValue(),
              let location = (info as NSDictionary)["IODisplayLocation"] as? String else { return nil }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"),
                                            &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var match: CFTypeRef?
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            guard let path = IORegistryEntryCopyPath(entry, kIOServicePlane)?.takeRetainedValue(),
                  Self.matches(location: location, proxy: path as String),
                  IORegistryEntryCreateCFProperty(entry, "Location" as CFString, nil, 0)?
                      .takeRetainedValue() as? String == "External" else { continue }
            guard match == nil, let candidate = Self.create?(nil, entry)?.takeRetainedValue() else { return nil }
            match = candidate
        }
        guard let match else { return nil }
        self.id = id
        service = match
    }

    static func decode(_ reply: [UInt8]) -> BrightnessLevel? {
        guard reply.count == 11 else { return nil }
        var reply = reply
        // Some IOAV drivers put the sub-address in place of the length byte.
        if reply[1] == 0x51 { reply[1] = 0x88 }
        guard reply.starts(with: [0x6e, 0x88, 0x02, 0, 0x10]),
              reply.reduce(0x50, ^) == 0 else { return nil }
        let maximum = Int(reply[6]) * 256 + Int(reply[7])
        let current = Int(reply[8]) * 256 + Int(reply[9])
        guard maximum > 0, current <= maximum else { return nil }
        return BrightnessLevel(current: current, maximum: maximum)
    }

    private func send(_ bytes: [UInt8]) -> Bool {
        guard let send = Self.send else { return false }
        var packet = bytes + [bytes.reduce(0x6e ^ 0x51, ^)]
        let size = UInt32(packet.count)
        return send(service, 0x37, 0x51, &packet, size) == 0
    }

    func read() -> BrightnessLevel? {
        guard let receive = Self.receive else { return nil }
        for _ in 0..<3 {
            usleep(10_000)
            guard send([0x82, 0x01, 0x10]) else { continue }
            usleep(10_000)
            guard send([0x82, 0x01, 0x10]) else { continue }
            usleep(50_000)
            var reply = [UInt8](repeating: 0, count: 11)
            if receive(service, 0x37, 0x51, &reply, 11) == 0, let level = Self.decode(reply) { return level }
        }
        return nil
    }

    func write(_ value: Int) -> Bool {
        usleep(10_000)
        guard !Task.isCancelled, let raw = UInt16(exactly: value), CGDisplayIsActive(id) != 0,
              CGDisplayIsInMirrorSet(id) == 0 else { return false }
        return send([0x84, 0x03, 0x10, UInt8(raw >> 8), UInt8(raw & 255)])
    }
}
