import AppKit
import Combine
import SwiftUI

/// One glass element that changes shape for every state.
struct HUDView: View {
    @ObservedObject var hud: HUDModel; @ObservedObject var store: Store
    var top = false
    var act: (Tap) -> Void = { _ in }, hovering: (Bool) -> Void = { _ in }, measured: (CGSize) -> Void = { _ in }
    enum Tap { case teach(PadShape), newShape, permission }
    /// The window opens empty, then the card arrives in it. Otherwise the card would simply be there, without its entrance.
    @State private var ready = Kit.flat
    private var k: CGFloat { store.config.size.scale }
    var body: some View {
        VStack(spacing: 0) {
            if !top { Spacer(minLength: 0) }
            if hud.state != .hidden, ready {
                ZStack { content.transition(.opacity) }
                    .surface(radius)
                    .background(GeometryReader { g in Color.clear.onAppear { measured(g.size) }.onChange(of: g.size) { _, s in measured(s) } })
                    .onHover(perform: hovering)
                    // With Reduce Motion the card is replaced in a fade instead of changing size.
                    .id(Motion.reduced ? hud.state.kind : 0)
                    .transition(Motion.reduced ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: top ? -6 : 6)), removal: .opacity))
            }
            if top { Spacer(minLength: 0) }
        }.padding(HUDController.margin).frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { withAnimation(Motion.enter) { ready = true } }
    }
    private var radius: CGFloat { switch hud.state { case .map: return 22 * k; case .drawing, .unsure: return 20 * k; default: return 18 * k } }

    @ViewBuilder private var content: some View {
        switch hud.state {
        case .hidden: EmptyView()
        case .map:
            VStack(spacing: 8 * k) {
                PadPicture(layout: hud.layout, sizes: hud.sizes, size: hud.pad, scale: 372 / hud.pad.width, levels: hud.levels, shapes: store.config.shapes).frame(width: 372, height: 372 * hud.pad.height / hud.pad.width).scaleEffect(k).frame(width: 372 * k, height: 372 * k * hud.pad.height / hud.pad.width)
            }.padding(10 * k)
        case .level(let s, let v, let fine):
            HStack(spacing: 12 * k) {
                Image(systemName: s.kind == .volume && v == 0 ? "speaker.slash.fill" : s.kind.symbol).font(.system(size: 15 * k, weight: .medium)).frame(width: 22 * k)
                GeometryReader { g in
                    ZStack(alignment: .leading) { Capsule().fill(Color.primary.opacity(0.14)); Capsule().fill(Color.primary.opacity(0.9)).frame(width: (v ?? 0) == 0 ? 0 : max(fine ? 4 : 8, g.size.width * (v ?? 0))) }.frame(height: (fine ? 4 : 8) * k).frame(maxHeight: .infinity)
                }.frame(width: 168 * k, height: 22 * k)
                Text(v.map { fine ? String(format: "%.1f", $0 * 100) : "\(Int(($0 * 100).rounded()))" } ?? "…").font(.system(size: 15 * k, weight: .semibold).monospacedDigit()).frame(width: 44 * k, alignment: .trailing)
            }.padding(.horizontal, 18 * k).frame(height: 50 * k).transaction { if hud.state.kind == 2 { $0.animation = nil } }
        case .steps(let s, let up, let count, _):
            HStack(spacing: 12 * k) {
                Image(systemName: s.kind.symbol).font(.system(size: 15 * k, weight: .medium)).frame(width: 22 * k)
                Text(s.label).font(.system(size: 14 * k, weight: .semibold)).lineLimit(1)
                HStack(spacing: 4 * k) { Image(systemName: "chevron.left").opacity(up == false ? 1 : 0.25); Text("\(count)").font(.system(size: 14 * k, weight: .semibold).monospacedDigit()).frame(minWidth: 20 * k).opacity(count == 0 ? 0.35 : 1); Image(systemName: "chevron.right").opacity(up == true ? 1 : 0.25) }.font(.system(size: 12 * k, weight: .bold))
            }.padding(.horizontal, 18 * k).frame(height: 50 * k)
        case .buttons(let chosen, let cancelling):
            VStack(spacing: 6 * k) {
                HStack(spacing: 4 * k) { ForEach(hud.layout.buttons.indices, id: \.self) { i in
                    let a = hud.layout.buttons[i], on = i == chosen && !cancelling
                    VStack(spacing: 4 * k) { Image(systemName: a.icon).font(.system(size: 17 * k, weight: .medium)).frame(height: 20 * k); Text(a.label).font(.system(size: 10.5 * k, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8) }
                        .frame(width: 74 * k, height: 54 * k).foregroundStyle(on ? Color.white : Color.primary).background(on ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 12 * k, style: .continuous))
                } }.opacity(cancelling ? 0.35 : 1)
                if cancelling { Text("Lift to cancel").font(.system(size: 12 * k, weight: .semibold)).padding(.bottom, 4 * k) }
            }.padding(7 * k)
        case .done(let name, let symbol): line(symbol, name)
        case .drawing: pad()
        case .matched(let s):
            HStack(spacing: 12 * k) { ShapeThumb(points: s.samples.first ?? [], width: 2.4 * k).frame(width: 26 * k, height: 24 * k).foregroundStyle(Color.accentColor); Text(s.action.label).font(.system(size: 14 * k, weight: .semibold)).lineLimit(1) }.padding(.horizontal, 18 * k).frame(height: 50 * k)
        case .unsure(let near, let second):
            VStack(spacing: 10 * k) {
                pad(ghost: near?.samples.first ?? [])
                Text(near == nil ? "No shapes are taught yet" : second != nil ? "Not sure. It could be two shapes" : "Not sure what that was").font(.system(size: 13 * k, weight: .semibold))
                HStack(spacing: 6) {
                    ForEach([near, second].compactMap { $0 }) { s in Button("This is \(Words.a(s.name))") { act(.teach(s)) }.buttonStyle(SmallButtonStyle(prominent: s == near && second == nil)) }
                    Button("New shape…") { act(.newShape) }.buttonStyle(SmallButtonStyle())
                }
            }.padding(12 * k)
        case .permission(let name):
            HStack(spacing: 12 * k) {
                Image(systemName: "lock.open").font(.system(size: 16 * k, weight: .medium)).frame(width: 22 * k)
                VStack(alignment: .leading, spacing: 1) { Text(name).font(.system(size: 13.5 * k, weight: .semibold)); Text("Needs one more step").font(.system(size: 11.5 * k)).foregroundStyle(.secondary) }
                Button("Show me") { act(.permission) }.buttonStyle(SmallButtonStyle(prominent: true)).padding(.leading, 6)
            }.padding(.horizontal, 16 * k).frame(height: 56 * k)
        case .unavailable(let name, let symbol, let why):
            HStack(spacing: 12 * k) {
                Image(systemName: symbol).font(.system(size: 15 * k, weight: .medium)).frame(width: 22 * k).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) { Text(name).font(.system(size: 13.5 * k, weight: .semibold)); Text(why).font(.system(size: 11.5 * k)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 270 * k, alignment: .leading) }
            }.padding(.horizontal, 16 * k).padding(.vertical, 10 * k)
        case .locked: line("lock.fill", "Tap \(hud.key.title) to finish")
        }
    }
    private func line(_ symbol: String, _ name: String) -> some View { HStack(spacing: 10 * k) { Image(systemName: symbol).font(.system(size: 15 * k, weight: .medium)); Text(name).font(.system(size: 14 * k, weight: .semibold)).lineLimit(1) }.padding(.horizontal, 18 * k).frame(height: 46 * k) }
    /// The whole pad, small, with the line being drawn.
    private func pad(ghost: [CGPoint] = []) -> some View {
        let w = 200 * k, h = w * hud.pad.height / hud.pad.width, s = w / hud.pad.width
        let place = { (p: CGPoint) in CGPoint(x: p.x * s, y: h - p.y * s) }
        return ZStack {
            RoundedRectangle(cornerRadius: 10 * k, style: .continuous).fill(Color.primary.opacity(0.05))
            Path { $0.addLines(Recognizer.fit(ghost, over: hud.trail).map(place)) }.stroke(Color.primary.opacity(0.16), style: StrokeStyle(lineWidth: 10 * k, lineCap: .round, lineJoin: .round))
            Path { $0.addLines(hud.trail.map(place)) }.stroke(Color.accentColor, style: StrokeStyle(lineWidth: 4 * k, lineCap: .round, lineJoin: .round))
        }.frame(width: w, height: h).clipShape(RoundedRectangle(cornerRadius: 10 * k, style: .continuous)).padding(hud.state == .drawing ? 8 * k : 0)
    }
}

