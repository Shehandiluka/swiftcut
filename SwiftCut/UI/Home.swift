import PhotosUI
import SwiftUI

@main struct SwiftCutApp: App {
    init() { Demo.prepare() }
    var body: some SwiftUI.Scene { WindowGroup { Home().preferredColorScheme(.dark).tint(Theme.head) } }
}

struct Home: View {
    @AppStorage("language") private var language = "si"
    @State private var tab = 0
    @State private var projects: [Project] = []
    @State private var open: Project?
    @State private var renaming: Project?
    @State private var newName = ""
    @State private var problem: String?
    @State private var received: Template?

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { mine }.tabItem { Label(L("වීඩියෝ", "Videos"), systemImage: "film.stack") }.tag(0)
            NavigationStack { TemplatesView(open: $open) }.tabItem { Label("Templates", systemImage: "square.on.square.dashed") }.tag(1)
            NavigationStack { SettingsView() }.tabItem { Label("Settings", systemImage: "gearshape") }.tag(2)
        }
        .id(language)
        .fullScreenCover(item: $open, onDismiss: reload) { EditorView($0) }
        .onAppear { reload(); if let d = Demo.project { open = d } }
        .onOpenURL { u in
            let ok = u.startAccessingSecurityScopedResource(); defer { if ok { u.stopAccessingSecurityScopedResource() } }
            do { var t = try TemplateStore.read(u); t.id = UUID(); received = t } catch { problem = L("මේ template file එක කියවන්න බැහැ.", "This template file can't be read.") }
        }
        .alert(L("Template එක එකතු කරන්නද?", "Add this template?"), isPresented: Binding(get: { received != nil }, set: { if !$0 { received = nil } }), presenting: received) { t in
            Button(L("එකතු කරන්න", "Add")) { do { try TemplateStore.save(t); tab = 1 } catch { problem = error.localizedDescription } }
            Button(L("එපා", "Cancel"), role: .cancel) {}
        } message: { Text($0.name) }
        .alert(L("නම", "Name"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("", text: $newName)
            Button(L("Save", "Save")) { if var p = renaming { let n = newName.trimmingCharacters(in: .whitespaces); if !n.isEmpty { p.name = n; Store.save(p); reload() } } }
            Button(L("එපා", "Cancel"), role: .cancel) {}
        }
        .errorAlert($problem)
    }
    private func reload() { projects = Store.all() }

    private var mine: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("SwiftCut").font(.system(size: 34, weight: .heavy)).foregroundStyle(Theme.text)
                NewStrip { open = Project(name: L("වීඩියෝ \(projects.count + 1)", "Video \(projects.count + 1)")) }
                if projects.isEmpty {
                    Text(L("ඔයා හදන වීඩියෝ මෙතන තියෙයි. ලේසියෙන් පටන් ගන්න, Templates බලන්න.", "Videos you make are kept here. For a quick start, look at Templates.")).font(.subheadline).foregroundStyle(Theme.quiet)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 18) {
                        ForEach(projects) { p in
                            Button { open = p } label: { Card(p: p) }.contextMenu {
                                Button { newName = p.name; renaming = p } label: { Label(L("නම වෙනස් කරන්න", "Rename"), systemImage: "pencil") }
                                Button { _ = Store.duplicate(p); reload() } label: { Label(L("Copy එකක්", "Duplicate"), systemImage: "plus.square.on.square") }
                                Button(role: .destructive) { Store.delete(p.id); reload() } label: { Label(L("මකන්න", "Delete"), systemImage: "trash") }
                            }
                        }
                    }
                }
            }.padding(18)
        }.background(Theme.base.ignoresSafeArea()).toolbar(.hidden, for: .navigationBar)
    }
    private struct Card: View {
        let p: Project
        @State private var img: UIImage?
        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                Theme.surface.overlay { if let img { Image(uiImage: img).resizable().scaledToFill() } }.frame(height: 190).clipShape(RoundedRectangle(cornerRadius: 8))
                Text(p.name).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text).lineLimit(1)
                Text(timecode(p.duration)).font(.caption.monospacedDigit()).foregroundStyle(Theme.quiet)
            }.task(id: p.clips.first?.media.file) { if let c = p.clips.first { img = await Thumbs.shared.image(Store.url(p.id, c.media.file), kind: c.media.kind, at: c.sourceStart + 0.5) } }
        }
    }
    /// The new-video button is an empty timeline with the playhead waiting on it.
    private struct NewStrip: View {
        let act: () -> Void
        var body: some View {
            Button(action: act) {
                ZStack(alignment: .leading) {
                    HStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 8).fill(Theme.video).frame(width: 74)
                        ZStack { RoundedRectangle(cornerRadius: 8).fill(Theme.head); Label(L("අලුත් වීඩියෝ එකක්", "New video"), systemImage: "plus").font(.headline).foregroundStyle(Theme.ink) }
                    }
                    Rectangle().fill(Theme.text).frame(width: 3, height: 96).offset(x: 74)
                }.frame(height: 72)
            }.padding(.vertical, 12).accessibilityIdentifier("new")
        }
    }
}

