import SwiftUI
import UniformTypeIdentifiers

@main struct SwiftCutApp: App {
    init() { Demo.prepare(); Diagnostics.shared.start() }
    var body: some SwiftUI.Scene { WindowGroup { Shell().preferredColorScheme(.dark) } }
}

/// Where the app is and what is open over it.
@MainActor final class Router: ObservableObject {
    enum Tab: Hashable { case home, templates, create, projects, profile }
    enum Cover: Identifiable { case template(Template), ad, camera, beats, feed, vlog(UUID?), studio, premium, creator(String); var id: String { switch self { case .vlog(let i): return "vlog" + (i?.uuidString ?? ""); case .template(let t): return "t" + t.id.uuidString; case .ad: return "ad"; case .camera: return "camera"; case .beats: return "beats"; case .feed: return "feed"; case .studio: return "studio"; case .premium: return "premium"; case .creator(let h): return "@" + h } } }
    struct Opening: Identifiable { var project: Project; var intent = Intent.none; var id: UUID { project.id } }
    @Published var tab = Tab.home
    @Published var open: Opening?
    @Published var cover: Cover?
    /// A song brought along from somewhere, waiting for a template.
    @Published var carried: Song?
    /// The template to put on the carried song, for the page that asks for both.
    var like: Template?
    /// A video another app sent here: what it is for is asked first.
    @Published var sent: URL?
    /// Waits until the screen before it has really gone.
    private var next: Opening?
    func left() { reload(); if let n = next { next = nil; open = n } }
    @Published var find = ""
    @Published var busy: String?
    @Published var problem: String?
    @Published var received: Template?
    @Published var entries: [ProjectFile.Entry] = []
    var projects: [Project] { entries.compactMap(\.project).sorted { $0.modified > $1.modified } }

    func reload() { entries = Store.entries().sorted { $0.changed > $1.changed } }
    func start(_ i: Intent = .none) { open = Opening(project: Project(name: Router.stamp()), intent: i) }
    /// Opens a project from inside another screen: that one has to leave first.
    func launch(_ p: Project, _ i: Intent = .none) {
        if cover != nil { next = Opening(project: p, intent: i); cover = nil } else { open = Opening(project: p, intent: i) }
    }
    func resume(_ p: Project) { ProjectFile.tidy(p); open = Opening(project: p) }
    static func stamp() -> String { let f = DateFormatter(); f.dateFormat = "MMM d, HH:mm"; f.locale = Locale(identifier: "en_US"); return f.string(from: Date()) }

    /// swiftcut://c/12345 is a code, swiftcut://t#… carries a whole template, and a .swiftcut file is one.
    func arrive(_ u: URL) {
        if u.scheme == "swiftcut", u.host == "c" { Task { await code(u.lastPathComponent) }; return }
        let ok = u.startAccessingSecurityScopedResource(); defer { if ok { u.stopAccessingSecurityScopedResource() } }
        if u.isFileURL, let k = UTType(filenameExtension: u.pathExtension), k.conforms(to: .movie) || k.conforms(to: .audio) {
            // Copied at once: the other app's file may be gone in a moment.
            do { let f = try PickedFile(copy: u).url; if k.conforms(to: .audio) { carry(f, name: u.deletingPathExtension().lastPathComponent) } else { sent = f } } catch { problem = error.localizedDescription }
            return
        }
        do { var t = u.isFileURL ? try TemplateStore.read(u) : try TemplateLink.read(u); t.id = UUID(); received = t } catch let e as TemplateStore.Failure { problem = e.localizedDescription } catch { problem = L("මේ template file එක කියවන්න බැහැ.", "This template file can't be read.") }
    }
    func carry(_ u: URL, name: String) { carried = Song(url: u, name: name, origin: .imported); tab = .templates; cover = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.cover = .beats } }
    /// The rhythm of a finished video, as a template that keeps its song on this phone.
    func learn(_ u: URL) async {
        busy = L("වීඩියෝ එකේ cuts සහ beats හොයනවා…", "Finding its cuts and beats…"); defer { busy = nil }
        do { let t = try await Task.detached { try await Template.learn(from: u, keepSound: true, name: L("වීඩියෝ එකේ විදියට", "Like that video")) { _ in } }.value; try TemplateStore.save(t); tab = .templates; cover = .template(t) } catch { problem = error.localizedDescription }
    }
    func code(_ c: String) async {
        busy = L("Template එක ගන්නවා…", "Getting the template…"); defer { busy = nil }
        do { let o = try await Gallery.shared.open(c); tab = .templates; cover = .template(o.template) } catch { problem = error.localizedDescription }
    }
    /// What was just filmed becomes a new project.
    func film(_ takes: [URL]) async {
        cover = nil; guard !takes.isEmpty else { return }
        let id = UUID(); busy = L("වීඩියෝ එක ගන්නවා…", "Bringing in your video…"); defer { busy = nil }
        do {
            var p = Project(name: Router.stamp()); p.id = id
            for u in takes { let m = try await Store.importMedia(u, into: id); p.clips.append(Clip(media: m, sourceDuration: max(0.1, m.duration))); try? FileManager.default.removeItem(at: u) }
            try Store.save(p); try? await Task.sleep(nanoseconds: 500_000_000); open = Opening(project: p)
        } catch { Store.delete(id); problem = error.localizedDescription }
    }
}

