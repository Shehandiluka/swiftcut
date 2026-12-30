import PhotosUI
import SwiftUI

struct TemplatesView: View {
    @EnvironmentObject var r: Router
    @ObservedObject private var hearts = Favourites.shared
    @ObservedObject private var gallery = Gallery.shared
    @StateObject private var library = LibraryStore()
    @State private var own: [Template] = []
    @State private var group = "All"
    @State private var found: [Template] = []
    @State private var next: String?
    @State private var learn = false
    @State private var asking = false
    @State private var code = ""
    @State private var deleting: Template?
    @State private var problem: String?
    @State private var copied = false

    private var groups: [String] { let base = BuiltIn.groups.map(\.0); let m = MotionTemplates.groups.filter { !base.contains($0) }; return m + base + Library.shared.groups.subtracting(base + m).sorted() }
    private var strip: [String] { ["All"] + (own.isEmpty ? [] : ["Mine"]) + (hearts.all(.template).isEmpty ? [] : ["♥"]) + groups + (gallery.open ? Gallery.categories.map { "#" + $0 } : []) }
    private var query: String { r.find.hasPrefix("#") ? "" : r.find.trimmingCharacters(in: .whitespaces).lowercased() }
    /// Which shelf a category from the first screen means when there is no gallery to ask.
    private static let near = ["romantic": "Love", "wedding": "Love", "birthday": "Festive", "travel": "Travel", "cinematic": "Cinematic", "sinhala": "Festive", "family": "Life", "social": "Energy", "reels": "Energy", "tiktok": "Energy", "shorts": "Energy", "slideshow": "Love"]
    private var shown: [Template] {
        let all = own + MotionTemplates.all + library.templates + BuiltIn.all
        if !query.isEmpty { return all.filter { t in t.name.lowercased().holds(query) || t.texts.contains { $0.text.lowercased().holds(query) } || (library.group[t.id] ?? "").lowercased().holds(query) } + found }
        if group == "Mine" { return own }
        if group == "♥" { let l = hearts.all(.template); return (all + found).filter { l.contains($0.id.uuidString) } }
        if group.hasPrefix("#") { return found }
        if group == "All" { return all }
        let g = BuiltIn.groups.first { $0.0 == group }?.1 ?? []; return MotionTemplates.all.filter { MotionTemplates.group[$0.id] == group } + library.templates.filter { library.group[$0.id] == group } + BuiltIn.all.filter { g.contains($0.name) }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Title("Templates"); Spacer()
                    Button { r.cover = .feed } label: { Image(systemName: "play.square.stack").font(.system(size: 18, weight: .semibold)).frame(width: 44, height: 44) }.accessibilityLabel(L("Feed එක බලන්න", "Watch the feed")).accessibilityIdentifier("feed")
                    if gallery.open { Button { asking = true } label: { Image(systemName: "number").font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44) }.accessibilityLabel(L("Template code එකක් දාන්න", "Enter a template code")) }
                    Button { learn = true } label: { Label("From a video", systemImage: "waveform.badge.magnifyingglass").font(.system(size: 13, weight: .semibold)).lineLimit(1).fixedSize().foregroundStyle(Theme.ink).padding(.horizontal, 13).frame(height: 34).background(.white, in: Capsule()) }.buttonStyle(Press())
                }.padding(.horizontal, 18).frame(height: 50)
                FindField(text: Binding(get: { r.find.hasPrefix("#") ? "" : r.find }, set: { r.find = $0 }), hint: L("නමකින් හෝ අදහසකින් හොයන්න", "Search by name or idea"), id: "templateSearch").padding(.horizontal, 18)
                if let s = r.carried { HStack(spacing: 10) { Image(systemName: "music.note"); Text(L("\(s.name): දැන් template එකක් තෝරන්න. මේ සින්දුවේ beat එකට හැදෙනවා.", "\(s.name): now pick a template. It will follow this song's beat.")).font(.system(size: 13, weight: .medium)).lineLimit(3); Spacer(minLength: 4); Button { r.carried = nil } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).frame(width: 40, height: 40) }.accessibilityLabel(L("සින්දුව අයින් කරන්න", "Remove the song")) }.padding(.leading, 14).background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous)).padding(.horizontal, 18) }
                if query.isEmpty { Strip(strip, now: group, name: { $0.hasPrefix("#") ? Gallery.title(String($0.dropFirst())) : $0 }) { group = $0 } }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 20) {
                    ForEach(shown) { t in
                        Button { r.cover = .template(t) } label: { TemplateCard(t: t) }.buttonStyle(Press()).contextMenu { if own.contains(t) {
                            Button { link(t) } label: { Label("Copy link", systemImage: "link") }
                            if let u = TemplateStore.shareable(t) { ShareLink(item: u) { Label("Share", systemImage: "square.and.arrow.up") } }
                            Button(role: .destructive) { deleting = t } label: { Label("Delete", systemImage: "trash") }
                        } }
                    }
                }.padding(.horizontal, 18)
                if shown.isEmpty, !library.loading { Empty(icon: "rectangle.stack", text: query.isEmpty ? L("මේ කොටසේ තාම templates නැහැ.", "No templates here yet.") : L("ඒ වගේ template එකක් නැහැ. වෙන වචනයක් බලන්න.", "No template matches that. Try another word.")) }
                if let n = next { Button(L("තව", "Load more")) { Task { await seek(after: n) } }.buttonStyle(BigButton(fill: Theme.raised, ink: Theme.text)).padding(.horizontal, 18) }
                if library.loading { ProgressView().tint(.white).frame(maxWidth: .infinity) }
            }.padding(.bottom, 30)
        }.background(Theme.base.ignoresSafeArea()).foregroundStyle(Theme.text)
        .onAppear { own = TemplateStore.all(); if r.find.hasPrefix("#") { let c = String(r.find.dropFirst()); group = gallery.open ? r.find : TemplatesView.near[c] ?? "All"; r.find = "" } }
        .task { await library.load() }.task(id: group + "|" + query) { try? await Task.sleep(nanoseconds: 350_000_000); if !Task.isCancelled { await seek(after: nil) } }
        .refreshable { await library.load(force: true); own = TemplateStore.all() }.errorAlert($problem)
        .overlay(alignment: .bottom) { if copied { Text(L("Link එක copy වුණා. WhatsApp එකේ paste කරන්න.", "Link copied. Paste it anywhere.")).font(.system(size: 13, weight: .medium)).padding(.horizontal, 16).padding(.vertical, 11).background(.ultraThinMaterial, in: Capsule()).padding(.bottom, 14).task { try? await Task.sleep(nanoseconds: 2_200_000_000); withAnimation { copied = false } } } }
        .sheet(isPresented: $learn) { LearnView { t in learn = false; own = TemplateStore.all(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { r.cover = .template(t) } } }
        .alert(L("Template code එක", "Template code"), isPresented: $asking) { TextField("12345", text: $code).keyboardType(.numberPad); Button(L("අරින්න", "Open")) { let c = code; code = ""; Task { await r.code(c) } }; Button(L("එපා", "Cancel"), role: .cancel) { code = "" } } message: { Text(L("වීඩියෝ එකේ තියෙන අංක 5 දාන්න.", "Type the 5 digits shown on the video.")) }
        .confirmationDialog(L("මේ template එක මකන්නද?", "Delete this template?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { t in Button("Delete", role: .destructive) { TemplateStore.delete(t); own = TemplateStore.all() } }
    }
    private func seek(after: String?) async {
        if after == nil { found = []; next = nil }
        guard gallery.open, group.hasPrefix("#") || !query.isEmpty else { return }
        if let p = try? await gallery.browse(sort: "trending", category: query.isEmpty ? String(group.dropFirst()) : nil, find: query.isEmpty ? nil : query, after: after) { found += p.items.compactMap(\.ready); next = p.next }
    }
    private func link(_ t: Template) { do { UIPasteboard.general.url = try TemplateLink.make(t); Haptic.snap(); copied = true } catch { problem = error.localizedDescription } }
}

/// One template: how it moves, what it needs, whose it is, and using it.
struct TemplateDetail: View {
    let t: Template
    @EnvironmentObject var r: Router
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var shop = Shop.shared
    @State private var items: [PhotosPickerItem] = []
    @State private var step: Int?
    @State private var song: Song?
    @State private var choosing = false
    @State private var match = true
    @State private var words = ""
    @State private var stars = 0
    @State private var said: String?
    @State private var blocking = false
    @State private var problem: String?
    private var library: String? { t.sounds?.first?.id ?? t.music }
    var body: some View {
        VStack(spacing: 14) {
            PageBar(title: t.name) { HStack(spacing: 0) { Heart(kind: .template, id: t.id.uuidString, code: t.code); menu } }
            TemplateMotion(t: t, large: true).aspectRatio(t.aspect.size.width / t.aspect.size.height, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)).overlay(alignment: .topLeading) { if t.premium == true { Text("Premium").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.ink).padding(.horizontal, 9).padding(.vertical, 4).background(Color(UIColor(hex: "FFD84D")), in: Capsule()).padding(12) } }.frame(maxHeight: .infinity)
            VStack(spacing: 5) {
                Text("\(t.places) \(t.places == 1 ? "clip" : "clips") · \(timecode(t.length)) · \(t.aspect.rawValue)").font(.system(size: 14, weight: .medium).monospacedDigit())
                if let c = t.creator { Button { r.cover = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { r.cover = .creator(c) } } label: { Text("@" + c).font(.system(size: 13)).foregroundStyle(Theme.quiet) }.frame(minHeight: 28) }
                if let n = t.note, !n.isEmpty { Text(n).font(.system(size: 13)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center).lineLimit(3) }
            }.padding(.horizontal, 24)
            VStack(spacing: 10) {
                Button { choosing = true } label: { HStack(spacing: 10) { Image(systemName: "music.note"); Text(song?.name ?? library.map(Music.title) ?? (t.sound != nil ? L("මේකේම සද්දය", "Its own sound") : L("Music නැහැ", "No music"))).lineLimit(1); Spacer(); Text(L("මාරු කරන්න", "Change")).foregroundStyle(Theme.quiet) }.font(.system(size: 14, weight: .medium)).padding(.horizontal, 14).frame(minHeight: 46).background(Theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous)) }.buttonStyle(Press())
                if song == nil, MotionTemplates.moody.contains(t.id) { TextField(L("සින්දුවේ වචන, ඕන නම් (එකින් එක පේනවා)", "Words to show one by one, if you like"), text: $words, axis: .vertical).lineLimit(1...3).font(.system(size: 14)).padding(12).background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous)).accessibilityIdentifier("templateWords") }
                if song != nil, MotionTemplates.group[t.id] == nil { Toggle(L("Cuts මේ සින්දුවේ beat එකට ගන්න", "Move the cuts to this song's beat"), isOn: $match).font(.system(size: 14)).tint(Theme.accent).padding(.horizontal, 4) }
                if t.premium == true, !shop.premium { Button(L("Premium එකෙන් අරින්න", "Unlock with Premium")) { r.cover = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { r.cover = .premium } }.buttonStyle(BigButton()) }
                else if let s = song, MotionTemplates.group[t.id] != nil { Button(L("මේ සින්දුවට හදන්න", "Make it for this song")) { r.like = t; r.carried = s; r.cover = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { r.cover = .beats } }.buttonStyle(BigButton()).accessibilityIdentifier("songTemplate") }
                else { PhotosPicker(selection: $items, maxSelectionCount: MotionTemplates.single.contains(t.id) ? 1 : t.places, selectionBehavior: .ordered, matching: .any(of: [.videos, .images])) { Text("Use template").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 50).background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous)) }.accessibilityIdentifier("useTemplate") }
                Text(MotionTemplates.single.contains(t.id) ? L("ෆොටෝ එකයි ඕන.", "One photo is all it needs.") : L("වීඩියෝ හෝ ෆොටෝ \(t.places)ක් දක්වා. අඩුවෙන් තේරුවොත් ඒවාම ආයෙත් පාවිච්චි වෙනවා.", "Up to \(t.places) videos or photos. If you choose fewer, they're used again.")).font(.system(size: 12)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center)
            }.padding(.horizontal, 18)
        }.padding(.bottom, 12).background(Theme.base.ignoresSafeArea()).foregroundStyle(Theme.text)
        .overlay { if let s = step { Busy(text: L("වීඩියෝ එක හදනවා", "Building your video"), value: Double(s) / Double(max(1, items.count))) } }
        .sheet(isPresented: $choosing) { NavigationStack { MusicList { song = $0; choosing = false }.padding(.top, 8).background(Theme.surface.ignoresSafeArea()).foregroundStyle(Theme.text).navigationTitle("Music").navigationBarTitleDisplayMode(.inline) }.presentationDetents([.large]).preferredColorScheme(.dark) }
        .errorAlert($problem)
        .alert(said ?? "", isPresented: Binding(get: { said != nil }, set: { if !$0 { said = nil } })) { Button("OK") {} }
        .confirmationDialog(L("@\(t.creator ?? "") block කරන්නද?", "Block @\(t.creator ?? "")?"), isPresented: $blocking, titleVisibility: .visible) { Button("Block", role: .destructive) { if let c = t.creator { Gallery.shared.block(c); dismiss() } } } message: { Text(L("එයාගේ templates ආයෙ පෙන්නන්නේ නැහැ. Profile → Privacy වලින් ආපහු ගන්න පුළුවන්.", "Their templates won't be shown again. You can undo this in Profile → Privacy.")) }
        .onChange(of: items) { _, l in if !l.isEmpty { make(l) } }.onAppear { if song == nil { song = r.carried } }
    }
    private var menu: some View {
        Menu {
            if let u = shareURL { ShareLink(item: u) { Label("Share", systemImage: "square.and.arrow.up") } }
            if let c = t.code {
                Button { UIPasteboard.general.string = c; said = L("Code \(c) copy වුණා", "Copied code \(c)") } label: { Label("Code \(c)", systemImage: "number") }
                Menu { ForEach(1...5, id: \.self) { n in Button(String(repeating: "★", count: n)) { rate(c, n) } } } label: { Label(L("Rate කරන්න", "Rate"), systemImage: "star") }
                Menu { ForEach([("spam", "Spam"), ("sexual", L("ලිංගික", "Sexual")), ("hate", L("වෛරී", "Hateful")), ("violence", L("ප්‍රචණ්ඩ", "Violent")), ("stolen", L("මගේ දෙයක් / copyright", "Mine, or copyright")), ("other", L("වෙන දෙයක්", "Something else"))], id: \.0) { k, n in Button(n) { report(c, k) } } } label: { Label(L("Report කරන්න", "Report"), systemImage: "flag") }
                if t.creator != nil { Button(role: .destructive) { blocking = true } label: { Label(L("Creator block කරන්න", "Block creator"), systemImage: "hand.raised") } }
            }
        } label: { Image(systemName: "ellipsis").font(.system(size: 16, weight: .medium)).frame(width: 44, height: 44) }.accessibilityLabel(L("තව", "More"))
    }
    private var shareURL: URL? { if let c = t.code { return Services.page("t/" + c) }; return try? TemplateLink.make(t) }
    private func rate(_ c: String, _ n: Int) { Task { do { try await Gallery.shared.rate(c, n); said = L("ස්තූතියි!", "Thank you!") } catch let e as API.Failure where e.status == 401 { problem = L("Rate කරන්න creator profile එකක් හෝ account එකක් ඕන. Profile වලින් හදන්න.", "Rating needs a creator profile or an account. Make one in Profile.") } catch { problem = error.localizedDescription } } }
    private func report(_ c: String, _ k: String) { Task { do { try await Gallery.shared.report(c, k); said = L("Report එක ගියා. අපි බලනවා.", "Reported. We'll look at it.") } catch { problem = error.localizedDescription } } }
    private func make(_ l: [PhotosPickerItem]) {
        step = 0; let s = song, sync = match
        Task {
            let id = UUID()
            do {
                let m = try await bring(l, into: id) { step = $0 }; var p = try await t.project(with: m, id: id, song: s?.url, songName: s?.name)
                if let s, let i = p.audios.indices.first {
                    p.audios[i].origin = s.origin; p.audios[i].library = s.library
                    if sync, let map = try? await BeatMap.of(Store.url(id, p.audios[i].file)) {
                        if let f = BeatSync.follow(p, t, map) { p = f.project; p.audios[i].sourceStart = min(f.from, max(0, p.audios[i].total - 1)); BeatSync.mark(&p.audios[i], map); p.audios[i].duration = min(p.audios[i].total - p.audios[i].sourceStart, p.mainEnd) } else {
                        // The template's own rhythm, counted in this song's beats.
                        let beat = 60 / max(40, map.tempo.bpm), from = map.beats.first(where: \.downbeat)?.t ?? 0; var at = 0.0
                        if map.isSure { let marks = p.clips.map { c -> Double in at += max(1, ((c.duration - c.transition.duration) / beat).rounded()) * beat; return at }; p = BeatSync.fit(p, marks: marks); p.audios[i].sourceStart = min(from, max(0, p.audios[i].total - 1)) }
                        BeatSync.mark(&p.audios[i], map); p.audios[i].duration = min(p.audios[i].total - p.audios[i].sourceStart, p.mainEnd)
                        } }
                }
                if !words.isEmpty, let a = p.audios.first, let map = try? await BeatMap.of(Store.url(id, a.file)), let x = SongTemplate.lyrics(words, map, songFrom: a.sourceStart, start: p.clips.first?.duration ?? 0, end: p.mainEnd - 0.4) { p.texts.append(x) }
                try Store.save(p); if let c = t.code { Task { await Gallery.shared.used(c) } }; step = nil; items = []; r.launch(p)
            } catch { Store.delete(id); problem = error.localizedDescription; step = nil; items = [] }
        }
    }
}

