import SwiftUI

/// The first screen: start something, go on with something, or find an idea.
struct HomeView: View {
    @EnvironmentObject var r: Router
    @ObservedObject private var gallery = Gallery.shared
    @ObservedObject private var hearts = Favourites.shared
    @ObservedObject private var exports = ExportCenter.shared
    @StateObject private var library = LibraryStore()
    @State private var find = ""
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack { Text("SwiftCut").font(.system(size: 24, weight: .bold)).tracking(-0.4); Spacer(); if Services.shared.has(.studio), let d = Account.shared.details { Button { r.cover = .studio } label: { Label("\(d.credits.available)", systemImage: "sparkles").font(.system(size: 13, weight: .semibold).monospacedDigit()).padding(.horizontal, 11).frame(height: 32).background(Theme.raised, in: Capsule()) }.accessibilityLabel("Credits \(d.credits.available)") } }.padding(.horizontal, 18).frame(height: 50)
                FindField(text: $find, hint: L("Templates සහ අදහස් හොයන්න", "Search templates and ideas"), id: "homeSearch") { r.find = find; r.tab = .templates; find = "" }.padding(.horizontal, 18)
                if let u = exports.unfinished, !exports.busy { resume(u) }
                hero
                HStack(spacing: 8) {
                    quick("Vlog", "figure.walk.motion") { r.cover = .vlog(nil) }
                    quick("One-tap edit", "wand.and.stars") { r.start(.auto) }
                    quick(L("සින්දුවෙන්", "From a song"), "music.quarternote.3") { r.cover = .beats }
                    quick("Ad maker", "tag") { r.cover = .ad }
                }.padding(.horizontal, 18).padding(.top, 12)
                if !r.projects.isEmpty {
                    Heading(L("දිගටම කරන්න", "Keep going")) { r.tab = .projects }
                    ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 12) { ForEach(r.projects.prefix(8)) { p in Button { r.resume(p) } label: { Recent(p: p) }.buttonStyle(Press()) } }.padding(.horizontal, 18) }
                }
                shelf(L("බීට් එකට නටන ෆොටෝ", "Photos that dance"), nil, MotionTemplates.all) { r.cover = .feed }
                shelf(L("තෝරපු ඒවා", "Featured"), online("featured"), library.templates)
                shelf(L("දැන් ජනප්‍රියයි", "Trending"), online("trending"), nil)
                shelf(L("සිංහල", "Sinhala"), online("sinhala"), group(["සුබ අලුත් අවුරුද්දක්", "වෙසක් එළි", "කඩේ දැන්වීම", "ගොවිපල", "පවුලේ මතක", "යාළුවෝ"]))
                if !mine.isEmpty { shelf(L("ඔයාට කැමති වෙයි", "For you"), nil, mine) }
                shelf(L("අලුත්ම", "New"), online("new"), nil)
                if !makers.isEmpty {
                    Heading(L("ජනප්‍රිය creators", "Popular creators"))
                    ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { ForEach(makers, id: \.handle) { m in Button { r.cover = .creator(m.handle) } label: { HStack(spacing: 9) { Text(String(m.name.prefix(1))).font(.system(size: 15, weight: .bold)).frame(width: 34, height: 34).background(Theme.raised, in: Circle()); VStack(alignment: .leading, spacing: 1) { Text(m.name).font(.system(size: 14, weight: .medium)).lineLimit(1); Text("@" + m.handle).font(.system(size: 12)).foregroundStyle(Theme.quiet) } }.padding(.leading, 9).padding(.trailing, 14).frame(height: 54).card() }.buttonStyle(Press()) } }.padding(.horizontal, 18) }
                }
                Heading(L("අදහසකින් හොයන්න", "Browse by idea"))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) { ForEach(Gallery.categories.filter { $0 != "ai" }, id: \.self) { c in Button { r.find = "#" + c; r.tab = .templates } label: { Text(Gallery.title(c)).font(.system(size: 14, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, minHeight: 46).background(Theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous)) }.buttonStyle(Press()) } }.padding(.horizontal, 18).padding(.top, 10)
            }.padding(.bottom, 34)
        }.background(Theme.base.ignoresSafeArea()).foregroundStyle(Theme.text).onAppear { r.reload() }.task { await library.load() }.refreshable { await library.load(force: true); await gallery.fillShelves(); r.reload() }
    }
    private func online(_ s: String) -> [Template]? { gallery.shelves[s]?.compactMap(\.ready) }
    private func group(_ n: [String]) -> [Template] { BuiltIn.all.filter { n.contains($0.name) } }
    private struct Maker { var handle: String, name: String, uses: Int }
    /// Whoever's templates are used most among the ones shown now.
    private var makers: [Maker] {
        var by: [String: Maker] = [:]
        for i in (gallery.shelves["trending"] ?? []) + (gallery.shelves["featured"] ?? []) { by[i.handle, default: Maker(handle: i.handle, name: i.creator, uses: 0)].uses += i.uses ?? 0 }
        return Array(by.values.sorted { $0.uses > $1.uses }.prefix(10))
    }
    /// More of the kinds the person has used or kept.
    private var mine: [Template] {
        let all = library.templates + BuiltIn.all, liked = Set(hearts.all(.template)), used = Set(r.projects.prefix(20).compactMap { $0.from?.id.uuidString })
        let looks = Set(all.filter { liked.contains($0.id.uuidString) || used.contains($0.id.uuidString) }.flatMap { $0.slots.map(\.look) }.filter { $0 != .none }); guard !looks.isEmpty else { return [] }
        return Array(all.filter { t in MotionTemplates.group[t.id] == nil && !used.contains(t.id.uuidString) && t.slots.contains { looks.contains($0.look) } }.prefix(10))
    }
    @ViewBuilder private func shelf(_ title: String, _ a: [Template]?, _ b: [Template]?, more: (() -> Void)? = nil) -> some View {
        let l = a?.isEmpty == false ? a! : b ?? []
        if !l.isEmpty {
            Heading(title) { if let more { more() } else { r.tab = .templates } }
            ScrollView(.horizontal, showsIndicators: false) { LazyHStack(alignment: .top, spacing: 12) { ForEach(l.prefix(15)) { t in Button { r.cover = .template(t) } label: { TemplateCard(t: t).frame(width: 138) }.buttonStyle(Press()) } }.padding(.horizontal, 18) }.frame(height: 300)
        }
    }
    private var hero: some View {
        Button { r.start() } label: {
            ZStack(alignment: .bottomLeading) {
                Hero().allowsHitTesting(false)
                LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.72)], startPoint: .top, endPoint: .bottom)
                HStack(spacing: 13) {
                    Image(systemName: "plus").font(.system(size: 19, weight: .semibold)).foregroundStyle(Theme.ink).frame(width: 46, height: 46).background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) { Text("New project").font(.system(size: 19, weight: .semibold)); Text(L("වීඩියෝ සහ ෆොටෝ වලින් පටන් ගන්න", "Start from your videos and photos")).font(.system(size: 13)).foregroundStyle(.white.opacity(0.75)) }
                }.padding(16)
            }.foregroundStyle(.white).frame(height: 170).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)).contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }.buttonStyle(Press()).padding(.horizontal, 18).padding(.top, 14).accessibilityIdentifier("new")
    }
    private func resume(_ u: ExportCenter.Unfinished) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.clockwise").font(.system(size: 16, weight: .semibold)).foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) { Text(L("Export එකක් ඉවර වුණේ නැහැ", "An export didn't finish")).font(.system(size: 14, weight: .medium)); Text(u.name).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1) }
            Spacer()
            if let p = r.projects.first(where: { $0.id == u.project }) { Button(L("අරින්න", "Open")) { exports.forgetUnfinished(); r.resume(p) }.font(.system(size: 14, weight: .semibold)).frame(minHeight: 44) }
            Button { exports.forgetUnfinished() } label: { Image(systemName: "xmark").font(.system(size: 13)).foregroundStyle(Theme.quiet).frame(width: 36, height: 44) }.accessibilityLabel(L("වහන්න", "Close"))
        }.padding(.horizontal, 14).padding(.vertical, 6).card().padding(.horizontal, 18).padding(.top, 12)
    }
    private func quick(_ n: String, _ i: String, _ a: @escaping () -> Void) -> some View { Button { Haptic.select(); a() } label: { VStack(spacing: 9) { Image(systemName: i).font(.system(size: 20)).frame(height: 24); Text(n).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8) }.padding(.horizontal, 4).frame(maxWidth: .infinity, minHeight: 78).background(Theme.raised, in: RoundedRectangle(cornerRadius: 13, style: .continuous)) }.buttonStyle(Press()).accessibilityLabel(n) }
}
struct Recent: View {
    let p: Project
    var body: some View { VStack(alignment: .leading, spacing: 7) { Poster(p: p).frame(width: 104, height: 138).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)); Text(p.name).font(.system(size: 13, weight: .medium)).lineLimit(1); Text(timecode(p.duration)).font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.quiet) }.frame(width: 104, alignment: .leading).foregroundStyle(Theme.text) }
}
struct Poster: View {
    let p: Project
    @State private var img: UIImage?
    var body: some View { Theme.raised.overlay { if let img { Image(uiImage: img).resizable().scaledToFill() } else { Image(systemName: "film").foregroundStyle(Theme.quiet) } }.clipped().task(id: p.clips.first?.media.file) { if let c = p.clips.first { img = await Thumbs.shared.image(Store.url(p.id, c.media.file), kind: c.media.kind, at: c.sourceStart + 0.5) } }.accessibilityHidden(true) }
}

