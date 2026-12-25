import AppKit
import SwiftUI

/// Tries to break Macropad. Only compiled by stress.sh, never part of the app.
/// Nothing here touches the real pointer, speakers, screens, keys or saved settings.
struct Dice: RandomNumberGenerator {
    var x: UInt64
    init(_ seed: UInt64) { x = seed &* 0x9E3779B97F4A7C15 ^ 0xD1B54A32D192ED03 }
    mutating func next() -> UInt64 { x &+= 0x9E3779B97F4A7C15; var z = x; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) }
    mutating func roll(_ n: Int) -> Int { Int(next() % UInt64(max(1, n))) }
    mutating func real(_ a: Double, _ b: Double) -> Double { a + (b - a) * Double(next() >> 11) / Double(1 << 53) }
    mutating func chance(_ p: Double) -> Bool { real(0, 1) < p }
    mutating func gauss() -> Double { sqrt(-2 * log(max(1e-12, real(0, 1)))) * cos(2 * .pi * real(0, 1)) }
    mutating func pick<T>(_ a: [T]) -> T { a[roll(a.count)] }
}

final class SpyPointer: PointerHold {
    var down = false, wrong = 0, holds = 0
    override var holding: Bool { down }
    override func hold(shield wanted: Bool) { if down { wrong += 1 }; down = true; holds += 1 }
    override func pin() { if !down { wrong += 1 } }
    override func release() { down = false }
}

enum Stress {
    static var problems: [String: (Int, String)] = [:]
    static func bad(_ what: String, _ detail: @autoclosure () -> String) { if let p = problems[what] { problems[what] = (p.0 + 1, p.1) } else { problems[what] = (1, detail()) } }
    static func finish(_ name: String, _ summary: String) -> Never {
        print("\(problems.isEmpty ? "ok  " : "BAD ") \(name): \(summary)"); for (k, v) in problems.sorted(by: { $0.key < $1.key }) { print("       \(k), \(v.0) times. First: \(v.1.prefix(300))") }
        exit(problems.isEmpty ? 0 : 1)
    }
    /// Ends the process with code 99 if it stops getting anywhere.
    static func limit(_ s: Double, _ what: String) { DispatchQueue.global().asyncAfter(deadline: .now() + s) { print("BAD  \(what): hung for \(Int(s)) s"); fflush(stdout); _exit(99) } }
    static func ms(_ f: () -> Void) -> Double { let t = DispatchTime.now().uptimeNanoseconds; f(); return Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6 }

    static func run(_ what: String, _ a: [String]) -> Never {
        setvbuf(stdout, nil, _IOLBF, 0)
        let n = a.first.flatMap(Int.init) ?? 0, seed = UInt64(a.dropFirst().first ?? "1") ?? 1
        switch what {
        case "fuzz": fuzz(n, seed); case "touch": touch(a[0]); case "frames": frames(n, seed); case "settings": settings(a[0]); case "shapes": shapes(n, seed)
        case "scale": scale(); case "ui": ui(n, seed); case "drag": drag(); case "displays": displays(n); case "soak": soak(n, seed); case "scenes": scenes(); case "more": more(); case "full": fullDisk(); case "cost": cost(a[0]); case "pages": pages(a[0]); case "clicks": clicks(n, seed); case "life": life(n, seed)
        default: print("unknown test \(what)"); exit(2)
        }
    }
    static func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
    static let R: UInt64 = 0x10

    /// An engine with nothing real behind it.
    final class Rig {
        let store: Store, runner = Runner(), levels = FakeLevels(), pointer = SpyPointer(), e: Engine
        var now = Date(timeIntervalSince1970: 1_000_000), front = "none", log: [String] = [], allowed = true, waiting: [(Date, DispatchWorkItem)] = []
        var flags: UInt64 = 0, keys: UInt32 = 5, clicks: UInt32 = 1, mouse = CGPoint.zero
        init(folder: String = "/dev/null/none") {
            store = Store(folder: folder); e = Engine(store: store, runner: runner, levels: levels)
            runner.intercept = { [unowned self] in log.append($0) }; runner.allowed = { [unowned self] in allowed }; e.pointer = pointer; e.clock = { [unowned self] in now }; e.frontmost = { [unowned self] in front }
            e.later = { [unowned self] t, w in waiting.append((now.addingTimeInterval(t), w)) }; levels.values[.keyboardLight] = 0.3
        }
        func pass(_ s: Double) { now += s; let due = waiting.filter { $0.0 <= now }; waiting.removeAll { $0.0 <= now }; for d in due.sorted(by: { $0.0 < $1.0 }) where !d.1.isCancelled { d.1.perform() }; e.checkFrames() }
        func look() { e.look(KeyWatcher.Look(flags: flags, keys: keys, modifiers: 0, clicks: clicks, mouse: mouse), now) }
        func send(_ ev: TouchEvent, _ o: Engine.Origin = .pad) { e.handle(ev, from: o) }
        func began(_ q: CGPoint, _ id: Int32 = 1, _ o: Engine.Origin = .pad) { send(.began(Finger(id: id, at: q), size: Pad.practice), o) }
        func moved(_ q: CGPoint, _ id: Int32 = 1, _ o: Engine.Origin = .pad) { send(.moved([Finger(id: id, at: q)]), o) }
        func press(_ f: UInt64 = Stress.R) { flags = f; pass(0.03); look(); pass(0.03); look() }
        /// Key up, finger up, ten quiet seconds. Everything must be back to nothing.
        func quiet(_ note: @autoclosure () -> String) {
            send(.ended); send(.ended, .practice); flags = 0; for _ in 0..<40 { pass(0.25); look() }; for f in levels.late { f() }; levels.late = []; pass(1); look()
            if e.hud.state != .hidden { Stress.bad("indicator stuck", "\(e.hud.state) \(note())") }; if e.locked { Stress.bad("lock stuck", note()) }; if e.held { Stress.bad("key stuck", note()) }; if e.busy { Stress.bad("touch stuck", note()) }; if pointer.down { Stress.bad("pointer frozen", note()) }
        }
    }

