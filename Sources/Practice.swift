import AppKit
import SwiftUI

/// The mouse acts as the finger. Everything after that is the real thing: same zones, same indicator, same actions.
struct PracticePad: View {
    @ObservedObject var model: AppModel; @ObservedObject var store: Store
    @ObservedObject var engine: Engine
    var scale = 4.0, glow: Zone?
    @State private var at: CGPoint?; @State var trail: [CGPoint] = []; @GestureState private var touching = false
    init(model: AppModel, store: Store, scale: Double = 4, glow: Zone? = nil) { self.model = model; self.store = store; engine = model.engine; self.scale = scale; self.glow = glow }
    var body: some View {
        let size = Pad.practice, l = model.engine.layout(.practice)
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.03))
            if let l { PadPicture(layout: l, sizes: store.config.sizes, size: size, scale: scale, shapes: store.config.shapes, lit: nil, selected: glow, fingers: at.map { [$0] } ?? [], trail: trail) } else { Text("The pad is off in this app").foregroundStyle(.secondary) }
            RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(at == nil ? Color.primary.opacity(0.14) : Color.accentColor)
        }
        .frame(width: size.width * scale, height: size.height * scale).contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).updating($touching) { _, t, _ in t = true }.onChanged { v in
            let p = CGPoint(x: min(size.width, max(0, v.location.x / scale)), y: min(size.height, max(0, size.height - v.location.y / scale)))
            if at == nil { trail = []; model.engine.handle(.began(Finger(id: 1, at: p), size: size), from: .practice) } else { model.engine.handle(.moved([Finger(id: 1, at: p)]), from: .practice) }
            at = p; if model.engine.hud.state == .drawing { trail = model.engine.hud.trail }
        }.onEnded { _ in at = nil; trail = []; model.engine.handle(.ended, from: .practice) })
        // A drag can also stop without a lift: another window comes up, or this page goes away.
        .onChange(of: touching) { _, t in if !t, at != nil { at = nil; trail = []; model.engine.cancelPractice() } }.onDisappear { model.engine.cancelPractice() }
        .accessibilityLabel("Practice pad. Use the mouse as your finger")
    }
}

struct PracticePage: View {
    @ObservedObject var model: AppModel; @ObservedObject var store: Store; @ObservedObject var engine: Engine
    init(model: AppModel, store: Store) { self.model = model; self.store = store; engine = model.engine }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                PageHead(title: "Practice", text: model.connected ? "Try the pad with the mouse here, or hold \(store.config.key.title) and use your trackpad." : "No trackpad is connected, so your mouse is the finger. Press and drag on the pad. When you connect a Magic Trackpad, \(appName) finds it by itself.")
                Spacer(minLength: 16)
                if !store.config.apps.isEmpty { Picker("Pretend to be in", selection: Binding(get: { engine.pretend }, set: { engine.pretend = $0 })) { Text("Everywhere").tag(String?.none); ForEach(store.config.apps) { Text($0.name).tag(String?.some($0.bundle)) } }.frame(width: 230).font(.system(size: 12)) }
            }
            PracticePad(model: model, store: store, scale: 3.6).frame(maxWidth: .infinity)
            LatestLine(latest: model.latest)
            Card {
                tip("arrow.up.and.down", "Slide along an edge", "Move inwards while sliding for finer steps.")
                tip("hand.tap", "Tap a button at the top", "Or slide across and lift on one. Slide down to cancel.")
                tip("scribble.variable", "Draw a shape in the middle", "One line, without lifting.")
                tip("map", "Hold \(store.config.key.title) and wait", "The map of your pad appears. Try it now.")
            }
            Note(text: "Volume, brightness and Mission Control really happen. Shortcuts are only shown here, because they would land in this window.")
        }.onDisappear { model.engine.pretend = nil }
    }
    private func tip(_ s: String, _ t: String, _ d: String) -> some View { HStack(alignment: .firstTextBaseline, spacing: 10) { Image(systemName: s).frame(width: 20).foregroundStyle(Color.accentColor).accessibilityHidden(true); Text(t).fontWeight(.medium); Text(d).foregroundStyle(.secondary) }.font(.system(size: 12.5)) }
}

