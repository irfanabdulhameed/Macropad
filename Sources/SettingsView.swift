import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var model: AppModel; @ObservedObject var store: Store
    static let size = NSSize(width: 800, height: 660)
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Page.allCases) { p in
                    if p == .check { Divider().padding(.vertical, 6).padding(.horizontal, 8) }
                    Button { withAnimation(Motion.reduced ? nil : Motion.state) { model.page = p } } label: { HStack(spacing: 8) { Image(systemName: p.symbol).frame(width: 18).foregroundStyle(model.page == p ? Color.white : Color.accentColor); Text(p.title); Spacer(minLength: 0) }.font(.system(size: 13)).foregroundStyle(model.page == p ? Color.white : Color.primary).padding(.horizontal, 8).frame(height: 30).background(model.page == p ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous)) }
                        .buttonStyle(RowButtonStyle(radius: 7)).accessibilityAddTraits(model.page == p ? .isSelected : [])
                }
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 6) { Circle().fill(!store.config.on ? Color.secondary : model.connected ? Color.green : Color.secondary).frame(width: 7, height: 7); Text(!store.config.on ? "Paused" : model.connected ? "Trackpad connected" : "No trackpad connected").font(.system(size: 11.5)).foregroundStyle(.secondary) }.padding(8)
            }.padding(10).frame(width: 176).frame(maxHeight: .infinity).background(Color.primary.opacity(0.035))
            Divider()
            VStack(spacing: 0) {
                if let p = store.problem { HStack { Note(symbol: "exclamationmark.triangle.fill", text: p, warning: true); Spacer() }.padding(.horizontal, 24).padding(.vertical, 10).background(Color.orange.opacity(0.1)) }
                ScrollView { page.padding(24).frame(maxWidth: .infinity, alignment: .topLeading) }.id(model.page).transition(.opacity)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .sheet(isPresented: $model.asking) { PermissionSteps(model: model) }
    }
    @ViewBuilder private var page: some View {
        switch model.page {
        case .practice: PracticePage(model: model, store: store)
        case .pad: VStack(alignment: .leading, spacing: 16) { PageHead(title: "Pad", text: "What each part does everywhere. An app can have its own layout under Apps."); PadEditor(model: model, store: store, layout: $store.config.layout, selected: .side(.right)); SizeSteppers(store: store) }
        case .shapes: ShapesPage(model: model, store: store)
        case .apps: AppsPage(model: model, store: store)
        case .feel: FeelPage(model: model, store: store)
        case .general: GeneralPage(model: model, store: store)
        case .check: CheckPage(model: model, store: store, run: CheckRun(model: model))
        }
    }
}

// MARK: - Shapes