    // MARK: Random use

    static func layout(_ d: inout Dice) -> PadLayout {
        var l = PadLayout(); let kinds: [ActionKind] = [.playPause, .nextTrack, .previousTrack, .mute, .missionControl, .appWindows, .showDesktop, .lockScreen, .lastApp, .none]
        l.buttons = (0..<d.roll(9)).map { _ in d.chance(0.25) ? PadAction("Own", "star", "F12") : PadAction(d.pick(kinds)) }
        for s in Side.allCases { let k = d.pick(SliderKind.allCases); l[s] = k == .custom && d.chance(0.7) ? PadSlider("Mine", up: KeyCombo("x"), down: KeyCombo("y")) : PadSlider(k) }
        l.draw = d.chance(0.8); return l
    }
    static func fuzz(_ n: Int, _ seed: UInt64) -> Never {
        var d = Dice(seed); let r = Rig(), e = r.e, size = Pad.practice; var trail: [String] = [], actions = 0, touches = 0, quiets = 0
        // What a touch is allowed to do, worked out here and not asked from the engine.
        var origin = Engine.Origin.pad, touching = false, spoiled = false, at = p(0, 0), id: Int32 = 1, ran = 0, two = false
        func note(_ s: String) { trail.append(s); if trail.count > 14 { trail.removeFirst() } }
        func where_() -> String { "seed \(seed): " + trail.joined(separator: " > ") }
        r.runner.intercept = { a in
            let step = a == "keys ⌘X" || a == "keys ⌘Y" || a.hasPrefix("scroll") || (a.hasPrefix("keys") && a != "keys F12"); r.log.append(a)
            if !step { actions += 1; ran += 1; if ran > 1 { bad("two actions from one touch", where_()) } }
            if origin == .practice, a.hasPrefix("keys") || a.hasPrefix("scroll") { bad("practice pressed real keys", where_()) }
            if origin == .pad, !e.locked, !(r.flags == R || r.flags == 0x40) { bad("ran without the key", "\(a) \(where_())") }
            if spoiled { bad("ran after a second finger or a cancel", "\(a) \(where_())") }
            if !e.store.config.on, origin == .pad { bad("ran while paused", where_()) }
        }
        e.teachable = { true }; let who = UUID()
        for i in 0..<n {
            let k = d.roll(100)
            switch k {
            case 0..<34:      // move
                if d.chance(0.03) { at = p(d.real(-20, 150), d.real(-20, 100)) } else { at = p(at.x + d.gauss() * 4, at.y + d.gauss() * 4) }
                note("move \(Int(at.x)),\(Int(at.y))"); r.moved(at, id, origin)
            case 34..<48:     // finger down
                r.send(.ended, origin); origin = d.chance(0.75) ? .pad : .practice; touching = true; spoiled = false; two = false; ran = 0; touches += 1; id = Int32(d.roll(5)); at = d.chance(0.6) ? d.pick([p(3, 30), p(127, 40), p(65, 80), p(10, 80), p(65, 3), p(65, 40)]) : p(d.real(0, size.width), d.real(0, size.height))
                note("down \(origin) \(Int(at.x)),\(Int(at.y))"); r.began(at, id, origin)
            case 48..<60: note("up"); r.send(.ended, origin); touching = false; spoiled = true
            case 60..<63: note("two fingers"); if touching { two = true; r.send(.moved([Finger(id: id, at: at), Finger(id: 9, at: p(60, 40))]), origin); spoiled = true }
            case 63..<65: note("cancel"); r.send(.cancelled, origin); spoiled = true
            case 65: note("other finger"); if touching { r.moved(at, 77, origin); spoiled = true }
            case 66..<74: r.flags = d.pick([R, R, R, 0, 0, 0x40, R | 8, 0x02]); note("keys \(String(r.flags, radix: 16))"); r.look()
            case 74..<76: r.keys &+= 1; note("typed"); r.look()
            case 76: r.clicks &+= 1; note("click"); r.look()
            case 77: r.mouse = p(d.real(0, 2000), d.real(0, 1000)); r.look()
            case 78..<88: r.pass(d.pick([0.008, 0.03, 0.1, 0.4, 0.6, 1, 9])); r.look(); if !r.pointer.down && origin == .pad && !e.busy { spoiled = spoiled || !touching }
            case 88: r.levels.slow.toggle(); note("slow monitor \(r.levels.slow)")
            case 89..<92: if !r.levels.late.isEmpty { note("late reply"); r.levels.late.remove(at: d.roll(r.levels.late.count))() }
            case 92: let v = d.pick([nil, 0, 1, 0.5]); note("level \(v as Any)"); r.levels.values[.brightness] = v
            case 93: r.allowed.toggle(); r.front = d.pick(["none", "a", "b"])
            case 94..<97:
                var c = r.store.config
                switch d.roll(9) { case 0: c.layout = layout(&d); case 1: c.on = d.chance(0.8); case 2: c.key = d.chance(0.8) ? .rightCommand : .rightOption; case 3: c.map = d.pick(MapDelay.allCases); case 4: c.speed = d.real(0.5, 2); case 5: c.sizes = PadSizes(side: d.real(8, 25), top: d.real(10, 26), bottom: d.real(8, 20)); case 6: c.apps = (0..<d.roll(3)).map { AppLayout(bundle: ["a", "b"][$0], name: "A", layout: layout(&d), off: d.chance(0.3)) }; case 7: c.oneHand.toggle(); default: c.shapes = d.chance(0.2) ? [] : PadShape.starters }
                note("settings"); r.store.config = c; if !c.on { e.unlock(); e.cancel(); spoiled = true }
            case 97: note("teach"); e.startTeaching(who) { _, _ in }; case 98: note("stop teaching"); e.stopTeaching(who)
            default: note("double tap"); r.send(.ended, origin); spoiled = true; for f in [R, 0, R, 0] as [UInt64] { r.flags = f; r.pass(0.05); r.look() }
            }
            // Always true, whatever just happened.
            if r.pointer.wrong > 0 { bad("pointer held twice, or moved while free", where_()); r.pointer.wrong = 0 }
            if r.pointer.down != (e.busy && e.lastOrigin == .pad) { bad("pointer hold doesn't match the touch", "\(r.pointer.down) \(e.busy) \(where_())") }
            for (s, v) in r.levels.values where !(v.isFinite && v >= 0 && v <= 1) { bad("level out of range", "\(s) \(v) \(where_())") }
            if case .buttons(let b, _) = e.hud.state, b >= e.hud.layout.buttons.count { bad("indicator points past the last button", where_()) }
            if e.hud.state == .map, !e.held { bad("map without the key", where_()) }
            if two, e.busy, !spoiled { bad("touch went on with two fingers", where_()) }
            if i % 300 == 299 { note("quiet"); r.quiet(where_()); quiets += 1; r.log = []; touching = false; spoiled = true }
        }
        finish("random use", "\(n) events, \(touches) touches, \(actions) actions, \(r.pointer.holds) pointer holds, \(quiets) rests, seed \(seed)")
    }