struct TemplatesView: View {
    @Binding var open: Project?
    @State private var own: [Template] = []
    @State private var chosen: Template?
    @State private var learn = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Button { learn = true } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "waveform.badge.magnifyingglass").font(.title2)
                        VStack(alignment: .leading, spacing: 2) { Text(L("වීඩියෝ එකකින් template එකක්", "Template from a video")).font(.headline); Text(L("වීඩියෝ එකේ cuts සහ beats හොයාගෙන, ඔයාගේ clips වලට හිස් තැන් හදනවා", "Finds its cuts and beats, and leaves gaps for your clips")).font(.caption) }
                        Spacer(minLength: 0)
                    }.foregroundStyle(Theme.ink).padding(16).background(Theme.head, in: RoundedRectangle(cornerRadius: 10)).multilineTextAlignment(.leading)
                }.accessibilityIdentifier("learn")
                if !own.isEmpty { Text(L("මගේ", "Mine")).font(.title3.bold()); grid(own, mine: true); Text(L("ලෑස්ති templates", "Ready-made")).font(.title3.bold()).padding(.top, 8) }
                grid(BuiltIn.all, mine: false)
            }.padding(18)
        }.background(Theme.base.ignoresSafeArea()).navigationTitle("Templates").onAppear { own = TemplateStore.all() }
        .sheet(item: $chosen) { t in UseTemplate(t: t) { p in chosen = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { open = p } } }
        .sheet(isPresented: $learn) { LearnView { t in learn = false; own = TemplateStore.all(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { chosen = t } } }
    }
    private func grid(_ list: [Template], mine: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 14) {
            ForEach(list) { t in
                Button { chosen = t } label: { TemplateCard(t: t) }.contextMenu { if mine {
                    if let u = TemplateStore.shareable(t) { ShareLink(item: u) { Label(L("යවන්න", "Share"), systemImage: "square.and.arrow.up") } }
                    Button(role: .destructive) { TemplateStore.delete(t); own = TemplateStore.all() } label: { Label(L("මකන්න", "Delete"), systemImage: "trash") }
                } }
            }
        }
    }
}
/// A template is drawn as what it is: its rhythm. Each bar is a clip, as wide as it is long.
struct TemplateCard: View {
    let t: Template
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(t.texts.first?.text ?? t.name).font(.custom(t.texts.first?.style.font ?? "SCRound", size: 21)).foregroundStyle(Color(hexString: t.texts.first?.style.color ?? "FFFFFF")).multilineTextAlignment(.leading).lineLimit(3).minimumScaleFactor(0.6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Rhythm(slots: t.slots).frame(height: 22)
            HStack { Text(L("clips \(t.slots.count)", "\(t.slots.count) clips")); Spacer(); Text(timecode(t.length)) }.font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.9)).padding(.top, 8)
        }.padding(12).frame(height: 160).background { Color(hexString: t.tint).overlay(.black.opacity(0.28)) }.clipShape(RoundedRectangle(cornerRadius: 10))
            .accessibilityElement(children: .ignore).accessibilityLabel(t.name).accessibilityAddTraits(.isButton)
    }
}
struct Rhythm: View {
    let slots: [Template.Slot]
    var body: some View {
        GeometryReader { g in
            let total = slots.reduce(0) { $0 + $1.length }, room = g.size.width - CGFloat(slots.count - 1) * 2
            HStack(spacing: 2) { ForEach(Array(slots.enumerated()), id: \.offset) { i, s in RoundedRectangle(cornerRadius: 2).fill(.white.opacity(i % 2 == 0 ? 0.9 : 0.6)).frame(width: max(1, room * s.length / total)) } }
        }
    }
}

private struct UseTemplate: View {
    let t: Template, done: (Project) -> Void
    @State private var items: [PhotosPickerItem] = []
    @State private var step: Int?
    @State private var problem: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(t.name).font(.title2.bold())
            TemplateCard(t: t)
            Text(L("ෆොටෝ හෝ වීඩියෝ \(t.slots.count)ක් දක්වා තෝරන්න. අඩුවෙන් තේරුවොත්, ඒවාම ආයෙත් පාවිච්චි වෙනවා.", "Choose up to \(t.slots.count) photos or videos. If you choose fewer, they're used again.")).font(.subheadline).foregroundStyle(Theme.quiet)
            Spacer()
            PhotosPicker(selection: $items, maxSelectionCount: t.slots.count, selectionBehavior: .ordered, matching: .any(of: [.videos, .images])) { Text(L("ෆොටෝ සහ වීඩියෝ තෝරන්න", "Choose photos and videos")).font(.headline).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, minHeight: 52).background(Theme.head, in: RoundedRectangle(cornerRadius: 10)) }
        }.padding(20).background(Theme.base).foregroundStyle(Theme.text).presentationDetents([.medium, .large])
            .overlay { if let s = step { Busy(text: L("හදනවා… \(s + 1)/\(items.count)", "Building… \(s + 1)/\(items.count)")) } }
            .errorAlert($problem)
            .onChange(of: items) { _, l in
                guard !l.isEmpty else { return }
                step = 0
                Task {
                    let id = UUID()
                    do { let m = try await bring(l, into: id) { step = $0 }; let p = try await t.project(with: m, id: id); Store.save(p); done(p) } catch { Store.delete(id); problem = error.localizedDescription }
                    step = nil; items = []
                }
            }
    }
}

