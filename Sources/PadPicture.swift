import SwiftUI

/// A small drawing of a taught shape. The dot marks where it starts.
struct ShapeThumb: View {
    var points: [CGPoint], width: CGFloat = 2, start = true
    var body: some View {
        Canvas { g, size in
            guard points.count > 1 else { return }
            let xs = points.map(\.x), ys = points.map(\.y), w = xs.max()! - xs.min()!, h = ys.max()! - ys.min()!, pad = width * 1.6
            let s = min((size.width - pad * 2) / max(w, 0.001), (size.height - pad * 2) / max(h, 0.001))
            let map = { (p: CGPoint) in CGPoint(x: size.width / 2 + (p.x - (xs.min()! + w / 2)) * s, y: size.height / 2 - (p.y - (ys.min()! + h / 2)) * s) }
            var path = Path(); path.addLines(points.map(map))
            g.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            if start { let p = map(points[0]), r = width * 1.35; g.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .foreground) }
        }.accessibilityHidden(true)
    }
}

/// The trackpad seen from above, in true proportions. The map, the editor, practice and the app list all use this one drawing.
struct PadPicture: View {
    var layout: PadLayout
    var sizes: PadSizes
    var size = Pad.practice
    var scale: Double
    var levels: [Side: Double] = [:], shapes: [PadShape] = [], lit: Zone?, selected: Zone?, hover: Zone?, fingers: [CGPoint] = [], trail: [CGPoint] = [], tiny = false
    var body: some View {
        let g = PadGeometry(layout, sizes, size: size)
        ZStack(alignment: .topLeading) {
            ForEach(g.parts.indices, id: \.self) { i in
                let p = g.parts[i], r = p.rect
                part(p.zone, CGSize(width: r.width * scale, height: r.height * scale))
                    .frame(width: r.width * scale, height: r.height * scale)
                    .offset(x: r.minX * scale, y: (size.height - r.maxY) * scale)
            }
            if trail.count > 1 { Path { $0.addLines(trail.map(place)) }.stroke(Color.accentColor, style: StrokeStyle(lineWidth: tiny ? 1.5 : 4, lineCap: .round, lineJoin: .round)).allowsHitTesting(false) }
            ForEach(fingers.indices, id: \.self) { i in FingerDot(at: place(fingers[i]), scale: scale) }
        }
        .frame(width: size.width * scale, height: size.height * scale, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
    private var corner: CGFloat { tiny ? 5 : 14 }
    private func place(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * scale, y: (size.height - p.y) * scale) }

    @ViewBuilder private func part(_ z: Zone, _ s: CGSize) -> some View {
        let on = lit == z, gap = tiny ? 0.75 : 1.5, shape = RoundedRectangle(cornerRadius: tiny ? 2 : 6, style: .continuous)
        ZStack {
            shape.fill(on ? Color.accentColor : Color.primary.opacity(z == .middle ? 0.035 : hover == z ? 0.14 : 0.08))
            if case .side(let side) = z, let v = levels[side], !on {
                GeometryReader { r in
                    let horizontal = side == .bottom
                    shape.fill(Color.accentColor.opacity(0.28)).mask(alignment: horizontal ? .leading : .bottom) { Rectangle().frame(width: horizontal ? r.size.width * v : nil, height: horizontal ? nil : r.size.height * v) }
                }
            }
            if !tiny { label(z, s).foregroundStyle(on ? Color.white : Color.primary).padding(2) }
            if selected == z { shape.strokeBorder(Color.accentColor, lineWidth: 2) }
        }.padding(gap)
    }
    @ViewBuilder private func label(_ z: Zone, _ s: CGSize) -> some View {
        switch z {
        case .button(let i):
            let a = layout.buttons[i]
            VStack(spacing: 3) {
                Image(systemName: a.icon).font(.system(size: 14, weight: .medium)).frame(height: 17)
                Text(a.label).font(.system(size: s.width < 56 ? 9 : 10, weight: .medium)).lineLimit(s.width < 56 ? 2 : 1).minimumScaleFactor(0.75).multilineTextAlignment(.center)
            }.padding(.horizontal, 2)
        case .side(let side):
            let k = layout[side]
            if side == .bottom { HStack(spacing: 5) { Image(systemName: k.kind.symbol).font(.system(size: 12, weight: .medium)); Text(k.label).font(.system(size: 10.5, weight: .medium)).lineLimit(1) } }
            else {
                VStack(spacing: 6) {
                    Spacer(minLength: 0)
                    Text(k.label).font(.system(size: 10.5, weight: .medium)).lineLimit(1).fixedSize().rotationEffect(.degrees(-90)).frame(width: 14, height: min(120, s.height - 40))
                    Image(systemName: k.kind.symbol).font(.system(size: 12, weight: .medium)).frame(height: 16).padding(.bottom, 6)
                }
            }
        case .middle:
            let show = shapes.filter(\.enabled).prefix(6)
            if !layout.draw { EmptyView() }
            else if show.isEmpty { VStack(spacing: 5) { Image(systemName: "scribble.variable").font(.system(size: 18)); Text("Draw a shape").font(.system(size: 11)) }.foregroundStyle(.secondary) }
            else {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: show.count == 1 ? 1 : show.count <= 4 ? 2 : 3)
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(Array(show)) { s in VStack(spacing: 4) { ShapeThumb(points: s.samples.first ?? [], width: 1.8).frame(width: 22, height: 20); Text(s.action.label).font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(Color.primary.opacity(0.75)) } }
                }.padding(.horizontal, 10)
            }
        }
    }
}