    // MARK: Exact situations

    static func scenes() -> Never {
        // Lifting before a slow monitor has answered.
        var r = Rig(); r.levels.slow = true; r.press(); r.began(p(3, 20)); for i in 1...10 { r.moved(p(3, 20 + Double(i) * 2)) }; r.send(.ended); r.levels.late.forEach { $0() }
        if r.levels.sent == 0 { bad("a quick brightness flick is lost if the monitor answers late", "level still \(r.levels.values[.brightness]!)") }
        for (change, want) in [("same", 0.5 + 2 * 0.0), ("other", 0)] { _ = want; r = Rig(); r.levels.slow = true; r.press(); r.began(p(3, 20)); for i in 1...10 { r.moved(p(3, 20 + Double(i) * 2)) }; r.send(.ended); let first = r.levels.late; r.levels.late = []; if change == "other" { r.began(p(127, 40)) } else { r.began(p(3, 20)); for i in 1...10 { r.moved(p(3, 20 + Double(i) * 2)) } }; (first + r.levels.late).forEach { $0() }; r.levels.late = []; let v = r.levels.values[.brightness]!; let once = 0.5 + 20 / 66.0 * 1.25; if abs(v - (change == "same" ? min(1, once + 20 / 66.0 * 1.25) : once)) > 0.001 { bad("two quick flicks don't add up", "\(change): \(v)") } }
        r = Rig(); r.levels.slow = true; r.press(); r.began(p(3, 20)); r.moved(p(3, 40)); r.send(.ended); r.pass(4); r.levels.late.forEach { $0() }; if r.levels.sent != 0 { bad("an answer that comes seconds later still moves the brightness", "") }
        // Two fingers that land and leave together are a macOS tap, not a button press.
        r = Rig(); r.press(); let t = TouchSource(), dev = UnsafeMutableRawPointer(bitPattern: 0x1000)!; t.plug(dev, Pad.practice); t.awake = { true }; t.handler = { r.e.handle($0) }
        let f = Frames(); f.set([(1, 65, 80, 4), (2, 80, 80, 4)]); t.frame(dev, f.data, 2); t.frame(dev, f.data, 0); drain(); if !r.log.isEmpty { bad("a two-finger tap pressed a button", "\(r.log)") }
        // Two trackpads at once: a finger on the second must not steer what the first one does.
        r = Rig(); r.press(); let b = UnsafeMutableRawPointer(bitPattern: 0x2000)!; t.plug(b, Pad.practice); f.set([(1, 127, 20, 4)]); t.frame(dev, f.data, 1); f.set([(1, 127, 60, 4)]); t.frame(b, f.data, 1)
        var top = 0.0, low = 1.0; for i in 0..<20 { f.set([(1, 127, 20 + Double(i) * 0.1, 4)]); t.frame(dev, f.data, 1); f.set([(1, 127, 60, 4)]); t.frame(b, f.data, 1); drain(); top = max(top, r.levels.values[.volume]!); low = min(low, r.levels.values[.volume]!) }
        if top - low > 0.1 { bad("two trackpads mix up their fingers", "volume swung from \(low) to \(top)") }
        f.set([]); t.frame(dev, f.data, 0); t.frame(b, f.data, 0); drain()
        // The trackpad lifts while the mouse is on the practice pad.
        r = Rig(); r.press(); r.began(p(127, 40)); r.began(p(65, 80), 1, .practice); r.moved(p(3, 3)); r.send(.ended); if !r.log.isEmpty || !r.e.busy { bad("lifting off the trackpad ends a practice drag", "\(r.log)") }; r.send(.ended, .practice); if r.log != ["playPause"] { bad("practice lost its own lift", "\(r.log)") }
        // The practice window closes in the middle of a drag, so the lift never arrives.
        r = Rig(); r.began(p(127, 20), 1, .practice); r.moved(p(127, 30), 1, .practice); r.e.cancelPractice(); for _ in 0..<60 { r.pass(1); r.look() }
        if r.e.busy || r.e.hud.state != .hidden { bad("a practice drag that never ends keeps the indicator up", "\(r.e.hud.state)") }
        // The same, for each kind of thing that can still be on screen when the next touch starts.
        for draw in [true, false] { for first in [p(127, 30), p(65, 80), p(3, 30)] { r = Rig(); r.store.config.layout.draw = draw; r.press(); r.began(first); r.moved(p(first.x, first.y - 3)); r.send(.ended); r.pass(0.3); r.began(p(65, 40)); r.pass(0.05); r.send(.ended); r.flags = 0; for _ in 0..<40 { r.pass(0.25); r.look() }; if r.e.hud.state != .hidden { bad("a tap in the middle after using a part leaves the indicator up", "drawing \(draw), \(r.e.hud.state)") } } }
        // The clock in the menu bar may jump. The one used for waiting may not.
        let c0 = Engine(store: Store(folder: "/dev/null/none"), runner: Runner(), levels: FakeLevels()).clock(); if abs(c0.timeIntervalSince(Date())) < 86400 { bad("waiting depends on the clock in the menu bar", "\(c0)") }; var prev = Steady.now; for _ in 0..<100000 { let n = Steady.now; if n < prev { bad("time went backwards", "") }; prev = n }
        // The trackpad list is left alone during sleep and read once after it.
        let z = TouchSource(); z.start(); let n0 = z.starts; z.asleep = true; z.start(); z.start(); if z.starts != n0 { bad("trackpads are restarted during sleep", "") }; z.asleep = false; spin(1); if z.starts != n0 + 1 { bad("a trackpad added during sleep is missed", "\(z.starts - n0)") }; z.stop()
        r = Rig(); for f in [R, 0, R, 0] as [UInt64] { r.flags = f; r.pass(0.08); r.look() }; if !r.e.locked { bad("double tap didn't lock", "") }; for _ in 0..<10 { r.pass(1); r.look() }; if r.e.locked { bad("the lock doesn't end by itself", "") }
        r = Rig(); r.press(); r.began(p(127, 20)); r.pass(0.6); if r.pointer.down { bad("the pointer stays frozen when touches stop", "") }
        // One long hold, one finger, one hundred thousand positions.
        r = Rig(); r.press(); r.began(p(127, 40)); for i in 0..<20000 { r.moved(p(127, 40 + sin(Double(i) / 20) * 10)) }; if !(0...1).contains(r.levels.values[.volume]!) { bad("volume left its range", "") }; r.send(.ended)
        // Resting on the edge must not drift.
        r = Rig(); r.press(); r.began(p(127, 40)); var g = Dice(3); for _ in 0..<5000 { r.moved(p(127 + g.gauss() * 0.03, 40 + g.gauss() * 0.03)) }; let v = r.levels.values[.volume]!; if abs(v - 0.5) > 0.01 { bad("a resting finger drifts", "\(v)") }
        // Up and back down by the same way ends where it began.
        r = Rig(); r.levels.values[.volume] = 0.4; r.press(); r.began(p(127, 20)); for i in Array(0...30) + Array((0...30).reversed()) { r.moved(p(127, 20 + Double(i))) }; if abs(r.levels.values[.volume]! - 0.4) > 0.001 { bad("up and back isn't where it began", "\(r.levels.values[.volume]!)") }
        // Steps: as many presses as the finger travelled, however fast.
        for (jump, label) in [(1.0, "slow"), (40.0, "one jump")] { r = Rig(); r.store.config.layout.left = PadSlider(.tabs); r.press(); r.began(p(3, 10)); var y = 10.0; while y < 50 { y = min(50, y + jump); r.moved(p(3, y)) }; if r.log.count != 5 { bad("wrong number of steps", "\(label): \(r.log.count) instead of 5") } }
        finish("exact situations", "14 situations")
    }
    static func drain() { RunLoop.main.run(until: Date().addingTimeInterval(0.004)) }

