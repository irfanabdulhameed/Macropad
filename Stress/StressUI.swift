import AppKit
import SwiftUI

/// The windows and the indicator, drawn far off the screen and never in front.
extension Stress {
    static func footprint() -> Double { var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }; return Double(i.phys_footprint) / 1_048_576 }
    static func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    static func window<V: View>(_ v: V, _ s: NSSize) -> NSWindow { let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: -9000, y: -9000), size: s), styleMask: [.borderless], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.alphaValue = 0; w.contentView = NSHostingView(rootView: AnyView(v)); w.orderBack(nil); return w }
    static func close(_ w: NSWindow, pressed: Bool = false) { WindowHost.empty(w, pressed: pressed); w.close() }

    static func ui(_ n: Int, _ seed: UInt64) -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited); limit(Double(n) * 0.2 + 120, "interface"); var d = Dice(seed); let r = Rig(), m = AppModel(store: r.store, engine: r.e), hud = HUDController(r.e) { _ in }; m.firstRunInFront = { false }      // the first run reads the keyboard
        let mine = PadShape(name: "Mine", action: PadAction(.lastApp), samples: Array(repeating: Recognizer.resample(PadShape.circle), count: 6)); r.store.config.shapes.append(mine)
        var ws = [window(SettingsView(model: m, store: r.store), SettingsView.size), window(ScrollView { ShapesPage(model: m, store: r.store, open: mine.id) }, NSSize(width: 620, height: 900)), window(PadEditor(model: m, store: r.store, layout: Binding(get: { r.store.config.layout }, set: { r.store.config.layout = $0 }), selected: .button(2)), NSSize(width: 600, height: 700)), window(WelcomeView(model: m, store: r.store) {}, WelcomeView.size)]
        var last = ""; signal(SIGTRAP) { _ in _exit(98) }; let file = NSTemporaryDirectory() + "macropad-stress-last.txt"
        var biggest = 0.0, slow = ""; spin(0.3)
        for i in 0..<n {
            let k = d.roll(17); last = "step \(i), change \(k), seed \(seed)"; try? last.write(toFile: file, atomically: false, encoding: .utf8)
            let change = {
                switch k {
                case 0: m.page = d.pick(Page.allCases)
                case 1, 2: if !r.store.config.layout.buttons.isEmpty { r.store.config.layout.buttons.remove(at: d.roll(r.store.config.layout.buttons.count)) }
                case 3: if r.store.config.layout.buttons.count < 8 { r.store.config.layout.buttons.append(PadAction(d.pick(ActionKind.allCases))) }
                case 4: r.store.config.layout = layout(&d)
                case 5, 6: if let x = r.store.config.shapes.firstIndex(where: { $0.id == mine.id }), !r.store.config.shapes[x].samples.isEmpty { r.store.config.shapes[x].samples.removeLast() }
                case 7: if let x = r.store.config.shapes.firstIndex(where: { $0.id == mine.id }) { r.store.config.shapes[x].samples.append(contentsOf: Array(repeating: Recognizer.resample(PadShape.circle), count: 1 + d.roll(4))) } else { r.store.config.shapes.append(mine) }
                case 8: if !r.store.config.shapes.isEmpty { r.store.config.shapes.remove(at: d.roll(r.store.config.shapes.count)) }
                case 9: r.store.config.shapes = PadShape.starters + (d.chance(0.5) ? [mine] : [])
                case 10: r.store.config.apps = d.chance(0.4) ? [] : Array(Template.all.shuffled(using: &d).prefix(d.roll(12))).map { AppLayout(bundle: $0.bundle, name: $0.name, layout: $0.layout, off: d.chance(0.2)) }
                case 11: m.connected.toggle(); m.padSize = m.connected ? d.pick([CGSize(width: 160, height: 115), CGSize(width: 105, height: 76), CGSize(width: 130, height: 81)]) : nil
                case 12: m.fingers = (0..<d.roll(6)).map { _ in p(d.real(0, 130), d.real(0, 82)) }
                case 13: r.store.config.size = d.pick(HUDSize.allCases); r.store.config.place = d.pick([.bottom, .pointer]); r.store.config.on = d.chance(0.8)
                case 14: r.e.pretend = d.pick([nil, "com.apple.Safari", "gone"])
                default: break }
            }
            let t = ms { if d.chance(0.6) { withAnimation(Motion.state) { change() } } else { change() }
                if k >= 14 {      // use the pad, so the indicator changes over and over
                    let o: Engine.Origin = d.chance(0.5) ? .pad : .practice; if d.chance(0.6) { r.press() } else { r.flags = 0; r.look() }; if d.chance(0.3) { r.pass(1); r.look() }
                    let a = d.pick([p(3, 30), p(127, 40), p(65, 80), p(125, 80), p(65, 40)]); r.began(a, 1, o); for j in 0..<d.roll(12) { r.moved(p(a.x + Double(j) * d.real(-3, 3), a.y + Double(j) * d.real(-3, 3)), 1, o); if d.chance(0.3) { spin(0.002) } }; if d.chance(0.8) { r.send(.ended, o) }; r.pass(d.pick([0.1, 1, 6])) }
                spin(d.pick([0.001, 0.004, 0.016])) }
            if t > biggest { biggest = t; slow = "change \(k)" }
            if d.chance(0.01) { let x = d.roll(ws.count); if x == 0 { close(ws[0]); ws[0] = window(SettingsView(model: m, store: r.store), SettingsView.size) } }
            if i == n / 2 { print(String(format: "      half way: %.0f MB", footprint())) }
        }
        r.quiet("interface"); spin(0.6); if hud.window != nil { bad("the indicator's window stays open", "\(r.e.hud.state)") }
        ws.forEach { close($0) }; spin(0.3); finish("interface", String(format: "%d changes, slowest %.0f ms (%@), %.0f MB at the end, seed %d", n, biggest, slow, footprint(), Int(seed)))
    }

    /// A mouse drag on the practice pad that is cut off half way.
    static func drag() -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited); limit(60, "drag"); let r = Rig(), m = AppModel(store: r.store, engine: r.e); let w = window(SettingsView(model: m, store: r.store), SettingsView.size); spin(0.4)
        let s = 3.6, left = 177 + (SettingsView.size.width - 177 - Pad.practice.width * s) / 2, top = 24.0 + 58 + 14
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: left + x * s, y: SettingsView.size.height - top - (Pad.practice.height - y) * s) }
        func send(_ t: NSEvent.EventType, _ q: CGPoint) { if let e = NSEvent.mouseEvent(with: t, location: q, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { w.sendEvent(e); spin(0.01) } }
        let before = r.levels.values[.volume]!; send(.leftMouseDown, at(127, 30)); for i in 1...10 { send(.leftMouseDragged, at(127, 30 + Double(i))) }
        let reached = r.e.busy && r.levels.values[.volume]! != before; print("      the drag reached the pad: \(reached)"); if !reached { bad("the test drag never reached the pad", "\(r.e.busy)") }
        m.page = .feel; spin(0.4); for _ in 0..<20 { r.pass(1); r.look() }
        if r.e.busy || r.e.hud.state != .hidden { bad("changing the page half way through a drag leaves the touch going", "\(r.e.hud.state)") }
        send(.leftMouseUp, at(127, 40)); m.page = .practice; spin(0.4); r.log = []; send(.leftMouseDown, at(65, 76)); send(.leftMouseUp, at(65, 76)); if r.log != ["playPause"] { bad("the next tap after that does the wrong thing", "\(r.log)") }
        r.log = []; send(.leftMouseDown, at(65, 76)); send(.leftMouseDragged, at(65, 75)); close(w, pressed: true); spin(0.3); if !r.log.isEmpty { bad("closing the window presses the button under the mouse", "\(r.log)") }; for _ in 0..<20 { r.pass(1); r.look() }; if r.e.busy || r.e.hud.state != .hidden { bad("closing the window half way through a drag leaves the touch going", "\(r.e.hud.state)") }
        // The drawing area on the Shapes page: each line arrives once, whole, and starts afresh.
        var got: [Int] = []; let dw = window(DrawPad(model: m) { got.append($0.count) }, NSSize(width: 325, height: 205)); spin(0.3)
        func draw(_ t: NSEvent.EventType, _ x: Double) { if let e = NSEvent.mouseEvent(with: t, location: CGPoint(x: x, y: 100), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: dw.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { dw.sendEvent(e); spin(0.01) } }
        for _ in 0..<3 { draw(.leftMouseDown, 50); for i in 1...20 { draw(.leftMouseDragged, 50 + Double(i) * 10) }; draw(.leftMouseUp, 250) }; draw(.leftMouseDown, 50); draw(.leftMouseUp, 50)
        if got.count != 3 || got.contains(where: { $0 < 15 || $0 > 23 }) { bad("the next window ignores the mouse after a cut-off drag", "\(got)") }
        draw(.leftMouseDown, 50); for i in 1...15 { draw(.leftMouseDragged, 50 + Double(i) * 10) }; let had = got.count; close(dw, pressed: true); spin(0.2); if got.count != had { bad("closing the window keeps half a drawing", "\(got)") }
        // An indicator that fades while a drawing has just been started must leave the drawing alone.
        for pressed in [false, true] { var whole: [Int] = []; let x = window(DrawPad(model: m) { whole.append($0.count) }, NSSize(width: 325, height: 205)), other = window(Text("card"), NSSize(width: 100, height: 50)); spin(0.3)
            func go(_ t: NSEvent.EventType, _ q: Double) { if let e = NSEvent.mouseEvent(with: t, location: CGPoint(x: q, y: 100), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: x.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { x.sendEvent(e); spin(0.01) } }
            go(.leftMouseDown, 50); for i in 1...10 { go(.leftMouseDragged, 50 + Double(i) * 10) }; close(other, pressed: pressed); spin(0.05); for i in 11...20 { go(.leftMouseDragged, 50 + Double(i) * 10) }; go(.leftMouseUp, 250); close(x)
            print("      a window closing during a drawing elsewhere, \(pressed ? "with" : "without") a pretend lift: lines of \(whole) points"); if !pressed, whole != [21] { bad("a fading indicator cuts off a drawing", "\(whole)") } }
        // The card for a line it doesn't know: its first button teaches the line, and the window is no bigger than the card.
        let hud = HUDController(r.e) { if case .teach(let s) = $0 { r.e.teachLast(s) } }; let n0 = r.store.config.shapes.map(\.samples.count).reduce(0, +); r.began(p(35, 30), 1, .practice); for i in 1...20 { r.moved(p(35 + Double(i) * 3, 30), 1, .practice) }; r.send(.ended, .practice); spin(0.6)
        if let h = hud.window { if h.frame.width > 440 || h.ignoresMouseEvents { bad("the card's window doesn't shrink to the card", "\(h.frame.size)") }; for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { if let e = NSEvent.mouseEvent(with: t, location: CGPoint(x: h.frame.width / 2 - 45, y: HUDController.margin + 24), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: h.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { h.sendEvent(e); spin(0.05) } } } else { bad("no card for an unknown line", "\(r.e.hud.state)") }
        if r.store.config.shapes.map(\.samples.count).reduce(0, +) != n0 + 1 { bad("the card's button does nothing", "\(r.e.hud.state)") }
        finish("cut-off drags", "3 drags, lines of \(got) points")
    }

    /// Opening, using and closing everything again and again. Memory must settle.
    static func soak(_ n: Int, _ seed: UInt64) -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited); limit(Double(n) * 2 + 60, "soak"); var d = Dice(seed); let r = Rig(), m = AppModel(store: r.store, engine: r.e), hud = HUDController(r.e) { _ in }; var marks: [Double] = []
        for i in 0..<n { autoreleasepool {
            let w = window(SettingsView(model: m, store: r.store), SettingsView.size); for g in Page.allCases { m.page = g; spin(0.01) }; close(w)
            for a in [p(127, 30), p(65, 80), p(65, 40)] { r.press(); r.began(a); for _ in 0..<30 { r.moved(p(a.x + d.gauss() * 3, a.y + d.gauss() * 3)) }; spin(0.01); r.send(.ended); r.pass(6) }; r.flags = 0; r.look(); spin(0.25) }
            if i % max(1, n / 5) == max(1, n / 5) - 1 { marks.append(footprint()) } }
        r.quiet("soak"); spin(0.5); let left = NSApp.windows.filter(\.isVisible).count; if left > 0 { bad("windows left open", "\(left), indicator \(hud.window != nil)") }
        if let a = marks.dropFirst().first, let b = marks.last, b - a > 25 { bad("memory keeps growing", "\(marks.map { Int($0) }) MB") }
        finish("open and close", "\(n) rounds, memory \(marks.map { "\(Int($0))" }.joined(separator: ", ")) MB")
    }
}
