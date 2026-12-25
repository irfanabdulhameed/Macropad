import AppKit
import SwiftUI

// Draws the pictures in the readme. The pad, the cards and the shapes are the app's own views, so the pictures can't drift from the app.

// MARK: - Look

enum Look {
    static let ground = Color(red: 0.776, green: 0.925, blue: 0.886), ink = Color(red: 0.055, green: 0.149, blue: 0.133)
    static let mint = Color(red: 0.310, green: 0.827, blue: 0.722), graphite = Color(red: 0.106, green: 0.114, blue: 0.129)
    static func title(_ s: CGFloat) -> Font { .system(size: s, weight: .semibold) }
}

/// Quick to start, long soft landing. The same curve as Motion.enter.
func land(_ t: Double, _ from: Double, _ length: Double) -> Double { curve((t - from) / length, 0.16, 1, 0.3, 1) }
/// A hand's own movement: it speeds up and slows down.
func glide(_ t: Double, _ from: Double, _ length: Double) -> Double { curve((t - from) / length, 0.45, 0, 0.3, 1) }
func curve(_ x: Double, _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> Double {
    if x <= 0 { return 0 }; if x >= 1 { return 1 }
    func b(_ u: Double, _ p: Double, _ q: Double) -> Double { 3 * (1 - u) * (1 - u) * u * p + 3 * (1 - u) * u * u * q + u * u * u }
    var lo = 0.0, hi = 1.0; for _ in 0..<30 { let m = (lo + hi) / 2; if b(m, x1, x2) < x { lo = m } else { hi = m } }
    return b((lo + hi) / 2, y1, y2)
}
/// In over `a`, out over `z`, between two moments.
func window(_ t: Double, _ from: Double, _ to: Double, _ a: Double = 0.3, _ z: Double = 0.2) -> Double { min(land(t, from, a), 1 - glide(t, to - z, z)) }

// MARK: - Parts

/// The app's pad at any size, with the parts arriving one after another.
struct PadScene: View {
    var layout = PadLayout()
    var width: CGFloat
    var on = 1.0, levels: [Side: Double] = [:]
    var lit: Zone?
    var finger: CGPoint?
    var press = 1.0, trail: [CGPoint] = [], trailOn = 1.0, shapes = PadShape.starters
    private let base: CGFloat = 372
    var body: some View {
        let k = width / base, h = base * Pad.practice.height / Pad.practice.width, s = Double(base / Pad.practice.width)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Look.graphite)
            ZStack(alignment: .topLeading) {
                PadPicture(layout: layout, sizes: PadSizes(), scale: s, levels: levels, shapes: shapes, lit: lit).opacity(on)
                PadPicture(layout: PadLayout(buttons: [], left: PadSlider(.none), right: PadSlider(.none), draw: false), sizes: PadSizes(), scale: s, trail: trail).opacity(trailOn)
                if let f = finger {
                    // On a lit button the blue dot would vanish, so it is white there.
                    ZStack(alignment: .topLeading) { FingerDot(at: CGPoint(x: f.x * s, y: (Pad.practice.height - f.y) * s), scale: s) }.frame(width: base, height: h, alignment: .topLeading)
                        .grayscale(lit == nil ? 0 : 1).brightness(lit == nil ? 0 : 0.6)
                        .scaleEffect(0.8 + 0.2 * press, anchor: UnitPoint(x: f.x / Pad.practice.width, y: 1 - f.y / Pad.practice.height)).opacity(press)
                }
            }.frame(width: base, height: h).padding(10)
        }.frame(width: base + 20, height: h + 20).scaleEffect(k * base / (base + 20), anchor: .topLeading).frame(width: width, height: width * (h + 20) / (base + 20), alignment: .topLeading)
            .environment(\.colorScheme, .dark)
    }
}

/// One of the app's cards, drawn in the state it is in.
@MainActor struct HUDCard: View {
    var state: HUDState, layout = PadLayout(), trail: [CGPoint] = [], scale: CGFloat = 1, on = 1.0, top = true
    static let store: Store = { let s = Store(folder: NSTemporaryDirectory() + "macropad-pictures-\(getpid())"); var c = Config(); c.welcomed = true; s.config = c; return s }()
    var body: some View {
        let hud = HUDModel(); hud.state = state; hud.layout = layout; hud.trail = trail; hud.levels = [.left: 0.8, .right: 0.64]
        return HUDView(hud: hud, store: Self.store).fixedSize().padding(-HUDController.margin).scaleEffect(scale, anchor: .topLeading).opacity(on).offset(y: 6 * (1 - on)).environment(\.colorScheme, .dark)
    }
}

struct KeyCap: View {
    var down = 0.0
    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Look.graphite)
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.accentColor).opacity(down)
            Image(systemName: "command").font(.system(size: 21, weight: .medium)).padding(14)
            Text("command").font(.system(size: 13.5, weight: .medium)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(.leading, 13).padding(.bottom, 10)
        }.foregroundStyle(.white).frame(width: 112, height: 96).scaleEffect(1 - 0.03 * down)
    }
}