    /// Contacts laid out the way MultitouchSupport does: 96 bytes each.
    final class Frames {
        let data = UnsafeMutableRawPointer.allocate(byteCount: 96 * 64, alignment: 8); init() { memset(data, 0, 96 * 64) }; deinit { data.deallocate() }
        func set(_ c: [(id: Int32, x: Double, y: Double, state: Int32)], raw: Bool = false) { for (i, f) in c.enumerated() { let q = data + i * 96; q.storeBytes(of: f.id, toByteOffset: 16, as: Int32.self); q.storeBytes(of: f.state, toByteOffset: 20, as: Int32.self); q.storeBytes(of: Float(raw ? f.x : f.x / 130), toByteOffset: 32, as: Float.self); q.storeBytes(of: Float(raw ? f.y : f.y / 82), toByteOffset: 36, as: Float.self) } }
    }

    // MARK: Broken touch data

    static func touch(_ c: String) -> Never {
        limit(5, "touch \(c)"); let v: Double = c.contains("nan") ? .nan : c.contains("inf") ? .infinity : c.contains("huge") ? 1e30 : 0
        let r = Rig(), t = TouchSource(), dev = UnsafeMutableRawPointer(bitPattern: 0x1000)!, f = Frames(); t.plug(dev, Pad.practice); t.awake = { true }; t.handler = { r.e.handle($0) }
        r.store.config.layout.left = PadSlider(.tabs); r.press()
        if c == "count" { t.frame(dev, f.data, -5); t.frame(dev, nil, 3); t.frame(dev, f.data, 0); drain(); finish("touch \(c)", "survived") }
        for start in [p(65, 80), p(127, 30), p(3, 30), p(65, 30)] {
            f.set([(1, start.x, start.y, 4)]); t.frame(dev, f.data, 1); f.set([(1, start.x, v, 4)], raw: true); t.frame(dev, f.data, 1); f.set([(1, v, 0.5, 4)], raw: true); t.frame(dev, f.data, 1); f.set([(1, start.x, start.y + 1, 4)]); t.frame(dev, f.data, 1); t.frame(dev, f.data, 0); drain()
            f.set([(1, v, v, 4)], raw: true); t.frame(dev, f.data, 1); t.frame(dev, f.data, 1); t.frame(dev, f.data, 0); drain()
        }
        if !r.levels.values.values.allSatisfy({ $0.isFinite && (0...1).contains($0) }) { bad("level out of range", "\(r.levels.values)") }; if r.log.count > 40 { bad("a flood of key presses", "\(r.log.count)") }
        r.quiet(c); finish("touch \(c)", "survived, \(r.log.count) steps")
    }

