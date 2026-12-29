import PhotosUI
import SwiftUI

/// Holds one vlog from the first clip to the last change.
@MainActor final class VlogMaker: ObservableObject {
    enum Step: Equatable { case pick, ask(Int), making, review }
    @Published var step = Step.pick
    @Published var vlog = Vlog()
    @Published private(set) var watched = 0
    @Published private(set) var total = 0
    @Published private(set) var doing = ""
    @Published private(set) var value = 0.0
    @Published private(set) var editors: [Editor] = []
    @Published var shape = 0
    @Published var problem: String?
    @Published var note: String?
    @Published private(set) var thinking = false
    @Published private(set) var past: [Vlog] = []
    let id = UUID()
    private(set) var kept = false
    private var watching: Task<Void, Error>?, work: Task<Void, Never>?, touched = false
    var editor: Editor? { editors.indices.contains(shape) ? editors[shape] : editors.first }
    var ready: Bool { total > 0 && watched == total }
    static let questions = 6

    init() { vlog.options.language = UserDefaults.standard.string(forKey: "captionLanguage") ?? "si" }

    // MARK: clips in
    func take(_ items: [PhotosPickerItem]) {
        doing = L("Clips ගන්නවා…", "Bringing in your clips…"); value = 0; step = .making
        work = Task {
            do { let n = Double(items.count); let m = try await bring(items, into: id) { [weak self] i in self?.value = Double(i) / n }; guard m.count > 1 else { throw Store.ImportError.unreadable }; begin(m) } catch is CancellationError { step = .pick } catch { problem = error.localizedDescription; step = .pick }
        }
    }
    /// The questions start at once; the clips are watched meanwhile.
    func begin(_ m: [Media]) {
        total = m.count; watched = 0; let home = self.id
        let sum = m.reduce(0) { $0 + ($1.kind == .photo ? 3 : $1.duration) }, wide = m.filter { $0.width > $0.height * 1.2 }.count
        vlog.options.length = VlogMaker.lengths.last { $0 <= sum * 0.3 } ?? 15; vlog.options.shapes = [wide * 2 > m.count ? .wide : .tall]; step = .ask(0)
        watching = Task.detached(priority: .userInitiated) { [weak self] in
            var out: [Vlog.Shot] = []
            for x in m { try Task.checkCancellation(); let s = (try? await Vlog.look(x, in: home)) ?? Vlog.Shot(media: x); try Task.checkCancellation(); out.append(s); let n = out.count; await MainActor.run { [weak self] in self?.watched = n } }
            let all = out; await MainActor.run { [weak self] in self?.vlog.shots = all; if self?.touched == false, self?.vlog.talks == false { self?.vlog.options.subtitles = false } }
        }
    }
    static let lengths: [Double] = [15, 30, 60, 90, 120, 180, 300, 600]