/// A line of text that gives way to the next one: the old one leaves quickly, the new one lands softly.
struct Lines: View {
    var t: Double, lines: [(from: Double, to: Double, text: String)], size: CGFloat
    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(lines.indices, id: \.self) { i in
                let l = lines[i], a = l.from <= 0 ? 1 : land(t, l.from, 0.5), z = glide(t, l.to - 0.22, 0.22)
                Text(l.text).font(Look.title(size)).tracking(-0.02 * size).foregroundStyle(Look.ink).fixedSize().opacity(min(a, 1 - z)).blur(radius: 6 * max(1 - a, z)).offset(y: 10 * (1 - a) - 6 * z)
            }
        }
    }
}

// MARK: - The moving pictures

/// Hold the key, slide, tap, draw. Each line of text is acted out on the pad next to it.
struct Hero: View {
    static let size = CGSize(width: 800, height: 450), length = 12.4
    var t: Double
    private var circle: [CGPoint] { (0...72).map { let a = Double($0) / 72 * 2 * .pi * 0.985 + .pi / 2, w = 1 + 0.02 * sin(a * 3 + 1); return CGPoint(x: 64 + 21 * cos(a) * w, y: 34 + 21 * sin(a) * w) } }
    var body: some View {
        let hold = min(land(t, 0.7, 0.16), 1 - glide(t, 11.5, 0.16)), map = min(land(t, 1.1, 0.5), 1 - glide(t, 11.5, 0.3))
        let slide = glide(t, 3.2, 1.7), y = 13 + 30 * slide, level = 0.24 + 30 * slide / 66 * 1.25
        let drawn = glide(t, 8.1, 1.7), n = Int((Double(circle.count - 1) * drawn).rounded()), line = Array(circle.prefix(n + 1))
        let tapping = t >= 6.0 && t < 6.75, finger: (CGPoint, Double)? = t < 5.4 ? (CGPoint(x: 123, y: y), window(t, 2.9, 5.15, 0.2, 0.18)) : t < 7.4 ? (CGPoint(x: 79, y: 73), window(t, 5.95, 6.8, 0.2, 0.18)) : (circle[n], window(t, 7.85, 10.05, 0.2, 0.18))
        ZStack(alignment: .topLeading) {
            Look.ground
            Lines(t: t, lines: [(0, 2.55, "Hold right ⌘"), (2.6, 5.6, "Slide an edge"), (5.65, 7.6, "Tap a button"), (7.65, 11.75, "Draw a shape"), (11.8, 99, "Hold right ⌘")], size: 35).offset(x: 44, y: 52)
            ZStack(alignment: .topLeading) {
                HUDCard(state: .level(PadSlider(.volume), level, fine: false), scale: 0.78, on: window(t, 2.95, 5.75, 0.25, 0.16))
                HUDCard(state: .buttons(1, cancelling: false), scale: 0.92, on: window(t, 6.0, 7.0, 0.2, 0.12))
                HUDCard(state: .done("Play/Pause", "playpause.fill"), scale: 0.92, on: window(t, 6.76, 7.75, 0.2, 0.16))
                HUDCard(state: .drawing, trail: line, scale: 0.86, on: window(t, 7.95, 10.3, 0.2, 0.14))
                HUDCard(state: .matched(PadShape.starters[0]), scale: 0.92, on: window(t, 10.04, 11.5, 0.2, 0.16))
            }.offset(x: 44, y: 124)
            KeyCap(down: hold).offset(x: 44, y: 450 - 44 - 96)
            PadScene(width: 466, on: map, levels: [.left: 0.8, .right: level], lit: tapping ? .button(1) : nil, finger: finger?.0, press: finger?.1 ?? 0, trail: t > 7.9 ? line : [], trailOn: 1 - glide(t, 10.9, 0.35)).offset(x: 800 - 466 - 28, y: (450 - 302) / 2)
        }.frame(width: Self.size.width, height: Self.size.height)
    }
}

/// The pad follows the app in front.
struct Apps: View {
    static let size = CGSize(width: 800, height: 420), step = 2.0, picks = [0, 8, 9, 3]
    static var length: Double { step * Double(picks.count) }
    var t: Double
    var body: some View {
        let i = Int(t / Self.step) % Self.picks.count, u = t - Double(i) * Self.step, x = land(u, 0, 0.4), now = Self.picks[i], was = Self.picks[(i + Self.picks.count - 1) % Self.picks.count]
        ZStack(alignment: .topLeading) {
            Look.graphite
            PadScene(layout: Template.all[was].layout, width: 470, levels: [.right: 0.64]).offset(x: 36, y: 58)
            PadScene(layout: Template.all[now].layout, width: 470, levels: [.right: 0.64]).offset(x: 36, y: 58).opacity(x)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Template.all.indices, id: \.self) { k in
                    let on = k == now ? x : k == was ? 1 - x : 0
                    Text(Template.all[k].name).font(.system(size: 17, weight: .semibold)).foregroundStyle(Look.mint.opacity(on)).background(alignment: .leading) { Text(Template.all[k].name).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white.opacity(0.42 * (1 - on))) }.fixedSize().frame(height: 27)
                }
            }.offset(x: 560, y: 48)
        }.frame(width: Self.size.width, height: Self.size.height).environment(\.colorScheme, .dark)
    }
}