    /// Several pretend trackpads on their own threads while the settings and the key change on the main one.
    static func frames(_ n: Int, _ seed: UInt64) -> Never {
        limit(300, "frames"); let r = Rig(), t = TouchSource.shared, gate = r.e.gate; r.press(); var flags = R; let fl = NSLock(); t.awake = { gate.open(fl.withLock { flags }) }
        var began = 0, ended = 0, live = false; t.handler = { ev in switch ev { case .began: if live { bad("a touch began twice", "") }; began += 1; live = true; case .ended, .cancelled: if !live { bad("a lift without a touch", "") }; ended += 1; live = false; case .moved: break }; r.e.handle(ev) }
        var seen = 0; t.watcher = { f, _ in seen += f.count }
        let one = CommandLine.arguments.contains("--one"), group = DispatchGroup(); var done = false; let dl = NSLock()
        for w in 0..<(one ? 1 : 3) { let dev = UnsafeMutableRawPointer(bitPattern: 0x1000 * (w + 1))!; t.plug(dev, Pad.practice); group.enter()
            Thread.detachNewThread { var d = Dice(seed &+ UInt64(w)); let f = Frames(); var x = 65.0, y = 40.0
                for _ in 0..<n { let c = d.chance(0.1) ? 0 : d.chance(0.05) ? d.roll(12) : 1; if d.chance(0.05) { x = d.real(0, 130); y = d.real(0, 82) }; x += d.gauss(); y += d.gauss(); f.set((0..<c).map { (Int32($0), x + Double($0) * 5, y, Int32(d.chance(0.95) ? 4 : d.roll(8))) }); t.frame(dev, f.data, c); usleep(60) }
                f.set([]); t.frame(dev, f.data, 0); group.leave() } }
        group.notify(queue: .main) { dl.withLock { done = true } }
        var d = Dice(seed ^ 99), turns = 0
        while !dl.withLock({ done }) { turns += 1; RunLoop.main.run(until: Date().addingTimeInterval(0.001)); let on = d.chance(0.8); fl.withLock { flags = on ? R : 0 }; r.flags = on ? R : 0; r.pass(0.01); r.look(); t.watching = d.chance(0.5); if !one, d.chance(0.05) { let dev = UnsafeMutableRawPointer(bitPattern: 0x2000)!; t.unplug(dev); t.plug(dev, Pad.practice) }; if d.chance(0.05) { r.store.config.layout = layout(&d) } }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3)); r.quiet("frames")
        if one, began != ended { bad("touches that never ended", "\(began) began, \(ended) ended") }
        finish("frames from \(one ? "one trackpad" : "three trackpads at once")", "\(n * (one ? 1 : 3)) frames, \(began) touches, \(seen) dots, \(turns) turns of the interface")
    }

    // MARK: Settings files

    static func settings(_ c: String) -> Never {
        limit(c == "noise" ? 90 : 15, "settings \(c)"); let home = NSTemporaryDirectory() + "macropad-stress-\(getpid())", file = home + "/settings.json", fm = FileManager.default; try? fm.createDirectory(atPath: home, withIntermediateDirectories: true)
        func leave(_ s: String) -> Never { r0?.flush(); try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home); try? fm.removeItem(atPath: home); finish("settings \(c)", s) }
        var r0: Store?; var c0 = Config(); c0.welcomed = true; c0.shapes.append(PadShape(name: "Mine", action: PadAction(.lastApp), samples: [PadShape.circle])); c0.layout.buttons = [PadAction("Own", "star", "k"), PadAction(.mute)]; c0.apps = [AppLayout(bundle: "a", name: "A", layout: c0.layout), AppLayout(bundle: "b", name: "B", layout: PadLayout())]
        let good = try! JSONEncoder().encode(c0); var j = try! JSONSerialization.jsonObject(with: good) as! [String: Any]
        func write(_ d: Data) { fm.createFile(atPath: file, contents: d) }; func write(_ j: [String: Any]) { write(try! JSONSerialization.data(withJSONObject: j)) }
        /// Loads it, uses it, changes one thing, loads it again. A person's own things must survive or be kept somewhere.
        func kept(_ mine: Bool, apps: Int = 2) {
            let s = Store(folder: home); r0 = s; s.config.strictness = 0.7; s.flush(); let again = Store(folder: home).config, backup = ((try? fm.contentsOfDirectory(atPath: home)) ?? []).contains { $0.hasPrefix("settings-") }
            if mine, !again.shapes.contains(where: { $0.name == "Mine" }) { bad(backup ? "a taught shape is gone, though a copy of the file is kept" : "a taught shape is lost for good", "shapes \(again.shapes.map(\.name))") }
            if again.apps.count < apps { bad(backup ? "app layouts are gone, though a copy of the file is kept" : "app layouts are lost for good", "\(again.apps.count) of \(apps)") }
            if again.layout.buttons.first?.name != "Own" { bad(backup ? "the layout is gone, though a copy of the file is kept" : "the layout is lost for good", "\(again.layout.buttons.map(\.label))") }
        }
        switch c {
        case "same": write(good); let s = Store(folder: home); if s.config != c0 { bad("not the same after saving and loading", "") }; kept(true)
        case "file":      // a real settings file, from a copy: nothing may be lost or flagged
            let from = ProcessInfo.processInfo.environment["FILE"]!, d = try! Data(contentsOf: URL(fileURLWithPath: from)); write(d); let s = Store(folder: home); if s.problem != nil { bad("flagged", s.problem!) }
            let was = s.config.oneHand; s.config.oneHand.toggle(); s.config.oneHand = was; s.flush(); let a = try! JSONSerialization.jsonObject(with: d) as! NSDictionary, b = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: file))) as! NSDictionary; if a != b { bad("changed by loading and saving", "") }
        case "cut": var worst = 0; for n in stride(from: 0, to: good.count, by: 37) { write(good.prefix(n)); _ = Store(folder: home); worst += 1 }; leave("\(worst) cut-off files loaded without a crash")
        case "noise": var d = Dice(5); for _ in 0..<3000 { var b = good; for _ in 0..<(1 + d.roll(6)) { b[d.roll(b.count)] = UInt8(d.roll(256)) }; write(b); let s = Store(folder: home); use(s.config) }; leave("3000 damaged files loaded and used")
        case "oneBadShape": var s = j["shapes"] as! [[String: Any]]; s[1]["action"] = ["kind": "teleport"]; j["shapes"] = s; write(j); kept(true)
        case "oneBadApp": var s = j["apps"] as! [[String: Any]]; s[1]["layout"] = 5; j["apps"] = s; write(j); kept(true, apps: 1)
        case "newerVersion":      // a later version adds a kind of button this one doesn't know, and leaves out something old
            var l = j["layout"] as! [String: Any], b = l["buttons"] as! [[String: Any]]; b[1]["kind"] = "somethingNew"; l["buttons"] = b; l["corners"] = 4; l["draw"] = nil; j["layout"] = l; var s = j["shapes"] as! [[String: Any]]; for i in s.indices { s[i]["anyDirection"] = nil }; j["shapes"] = s; write(j); kept(true)
        case "extreme":
            for (k, v) in [("speed", 1e300), ("speed", -5), ("speed", 0), ("strictness", 1e9), ("strictness", -1e9)] as [(String, Double)] { var x = j; x[k] = v; write(x); use(Store(folder: home).config) }
            for v in [-50, 0, 1e6, 1e300] as [Double] { var x = j; x["sizes"] = ["side": v, "top": v, "bottom": v]; write(x); let s = Store(folder: home); use(s.config); let g = PadGeometry(s.config.layout, s.config.sizes, size: Pad.practice); if g.parts.contains(where: { $0.rect.width < 0 || $0.rect.minX < -0.01 || $0.rect.width > 131 || $0.rect.height > 83 }) { bad("parts bigger than the pad", "\(v): \(g.parts.map(\.rect))") } }
            var x = j, l = j["layout"] as! [String: Any]; l["buttons"] = Array(repeating: (l["buttons"] as! [Any])[0], count: 5000); x["layout"] = l; write(x); let s = Store(folder: home); use(s.config); if s.config.layout.buttons.count > 8 { bad("more buttons than can be shown", "\(s.config.layout.buttons.count)") }
        case "oddShapes": var c1 = c0; c1.shapes = [PadShape(name: "", action: PadAction(.none), samples: []), PadShape(name: "E", action: PadAction(.none), samples: [[]]), PadShape(name: "D", action: PadAction(.none), samples: [[.zero]]), PadShape(name: "Z", action: PadAction(.none), samples: [[.zero, .zero, .zero]]), PadShape(name: "H", action: PadAction(.none), samples: [[CGPoint(x: -1e300, y: 0), CGPoint(x: 1e300, y: 1)]])]; write(try! JSONEncoder().encode(c1)); use(Store(folder: home).config)
        case "locked": write(good); try! fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file); let s = Store(folder: home); if s.problem == nil { bad("a file that can't be opened is not mentioned", "") }; r0 = s; s.config.speed = 1.5; s.flush(); try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: home + "/settings-unreadable.json"); if fm.fileExists(atPath: file), (try? Data(contentsOf: URL(fileURLWithPath: file))) != nil, !((try? fm.contentsOfDirectory(atPath: home)) ?? []).contains(where: { $0.hasPrefix("settings-") }) { bad("a file that couldn't be opened was replaced", "no copy kept") }
        case "readOnly": write(good); try! fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: home); let s = Store(folder: home); r0 = s; s.config.speed = 1.5; s.flush(); if s.problem == nil { bad("no warning that settings can't be saved", "") }; if s.config.speed != 1.5 { bad("the change is lost while running", "") }
        case "twice": write(Data("{".utf8)); _ = Store(folder: home); try! Data("{\"mine\":1".utf8).write(to: URL(fileURLWithPath: file)); _ = Store(folder: home); let l = try! fm.contentsOfDirectory(atPath: home).filter { $0.hasPrefix("settings-") }; _ = Store(folder: home); if l.count != (try! fm.contentsOfDirectory(atPath: home).filter { $0.hasPrefix("settings-") }).count { bad("every start keeps another copy", "") }; if l.count < 2 { bad("a second damaged file overwrites the first copy", "\(l)") }
        default: print("unknown case"); exit(2)
        }
        leave("done")
    }
    /// Puts a loaded configuration to work: every part touched, slid, tapped and drawn.
    static func use(_ c: Config) {
        let r = Rig(); r.store.config = c; r.store.config.on = true; r.store.config.key = .rightCommand
        for (a, b) in [(p(2, 10), p(2, 60)), (p(128, 60), p(128, 10)), (p(30, 2), p(100, 2)), (p(65, 80), p(65, 80)), (p(40, 30), p(90, 60)), (p(5, 80), p(125, 80))] { r.press(); r.began(a); for i in 1...12 { r.moved(p(a.x + (b.x - a.x) * Double(i) / 12, a.y + (b.y - a.y) * Double(i) / 12)) }; r.send(.ended); if r.log.count > 60 { bad("a flood of key presses", "\(r.log.count) from one slide") }; r.log = [] }
        for v in r.levels.values.values where !(v.isFinite && v >= 0 && v <= 1) { bad("level out of range", "\(v)") }
        r.quiet("settings")
    }

    // MARK: Shapes

    /// A hand-drawn version: tilted, stretched, wobbly, unevenly sampled, started anywhere if closed.
    static func hand(_ s: [CGPoint], _ d: inout Dice, tilt: Double, stretch: Double, wobble: Double, closed: Bool) -> [CGPoint] {
        var q = Recognizer.resample(s); if closed { let k = d.roll(q.count - 1); q = Array(q[k...] + q[1...max(1, k)]); if k == 0 { q = Recognizer.resample(s) }; if d.chance(0.5) { q.reverse() } }
        let a = d.gauss() * tilt * .pi / 180, sx = 1 + d.gauss() * stretch, sy = 1 + d.gauss() * stretch, size = d.real(18, 45), c = p(d.real(35, 95), d.real(20, 45)); var nx = 0.0, ny = 0.0
        return q.compactMap { o in nx = nx * 0.8 + d.gauss() * wobble; ny = ny * 0.8 + d.gauss() * wobble; if d.chance(0.15) { return nil }; let x = o.x * sx + nx, y = o.y * sy + ny; return p(c.x + (x * cos(a) - y * sin(a)) * size, c.y + (x * sin(a) + y * cos(a)) * size) }
    }
    static func shapes(_ n: Int, _ seed: UInt64) -> Never {
        var d = Dice(seed); let set = PadShape.starters, closed = [true, false, false, false]; print("      hand-drawn versions of the four shapes, \(n) each")
        for (label, tilt, stretch, wobble) in [("careful", 3.0, 0.05, 0.004), ("normal", 7.0, 0.12, 0.010), ("hurried", 13.0, 0.22, 0.020)] {
            for strict in [0.0, 0.5, 1.0] {
                var row: [String] = [], wrongAll = 0; for (i, s) in set.enumerated() { var right = 0, wrong = 0; let base = s.samples[0]; let w = Double(max(base.map(\.x).max()! - base.map(\.x).min()!, 0.1))
                    for _ in 0..<n { let v = Recognizer.judge(hand(base.map { p($0.x / w, $0.y / w) }, &d, tilt: tilt, stretch: stretch, wobble: wobble, closed: closed[i]), set, strictness: strict); if v.match?.id == s.id { right += 1 } else if v.match != nil { wrong += 1 } }
                    wrongAll += wrong; row.append("\(s.name) \(String(format: "%.1f", Double(right) / Double(n) * 100))%") }
                let share = Double(wrongAll) / Double(n * set.count) * 100; print("      \(label), \(strict == 0 ? "relaxed" : strict == 1 ? "exact" : "middle"): \(row.joined(separator: ", ")), wrong shape \(String(format: "%.2f", share))%"); if share > 1 { bad("hand-drawn shapes run the wrong thing", "\(label) \(strict): \(share)%") }
            }
        }
        // Things nobody meant as a shape.
        for strict in [0.0, 0.5, 1.0] { var hit: [String: Int] = [:], total = 0, arcs = 0, arcHits = 0
            for i in 0..<(n * 4) { var q: [CGPoint] = []; let a = p(d.real(20, 110), d.real(5, 60))
                switch i % 4 {
                case 0: let b = p(d.real(20, 110), d.real(5, 60)); q = (0...30).map { let t = Double($0) / 30; return p(a.x + (b.x - a.x) * t + d.gauss() * 0.3, a.y + (b.y - a.y) * t + d.gauss() * 0.3) }           // swipe
                case 1: var c = a, h = d.real(0, 6.28), turn = 0.0; q = (0...60).map { _ in turn = turn * 0.9 + d.gauss() * 0.1; h += turn; c.x += cos(h) * 1.5; c.y += sin(h) * 1.5; return c }                       // scribble
                case 2: let r = d.real(10, 25), s = d.real(0, 6.28), span = d.real(0.8, 3.4); q = (0...30).map { let t = s + span * Double($0) / 30; return p(65 + cos(t) * r, 35 + sin(t) * r) }                                // arc
                default: q = (0..<(4 + d.roll(4))).map { _ in p(d.real(20, 110), d.real(5, 60)) } }                                                                                                                                      // zigzag
                if Recognizer.length(q) > 18 { if i % 4 == 2 { arcs += 1 } else { total += 1 }; if let m = Recognizer.judge(q, set, strictness: strict).match { if i % 4 == 2 { arcHits += 1 } else { hit["\(["swipe", "scribble", "arc", "zigzag"][i % 4]) as \(m.name)", default: 0] += 1 } } } }
            let all = hit.values.reduce(0, +); print("      round bends taken for a corner, tick or roof, \(strict == 0 ? "relaxed" : strict == 1 ? "exact" : "middle"): \(String(format: "%.1f", Double(arcHits) / Double(arcs) * 100))%"); print("      swipes, scribbles and zigzags, \(strict == 0 ? "relaxed" : strict == 1 ? "exact" : "middle"): \(String(format: "%.2f", Double(all) / Double(total) * 100))% taken for one  \(hit.sorted { $0.value > $1.value }.prefix(4).map { "\($0.key) \($0.value)" }.joined(separator: ", "))"); if strict == 0.5, Double(all) / Double(total) > 0.03 { bad("random lines run something", "\(all) of \(total)") } }
        finish("shapes", "\(n * 4 * 9 + n * 12) drawings, seed \(seed)")
    }

    // MARK: Size and speed

    static func scale() -> Never {
        for n in [100, 1000, 10000, 100000] { limit(60, "scale")
            for (what, start) in [("sliding", p(127, 40)), ("drawing", p(65, 40))] { let r = Rig(); r.press(); r.began(start); var last = 0.0; for i in 0..<n { let q = p(start.x + sin(Double(i) / 9) * 5, start.y + cos(Double(i) / 9) * 5); if i > n - 50 { last = max(last, ms { r.moved(q) }) } else { r.moved(q) } }; let lift = ms { r.send(.ended) }
                print(String(format: "      %@ through %d positions: worst of the last moves %.3f ms, lifting %.2f ms", what, n, last, lift)); if last > 4 { bad("a long \(what == "sliding" ? "slide" : "drawing") gets slow", String(format: "%.1f ms a move after %d", last, n)) }; if lift > 100 { bad("lifting after a long line is slow", String(format: "%.0f ms", lift)) } } }
        let line = (0...200).map { p(30 + Double($0) * 0.3, 30 + sin(Double($0) / 10) * 12) }
        for n in [4, 50, 300] { let s = (0..<n).map { i in PadShape(name: "S\(i)", action: PadAction(.none), samples: (0..<8).map { k in PadShape.circle.map { p($0.x + Double(k) * 0.01, $0.y * (1 + Double(i) * 0.01)) } }) }; let closedLine = PadShape.circle.map { p(65 + $0.x * 20, 40 + $0.y * 14) }
            let t = ms { for _ in 0..<5 { _ = Recognizer.judge(closedLine, s, strictness: 0.5) } } / 5, t2 = ms { for _ in 0..<5 { _ = Recognizer.judge(line, s, strictness: 0.5) } } / 5; print(String(format: "      comparing with %d shapes of 8 drawings: %.1f ms closed, %.1f ms open", n, t, t2)); if n == 50, t > 50 { bad("fifty shapes make lifting slow", String(format: "%.0f ms", t)) } }
        let home = NSTemporaryDirectory() + "macropad-stress-\(getpid())", s = Store(folder: home); s.config.shapes = (0..<50).map { i in PadShape(name: "S\(i)", action: PadAction(.none), samples: Array(repeating: Recognizer.resample(PadShape.circle), count: 8)) }; s.config.apps = Template.all.map { AppLayout(bundle: $0.bundle, name: $0.name, layout: $0.layout) }
        var worst = 0.0; for i in 0..<40 { worst = max(worst, ms { s.config.strictness = Double(i) / 40 }) }; let whole = ms { s.flush() }; let kb = ((try? FileManager.default.attributesOfItem(atPath: home + "/settings.json")[.size]) as? Int ?? 0) / 1024; print(String(format: "      a full set-up (%d KB): each change holds the interface up for %.2f ms, writing takes %.0f ms", kb, worst, whole)); if worst > 60 { bad("dragging a control is jerky with many shapes", String(format: "%.0f ms a step", worst)) }; try? FileManager.default.removeItem(atPath: home)
        s.flush(); try? FileManager.default.removeItem(atPath: home); let k = ms { for _ in 0..<200 { _ = KeyCombo("z").virtualKey } } / 200, m = ms { for _ in 0..<200 { _ = KeyCombo("m").virtualKey } } / 200; print(String(format: "      finding a letter on the keyboard: %.3f to %.3f ms", min(k, m), max(k, m))); if max(k, m) > 4 { bad("finding a key is slow", "\(max(k, m))") }
        let look = ms { for _ in 0..<2000 { _ = KeyWatcher.look() } } / 2000; print(String(format: "      one look at the keyboard: %.4f ms", look))
        if Volume.level != nil { let g = ms { for _ in 0..<500 { _ = Volume.level } } / 500; var w = 0.0; for _ in 0..<200 { if let same = Volume.level { w = max(w, ms { Volume.level = same }) } }; print(String(format: "      volume: reading %.3f ms, setting it to what it already is %.2f ms at worst", g, w)); if w > 30 { bad("setting the volume holds everything up", "\(w) ms") } }
        finish("size and speed", "done")
    }

    /// A screen that can't be dimmed, with the key pressed again and again.
    static func displays(_ n: Int) -> Never {
        limit(120, "displays"); let s = Displays(); var back = 0, last = 0.0; let t = Date()
        let one = ms { var done = false; s.begin(987_654) { _ in done = true }; while !done { drain() } }
        for _ in 0..<n { s.begin(987_654) { _ in back += 1; last = Date().timeIntervalSince(t) } }
        while back < n { drain() }
        print(String(format: "      one lookup %.0f ms, %d key presses in a row answered after %.2f s", one, n, last)); if s.searches > 2 { bad("a screen that can't be dimmed is searched for at every key press", "\(s.searches) times") }; if last > 1 { bad("a screen that can't be dimmed makes the next answer wait", String(format: "%.1f s after %d presses", last, n)) }
        let g = DispatchGroup(); for w in 0..<4 { DispatchQueue.global().async(group: g) { for i in 0..<5000 { s.set(CGDirectDisplayID(987_000 + w), Double(i) / 5000); _ = s.known(987_000); if i % 500 == 0 { s.forget() } } } }; g.wait(); s.settle(); finish("screens", "\(n) lookups, 20000 levels from four threads")
    }
}
