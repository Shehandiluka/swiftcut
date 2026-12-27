import PhotosUI
import SwiftUI

@main struct SwiftCutApp: App {
    init() { Demo.prepare() }
    var body: some SwiftUI.Scene { WindowGroup { Home().preferredColorScheme(.dark) } }
}

struct Home: View {
    @AppStorage("language") private var language = "si"
    @State private var tab = 0
    @State private var projects: [Project] = []
    @State private var open: Opening?
    @State private var renaming: Project?
    @State private var newName = ""
    @State private var problem: String?
    @State private var received: Template?
    @State private var settings = false
    struct Opening: Identifiable { var project: Project; var intent = Intent.none; var id: UUID { project.id } }

    var body: some View {
        TabView(selection: $tab) {
            mine.tabItem { Label("Edit", systemImage: "scissors") }.tag(0)
            TemplatesView { open = Opening(project: $0) }.tabItem { Label("Templates", systemImage: "rectangle.stack") }.tag(1)
        }
        .tint(.white).id(language)
        .fullScreenCover(item: $open, onDismiss: reload) { EditorView($0.project, intent: $0.intent) }
        .sheet(isPresented: $settings) { NavigationStack { SettingsView() } }
        .onAppear { reload(); if let d = Demo.project { open = Opening(project: d) } }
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
            Button("Save") { if var p = renaming { let n = newName.trimmingCharacters(in: .whitespaces); if !n.isEmpty { p.name = n; Store.save(p); reload() } } }
            Button(L("එපා", "Cancel"), role: .cancel) {}
        }
        .errorAlert($problem)
    }
    private func reload() { projects = Store.all() }
    private func start(_ i: Intent = .none) {
        let f = DateFormatter(); f.dateFormat = "MMM d, HH:mm"; f.locale = Locale(identifier: "en_US")
        open = Opening(project: Project(name: f.string(from: Date())), intent: i)
    }

    private var mine: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack { Text("SwiftCut").font(.system(size: 22, weight: .bold)).tracking(-0.4); Spacer(); Button { settings = true } label: { Image(systemName: "gearshape").font(.system(size: 18)).frame(width: 44, height: 44) }.accessibilityLabel("Settings") }.padding(.leading, 18).padding(.trailing, 8)
                Button { start() } label: {
                    ZStack(alignment: .bottomLeading) {
                        Hero()
                        LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.72)], startPoint: .top, endPoint: .bottom)
                        HStack(spacing: 13) {
                            Image(systemName: "plus").font(.system(size: 19, weight: .semibold)).foregroundStyle(Theme.ink).frame(width: 46, height: 46).background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) { Text("New project").font(.system(size: 19, weight: .semibold)); Text(L("වීඩියෝ සහ ෆොටෝ වලින් පටන් ගන්න", "Start from your videos and photos")).font(.system(size: 13)).foregroundStyle(.white.opacity(0.75)) }
                        }.padding(16)
                    }.foregroundStyle(.white).frame(height: 190).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }.buttonStyle(Press()).padding(.horizontal, 18).padding(.top, 6).accessibilityIdentifier("new")
                HStack(spacing: 8) {
                    quick("Auto captions", "captions.bubble") { start(.captions) }
                    quick("Cutout", "person.crop.rectangle") { start(.cutout) }
                    quick("Smart cut", "wand.and.rays") { start(.silence) }
                    quick("Templates", "rectangle.stack") { tab = 1 }
                }.padding(.horizontal, 18).padding(.top, 12)
                HStack { Text("Projects").font(.system(size: 17, weight: .semibold)); Spacer(); if !projects.isEmpty { Text("\(projects.count)").font(.system(size: 14).monospacedDigit()).foregroundStyle(Theme.quiet) } }.padding(.horizontal, 18).padding(.top, 28).padding(.bottom, 10)
                if projects.isEmpty {
                    Text(L("ඔයාගේ projects මෙතන auto-save වෙනවා.", "Your projects are saved here automatically.")).font(.system(size: 14)).foregroundStyle(Theme.quiet).padding(.horizontal, 18)
                }
                LazyVStack(spacing: 0) { ForEach(projects) { p in
                    HStack(spacing: 0) {
                        Button { open = Opening(project: p) } label: { Row(p: p) }.buttonStyle(Press())
                        Menu {
                            Button { newName = p.name; renaming = p } label: { Label("Rename", systemImage: "pencil") }
                            Button { _ = Store.duplicate(p); reload() } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                            Button(role: .destructive) { Store.delete(p.id); withAnimation { reload() } } label: { Label("Delete", systemImage: "trash") }
                        } label: { Image(systemName: "ellipsis").font(.system(size: 15)).foregroundStyle(Theme.quiet).frame(width: 44, height: 60) }.accessibilityLabel(L("තව", "More"))
                    }.padding(.leading, 18).padding(.trailing, 6)
                } }
            }.padding(.bottom, 30)
        }.background(Theme.base.ignoresSafeArea())
    }
    private func quick(_ n: String, _ i: String, _ a: @escaping () -> Void) -> some View {
        Button { Haptic.select(); a() } label: { VStack(spacing: 9) { Image(systemName: i).font(.system(size: 20)).frame(height: 24); Text(n).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8) }.foregroundStyle(Theme.text).padding(.horizontal, 4).frame(maxWidth: .infinity, minHeight: 78).background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous)) }.buttonStyle(Press())
    }
    private struct Row: View {
        let p: Project
        @State private var img: UIImage?
        var body: some View {
            HStack(spacing: 14) {
                Theme.raised.overlay { if let img { Image(uiImage: img).resizable().scaledToFill() } else { Image(systemName: "film").foregroundStyle(Theme.quiet) } }.frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 5) {
                    Text(p.name).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
                    HStack(spacing: 10) { Text(timecode(p.duration)); Text(p.aspect.rawValue); Text(p.modified, format: .relative(presentation: .named)) }.font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.quiet).lineLimit(1)
                }
                Spacer(minLength: 0)
            }.padding(.vertical, 8).contentShape(Rectangle())
            .task(id: p.clips.first?.media.file) { if let c = p.clips.first { img = await Thumbs.shared.image(Store.url(p.id, c.media.file), kind: c.media.kind, at: c.sourceStart + 0.5) } }
        }
    }
    /// Slowly drifts through the sample scenes.
    private struct Hero: View {
        @Environment(\.accessibilityReduceMotion) private var still
        var body: some View {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { t in
                let s = still ? 0 : t.date.timeIntervalSinceReferenceDate / 6, i = Int(s), f = s - Double(i)
                GeometryReader { g in ZStack { pic(i, g.size, f + 1); pic(i + 1, g.size, f).opacity(max(0, (f - 0.78) / 0.22)) } }
            }
        }
        private func pic(_ i: Int, _ s: CGSize, _ f: Double) -> some View { Group { if let u = Samples.url(i), let im = Hero.load(u) { Image(uiImage: im).resizable().scaledToFill() } }.scaleEffect(1 + 0.05 * f).offset(y: 14 - 14 * f).frame(width: s.width, height: s.height).clipped() }
        @MainActor private static var kept: [URL: UIImage] = [:]
        @MainActor private static func load(_ u: URL) -> UIImage? { if let k = kept[u] { return k }; let i = UIImage(contentsOfFile: u.path); kept[u] = i; return i }
    }
}