struct ShapesPage: View {
    @ObservedObject var model: AppModel; @ObservedObject var store: Store
    @State var open: UUID?; @State var teaching = false; @State var tried: [CGPoint] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) { PageHead(title: "Shapes", text: "Draw one in the middle of the pad to run something. One line, without lifting."); Spacer(); if !teaching { Button("New shape") { withAnimation(Motion.state) { teaching = true } }.buttonStyle(SmallButtonStyle(prominent: true)) } }
            if teaching { Teach(model: model, store: store, samples: model.newStroke.map { [Recognizer.resample($0)] } ?? []) { withAnimation(Motion.state) { teaching = false; model.newStroke = nil } } }
            else if store.config.shapes.isEmpty { Card { EmptyNote(symbol: "scribble.variable", title: "No shapes yet", text: "Teach one of your own, or bring back the four that came with \(appName).") { Button("Bring back the four") { withAnimation(Motion.state) { store.config.shapes = PadShape.starters } }.buttonStyle(SmallButtonStyle()) } } }
            else {
                VStack(spacing: 6) { ForEach(store.config.shapes) { s in row(s) } }
                Card {
                    HStack { Text("How exact a drawing must be").font(.system(size: 13, weight: .semibold)); Spacer(); Text("Relaxed").foregroundStyle(.secondary); Slider(value: $store.config.strictness, in: 0...1).frame(width: 180).accessibilityLabel("How exact a drawing must be"); Text("Exact").foregroundStyle(.secondary) }.font(.system(size: 12))
                }
                Card {
                    Text("Try them here").font(.system(size: 13, weight: .semibold)); Text("Nothing runs. You only see how close you were.").font(.system(size: 12)).foregroundStyle(.secondary)
                    HStack(alignment: .top, spacing: 18) { DrawPad(model: model, ghost: verdict?.nearest?.samples.first ?? [], hint: "Draw any of your shapes with the mouse", done: { tried = $0 }, points: tried); results }
                }
            }
        }.onAppear { if model.newStroke != nil { teaching = true } }.onChange(of: model.newStroke) { _, n in if n != nil { teaching = true } }
    }
    private var verdict: Recognizer.Verdict? { tried.isEmpty ? nil : Recognizer.judge(tried, store.config.shapes, strictness: store.config.strictness) }
    @ViewBuilder private var results: some View {
        if let v = verdict {
            VStack(alignment: .leading, spacing: 9) {
                Text(v.match.map { "That's \(Words.a($0.name))" } ?? (v.second != nil ? "Too close to call" : "Not sure")).font(.system(size: 14, weight: .semibold))
                ForEach(store.config.shapes.filter(\.enabled).map { ($0, Recognizer.closeness(Recognizer.distance(tried, to: $0))) }.sorted { $0.1 > $1.1 }.prefix(4), id: \.0.id) { s, c in
                    VStack(alignment: .leading, spacing: 3) { HStack { Text(s.name).lineLimit(1); Spacer(); Text("\(Int(c * 100))%").monospacedDigit().foregroundStyle(.secondary) }.font(.system(size: 11.5)); GeometryReader { g in Capsule().fill(Color.primary.opacity(0.1)).overlay(alignment: .leading) { Capsule().fill(v.match == s ? Color.accentColor : Color.secondary).frame(width: g.size.width * c) } }.frame(height: 5) }
                }
                if v.match == nil, let n = v.nearest { Button("This is \(Words.a(n.name))") { learn(n) }.buttonStyle(SmallButtonStyle(prominent: true)).padding(.top, 2) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        } else { Text("Your result shows up here.").font(.system(size: 12)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
    }
    private func learn(_ s: PadShape) { if let i = store.config.shapes.firstIndex(where: { $0.id == s.id }) { store.config.shapes[i].samples = Array((store.config.shapes[i].samples + [Recognizer.resample(tried)]).suffix(8)) } }
    /// Never holds an index past a deletion.
    private func bind(_ s: PadShape) -> Binding<PadShape> { Binding(get: { store.config.shapes.first { $0.id == s.id } ?? s }, set: { n in if let i = store.config.shapes.firstIndex(where: { $0.id == s.id }) { store.config.shapes[i] = n } }) }

    private func row(_ s: PadShape) -> some View {
        let b = bind(s), isOpen = open == s.id
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { withAnimation(Motion.state) { open = isOpen ? nil : s.id } } label: {
                    HStack(spacing: 12) { ShapeThumb(points: s.samples.first ?? []).frame(width: 28, height: 26).foregroundStyle(s.enabled ? Color.accentColor : Color.secondary); VStack(alignment: .leading, spacing: 1) { Text(s.name).font(.system(size: 13, weight: .medium)); Text(s.action.label).font(.system(size: 11.5)).foregroundStyle(.secondary) }; Spacer(); Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).rotationEffect(.degrees(isOpen ? 90 : 0)) }.padding(.horizontal, 12).padding(.vertical, 9)
                }.buttonStyle(RowButtonStyle(radius: 10)).accessibilityLabel("\(s.name), \(s.action.label)").accessibilityHint(isOpen ? "Closes the details" : "Opens the details")
                Toggle(s.name, isOn: b.enabled).toggleStyle(.switch).controlSize(.small).labelsHidden().padding(.trailing, 12)
            }
            if isOpen { ShapeDetail(model: model, store: store, shape: b) { withAnimation(Motion.state) { open = nil; store.config.shapes.removeAll { $0.id == s.id } } }.padding(.horizontal, 12).padding(.bottom, 12).transition(.opacity) }
        }.background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct ShapeDetail: View {
    @ObservedObject var model: AppModel; @ObservedObject var store: Store
    @Binding var shape: PadShape
    var delete: () -> Void
    @State var adding = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            HStack { Text("Name").font(.system(size: 12)).foregroundStyle(.secondary); TextField("Name", text: $shape.name).textFieldStyle(.roundedBorder).frame(width: 180); Spacer(); Toggle("Either direction", isOn: $shape.anyDirection).toggleStyle(.checkbox).font(.system(size: 12)).help("Also accept it drawn backwards") }
            ActionEditor(action: $shape.action, model: model)
            HStack(spacing: 6) {
                ForEach(shape.samples.indices, id: \.self) { i in
                    ShapeThumb(points: shape.samples[i], width: 1.6).foregroundStyle(.secondary).padding(5).frame(width: 44, height: 40).background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .contextMenu { if shape.samples.count > 1 { Button("Remove this drawing") { if shape.samples.indices.contains(i) { shape.samples.remove(at: i) } } } }.accessibilityLabel("Drawing \(i + 1)")
                }
                if shape.samples.count > 1 { Button("Remove last") { withAnimation(Motion.state) { _ = shape.samples.popLast() } }.buttonStyle(SmallButtonStyle()) }
                if !adding && shape.samples.count < 8 { Button("Add a drawing") { withAnimation(Motion.state) { adding = true } }.buttonStyle(SmallButtonStyle()) }
                Spacer(); ConfirmButton("Delete shape", confirm: "Delete it", action: delete)
            }
            if adding { DrawPad(model: model, ghost: shape.samples.first ?? [], hint: "Draw it once more, your way", scale: 2) { p in withAnimation(Motion.state) { shape.samples.append(Recognizer.resample(p)); adding = false } } }
        }
    }
}