struct Shell: View {
    @AppStorage("language") private var language = "si"
    @StateObject private var r = Router()
    @ObservedObject private var trouble = SaveTrouble.shared
    @Environment(\.scenePhase) private var phase
    var body: some View {
        TabView(selection: $r.tab) {
            HomeView().tabItem { Label("Home", systemImage: "house") }.tag(Router.Tab.home)
            TemplatesView().tabItem { Label("Templates", systemImage: "rectangle.stack") }.tag(Router.Tab.templates)
            CreateView().tabItem { Label("Create", systemImage: "plus.app.fill") }.tag(Router.Tab.create)
            ProjectsView().tabItem { Label("Projects", systemImage: "film.stack") }.tag(Router.Tab.projects)
            ProfileView().tabItem { Label("Profile", systemImage: "person.crop.circle") }.tag(Router.Tab.profile)
        }
        .tint(.white).id(language).environmentObject(r)
        .fullScreenCover(item: $r.open, onDismiss: r.reload) { EditorView($0.project, intent: $0.intent) }
        .fullScreenCover(item: $r.cover, onDismiss: r.left) { c in
            Group {
                switch c {
                case .template(let t): TemplateDetail(t: t)
                case .ad: AdView { r.launch($0) }
                case .camera: CameraView { takes in Task { await r.film(takes) } }
                case .feed: FeedView()
                case .beats: BeatFlow()
                case .vlog(let i): VlogView(open: i)
                case .studio: StudioView()
                case .premium: PremiumView()
                case .creator(let h): CreatorView(handle: h)
                }
            }.environmentObject(r).preferredColorScheme(.dark)
        }
        .overlay { if let b = r.busy { Busy(text: b) } }
        .onAppear { r.reload(); if let d = Demo.project { r.open = .init(project: d) } }
        .task {
            await Services.shared.refresh(); Shop.shared.start()
            await Account.shared.refresh(); await Gallery.shared.load(); await Gallery.shared.fillShelves(); Sync.shared.run()
        }
        .onChange(of: phase) { _, p in if p == .active { r.reload(); Sync.shared.run(); Studio.shared.follow() } else if p == .background { Studio.shared.stopFollowing() } }
        .onOpenURL { r.arrive($0) }
        .confirmationDialog(L("මේ වීඩියෝ එකෙන් මොකද කරන්නේ?", "What should this video be used for?"), isPresented: Binding(get: { r.sent != nil }, set: { if !$0 { r.sent = nil } }), titleVisibility: .visible, presenting: r.sent) { u in
            Button(L("සින්දුවට auto template එකක් හදන්න", "Make a template for its song")) { r.carry(u, name: L("වීඩියෝ එකේ සින්දුව", "The video's song")) }
            Button(L("මේ වගේම එකක් හදන්න", "Make one like it")) { Task { await r.learn(u) } }
            Button(L("මේක edit කරන්න", "Edit it")) { Task { await r.film([u]) } }
        } message: { _ in Text(L("ඔයාගේ, නැත්නම් අවසර තියෙන දේවල් විතරක් post කරන්න.", "Only post what is yours or what you may use.")) }
        .alert(L("Template එක එකතු කරන්නද?", "Add this template?"), isPresented: Binding(get: { r.received != nil }, set: { if !$0 { r.received = nil } }), presenting: r.received) { t in
            Button(L("එකතු කරන්න", "Add")) { do { try TemplateStore.save(t); r.tab = .templates; r.cover = .template(t) } catch { r.problem = error.localizedDescription } }
            Button(L("එපා", "Cancel"), role: .cancel) {}
        } message: { Text($0.name) }
        .alert(L("Project එකක් save වුණේ නැහැ", "A project wasn't saved"), isPresented: Binding(get: { trouble.message != nil && r.open == nil }, set: { _ in })) {
            Button(L("ආයෙ උත්සාහ කරන්න", "Try again")) { trouble.retry(); r.reload() }
            Button(L("අතහරින්න", "Give up"), role: .destructive) { trouble.drop() }
        } message: { Text(trouble.message ?? "") }
        .errorAlert($r.problem)
    }
}