private struct LearnView: View {
    let done: (Template) -> Void
    @State private var item: PhotosPickerItem?
    @State private var keep = true
    @State private var value: Double?
    @State private var job: Task<Void, Never>?
    @State private var problem: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(L("වීඩියෝ එකකින් template එකක්", "Template from a video")).font(.title2.bold())
            Text(L("වීඩියෝ එක cut වෙන තැන් සහ beats හොයාගන්නවා. ඔයාගේ clips දැම්මම ඒ රිද්මයටම වීඩියෝ එකක් එනවා. එහෙ තියෙන effects සහ අකුරු ගන්නේ නැහැ.", "SwiftCut finds where the video cuts and where its beats fall. Your clips then follow the same rhythm. Its effects and lettering aren't copied.")).font(.subheadline).foregroundStyle(Theme.quiet)
            Toggle(L("සද්දයත් ගන්න", "Keep its sound too"), isOn: $keep).tint(Theme.head)
            Text(L("ඔයාගේම, නැත්නම් පාවිච්චි කරන්න අවසර තියෙන වීඩියෝ සහ සින්දු විතරක් තෝරන්න.", "Choose only videos and music that are yours or that you're allowed to use.")).font(.caption).foregroundStyle(Theme.quiet)
            Spacer()
            PhotosPicker(selection: $item, matching: .videos) { Text(L("වීඩියෝ එක තෝරන්න", "Choose the video")).font(.headline).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, minHeight: 52).background(Theme.head, in: RoundedRectangle(cornerRadius: 10)) }
        }.padding(20).background(Theme.base).foregroundStyle(Theme.text).presentationDetents([.medium, .large])
            .overlay { if let v = value { Busy(text: L("වීඩියෝ එක බලනවා…", "Watching the video…"), value: v) { job?.cancel() } } }
            .errorAlert($problem)
            .onChange(of: item) { _, i in
                guard let i else { return }
                value = 0
                job = Task {
                    defer { value = nil; item = nil }
                    do {
                        guard let f = try await i.loadTransferable(type: PickedFile.self) else { throw Store.ImportError.unreadable }
                        defer { f.discard() }
                        let k = keep, u = f.url
                        let work = Task.detached { try await Template.learn(from: u, keepSound: k, name: L("මගේ template", "My template")) { v in Task { @MainActor in value = value == nil ? nil : v } } }
                        let t = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                        try TemplateStore.save(t); done(t)
                    } catch is CancellationError {} catch { problem = error.localizedDescription }
                }
            }
    }
}

struct SettingsView: View {
    @AppStorage("language") private var language = "si"
    @State private var key = Secret.read() ?? ""
    var body: some View {
        Form {
            Section(L("භාෂාව", "Language")) { Picker(L("භාෂාව", "Language"), selection: $language) { Text("සිංහල").tag("si"); Text("English").tag("en") }.pickerStyle(.segmented) }
            Section {
                SecureField("Gemini API key", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled().onChange(of: key) { _, v in Secret.write(v) }
            } header: { Text("Captions") } footer: { Text(L("Key එකක් නැතුවත් captions වැඩ, දවසට සීමාවක් තියෙනවා. ඔයාගේ key එක තියෙන්නේ මේ ෆෝන් එකේ Keychain එකේ විතරයි, යන්නේ Google එකට විතරයි.", "Captions work without a key, up to a daily limit. Your key stays in this phone's Keychain and is sent only to Google.")) }
            Section(L("පෞද්ගලිකත්වය", "Privacy")) { Text(L("වීඩියෝ සහ ෆොටෝ ෆෝන් එකෙන් එළියට යන්නේ නැහැ. Captions හදද්දී සද්දය විතරක් යනවා.", "Videos and photos never leave your phone. Only the sound does, and only when you make captions.")).font(.subheadline) }
            Section { LabeledContent("SwiftCut", value: "\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""))") } footer: { Text(L("Swift Labs. අකුරු: SIL Open Font License.", "Swift Labs. Fonts: SIL Open Font License.")) }
        }.scrollContentBackground(.hidden).background(Theme.base).navigationTitle("Settings")
    }
}