enum Words { /// "a Tick", "an Arrow".
    static func a(_ s: String) -> String { ("AEIOUaeiou".contains(s.first ?? "x") ? "an " : "a ") + s } }

/// Puts the indicator on the display the pointer is on. It never takes focus, and lets clicks through unless it is showing a button.
final class HUDController {
    static let margin: CGFloat = 24
    private let engine: Engine, act: (HUDView.Tap) -> Void
    private var panel: NSPanel?, bag = Set<AnyCancellable>(), card = CGSize(width: 300, height: 50), top = false, anchor = NSPoint.zero, closing: DispatchWorkItem?, fitting: DispatchWorkItem?, fitted = false
    var window: NSPanel? { panel }
    init(_ e: Engine, act: @escaping (HUDView.Tap) -> Void) {
        engine = e; self.act = act
        // One turn later, so the new card is already in the view when the window reacts to it.
        // Only a new kind of card concerns the window. A level that moves is the card's own business.
        e.hud.$state.removeDuplicates { $0.kind == $1.kind }.receive(on: DispatchQueue.main).sink { [weak self] s in self?.update(s) }.store(in: &bag)
    }
    private func update(_ s: HUDState) {
        let problem: Bool; switch s { case .permission, .unavailable: problem = true; default: problem = false }
        guard s != .hidden, engine.store.config.place != .off || problem else {
            // Once is enough. Starting the wait again at every level would keep the window up for as long as the finger moves.
            guard let panel else { return }; panel.ignoresMouseEvents = true; guard closing == nil else { return }
            let w = DispatchWorkItem { [weak self] in panel.orderOut(nil); WindowHost.empty(panel, pressed: false); self?.panel = nil; self?.closing = nil }; closing = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.2 * Motion.pace, execute: w); return
        }
        closing?.cancel(); closing = nil
        if panel == nil { open() }
        fitting?.cancel(); fitting = nil; if fitted || panel?.frame.isEmpty != false { place(fit: false) }
        panel?.orderFrontRegardless()
        // With buttons, the window shrinks to the card once the card has settled, so nothing around it is blocked.
        if s.hasButtons { let w = DispatchWorkItem { [weak self] in self?.place(fit: true) }; fitting = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.2 * Motion.pace, execute: w) }
    }
    private func open() {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar; p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.isReleasedWhenClosed = false
        #if STRESS
        p.alphaValue = 0; defer { anchor = NSPoint(x: -9000, y: -9000) }      // never on the screen of the person using this Mac
        #endif
        p.hidesOnDeactivate = false; p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // The place is chosen once per use, so the indicator doesn't wander.
        let m = NSEvent.mouseLocation, scr = NSScreen.screens.first { NSMouseInRect(m, $0.frame, false) } ?? NSScreen.main, v = scr?.visibleFrame ?? .zero, k = engine.store.config.size.scale, half = 200 * k
        if engine.store.config.place == .pointer { top = m.y + 300 * k > v.maxY; anchor = NSPoint(x: min(v.maxX - half, max(v.minX + half, m.x)), y: top ? m.y - 24 : m.y + 24) }
        else { top = false; anchor = NSPoint(x: v.midX, y: v.minY + 24) }
        let host = NSHostingView(rootView: AnyView(HUDView(hud: engine.hud, store: engine.store, top: top, act: act, hovering: { [weak self] in if $0 { self?.engine.keepShowing() } else { self?.engine.dismissSoon() } }, measured: { [weak self] s in self?.card = s; if self?.fitted == true { self?.place(fit: true) } })))
        host.sizingOptions = []; p.contentView = host; panel = p; fitted = false
    }
    private func place(fit: Bool) {
        guard let panel else { return }; fitted = fit
        let m = Self.margin, k = engine.store.config.size.scale, n = max(3, CGFloat(engine.hud.layout.buttons.count))
        // While it only shows something, the window is roomy and ignores the mouse.
        let size = fit ? CGSize(width: card.width + m * 2, height: card.height + m * 2) : CGSize(width: max(460, n * 82) * k + m * 2, height: 320 * k + m * 2)
        panel.setFrame(NSRect(x: anchor.x - size.width / 2, y: top ? anchor.y - size.height + m : anchor.y - m, width: size.width, height: size.height), display: true)
        panel.ignoresMouseEvents = !fit
    }
}
