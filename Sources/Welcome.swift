import SwiftUI

/// Five steps, under a minute. Each one moves on by itself when it has really worked.
struct WelcomeView: View {
    @ObservedObject var model: AppModel; @ObservedObject var store: Store
    var close: () -> Void
    @State var step = 0; @State var done = false; @State private var since: Date?; @State private var seen: HoldKey?; @State private var typed: UInt32 = 0
    /// The tests replace it, so nobody has to press anything.
    var look: () -> KeyWatcher.Look = KeyWatcher.look
    private let poll = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()
    static let size = NSSize(width: 600, height: 560)
    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) { Text(title).font(.system(size: 22, weight: .semibold)).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader); Text(text).font(.system(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }.padding(.top, 34).padding(.horizontal, 60).frame(height: 118, alignment: .top)
            Group {
                switch step {
                case 0: VStack(spacing: 14) { KeyPicture(key: seen ?? store.config.key, down: seen != nil); Picker("Key", selection: $store.config.key) { ForEach(HoldKey.allCases) { k in Text(k.word.isEmpty ? k.title : "\(k.title)  \(k.word)").tag(k) } }.labelsHidden().frame(width: 180); Note(text: store.config.key.note ?? "Easy to hold while the other hand slides.") }.padding(.top, 10)
                case 4: VStack(alignment: .leading, spacing: 14) { tick("Slide the edges for volume and brightness"); tick("Tap the top for music"); tick("Draw a shape for Mission Control and more"); tick("Double-tap \(store.config.key.title) to keep the pad on") }.padding(.top, 24)
                default: PracticePad(model: model, store: store, scale: 3.6, glow: step == 1 ? .side(.right) : step == 3 ? .middle : nil).padding(.top, 6)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            HStack(spacing: 7) { Image(systemName: done ? "checkmark.circle.fill" : "circle.dotted").foregroundStyle(done ? Color.green : Color.secondary); Text(done ? cheer : waiting).foregroundStyle(done ? Color.primary : Color.secondary) }.font(.system(size: 13, weight: .medium)).opacity(step == 4 ? 0 : 1).padding(.bottom, 16).accessibilityElement(children: .combine)
            HStack {
                HStack(spacing: 6) { ForEach(0..<5, id: \.self) { i in Capsule().fill(i == step ? Color.accentColor : Color.primary.opacity(0.18)).frame(width: i == step ? 18 : 7, height: 7) } }.accessibilityElement().accessibilityLabel("Step \(step + 1) of 5")
                Spacer()
                if step > 0 && step < 4 { Button("Back") { go(step - 1) } }
                if step == 4 { Button("Open settings") { finish(); model.openSettings() }; Button("Start using \(appName)") { finish() }.keyboardShortcut(.defaultAction) } else { Button(done || step == 0 ? "Next" : "Skip") { go(step + 1) }.keyboardShortcut(.defaultAction) }
            }.padding(.horizontal, 24).padding(.vertical, 16).background(Color.primary.opacity(0.035))
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background { if step == 0 { Color.clear.onReceive(poll) { _ in watchKey() } } }
        .background { WhenSomethingHappens(latest: model.latest) { react() } }
    }
    private var key: String { store.config.key.title }
    private var hand: String { model.connected ? "Hold \(key) and " : "" }
    private var title: String { [ "Pick your key", "Slide the right edge", "See the whole pad", "Draw a circle", "You're ready"][step] }
    private var text: String {
        switch step {
        case 0: return "While you hold it, your trackpad becomes a set of controls. Hold the key you'd like to use, or choose it below."
        case 1: return model.connected ? "Hold \(key), then slide a finger up and down the right edge of your trackpad." : "No trackpad is connected, so use the mouse. Press on the right edge and drag up and down."
        case 2: return "Forgot what is where? Hold \(key) without touching anything. A map appears after a moment."
        case 3: return model.connected ? "Hold \(key) and draw a circle in the middle, in one line. Mission Control opens." : "Press in the middle and draw a circle in one line. Mission Control opens."
        default: return "macOS wasn't asked for a single permission. If you ever add a button that presses a shortcut, \(appName) will explain that step then."
        }
    }
    private var waiting: String { ["Hold a key to pick it", "Waiting for a slide", "Hold \(key) and wait", "Waiting for a circle", ""][step] }
    private var cheer: String { ["\(key) it is", "That's your volume", "That's the map", "That's a circle", ""][step] }
    private func tick(_ s: String) -> some View { HStack(spacing: 10) { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.accentColor); Text(s).font(.system(size: 14)) } }
    private func watchKey() {
        // Only while this window is being used. Behind another app, a held ⌘ is meant for that app.
        let l = look(), k = model.firstRunInFront() ? HoldKey.from(l.flags) : nil
        if k != seen { seen = k; since = k == nil ? nil : Steady.now; typed = l.keys }
        // Another key along with it is typing or a shortcut, not a choice.
        if l.keys != typed { since = nil }
        if let k, let s = since, Steady.now.timeIntervalSince(s) > 0.5, !(done && store.config.key == k) { withAnimation(Motion.state) { store.config.key = k; done = true } }
    }
    private func react() {
        guard let o = model.outcome?.what, !done else { return }
        let ok: Bool; switch (step, o) { case (1, .slid(.volume, _)), (2, .mapShown): ok = true; case (3, .drew(let s)): ok = s.name == "Circle" || store.config.shapes.first?.id == s.id; default: ok = false }
        if ok { withAnimation(Motion.state) { done = true } }
    }
    /// A button that is fading out still takes clicks, so a quick double click may ask for a step that doesn't exist.
    private func go(_ n: Int) { withAnimation(Motion.reduced ? Motion.state : Motion.page) { step = min(4, max(0, n)); done = false } }
    private func finish() { store.config.welcomed = true; close() }
}

/// Tells the steps about it without drawing the window again.
private struct WhenSomethingHappens: View {
    @ObservedObject var latest: Moment<(n: Int, what: Outcome)?>
    var act: () -> Void
    var body: some View { Color.clear.onChange(of: latest.now?.n) { _, _ in act() } }
}
