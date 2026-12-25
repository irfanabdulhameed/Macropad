import AppKit
import SwiftUI

/// Click a part to change it, drag its border to resize it.
struct PadEditor: View {
    @ObservedObject var model: AppModel; @ObservedObject var store: Store
    @Binding var layout: PadLayout
    @State var selected: Zone?
    @State private var hover: Zone?; @State private var sizing: String?
    private let scale = 4.0
    var body: some View {
        let size = model.padSize ?? Pad.practice, fit = scale * Pad.practice.width / size.width, g = PadGeometry(layout, store.config.sizes, size: size)
        VStack(alignment: .leading, spacing: 14) {
            ZStack(alignment: .topLeading) {
                PadPicture(layout: layout, sizes: store.config.sizes, size: size, scale: fit, shapes: store.config.shapes, selected: selected, hover: hover).overlay(LiveDots(dots: model.dots, size: size, scale: fit))
                    .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 14, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.14)))
                ForEach(g.parts.indices, id: \.self) { i in
                    let p = g.parts[i]
                    Button { withAnimation(Motion.state) { selected = p.zone } } label: { Color.clear.contentShape(Rectangle()) }.buttonStyle(.plain)
                        .frame(width: p.rect.width * fit, height: p.rect.height * fit).onHover { hover = $0 ? p.zone : hover == p.zone ? nil : hover }.offset(x: p.rect.minX * fit, y: (size.height - p.rect.maxY) * fit).accessibilityLabel(name(p.zone)).accessibilityAddTraits(selected == p.zone ? .isSelected : [])
                }
                grips(size, fit)
            }.frame(width: size.width * fit, height: size.height * fit).coordinateSpace(name: "pad").frame(maxWidth: .infinity)
            HStack(spacing: 6) {
                if layout.buttons.count < Config.mostButtons { Button("Add a button") { add() }.buttonStyle(SmallButtonStyle()) }
                ForEach(Side.allCases.filter { layout[$0].kind == .none }) { s in Button("Add the \(s.title.lowercased())") { withAnimation(Motion.state) { layout[s] = PadSlider(s == .right ? .volume : s == .left ? .brightness : .scroll); selected = .side(s) } }.buttonStyle(SmallButtonStyle()) }
                Spacer(); Text(sizing ?? "Drag a border to resize it").font(.system(size: 11.5).monospacedDigit()).foregroundStyle(.secondary)
            }
            Card { inspector }
        }.onChange(of: layout.buttons.count) { _, n in if case .button(let i)? = selected, i >= n { selected = n > 0 ? .button(n - 1) : nil } }
    }
    private func name(_ z: Zone) -> String { switch z { case .button(let i): return "Button \(i + 1), \(layout.buttons[i].label)"; case .side(let s): return "\(s.title), \(layout[s].label)"; case .middle: return layout.draw ? "Middle, draw shapes" : "Middle, nothing" } }
    private func add() { withAnimation(Motion.state) { layout.buttons.append(PadAction(.none)); selected = .button(layout.buttons.count - 1) } }

    // MARK: Borders
    @ViewBuilder private func grips(_ size: CGSize, _ f: Double) -> some View {
        let s = store.config.sizes, h = size.height * f, w = size.width * f, top = layout.buttons.isEmpty ? 0 : s.top * f, bottom = layout.bottom.kind == .none ? 0 : s.bottom * f
        if layout.left.kind != .none { Grip(vertical: true).frame(width: 12, height: h - top).offset(x: s.side * f - 6, y: top).gesture(drag { resize(\.side, $0.x / f, PadSizes.sideRange, "Sides") }) }
        if layout.right.kind != .none { Grip(vertical: true).frame(width: 12, height: h - top).offset(x: w - s.side * f - 6, y: top).gesture(drag { resize(\.side, (w - $0.x) / f, PadSizes.sideRange, "Sides") }) }
        if top > 0 { Grip(vertical: false).frame(width: w, height: 12).offset(y: top - 6).gesture(drag { resize(\.top, $0.y / f, PadSizes.topRange, "Top row") }) }
        if bottom > 0 { Grip(vertical: false).frame(width: w - s.side * 2 * f, height: 12).offset(x: s.side * f, y: h - bottom - 6).gesture(drag { resize(\.bottom, (h - $0.y) / f, PadSizes.bottomRange, "Bottom") }) }
    }
    private func drag(_ move: @escaping (CGPoint) -> Void) -> some Gesture { DragGesture(minimumDistance: 1, coordinateSpace: .named("pad")).onChanged { move($0.location) }.onEnded { _ in sizing = nil } }
    private func resize(_ k: WritableKeyPath<PadSizes, Double>, _ v: Double, _ r: ClosedRange<Double>, _ name: String) { let n = min(r.upperBound, max(r.lowerBound, v.rounded())); store.config.sizes[keyPath: k] = n; sizing = "\(name): \(Int(n)) mm" }

    // MARK: What the chosen part does
    @ViewBuilder private var inspector: some View {
        switch selected {
        case .button(let i) where i < layout.buttons.count:
            HStack { Text("Button \(i + 1) of \(layout.buttons.count)").font(.system(size: 13, weight: .semibold)); Spacer()
                Button { move(i, -1) } label: { Image(systemName: "chevron.left") }.buttonStyle(SmallButtonStyle()).disabled(i == 0).help("Move left").accessibilityLabel("Move left")
                Button { move(i, 1) } label: { Image(systemName: "chevron.right") }.buttonStyle(SmallButtonStyle()).disabled(i == layout.buttons.count - 1).help("Move right").accessibilityLabel("Move right")
                Button("Remove") { withAnimation(Motion.state) { _ = layout.buttons.remove(at: i) } }.buttonStyle(SmallButtonStyle()) }
            ActionEditor(action: Binding(get: { i < layout.buttons.count ? layout.buttons[i] : PadAction(.none) }, set: { if i < layout.buttons.count { layout.buttons[i] = $0 } }), model: model).id(i)
        case .side(let s):
            HStack { Text(s.title).font(.system(size: 13, weight: .semibold)); Spacer(); Picker("Slider", selection: Binding(get: { layout[s].kind }, set: { k in withAnimation(Motion.state) { layout[s] = PadSlider(k) } })) { ForEach(SliderKind.allCases) { Text($0.title).tag($0) } }.labelsHidden().frame(width: 200) }
            if layout[s].kind == .custom {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    GridRow { Text(s == .bottom ? "To the right" : "Up").foregroundStyle(.secondary); KeyRecorder(combo: Binding(get: { layout[s].up }, set: { layout[s].up = $0 })) }
                    GridRow { Text(s == .bottom ? "To the left" : "Down").foregroundStyle(.secondary); KeyRecorder(combo: Binding(get: { layout[s].down }, set: { layout[s].down = $0 })) }
                    GridRow { Text("Name").foregroundStyle(.secondary); TextField("Name", text: Binding(get: { layout[s].name }, set: { layout[s].name = $0 }), prompt: Text("Shortcuts")).textFieldStyle(.roundedBorder).frame(width: 180) }
                }.font(.system(size: 12))
            }
            if layout[s].kind == .brightness { Note(text: "Changes the display your pointer is on.") }
            if layout[s].kind.isLevel { Note(symbol: "arrow.left.and.right", text: "Slide along the edge. Move your finger inwards while sliding for finer steps.") }
            if s == .right, layout[s].kind != .volume { Note(text: "Every ready-made app layout keeps volume here, so your hand always finds it.") }
            if layout[s].kind.needsPermission { PermissionLine(model: model) }
        case .middle:
            SwitchRow("Draw shapes here", $layout.draw).font(.system(size: 13, weight: .semibold))
            HStack { Text("A still tap in the middle stays a normal click.").font(.system(size: 12)).foregroundStyle(.secondary); Spacer(); Button("Edit shapes") { model.page = .shapes }.buttonStyle(SmallButtonStyle()) }
        default: Text("Click a part of the pad to change what it does.").font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }
    private func move(_ i: Int, _ d: Int) { guard layout.buttons.indices.contains(i + d) else { return }; withAnimation(Motion.state) { layout.buttons.swapAt(i, i + d); selected = .button(i + d) } }
}
/// A border that can be dragged. Its line shows on hover.
private struct Grip: View {
    var vertical: Bool
    @State private var hover = false
    var body: some View {
        ZStack { Color.clear.contentShape(Rectangle()); Capsule().fill(Color.accentColor).frame(width: vertical ? 3 : nil, height: vertical ? nil : 3).padding(vertical ? .vertical : .horizontal, 10).opacity(hover ? 1 : 0) }
            .pointerStyle(vertical ? .columnResize : .rowResize).onHover { h in withAnimation(Motion.state) { hover = h } }.accessibilityHidden(true)
    }
}
struct SizeSteppers: View {
    @ObservedObject var store: Store
    var body: some View {
        HStack(spacing: 18) { one("Sides", \.side, PadSizes.sideRange); one("Top row", \.top, PadSizes.topRange); one("Bottom", \.bottom, PadSizes.bottomRange); Spacer(); Button("Reset sizes") { withAnimation(Motion.state) { store.config.sizes = PadSizes() } }.buttonStyle(SmallButtonStyle()).disabled(store.config.sizes == PadSizes()) }.font(.system(size: 12))
    }
    private func one(_ t: String, _ k: WritableKeyPath<PadSizes, Double>, _ r: ClosedRange<Double>) -> some View { Stepper(value: Binding(get: { store.config.sizes[keyPath: k] }, set: { store.config.sizes[keyPath: k] = $0 }), in: r, step: 1) { Text("\(t) \(Int(store.config.sizes[keyPath: k])) mm").monospacedDigit() } }
}