/// Three drawings, a name and an action.
struct Teach: View {
    @ObservedObject var model: AppModel; @ObservedObject var store: Store
    @State var samples: [[CGPoint]]
    var close: () -> Void
    @State var name = ""; @State var action = PadAction(.missionControl); @State private var token = 0; @State var odd = false
    init(model: AppModel, store: Store, samples: [[CGPoint]] = [], name: String = "", close: @escaping () -> Void) { self.model = model; self.store = store; _samples = State(initialValue: samples); _name = State(initialValue: name); self.close = close }
    var body: some View {
        Card {
            HStack { Text(samples.count < 3 ? "Draw your shape three times" : "Name it and choose what it does").font(.system(size: 13, weight: .semibold)); Spacer(); ForEach(0..<3, id: \.self) { i in Circle().fill(i < samples.count ? Color.accentColor : Color.primary.opacity(0.15)).frame(width: 8, height: 8) }.accessibilityHidden(true) }.accessibilityElement(children: .combine).accessibilityValue("\(samples.count) of 3 drawn")
            if samples.count < 3 {
                DrawPad(model: model, ghost: samples.first ?? [], hint: samples.isEmpty ? "Draw it with the mouse, in one line" : "Once more", scale: 3, round: token) { add($0) }.frame(maxWidth: .infinity)
                if odd { Note(symbol: "exclamationmark.triangle", text: "That one looked quite different from the first, so it wasn't kept. Try again, or start over.", warning: true) }
            } else {
                HStack(spacing: 6) { ForEach(samples.indices, id: \.self) { ShapeThumb(points: samples[$0]).foregroundStyle(Color.accentColor).padding(6).frame(width: 62, height: 54).background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous)) } }
                HStack { Text("Name").font(.system(size: 12)).foregroundStyle(.secondary); TextField("Name", text: $name, prompt: Text("Spiral")).textFieldStyle(.roundedBorder).frame(width: 180) }
                ActionEditor(action: $action, model: model)
                if let twin { Note(symbol: "exclamationmark.triangle", text: "This looks a lot like your \(twin.name). The two may get mixed up.", warning: true) }
            }
            HStack { Button("Cancel", action: close).buttonStyle(SmallButtonStyle()); if !samples.isEmpty { Button("Start over") { withAnimation(Motion.state) { samples = []; odd = false; token += 1 } }.buttonStyle(SmallButtonStyle()) }; Spacer(); if samples.count == 3 { Button("Save shape") { save() }.buttonStyle(SmallButtonStyle(prominent: true)).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty) } }
        }
    }
    private var twin: PadShape? { Recognizer.lookalike(samples, in: store.config.shapes) }
    private func add(_ p: [CGPoint]) {
        if let f = samples.first, Recognizer.distance(p, f, anyDirection: true) > 0.2 { odd = true } else { odd = false; withAnimation(Motion.state) { samples.append(Recognizer.resample(p)) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { token += 1 }
    }
    private func save() { store.config.shapes.append(PadShape(name: name.trimmingCharacters(in: .whitespaces), action: action, samples: samples)); close() }
}

// MARK: - Apps

struct AppsPage: View {
    @ObservedObject var model: AppModel; @ObservedObject var store: Store
    @State var editing: String?
    var body: some View {
        if let id = editing, let a = store.config.app(id) { edit(a) } else { list }
    }
    static func icon(_ bundle: String) -> NSImage? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle).map { NSWorkspace.shared.icon(forFile: $0.path) } }
    private var ready: [Template] { Template.all.filter { t in store.config.app(t.bundle) == nil && NSWorkspace.shared.urlForApplication(withBundleIdentifier: t.bundle) != nil } }
    private func bind(_ id: String) -> Binding<PadLayout> { Binding(get: { store.config.app(id)?.layout ?? PadLayout() }, set: { n in if let i = store.config.apps.firstIndex(where: { $0.bundle == id }) { store.config.apps[i].layout = n } }) }

    private var addMenu: some View {
        Menu("Add an app") {
            if !ready.isEmpty { Section("Ready-made") { ForEach(ready) { t in Button(t.name) { add(AppLayout(bundle: t.bundle, name: t.name, layout: t.layout)) } } } }
            Button("Another app…") { other() }
        }.fixedSize()
    }
    private var list: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) { PageHead(title: "Apps", text: "The pad can change with the app in front. Volume stays on the right edge in every ready-made layout."); Spacer(); if !store.config.apps.isEmpty { addMenu } }
            if store.config.apps.isEmpty {
                Card { EmptyNote(symbol: "square.grid.2x2", title: "Same pad everywhere", text: "Add an app to give it its own buttons and sliders. \(ready.count == 1 ? "One ready-made layout fits" : "\(ready.count) ready-made layouts fit") the apps on this Mac.") { addMenu; if ready.count > 1 { Button("Add all \(ready.count)") { withAnimation(Motion.state) { store.config.apps += ready.map { AppLayout(bundle: $0.bundle, name: $0.name, layout: $0.layout) } } }.buttonStyle(SmallButtonStyle()) } } }
            } else {
                if store.config.apps.contains(where: { !$0.off && $0.layout.needsPermission }) && !model.allowed { Card { PermissionLine(model: model) } }
                VStack(spacing: 6) { ForEach(store.config.apps) { a in row(a) } }
            }
        }
    }
    private func row(_ a: AppLayout) -> some View {
        HStack(spacing: 10) {
            Button { withAnimation(Motion.state) { editing = a.bundle } } label: {
                HStack(spacing: 12) {
                    if let i = Self.icon(a.bundle) { Image(nsImage: i).resizable().frame(width: 30, height: 30) } else { Image(systemName: "app.dashed").font(.system(size: 22)).frame(width: 30, height: 30).foregroundStyle(.secondary) }
                    VStack(alignment: .leading, spacing: 1) { Text(a.name).font(.system(size: 13, weight: .medium)); Text(a.off ? "The pad is off here" : a.layout.buttons.map(\.label).joined(separator: ", ")).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1) }
                    Spacer(minLength: 8); PadPicture(layout: a.layout, sizes: store.config.sizes, scale: 0.5, tiny: true).opacity(a.off ? 0.35 : 1)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                }.padding(.horizontal, 12).padding(.vertical, 8)
            }.buttonStyle(RowButtonStyle(radius: 10)).accessibilityLabel("\(a.name). \(a.off ? "Pad off" : "Own layout")")
            Toggle("Use the pad in \(a.name)", isOn: Binding(get: { !(store.config.app(a.bundle)?.off ?? false) }, set: { on in if let i = store.config.apps.firstIndex(where: { $0.bundle == a.bundle }) { store.config.apps[i].off = !on } })).toggleStyle(.switch).controlSize(.small).labelsHidden().padding(.trailing, 12).help("Use the pad in this app")
        }.background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
    private func edit(_ a: AppLayout) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Button { withAnimation(Motion.state) { editing = nil } } label: { Label("Apps", systemImage: "chevron.left") }.buttonStyle(SmallButtonStyle())
                if let i = Self.icon(a.bundle) { Image(nsImage: i).resizable().frame(width: 24, height: 24) }; Text(a.name).font(.system(size: 17, weight: .semibold)); Spacer()
                Menu("Start from") { if let t = Template.all.first(where: { $0.bundle == a.bundle }) { Button("The ready-made layout") { bind(a.bundle).wrappedValue = t.layout } }; Button("The Everywhere layout") { bind(a.bundle).wrappedValue = store.config.layout } }.fixedSize()
                ConfirmButton("Remove", confirm: "Remove layout") { withAnimation(Motion.state) { editing = nil; store.config.apps.removeAll { $0.bundle == a.bundle } } }
            }
            PadEditor(model: model, store: store, layout: bind(a.bundle), selected: a.layout.buttons.isEmpty ? nil : .button(0))
        }
    }
    private func add(_ a: AppLayout) { withAnimation(Motion.state) { if store.config.app(a.bundle) == nil { store.config.apps.append(a) }; editing = a.bundle } }
    private func other() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.application]; p.directoryURL = URL(fileURLWithPath: "/Applications"); p.message = "Choose the app that gets its own layout"
        guard p.runModal() == .OK, let u = p.url, let id = Bundle(url: u)?.bundleIdentifier else { return }
        add(AppLayout(bundle: id, name: (FileManager.default.displayName(atPath: u.path) as NSString).deletingPathExtension, layout: Template.all.first { $0.bundle == id }?.layout ?? store.config.layout))
    }
}

