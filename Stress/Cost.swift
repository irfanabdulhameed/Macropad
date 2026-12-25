import AppKit
import SwiftUI

/// What things cost, in processor time. Waiting costs nothing, so a busy Mac doesn't change the answer much.
extension Stress {
    static func cpu() -> Double { var r = rusage(); getrusage(RUSAGE_SELF, &r); func s(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1e6 }; return s(r.ru_utime) + s(r.ru_stime) }
    static func dots(_ m: AppModel, _ p: [CGPoint]) { m.fingers = p }
    static func cost(_ what: String) -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited); limit(60, "cost"); let r = Rig(), m = AppModel(store: r.store, engine: r.e); m.connected = true; let n = 300
        func paced(_ name: String, _ f: (Int) -> Void) { for i in 0..<20 { f(i); spin(0.01) }; let a = cpu(); for i in 0..<n { f(i); spin(0.01) }; print(String(format: "%@ %.3f ms a step", name, (cpu() - a) * 1000 / Double(n))) }
        let wave = { (i: Int) in 41 + 30 * sin(Double(i) / 25) }
        switch what {
        case "slide": let hud = HUDController(r.e) { _ in }; r.press(); r.began(p(127, 41)); spin(0.4); paced("slide") { r.moved(p(127, wave($0))) }; _ = hud
        case "draw": let hud = HUDController(r.e) { _ in }; r.press(); r.began(p(65, 41)); spin(0.4); paced("draw") { r.moved(p(65 + 25 * cos(Double($0) / 25), wave($0))) }; _ = hud
        case "practice", "pad", "shapes", "apps", "feel", "general", "check":
            m.windows = 1; m.page = Page(rawValue: what)!; let w = window(SettingsView(model: m, store: r.store), SettingsView.size); spin(0.6); paced("fingers on \(what)") { dots(m, [p(127, wave($0))]) }; close(w)
        case "slideopen": m.windows = 1; m.page = .practice; let w = window(SettingsView(model: m, store: r.store), SettingsView.size), hud = HUDController(r.e) { _ in }; r.press(); r.began(p(127, 41)); spin(0.6); paced("slide with settings open") { r.moved(p(127, wave($0))) }; close(w); _ = hud
        case "frame":
            let t = TouchSource.shared, d = UnsafeMutableRawPointer(bitPattern: 0x1000)!, f = Frames(); t.plug(d, Pad.practice); t.awake = { false }; t.handler = { _ in }; f.set([(1, 60, 40, 4), (2, 70, 40, 4)]); let a = cpu(); for _ in 0..<200_000 { t.frame(d, f.data, 2) }; print(String(format: "trackpad frame not for us %.5f ms", (cpu() - a) * 1000 / 200_000))
        case "look": let a = cpu(); for _ in 0..<20_000 { r.e.look(KeyWatcher.look(), Steady.now) }; print(String(format: "one look at the keyboard %.4f ms", (cpu() - a) * 1000 / 20_000))
        case "volume": let a = cpu(); for _ in 0..<2000 { _ = Volume.level }; let g = (cpu() - a) / 2; let b = cpu(); for _ in 0..<2000 { _ = Volume.muted }; print(String(format: "volume read %.4f ms, muted read %.4f ms", g, (cpu() - b) / 2))
        case "memory":
            print(String(format: "memory: %.1f MB at the start", footprint())); let hud = HUDController(r.e) { _ in }
            for round in 1...2 { autoreleasepool { m.windows = 1; let w = window(SettingsView(model: m, store: r.store), SettingsView.size); for g in Page.allCases { m.page = g; spin(0.25) }; print(String(format: "  round %d: %.1f MB with settings open", round, footprint())); m.windows = 0; close(w) }
                spin(1.5); let kept = footprint(), given = malloc_zone_pressure_relief(nil, 0); spin(0.3); print(String(format: "  closed: %.1f MB, asked back %.1f MB, then %.1f MB", kept, Double(given) / 1048576, footprint())) }
            r.press(); r.began(p(127, 30)); for i in 0..<60 { r.moved(p(127, 30 + Double(i) / 3)); spin(0.01) }; print(String(format: "  sliding: %.1f MB", footprint())); r.quiet(""); spin(1); print(String(format: "  after sliding: %.1f MB", footprint())); _ = hud
        default: paced("nothing") { _ in }
        }
        exit(0)
    }
}
