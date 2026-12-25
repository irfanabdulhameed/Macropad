import AppKit
import SwiftUI

/// Situations found by reading the code a second time. Each one failed before it was put right.
extension Stress {
    enum FakeScreen { static var level: Float = 0.5, reads = 0 }

    static func more() -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited); limit(60, "more situations")
        // A shortcut so quick that the key and the letter arrive in one look. Two of them are not a double tap.
        var r = Rig(); func chord() { r.flags = 0; r.pass(0.033); r.look(); r.flags = R; r.keys += 1; r.pass(0.033); r.look(); r.flags = 0; r.pass(0.06); r.look() }
        r.look(); chord(); r.pass(0.1); r.look(); chord(); if r.e.locked { bad("two quick shortcuts switch the pad on", "\(r.e.hud.state)") }
        r = Rig(); r.look(); for f in [R, 0, R, 0] as [UInt64] { r.flags = f; r.pass(0.08); r.look() }; if !r.e.locked { bad("an ordinary double tap stopped working", "") }; r.pass(0.05); r.look(); chord(); if r.e.locked { bad("a quick shortcut doesn't end the lock", "") }
        r = Rig(); r.look(); r.flags = R; r.keys += 1; for _ in 0..<20 { r.pass(0.033); r.look() }; if r.e.hud.state != .hidden { bad("the map opens over a shortcut that is held", "\(r.e.hud.state)") }
        // Typing just before holding the key must not switch the pad off.
        r = Rig(); r.look(); r.keys += 1; for _ in 0..<4 { r.pass(0.033); r.look() }; r.flags = R; for _ in 0..<20 { r.pass(0.033); r.look() }; if r.e.hud.state != .map || !r.e.listening { bad("the pad stays off after ordinary typing", "\(r.e.hud.state)") }

        // The brightness keys, or the Mac itself, change a built-in screen between two slides.
        let s = Displays(); s.can = { _ in true }; s.get = { _, v in FakeScreen.reads += 1; v.pointee = FakeScreen.level; return 0 }; s.put = { _, v in FakeScreen.level = v; return 0 }
        func ask() -> Double { var v = -1.0, done = false; s.begin(5) { if case .ready(let x) = $0 { v = x }; done = true }; while !done { drain() }; return v }
        _ = ask(); FakeScreen.level = 0.9; let v = ask(); if abs(v - 0.9) > 0.001 { bad("a slide starts from an old brightness, so the screen jumps", "the screen is at 0.9, the slide starts at \(v)") }
        s.set(5, 0.3); let after = ask(); if abs(after - 0.3) > 0.001 { bad("a slide right after another starts from the wrong brightness", "\(after)") }

        // The indicator set to show problems only, and three quick changes.
        r = Rig(); r.store.config.place = .off; let hud = HUDController(r.e) { _ in }
        r.e.hud.state = .permission("Copy"); spin(0.3); r.e.hud.state = .buttons(0, cancelling: false); spin(0.03); r.e.hud.state = .buttons(1, cancelling: false); spin(0.03); r.e.hud.state = .permission("Copy"); spin(0.5)
        if hud.window == nil { bad("a problem card disappears by itself", "\(r.e.hud.state)") }; r.e.hud.state = .hidden; spin(0.5); if hud.window != nil { bad("the card's window stays open", "") }

        // The same setting: a volume slide straight after a problem card must not keep the window up until the finger rests.
        r.e.hud.state = .permission("Copy"); spin(0.3); var up = 0; for i in 1...16 { r.e.hud.state = .level(PadSlider(.volume), Double(i) / 20, fine: false); spin(0.03); if i > 11, hud.window != nil { up += 1 } }
        if up > 0 { bad("the volume bar shows although only problems should", "still up at \(up) of the last 5 levels") }; r.e.hud.state = .hidden; spin(0.5); if hud.window != nil { bad("the card's window stays open", "after a slide") }

        // The pointer leaves an old card while a new shape is being drawn.
        r = Rig(); r.press(); r.began(p(40, 30)); for i in 1...10 { r.moved(p(40 + Double(i), 30)) }; r.e.dismissSoon(); for i in 1...20 { r.pass(0.1); r.moved(p(50 + Double(i), 30)) }
        if r.e.hud.state != .drawing { bad("the drawing disappears while it is being drawn", "\(r.e.hud.state)") }; r.quiet("drawing")
        // On the lock screen, and while someone else is signed in, the pad does nothing. Practice has its own window.
        r = Rig(); r.e.present = { false }; r.press(); r.began(p(65, 80)); r.send(.ended); r.began(p(127, 30)); r.moved(p(127, 50)); r.send(.ended); if !r.log.isEmpty || r.levels.sent > 0 || r.pointer.holds > 0 { bad("the pad works while the Mac is locked", "\(r.log), \(r.levels.sent)") }
        r.began(p(65, 80), 1, .practice); r.send(.ended, .practice); if r.log != ["playPause"] { bad("practice stopped working", "\(r.log)") }
        let t = ms { for _ in 0..<200 { _ = Desk.open } } / 200; print(String(format: "      asking macOS whether it is locked: %.2f ms, answer now: %@", t, Desk.open ? "not locked" : "LOCKED")); if t > 4 { bad("asking takes too long", "\(t) ms") }
        finish("more situations", "done")
    }

    /// A disk with no room left, on a small pretend disk.
    static func fullDisk() -> Never {
        limit(90, "full disk"); let base = NSTemporaryDirectory() + "macropad-stress-\(getpid())", vol = base + "-disk", fm = FileManager.default; try? fm.createDirectory(atPath: vol, withIntermediateDirectories: true)
        @discardableResult func run(_ a: String...) -> Int32 { let q = Process(); q.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil"); q.arguments = a; try? q.run(); q.waitUntilExit(); return q.terminationStatus }
        func leave() -> Never { run("detach", vol, "-force", "-quiet"); try? fm.removeItem(atPath: base + ".dmg"); try? fm.removeItem(atPath: vol); finish("full disk", "done") }
        guard run("create", "-size", "4m", "-fs", "HFS+", "-volname", "macropad-stress", "-quiet", base) == 0, run("attach", base + ".dmg", "-nobrowse", "-quiet", "-mountpoint", vol) == 0 else { bad("the pretend disk couldn't be made", ""); leave() }
        let home = vol + "/home", file = home + "/settings.json", filler = vol + "/filler"; try? fm.createDirectory(atPath: home, withIntermediateDirectories: true)
        func read(_ f: String) -> Data? { try? Data(contentsOf: URL(fileURLWithPath: f)) }
        func fill() { fm.createFile(atPath: filler, contents: nil); let h = open(filler, O_WRONLY | O_APPEND); for n in [65536, 4096, 512] { let b = [UInt8](repeating: 1, count: n); while write(h, b, n) == n {} }; fsync(h); Darwin.close(h) }
        func kept() -> [Data] { ((try? fm.contentsOfDirectory(atPath: home)) ?? []).filter { $0.hasPrefix("settings-") }.compactMap { read(home + "/" + $0) } }
        var c = Config(); c.welcomed = true; c.shapes += (0..<60).map { PadShape(name: "Mine \($0)", action: PadAction(.lastApp), samples: Array(repeating: Recognizer.resample(PadShape.circle), count: 3)) }; let good = try! JSONEncoder().encode(c)

        // A change that couldn't be saved is saved once there is room, at the latest when quitting.
        try! good.write(to: URL(fileURLWithPath: file)); var s = Store(folder: home); if s.problem != nil { bad("a good file is flagged", s.problem!) }; fill()
        s.config.speed = 1.5; spin(0.8); if s.problem == nil { bad("no warning that the disk is full", "") }; if read(file) != good { bad("the saved file was damaged by a full disk", "\(read(file)?.count ?? -1) bytes of \(good.count)") }
        try? fm.removeItem(atPath: filler); s.flush(); if Store(folder: home).config.speed != 1.5 { bad("a change made while the disk was full is lost at quit", "") }; if fm.fileExists(atPath: home), try! fm.contentsOfDirectory(atPath: home) != ["settings.json"] { bad("files left behind", "\(try! fm.contentsOfDirectory(atPath: home))") }
        spin(0.1); if s.problem != nil { bad("the warning stays after saving worked", s.problem!) }

        // A partly unreadable file, and no room to keep a copy of it.
        var j = try! JSONSerialization.jsonObject(with: good) as! [String: Any], shapes = j["shapes"] as! [Any]; shapes[5] = ["name": "Hurt", "samples": "?"]; j["shapes"] = shapes; let hurt = try! JSONSerialization.data(withJSONObject: j)
        try! hurt.write(to: URL(fileURLWithPath: file)); fill(); s = Store(folder: home); let said = s.problem ?? ""; if s.config.shapes.count != c.shapes.count - 1 { bad("more was lost than the damaged shape", "\(s.config.shapes.count)") }
        for k in kept() where k != hurt { bad("the copy that was kept is itself cut off", "\(k.count) bytes of \(hurt.count). It said: \(said)") }
        s.config.speed = 0.7; s.flush(); if read(file) != hurt, !kept().contains(hurt) { bad("the old file is gone while the disk is full", "") }
        try? fm.removeItem(atPath: filler); s.config.speed = 0.8; s.flush(); if !kept().contains(hurt) { bad("the old file is gone, though the app said it was kept", said) }; if Store(folder: home).config.speed != 0.8 { bad("the new settings weren't saved", "") }
        leave()
    }
}
