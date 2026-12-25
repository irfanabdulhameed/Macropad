import AppKit
import CoreAudio
import IOKit

enum LevelResult: Equatable { case ready(Double), none(String) }

/// Volume, screen brightness and keyboard light.
protocol LevelSource: AnyObject {
    func begin(_ k: SliderKind, _ done: @escaping (LevelResult) -> Void)
    func set(_ k: SliderKind, _ v: Double)
    func known(_ k: SliderKind) -> Double?
    func warm()
}

enum Volume {
    private static func device() -> AudioObjectID { var d = AudioObjectID(0), n = UInt32(4), a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0); AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &n, &d); return d }
    private static func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress { .init(mSelector: s, mScope: kAudioDevicePropertyScopeOutput, mElement: 0) }
    private static let main = AudioObjectPropertySelector(0x766D7663)      // 'vmvc', the level the volume keys change
    static var level: Double? {
        get { var a = address(main), v: Float32 = 0, n = UInt32(4), set = DarwinBoolean(false); let d = device(); guard AudioObjectHasProperty(d, &a), AudioObjectIsPropertySettable(d, &a, &set) == noErr, set.boolValue, AudioObjectGetPropertyData(d, &a, 0, nil, &n, &v) == noErr else { return nil }; return Double(v) }
        set { guard var v = newValue.map({ Float32(min(1, max(0, $0))) }) else { return }; var a = address(main); AudioObjectSetPropertyData(device(), &a, 0, nil, 4, &v) }
    }
    static var muted: Bool {
        get { var a = address(kAudioDevicePropertyMute), v: UInt32 = 0, n = UInt32(4); return AudioObjectGetPropertyData(device(), &a, 0, nil, &n, &v) == noErr && v == 1 }
        set { var a = address(kAudioDevicePropertyMute), v: UInt32 = newValue ? 1 : 0; AudioObjectSetPropertyData(device(), &a, 0, nil, 4, &v) }
    }
}

/// Brightness of any display. Built-in and Apple displays use the same private call as the brightness keys.
/// Other monitors are asked over their cable (DDC). The request format follows m1ddc (MIT).
final class Displays {
    typealias Get = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    typealias Set = @convention(c) (UInt32, Float) -> Int32
    typealias Can = @convention(c) (UInt32) -> Bool
    private typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias Wire = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    private static let ds = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", io = "/System/Library/Frameworks/IOKit.framework/IOKit"
    var get = Kit.symbol(ds, "DisplayServicesGetBrightness", Get.self), put = Kit.symbol(ds, "DisplayServicesSetBrightness", Set.self), can = Kit.symbol(ds, "DisplayServicesCanChangeBrightness", Can.self)
    private let create = Kit.symbol(io, "IOAVServiceCreateWithService", Create.self), read = Kit.symbol(io, "IOAVServiceReadI2C", Wire.self), write = Kit.symbol(io, "IOAVServiceWriteI2C", Wire.self)
    private enum Way { case direct, wire(CFTypeRef, Double), none(String) }
    private var ways: [CGDirectDisplayID: Way] = [:], cache: [CGDirectDisplayID: (Double, Date)] = [:], wanted: [CGDirectDisplayID: Double] = [:], misses: [CGDirectDisplayID: (Way, Date)] = [:], sending = false
    /// How often a display was really searched for.
    private(set) var searches = 0
    private let queue = DispatchQueue(label: "displays", qos: .userInitiated), lock = NSLock()