// MARK: - Feel and General

struct FeelPage: View {
    @ObservedObject var model: AppModel; @ObservedObject var store: Store
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageHead(title: "Feel", text: "How the pad wakes up, moves and shows itself.")
            Card {
                HStack(alignment: .center, spacing: 20) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack { Text("Hold").font(.system(size: 13, weight: .semibold)); Picker("Hold", selection: $store.config.key) { ForEach(HoldKey.allCases) { k in Text(k.word.isEmpty ? k.title : "\(k.title)  \(k.word)").tag(k) } }.labelsHidden().frame(width: 160) }
                        if let n = store.config.key.note { Note(text: n) }
                        Toggle("Double-tap it to keep the pad on", isOn: $store.config.oneHand).toggleStyle(.checkbox)
                        Text("One-hand mode. Tap the key again to finish, or stop for 8 seconds.").font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }.font(.system(size: 12.5)); Spacer(minLength: 0); KeyPicture(key: store.config.key, down: model.held).fixedSize().scaleEffect(0.72).frame(width: 250, height: 100)
                }
            }
            Card {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                    GridRow { Text("Slider speed"); HStack { Text("Slow").foregroundStyle(.secondary).fixedSize(); Slider(value: $store.config.speed, in: Config.speeds).frame(width: 200).accessibilityLabel("Slider speed"); Text("Fast").foregroundStyle(.secondary).fixedSize() } }
                    GridRow { Text("Ticks you can feel"); HStack { Picker("Ticks", selection: $store.config.tick) { ForEach(TickStrength.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize(); if model.connected { Button("Try") { TouchSource.shared.tick(store.config.tick) }.buttonStyle(SmallButtonStyle()).disabled(store.config.tick == .off) } } }
                }
                if !model.connected { Note(text: "Ticks come from the trackpad itself, so they need one connected.") }
            }.font(.system(size: 12.5))
            Card {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                    GridRow { Text("Show the indicator"); Picker("Place", selection: $store.config.place) { ForEach(HUDPlace.allCases) { Text($0.title).tag($0) } }.labelsHidden().fixedSize() }
                    GridRow { Text("Size"); Picker("Size", selection: $store.config.size) { ForEach(HUDSize.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize() }.disabled(store.config.place == .off)
                    GridRow { Text("Show the map while holding"); Picker("Map", selection: $store.config.map) { ForEach(MapDelay.allCases) { Text($0.title).tag($0) } }.labelsHidden().fixedSize() }.disabled(store.config.place == .off)
                }
                Button("Show me") { model.engine.preview() }.buttonStyle(SmallButtonStyle()).disabled(store.config.place == .off)
            }.font(.system(size: 12.5))
        }
    }
}