/// What just happened, in words. It changes with every movement, so it is drawn by itself.
struct LatestLine: View {
    @ObservedObject var latest: Moment<(n: Int, what: Outcome)?>
    var body: some View {
        HStack(spacing: 8) { Image(systemName: line.0).foregroundStyle(line.2 ? Color.accentColor : Color.secondary).frame(width: 18); Text(line.1).foregroundStyle(line.2 ? Color.primary : Color.secondary) }.font(.system(size: 13, weight: .medium)).frame(height: 20).accessibilityElement(children: .combine)
    }
    private var line: (String, String, Bool) {
        switch latest.now?.what {
        case nil: return ("hand.point.up.left", "What you do shows up here", false)
        case .mapShown: return ("map", "The map is showing", true)
        case .slid(let k, let v): return (k.symbol, "\(k.title) \(Int((v * 100).rounded()))%", true)
        case .stepped(let k): return (k.symbol, k == .custom ? "One step" : "\(k.title), one step", true)
        case .ran(let a): return (a.icon, a.kind == .keys ? "\(a.label), \(a.combo?.title ?? "")" : a.label, true)
        case .drew(let s): return ("scribble.variable", "That's \(Words.a(s.name))", true)
        case .unsure: return ("questionmark.circle", "Not sure what that shape was", false)
        case .cancelled: return ("xmark.circle", "Cancelled", false)
        case .needsPermission: return ("lock", "Needs one more step", false)
        }
    }
}

// MARK: - Trackpad check

enum Mark: Equatable {
    case waiting, running(String), passed(String), failed(String), skipped
    var symbol: String { switch self { case .waiting: return "circle"; case .running: return "ellipsis.circle"; case .passed: return "checkmark.circle.fill"; case .failed: return "xmark.circle.fill"; case .skipped: return "minus.circle" } }
    var color: Color { switch self { case .passed: return .green; case .failed: return .red; case .running: return .accentColor; default: return .secondary } }
    var text: String? { switch self { case .running(let s), .passed(let s), .failed(let s): return s; case .skipped: return "Skipped"; case .waiting: return nil } }
    var word: String { switch self { case .waiting: return "not done"; case .running: return "not finished"; case .passed: return "PASS"; case .failed: return "FAIL"; case .skipped: return "skipped" } }
}
enum Test: String, CaseIterable, Identifiable {
    case key, other, pointer, volume, brightness, touches, slide, clicks, tick, swipes, reconnect
    var id: String { rawValue }
    static let here: [Test] = [.key, .other, .pointer, .volume, .brightness], pad: [Test] = [.touches, .slide, .clicks, .tick, .swipes, .reconnect]
    var title: String {
        switch self { case .key: return "The held key is seen"; case .other: return "Another key is noticed"; case .pointer: return "The pointer can be held still"; case .volume: return "Volume can be set"; case .brightness: return "This screen's brightness can be set"
        case .touches: return "Touches arrive"; case .slide: return "Sliding works and the pointer stays put"; case .clicks: return "A tap on a button clicks nothing else"; case .tick: return "You can feel the ticks"; case .swipes: return "macOS swipes still work"; case .reconnect: return "It comes back after disconnecting" }
    }
    func help(_ key: String) -> String {
        switch self {
        case .key: return "Hold \(key) for a second, then let go."; case .other: return "Hold \(key), tap C, then let go. Only the fact that a key was pressed is read."
        case .pointer: return "Press Start, click another app, then keep moving your mouse. The pointer freezes for 2 seconds and comes back by itself."
        case .volume: return "Moves the volume a little and puts it back."; case .brightness: return "Dims the screen this window is on a little for a second, then puts it back."
        case .touches: return "Rest one finger on the trackpad and move it around."; case .slide: return "Hold \(key) and slide up and down the right edge."
        case .clicks: return "Hold \(key) and tap a button in the top row. Did anything under the pointer get clicked?"; case .tick: return "Hold \(key) and slide the right edge. Do you feel small ticks?"
        case .swipes: return "Let go of \(key). Swipe with three or four fingers. Does macOS react as usual?"; case .reconnect: return "Turn the trackpad off and on, or unplug it and plug it back in. On a laptop, close the lid and open it again."
        }
    }
    /// The app can't see these for itself.
    var question: (yes: String, no: String, passOnYes: Bool)? { switch self { case .clicks: return ("Yes, something was clicked", "No", false); case .tick, .swipes: return ("Yes", "No", true); default: return nil } }
}

/// Runs one test at a time and writes a result someone can paste back.
final class CheckRun: ObservableObject {
    @Published var marks: [Test: Mark] = [:]
    let model: AppModel
    private var timer: Timer?, deadline = Steady.now, current: Test?, step: () -> Void = {}
    let hold = PointerHold()
    /// The checks replace these, so nobody has to press or move anything.
    var look: () -> KeyWatcher.Look = KeyWatcher.look, moves: () -> UInt32 = { CGEventSource.counterForEventType(.hidSystemState, eventType: .mouseMoved) }, wait = 3.0, span = 2.0
    init(model: AppModel) { self.model = model }
    func mark(_ t: Test) -> Mark { marks[t] ?? .waiting }
    var busy: Bool { current != nil }
    func set(_ t: Test, _ m: Mark) { withAnimation(Motion.state) { marks[t] = m }; if case .running = m {} else if current == t { stop() } }
    func stop() { timer?.invalidate(); timer = nil; current = nil; hold.release() }
    func cancel() { if let c = current { marks[c] = nil }; stop() }