    static func under(_ p: NSPoint = NSEvent.mouseLocation) -> (CGDirectDisplayID, String)? {
        guard let s = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }) ?? NSScreen.main, let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
        return (n.uint32Value, s.localizedName)
    }
    func forget() { lock.withLock { ways = [:]; cache = [:]; misses = [:] } }
    func known(_ d: CGDirectDisplayID) -> Double? { lock.withLock { wanted[d] ?? cache[d]?.0 } }

    private struct Found { var vendor: UInt32, product: UInt32, serial: UInt32, service: CFTypeRef }
    private func wires() -> [Found] {
        var it: io_iterator_t = 0, out: [Found] = [], last: (UInt32, UInt32, UInt32)?
        guard IORegistryEntryCreateIterator(IORegistryGetRootEntry(kIOMainPortDefault), "IOService", IOOptionBits(kIORegistryIterateRecursively), &it) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(it) }
        while case let s = IOIteratorNext(it), s != 0 { defer { IOObjectRelease(s) }
            var nb = [CChar](repeating: 0, count: 128); IORegistryEntryGetName(s, &nb); let name = String(cString: nb)
            if name == "AppleCLCD2" || name == "IOMobileFramebufferShim" {
                last = nil
                if let a = IORegistryEntryCreateCFProperty(s, "DisplayAttributes" as CFString, nil, 0)?.takeRetainedValue() as? [String: Any], let p = a["ProductAttributes"] as? [String: Any] { func n(_ k: String) -> UInt32 { UInt32(truncatingIfNeeded: (p[k] as? NSNumber)?.int64Value ?? 0) }; last = (n("LegacyManufacturerID"), n("ProductID"), n("SerialNumber")) }
            } else if name == "DCPAVServiceProxy", let l = last, IORegistryEntryCreateCFProperty(s, "Location" as CFString, nil, 0)?.takeRetainedValue() as? String == "External", let av = create?(nil, s)?.takeRetainedValue() { out.append(Found(vendor: l.0, product: l.1, serial: l.2, service: av)) }
        }
        return out
    }
    private func ask(_ av: CFTypeRef) -> (Double, Double)? {
        for _ in 0..<4 {
            var q: [UInt8] = [0x82, 0x01, 0x10, 0]; q[3] = 0x6E ^ 0x51 ^ q[0] ^ q[1] ^ q[2]
            var b = [UInt8](repeating: 0, count: 12)
            if write?(av, 0x37, 0x51, &q, 4) == 0 { usleep(50_000); if read?(av, 0x37, 0x51, &b, 11) == 0, b[2] == 2, b[4] == 0x10, b[0..<10].reduce(UInt8(0x50), ^) == b[10] { let m = Double(Int(b[6]) << 8 | Int(b[7])); if m > 0 { return (Double(Int(b[8]) << 8 | Int(b[9])) / m, m) } } }
            usleep(40_000)
        }
        return nil
    }
    private func send(_ av: CFTypeRef, _ v: Double, _ top: Double) { let n = Int((min(1, max(0, v)) * top).rounded()); var q: [UInt8] = [0x84, 0x03, 0x10, UInt8(n >> 8 & 255), UInt8(n & 255), 0]; q[5] = q[0..<5].reduce(UInt8(0x6E ^ 0x51), ^); _ = write?(av, 0x37, 0x51, &q, 6) }

    /// Works out how to reach a display. Slow the first time, so it runs away from the interface.
    private func way(_ d: CGDirectDisplayID) -> Way {
        // A screen that said no is asked again after a while, not at every press of the key: each try takes up to half a second, and they queue up.
        if let w = lock.withLock({ () -> Way? in if let w = ways[d] { return w }; if let m = misses[d], Steady.now.timeIntervalSince(m.1) < 8 { return m.0 }; searches += 1; return nil }) { return w }
        var w: Way
        if can?(d) ?? (CGDisplayIsBuiltin(d) != 0) { w = .direct }
        else {
            let v = CGDisplayVendorNumber(d), m = CGDisplayModelNumber(d), s = CGDisplaySerialNumber(d)
            var f = wires().filter { $0.product == m && ($0.vendor == 0 || $0.vendor == v) }
            if f.count > 1 { let exact = f.filter { $0.serial == s && s != 0 }; if exact.count == 1 { f = exact } }
            if f.isEmpty { w = .none("This display can't be dimmed over its cable") }
            else if f.count > 1 { w = .none("These two monitors look the same to macOS, so \(appName) can't tell which one you mean") }
            else if let (_, top) = ask(f[0].service) { w = .wire(f[0].service, top) } else { w = .none("This monitor doesn't answer. Turn on DDC/CI in its own menu") }
        }
        lock.withLock { if case .none = w { misses[d] = (w, Steady.now) } else { ways[d] = w; misses[d] = nil } }
        return w
    }
    func begin(_ d: CGDirectDisplayID, fresh: TimeInterval = 20, _ done: @escaping (LevelResult) -> Void) {
        // A monitor on a cable is slow to ask, so its answer is kept for a while. A built-in screen answers at once, and the brightness keys change it too, so it is always asked.
        if let c = lock.withLock({ () -> (Double, Date)? in if case .direct? = ways[d] { return nil }; return cache[d] }), Steady.now.timeIntervalSince(c.1) < fresh { return done(.ready(c.0)) }
        queue.async { [self] in
            var r = LevelResult.none("Not available here")
            switch way(d) {
            case .direct: var v: Float = 0; if get?(d, &v) == 0 { r = .ready(Double(v)) }
            case .wire(let av, _): if let a = ask(av) { r = .ready(a.0) } else { lock.withLock { ways[d] = nil }; r = .none("This monitor stopped answering") }      // it may have a new address next time
            case .none(let why): r = .none(why)
            }
            if case .ready(let v) = r { lock.withLock { cache[d] = (v, Steady.now) } }
            DispatchQueue.main.async { done(r) }
        }
    }
    /// Monitors are slow listeners. Only the newest level is sent, about fifteen times a second.
    func set(_ d: CGDirectDisplayID, _ v: Double) {
        let start: Bool = lock.withLock { wanted[d] = v; cache[d] = (v, Steady.now); if sending { return false }; sending = true; return true }
        if start { queue.async { [self] in pump() } }
    }
    private func pump() {
        while let (d, v) = lock.withLock({ () -> (CGDirectDisplayID, Double)? in guard let f = wanted.first else { sending = false; return nil }; wanted[f.key] = nil; return f }) {
            switch way(d) { case .direct: _ = put?(d, Float(v)); case .wire(let av, let top): send(av, v, top); usleep(60_000); case .none: break }
        }
    }
    /// Waits until everything asked for has been sent. For the checks.
    func settle() { queue.sync {} }
}