struct GeneralPage: View {
    @ObservedObject var model: AppModel; @ObservedObject var store: Store
    @State private var login = SMAppService.mainApp.status; @State private var refused = false
    /// What the switch and the line under it say. macOS can take the wish but wait for the person's OK.
    static func says(_ s: SMAppService.Status, refused: Bool) -> (on: Bool, note: String?) {
        s == .requiresApproval ? (true, "Waiting for your OK. Allow \(appName) in System Settings, under General, Login Items.") : (s == .enabled, refused ? "macOS didn't allow it. Move \(appName) to your Applications folder and try again." : nil)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageHead(title: "General", text: "\(appName) \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")")
            Card {
                SwitchRow("\(appName) is on", $store.config.on)
                SwitchRow("Open when I log in", Binding(get: { Self.says(login, refused: refused).on }, set: { on in do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; refused = false } catch { refused = true }; login = SMAppService.mainApp.status }))
                if let n = Self.says(login, refused: refused).note { HStack { Note(symbol: "exclamationmark.triangle", text: n, warning: true); if login == .requiresApproval { Button("Show me") { SMAppService.openSystemSettingsLoginItems() }.buttonStyle(SmallButtonStyle()) } } }
                SwitchRow("Show it in the menu bar", $store.config.menuIcon); if !store.config.menuIcon { Note(text: "To come back here, open \(appName) again from Applications.") }
            }.font(.system(size: 13))
            Card {
                Text("Permission").font(.system(size: 13, weight: .semibold))
                if model.allowed { Note(symbol: "checkmark.circle", text: "macOS lets \(appName) press keys. To take that back, turn it off in System Settings.") }
                else if store.config.needsPermission { HStack { Note(symbol: "lock", text: "Some of your buttons press shortcuts. They need one more step.", warning: true); Button("Show me") { model.asking = true }.buttonStyle(SmallButtonStyle()) } }
                else { Text("None needed for what is on your pad now. If you add something that presses keys, \(appName) will ask then.").font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Card {
                Text("Privacy").font(.system(size: 13, weight: .semibold))
                Text("Touches and drawings stay on this Mac. While you use your Mac, \(appName) can tell that a key was pressed, never which one. The only keys it saves are the shortcuts you record yourself. It has no account and never goes online.").font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Read the privacy policy") { Kit.openURL(privacyPolicy) }.buttonStyle(SmallButtonStyle()).help("Opens in your browser")
            }
            Card {
                Text("Open-source thanks").font(.system(size: 13, weight: .semibold))
                Text("Touch reading, holding the pointer and shape matching build on HoldPad, © 2026 Razgas. Monitor brightness follows m1ddc, © waydabber. Both use the MIT licence.").font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let u = Bundle.main.url(forResource: "Licences", withExtension: "txt") { Button("Read the licences") { NSWorkspace.shared.open(u) }.buttonStyle(SmallButtonStyle()) }
            }
            HStack { Button("Show the first steps again") { model.firstSteps() }.buttonStyle(SmallButtonStyle()); Spacer(); ConfirmButton("Reset everything", confirm: "Erase my layouts and shapes") { var c = Config(); c.welcomed = true; withAnimation(Motion.state) { store.config = c } } }
        }.onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in login = SMAppService.mainApp.status }      // back from System Settings
    }
}