/// Every way to begin.
struct CreateView: View {
    @EnvironmentObject var r: Router
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Title("Create").frame(height: 50)
                big("Start editing", L("Professional editor එකේ මුල ඉඳන්", "The full editor, from the beginning"), "scissors", Theme.accent) { r.start() }
                big("Vlog", L("දවසේ clips ඔක්කොම දාන්න, ලෑස්ති vlog එකක් ගන්න", "All of the day's clips in, a finished vlog out"), "figure.walk.motion", Theme.raised, id: "createVlog") { r.cover = .vlog(nil) }
                HStack(spacing: 10) {
                    tile(L("සින්දුවෙන් template", "Song to template"), L("සින්දුවයි ෆොටෝයි දාන්න, ඉතුරු ටික auto", "Add a song and photos, the rest is done for you"), "music.quarternote.3") { r.cover = .beats }
                    tile("Use a template", L("ලෑස්ති රිද්මයකට ඔයාගේ clips", "A ready rhythm for your clips"), "rectangle.stack") { r.tab = .templates }
                }
                HStack(spacing: 10) {
                    tile("One-tap edit", L("Clips දාන්න, ඉතුරු ටික SwiftCut", "Add clips, SwiftCut does the rest"), "wand.and.stars") { r.start(.auto) }
                    tile("AI video", L("ෆොටෝ එකකට පණ දෙන්න", "Bring a photo to life"), "sparkles") { r.cover = .studio }
                }
                Heading(L("තව ක්‍රම", "More ways")).padding(.horizontal, -18)
                VStack(spacing: 0) {
                    row("From music", L("සින්දුවකින් පටන් ගන්න", "Begin with a song"), "music.note") { r.start(.music) }
                    row("Ad maker", L("භාණ්ඩෙ ෆොටෝ සහ මිල දාන්න", "Product photos and a price in, an ad out"), "tag") { r.cover = .ad }
                    row("Teleprompter", L("කියවන ගමන් film කරන්න", "Film while you read"), "video") { r.cover = .camera }
                    row("Captions", L("කතාව text වලට", "Speech into text"), "captions.bubble") { r.start(.captions) }
                    row("Smart cut", L("නිශ්ශබ්ද තැන් කපන්න", "Cut the silent parts"), "wand.and.rays") { r.start(.silence) }
                    row("Cutout", L("පසුබිම අයින් කරන්න", "Remove the background"), "person.crop.rectangle") { r.start(.cutout) }
                    row("Retouch", L("සම සහ මූණ", "Skin and face"), "face.dashed") { r.start(.retouch) }
                }.padding(.horizontal, 14).card()
                if let p = r.projects.first { Heading(L("අන්තිම project එක", "Last project")).padding(.horizontal, -18); Button { r.resume(p) } label: { HStack(spacing: 13) { Poster(p: p).frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)); VStack(alignment: .leading, spacing: 4) { Text(p.name).font(.system(size: 15, weight: .medium)).lineLimit(1); Text(p.modified, format: .relative(presentation: .named)).font(.system(size: 13)).foregroundStyle(Theme.quiet) }; Spacer(); Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.quiet) }.padding(12).card().foregroundStyle(Theme.text) }.buttonStyle(Press()) }
            }.padding(.horizontal, 18).padding(.bottom, 34)
        }.background(Theme.base.ignoresSafeArea()).foregroundStyle(Theme.text)
    }
    private func big(_ n: String, _ d: String, _ i: String, _ c: Color, id: String = "createEdit", _ a: @escaping () -> Void) -> some View { Button { Haptic.select(); a() } label: { HStack(spacing: 15) { Image(systemName: i).font(.system(size: 24, weight: .semibold)); VStack(alignment: .leading, spacing: 3) { Text(n).font(.system(size: 19, weight: .semibold)); Text(d).font(.system(size: 13)).opacity(0.8) }; Spacer() }.foregroundStyle(.white).padding(.horizontal, 18).frame(minHeight: 88).background(c, in: RoundedRectangle(cornerRadius: 18, style: .continuous)) }.buttonStyle(Press()).accessibilityIdentifier(id) }
    private func tile(_ n: String, _ d: String, _ i: String, _ a: @escaping () -> Void) -> some View { Button { Haptic.select(); a() } label: { VStack(alignment: .leading, spacing: 0) { Image(systemName: i).font(.system(size: 22)); Spacer(minLength: 16); Text(n).font(.system(size: 16, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85); Text(d).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(2).multilineTextAlignment(.leading).padding(.top, 4) }.padding(15).frame(maxWidth: .infinity, minHeight: 132, alignment: .leading).background(Theme.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous)) }.buttonStyle(Press()).accessibilityElement(children: .ignore).accessibilityLabel(n).accessibilityAddTraits(.isButton) }
    private func row(_ n: String, _ d: String, _ i: String, _ a: @escaping () -> Void) -> some View { Button { Haptic.select(); a() } label: { Label2(icon: i, title: n, detail: d).frame(minHeight: 62) }.buttonStyle(Press()).accessibilityElement(children: .ignore).accessibilityLabel(n).accessibilityAddTraits(.isButton) }
}