/// Saving a project as a template says beforehand what can't come along.
struct SaveTemplateView: View {
    let project: Project, done: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var gallery = Gallery.shared
    @State private var name = ""
    @State private var publishing: Template?
    @State private var problem: String?
    private var left: [String] { Template.left(project) }
    private var own: Bool { project.audios.contains { !$0.isVoice && $0.library == nil && $0.role != .effect } && !project.audios.contains { $0.library != nil } }
    var body: some View {
        NavigationStack {
            Form {
                Section { TextField(L("නම", "Name"), text: $name).accessibilityIdentifier("templateName") } footer: { Text(L("Clips \(project.clips.count + project.overlays.count)කට තැන්, ඒවායේ timing, effects, පාට, masks, keyframes සහ text ඔක්කොම යනවා. ඔයාගේ වීඩියෝ සහ ෆොටෝ යන්නේ නැහැ.", "Holds places for \(project.clips.count + project.overlays.count) clips with their timing, effects, colour, masks, keyframes and text. Your videos and photos aren't in it.")) }
                if !left.isEmpty { Section(L("Template එකට යන්නේ නැති දේවල්", "What stays behind")) { ForEach(left, id: \.self) { Label($0, systemImage: "minus.circle").foregroundStyle(Theme.quiet) } } }
                if own { Section { Label(L("ඔයා දාපු music එක මේ ෆෝන් එකේ template එකේ විතරයි. Share හෝ publish කරද්දී ඒක යන්නේ නැහැ.", "Your own music stays in the copy on this phone. It's left out when you share or publish."), systemImage: "music.note") } }
                Section { Button("Save") { save(false) }.accessibilityIdentifier("saveTemplate"); if gallery.open { Button(L("Save කරලා publish කරන්න…", "Save and publish…")) { save(true) } } }
            }.scrollContentBackground(.hidden).background(Theme.base).navigationTitle("Save as template").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("එපා", "Cancel")) { dismiss() } } }
            .navigationDestination(item: $publishing) { PublishView(t: $0) { c in dismiss(); done(L("Publish වුණා. Code එක \(c)", "Published. The code is \(c)")) } }
        }.tint(Theme.accent).preferredColorScheme(.dark).onAppear { if name.isEmpty { name = project.name } }.errorAlert($problem)
    }
    private func save(_ publish: Bool) {
        do { var t = try Template.from(project); let n = name.trimmingCharacters(in: .whitespaces); if !n.isEmpty { t.name = n }; try TemplateStore.save(t); if publish { publishing = t } else { dismiss(); done(L("Template එක Templates → Mine වල save වුණා", "Saved under Templates, in Mine")) } } catch { problem = error.localizedDescription }
    }
}
extension Template: Hashable { func hash(into h: inout Hasher) { h.combine(id) } }