struct TemplatesView: View {
    let use: (Project) -> Void
    @State private var own: [Template] = []
    @State private var chosen: Template?
    @State private var learn = false
    @State private var group = "All"
    private var shown: [Template] {
        if group == "Mine" { return own }
        guard let g = BuiltIn.groups.first(where: { $0.0 == group }) else { return own + BuiltIn.all }
        return BuiltIn.all.filter { g.1.contains($0.name) }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack { Text("Templates").font(.system(size: 22, weight: .bold)).tracking(-0.4); Spacer(); Button { learn = true } label: { Label("From a video", systemImage: "waveform.badge.magnifyingglass").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).padding(.horizontal, 13).frame(height: 34).background(.white, in: Capsule()) }.buttonStyle(Press()).accessibilityIdentifier("learn") }.padding(.horizontal, 18).frame(height: 44)
                Strip(["All"] + (own.isEmpty ? [] : ["Mine"]) + BuiltIn.groups.map(\.0), now: group, name: { $0 }) { group = $0 }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 20) {
                    ForEach(shown) { t in
                        Button { chosen = t } label: { TemplateCard(t: t) }.buttonStyle(Press()).contextMenu { if own.contains(t) {
                            if let u = TemplateStore.shareable(t) { ShareLink(item: u) { Label("Share", systemImage: "square.and.arrow.up") } }
                            Button(role: .destructive) { TemplateStore.delete(t); own = TemplateStore.all() } label: { Label("Delete", systemImage: "trash") }
                        } }
                    }
                }.padding(.horizontal, 18)
            }.padding(.bottom, 30)
        }.background(Theme.base.ignoresSafeArea()).onAppear { own = TemplateStore.all() }
        .fullScreenCover(item: $chosen) { t in UseTemplate(t: t) { p in chosen = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { use(p) } } }
        .sheet(isPresented: $learn) { LearnView { t in learn = false; own = TemplateStore.all(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { chosen = t } } }
    }
}
struct TemplateCard: View {
    let t: Template
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TemplateMotion(t: t).aspectRatio(t.aspect.size.width / t.aspect.size.height, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(alignment: .bottomTrailing) { Text(timecode(t.length)).font(.system(size: 11, weight: .semibold).monospacedDigit()).padding(.horizontal, 7).padding(.vertical, 3).background(.black.opacity(0.55), in: Capsule()).padding(8) }
            VStack(alignment: .leading, spacing: 2) { Text(t.name).font(.system(size: 14, weight: .medium)).lineLimit(1); Text("\(t.slots.count) clips").font(.system(size: 12)).foregroundStyle(Theme.quiet) }
        }.foregroundStyle(Theme.text).accessibilityElement(children: .ignore).accessibilityLabel(t.name).accessibilityAddTraits(.isButton)
    }
}