    private func every(_ s: Double, for t: Test, limit: Double, _ message: String, _ body: @escaping () -> Void) {
        cancel(); current = t; deadline = Steady.now.addingTimeInterval(limit); set(t, .running(message)); step = body
        let x = Timer(timeInterval: s, repeats: true) { [weak self] _ in guard let self, self.current == t else { return }; self.step(); if self.current == t, Steady.now > self.deadline { self.set(t, .failed("Nothing was seen in \(Int(limit)) seconds")) } }
        RunLoop.main.add(x, forMode: .common); timer = x
    }
    func start(_ t: Test) {
        let key = model.store.config.key
        switch t {
        case .key:
            var since: Date?
            every(0.05, for: t, limit: 10, "Hold \(key.title) now") { [self] in let alone = key.isAlone(look().flags); if alone { since = since ?? Steady.now } else if let s = since { let d = Steady.now.timeIntervalSince(s); set(t, d > 0.4 ? .passed(String(format: "Seen for %.1f seconds", d)) : .failed("Seen, but only for a moment")) } }
        case .other:
            var base: UInt32?
            every(0.05, for: t, limit: 10, "Hold \(key.title) and tap C") { [self] in let l = look(); if key.isAlone(l.flags) { if base == nil { base = l.keys } else if l.keys != base { set(t, .passed("Noticed")) } } else { base = nil } }
        case .pointer:
            let pressed = Steady.now; var began: Date?, at = NSPoint.zero, worst = 0.0, first: UInt32 = 0, front = ""
            every(0.01, for: t, limit: wait + span + 2, "Click another app now. It freezes in \(Int(wait))") { [self] in
                guard let b = began else {
                    let left = Int((wait - Steady.now.timeIntervalSince(pressed)).rounded(.up)), say = Mark.running("Click another app now. It freezes in \(left)")
                    if left > 0 { if marks[t] != say { marks[t] = say } }
                    else { front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "nothing"; began = Steady.now; at = NSEvent.mouseLocation; first = moves(); hold.hold(shield: false); marks[t] = .running("Frozen. Keep moving your mouse") }
                    return
                }
                worst = max(worst, hypot(NSEvent.mouseLocation.x - at.x, NSEvent.mouseLocation.y - at.y)); hold.pin()
                if Steady.now.timeIntervalSince(b) > span { let n = moves() &- first; set(t, n < 5 ? .failed("The mouse didn't move, so nothing was tested. Try again") : worst < 3 ? .passed("Stayed still through \(n) movements, with \(front) in front") : .failed("It moved by \(Int(worst)) points, with \(front) in front")) }
            }
        case .volume:
            guard let v = Volume.level else { return set(t, .failed("This speaker sets its own volume")) }
            let to = v > 0.5 ? v - 0.06 : v + 0.06; Volume.level = to
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [self] in let now = Volume.level ?? -1; Volume.level = v; set(t, abs(now - to) < 0.04 ? .passed("Moved and put back at \(Int((v * 100).rounded()))%") : .failed("It didn't change")) }
            set(t, .running("Moving it"))
        case .brightness:
            guard let (d, name) = Displays.under() else { return set(t, .failed("No display found")) }
            set(t, .running("Asking \(name)")); let s = Displays()
            s.begin(d) { [self] r in
                switch r {
                case .none(let why): set(t, .failed("\(name): \(why)"))
                case .ready(let v): s.set(d, max(0.05, v - 0.1)); DispatchQueue.main.asyncAfter(deadline: .now() + 1) { s.begin(d, fresh: 0) { a in s.set(d, v); if case .ready(let n) = a, abs(n - max(0.05, v - 0.1)) < 0.03 { self.set(t, .passed("\(name) dimmed and came back to \(Int((v * 100).rounded()))%")) } else { self.set(t, .failed("\(name) didn't follow")) } } }
                }
            }
        case .touches: let n = TouchSource.shared.frames; every(0.1, for: t, limit: 12, "Touch the trackpad now") { [self] in let c = TouchSource.shared.frames - n; if c > 60, !model.fingers.isEmpty { let z = model.padSize ?? .zero; set(t, .passed("\(c) readings from a \(Int(z.width)) by \(Int(z.height)) mm trackpad")) } }
        case .slide:
            var at: NSPoint?, worst = 0.0, n = 0, last = model.outcome?.n ?? 0
            every(0.02, for: t, limit: 15, "Hold \(key.title) and slide the right edge") { [self] in
                if model.engine.busy, model.engine.lastOrigin == .pad { at = at ?? NSEvent.mouseLocation; worst = max(worst, hypot(NSEvent.mouseLocation.x - at!.x, NSEvent.mouseLocation.y - at!.y)) } else if at != nil { if n > 5 { set(t, worst < 2 ? .passed("The pointer stayed put") : .failed("It slid, but the pointer moved by \(Int(worst)) points")) } else { at = nil } }
                if let o = model.outcome, o.n != last { last = o.n; if case .slid = o.what { n += 1 } }
            }
        case .reconnect: var gone = false; every(0.2, for: t, limit: 90, "Disconnect it now") { [self] in if !model.connected { gone = true; if mark(t) != .running("Now connect it again") { marks[t] = .running("Now connect it again") } } else if gone { set(t, .passed("It came back by itself")) } }
        case .clicks, .tick, .swipes: break
        }
    }
    var report: String {
        var u = utsname(); uname(&u); var n = 0; sysctlbyname("hw.model", nil, &n, nil, 0); var m = [CChar](repeating: 0, count: max(1, n)); sysctlbyname("hw.model", &m, &n, nil, 0)
        let v = ProcessInfo.processInfo.operatingSystemVersionString
        return (["\(appName) trackpad check", "\(String(cString: m)), macOS \(v)", "Trackpad: \(model.connected ? "connected" : "not connected"), permission: \(model.allowed ? "given" : "not given")", ""] + Test.allCases.map { "\(mark($0).word.padding(toLength: 13, withPad: " ", startingAt: 0)) \($0.title)\(mark($0).text.map { $0 == "Skipped" ? "" : ": \($0)" } ?? "")" }).joined(separator: "\n")
    }
}