    // MARK: making
    func make(extra: String) {
        step = .making; doing = L("Clips බලනවා…", "Watching your clips…"); value = 0
        work = Task {
            do {
                while !ready { value = 0.5 * Double(watched) / Double(max(1, total)); try await Task.sleep(nanoseconds: 250_000_000) }
                try await watching?.value
                if vlog.options.music > 0, vlog.song == nil { let s = vlog.options.style.song; if let u = Music.url(s) { try await use(Song(url: u, name: Music.title(s), origin: Music.origin(s), library: s)) } }
                doing = L("හොඳම තැන් තෝරනවා…", "Choosing the best moments…"); value = 0.55; vlog.choose(); guard !vlog.cuts.isEmpty else { throw Store.ImportError.unreadable }
                let more = extra.trimmingCharacters(in: .whitespacesAndNewlines); if !more.isEmpty { do { for c in try await VlogChange.plan(more) { vlog.apply(c) } } catch is CancellationError { throw CancellationError() } catch { note = error.localizedDescription } }
                await listen(from: 0.6); try Task.checkCancellation()
                doing = L("Vlog එක හදනවා…", "Putting it together…"); value = 0.95; try lay(); step = .review
                let got = vlog.bounds().last ?? 0; if note == nil, got < vlog.options.length * 0.75 { note = L("හොඳ කොටස් තිබුණේ තත්පර \(Int(got))කට විතරයි, ඒ නිසා ටිකක් කෙටියි.", "There was good material for \(Int(got)) seconds, so it's a little shorter.") }
                editor?.play()
            } catch is CancellationError { step = .ask(VlogMaker.questions - 1) } catch { problem = error.localizedDescription; step = .ask(VlogMaker.questions - 1) }
        }
    }
    /// Writes down the sentences that are in it. Without a connection or permission the vlog is made without subtitles, and says so.
    private func listen(from: Double) async {
        let need = vlog.unheard; guard !need.isEmpty else { return }; doing = L("Subtitles ලියනවා…", "Writing the subtitles…"); let l = Captions.Language(rawValue: vlog.options.language) ?? .si
        for (i, m) in need.enumerated() {
            if Task.isCancelled { return }; value = from + 0.35 * Double(i) / Double(need.count)
            do { let h = try await Vlog.write(m, vlog.shots[m.shot], in: folder, l); vlog.heard.append(h) } catch is CancellationError { return } catch { note = L("Subtitles නැතුව හැදුවා: ", "Made without subtitles: ") + error.localizedDescription; return }
        }
    }
    private var folder: UUID { editors.first?.project.id ?? id }
    func use(_ s: Song) async throws {
        let to = editors.isEmpty ? [id] : editors.map(\.project.id), a = try await Store.importAudio(s.url, name: s.name, into: to[0], origin: s.origin, library: s.library), u = Store.url(to[0], a.file)
        for x in to.dropFirst() { try FileManager.default.copyItem(at: u, to: Store.url(x, a.file)) }
        vlog.map = try await Task.detached(priority: .userInitiated) { try await BeatMap.of(u) }.value; vlog.song = a; if vlog.options.music < 0.05 { vlog.options.music = 0.8 }
    }
    /// Writes the plan into its projects: one for each shape, with the same cuts.
    private func lay() throws {
        let name = vlog.options.title.isEmpty ? "Vlog " + Router.stamp() : vlog.options.title
        if editors.isEmpty {
            for (i, s) in vlog.options.shapes.enumerated() {
                let x = i == 0 ? id : UUID(); if i > 0 { try FileManager.default.copyItem(at: Store.folder(id), to: Store.folder(x)) }      // the phone shares the copies' space until one of them changes
                let p = vlog.project(x, s, name: i == 0 ? name : name + " " + s.rawValue); try Store.save(p); editors.append(Editor(p, asleep: i > 0))
            }
            kept = true
        } else { for e in editors { let p = vlog.project(e.project.id, e.project.aspect, name: e.project.name); e.pause(); e.edit { $0 = p } } }
        for e in editors { var v = vlog; v.options.shapes = [e.project.aspect]; try v.write(e.project.id) }
    }

    /// Only the shape that is looked at is loaded.
    func show(_ i: Int) { guard editors.indices.contains(i), i != shape else { return }; for (k, e) in editors.enumerated() where k != i { e.sleep() }; shape = i; editors[i].wake() }