struct PublishView: View {
    let t: Template, done: (String) -> Void
    @ObservedObject private var gallery = Gallery.shared
    @State private var about = ""
    @State private var tags: Set<String> = ["sinhala"]
    @State private var list = true
    @State private var handle = ""
    @State private var name = ""
    @State private var agreed = false
    @State private var over: String?
    @State private var working = false
    @State private var problem: String?
    /// The server checks this again; saying it here saves a trip.
    private var refused: [String] { let ids = (t.sounds ?? []).map(\.id) + (t.sounds == nil ? [t.music].compactMap { $0 } : []); return ids.filter { id in guard !Music.all.contains(where: { $0.id == id }) else { return false }; return Library.shared.song(id)?.license?.allows(.template) != true } }
    var body: some View {
        Form {
            if gallery.me == nil {
                Section { TextField("handle", text: $handle).textInputAutocapitalization(.never).autocorrectionDisabled(); TextField(L("පේන නම", "Shown name"), text: $name); Toggle(L("නීති වලට එකඟයි", "I agree to the rules"), isOn: $agreed); if let u = Services.page("terms") { Link(L("නීති කියවන්න", "Read the rules"), destination: u) } } header: { Text(L("Creator නම", "Creator name")) } footer: { Text(L("මේක හැමෝටම පේනවා.", "Everyone can see this.")) }
            }
            Section(L("විස්තරය", "About")) { TextField(L("මේක මොකටද හොඳ?", "What is it good for?"), text: $about, axis: .vertical).lineLimit(2...4) }
            Section(L("වර්ගය (3ක් දක්වා)", "Categories (up to 3)")) { Flow(spacing: 7) { ForEach(Gallery.categories, id: \.self) { c in let on = tags.contains(c); Button { if on { tags.remove(c) } else if tags.count < 3 { tags.insert(c) } } label: { Text(Gallery.title(c)).font(.system(size: 13, weight: .medium)).padding(.horizontal, 12).frame(height: 32).foregroundStyle(on ? Theme.ink : Theme.text).background(on ? Color.white : Theme.raised, in: Capsule()) }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []) } }.padding(.vertical, 4) }
            Section { Toggle(L("Templates අතරෙත් පෙන්නන්න", "Also show it among the templates"), isOn: $list) } footer: { Text(L("Code එක එවෙලේම වැඩ. හැමෝටම පෙන්නන්න කලින් අපේ කෙනෙක් බලනවා.", "The code works at once. A person checks it before it is shown to everyone.")) }
            if let me = gallery.me, !me.templates.isEmpty { Section { Picker(L("පරණ එකක අලුත් version එකක්", "New version of an old one"), selection: $over) { Text(L("නැහැ, අලුත් එකක්", "No, a new one")).tag(String?.none); ForEach(me.templates) { Text("\($0.name) · \($0.code)").tag(String?.some($0.code)) } } } }
            if t.sound != nil { Section { Label(L("ඔයා දාපු music එක publish වෙන්නේ නැහැ.", "Your own music isn't published."), systemImage: "music.note") } }
            if !refused.isEmpty { Section { Label(L("මේ music එක templates වල publish කරන්න අවසර නැහැ. වෙන එකක් දාන්න.", "This music may not be published in templates. Choose another."), systemImage: "exclamationmark.triangle").foregroundStyle(.orange) } }
            Section { Button { go() } label: { HStack { Text("Publish"); if working { Spacer(); ProgressView() } } }.disabled(working || !refused.isEmpty || (gallery.me == nil && (handle.count < 3 || name.isEmpty || !agreed))) }
        }.scrollContentBackground(.hidden).background(Theme.base).navigationTitle("Publish").navigationBarTitleDisplayMode(.inline).errorAlert($problem).task { await gallery.load() }
    }
    private func go() { working = true; Task { defer { working = false }; do { if gallery.me == nil { try await gallery.join(handle: handle, name: name) }; done(try await gallery.publish(t, about: about, categories: tags.sorted(), list: list, over: over)) } catch { problem = error.localizedDescription } } }
}

