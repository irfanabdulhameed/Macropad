import AppKit
import SwiftUI

/// Everything the on-screen indicator can show.
enum HUDState: Equatable {
    case hidden, map
    case level(PadSlider, Double?, fine: Bool)
    case steps(PadSlider, up: Bool?, count: Int, fine: Bool)
    case buttons(Int, cancelling: Bool)
    case done(String, String)
    case drawing
    case matched(PadShape)
    case unsure(PadShape?, PadShape?)
    case permission(String)
    case unavailable(String, String, String)      // name, symbol, reason
    case locked
    var stays: Bool { self == .map || self == .locked }
}

final class HUDModel: ObservableObject {
    @Published var state = HUDState.hidden
    @Published var trail: [CGPoint] = []      // millimetres
    @Published var layout = PadLayout()
    @Published var sizes = PadSizes()
    @Published var pad = Pad.practice
    @Published var levels: [Side: Double] = [:]
    @Published var locked = false
    @Published var key = HoldKey.rightCommand
}

enum Pad { /// A trackpad of a common laptop size, used when none is connected.
    static let practice = CGSize(width: 130, height: 82) }

/// What just happened, for the first run and the practice page.
enum Outcome: Equatable { case mapShown, slid(SliderKind, Double), stepped(SliderKind), ran(PadAction), drew(PadShape), unsure, cancelled, needsPermission }