// MARK: - The still pictures

/// The four shapes that work from the start, as large as the page. The mint dot is where the finger starts.
struct Shapes: View {
    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(PadShape.starters) { s in
                VStack(alignment: .leading, spacing: 26) {
                    Big(points: s.samples[0]).frame(width: 128, height: 128)
                    Text(s.action.label).font(.system(size: 17, weight: .semibold)).foregroundStyle(Look.ink)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(.leading, 48).padding(.trailing, 4).frame(width: 800, height: 270).background(Look.ground)
    }
    private struct Big: View {
        var points: [CGPoint]
        var body: some View {
            Canvas { g, size in
                let xs = points.map(\.x), ys = points.map(\.y), x0 = xs.min()!, y0 = ys.min()!, s = (size.height - 20) / (ys.max()! - y0)
                let p = points.map { CGPoint(x: 10 + ($0.x - x0) * s, y: size.height - 10 - ($0.y - y0) * s) }; var path = Path(); path.addLines(p)
                g.stroke(path, with: .color(Look.ink), style: StrokeStyle(lineWidth: 13, lineCap: .round, lineJoin: .round))
                g.fill(Path(ellipseIn: CGRect(x: p[0].x - 4, y: p[0].y - 4, width: 8, height: 8)), with: .color(Look.mint))
            }
        }
    }
}

/// Along the edge the level runs with the finger. Further in, the same movement makes small steps.
struct Fine: View {
    static let length = 6.4
    var t: Double
    var body: some View {
        let quick = glide(t, 0.7, 0.9), inward = glide(t, 1.9, 0.6), slow = glide(t, 2.6, 2.2), fine = inward > 0.5
        let y = 14 + 24 * quick + 22 * slow, x = 123 - 29 * inward, level = 0.12 + 24 * quick / 66 * 1.25 + 22 * slow / 66 * 1.25 * 0.25, seen = min(land(t, 0.35, 0.2), 1 - glide(t, 5.6, 0.25))
        ZStack(alignment: .topLeading) {
            Look.ground
            PadScene(layout: PadLayout(draw: false), width: 640, levels: [.left: 0.8, .right: level], finger: CGPoint(x: x, y: y), press: seen).offset(x: 440 - 640 - 36, y: 36)
            HUDCard(state: .level(PadSlider(.volume), level, fine: fine), scale: 1.08, on: seen).offset(x: 38, y: 344)
        }.frame(width: 440, height: 440, alignment: .topLeading)
    }
}

struct Unsure: View {
    var body: some View {
        let tick = Recognizer.resample(PadShape.starters[1].samples[0]).map { CGPoint(x: 42 + $0.x * 42, y: (14 + $0.y * 40) * 0.55 + 14) }
        ZStack { Look.mint; HUDCard(state: .unsure(PadShape.starters[1], nil), trail: tick, scale: 1.42).frame(width: 224 * 1.42, height: 236 * 1.42, alignment: .topLeading) }.frame(width: 440, height: 440)
    }
}

/// The card people see when the link is shared.
struct Social: View {
    var icon: NSImage
    var body: some View {
        ZStack(alignment: .topLeading) {
            Look.ground
            Image(nsImage: icon).resizable().interpolation(.high).frame(width: 84, height: 84).offset(x: 36, y: 38)
            VStack(alignment: .leading, spacing: 12) {
                Text("Macropad").font(Look.title(46)).tracking(-1)
                Text("Turn your Mac trackpad\ninto a control pad.").font(.system(size: 19, weight: .medium)).lineSpacing(3)
            }.foregroundStyle(Look.ink).offset(x: 44, y: 148)
            PadScene(width: 344, levels: [.left: 0.8, .right: 0.64], finger: CGPoint(x: 123, y: 42)).offset(x: 268, y: 48)
        }.frame(width: 640, height: 320).clipped()
    }
}

/// A page of the real settings window.
@MainActor struct SettingsPicture: View {
    var page: Page
    var body: some View { let s = HUDCard.store, e = Engine(store: s, runner: Runner(), levels: Quiet()), m = AppModel(store: s, engine: e); m.page = page; m.connected = true; return SettingsView(model: m, store: s).background(Color(nsColor: .windowBackgroundColor)) }
}
struct Framed: View {
    var image: NSImage
    var body: some View { Image(nsImage: image).resizable().frame(width: SettingsView.size.width, height: SettingsView.size.height).overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.gray.opacity(0.35), lineWidth: 1)) }
}
final class Quiet: LevelSource { func begin(_ k: SliderKind, _ done: @escaping (LevelResult) -> Void) { done(.ready(0.64)) }; func set(_ k: SliderKind, _ v: Double) {}; func known(_ k: SliderKind) -> Double? { 0.64 }; func warm() {} }