/// The light under the keys, through the private class macOS itself uses. HoldPad's method (MIT).
enum KeyLight {
    private static let client: NSObject? = { dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW); return (NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type)?.init() }()
    private static let board: UInt64? = { let s = NSSelectorFromString("copyKeyboardBacklightIDs"); guard let c = client, c.responds(to: s), let ids = c.perform(s)?.takeRetainedValue() as? [NSNumber] else { return nil }; return ids.first?.uint64Value }()
    static var level: Double? {
        get { let s = NSSelectorFromString("brightnessForKeyboard:"); guard let c = client, let b = board, c.responds(to: s) else { return nil }; typealias F = @convention(c) (AnyObject, Selector, UInt64) -> Float; return Double(unsafeBitCast(c.method(for: s), to: F.self)(c, s, b)) }
        set { let s = NSSelectorFromString("setBrightness:forKeyboard:"); guard let v = newValue, let c = client, let b = board, c.responds(to: s) else { return }; typealias F = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool; _ = unsafeBitCast(c.method(for: s), to: F.self)(c, s, Float(v), b) }
    }
}

final class Levels: LevelSource {
    let displays = Displays()
    private var target: CGDirectDisplayID?
    init() { NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.displays.forget() } }
    func begin(_ k: SliderKind, _ done: @escaping (LevelResult) -> Void) {
        switch k {
        case .volume: done(Volume.level.map { .ready(Volume.muted ? 0 : $0) } ?? .none("This speaker sets its own volume"))
        case .keyboardLight: done(KeyLight.level.map { .ready($0) } ?? .none("This keyboard has no light to set"))
        case .brightness: guard let (d, _) = Displays.under() else { return done(.none("No display found")) }; target = d; displays.begin(d, done)
        default: done(.none("Not a level"))
        }
    }
    #if STRESS
    /// A test build must never touch the real speakers or screens. Counted, so a test that tries is found out.
    static var stopped = 0
    #endif
    func set(_ k: SliderKind, _ v: Double) {
        #if STRESS
        Levels.stopped += 1
        #else
        switch k { case .volume: Volume.level = v; if v > 0, Volume.muted { Volume.muted = false }; case .keyboardLight: KeyLight.level = v; case .brightness: if let t = target { displays.set(t, v) }; default: break }
        #endif
    }
    func known(_ k: SliderKind) -> Double? { switch k { case .volume: return Volume.muted ? 0 : Volume.level; case .keyboardLight: return KeyLight.level; case .brightness: return Displays.under().flatMap { displays.known($0.0) }; default: return nil } }
    /// Ask the monitor as soon as the key goes down, so the level is there before the finger is.
    func warm() { if let (d, _) = Displays.under() { displays.begin(d) { _ in } } }
}