/// Turns finger movement into levels, presses and shapes. Main thread only.
/// The real trackpad and the practice pad both come through here, so practice behaves like the real thing.
final class Engine: ObservableObject {
    enum Origin { case pad, practice }
    let store: Store, hud = HUDModel(), runner: Runner, levels: LevelSource
    @Published private(set) var locked = false
    /// Practice pretends to be inside this app. Nil means the layout for everywhere.
    @Published var pretend: String?
    var pointer: PointerHold? = PointerHold()
    var tick: (Bool) -> Void = { _ in }
    var frontmost: () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
    var clock: () -> Date = { Steady.now }
    /// False when there is no trackpad and no practice window: then the map would only be in the way.
    var useful: () -> Bool = { true }
    /// False while the Mac is locked or someone else is using it. Practice needs a window, so it doesn't ask.
    var present: () -> Bool = { true }
    /// Read once, on lift, by VoiceOver.
    var announce: (String) -> Void = { _ in }
    let gate = Gate()
    /// Hiding after a while. The checks replace it, so they don't have to wait.
    var later: (TimeInterval, DispatchWorkItem) -> Void = { DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1) }
    var happened: (Outcome) -> Void = { _ in }
    /// While a shape is being taught, lines go here and nothing runs.
    var teach: (([CGPoint], CGSize) -> Void)? { teachers.last?.got }
    private var teachers: [(who: UUID, got: ([CGPoint], CGSize) -> Void)] = []
    /// Only while the window that teaches is in front. Behind another app, the pad works as always.
    var teachable: () -> Bool = { true }
    func startTeaching(_ who: UUID, _ f: @escaping ([CGPoint], CGSize) -> Void) { stopTeaching(who); teachers.append((who, f)) }
    /// The newest drawing area gets the lines. When it goes away, the one that was there before has them again.
    func stopTeaching(_ who: UUID) { teachers.removeAll { $0.who == who } }
    /// Where the latest touch came from.
    private(set) var lastOrigin = Origin.pad
    /// The last line that wasn't recognised, so it can be taught afterwards.
    private(set) var lastStroke: [CGPoint] = []

    private struct Session {
        var id: Int, origin: Origin, zone: Zone, layout: PadLayout, geo: PadGeometry, finger: Int32, last: CGPoint, start: CGPoint, path: [CGPoint]
        var level: Double?, pending = 0.0, blocked = false, carry = 0.0, fine = false, count = 0, up: Bool?, engaged = false, chosen = 0, away = false, atEnd = false, teaching = false
    }
    /// A slide that ended before the monitor had answered. It is carried out when the answer comes, unless that takes too long.
    private var owed: (id: Int, slider: PadSlider, change: Double, until: Date)?
    private var s: Session?, serial = 0, watchdog: Timer?, lastFrame = Steady.now, hide: DispatchWorkItem?
    var busy: Bool { s != nil }

    init(store: Store, runner: Runner = Runner(), levels: LevelSource = Levels()) {
        self.store = store; self.runner = runner; self.levels = levels
        runner.pressed = { [weak self] in self.map { $0.ownPress = $0.clock() } }
    }
    private var c: Config { store.config }
    /// Also called when a setting changes, so the touch thread knows at once.
    func syncGate() { gate.set(on: c.on, key: c.key, held: held, spoiled: spoiled, locked: locked) }
    func layout(_ origin: Origin) -> PadLayout? { let a = c.app(origin == .practice ? pretend : frontmost()); return a?.off == true ? nil : a?.layout ?? c.layout }

    // MARK: The key

    private var ownPress = Date.distantPast, base: KeyWatcher.Look?, downAt: Date?, spoiled = false, tapAt: Date?, mapUp = false, lockEnd: Date?, wasTouched = false, before: (look: KeyWatcher.Look, at: Date)?
    private(set) var held = false

    /// What the keyboard looks like now. Many times a second while the key is held or the pad is locked on, otherwise only when a modifier has moved.
    func look(_ l: KeyWatcher.Look, _ now: Date) {
        // A finger that lands looks for itself, so an older look may still be on its way.
        if let b = before, now < b.at { return }
        defer { before = (l, now); syncGate() }
        guard c.on else { if held || locked { letGo() }; return }
        let alone = c.key.isAlone(l.flags)
        // Reset the count after our own shortcuts, or they would look like the person typing.
        if now.timeIntervalSince(ownPress) < 0.2 { base = l }
        let typed = base.map { l.keys != $0.keys } ?? false, clicked = base.map { l.clicks != $0.clicks } ?? false, moved = base.map { hypot(l.mouse.x - $0.mouse.x, l.mouse.y - $0.mouse.y) > 6 } ?? false
        if alone && !held {
            held = true; downAt = now; spoiled = false; wasTouched = false; mapUp = false; base = l
            // A letter that arrives in the same look belongs to a shortcut that was typed quickly, not to the pad.
            if let b = before, l.keys != b.look.keys, now.timeIntervalSince(b.at) < 0.1, now.timeIntervalSince(ownPress) >= 0.2 { spoil() } else if useful() { levels.warm() }
        } else if held && !alone {
            let quick = downAt.map { now.timeIntervalSince($0) < 0.3 } ?? false, clean = quick && !spoiled && !typed && !clicked && !wasTouched && HoldKey.nothing(l.flags)
            held = false; closeMap()
            if s?.origin == .pad, !locked { cancel() }
            if locked { if clean { unlock() } }
            else if clean, c.oneHand, useful() { if let t = tapAt, now.timeIntervalSince(t) < 0.45 { tapAt = nil; lock(now) } else { tapAt = now } } else { tapAt = nil }
            base = l
        } else if held {
            if typed { spoil() } else if (clicked || moved), !wasTouched, s == nil { spoiled = true; closeMap() }
            if !spoiled, !mapUp, s == nil, !wasTouched, !locked, c.map != .never, useful(), let d = downAt, now.timeIntervalSince(d) >= c.map.rawValue { openMap(.pad) }
        }
        if locked {
            if typed && !held { unlock() } else if s == nil, let e = lockEnd, now >= e { unlock() }
            if s == nil { base = l }
        }
    }
    private func spoil() { spoiled = true; closeMap(); if s?.origin == .pad { cancel() }; if locked { unlock() } }
    /// Whether a touch that starts now belongs to the pad.
    var listening: Bool { c.on && (locked || (held && !spoiled)) }
    private func lock(_ now: Date) { locked = true; hud.locked = true; lockEnd = now.addingTimeInterval(8); show(.locked) }
    func unlock() { locked = false; hud.locked = false; lockEnd = nil; if s?.origin == .pad { cancel() } else { clear() } }
    /// Nobody looks at the keyboard any more, so nothing may stay as it was: not the held key, not the map, not the lock.
    func rest() { letGo(); spoiled = false; tapAt = nil; base = nil; before = nil; syncGate() }
    private func letGo() { held = false; closeMap(); if locked { unlock() }; if s != nil { cancel() } }

    func openMap(_ o: Origin) {
        guard let l = layout(o) else { return }
        mapUp = true; hud.layout = l; hud.sizes = c.sizes; hud.levels = [:]
        for side in Side.allCases where l[side].kind.isLevel { hud.levels[side] = levels.known(l[side].kind) }
        show(.map); happened(.mapShown)
        for side in Side.allCases where l[side].kind.isLevel { let k = l[side].kind; levels.begin(k) { [weak self] r in if case .ready(let v) = r, self?.hud.state == .map { withAnimation(Motion.state) { self?.hud.levels[side] = v } } } }
    }
    func closeMap() { if mapUp { mapUp = false; if hud.state == .map { clear() } } }

    // MARK: The finger

    func handle(_ e: TouchEvent, from origin: Origin = .pad) {
        // The trackpad and the practice mouse never finish what the other began.
        if case .began = e {} else if s?.origin != origin { return }
        lastFrame = clock()
        switch e { case .began(let f, let size): begin(f, size, origin); case .moved(let f): move(f); case .ended: end(); case .cancelled: cancel() }
    }
    private func begin(_ f: Finger, _ size: CGSize, _ origin: Origin) {
        if s != nil { cancel() }
        guard f.at.x.isFinite, f.at.y.isFinite, size.width > 0, size.height > 0, origin == .practice || (listening && present()), let l = layout(origin) else { return }
        let teaching = teach != nil && teachable(), g = PadGeometry(l, c.sizes, size: size), z: Zone = teaching ? .middle : g.zone(at: f.at)
        wasTouched = true; mapUp = false; lastOrigin = origin; hide?.cancel(); serial += 1
        if z == .middle, !teaching, !l.draw { clear(); return }
        var n = Session(id: serial, origin: origin, zone: z, layout: l, geo: g, finger: f.id, last: f.at, start: f.at, path: [f.at]); n.teaching = teaching
        hud.layout = l; hud.sizes = c.sizes; hud.pad = size; hud.trail = []
        if origin == .pad { pointer?.hold(shield: z != .middle) }
        s = n; watch()
        switch z {
        case .side(let side):
            let k = l[side]
            if k.kind.isLevel {
                if let o = owed, o.slider.kind == k.kind { owed = nil; if clock() < o.until { s!.pending = o.change } }
                show(.level(k, nil, fine: false)); let id = serial
                levels.begin(k.kind) { [weak self] r in guard let self else { return }; guard self.s?.id == id else { return self.settle(id, r) }
                    switch r { case .ready(let v): self.s!.level = v.isFinite ? min(1, max(0, v)) : 0; let p = self.s!.pending; self.s!.pending = 0; self.change(p); case .none(let why): self.s!.blocked = true; self.show(.unavailable(k.label, k.kind.symbol, why)) } }
            } else { show(.steps(k, up: nil, count: 0, fine: false)) }
        case .button(let i): n.chosen = i; s = n; show(.buttons(i, cancelling: false))
        case .middle: clear()      // whatever was still showing has lost its timer
        }
    }
    private func watch() {
        watchdog?.invalidate()
        // If touch frames stop arriving, the pointer must never stay frozen.
        let w = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.checkFrames() }
        RunLoop.main.add(w, forMode: .common); watchdog = w
    }
    private func settle(_ id: Int, _ r: LevelResult) {
        guard let o = owed, o.id == id else { return }; owed = nil; guard clock() < o.until, c.on else { return }
        switch r {
        case .ready(let v): let new = min(1, max(0, (v.isFinite ? v : 0) + o.change)); levels.set(o.slider.kind, new); happened(.slid(o.slider.kind, new)); if s == nil { show(.level(o.slider, new, fine: false)); hideSoon(0.8) }
        case .none(let why): if s == nil { show(.unavailable(o.slider.label, o.slider.kind.symbol, why)); hideSoon(2) }
        }
    }
    func checkFrames() { if s?.origin == .pad, clock().timeIntervalSince(lastFrame) > 0.5 { cancel() } }
    /// 1 on the edge itself, falling to a quarter 11 mm further in, which is 25 mm from the rim at the starting size. Slow means exact.
    static func speed(_ away: Double) -> Double { let t = min(1, max(0, (away - 1) / 10)); return 1 - 0.75 * t * t * (3 - 2 * t) }

    private func move(_ fingers: [Finger]) {
        guard var n = s else { return }
        // A second finger means a macOS gesture.
        guard fingers.count == 1, let f = fingers.first(where: { $0.id == n.finger }), f.at.x.isFinite, f.at.y.isFinite else { return cancel() }
        let was = n.last; n.last = f.at; if n.zone == .middle { n.path.append(f.at) }
        if n.origin == .pad { pointer?.pin() }
        switch n.zone {
        case .side(let side):
            let r = n.geo.rect(n.zone), away = side == .left ? f.at.x - r.maxX : side == .right ? r.minX - f.at.x : f.at.y - r.maxY, v = Self.speed(away)
            n.fine = v < 0.7; s = n
            let d = (side == .bottom ? f.at.x - was.x : f.at.y - was.y) * v * c.speed, k = n.layout[side]
            if n.blocked { return }
            if k.kind.isLevel { change(d / (side == .bottom ? r.width : r.height) * 1.25) } else { steps(k, d) }
        case .button:
            let r = n.geo.rect(.button(0)), i = min(n.layout.buttons.count - 1, max(0, Int(f.at.x / r.width))), away = f.at.y < r.minY - 8
            if i != n.chosen || away != n.away { if !away { tick(false) }; n.chosen = i; n.away = away; show(.buttons(i, cancelling: away)) }
            s = n
        case .middle:
            if !n.engaged, hypot(f.at.x - n.start.x, f.at.y - n.start.y) > 3 { n.engaged = true; hud.trail = n.path; show(.drawing) } else if n.engaged { hud.trail.append(f.at) }
            s = n
        }
    }
    private func change(_ d: Double) {
        guard var n = s, case .side(let side) = n.zone else { return }
        let k = n.layout[side]
        guard let old = n.level else { n.pending += d; s = n; return }
        let new = min(1, max(0, old + d)), end = new == 0 || new == 1
        n.level = new
        if new != old { levels.set(k.kind, new); if end && !n.atEnd { tick(true) } else if Int(new * 16) != Int(old * 16) { tick(false) } }
        n.atEnd = end; s = n; show(.level(k, new, fine: n.fine)); if new != old { happened(.slid(k.kind, new)) }
    }
    private func steps(_ k: PadSlider, _ d: Double) {
        guard var n = s else { return }
        n.carry += d
        while abs(n.carry) >= k.kind.step {
            let up = n.carry > 0; n.carry -= up ? k.kind.step : -k.kind.step
            switch runner.step(k, up: up, practice: n.origin == .practice) {
            case .permission: n.blocked = true; s = n; show(.permission(k.label)); happened(.needsPermission); return
            case .reason(let why): n.blocked = true; s = n; show(.unavailable(k.label, k.kind.symbol, why)); return
            case nil: n.count = up == (n.up ?? up) ? n.count + 1 : 1; n.up = up; if k.kind != .scroll { tick(false) }; happened(.stepped(k.kind))
            }
        }
        s = n; show(.steps(k, up: n.up, count: n.count, fine: n.fine))
    }
    private func end() {
        guard let n = s else { return }
        finish()
        switch n.zone {
        case .side(let side):
            if n.level == nil, n.pending != 0, !n.blocked { owed = (n.id, n.layout[side], n.pending, clock().addingTimeInterval(1.5)); hideSoon(1.5) }
            else if n.blocked { hideSoon(hud.state.isPermission ? 4 : 2) } else { hideSoon(0.8); let k = n.layout[side]; if let v = n.level { announce("\(k.label), \(Int((v * 100).rounded())) percent") } else if n.count > 0 { announce(k.label) } }
        case .button(let i): _ = i; if n.away { clear(); happened(.cancelled); announce("Cancelled") } else { perform(n.layout.buttons[n.chosen], n.origin) }
        case .middle:
            guard Recognizer.length(n.path) > 18 else { if n.engaged { clear() }; return }      // a still tap stays a normal click
            if n.teaching { clear(); teach?(n.path, n.geo.size); return }
            let v = Recognizer.judge(n.path, c.shapes, strictness: c.strictness)
            if let m = v.match { happened(.drew(m)); perform(m.action, n.origin, shape: m) }
            else { lastStroke = n.path; show(.unsure(v.nearest, v.second)); happened(.unsure); announce("Shape not recognised"); hideSoon(5) }
        }
    }
    private func perform(_ a: PadAction, _ origin: Origin, shape: PadShape? = nil) {
        switch runner.run(a, practice: origin == .practice) {
        case nil: tick(true); show(shape.map { .matched($0) } ?? .done(a.label, a.icon)); happened(.ran(a)); announce(a.label); hideSoon(shape == nil ? 0.8 : 1.3)
        case .permission: show(.permission(a.label)); happened(.needsPermission); announce("\(a.label) needs one more step in System Settings"); hideSoon(4)
        case .reason(let why): announce("\(a.label). \(why)"); show(.unavailable(a.label, a.icon, why)); hideSoon(2)
        }
    }
    /// The practice pad has gone away with the mouse button still down, so no lift will come.
    func cancelPractice() { if s?.origin == .practice { cancel() } }
    func cancel() { guard s != nil else { return }; finish(); clear() }
    private func finish() { watchdog?.invalidate(); watchdog = nil; s = nil; serial += 1; pointer?.release(); if locked { lockEnd = clock().addingTimeInterval(8) } }

    /// "This is a Tick": keeps the line that wasn't recognised as another sample.
    func teachLast(_ shape: PadShape) {
        guard let i = c.shapes.firstIndex(where: { $0.id == shape.id }), lastStroke.count > 1 else { return }
        store.config.shapes[i].samples = Array((store.config.shapes[i].samples + [Recognizer.resample(lastStroke)]).suffix(8)); show(.done("\(shape.name) learned", "checkmark")); hideSoon(1.2)
    }

    // MARK: The indicator

    private func show(_ st: HUDState) { hide?.cancel(); if hud.key != c.key { hud.key = c.key }; if hud.state != st { let kind = hud.state.kind != st.kind; if kind { withAnimation(hud.state == .hidden ? Motion.enter : Motion.state) { hud.state = st } } else { hud.state = st } } }
    private func clear() { hide?.cancel(); let st: HUDState = locked ? .locked : .hidden; if hud.state != st { withAnimation(Motion.exit) { hud.state = st } } }
    private func hideSoon(_ t: TimeInterval) { hide?.cancel(); let w = DispatchWorkItem { [weak self] in self?.clear() }; hide = w; later(t, w) }
    /// The pointer is over a button in the indicator, so don't take it away.
    func keepShowing() { hide?.cancel() }
    /// It has left. If the pad is already in use again, what shows now isn't that card any more.
    func dismissSoon() { if s == nil { hideSoon(1) } }
    func dismiss() { clear() }
    /// Shows a sample of the indicator where the person has put it.
    func preview() { guard s == nil else { return }; hud.layout = c.layout; hud.sizes = c.sizes; show(.level(PadSlider(.volume), levels.known(.volume) ?? 0.5, fine: false)); hideSoon(1.4) }
}
extension HUDState {
    /// States of one kind update in place. A change of kind crossfades.
    var kind: Int { switch self { case .hidden: return 0; case .map: return 1; case .level: return 2; case .steps: return 3; case .buttons: return 4; case .done: return 5; case .drawing: return 6; case .matched: return 7; case .unsure: return 8; case .permission: return 9; case .unavailable: return 10; case .locked: return 11 } }
    var isPermission: Bool { if case .permission = self { return true }; return false }
    var hasButtons: Bool { switch self { case .unsure, .permission: return true; default: return false } }
}

/// What the touch thread needs to know, kept apart so it never waits for the interface.
final class Gate {
    private let lock = NSLock()
    private var on = true, key = HoldKey.rightCommand, held = false, spoiled = false, locked = false
    func set(on: Bool, key: HoldKey, held: Bool, spoiled: Bool, locked: Bool) { lock.withLock { self.on = on; self.key = key; self.held = held; self.spoiled = spoiled; self.locked = locked } }
    /// The key is held or the pad is locked on, so the passing of time matters.
    var busy: Bool { lock.withLock { held || locked } }
    /// Asked when a finger lands and for every movement after. The key is looked at directly, because the last look can be a tenth of a second old.
    func open(_ flags: UInt64 = CGEventSource.flagsState(.hidSystemState).rawValue) -> Bool { lock.withLock { on && (locked || (key.isAlone(flags) && !(held && spoiled))) } }
}