struct FingerDot: View {
    var at: CGPoint, scale: Double
    var body: some View { Circle().fill(Color.accentColor.opacity(0.35)).overlay(Circle().strokeBorder(Color.accentColor, lineWidth: 2)).frame(width: 9 * scale, height: 9 * scale).offset(x: at.x - 4.5 * scale, y: at.y - 4.5 * scale).allowsHitTesting(false) }
}
/// Fingers on the real trackpad, over a picture of it. They move all the time, and nothing under them has to be drawn again for it.
struct LiveDots: View {
    @ObservedObject var dots: Moment<[CGPoint]>
    var size: CGSize, scale: Double
    var body: some View {
        ZStack(alignment: .topLeading) { ForEach(dots.now.indices, id: \.self) { i in FingerDot(at: CGPoint(x: dots.now[i].x * scale, y: (size.height - dots.now[i].y) * scale), scale: scale) } }
            .frame(width: size.width * scale, height: size.height * scale, alignment: .topLeading).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).allowsHitTesting(false)
    }
}

/// The bottom row of a Mac keyboard with a trackpad under it, so "right ⌘" is a place and not a word.
struct KeyPicture: View {
    var key: HoldKey, down = false
    private struct Cap { var key: HoldKey?; var text: String; var width: CGFloat }
    var body: some View {
        VStack(spacing: 4) {
            row([Cap(key: .leftShift, text: "shift", width: 62), Cap(key: nil, text: "", width: 214), Cap(key: .rightShift, text: "shift", width: 62)])
            row([Cap(key: .fn, text: "fn", width: 26), Cap(key: .leftControl, text: "⌃", width: 26), Cap(key: .leftOption, text: "⌥", width: 26), Cap(key: .leftCommand, text: "⌘", width: 34), Cap(key: nil, text: "", width: 126), Cap(key: .rightCommand, text: "⌘", width: 34), Cap(key: .rightOption, text: "⌥", width: 26), Cap(key: nil, text: "", width: 16)])
            RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.22)).frame(width: 150, height: 62).padding(.top, 8)
                .overlay(alignment: .trailing) { RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.accentColor.opacity(0.45)).frame(width: 14, height: 48).padding(.trailing, 5).padding(.top, 8) }
        }.accessibilityElement().accessibilityLabel("Keyboard with the \(key.title) key marked, above the trackpad")
    }
    private func row(_ caps: [Cap]) -> some View {
        HStack(spacing: 3) { ForEach(caps.indices, id: \.self) { i in
            let c = caps[i], on = c.key == key && c.key != nil
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(on ? Color.accentColor.opacity(down ? 1 : 0.85) : Color.primary.opacity(c.text.isEmpty ? 0.04 : 0.09)).frame(width: c.width, height: 24)
                .overlay(Text(c.text).font(.system(size: 10, weight: on ? .semibold : .regular)).foregroundStyle(on ? Color.white : Color.secondary))
                .scaleEffect(on && down ? 0.94 : 1).animation(Motion.reduced ? nil : Motion.state, value: down)
        } }
    }
}