    // MARK: changes
    func change(_ list: [VlogChange]) {
        guard !thinking, !list.isEmpty else { return }; thinking = true; note = nil
        work = Task {
            defer { thinking = false }; let was = vlog; var missed = false
            for c in list { if !vlog.apply(c) { missed = true } }
            guard vlog != was else { if missed { note = L("ඒක කරන්න බැරි වුණා. අංකය බලන්න, නැත්නම් වෙන clip එකක් නැතුව ඇති.", "That couldn't be done. Check the number, or there may be no other clip.") }; return }
            await listen(from: 0); if Task.isCancelled { vlog = was; return }
            do { try lay(); past.append(was); if past.count > 30 { past.removeFirst() }; for e in editors { e.seek(0) }; if note == nil { note = L("හරි! දැන් තත්පර \(Int(editor?.project.duration ?? 0))යි.", "Done. It's \(Int(editor?.project.duration ?? 0)) seconds now.") } } catch { vlog = was; problem = error.localizedDescription }
        }
    }
    func say(_ s: String) async -> [VlogChange]? {
        let s = s.trimmingCharacters(in: .whitespacesAndNewlines); guard !s.isEmpty, !thinking else { return nil }
        thinking = true; defer { thinking = false }
        do { let c = try await VlogChange.plan(s); if c.isEmpty { note = L("ඒක තේරුණේ නැහැ. වෙන විදියකට කියලා බලන්න.", "I didn't get that. Try saying it another way.") }; return c } catch { problem = error.localizedDescription; return nil }
    }
    func undo() { guard let v = past.popLast(), !thinking else { return }; vlog = v; do { try lay(); note = nil } catch { problem = error.localizedDescription } }
    func newSong(_ s: Song) { thinking = true; Task { defer { thinking = false }; let was = vlog; do { try await use(s); try lay(); past.append(was) } catch { vlog = was; problem = error.localizedDescription } } }
    /// A vlog made before, opened again to change it.
    func open(_ x: UUID) {
        guard let v = Vlog.read(x), let p = Store.all().first(where: { $0.id == x }) else { problem = Store.ImportError.unreadable.localizedDescription; return }
        vlog = v; kept = true; editors = [Editor(p)]; step = .review
        if p.clips.map(\.sourceStart) != v.project(x, p.aspect, name: p.name).clips.map(\.sourceStart) { note = L("මෙතනින් වෙනසක් කළොත් editor එකේ කරපු වෙනස්කම් නැති වෙනවා.", "A change made here replaces what you changed in the editor.") }
    }
    func set(_ f: (inout Vlog.Options) -> Void) { touched = true; f(&vlog.options) }
    func cancel() { work?.cancel() }
    func close() { work?.cancel(); watching?.cancel(); for e in editors { e.close() }; if !kept { Store.delete(id) } }
}