struct CreatorView: View {
    let handle: String
    @EnvironmentObject var r: Router
    @State private var page: CreatorPage?
    @State private var problem: String?
    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: "@" + handle) { if let u = Services.page("@" + handle) { ShareLink(item: u) { Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44) } } }
            ScrollView { if let p = page { VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) { Text(p.name).font(.system(size: 24, weight: .bold)); if let a = p.about, !a.isEmpty { Text(a).font(.system(size: 14)).foregroundStyle(Theme.quiet) }; Text(L("Templates \(p.templates.count)", "\(p.templates.count) templates") + (p.uses.map { " · " + L("\($0) වතාවක් පාවිච්චි කරලා", "used \($0) times") } ?? "")).font(.system(size: 13)).foregroundStyle(Theme.quiet) }.padding(.horizontal, 18)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 20) { ForEach(p.templates.compactMap(\.ready)) { t in Button { r.cover = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { r.cover = .template(t) } } label: { TemplateCard(t: t) }.buttonStyle(Press()) } }.padding(.horizontal, 18)
            }.padding(.vertical, 12) } else if problem == nil { ProgressView().tint(.white).padding(40) } }
        }.background(Theme.base.ignoresSafeArea()).foregroundStyle(Theme.text).task { do { page = try await Gallery.shared.creator(handle) } catch { problem = error.localizedDescription } }.errorAlert($problem)
    }
}
