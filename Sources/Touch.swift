import AppKit
import IOKit

struct Finger: Equatable { var id: Int32, at: CGPoint }     // millimetres from the bottom left

enum TouchEvent { case began(Finger, size: CGSize), moved([Finger]), ended, cancelled }

/// Reads finger positions through Apple's private MultitouchSupport framework. Based on HoldPad (MIT).
/// Only touches that start while the pad is awake leave this class. All others are dropped at once.
final class TouchSource {
    static let shared = TouchSource()
    typealias Device = UnsafeMutableRawPointer
    // The callback must return 0. A version without a return value has stopped macOS's own three-finger swipes.
    private typealias Callback = @convention(c) (Device?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
    private struct State { var down = false, live = false, size: CGSize, born = 0 }
    private let lock = NSLock()
    private var states: [Device: State] = [:], list: CFArray?, devices: [Device] = [], actuators: [Device: CFTypeRef] = [:], lastDevice: Device?, owner: Device?, port: IONotificationPortRef?, iterators: [io_iterator_t] = []
    /// Asked at the start of every touch, on the touch thread.
    var awake: () -> Bool = { false }
    var handler: (TouchEvent) -> Void = { _ in }
    var changed: () -> Void = {}
    /// Live fingers for the settings picture and the check page. Off unless one of them is open.
    var watching: Bool { get { lock.withLock { looking } } set { lock.withLock { looking = newValue } } }
    private var looking = false
    var watcher: ([Finger], CGSize) -> Void = { _, _ in }
    var frames: Int { lock.withLock { count } }
    private var count = 0
    /// While the Mac sleeps, trackpads are left alone: stopping one then has crashed other apps.
    var asleep = false { didSet { if oldValue, !asleep, missed { rescan() } } }
    private var missed = false, births = 0
    private(set) var starts = 0
    #if STRESS
    /// Lets a test behave as if a trackpad were connected.
    var pretend = ProcessInfo.processInfo.environment["MACROPAD_PRETEND"] != nil { didSet { changed() } }
    var connected: Bool { pretend || !devices.isEmpty }
    #else
    var connected: Bool { !devices.isEmpty }
    #endif
    var size: CGSize? { devices.first.flatMap { d in lock.withLock { states[d]?.size } } }

    private static let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
    private let createList = Kit.symbol(path, "MTDeviceCreateList", (@convention(c) () -> Unmanaged<CFArray>?).self)
    private let register = Kit.symbol(path, "MTRegisterContactFrameCallback", (@convention(c) (Device, Callback) -> Void).self)
    private let unregister = Kit.symbol(path, "MTUnregisterContactFrameCallback", (@convention(c) (Device, Callback) -> Void).self)
    private let startDevice = Kit.symbol(path, "MTDeviceStart", (@convention(c) (Device, Int32) -> Int32).self)
    private let stopDevice = Kit.symbol(path, "MTDeviceStop", (@convention(c) (Device) -> Int32).self)
    private let surface = Kit.symbol(path, "MTDeviceGetSensorSurfaceDimensions", (@convention(c) (Device, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32).self)
    private let deviceID = Kit.symbol(path, "MTDeviceGetDeviceID", (@convention(c) (Device, UnsafeMutablePointer<UInt64>) -> Int32).self)
    private let actuatorCreate = Kit.symbol(path, "MTActuatorCreateFromDeviceID", (@convention(c) (UInt64) -> Unmanaged<CFTypeRef>?).self)
    private let actuatorOpen = Kit.symbol(path, "MTActuatorOpen", (@convention(c) (CFTypeRef) -> Int32).self)
    private let actuate = Kit.symbol(path, "MTActuatorActuate", (@convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32).self)
    private static let callback: Callback = { dev, data, n, _, _ in if let dev { TouchSource.shared.frame(dev, data, Int(n)) }; return 0 }

    private func find() -> (CFArray, [(Device, CGSize)])? {
        guard let l = createList?()?.takeRetainedValue() else { return nil }
        return (l, (0..<CFArrayGetCount(l)).compactMap { i in
            guard let raw = CFArrayGetValueAtIndex(l, i) else { return nil }
            let d = UnsafeMutableRawPointer(mutating: raw); var w: Int32 = 0, h: Int32 = 0; _ = surface?(d, &w, &h)      // hundredths of a millimetre
            // The Touch Bar and the Magic Mouse are touch devices too. Only a trackpad is taller than 30 mm and wider than it is tall.
            return h > 3000 && w > h ? (d, CGSize(width: Double(w) / 100, height: Double(h) / 100)) : nil
        })
    }
    func start() {
        guard !asleep else { missed = true; return }
        missed = false; starts += 1; stop(); guard let (l, found) = find() else { changed(); return }
        list = l; lock.withLock { for (d, s) in found { births += 1; states[d] = State(size: s, born: births) } }
        for (d, _) in found {
            devices.append(d); register?(d, Self.callback); _ = startDevice?(d, 0); var id: UInt64 = 0
            if deviceID?(d, &id) == 0, let a = actuatorCreate?(id)?.takeRetainedValue(), actuatorOpen?(a) == 0 { actuators[d] = a }
        }
        changed()
    }
    func stop() {
        for d in devices { unregister?(d, Self.callback); _ = stopDevice?(d) }
        devices = []; actuators = [:]; lock.withLock { states = [:]; lastDevice = nil; letGo() }; list = nil
    }
    /// macOS says when a trackpad is plugged in or removed, so nothing has to be checked on a timer.
    func watchConnections() {
        guard port == nil, let p = IONotificationPortCreate(kIOMainPortDefault) else { return }
        port = p; IONotificationPortSetDispatchQueue(p, .main)
        for kind in [kIOMatchedNotification, kIOTerminatedNotification] {
            var it: io_iterator_t = 0
            let cb: IOServiceMatchingCallback = { _, it in while case let o = IOIteratorNext(it), o != 0 { IOObjectRelease(o) }; TouchSource.shared.rescan() }
            if IOServiceAddMatchingNotification(p, kind, IOServiceMatching("AppleMultitouchDevice"), cb, nil, &it) == KERN_SUCCESS { while case let o = IOIteratorNext(it), o != 0 { IOObjectRelease(o) }; iterators.append(it) }
        }
    }
    private var rescanning = false
    private func rescan() { guard !rescanning else { return }; rescanning = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [self] in rescanning = false; start() } }

    /// A small tap from the trackpad itself. Returns false when there is nothing to tap with.
    @discardableResult func tick(_ s: TickStrength, firm: Bool = false) -> Bool {
        guard s != .off else { return false }
        let d = lock.withLock { lastDevice } ?? devices.first
        guard let d, let a = actuators[d] else { if connected { NSHapticFeedbackManager.defaultPerformer.perform(firm ? .levelChange : .alignment, performanceTime: .now) }; return connected }
        let base: Int32 = s == .light ? 3 : s == .medium ? 4 : 6
        return actuate?(a, firm ? min(6, base + 1) : base, 0, 0, 0) == 0
    }

    #if STRESS
    /// The stress test plugs in pretend trackpads and sends frames as Apple's framework would.
    func plug(_ d: Device, _ size: CGSize) { lock.withLock { births += 1; states[d] = State(size: size, born: births) } }
    func unplug(_ d: Device) { lock.withLock { states[d] = nil; if owner == d { letGo() } } }
    #endif
    /// The trackpad in use has gone, so its lift won't come. Called with the lock held, so this lands after everything it had sent.
    private func letGo() { if owner != nil { owner = nil; DispatchQueue.main.async { [self] in handler(.cancelled) } } }
    /// Far more contacts than two hands have. Anything above this is not a real count.
    private static let most = 32
    func frame(_ dev: Device, _ data: UnsafeMutableRawPointer?, _ n: Int) {
        lock.lock(); count += 1; guard var s = states[dev] else { lock.unlock(); return }; lock.unlock()
        var fingers: [Finger] = []
        if let data, n > 0 { for i in 0..<min(n, Self.most) {
            let p = data + i * 96, state = p.load(fromByteOffset: 20, as: Int32.self); guard state == 3 || state == 4 else { continue }   // touching, not hovering or lifting
            // Positions run from 0 to 1. Anything far outside, or not a number, means macOS has changed the layout or sent rubbish.
            let x = Double(p.load(fromByteOffset: 32, as: Float.self)), y = Double(p.load(fromByteOffset: 36, as: Float.self)); guard x > -0.2, x < 1.2, y > -0.2, y < 1.2 else { continue }
            fingers.append(Finger(id: p.load(fromByteOffset: 16, as: Int32.self), at: CGPoint(x: min(1, max(0, x)) * s.size.width, y: min(1, max(0, y)) * s.size.height)))
        } }
        var event: TouchEvent?
        if fingers.isEmpty { if s.live { event = .ended }; s.live = false; s.down = false }
        // Two fingers landing together are a macOS tap or swipe, never the pad.
        else if !s.down { s.down = true; if fingers.count == 1, awake() { s.live = true; event = .began(fingers[0], size: s.size) } }
        else if s.live { if awake() { event = .moved(fingers) } else { s.live = false; event = .cancelled } }
        // If the list was rebuilt in the meantime, this frame belongs to the past.
        lock.lock(); guard states[dev]?.born == s.born else { lock.unlock(); return }
        // One trackpad at a time. With two, finger numbers overlap and one would steer what the other began.
        if case .began? = event { if owner == nil { owner = dev } else { event = nil; s.live = false } }
        states[dev] = s; if s.live { lastDevice = dev } else if owner == dev { owner = nil }; let show = looking
        // Sent before the next trackpad may begin, so a lift can never arrive after the touch that followed it.
        if event != nil || show { DispatchQueue.main.async { [self] in if let event { handler(event) }; if show { watcher(fingers, s.size) } } }; lock.unlock()
    }
}

/// Time that never jumps, whatever happens to the clock in the menu bar. It keeps counting during sleep.
enum Steady { static var now: Date { Date(timeIntervalSinceReferenceDate: Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9) } }

/// Keeps the pointer where it is while the pad is in use. HoldPad's method (MIT): no permission asked for.
class PointerHold {
    private var point: CGPoint?, held = false, shield: NSPanel?, drop: DispatchWorkItem?
    var holding: Bool { held }
    func hold(shield wanted: Bool) { point = CGEvent(source: nil)?.location; held = true; CGAssociateMouseAndMouseCursorPosition(0); if wanted { raise() } }
    func pin() { if let point { CGWarpMouseCursorPosition(point) } }
    func release() {
        // Whether the place is known or not, a held pointer is always let go.
        guard held else { return }; held = false; point = nil; CGAssociateMouseAndMouseCursorPosition(1)
        // Tap to click fires a moment after the finger lifts, so the shield stays a little longer.
        let w = DispatchWorkItem { [weak self] in self?.shield?.orderOut(nil) }; drop = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
    }
    /// An invisible window under the pointer that swallows the click a tap on a button would cause.
    private func raise() {
        drop?.cancel()
        let p = shield ?? { let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false); p.level = .screenSaver; p.isOpaque = false; p.hasShadow = false; p.backgroundColor = NSColor.black.withAlphaComponent(0.005); p.ignoresMouseEvents = false; p.isReleasedWhenClosed = false; p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]; shield = p; return p }()
        let m = NSEvent.mouseLocation; p.setFrame(NSRect(x: m.x - 60, y: m.y - 60, width: 120, height: 120), display: true); p.orderFrontRegardless()
    }
}