// MARK: pieces used by every screen
struct Title: View { let s: String; init(_ s: String) { self.s = s }; var body: some View { Text(s).font(.system(size: 24, weight: .bold)).tracking(-0.4).accessibilityAddTraits(.isHeader) } }
struct Heading: View {
    let s: String; var more: (() -> Void)?
    init(_ s: String, more: (() -> Void)? = nil) { self.s = s; self.more = more }
    var body: some View { HStack { Text(s).font(.system(size: 17, weight: .semibold)).accessibilityAddTraits(.isHeader); Spacer(); if let more { Button(action: more) { Text(L("සියල්ල", "See all")).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.quiet).frame(minHeight: 44) } } }.padding(.horizontal, 18).padding(.top, 22) }
}
/// Nothing here yet, and what to do about it.
struct Empty: View {
    let icon: String, text: String; var button: String?, act: (() -> Void)?
    var body: some View { VStack(spacing: 14) { Image(systemName: icon).font(.system(size: 28)).foregroundStyle(Theme.quiet); Text(text).font(.system(size: 14)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center).lineSpacing(3); if let button, let act { Button(button, action: act).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).padding(.horizontal, 18).frame(minHeight: 40).background(.white, in: Capsule()).buttonStyle(Press()) } }.frame(maxWidth: .infinity).padding(.horizontal, 36).padding(.vertical, 34) }
}
struct FindField: View {
    @Binding var text: String; let hint: String; var id = "search"; var submit: () -> Void = {}
    var body: some View { HStack(spacing: 9) { Image(systemName: "magnifyingglass").font(.system(size: 15)).foregroundStyle(Theme.quiet); TextField(hint, text: $text).font(.system(size: 16)).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search).onSubmit(submit).accessibilityIdentifier(id); if !text.isEmpty { Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.quiet).frame(width: 30, height: 40) }.accessibilityLabel(L("මකන්න", "Clear")) } }.padding(.leading, 13).padding(.trailing, 6).frame(height: 44).background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous)) }
}
/// A bar at the top of a full screen page.
struct PageBar<T: View>: View {
    let title: String; @ViewBuilder var trail: T
    @Environment(\.dismiss) private var dismiss
    var body: some View { ZStack { Text(title).font(.system(size: 17, weight: .semibold)).lineLimit(1).padding(.horizontal, 60); HStack { Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 16, weight: .medium)).frame(width: 44, height: 44) }.accessibilityLabel(L("වහන්න", "Close")).accessibilityIdentifier("closePage"); Spacer(); trail } }.padding(.horizontal, 8).frame(height: 50) }
}
extension View {
    func card(_ r: CGFloat = 14) -> some View { background(Theme.surface, in: RoundedRectangle(cornerRadius: r, style: .continuous)) }
}
struct Label2: View { let icon: String, title: String, detail: String
    var body: some View { HStack(spacing: 13) { Image(systemName: icon).font(.system(size: 18)).frame(width: 40, height: 40).background(Theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous)); VStack(alignment: .leading, spacing: 3) { Text(title).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.text); if !detail.isEmpty { Text(detail).font(.system(size: 13)).foregroundStyle(Theme.quiet).multilineTextAlignment(.leading) } }; Spacer(minLength: 0) }.contentShape(Rectangle()) }
}