struct CheckPage: View {
    @ObservedObject var model: AppModel; @ObservedObject var store: Store
    @StateObject var run: CheckRun
    @State private var copied = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) { PageHead(title: "Trackpad check", text: "Shows what works on this Mac. Copy the result and send it to whoever looks after \(appName)."); Spacer(); Button(copied ? "Copied" : "Copy result") { Kit.copy(run.report); withAnimation(Motion.state) { copied = true }; DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { withAnimation(Motion.state) { copied = false } } }.buttonStyle(SmallButtonStyle(prominent: true)) }
            group("Works on any Mac", Test.here, true)
            group(model.connected ? "With your trackpad" : "Needs a trackpad. Connect one to run these", Test.pad, model.connected || run.mark(.reconnect) == .running("Now connect it again"))
        }.onDisappear { run.cancel() }
    }
    private func group(_ title: String, _ tests: [Test], _ on: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold))
            VStack(spacing: 0) { ForEach(tests) { t in if t != tests.first { Divider().padding(.leading, 40) }; row(t, on) } }.background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }
    private func row(_ t: Test, _ on: Bool) -> some View {
        let m = run.mark(t); var running = false; if case .running = m { running = true }
        return HStack(spacing: 12) {
            Image(systemName: m.symbol).font(.system(size: 16)).foregroundStyle(m.color).frame(width: 18).contentTransition(.opacity)
            VStack(alignment: .leading, spacing: 2) { Text(t.title).font(.system(size: 13, weight: .medium)); Text(m.text ?? t.help(store.config.key.title)).font(.system(size: 11.5)).foregroundStyle(running ? Color.accentColor : .secondary).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 10)
            if let q = t.question { if m == .waiting { Button(q.yes) { run.set(t, q.passOnYes ? .passed("Yes") : .failed("Something was clicked")) }.buttonStyle(SmallButtonStyle()); Button(q.no) { run.set(t, q.passOnYes ? .failed("No") : .passed("Nothing was clicked")) }.buttonStyle(SmallButtonStyle()) } else { Button("Ask again") { run.set(t, .waiting) }.buttonStyle(SmallButtonStyle()) } }
            else if running { Button("Stop") { run.cancel() }.buttonStyle(SmallButtonStyle()) } else { Button(m == .waiting ? "Start" : "Again") { run.start(t) }.buttonStyle(SmallButtonStyle()).disabled(run.busy) }
        }.padding(.horizontal, 12).padding(.vertical, 10).disabled(!on).opacity(on ? 1 : 0.55)
    }
}