/// Watches the hold key without any permission. It can see which modifier is held and that some key was pressed, never which letter.
final class KeyWatcher {
    struct Look: Equatable { var flags: UInt64, keys: UInt32, modifiers: UInt32, clicks: UInt32, mouse: CGPoint }
    static func look() -> Look { look(mouse: NSEvent.mouseLocation) }
    private static func look(mouse: CGPoint) -> Look {
        let s = CGEventSourceStateID.hidSystemState
        return Look(flags: CGEventSource.flagsState(s).rawValue, keys: CGEventSource.counterForEventType(s, eventType: .keyDown), modifiers: CGEventSource.counterForEventType(s, eventType: .flagsChanged), clicks: CGEventSource.counterForEventType(s, eventType: .leftMouseDown), mouse: mouse)
    }
    /// Called on the main thread, and only when there is something to tell.
    var tick: (Look, Date) -> Void = { _, _ in }
    /// Whether time itself matters now, because the key is held or the pad is locked on. Then every look is passed on. Asked away from the main thread.
    var busy: () -> Bool = { true }
    /// Where the pointer is only matters once there is something to tell. The tests put their own keyboard here.
    var see: () -> Look = { look(mouse: .zero) }
    /// A quick tap lasts about 80 ms, so even the slowest of these always sees it. Resting is for when nobody has touched the Mac for a few seconds.
    static let watching = 0.033, tapping = 0.025, resting = 0.066, calm = 5.0
    /// What one run remembers. Only used on the queue.
    private final class Run { var last: Look?, at = Date.distantPast, moves: UInt32 = 0, told = true, quickUntil = Date.distantPast, stirred = Steady.now, every = KeyWatcher.watching }
    private let queue = DispatchQueue(label: "key", qos: .userInitiated)
    private var timer: DispatchSourceTimer?, turn = 0
    var running: Bool { timer != nil }
    /// Looking happens beside the interface. Waking the whole app thirty times a second, only to find that nothing has changed, costs far more than the look.
    func start() {
        guard timer == nil else { return }
        turn += 1; let turn = turn, run = Run(), t = DispatchSource.makeTimerSource(queue: queue)
        // `run` belongs to the queue from here on, so the first pace is not read from it.
        t.schedule(deadline: .now() + Self.watching, repeating: Self.watching, leeway: .milliseconds(3))
        t.setEventHandler { [weak self, weak t] in if let self, let t { self.poll(run, t, turn) } }
        timer = t; t.resume()
    }
    /// Nothing more arrives after this, not even a look that is already on its way.
    func stop() { timer?.cancel(); timer = nil; turn += 1 }
    private func poll(_ r: Run, _ t: DispatchSourceTimer, _ turn: Int) {
        let l = see(), now = Steady.now, moves = CGEventSource.counterForEventType(.hidSystemState, eventType: .mouseMoved)
        // Faster still for a moment after a modifier moves, so a double tap is timed well.
        if l.modifiers != r.last?.modifiers { r.quickUntil = now.addingTimeInterval(1.2) }
        if l != r.last || moves != r.moves { r.moves = moves; r.stirred = now }
        let tell = r.last?.flags != l.flags || busy()
        if tell {
            // The look before this one goes along if it was kept back: whether a letter came with the key can only be seen by comparing the two.
            let kept = r.told ? nil : r.last.map { ($0, r.at) }
            DispatchQueue.main.async { [weak self] in guard let self, self.turn == turn else { return }; let m = NSEvent.mouseLocation; for (var x, at) in [kept, (l, now)].compactMap({ $0 }) { x.mouse = m; self.tick(x, at) } }
        }
        r.last = l; r.at = now; r.told = tell
        let every = now < r.quickUntil ? Self.tapping : now.timeIntervalSince(r.stirred) > Self.calm ? Self.resting : Self.watching
        if every != r.every { r.every = every; t.schedule(deadline: .now() + every, repeating: every, leeway: .milliseconds(3)) }
    }
}