struct VlogView: View {
    var open: UUID?
    @EnvironmentObject var r: Router
    @StateObject private var m = VlogMaker()
    @State private var items: [PhotosPickerItem] = []
    @State private var extra = ""
    @State private var choosing = false
    @State private var exporting = false
    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: "Vlog") { if m.step == .review, !m.past.isEmpty { Button { m.undo() } label: { Image(systemName: "arrow.uturn.backward").font(.system(size: 16, weight: .medium)).frame(width: 44, height: 44) }.disabled(m.thinking).accessibilityLabel("Undo").accessibilityIdentifier("vlogUndo") } }
            switch m.step {
            case .pick: pick
            case .ask(let n): ask(n)
            case .making: making
            case .review: if let e = m.editor { VlogReview(m: m, e: e, song: { choosing = true }, export: { exporting = true }, edit: { let p = e.project; e.saveNow(); for x in m.editors { x.sleep() }; r.launch(p) }).id(e.project.id) }
            }
        }.background(Theme.base.ignoresSafeArea()).foregroundStyle(Theme.text).errorAlert($m.problem)
        .sheet(isPresented: $choosing) { NavigationStack { MusicList { s in choosing = false; if m.step == .review { m.newSong(s) } else { m.set { $0.music = 0.8 }; Task { do { try await m.use(s) } catch { m.problem = error.localizedDescription } } } }.padding(.top, 8).background(Theme.surface.ignoresSafeArea()).foregroundStyle(Theme.text).navigationTitle("Music").navigationBarTitleDisplayMode(.inline) }.preferredColorScheme(.dark) }
        .sheet(isPresented: $exporting) { if let e = m.editor { ExportView(project: e.project) } }
        .onChange(of: items) { _, l in if !l.isEmpty { m.take(l) } }
        .onAppear { if let open, m.editors.isEmpty { m.open(open) } else if Demo.vlog, m.step == .pick { Task { if let l = await Demo.day(into: m.id) { m.begin(l) } } } }
        .onDisappear { m.close(); r.reload() }
    }
    private var pick: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Text(L("දවසේ clips ඔක්කොම දාන්න", "Put in all of the day's clips")).font(.system(size: 28, weight: .bold)).tracking(-0.4).fixedSize(horizontal: false, vertical: true)
            Text(L("හොඳම තැන් තෝරලා, සින්දුවට කපලා, ලෑස්ති vlog එකක් හදනවා. ඊට පස්සේ ඔයා කියන විදියට වෙනස් කරනවා.", "SwiftCut picks the best moments, cuts them to music and gives you a finished vlog. Then you say what to change.")).font(.system(size: 16)).foregroundStyle(Theme.quiet).lineSpacing(4)
            Spacer()
            PhotosPicker(selection: $items, maxSelectionCount: 60, selectionBehavior: .ordered, matching: .any(of: [.videos, .images])) { Text(L("Clips තෝරන්න", "Choose clips")).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 50).background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous)) }.accessibilityIdentifier("vlogPick")
            Text(L("වීඩියෝ සහ ෆොටෝ 2ත් 60ත් අතර. ඒවා බලන්නේ මේ ෆෝන් එක ඇතුළෙම.", "2 to 60 videos and photos. They are watched on this phone only.")).font(.system(size: 13)).foregroundStyle(Theme.quiet)
        }.padding(22)
    }
    private var making: some View {
        VStack(spacing: 18) {
            Spacer(); Text("\(Int(m.value * 100))%").font(.system(size: 54, weight: .semibold).monospacedDigit()); ProgressView(value: min(1, max(0, m.value))).tint(Theme.accent); Text(m.doing).font(.system(size: 15)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center); Spacer()
            Button(L("නවත්තන්න", "Cancel")) { m.cancel() }.buttonStyle(BigButton(fill: Theme.raised, ink: Theme.text))
        }.padding(22)
    }

    // MARK: the questions, one at a time
    private func ask(_ n: Int) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) { ForEach(0..<VlogMaker.questions, id: \.self) { i in Capsule().fill(i <= n ? Color.white : Theme.raised).frame(height: 3) } }.padding(.horizontal, 22).padding(.top, 4).accessibilityElement().accessibilityLabel(L("ප්‍රශ්න \(VlogMaker.questions)න් \(n + 1)", "Question \(n + 1) of \(VlogMaker.questions)"))
            ScrollView { VStack(alignment: .leading, spacing: 20) { question(n) }.padding(22).frame(maxWidth: .infinity, alignment: .leading) }.scrollDismissesKeyboard(.interactively)
            if !m.ready { HStack(spacing: 9) { ProgressView().controlSize(.small); Text(L("Clips \(m.total)න් \(m.watched)ක් බැලුවා", "Watched \(m.watched) of \(m.total) clips")).font(.system(size: 13).monospacedDigit()).foregroundStyle(Theme.quiet) }.padding(.bottom, 10) }
            HStack(spacing: 10) {
                if n > 0 { Button { m.step = .ask(n - 1) } label: { Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold)).frame(width: 52, height: 50).background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous)) }.accessibilityLabel(L("ආපස්සට", "Back")) }
                Button(n == VlogMaker.questions - 1 ? L("Vlog එක හදන්න", "Make the vlog") : L("ඊළඟට", "Next")) { Haptic.select(); if n == VlogMaker.questions - 1 { m.make(extra: extra) } else { m.step = .ask(n + 1) } }.buttonStyle(BigButton()).accessibilityIdentifier("vlogNext")
            }.padding(.horizontal, 22).padding(.bottom, 12)
        }
    }
    private func title(_ s: String, _ d: String? = nil) -> some View { VStack(alignment: .leading, spacing: 8) { Text(s).font(.system(size: 26, weight: .bold)).tracking(-0.3).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader); if let d { Text(d).font(.system(size: 15)).foregroundStyle(Theme.quiet).lineSpacing(3).fixedSize(horizontal: false, vertical: true) } } }
    @ViewBuilder private func question(_ n: Int) -> some View {
        let o = m.vlog.options
        switch n {
        case 0:
            title(L("කොච්චර දිග වීඩියෝ එකක්ද ඕන?", "How long should it be?"), L("Clips \(m.total)ක් දැම්මා. Reels සහ TikTok වලට විනාඩියක් හොඳයි, YouTube වලට 3 හෝ වැඩි.", "You added \(m.total) clips. A minute suits Reels and TikTok; three or more suits YouTube."))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 10)], spacing: 10) { ForEach(VlogMaker.lengths, id: \.self) { s in card(on: o.length == s, height: 64, { m.set { $0.length = s } }) { Text(timecode(s)).font(.system(size: 20, weight: .semibold).monospacedDigit()) } } }
        case 1:
            title(L("මොන හැඩයද?", "Which shape?"), L("දෙකම තේරුවොත් එකම vlog එක projects දෙකක් විදියට හැදෙනවා.", "Choose both to get the same vlog as two projects."))
            HStack(spacing: 10) { form([.tall], "9:16", "Reels, TikTok"); form([.wide], "16:9", "YouTube"); form([.tall, .wide], L("දෙකම", "Both"), "") }
        case 2:
            title(L("මොන වගේ එකක්ද?", "What kind of vlog?"))
            VStack(spacing: 10) { ForEach(Vlog.Style.allCases) { s in card(on: o.style == s, height: 72, { m.set { $0.style = s } }) { HStack(spacing: 14) { Image(systemName: s.icon).font(.system(size: 20)).frame(width: 28); VStack(alignment: .leading, spacing: 3) { Text(s.name).font(.system(size: 17, weight: .semibold)); Text(s.about).font(.system(size: 13)).opacity(0.7).multilineTextAlignment(.leading) }; Spacer(minLength: 0) }.padding(.horizontal, 16) } } }
        case 3:
            title(L("කතාව සහ subtitles", "Talking and subtitles"), heard)
            VStack(spacing: 0) {
                row(L("කතා කරන කොටස් තියාගන්න", "Keep the talking"), Binding(get: { o.talk }, set: { v in m.set { $0.talk = v } }))
                row(L("Subtitles දාන්න", "Add subtitles"), Binding(get: { o.subtitles }, set: { v in m.set { $0.subtitles = v } }), id: "vlogSubtitles")
                row(L("වටපිටාවේ සද්දය හීනියට", "A little of the real sound"), Binding(get: { o.ambient }, set: { v in m.set { $0.ambient = v } }))
            }.padding(.horizontal, 14).card()
            if o.subtitles { Text(L("කතා කරන භාෂාව", "The language spoken")).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.quiet); Strip(Captions.Language.allCases, now: Captions.Language(rawValue: o.language), name: \.name) { l in m.set { $0.language = l.rawValue } }.padding(.horizontal, -18) }
        case 4:
            title(L("සින්දුවක් සහ effects", "Music and effects"))
            VStack(spacing: 10) {
                card(on: o.music > 0 && m.vlog.song == nil, height: 58, { m.vlog.song = nil; m.vlog.map = nil; m.set { $0.music = 0.8 } }) { choice("wand.and.stars", L("SwiftCut තෝරයි", "SwiftCut chooses"), Music.title(o.style.song)) }
                card(on: o.music > 0 && m.vlog.song != nil, height: 58, { choosing = true }) { choice("music.note", L("මම තෝරනවා", "I'll choose"), m.vlog.song?.name ?? L("Library එකෙන් හෝ ඔයාගේ එකක්", "From the library or your own")) }
                card(on: o.music <= 0, height: 58, { m.set { $0.music = 0 } }) { choice("speaker.slash", L("සින්දුවක් එපා", "No music"), "") }
            }
            Text("Slow motion").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.quiet)
            Strip(Vlog.Slow.allCases, now: o.slow, name: { $0 == .none ? L("එපා", "None") : $0 == .some ? L("ටිකක්", "Some") : L("ගොඩක්", "A lot") }) { s in m.set { $0.slow = s } }.padding(.horizontal, -18)
            VStack(spacing: 0) { row(L("Zoom, blur, transitions සහ effects", "Zooms, blur, transitions and effects"), Binding(get: { o.effects }, set: { v in m.set { $0.effects = v } })) }.padding(.horizontal, 14).card()
        default:
            title(L("අන්තිම විස්තර ටික", "The last details"), L("මේවා හිස්ව තියන්නත් පුළුවන්.", "You can leave these empty."))
            field(L("නම, උදා: නුවරඑළියේ දවසක්", "Title, such as A day in Ella"), Binding(get: { m.vlog.options.title }, set: { v in m.set { $0.title = String(v.prefix(80)) } }), "vlogTitle")
            field(L("තැන හෝ දිනය", "Place or date"), Binding(get: { m.vlog.options.place }, set: { v in m.set { $0.place = String(v.prefix(80)) } }), "vlogPlace")
            field(L("අන්තිමට පෙන්න දේ, උදා: ස්තූතියි", "Closing words, such as Thanks for watching"), Binding(get: { m.vlog.options.ending }, set: { v in m.set { $0.ending = String(v.prefix(80)) } }), "vlogEnding")
            field(L("තව මොනවා හරි කියන්න තියෙනවද?", "Anything else I should know?"), $extra, "vlogExtra")
            VStack(spacing: 0) { row(L("Film කරපු වෙලාවේ පිළිවෙළට", "In the order they were filmed"), Binding(get: { m.vlog.options.byTime }, set: { v in m.set { $0.byTime = v } })) }.padding(.horizontal, 14).card()
        }
    }
    private var heard: String {
        if !m.ready { return L("Clips තාම අහනවා. දැන්ම තෝරන්න පුළුවන්.", "The clips are still being listened to. You can choose already.") }
        let n = m.vlog.shots.filter { !$0.talk.isEmpty }.count
        return n == 0 ? L("මේ clips වල කතාවක් ඇහුණේ නැහැ.", "Nobody seems to talk in these clips.") : L("කතා කරන clips \(n)ක් තියෙනවා.", "Someone talks in \(n) of the clips.")
    }
    private func card<V: View>(on: Bool, height: CGFloat, _ act: @escaping () -> Void, @ViewBuilder _ v: () -> V) -> some View { Button { Haptic.select(); act() } label: { v().frame(maxWidth: .infinity, minHeight: height).foregroundStyle(on ? Theme.ink : Theme.text).background(on ? Color.white : Theme.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous)) }.buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : []) }
    private func form(_ s: [Aspect], _ n: String, _ d: String) -> some View {
        let on = m.vlog.options.shapes == s
        return card(on: on, height: 168, { m.set { $0.shapes = s } }) { VStack(spacing: 10) { HStack(spacing: 6) { ForEach(s, id: \.self) { a in RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(lineWidth: 2.5).frame(width: a == .tall ? 32 : s.count > 1 ? 46 : 62, height: a == .tall ? 57 : s.count > 1 ? 26 : 35) } }.frame(height: 62); Text(n).font(.system(size: 17, weight: .semibold)); Text(d).font(.system(size: 12)).opacity(0.7).lineLimit(1).minimumScaleFactor(0.8) }.padding(.horizontal, 6) }.accessibilityLabel(n)
    }
    private func choice(_ i: String, _ n: String, _ d: String) -> some View { HStack(spacing: 13) { Image(systemName: i).font(.system(size: 17)).frame(width: 26); Text(n).font(.system(size: 16, weight: .medium)); Spacer(); Text(d).font(.system(size: 13)).opacity(0.65).lineLimit(1) }.padding(.horizontal, 16) }
    private func row(_ n: String, _ b: Binding<Bool>, id: String = "") -> some View { Toggle(n, isOn: b).font(.system(size: 16)).tint(Theme.accent).frame(minHeight: 54).accessibilityIdentifier(id) }
    private func field(_ hint: String, _ b: Binding<String>, _ id: String) -> some View { TextField(hint, text: b).font(.system(size: 16)).padding(.horizontal, 15).frame(height: 52).background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous)).accessibilityIdentifier(id) }
}

