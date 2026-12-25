import AppKit
import SwiftUI

/// Stands in for speakers and screens, so the checks never touch the real ones.
final class FakeLevels: LevelSource {
    var values: [SliderKind: Double] = [.volume: 0.5, .brightness: 0.5], late: [() -> Void] = [], slow = false, sent = 0
    func begin(_ k: SliderKind, _ done: @escaping (LevelResult) -> Void) { let r: LevelResult = values[k].map { .ready($0) } ?? .none("Not available here"); if slow { late.append { done(r) } } else { done(r) } }
    func set(_ k: SliderKind, _ v: Double) { values[k] = v; sent += 1 }
    func known(_ k: SliderKind) -> Double? { values[k] }
    func warm() {}
}

enum SelfTest {
    static func run() -> Int32 {
        var passed = 0, failed = 0
        func check(_ ok: Bool, _ what: String, _ got: Any = "") { if ok { passed += 1 } else { failed += 1; print("FAIL  \(what)  \(got)") } }
        let home = NSTemporaryDirectory() + "macropad-selftest-\(getpid())"; defer { try? FileManager.default.removeItem(atPath: home) }
        let store = Store(folder: home), runner = Runner(), levels = FakeLevels(), e = Engine(store: store, runner: runner, levels: levels)
        var log: [String] = [], seen: [Outcome] = [], ticks: [Bool] = [], said: [String] = [], now = Date(timeIntervalSince1970: 1_000_000), front = "com.example.none"
        runner.intercept = { log.append($0) }; runner.allowed = { false }; e.pointer = nil; e.clock = { now }; e.frontmost = { front }; e.happened = { seen.append($0) }; e.tick = { ticks.append($0) }; e.announce = { said.append($0) }
        let size = Pad.practice, R = 0x10 as UInt64
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        func clear() { log = []; seen = []; ticks = []; said = [] }
        var keys: UInt32 = 5, clicks: UInt32 = 1, mouse = p(0, 0)
        func look(_ flags: UInt64, after s: Double = 0.1) { now += s; e.look(KeyWatcher.Look(flags: flags, keys: keys, modifiers: 0, clicks: clicks, mouse: mouse), now) }
        func stroke(_ pts: [CGPoint], _ o: Engine.Origin = .practice, lift: Bool = true) { e.handle(.began(Finger(id: 1, at: pts[0]), size: size), from: o); for q in pts.dropFirst() { e.handle(.moved([Finger(id: 1, at: q)]), from: o) }; if lift { e.handle(.ended, from: o) } }
        func line(_ a: CGPoint, _ b: CGPoint, _ n: Int = 40) -> [CGPoint] { (0...n).map { let t = Double($0) / Double(n); return p(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t) } }
        func rest() { look(0, after: 1); look(0, after: 1); e.unlock(); clear() }

        // Found by the stress test
        e.hud.state = .hidden; stroke([p(127, 30), p(127, 34)]); stroke([p(65, 40), p(65, 40)]); check(e.hud.state == .hidden, "a tap in the middle right after a slide doesn't leave the indicator up", e.hud.state); clear()
        do { let v = [line(p(30, 20), p(80, 50)), line(p(35, 30), p(95, 30)), line(p(30, 50), p(80, 20))].map { Recognizer.judge($0, PadShape.starters, strictness: 0) }; check(v.allSatisfy { $0.match == nil && $0.nearest != nil }, "a plain swipe runs nothing, but the closest shape is still offered", v.map { "\($0.match?.name ?? "-") \($0.nearest?.name ?? "-")" })
            let l = PadShape(name: "Line", action: PadAction(.none), samples: [[p(0, 0), p(1, 0)]]); check(Recognizer.judge(line(p(30, 30), p(80, 31)), PadShape.starters + [l], strictness: 0.5).match?.name == "Line", "a straight line can still be taught") }
        do { let odd = home + "-odd"; defer { try? FileManager.default.removeItem(atPath: odd) }; try? FileManager.default.createDirectory(atPath: odd, withIntermediateDirectories: true)
            try? #"{"speed":1e300,"sizes":{"side":-50},"layout":{"buttons":[{"kind":"teleport","name":"Mine"},{"kind":"mute"}]},"shapes":[{"name":"Kept","samples":[[[0,0],[1,1]]]},5]}"#.write(toFile: odd + "/settings.json", atomically: true, encoding: .utf8)
            let s = Store(folder: odd), c = s.config; check(c.speed == 2 && c.sizes.side == 8 && c.layout.buttons.map(\.label) == ["Mine", "Mute"] && c.shapes.map(\.name) == ["Kept"], "one unreadable thing takes nothing else along", c.shapes.map(\.name))
            check(s.problem != nil && FileManager.default.fileExists(atPath: odd + "/settings-unreadable.json"), "and the old file is kept") }
        for _ in 0..<2 { look(0, after: 0.03); keys += 1; look(R, after: 0.03); look(0, after: 0.06) }; check(!e.locked && e.hud.state == .hidden, "two quick shortcuts are not a double tap", e.hud.state); rest()
        look(R); stroke(line(p(40, 30), p(80, 30)), .pad, lift: false); e.dismissSoon(); RunLoop.main.run(until: Date().addingTimeInterval(1.1)); check(e.hud.state == .drawing, "a drawing stays up when the pointer leaves an older card", e.hud.state); look(0); rest()
        e.present = { false }; look(R); stroke([p(65, 80)], .pad); check(log.isEmpty && !e.busy, "nothing runs while the Mac is locked", log); e.present = { true }; stroke([p(65, 80)], .pad); check(log == ["playPause"], "and it is back afterwards", log); rest()
        check(Desk.mine(["CGSSessionScreenIsLocked": true, "kCGSSessionOnConsoleKey": true]) && !Desk.mine(["kCGSSessionOnConsoleKey": false]) && Desk.open(["kCGSSessionOnConsoleKey": true]) && Desk.open(nil) && !Desk.open(["CGSSessionScreenIsLocked": true, "kCGSSessionOnConsoleKey": true]) && !Desk.open(["kCGSSessionOnConsoleKey": false]), "a locked Mac and another person's session are told apart from this one")
        do { let a = UUID(), b = UUID(); var n = 0; e.startTeaching(a) { _, _ in n += 1 }; e.startTeaching(b) { _, _ in n += 10 }; e.stopTeaching(b); stroke([p(65, 50)] + PadShape.circle.map { (q: CGPoint) -> CGPoint in let x = Double(q.x) * 18.0, y = Double(q.y) * 18.0; return p(65 + x, 34 + y) }); check(n == 1 && log.isEmpty, "when one drawing area closes, the one below it has the lines again and nothing runs", "\(n) \(log)"); e.stopTeaching(a); check(e.teach == nil, "and shapes run again afterwards"); clear() }
        do { var a = PadAction("Mine", "star", "k"); let was = a, ed = ActionEditor(action: Binding(get: { a }, set: { a = $0 }), model: AppModel(store: store, engine: e)), ask = Chooser.file; Chooser.file = { nil }; ed.pick(PadAction(.openApp)); check(a == was, "cancelling the file chooser changes nothing", a.label); Chooser.file = ask; e.happened = { seen.append($0) } }
        check(GeneralPage.says(.enabled, refused: false) == (true, nil) && GeneralPage.says(.notRegistered, refused: false) == (false, nil) && GeneralPage.says(.requiresApproval, refused: false).note?.contains("Login Items") == true && GeneralPage.says(.notFound, refused: true).note?.contains("Applications") == true, "open at login says what macOS is waiting for")
        // Parts
        let g = PadGeometry(PadLayout(), PadSizes(), size: size)
        check(g.zone(at: p(2, 30)) == .side(.left) && g.zone(at: p(128, 30)) == .side(.right), "edges are where they should be")
        check(g.zone(at: p(10, 80)) == .button(0) && g.zone(at: p(65, 80)) == .button(1) && g.zone(at: p(129, 80)) == .button(2), "top row splits in three, corners belong to buttons")
        check(g.zone(at: p(65, 30)) == .middle && g.zone(at: p(65, 2)) == .middle, "middle reaches the bottom while the bottom edge is off")
        check(g.zone(at: p(-3, 200)) == .button(0), "a touch past the rim still counts")
        var l = PadLayout(); l.bottom = PadSlider(.scroll); check(PadGeometry(l, PadSizes(), size: size).zone(at: p(65, 2)) == .side(.bottom), "bottom edge when it is on")
        l.buttons = []; l.left = PadSlider(.none); let g2 = PadGeometry(l, PadSizes(), size: size); check(g2.zone(at: p(2, 80)) == .middle && g2.zone(at: p(128, 80)) == .side(.right), "removed parts give their room back")
        check(abs(g.parts.reduce(0) { $0 + $1.rect.width * $1.rect.height } - size.width * size.height) < 0.01, "parts cover the pad exactly")
        let big = PadGeometry(PadLayout(), PadSizes(), size: CGSize(width: 160, height: 115)); check(big.rect(.side(.right)).width == 14, "an edge is as wide on a big trackpad")

        // Sliders
        stroke(line(p(128, 10), p(128, 40))); check(abs(levels.values[.volume]! - (0.5 + 30 / 66 * 1.25)) < 0.01 || levels.values[.volume] == 1, "sliding up raises the volume", levels.values[.volume]!)
        check(said.last?.hasPrefix("Volume") == true && said.count == 1, "VoiceOver hears the level once, on lift", said)
        levels.values[.volume] = 0.5; clear(); stroke(line(p(128, 30), p(128, 10))); check(levels.values[.volume]! < 0.2, "sliding down lowers it", levels.values[.volume]!)
        levels.values[.volume] = 0.5; clear(); stroke(line(p(128, 20), p(128, 30))); let coarse = levels.values[.volume]! - 0.5
        levels.values[.volume] = 0.5; stroke([p(128, 20), p(70, 20)] + line(p(70, 20), p(70, 30))); let fine = levels.values[.volume]! - 0.5
        check(abs(fine / coarse - 0.25) < 0.02, "moving inwards gives a quarter of the speed", fine / coarse)
        check(abs(Engine.speed(0) - 1) < 0.001 && abs(Engine.speed(11) - 0.25) < 0.001 && Engine.speed(5) < Engine.speed(3), "the speed falls smoothly")
        levels.values[.volume] = 0; clear(); stroke(line(p(128, 2), p(128, 64), 200)); check(ticks.filter { !$0 }.count == 15 && ticks.filter { $0 }.count == 1, "15 light ticks and one firm bump on the way to full", ticks.count)
        check(levels.values[.volume] == 1, "stops at full"); let sent = levels.sent; stroke(line(p(128, 2), p(128, 20))); check(levels.sent == sent, "nothing is sent once it is full")
        levels.slow = true; levels.values[.brightness] = 0.5; stroke(line(p(2, 10), p(2, 30)), lift: false); check(e.hud.state == .level(PadSlider(.brightness), nil, fine: false), "shows it is asking a slow monitor")
        levels.late.forEach { $0() }; levels.late = []; check(levels.values[.brightness]! > 0.8, "movement made while waiting is not lost", levels.values[.brightness]!); e.handle(.ended, from: .practice)
        stroke(line(p(2, 10), p(2, 30))); let before = levels.values[.brightness]!; levels.late.forEach { $0() }; levels.late = []; check(levels.values[.brightness]! > before + 0.1, "a quick slide counts even if the monitor answers after the lift", levels.values[.brightness]!)
        let after = levels.values[.brightness]!; stroke(line(p(2, 10), p(2, 30)), lift: false); e.handle(.cancelled, from: .practice); levels.late.forEach { $0() }; levels.late = []; check(levels.values[.brightness] == after, "an answer that comes after a cancel changes nothing")
        stroke(line(p(2, 30), p(2, 10))); now += 3; levels.late.forEach { $0() }; levels.late = []; check(levels.values[.brightness] == after, "an answer that comes seconds later changes nothing"); levels.slow = false
        levels.values[.brightness] = nil; stroke(line(p(2, 10), p(2, 30))); check(e.hud.state == .unavailable("Brightness", "sun.max.fill", "Not available here"), "says why when a screen can't be dimmed", e.hud.state); levels.values[.brightness] = 0.5
        store.config.speed = 2; levels.values[.volume] = 0.2; stroke(line(p(128, 20), p(128, 30))); check(abs((levels.values[.volume]! - 0.2) / coarse - 2) < 0.02, "slider speed setting"); store.config.speed = 1

        // Buttons
        clear(); stroke([p(65, 80)]); check(log == ["playPause"] && e.hud.state == .done("Play/Pause", "playpause.fill"), "a tap runs the button", log)
        clear(); stroke(line(p(10, 80), p(120, 80))); check(log == ["nextTrack"] && ticks.filter { !$0 }.count == 2, "slide across and lift on another", log)
        clear(); stroke(line(p(65, 80), p(65, 50))); check(log == [] && seen.last == .cancelled && e.hud.state == .hidden, "slide down to cancel")
        clear(); stroke(line(p(65, 80), p(65, 50)) + line(p(65, 50), p(65, 80))); check(log == ["playPause"], "sliding back up brings it back", log)

        // Shapes
        func at(_ s: [CGPoint], _ c: CGPoint = CGPoint(x: 45, y: 15), _ k: Double = 36) -> [CGPoint] { Recognizer.resample(s).map { p(c.x + $0.x * k, c.y + $0.y * k) } }
        let circle = at(PadShape.circle.map { p(($0.x + 1) / 2, ($0.y + 1) / 2) })
        for (i, s) in PadShape.starters.enumerated() where i > 0 { clear(); stroke(at(s.samples[0])); check(seen.first == .drew(store.config.shapes[i]), "\(s.name) is recognised", seen) }
        clear(); stroke(circle); check(log == ["missionControl"], "a circle opens Mission Control", log); clear(); stroke(circle.reversed()); check(log == ["missionControl"], "the other way round too", log)
        clear(); stroke(Array(circle[12...] + circle[..<12])); check(log == ["missionControl"], "and from any starting point", log)
        clear(); stroke(line(p(40, 30), p(80, 31))); check(log == [] && seen.last == .unsure, "a straight line is refused", seen); let learned = store.config.shapes[1].samples.count
        e.teachLast(store.config.shapes[1]); check(store.config.shapes[1].samples.count == learned + 1, "a refused line can be taught"); clear(); stroke(line(p(40, 30), p(80, 31))); check(seen.first == .drew(store.config.shapes[1]), "and is known afterwards", seen); store.config.shapes = PadShape.starters
        clear(); stroke(at(PadShape.starters[1].samples[0], p(50, 25), 8)); check(seen.isEmpty, "a tiny scribble is ignored", seen); clear(); stroke([p(65, 30)]); check(seen.isEmpty && e.hud.state == .hidden, "a still tap stays a click")
        store.config.shapes[2].anyDirection = false; clear(); stroke(at(PadShape.starters[2].samples[0].reversed())); check(seen.last == .unsure, "one direction only, when asked", seen); store.config.shapes = PadShape.starters
        store.config.shapes[0].enabled = false; clear(); stroke(circle); check(log.isEmpty, "a shape that is off never runs"); store.config.shapes = []; clear(); stroke(circle); check(e.hud.state == .unsure(nil, nil), "no shapes at all is not a crash"); store.config.shapes = PadShape.starters
        check(Recognizer.lookalike([at(PadShape.starters[1].samples[0])], in: PadShape.starters)?.name == "Tick" && Recognizer.lookalike([line(p(0, 0), p(9, 0))], in: PadShape.starters) == nil, "warns about twins")
        check(Recognizer.limit(0) > Recognizer.limit(1), "exact is stricter than relaxed"); var taught = 0; let a1 = UUID(), a2 = UUID(); e.startTeaching(a1) { _, _ in taught -= 100 }; e.startTeaching(a2) { _, _ in taught += 1 }; e.stopTeaching(a1); clear(); stroke(circle); stroke(line(p(128, 10), p(128, 40))); check(taught == 2 && log.isEmpty && seen.isEmpty, "while teaching, nothing runs, and an old drawing area can't switch off the new one", taught); e.teachable = { false }; clear(); stroke(circle); check(taught == 2 && log == ["missionControl"], "behind another app the pad works as always"); e.teachable = { true }; e.stopTeaching(a2); check(e.teach == nil, "teaching ends")
        // Rough hands: wobble, tilt and stretch, always the same ones.
        var seed: UInt64 = 7; func rnd() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 33) / Double(1 << 31) * 2 - 1 }
        for s in PadShape.starters { var right = 0, wrong = 0; for _ in 0..<150 { let t = rnd() * 0.16, sx = 1 + rnd() * 0.15, w = 0.03, q = Recognizer.resample(s.samples[0]).map { a in let x = a.x * sx + rnd() * w, y = a.y + rnd() * w; return p(x * cos(t) - y * sin(t), x * sin(t) + y * cos(t)) }; let v = Recognizer.judge(q, PadShape.starters, strictness: 0.5).match; if v?.name == s.name { right += 1 } else if v != nil { wrong += 1 } }
            check(right >= 143 && wrong <= 1, "\(s.name): 95% of rough drawings right, almost never mistaken", "\(right) right, \(wrong) mistaken of 150") }

        // The key
        rest(); look(R); check(e.held && e.gate.open(R) && !e.gate.open(0), "right ⌘ wakes the pad"); look(R, after: 0.2); check(e.hud.state == .hidden, "no map yet"); look(R, after: 0.3); check(e.hud.state == .map && seen == [.mapShown], "the map appears after a moment", e.hud.state); look(0); check(e.hud.state == .hidden, "and leaves with the key")
        rest(); look(R); keys += 1; look(R); check(!e.gate.open(R), "right ⌘ + C hands the key back"); look(R, after: 1); check(e.hud.state == .hidden, "no map after another key"); look(0)
        rest(); look(R); clicks += 1; look(R, after: 1); check(e.hud.state == .hidden, "no map after a click"); rest(); look(R); mouse.x += 50; look(R, after: 1); check(e.hud.state == .hidden, "no map while the pointer moves"); look(0)
        rest(); look(0x08 | 0x10); look(0x08 | 0x10, after: 1); check(!e.held && e.hud.state == .hidden, "both ⌘ keys together mean something else"); look(0x02 | 0x10); check(!e.held, "⇧ with it too")
        rest(); look(R); stroke(line(p(128, 20), p(128, 30)), .pad, lift: false); check(e.busy, "a touch while holding belongs to the pad"); clicks += 1; look(R); check(e.busy, "pressing the trackpad doesn't cancel"); keys += 1; look(R); check(!e.busy && e.hud.state == .hidden, "another key cancels at once"); look(0)
        rest(); look(R); stroke(line(p(128, 20), p(128, 30)), .pad, lift: false); look(0); check(!e.busy, "letting go of the key ends it"); clear(); stroke([p(65, 80)], .pad); check(log.isEmpty && !e.busy, "touches without the key are ignored")
        rest(); look(R); stroke(line(p(128, 20), p(128, 30)), .pad, lift: false); e.handle(.moved([Finger(id: 1, at: p(128, 31)), Finger(id: 2, at: p(60, 30))])); check(!e.busy, "a second finger gives the touch back to macOS"); look(0)
        rest(); look(R); stroke([p(65, 80), p(65, 81)], .pad, lift: false); now += 1; RunLoop.main.run(until: Date().addingTimeInterval(0.5)); check(!e.busy, "the pointer is freed if touches stop coming"); look(0)
        rest(); look(R); look(0); look(R); look(0); check(e.locked && e.hud.state == .locked && e.gate.open(0), "a double tap keeps the pad on", e.hud.state); clear(); stroke([p(65, 80)], .pad); check(log == ["playPause"] && e.locked, "it works without the key"); look(0, after: 5); check(e.locked, "still on after five seconds"); look(0, after: 4); check(!e.locked && e.hud.state != .locked, "off after eight")
        rest(); look(R); look(0); look(R); look(0); look(R); look(0); check(!e.locked, "one more tap finishes it"); rest(); look(R); look(0); look(R); look(0); keys += 1; look(0); check(!e.locked, "typing finishes it")
        rest(); look(R); look(0); look(R, after: 0.6); look(0); check(!e.locked, "two slow taps are not a double tap"); rest(); look(R); keys += 1; look(0); look(R); look(0); check(!e.locked, "a shortcut is not a tap"); rest(); look(0x10 | 0x10000); look(0x10000); look(0x10 | 0x10000); look(0x10000); check(e.locked, "Caps Lock doesn't get in the way"); e.unlock()
        store.config.oneHand = false; rest(); look(R); look(0); look(R); look(0); check(!e.locked, "one-hand mode can be off"); store.config.oneHand = true; store.config.map = .never; rest(); look(R); look(R, after: 2); check(e.hud.state == .hidden, "the map can be off"); store.config.map = .normal; look(0)
        e.useful = { false }; rest(); look(R); look(R, after: 1); check(e.hud.state == .hidden, "no map when there is nothing to touch"); e.useful = { true }; look(0); store.config.on = false; rest(); look(R); check(!e.gate.open(R), "paused means paused"); store.config.on = true; look(0)
        // Quick double taps, looked at the way the app really looks: 80 ms down, 90 ms up, starting at any moment between two looks.
        for (every, name) in [(KeyWatcher.watching, "a quick double tap is never missed"), (KeyWatcher.resting * 1.1, "not even when nobody has touched the Mac for a while")] { let n = Int(every * 1000); var caught = 0; for i in 0..<n { rest(); let press = Double(i) / 1000, downs = [(press, press + 0.08), (press + 0.17, press + 0.25)]; var t = 0.0, quick = -1.0, last: UInt64 = 0; let zero = now
            while t < 0.4 { let f: UInt64 = downs.contains { t >= $0.0 && t < $0.1 } ? R : 0; if f != last { last = f; quick = t + 1.2 }; now = zero; look(f, after: t); t += t < quick ? KeyWatcher.tapping : every }; if e.locked { caught += 1 }; now = zero + 1 }
        check(caught == n, name, "\(caught) of \(n)"); e.unlock(); now += 5 }
        for k in HoldKey.allCases { check(HoldKey.allCases.filter { a in k.isAlone([.rightCommand: 0x10, .leftCommand: 8, .rightOption: 0x40, .leftOption: 0x20, .rightShift: 4, .leftShift: 2, .leftControl: 1, .fn: 0x800000][a]!) } == [k], "\(k.title) is told apart from the others") }

        // Apps and permission
        let safari = Template.all[0]; store.config.apps = [AppLayout(bundle: safari.bundle, name: safari.name, layout: safari.layout)]; front = safari.bundle
        rest(); look(R); stroke([p(5, 80)], .pad); check(e.hud.state == .permission("Back") && log.isEmpty, "a shortcut without permission explains itself", e.hud.state); check(seen.last == .needsPermission, "and says so"); stroke(line(p(2, 10), p(2, 40)), .pad); check(e.hud.state.isPermission, "a step slider too"); look(0)
        runner.allowed = { true }; rest(); look(R); stroke([p(5, 80)], .pad); check(log == ["keys ⌘["], "with permission it presses the keys", log); clear(); stroke(line(p(2, 10), p(2, 35)), .pad); check(log == Array(repeating: "keys ⌃⇧⇥", count: 3), "25 mm is three steps", log); clear(); levels.values[.volume] = 0.5; stroke(line(p(128, 10), p(128, 20)), .pad); check(log.isEmpty && seen.contains { if case .slid(.volume, _) = $0 { return true }; return false }, "volume is still on the right"); look(0)
        clear(); e.pretend = safari.bundle; stroke([p(5, 80)]); check(log.isEmpty && seen.last == .ran(safari.layout.buttons[0]), "practice shows a shortcut but never presses it"); e.pretend = nil
        store.config.apps[0].off = true; rest(); look(R); stroke([p(65, 80)], .pad); check(log.isEmpty && !e.busy, "the pad can be off in one app"); look(0); front = "com.example.none"; rest(); look(R); stroke([p(65, 80)], .pad); check(log == ["playPause"], "and is back in the next"); look(0); store.config.apps = []
        runner.allowed = { false }; check(!Config().needsPermission, "nothing in the first setup needs a permission"); check(runner.run(PadAction(.openApp, value: "/no/such.app")) == .reason("It isn't there any more"), "a missing app is explained"); check(runner.run(PadAction(.openLink)) != nil && runner.run(PadAction(.typeText, value: "x")) == .permission, "empty and guarded actions")
        for t in Template.all { check(t.layout.right.kind == .volume && (1...8).contains(t.layout.buttons.count) && Set(t.layout.buttons.map(\.label)).count == t.layout.buttons.count, "\(t.name) template is sound"); for a in t.layout.buttons + [] { check(NSImage(systemSymbolName: a.icon, accessibilityDescription: nil) != nil, "\(t.name) icon exists", a.icon) } }
        for s in ActionKind.allCases.map(\.symbol) + SliderKind.allCases.map(\.symbol) + Preset.keys.map(\.icon) + Page.allCases.map(\.symbol) + ["hand.tap", "map", "hand.point.up.left", "circle.dotted"] { check(NSImage(systemSymbolName: s, accessibilityDescription: nil) != nil, "icon exists", s) }

        // Keys
        check(KeyCombo("c").virtualKey == 8 || Keys.name(KeyCombo("c").virtualKey) == "c", "C is found on this keyboard"); check(KeyCombo("⇥", "⌃⇧").title == "⌃⇧⇥" && KeyCombo("z", "⌘⇧").title == "⇧⌘Z", "shortcut names", KeyCombo("z", "⌘⇧").title); check(KeyCombo(code: 124, flags: KeyCombo("a", "⌃").flags) == KeyCombo("→", "⌃"), "a recorded arrow equals a ready-made one")
        check(PadSlider(.desktops).combo(up: true)?.title == "⌃→" && PadSlider(.undo).combo(up: false)?.title == "⌘Z", "step directions")

        // Settings
        store.config.key = .fn; store.config.shapes[0].name = "Ring"; store.config.apps = Template.all.map { AppLayout(bundle: $0.bundle, name: $0.name, layout: $0.layout) }; store.flush(); let again = Store(folder: home); check(again.config == store.config && again.problem == nil, "settings survive a relaunch")
        try? #"{"key":"space","speed":1.5,"future":true}"#.write(to: store.url, atomically: true, encoding: .utf8); let partial = Store(folder: home).config; check(partial.key == .rightCommand && partial.speed == 1.5 && partial.shapes.count == 4, "an unknown value only resets itself")
        try? "broken".write(to: store.url, atomically: true, encoding: .utf8); let broken = Store(folder: home); check(broken.problem != nil && FileManager.default.fileExists(atPath: home + "/settings-unreadable.json"), "an unreadable file is kept and reported")

        // The check page
        let m = AppModel(store: again, engine: e), c = CheckRun(model: m); c.set(.key, .passed("Seen for 1.2 seconds")); c.set(.tick, .failed("No")); let r = c.report
        check(r.contains("PASS          The held key is seen: Seen for 1.2 seconds") && r.contains("FAIL          You can feel the ticks: No") && r.contains("not done      Touches arrive") && r.contains("macOS"), "the copied result is readable", r)
        // Every test on the check page is run with pretend keys and movements.
        var fakeKeys: UInt32 = 3, fakeFlags: UInt64 = 0, fakeMoves: UInt32 = 10; c.wait = 0; c.span = 0.12; m.store.config.key = .rightCommand
        c.look = { KeyWatcher.Look(flags: fakeFlags, keys: fakeKeys, modifiers: 0, clicks: 0, mouse: .zero) }; c.moves = { fakeMoves }; func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        c.start(.pointer); spin(0.05); check(c.hold.holding, "the pointer test really holds the pointer"); fakeMoves += 40; spin(0.2); var good = false; if case .passed = c.mark(.pointer) { good = true }; if case .failed(let why) = c.mark(.pointer), why.hasPrefix("It moved") { good = true }
        check(good && !c.hold.holding && !c.busy, "it ends with a result and lets go", c.mark(.pointer)); c.start(.pointer); spin(0.3); check(c.mark(.pointer) == .failed("The mouse didn't move, so nothing was tested. Try again"), "a mouse that didn't move is no pass", c.mark(.pointer)); c.start(.pointer); spin(0.05); c.cancel(); check(!c.hold.holding && c.mark(.pointer) == .waiting, "Stop lets go at once")
        c.start(.key); fakeFlags = R; spin(0.6); fakeFlags = 0; spin(0.15); if case .passed = c.mark(.key) {} else { check(false, "the held key test passes", c.mark(.key)) }; c.start(.other); fakeFlags = R; spin(0.15); fakeKeys += 1; spin(0.15); check(c.mark(.other) == .passed("Noticed"), "the other key test passes", c.mark(.other))
        c.start(.reconnect); spin(0.25); m.connected = true; spin(0.25); check(c.mark(.reconnect) == .passed("It came back by itself"), "the reconnect test passes", c.mark(.reconnect)); m.connected = false
        print(failed == 0 ? "All \(passed) checks passed" : "\(failed) of \(passed + failed) checks failed"); return failed == 0 ? 0 : 1
    }
}

