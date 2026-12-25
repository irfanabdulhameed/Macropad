import AppKit
import SwiftUI

/// The windows, used through the same events a person causes: clicks and keys go through the app, so whatever listens in sees them too.
extension Stress {
    static func post(_ w: NSWindow, _ t: NSEvent.EventType, _ q: CGPoint, _ n: Int = 1) { if let e = NSEvent.mouseEvent(with: t, location: q, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: n, pressure: 1) { NSApp.postEvent(e, atStart: false) } }
    static func pump(_ s: Double) { let end = Date().addingTimeInterval(s); repeat { while let e = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.003), inMode: .default, dequeue: true) { NSApp.sendEvent(e) } } while Date() < end }
    static func tap(_ w: NSWindow, _ q: CGPoint, _ n: Int = 1) { post(w, .leftMouseDown, q, n); post(w, .leftMouseUp, q, n) }
    static func type(_ code: UInt16, _ s: String) { for t in [NSEvent.EventType.keyDown, .keyUp] { if let e = NSEvent.keyEvent(with: t, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code) { NSApp.postEvent(e, atStart: false) } } }
    /// Menus open on the real screen, wherever the window is. Here they never open at all.
    static func noMenus() {
        guard let c = NSClassFromString("NSCocoaMenuImpl") else { print("BAD  menus can't be blocked, so nothing was clicked"); exit(1) }; var n: UInt32 = 0, blocked = 0; let block: @convention(block) (AnyObject) -> Void = { _ in }
        if let l = class_copyMethodList(c, &n) { for i in 0..<Int(n) where NSStringFromSelector(method_getName(l[i])).hasPrefix("popUpMenu:") { method_setImplementation(l[i], imp_implementationWithBlock(block)); blocked += 1 }; free(l) }
        if blocked == 0 { print("BAD  menus can't be blocked, so nothing was clicked"); exit(1) }
    }

    static func pages(_ c: String) -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited); limit(120, "pages \(c)"); noMenus(); let r = Rig(), m = AppModel(store: r.store, engine: r.e), circle = PadShape.circle.map { p(65 + $0.x * 20, 34 + $0.y * 20) }
        func draw(_ s: [CGPoint], _ o: Engine.Origin = .pad) { r.press(); r.began(s[0], 1, o); for q in s.dropFirst() { r.moved(q, 1, o) }; r.send(.ended, o); r.flags = 0; r.pass(0.05); r.look() }
        switch c {
        case "key":      // the first step watches the keyboard, but only what is meant for it
            var f: UInt64 = 0, keys: UInt32 = 1, front = false; m.firstRunInFront = { front }
            let w = window(WelcomeView(model: m, store: r.store, close: {}, look: { KeyWatcher.Look(flags: f, keys: keys, modifiers: 0, clicks: 0, mouse: .zero) }), WelcomeView.size); pump(0.2)
            f = 0x08; pump(0.9); f = 0; pump(0.15); if r.store.config.key != .rightCommand { bad("holding a key in another app changes the pad key", "now \(r.store.config.key.title)") }; r.store.config.key = .rightCommand
            front = true; f = 0x02; pump(0.2); keys += 1; pump(0.8); f = 0; pump(0.15); if r.store.config.key != .rightCommand { bad("typing with a modifier held changes the pad key", "now \(r.store.config.key.title)") }; r.store.config.key = .rightCommand
            f = 0x40; pump(0.9); f = 0; pump(0.15); if r.store.config.key != .rightOption { bad("a key can no longer be picked by holding it", "\(r.store.config.key.title)") }; close(w)
        case "teach":    // one drawing area opens above another and closes again
            var a = 0, b = 0; let one = UUID(), two = UUID(); r.e.startTeaching(one) { _, _ in a += 1 }; draw(circle); r.e.startTeaching(two) { _, _ in b += 1 }; draw(circle); r.e.stopTeaching(two); draw(circle)
            if a != 2 || b != 1 || !r.log.isEmpty { bad("a drawing really runs something while a page that only tries shapes is open", "ran \(r.log), first area got \(a), second \(b)") }; r.e.stopTeaching(one); let w = window(ShapesPage(model: m, store: r.store), NSSize(width: 623, height: 900)); pump(0.2); if r.e.teach == nil { bad("the Shapes page can't be drawn on", "") }; close(w); pump(0.2); if r.e.teach != nil { bad("shapes stay off after the Shapes page has closed", "") }; r.log = []; draw(circle); if r.log != ["missionControl"] { bad("shapes stay off after teaching", "\(r.log)") }
        case "steps":    // clicking faster than the window can change
            for gap in [0.0, 0.02, 0.05, 0.09, 0.13] { for (start, x) in [(3, 550.0), (1, 490.0), (0, 550.0), (2, 550.0)] { let w = window(WelcomeView(model: m, store: r.store, close: {}, step: start), WelcomeView.size); pump(0.15)
                for i in 1...5 { tap(w, p(x, 28), i); pump(gap) }; pump(0.25); close(w) } }
        case "record":   // the shortcut recorder. Its button stays in the same place while it records.
            var got: KeyCombo?; let b = Binding(get: { got }, set: { got = $0 }), q = p(87, 42); func open() -> NSWindow { let w = window(KeyRecorder(combo: b).padding(30), NSSize(width: 320, height: 90)); pump(0.2); return w }; func hears() -> Bool { got = nil; type(0, "a"); pump(0.15); defer { got = nil; pump(0.05) }; return got != nil }
            var w = open(); if hears() { bad("it records before it is asked to", "") }; tap(w, q); pump(0.25); if !hears() { bad("a click doesn't start recording", "") }; if hears() { bad("it goes on recording after one shortcut", "") }; close(w)
            w = open(); tap(w, q); pump(0.25); tap(w, q); pump(0.3); if hears() { bad("clicking to stop starts recording again", "") }; close(w)
            w = open(); tap(w, q); pump(0.25); tap(w, p(5, 5)); pump(0.2); if hears() { bad("clicking elsewhere doesn't stop recording", "") }; close(w)
            w = open(); tap(w, q); pump(0.25); type(53, "\u{1b}"); pump(0.15); if got != nil || hears() { bad("Escape doesn't stop recording", "") }; close(w)
            w = open(); tap(w, q); pump(0.25); close(w); pump(0.2); if hears() { bad("a recorder keeps listening after its window has closed", "") }
        case "watch":    // the keyboard watcher with a pretend keyboard, in real time
            let w = KeyWatcher(), l = NSLock(), gate = r.e.gate; var cur = KeyWatcher.Look(flags: 0, keys: 1, modifiers: 1, clicks: 1, mouse: .zero), got = 0; func set(_ f: UInt64, key: Bool = false) { l.withLock { cur.flags = f; cur.modifiers += 1; if key { cur.keys += 1 } } }
            w.see = { l.withLock { cur } }; w.busy = { gate.busy }; w.tick = { x, t in got += 1; r.e.look(x, t) }; w.start(); spin(0.3); var n = got; spin(0.5); if got != n { bad("it wakes the app although nothing changes", "\(got - n) times in half a second") }
            for _ in 0..<5 { l.withLock { cur.keys += 1 }; spin(0.04) }; if got != n { bad("ordinary typing wakes the app", "\(got - n) times") }
            set(R, key: true); spin(0.25); if !r.e.held || gate.open(R) { bad("a shortcut typed in one go is taken for the pad", "held \(r.e.held)") }; set(0); spin(0.25); if r.e.held { bad("a key that was let go still counts as held", "") }
            set(R); spin(0.25); if !r.e.held || !gate.open(R) { bad("the held key isn't seen", "") }; n = got; spin(0.5); if got - n < 6 { bad("time stands still while the key is held", "\(got - n) looks in half a second") }; set(0); spin(0.25); n = got; spin(0.4); if got != n || gate.busy { bad("it doesn't calm down after the key", "") }
            // A finger that lands looks for itself. The older look that arrives after it must not end the touch.
            set(R); r.e.look(KeyWatcher.Look(flags: R, keys: cur.keys, modifiers: cur.modifiers, clicks: 1, mouse: .zero), Steady.now.addingTimeInterval(0.05)); r.began(p(127, 30)); r.e.look(KeyWatcher.Look(flags: 0, keys: cur.keys, modifiers: 1, clicks: 1, mouse: .zero), Steady.now); if !r.e.busy { bad("a late look ends a touch that has just begun", "") }; r.send(.ended); set(0); spin(0.3)
            var late = 0; for i in 0..<120 { set(i % 2 == 0 ? R : 0); spin(Double(i % 8) * 0.006); w.stop(); n = got; spin(0.004); if got != n { late += 1 }; w.start() }; if late > 0 { bad("a look arrives after it was stopped", "\(late) times") }; w.stop(); if w.running { bad("it still runs", "") }
        case "unplug":   // a trackpad pulled out in the same instant a finger lands
            let t = TouchSource(), dev = UnsafeMutableRawPointer(bitPattern: 0x1000)!; t.awake = { true }; t.plug(dev, Pad.practice); var live = false, touches = 0, done = false; let dl = NSLock()
            t.handler = { e in switch e { case .began: if live { bad("a touch began twice", "") }; live = true; touches += 1; case .ended, .cancelled: if !live { bad("a cancel for a touch that never began", "") }; live = false; case .moved: if !live { bad("a movement without a touch", "") } } }
            Thread.detachNewThread { let f = Frames(); for _ in 0..<30_000 { f.set([(1, 65, 40, 4)]); t.frame(dev, f.data, 1); f.set([(1, 66, 40, 4)]); t.frame(dev, f.data, 1); t.frame(dev, f.data, 0) }; dl.withLock { done = true } }
            while !dl.withLock({ done }) { for _ in 0..<50 { t.unplug(dev); t.plug(dev, Pad.practice) }; RunLoop.main.run(until: Date().addingTimeInterval(0.0005)) }; spin(0.3); t.unplug(dev); spin(0.05); if live { bad("a touch that never ends", "") }; if touches < 100 { bad("too few touches to say anything", "\(touches)") }; print("      \(touches) touches")
        case "choose":   // changing one's mind in the file chooser
            var a = PadAction("Mine", "star", "k"); let was = a, ed = ActionEditor(action: Binding(get: { a }, set: { a = $0 }), model: m); Chooser.file = { nil }; ed.pick(PadAction(.openApp)); if a != was { bad("cancelling the file chooser throws the old action away", "\(was.label) became \(a.label)") }
            Chooser.file = { URL(fileURLWithPath: "/System/Applications/Notes.app") }; ed.pick(PadAction(.openApp)); if a.kind != .openApp || a.value != "/System/Applications/Notes.app" || a.id != was.id { bad("choosing an app doesn't work", "\(a)") }
        case "lines":    // three quick drawings in a row. The drawing area goes away once it has all three.
            for gap in [0.05, 0.1, 0.25, 0.5] { let w = window(Teach(model: m, store: r.store) {}, NSSize(width: 640, height: 334)); pump(0.25); if r.e.teach == nil { bad("no drawing area", "") }; let q = p(320, 171)
                for _ in 0..<3 { let s = [p(-60, -10), p(-20, -50), p(60, 50)]; var pts: [CGPoint] = []; for (a, b) in zip(s, s.dropFirst()) { for i in 0..<12 { let t = Double(i) / 12; pts.append(p(q.x + a.x + (b.x - a.x) * t, q.y + a.y + (b.y - a.y) * t)) } }
                    post(w, .leftMouseDown, pts[0]); pump(0.006); for x in pts.dropFirst() { post(w, .leftMouseDragged, x); pump(0.006) }; post(w, .leftMouseUp, pts.last!); pump(gap) }
                pump(0.6); if r.e.teach != nil { bad("a quick drawing is lost while teaching", "three drawings, \(gap) s apart, and it asks for another") }; close(w); pump(0.1) }
        default: print("unknown case"); exit(2)
        }
        r.levels.late = []; finish("pages \(c)", "done")
    }

    /// Clicks and drags all over one page, every 11 points, in any order, several times. Whatever comes out must be a setup that can be saved and read back.
    static func clicks(_ n: Int, _ seed: UInt64) -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited); limit(Double(n) * 0.1 + 60, "clicks"); noMenus(); var d = Dice(seed); let r = Rig(), m = AppModel(store: r.store, engine: r.e); m.allowed = true; m.connected = d.chance(0.5); r.store.config.shapes[1].action = PadAction(.openLink, value: "a.b"); r.store.config.shapes[2].action = PadAction(.typeText)
        var asked = 0; Chooser.file = { asked += 1; return asked % 2 == 0 ? URL(fileURLWithPath: "/System/Applications/Notes.app") : nil }
        let home = NSTemporaryDirectory() + "macropad-stress-\(getpid())", which = Int(seed % 5), name = ["pad", "shapes", "apps", "feel", "practice"][which]
        func apps() { r.store.config.apps = Array(Template.all.shuffled(using: &d).prefix(4)).map { AppLayout(bundle: $0.bundle, name: $0.name, layout: $0.layout) } }; if which >= 2 { apps() }
        let size = NSSize(width: 623, height: which == 1 ? 1000 : 780); var w: NSWindow!
        func open() { if w != nil { close(w) }; w = NSWindow(contentRect: NSRect(origin: NSPoint(x: -9000, y: -9000), size: size), styleMask: [.borderless], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.alphaValue = 0
            let v: AnyView; switch which { case 0: v = AnyView(VStack(alignment: .leading, spacing: 16) { PadEditor(model: m, store: r.store, layout: Binding(get: { r.store.config.layout }, set: { r.store.config.layout = $0 }), selected: .side(.right)); SizeSteppers(store: r.store) }); case 1: v = AnyView(ShapesPage(model: m, store: r.store, open: r.store.config.shapes.randomElement(using: &d)?.id, teaching: d.chance(0.15))); case 2: v = AnyView(AppsPage(model: m, store: r.store, editing: d.chance(0.6) ? r.store.config.apps.randomElement(using: &d)?.bundle : nil)); case 3: v = AnyView(FeelPage(model: m, store: r.store)); default: v = AnyView(PracticePage(model: m, store: r.store)) }
            w.contentView = NSHostingView(rootView: AnyView(v.frame(width: size.width, height: size.height, alignment: .topLeading))); w.orderBack(nil); pump(0.12) }
        open(); var changes = 0, last = r.store.config, typed = 0, kinds = Set<String>(), used = 0
        let texts = ["Mine", "", "  ", "🙂🙂", "שלום", "a\u{0301}\u{0301}\u{0301}", String(repeating: "long ", count: 80), "\n", "\"}{", "example.com/ü?q=1 2", "മലയാളം"]
        var spots: [CGPoint] = []; func more() { for x in stride(from: 5.0, to: size.width, by: 11) { for y in stride(from: 5.0, to: size.height, by: 11) { spots.append(p(x + d.real(-4, 4), y + d.real(-4, 4))) } }; spots.shuffle(using: &d) }
        for i in 0..<n {
            if spots.isEmpty { more() }; let q = spots.removeLast(); if i % 60 == 59 { if which == 2, r.store.config.apps.count < 2 { apps() }; if which == 1, r.store.config.shapes.count < 2 { r.store.config.shapes = PadShape.starters }; open() }
            if d.chance(0.2) { let e = p(q.x + d.real(-150, 150), q.y + d.real(-90, 90)); post(w, .leftMouseDown, q); for k in 1...8 { post(w, .leftMouseDragged, p(q.x + (e.x - q.x) * Double(k) / 8, q.y + (e.y - q.y) * Double(k) / 8)) }; post(w, .leftMouseUp, e) } else { tap(w, q, d.chance(0.15) ? 2 : 1) }
            pump(d.pick([0.0, 0.0, 0.01, 0.03])); if let t = w.firstResponder as? NSTextView { t.insertText(d.pick(texts), replacementRange: NSRange(location: NSNotFound, length: 0)); typed += 1; if d.chance(0.6) { w.makeFirstResponder(nil) } }; if d.chance(0.05) { type(d.pick([0, 53, 36, 124]), "a") }
            let c = r.store.config; if c != last { for (k, x) in ["buttons": c.layout.buttons != last.layout.buttons, "edges": [c.layout.left, c.layout.right, c.layout.bottom] != [last.layout.left, last.layout.right, last.layout.bottom], "middle": c.layout.draw != last.layout.draw, "sizes": c.sizes != last.sizes, "shapes": c.shapes != last.shapes, "apps": c.apps != last.apps, "speed": c.speed != last.speed, "exactness": c.strictness != last.strictness, "ticks": c.tick != last.tick, "size": c.size != last.size, "one hand": c.oneHand != last.oneHand] where x { kinds.insert(k) }; last = c; changes += 1
                let all = [c.layout] + c.apps.map(\.layout); if all.contains(where: { $0.buttons.count > Config.mostButtons }) || !PadSizes.sideRange.contains(c.sizes.side) || !PadSizes.topRange.contains(c.sizes.top) || !PadSizes.bottomRange.contains(c.sizes.bottom) || !(0...1).contains(c.strictness) || !Config.speeds.contains(c.speed) || c.shapes.contains(where: { $0.samples.isEmpty || $0.samples.count > 8 }) { bad("a click put a setting out of range", "\(c.sizes), \(all.map(\.buttons.count)) buttons, \(c.shapes.map(\.samples.count)) drawings") }
                if changes % 5 == 0 { let s = Store(folder: home); s.config = c; s.flush(); let b = Store(folder: home); if b.config != c || b.problem != nil { bad("what was set up isn't what is read back", "\(b.problem ?? "different")") } } }
            used += r.log.count; r.log = []; r.pass(0.05) }
        close(w); pump(0.3); r.quiet("clicks"); if r.e.teach != nil { bad("a drawing area is still there after its window has closed", "") }; if n >= 1000, which < 4, changes < 5 { bad("the clicks hardly reached anything", "\(changes) changes") }; if n >= 1000, which == 4, used < 5 { bad("the clicks hardly reached anything", "\(used) actions") }
        try? FileManager.default.removeItem(atPath: home); finish("clicks on \(name)", "\(n) clicks and drags, \(changes) settings changed (\(kinds.sorted().joined(separator: ", "))), \(typed) texts typed, \(used) actions, chooser opened \(asked) times, seed \(seed)")
    }

    /// The whole app through sleep, screens off and other people signing in, in any order.
    static func life(_ n: Int, _ seed: UInt64) -> Never {
        limit(Double(n) * 0.1 + 60, "sleep and wake"); let home = NSTemporaryDirectory() + "macropad-stress-\(getpid())"; try? FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true); try? #"{"welcomed":true,"menuIcon":false}"#.write(toFile: home + "/settings.json", atomically: true, encoding: .utf8)
        setenv("MACROPAD_HOME", home, 1); setenv("MACROPAD_LIVE", "1", 1); NSApplication.shared.setActivationPolicy(.prohibited); let a = AppDelegate(), spy = SpyPointer(), fake = FakeLevels(); a.engine = Engine(store: a.store, levels: fake); a.engine.runner.intercept = { _ in }; a.engine.pointer = spy; a.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification)); a.engine.useful = { true }; spin(0.2)
        var d = Dice(seed); let c = NSWorkspace.shared.notificationCenter; func say(_ x: Notification.Name) { c.post(name: x, object: nil) }
        let pairs: [(Notification.Name, Notification.Name)] = [(NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification), (NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification), (NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification)]; var awake = [true, true, true], away = 0, deaf = 0; a.mine = { awake[2] }
        // Nothing may run while nothing can come of it, and nothing may stay on the screen when it stops.
        if a.watcher.running { bad("the keyboard is looked at with no trackpad and no window", "") }
        a.touch.pretend = true; if !a.watcher.running { bad("a trackpad that is plugged in isn't noticed", "") }
        a.store.config.on = false; if a.watcher.running { bad("the keyboard is looked at while paused", "") }; if a.engine.gate.open(R) { bad("paused, but touches still belong to the pad", "") }
        a.model.windows += 1; if !a.watcher.running { bad("paused with a window open: the picture of the key can't follow", "") }; a.model.windows -= 1; if a.watcher.running { bad("the keyboard is looked at after the window has closed", "") }
        a.store.config.on = true; if !a.watcher.running { bad("the pad stays off after a pause", "") }
        func look(_ f: UInt64, _ t: Double) { a.engine.look(KeyWatcher.Look(flags: f, keys: 1, modifiers: 1, clicks: 1, mouse: .zero), Steady.now.addingTimeInterval(t)) }
        look(0, 0); look(R, 0.1); look(R, 2); if a.engine.hud.state != .map { bad("no map to test with", "\(a.engine.hud.state)") }
        a.touch.pretend = false; if a.engine.hud.state != .hidden || a.engine.held { bad("the map stays up when the trackpad is unplugged under it", "\(a.engine.hud.state)") }
        a.touch.pretend = true; look(0, 3); look(R, 3.1); look(0, 3.2); look(R, 3.3); look(0, 3.4); if !a.engine.locked { bad("no lock to test with", "") }
        a.touch.pretend = false; if a.engine.locked || a.engine.hud.state != .hidden || a.engine.gate.open(0) { bad("the pad stays on when its trackpad is gone", "") }
        a.touch.pretend = true; look(0, 5); look(R, 5.1); look(R, 7); a.store.config.on = false; if a.engine.hud.state != .hidden || a.engine.held { bad("the map stays up after a pause", "") }; a.store.config.on = true
        // Back to sleep within a second, and a first answer that was wrong.
        say(pairs[0].0); say(pairs[0].1); spin(0.05); say(pairs[0].0); spin(1.2); if !a.touch.asleep || a.watcher.running { bad("the pad wakes up while the Mac sleeps", "") }
        var right = false; a.mine = { right }; say(pairs[0].1); right = true; spin(1.2); if a.touch.asleep || !a.watcher.running { bad("one wrong answer keeps the pad off after sleep", "") }; a.mine = { awake[2] }
        for i in 0..<n {
            let k = d.roll(3); say(awake[k] ? pairs[k].0 : pairs[k].1); awake[k].toggle(); if d.chance(0.3) { spin(d.pick([0.005, 0.05])) }
            // A finger that was down when it began.
            if d.chance(0.3) { a.engine.handle(.began(Finger(id: 1, at: p(127, 30)), size: Pad.practice), from: .practice); a.engine.handle(.moved([Finger(id: 1, at: p(127, 35))]), from: .practice); if d.chance(0.5) { a.engine.cancelPractice() } }
            if !awake[2], a.watcher.running { away += 1 }; if awake == [true, true, true], !a.watcher.running || a.touch.asleep { deaf += 1; bad("the pad stays off after the Mac is back", "step \(i)") }
        }
        for k in 0..<3 where !awake[k] { say(pairs[k].1) }; spin(1.3); if !a.watcher.running || a.touch.asleep { bad("the pad stays off after the Mac is back", "at the end") }; if spy.down || a.engine.locked { bad("the pointer or the lock stays on", "") }
        if away > 0 { bad("it wakes up while someone else is using the Mac", "\(away) times") }
        if Levels.stopped > 0 { bad("a test tried to set the real volume or brightness", "\(Levels.stopped) times") }; if fake.sent == 0 { bad("the pretend speakers were never used, so the real ones may have been", "") }
        a.store.config.speed = 1.75; a.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification)); if Store(folder: home).config.speed != 1.75 { bad("a change just before quitting is lost", "") }
        try? FileManager.default.removeItem(atPath: home); finish("sleep and wake", "\(n) changes of state, \(a.touch.starts) times the trackpads were looked for, seed \(seed)")
    }
}