/// The finished vlog, its shots by number, and a place to say what should be different.
private struct VlogReview: View {
    @ObservedObject var m: VlogMaker
    @ObservedObject var e: Editor
    let song: () -> Void, export: () -> Void, edit: () -> Void
    @StateObject private var mic = Dictation()
    @FocusState private var typing: Bool
    @State private var text = ""
    @State private var pick: UUID?
    private var ideas: [(String, [VlogChange])] { [
        (L("වෙන version එකක්", "Another version"), [.again]), (L("කෙටි කරන්න", "Shorter"), [.shorter]), (L("දික් කරන්න", "Longer"), [.longer]), (L("ඉක්මන් cuts", "Quicker cuts"), [.faster]), (L("සන්සුන්ව", "Calmer"), [.calmer]),
        (L("Slow motion වැඩියෙන්", "More slow motion"), [.slow(.much)]), (L("සින්දුව අඩු", "Quieter music"), [.music(0.35)]), (m.vlog.options.subtitles ? L("Subtitles එපා", "No subtitles") : L("Subtitles දාන්න", "Subtitles"), [.captions(!m.vlog.options.subtitles)]), (m.vlog.options.effects ? L("Effects එපා", "No effects") : L("Effects දාන්න", "Effects"), [.effects(!m.vlog.options.effects)])] }
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Screen(player: e.player, fit: true).aspectRatio(e.project.aspect.size.width / e.project.aspect.size.height, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)).onTapGesture { e.toggle() }.accessibilityElement().accessibilityLabel(e.playing ? L("නවත්තන්න", "Pause") : L("Play කරන්න", "Play")).accessibilityAddTraits(.isButton).accessibilityIdentifier("vlogPlay")
                if !e.playing { Image(systemName: "play.fill").font(.system(size: 26)).frame(width: 62, height: 62).background(.black.opacity(0.45), in: Circle()).allowsHitTesting(false) }
                if m.thinking { ProgressView().controlSize(.large).tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity).background(.black.opacity(0.5)) }
            }.padding(.horizontal, 18).frame(maxHeight: .infinity)
            Line(e: e, clock: e.clock)
            if m.editors.count > 1 { Strip(Array(m.editors.indices), now: m.shape, name: { m.editors[$0].project.aspect.rawValue }) { m.show($0) }.padding(.bottom, 6) }
            if let n = m.note { Text(n).font(.system(size: 13)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center).padding(.horizontal, 18).padding(.bottom, 6).accessibilityIdentifier("vlogNote") }
            if !typing { board }
            HStack(spacing: 8) {
                TextField(L("මොනවද වෙනස් වෙන්න ඕන?", "What should be different?"), text: $text).font(.system(size: 16)).focused($typing).submitLabel(.send).onSubmit { send(text) }.padding(.horizontal, 14).frame(height: 46).background(Theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous)).accessibilityIdentifier("vlogAsk")
                Button { if text.isEmpty { Task { if mic.on { if let s = await mic.stop(e) { text = s; send(s) } } else { await mic.start(e) } } } else { send(text) } } label: { Group { if mic.working { ProgressView().tint(.white) } else { Image(systemName: text.isEmpty ? (mic.on ? "stop.fill" : "mic.fill") : "arrow.up").font(.system(size: 17, weight: .semibold)) } }.foregroundStyle(.white).frame(width: 46, height: 46).background(mic.on ? Color.red : Theme.accent, in: RoundedRectangle(cornerRadius: 11, style: .continuous)) }.buttonStyle(Press()).disabled(m.thinking || mic.working).accessibilityLabel(text.isEmpty ? L("කතා කරන්න", "Speak") : L("කරන්න", "Do it"))
            }.padding(.horizontal, 18).padding(.top, 10)
            ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 7) {
                ForEach(ideas, id: \.0) { i in Button { Haptic.select(); m.change(i.1) } label: { chip(i.0) }.buttonStyle(Press()) }
                Button { song() } label: { chip(L("වෙන සින්දුවක්", "Another song")) }.buttonStyle(Press())
            }.padding(.horizontal, 18) }.frame(height: 50).disabled(m.thinking)
            if !typing { HStack(spacing: 10) {
                Button("Editor", action: edit).buttonStyle(BigButton(fill: Theme.raised, ink: Theme.text)).accessibilityIdentifier("vlogEdit")
                Button("Export") { e.pause(); e.saveNow(); export() }.buttonStyle(BigButton()).accessibilityIdentifier("vlogExport")
            }.padding(.horizontal, 18).padding(.bottom, 10).disabled(m.thinking) }
        }.task { try? await Task.sleep(nanoseconds: 250_000_000); e.repaint() }.onChange(of: typing) { _, v in if v { e.pause() } }.onDisappear { e.pause(); if mic.on { Task { _ = await mic.stop(e) } } }
    }
    private func chip(_ s: String) -> some View { Text(s).font(.system(size: 13, weight: .medium)).padding(.horizontal, 13).frame(height: 36).background(Theme.raised, in: Capsule()).foregroundStyle(Theme.text) }
    private func send(_ s: String) { typing = false; Task { guard let c = await m.say(s), !c.isEmpty else { return }; text = ""; if c.contains(.newSong) { song(); let rest = c.filter { $0 != .newSong }; m.change(rest) } else { m.change(c) } } }
    private var board: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) { LazyHStack(spacing: 6) { ForEach(Array(m.vlog.cuts.enumerated()), id: \.element.id) { i, c in
                Button { Haptic.select(); pick = pick == c.id ? nil : c.id; e.pause(); if e.project.layout.indices.contains(i) { e.seek(e.project.layout[i].start + 0.3) } } label: { Tile(n: i + 1, cut: c, shot: m.vlog.shots[c.moment.shot], id: e.project.id, on: pick == c.id) }.buttonStyle(Press())
            } }.padding(.horizontal, 18) }.frame(height: 66)
            if let i = m.vlog.cuts.firstIndex(where: { $0.id == pick }) { HStack(spacing: 7) {
                act(L("වෙන එකක්", "Another"), "arrow.triangle.2.circlepath", .swap(i + 1), "vlogSwap"); if m.vlog.cuts[i].kind != .talk { act(L("දික් කරන්න", "Longer"), "arrow.left.and.right", .hold(i + 1), "vlogHold") }; act(L("අයින් කරන්න", "Remove"), "trash", .drop(i + 1), "vlogDrop")
            }.padding(.horizontal, 18) }
        }.disabled(m.thinking)
    }
    private func act(_ n: String, _ i: String, _ c: VlogChange, _ id: String) -> some View { Button { m.change([c]) } label: { Label(n, systemImage: i).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, minHeight: 40).background(Theme.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous)) }.buttonStyle(Press()).accessibilityIdentifier(id) }
    private struct Line: View {
        @ObservedObject var e: Editor; @ObservedObject var clock: Clock
        var body: some View { HStack(spacing: 12) { Text(timecode(clock.t)); Slider(value: Binding(get: { min(clock.t, e.project.duration) }, set: { e.pause(); e.seek($0) }), in: 0...max(0.1, e.project.duration)).tint(.white).accessibilityLabel(L("වෙලාව", "Time")); Text(timecode(e.project.duration)).foregroundStyle(Theme.quiet) }.font(.system(size: 12, weight: .medium).monospacedDigit()).padding(.horizontal, 18).frame(height: 44) }
    }
    private struct Tile: View {
        let n: Int, cut: Vlog.Cut, shot: Vlog.Shot, id: UUID, on: Bool
        @State private var img: UIImage?
        var body: some View {
            Theme.raised.overlay { if let img { Image(uiImage: img).resizable().scaledToFill() } }.frame(width: 60, height: 62).overlay(alignment: .bottomLeading) { Text("\(n)").font(.system(size: 12, weight: .bold).monospacedDigit()).padding(.horizontal, 5).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 4)).padding(4) }
                .overlay(alignment: .topTrailing) { if cut.kind == .talk || cut.speed < 1 { Image(systemName: cut.kind == .talk ? "waveform" : "tortoise.fill").font(.system(size: 9, weight: .bold)).padding(4).background(.black.opacity(0.6), in: Circle()).padding(3) } }
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous)).overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.white, lineWidth: on ? 2.5 : 0) }
                .task(id: cut.moment.from) { img = await Thumbs.shared.image(Store.url(id, shot.media.file), kind: shot.media.kind, at: cut.moment.from + 0.2) }
                .accessibilityElement().accessibilityLabel(L("\(n) වෙනි clip එක", "Clip \(n)") + (cut.kind == .talk ? L(", කතාව", ", talking") : "")).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        }
    }
}