private struct UseTemplate: View {
    let t: Template, done: (Project) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var items: [PhotosPickerItem] = []
    @State private var step: Int?
    @State private var problem: String?
    var body: some View {
        VStack(spacing: 18) {
            HStack { Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 16, weight: .medium)).frame(width: 44, height: 44) }.accessibilityLabel(L("වහන්න", "Close")); Spacer() }
            TemplateMotion(t: t, large: true).aspectRatio(t.aspect.size.width / t.aspect.size.height, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)).frame(maxHeight: .infinity)
            VStack(spacing: 4) { Text(t.name).font(.system(size: 20, weight: .semibold)); Text("\(t.slots.count) clips, \(timecode(t.length))").font(.system(size: 13).monospacedDigit()).foregroundStyle(Theme.quiet) }
            VStack(spacing: 10) {
                PhotosPicker(selection: $items, maxSelectionCount: t.slots.count, selectionBehavior: .ordered, matching: .any(of: [.videos, .images])) { Text("Use template").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 50).background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous)) }
                Text(L("Clips අඩුවෙන් තේරුවොත් ඒවාම ආයෙත් පාවිච්චි වෙනවා", "If you choose fewer clips, they're used again")).font(.system(size: 12)).foregroundStyle(Theme.quiet)
            }.padding(.horizontal, 18)
        }.padding(.bottom, 12).background(Theme.base.ignoresSafeArea()).foregroundStyle(Theme.text)
            .overlay { if let s = step { Busy(text: L("වීඩියෝ එක හදනවා", "Building your video"), value: Double(s) / Double(max(1, items.count))) } }
            .errorAlert($problem)
            .onChange(of: items) { _, l in
                guard !l.isEmpty else { return }
                step = 0
                Task {
                    let id = UUID()
                    do { let m = try await bring(l, into: id) { step = $0 }; let p = try await t.project(with: m, id: id); Store.save(p); step = nil; items = []; done(p) } catch { Store.delete(id); problem = error.localizedDescription; step = nil; items = [] }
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
        VStack(alignment: .leading, spacing: 16) {
            Text(L("වීඩියෝ එකකින් template එකක්", "Template from a video")).font(.system(size: 20, weight: .semibold)).padding(.top, 8)
            Text(L("වීඩියෝ එකේ cuts සහ beats හොයාගෙන, ඒ රිද්මයටම ඔයාගේ clips දාන්න පුළුවන් template එකක් හදනවා. Effects සහ text ගන්නේ නැහැ.", "SwiftCut finds the video's cuts and beats and makes a template with the same rhythm. Its effects and text aren't copied.")).font(.system(size: 14)).foregroundStyle(Theme.quiet)
            Toggle(L("සද්දයත් ගන්න", "Keep its sound"), isOn: $keep).font(.system(size: 15)).tint(Theme.accent)
            Spacer()
            Text(L("ඔයාගේම, නැත්නම් අවසර තියෙන වීඩියෝ විතරක් පාවිච්චි කරන්න.", "Use only videos that are yours or that you have permission to use.")).font(.system(size: 12)).foregroundStyle(Theme.quiet)
            PhotosPicker(selection: $item, matching: .videos) { Text(L("වීඩියෝ එක තෝරන්න", "Choose a video")).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 50).background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous)) }
        }.padding(20).background(Theme.surface.ignoresSafeArea()).foregroundStyle(Theme.text).presentationDetents([.height(390)]).presentationDragIndicator(.visible)
            .overlay { if let v = value { Busy(text: L("වීඩියෝ එක analyse කරනවා", "Analysing the video"), value: v) { job?.cancel() } } }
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
            } header: { Text("Captions") } footer: { Text(L("Key එකක් නැතුවත් captions වැඩ කරනවා, දවසට සීමාවක් තියෙනවා. ඔයාගේ key එක තියෙන්නේ මේ ෆෝන් එකේ Keychain එකේ විතරයි, යන්නේ Google එකට විතරයි.", "Captions work without a key, up to a daily limit. Your key stays in this phone's Keychain and is sent only to Google.")) }
            Section(L("පෞද්ගලිකත්වය", "Privacy")) { Text(L("වීඩියෝ සහ ෆොටෝ ෆෝන් එකෙන් එළියට යන්නේ නැහැ. Captions හදද්දී සද්දය විතරක් යනවා.", "Videos and photos never leave your phone. Only the sound does, and only when you make captions.")).font(.subheadline) }
            Section { LabeledContent("SwiftCut", value: "\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""))") } footer: { Text(L("Swift Labs. අකුරු: SIL Open Font License.", "Swift Labs. Fonts: SIL Open Font License.")) }
        }.scrollContentBackground(.hidden).background(Theme.base).navigationTitle("Settings").navigationBarTitleDisplayMode(.inline).tint(Theme.accent)
    }
}