/// Draws every screen and state to pictures, so each can be looked at.
@MainActor enum Snapshots {
    static func run(_ dir: String) {
        Kit.flat = true; try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let home = NSTemporaryDirectory() + "macropad-snapshots-\(getpid())"; defer { try? FileManager.default.removeItem(atPath: home) }
        func make(_ edit: (inout Config) -> Void = { _ in }) -> (Store, Engine, AppModel) { try? FileManager.default.removeItem(atPath: home); let s = Store(folder: home); var c = Config(); c.welcomed = true; edit(&c); s.config = c; let r = Runner(); r.intercept = { _ in }; let e = Engine(store: s, runner: r, levels: FakeLevels()); let m = AppModel(store: s, engine: e); m.allowed = false; return (s, e, m) }
        let tick = at(PadShape.starters[1].samples[0]), safari = Template.all[0].layout, figma = Template.all[8].layout
        let states: [(String, HUDState, PadLayout, [CGPoint])] = [
            ("map", .map, PadLayout(), []), ("map-safari", .map, safari, []), ("map-figma", .map, figma, []), ("level", .level(PadSlider(.volume), 0.64, fine: false), PadLayout(), []), ("level-fine", .level(PadSlider(.brightness), 0.425, fine: true), PadLayout(), []), ("level-zero", .level(PadSlider(.volume), 0, fine: false), PadLayout(), []), ("level-full", .level(PadSlider(.volume), 1, fine: false), PadLayout(), []), ("level-asking", .level(PadSlider(.brightness), nil, fine: false), PadLayout(), []),
            ("steps", .steps(PadSlider(.tabs), up: true, count: 3, fine: false), safari, []), ("steps-start", .steps(figma.left, up: nil, count: 0, fine: false), figma, []), ("buttons", .buttons(1, cancelling: false), PadLayout(), []), ("buttons-five", .buttons(3, cancelling: false), figma, []), ("buttons-cancel", .buttons(1, cancelling: true), PadLayout(), []), ("done", .done("Play/Pause", "playpause.fill"), PadLayout(), []), ("drawing", .drawing, PadLayout(), Array(tick.prefix(34))), ("matched", .matched(PadShape.starters[0]), PadLayout(), []),
            ("unsure", .unsure(PadShape.starters[1], nil), PadLayout(), tick.map { CGPoint(x: $0.x, y: $0.y * 0.55 + 14) }), ("unsure-two", .unsure(PadShape.starters[1], PadShape.starters[3]), PadLayout(), tick), ("unsure-none", .unsure(nil, nil), PadLayout(), tick), ("permission", .permission("Back"), PadLayout(), []), ("unavailable", .unavailable("Brightness", "sun.max.fill", "This monitor doesn't answer. Turn on DDC/CI in its own menu"), PadLayout(), []), ("locked", .locked, PadLayout(), [])]
        for dark in [false, true] {
            for (i, x) in states.enumerated() { let (s, e, _) = make(); e.hud.state = x.1; e.hud.layout = x.2; e.hud.trail = x.3; e.hud.levels = x.2.left.kind.isLevel ? [.left: 0.8, .right: 0.64] : [.right: 0.64]
                Picture.save(HUDView(hud: e.hud, store: s).frame(width: 470).fixedSize(horizontal: false, vertical: true), size: nil, dark: dark, to: "\(dir)/\(dark ? "dark" : "light")-hud-\(String(format: "%02d", i))-\(x.0).png") }
        }
        let (s, e, _) = make { $0.size = .large }; e.hud.state = .map; e.hud.levels = [.left: 0.8, .right: 0.64]; Picture.save(HUDView(hud: e.hud, store: s).frame(width: 560).fixedSize(horizontal: false, vertical: true), size: nil, dark: true, to: "\(dir)/dark-hud-large.png")
        func page(_ name: String, _ p: Page, dark: Bool = false, _ edit: (inout Config) -> Void = { _ in }, _ more: (AppModel) -> Void = { _ in }) { let (s, _, m) = make(edit); m.page = p; more(m); Picture.save(SettingsView(model: m, store: s).background(Color(nsColor: .windowBackgroundColor)), size: SettingsView.size, dark: dark, to: "\(dir)/set-\(name).png") }
        let all = Template.all.map { AppLayout(bundle: $0.bundle, name: $0.name, layout: $0.layout, off: $0.name == "Mail") }
        for d in [false, true] { for p in Page.allCases { page("\(p.rawValue)-\(d ? "dark" : "light")", p, dark: d) { c in if p == .apps { c.apps = Array(all.prefix(7)) } } } }
        page("practice-connected", .practice) { $0.apps = all } _: { m in m.connected = true; m.outcome = (1, .slid(.volume, 0.64)) }; page("apps-empty", .apps); page("shapes-empty", .shapes) { $0.shapes = [] }; page("general-permission", .general) { $0.apps = all }; page("shapes-new-stroke", .shapes) { _ in } _: { $0.newStroke = tick }; page("feel-connected", .feel) { $0.key = .fn; $0.place = .off } _: { $0.connected = true; $0.held = true }
        func bare<V: View>(_ name: String, _ w: CGFloat, dark: Bool = false, _ f: (AppModel, Store) -> V) { let (s, _, m) = make { $0.apps = all }; Picture.save(f(m, s).padding(20).frame(width: w).fixedSize(horizontal: false, vertical: true).background(Color(nsColor: .windowBackgroundColor)), size: nil, dark: dark, to: "\(dir)/part-\(name).png") }
        for (n, z) in [("button", Zone.button(1)), ("edge", .side(.right)), ("middle", .middle), ("none", nil)] as [(String, Zone?)] { bare("editor-\(n)", 640) { m, s in PadEditor(model: m, store: s, layout: .constant(PadLayout()), selected: z) } }
        bare("editor-custom", 640, dark: true) { m, s in PadEditor(model: m, store: s, layout: .constant(Template.all[9].layout), selected: .side(.bottom)) }; bare("editor-keys", 640) { m, s in PadEditor(model: m, store: s, layout: .constant(safari), selected: .button(3)) }; bare("editor-eight", 640) { m, s in var l = safari; l.buttons += figma.buttons.prefix(3); return PadEditor(model: m, store: s, layout: .constant(l), selected: .button(6)) }
        bare("app-edit", 640) { m, s in AppsPage(model: m, store: s, editing: "com.figma.Desktop") }; bare("shape-open", 640) { m, s in ShapesPage(model: m, store: s, open: s.config.shapes[1].id) }; bare("shapes-tried", 640) { m, s in ShapesPage(model: m, store: s, tried: tick) }; bare("shapes-refused", 640) { m, s in ShapesPage(model: m, store: s, tried: [CGPoint(x: 20, y: 30), CGPoint(x: 90, y: 40)]) }
        bare("teach-start", 640) { m, s in Teach(model: m, store: s) {} }; bare("teach-one", 640) { m, s in Teach(model: m, store: s, samples: [tick]) {} }; bare("teach-done", 640) { m, s in Teach(model: m, store: s, samples: [tick, tick, tick], name: "Swoosh") {} }
        bare("permission", 480) { m, _ in PermissionSteps(model: m) }; bare("permission-done", 480) { m, _ in m.allowed = true; return PermissionSteps(model: m) }
        bare("controls", 520) { m, _ in VStack(alignment: .leading, spacing: 12) { KeyRecorder(combo: .constant(nil)); KeyRecorder(combo: .constant(KeyCombo("k", "⌘⇧"))); KeyRecorder(combo: .constant(nil), recording: true); ShortcutPicker(value: .constant(""), names: []); ShortcutPicker(value: .constant("Old one"), names: ["Start focus", "Make GIF"]); ActionEditor(action: .constant(PadAction(.openLink, value: "figma.com")), model: m); ActionEditor(action: .constant(PadAction(.openApp, value: "/System/Applications/Notes.app")), model: m); ActionEditor(action: .constant(PadAction(.none)), model: m) } }
        bare("check-mixed", 640) { m, s in m.connected = true; let r = CheckRun(model: m); r.marks = [.key: .passed("Seen for 1.2 seconds"), .other: .running("Hold right ⌘ and tap C"), .pointer: .failed("It moved by 24 points"), .tick: .passed("Yes")]; return CheckPage(model: m, store: s, run: r) }
        for i in 0..<5 { for d in [false, true] { let (s, _, m) = make { $0.welcomed = false }; Picture.save(WelcomeView(model: m, store: s, close: {}, step: i, done: d).background(Color(nsColor: .windowBackgroundColor)), size: WelcomeView.size, dark: i % 2 == 1, to: "\(dir)/welcome-\(i)-\(d ? "done" : "wait").png") } }
        Picture.save(HStack(spacing: 12) { Image(nsImage: AppDelegate.icon(true)); Image(nsImage: AppDelegate.icon(false)) }.scaleEffect(3).frame(width: 180, height: 70), size: nil, dark: false, to: "\(dir)/part-menu-icon.png")
        print("pictures saved")
    }
    private static func at(_ s: [CGPoint]) -> [CGPoint] { Recognizer.resample(s).map { CGPoint(x: 42 + $0.x * 42, y: 14 + $0.y * 40) } }
}
/// Drives the real windows with the same mouse events a person would cause. Actions are caught, nothing on the Mac changes.
enum LiveCheck {
    static func run(_ d: AppDelegate) {
        var out = ""; func log(_ s: String) { out += s + "\n"; if let p = ProcessInfo.processInfo.environment["MACROPAD_LOG"] { try? out.write(toFile: p, atomically: true, encoding: .utf8) } }
        func after(_ t: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }
        if CommandLine.arguments.contains("--entrance") { after(1) { d.engine.preview(); after(0.03) { log("entrance \(d.hud.window?.windowNumber ?? 0)") }; after(3) { NSApp.terminate(nil) } }; return }
        // Quits in the same moment as a change. Only with settings of its own, never with someone's real ones.
        if CommandLine.arguments.contains("--quit") { if ProcessInfo.processInfo.environment["MACROPAD_HOME"] != nil { after(2) { d.store.config.speed = 1.25; NSApp.terminate(nil) } }; return }
        var ran: [String] = []; d.engine.runner.intercept = { ran.append($0) }
        func send(_ w: NSWindow, _ type: NSEvent.EventType, _ p: CGPoint) { if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.postEvent(e, atStart: false) } }
        func draw(_ w: NSWindow, _ pts: [CGPoint]) { send(w, .leftMouseDown, pts[0]); for (i, p) in pts.dropFirst().enumerated() { after(Double(i + 1) * 0.012) { send(w, .leftMouseDragged, p) } }; after(Double(pts.count) * 0.012 + 0.05) { send(w, .leftMouseUp, pts.last!) } }
        func click(_ w: NSWindow, _ p: CGPoint) { send(w, .leftMouseDown, p); after(0.04) { send(w, .leftMouseUp, p) } }
        after(1) {
            log("trackpad \(d.touch.connected), key watcher \(d.watcher.running), permission \(d.model.allowed)")
            guard let w = d.settings.window else { return log("no settings window") }
            log("settings \(w.windowNumber) \(w.frame) page \(d.model.page) key \(w.isKeyWindow)")
            // The practice pad: 468 by 295 points, centred in the page, under its heading.
            let s = 3.6, left = 177 + (SettingsView.size.width - 177 - Pad.practice.width * s) / 2
            let top = 24.0 + 58 + 14
            func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: left + x * s, y: SettingsView.size.height - top - (Pad.practice.height - y) * s) }
            draw(w, (0...40).map { let a = Double($0) / 40 * 2 * .pi + .pi / 2; return at(65 + 20 * cos(a), 34 + 20 * sin(a)) })
            after(0.35) { log("while drawing: \(d.engine.hud.state), indicator \(d.hud.window?.windowNumber ?? 0) \(d.hud.window?.frame ?? .zero)") }
            after(0.9) { log("circle: \(ran), indicator \(d.engine.hud.state)"); log("hud \(d.hud.window?.windowNumber ?? 0)"); ran = [] }
            after(1.6) { click(w, at(65, 76)) }
            after(1.9) { log("tap on play: \(ran), clicks pass through the indicator \(d.hud.window?.ignoresMouseEvents ?? false)"); ran = [] }
            after(3) { log("indicator gone: \(d.hud.window == nil)"); draw(w, (0...20).map { at(35 + Double($0) * 3, 30) }) }
            after(3.8) { log("line: \(d.engine.hud.state.kind == 8 ? "not sure" : "\(d.engine.hud.state)"), its buttons take clicks \(!(d.hud.window?.ignoresMouseEvents ?? true)), size \(d.hud.window?.frame.size ?? .zero)"); log("unsure \(d.hud.window?.windowNumber ?? 0)")
                // The first button in the card teaches the line as the closest shape.
                after(0.7) { if let h = d.hud.window { let n = d.store.config.shapes.map(\.samples.count); click(h, CGPoint(x: h.frame.width / 2 - 45, y: HUDController.margin + 24)); after(0.25) { log("teach button: samples \(n) to \(d.store.config.shapes.map(\.samples.count)), indicator \(d.engine.hud.state)") } } } }
            after(5) {
                d.engine.dismiss(); let v = Volume.level ?? 0
                draw(w, (0...6).map { at(124, 34 + Double($0) * 0.4 * (v > 0.5 ? -1 : 1)) })
                after(0.5) { let n = Volume.level ?? 0; Volume.level = v; log(String(format: "real volume %.3f to %.3f, put back to %.3f", v, n, Volume.level ?? 0)) }
            }
            after(6.2) { for (i, p) in Page.allCases.enumerated() { after(Double(i) * 0.35) { let y = 10.0 + Double(i) * 32 + 15 + (p == .check ? 15 : 0); click(w, CGPoint(x: 80, y: SettingsView.size.height - y)); after(0.25) { log("click on \(p.title): opens \(d.model.page.title)") } } } }
            let c = CheckRun(model: d.model); after(8.7) { c.start(.volume) }; after(9.3) { c.start(.brightness) }; after(11.4) { log("check page, volume: \(c.mark(.volume)), brightness: \(c.mark(.brightness))") }
            after(9.2) {
                d.model.page = .practice; let base = KeyWatcher.Look(flags: 0, keys: 1, modifiers: 1, clicks: 1, mouse: .zero); var down = base; down.flags = 0x10
                let t = Date(); d.engine.look(base, t); d.engine.look(down, t.addingTimeInterval(0.1)); d.engine.look(down, t.addingTimeInterval(0.6))
                after(0.4) { log("map \(d.hud.window?.windowNumber ?? 0) \(d.engine.hud.state == .map), left \(d.engine.hud.levels[.left].map { "\($0)" } ?? "asking")"); after(1) { d.engine.look(base, t.addingTimeInterval(0.7)); log("ready") } }
            }
            after(11.5) { w.close(); after(0.6) { log("closed: windows \(d.model.windows), policy \(NSApp.activationPolicy() == .accessory ? "no Dock icon" : "Dock icon"), indicator \(d.hud.window == nil ? "gone" : "still there")"); d.showWelcome(); after(0.8) { log("welcome \(d.welcome.window?.windowNumber ?? 0), listens for a held key \(d.model.firstRunInFront())"); after(1.5) { log("done"); NSApp.terminate(nil) } } } }
        }
    }
}
/// Reads and nudges every display's brightness by a twentieth, then puts it back.
enum ScreenCheck {
    static func run() {
        let s = Displays(), group = DispatchGroup()
        for scr in NSScreen.screens { guard let n = scr.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
            let d = n.uint32Value; group.enter()
            s.begin(d) { r in guard case .ready(let v) = r else { print("\(scr.localizedName): \(r)"); return group.leave() }
                let to = v > 0.5 ? v - 0.05 : v + 0.05; s.set(d, to)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { s.begin(d, fresh: 0) { a in s.set(d, v); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { s.begin(d, fresh: 0) { b in print("\(scr.localizedName): was \(v), set \(to), read \(a), put back \(b)"); group.leave() } } } } }
        }
        var done = false; group.notify(queue: .main) { done = true }; let end = Date().addingTimeInterval(12); while !done && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    }
}
