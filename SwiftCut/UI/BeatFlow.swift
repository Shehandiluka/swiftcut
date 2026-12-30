import AVFoundation
import PhotosUI
import SwiftUI

/// Photos and a song in, a video on the beat out.
struct BeatFlow: View {
    @EnvironmentObject var r: Router
    @State private var id = UUID()
    @State private var items: [PhotosPickerItem] = []
    @State private var media: [Media] = []
    @State private var song: AudioItem?
    @State private var map: BeatMap?
    @State private var mode = BeatSync.Mode.auto
    @State private var joins = TransitionKind.none
    @State private var dance = true
    @State private var look = Look.none
    @State private var aspect = Aspect.tall
    @State private var choosing = false
    @State private var busy: String?
    @State private var problem: String?
    @State private var kept = false
    @State private var seed = 1
    @State private var mood = false
    @State private var words = ""
    @State private var like: Template?       // a ready template put on this song; none writes a new one
    @State private var fits: [Template] = []
    @State private var from: Double?         // where the person wants the song to begin; none finds the best place
    @State private var seconds = 20.0
    /// The video as it stands, worked out away from the screen each time something it depends on changes.
    @State private var plan: Project?
    @State private var planned = ""          // the recipe `plan` was made from
    private var recipe: String { "\(like?.id.uuidString ?? "")-\(from ?? -1)-\(seed)-\(mood)-\(words)-\(dance)-\(seconds)-\(mode.rawValue)-\(joins.rawValue)-\(look.rawValue)-\(aspect.rawValue)-\(media.map(\.file).joined())-\(map?.tempo.bpm ?? 0)-\(map?.beats.first?.t ?? 0)-\(map?.beats.count ?? 0)-\(song?.file ?? "")" }
    private func work() async {
        let now = recipe
        guard !media.isEmpty, let a = song, let m = map else { plan = nil; return }
        let (like, floor) = (self.like, self.from ?? 0)
        let (pics, dance, seconds, seed, mood, words, look, aspect, mode, joins, id) = (media, self.dance, self.seconds, self.seed, self.mood, self.words, self.look, self.aspect, self.mode, self.joins, self.id)
        let p = await Task.detached(priority: .userInitiated) { () -> Project in
            if let t = like, let p = SongFit.project(pics, like: t, song: a, map: m, floor: floor, look: look, aspect: aspect, id: id, words: words) { return p }
            if dance, let p = SongTemplate.project(pics, song: a, map: m, seconds: seconds, seed: seed, look: look, aspect: aspect, id: id, mood: mood, words: words, floor: floor) { return p }
            return BeatSync.project(pics, song: a, map: m, mode: mode, transition: joins == .none ? Transition() : Transition(kind: joins, duration: 0.35), look: look, aspect: aspect, id: id, name: a.name)
        }.value
        if !Task.isCancelled { plan = p; planned = now }
    }
    private var ready: Bool { plan != nil && media.count >= (dance || like != nil ? 1 : 2) }
    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: L("සින්දුවෙන් template", "Song to template")) { EmptyView() }
            ScrollViewReader { page in ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    part(1, L("ෆොටෝ හෝ වීඩියෝ", "Photos or videos")) {
                        if !media.isEmpty { ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 6) { ForEach(media, id: \.file) { Thumb(id: id, m: $0) } } } }
                        PhotosPicker(selection: $items, maxSelectionCount: 60, selectionBehavior: .ordered, matching: .any(of: [.images, .videos])) { Text(media.isEmpty ? L("1ත් 60ත් අතර තෝරන්න", "Choose 1 to 60") : L("\(media.count)ක් තේරුවා, වෙනස් කරන්න", "\(media.count) chosen, change")).font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 46).background(Theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous)) }.accessibilityIdentifier("beatPhotos")
                    }
                    part(2, L("සින්දුව", "The song")) {
                        Button { choosing = true } label: { HStack { Image(systemName: "music.note"); Text(song?.name ?? L("සින්දුවක් තෝරන්න", "Choose a song")).lineLimit(1); Spacer(); if song != nil { Text(L("මාරු කරන්න", "Change")).foregroundStyle(Theme.quiet) } }.font(.system(size: 15, weight: .semibold)).padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 46).background(Theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous)) }.buttonStyle(Press()).accessibilityIdentifier("beatSong")
                        if song == nil { Text(L("TikTok එකේ සින්දුවක් නම්: ඒ video එකේ Share → Save video කරලා, මෙතන \"TikTok / වීඩියෝ එකකින්\" තෝරන්න.", "For a song on TikTok: tap Share, Save video there, then choose \"From TikTok / a video\" here.")).font(.system(size: 13)).foregroundStyle(Theme.quiet) }
                        if let m = map { BeatFix(map: Binding(get: { m }, set: { map = $0 })).padding(.horizontal, -18); BeatStrip(map: m, marks: BeatSync.marks(m, mode)).frame(height: 40)
                            if like != nil || dance, m.source.duration > seconds + 6 { SongPart(map: m, span: plan?.mainEnd ?? seconds, auto: plan?.audios.first?.sourceStart ?? 0, from: $from) } }
                    }
                    if map != nil { part(3, L("Template එක", "The template")) {
                        Text(L("මේ සින්දුවට ගැලපෙන ඒවා මුලින්. ඕන එකක් තෝරන්න, ඒක මේ සින්දුවේ beat එකට හැදෙනවා.", "The ones that suit this song come first. Pick any and it's remade to this song's beat.")).font(.system(size: 13)).foregroundStyle(Theme.quiet)
                        ScrollView(.horizontal, showsIndicators: false) { LazyHStack(alignment: .top, spacing: 10) {
                            pick(nil); ForEach(fits) { pick($0) }
                        }.padding(.horizontal, 18) }.frame(height: 172).padding(.horizontal, -18)
                        if like != nil { film; if like.map({ MotionTemplates.moody.contains($0.id) }) == true { lines } } else {
                        Toggle(L("Beat එකට නටවන්න (zoom, spin, 3D)", "Make them dance (zoom, spin, 3D)"), isOn: $dance).font(.system(size: 15, weight: .medium)).tint(Theme.accent)
                        if dance {
                            Strip([false, true], now: mood, name: { $0 ? L("හැඟීම් (මූඩ්)", "Mood") : L("වේගවත්", "Fast") }) { mood = $0 }.padding(.horizontal, -18)
                            Strip([15.0, 20, 30, 45, 60], now: seconds, name: { L("තත්පර \(Int($0))", "\(Int($0)) s") }) { seconds = $0 }.padding(.horizontal, -18)
                            film
                            lines
                            Button { Haptic.snap(); seed += 1 } label: { Label(L("වෙන විදියකට", "Another way"), systemImage: "dice") }.buttonStyle(BigButton(fill: Theme.raised, ink: Theme.text)).accessibilityIdentifier("beatShuffle")
                        } else { Strip(BeatSync.Mode.allCases.filter { $0 != .custom }, now: mode, name: \.name) { mode = $0 }.padding(.horizontal, -18)
                            Strip([.none, .dissolve, .zoom, .whip, .flash, .warp, .blur, .push], now: joins, name: { $0 == .none ? "Cut" : $0.name }) { joins = $0 }.padding(.horizontal, -18) }
                        }
                        Strip([.none, .vivid, .golden, .film, .teal, .dreamy, .mono], now: look, name: \.name) { look = $0 }.padding(.horizontal, -18)
                        Strip(Aspect.allCases, now: aspect, name: \.rawValue) { aspect = $0 }.padding(.horizontal, -18)
                    }.id("template") }
                    if let p = plan { Text(L("ෆොටෝ \(media.count), තත්පර \(Int(p.mainEnd.rounded()))ක වීඩියෝ එකක්. ඊළඟට editor එකේ ඕන දෙයක් වෙනස් කරන්න පුළුවන්.", "\(media.count) pictures, \(Int(p.mainEnd.rounded())) seconds. You can change anything in the editor next.")).font(.system(size: 13)).foregroundStyle(Theme.quiet) }
                }.padding(18)
            }.onChange(of: like?.id) { _, _ in withAnimation { page.scrollTo("template", anchor: .top) } } }
            Button(L("වීඩියෝ එක හදන්න", "Make the video")) { make() }.buttonStyle(BigButton()).disabled(!ready).opacity(ready ? 1 : 0.4).padding(.horizontal, 18).padding(.bottom, 12).accessibilityIdentifier("beatMake")
        }.background(Theme.base.ignoresSafeArea()).foregroundStyle(Theme.text)
        .overlay { if let busy { Busy(text: busy) } }.errorAlert($problem)
        .sheet(isPresented: $choosing) { NavigationStack { MusicList { s in choosing = false; take(s) }.padding(.top, 8).background(Theme.surface.ignoresSafeArea()).foregroundStyle(Theme.text).navigationTitle("Music").navigationBarTitleDisplayMode(.inline) }.preferredColorScheme(.dark) }
        .onChange(of: items) { _, l in guard !l.isEmpty else { return }; busy = L("ෆොටෝ ගන්නවා…", "Bringing in the photos…"); Task { defer { busy = nil }; do { media = try await bring(l, into: id) { _ in }; if let m = media.first { let k = m.width / max(1, m.height); if media.count == 1 || media.allSatisfy({ ($0.width > $0.height) == (m.width > m.height) }) { aspect = k > 1.3 ? .wide : .tall } } } catch { problem = error.localizedDescription } } }
        .task(id: recipe) { await work() }.onDisappear { if !kept { Store.delete(id) } }.onAppear { if let t = r.like { like = t; r.like = nil }; if song == nil, let c = r.carried { take(c) } }
        .onChange(of: media.count) { _, _ in rank() }
        .task {
            // Test runs only: drawn scenes and one of our own songs.
            guard ProcessInfo.processInfo.arguments.contains("-song"), media.isEmpty else { return }
            for i in 0..<5 { if let u = Samples.url(i), let m = try? await Store.importMedia(u, into: id) { media.append(m) } }
            if let u = Music.url("drop-sky") { take(Song(url: u, name: Music.title("drop-sky"), origin: .bundled, library: "drop-sky")) }
        }
    }
    private func part<V: View>(_ n: Int, _ t: String, @ViewBuilder _ v: () -> V) -> some View { VStack(alignment: .leading, spacing: 11) { HStack(spacing: 9) { Text("\(n)").font(.system(size: 13, weight: .bold).monospacedDigit()).foregroundStyle(Theme.ink).frame(width: 22, height: 22).background(.white, in: Circle()); Text(t).font(.system(size: 16, weight: .semibold)) }; v() } }
    private func take(_ s: Song) {
        busy = L("සින්දුව අහනවා…", "Listening to the song…")
        Task { defer { busy = nil }; do { let a = try await Store.importAudio(s.url, name: s.name, into: id, origin: s.origin, library: s.library), u = Store.url(id, a.file); map = try await Task.detached(priority: .userInitiated) { try await BeatMap.of(u) }.value; song = a; from = nil; mood = map?.isCalm ?? false; rank() } catch { problem = error.localizedDescription } }
    }
    private var lines: some View { TextField(L("සින්දුවේ වචන, ඕන නම් (එකින් එක පේනවා)", "Words to show one by one, if you like"), text: $words, axis: .vertical).lineLimit(1...4).font(.system(size: 15)).padding(12).background(Theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous)).accessibilityIdentifier("beatWords") }
    private func rank() { if let m = map { fits = SongFit.ranked(m, photos: media.count); if let t = like { fits.removeAll { $0.id == t.id }; fits.insert(t, at: 0) } } }
    @ViewBuilder private var film: some View { if ready, let p = plan { PlanPlayer(project: p, key: planned).aspectRatio(aspect.size.width / aspect.size.height, contentMode: .fit).frame(maxHeight: 420).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)) } }
    /// One choice in the row: a ready template, or a new one written for the song.
    private func pick(_ t: Template?) -> some View {
        let on = like?.id == t?.id
        return Button { Haptic.select(); like = t } label: {
            VStack(spacing: 6) {
                Group { if let t { FilmStill(t: t) } else { Theme.raised.overlay { Image(systemName: "wand.and.stars").font(.system(size: 24, weight: .medium)) } } }
                    .frame(width: 82, height: 146).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous)).overlay { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(on ? Color.white : .clear, lineWidth: 3) }
                Text(t?.name ?? L("අලුත් එකක්", "A new one")).font(.system(size: 12, weight: on ? .semibold : .regular)).lineLimit(1).frame(width: 82)
            }
        }.buttonStyle(Press()).accessibilityElement(children: .ignore).accessibilityLabel(t?.name ?? L("අලුත් එකක්", "A new one")).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton).accessibilityIdentifier(t == nil ? "fitNew" : "fit-\(fits.firstIndex { $0.id == t?.id } ?? 0)")
    }
    private func make() { guard let p = plan else { return }; do { try Store.save(p); kept = true; r.launch(p) } catch { problem = error.localizedDescription } }
    private struct Thumb: View { let id: UUID, m: Media; @State private var img: UIImage?
        var body: some View { Theme.raised.overlay { if let img { Image(uiImage: img).resizable().scaledToFill() } }.frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)).task { img = await Thumbs.shared.image(Store.url(id, m.file), kind: m.kind, at: 0.2) } }
    }
}
/// One picture out of a template's film. A row of films playing at once is too much for a page that is already playing one.
private struct FilmStill: View { let t: Template; @State private var img: UIImage?
    var body: some View { Theme.raised.overlay { if let img { Image(uiImage: img).resizable().scaledToFill() } }.task { if let u = MotionTemplates.film(t) { img = await Thumbs.shared.image(u, kind: .video, at: (t.drop ?? 4) + 1.2) } } }
}
/// The whole song, with the part the video uses. Drag the frame to another part.
struct SongPart: View {
    let map: BeatMap, span: Double, auto: Double
    @Binding var from: Double?
    @State private var held: Double?
    private var whole: Double { max(1, map.source.duration) }
    private var last: Double { max(0, whole - span) }
    private var at: Double { min(last, max(0, held ?? from ?? auto)) }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text(L("සින්දුවේ කොටස: \(timecode(at)) සිට", "Part of the song: from \(timecode(at))")).font(.system(size: 13, weight: .medium).monospacedDigit()); Spacer(); if from != nil { Button(L("හොඳම තැන හොයන්න", "Find the best part")) { Haptic.select(); from = nil }.font(.system(size: 13, weight: .semibold)).frame(minHeight: 32) } }
            GeometryReader { g in
                let w = g.size.width, wide = max(24, min(w, span / whole * w)), x = min(w - wide, at / whole * w)
                ZStack(alignment: .leading) {
                    Canvas { c, s in
                        let l = map.shape(70), step = s.width / 70
                        for (i, v) in l.enumerated() { let h = s.height * 0.8 * v, on = (Double(i) + 0.5) * step >= x && (Double(i) + 0.5) * step <= x + wide; c.fill(Path(roundedRect: CGRect(x: Double(i) * step, y: (s.height - h) / 2, width: step * 0.6, height: h), cornerRadius: 1.5), with: .color(on ? Theme.accent : Theme.quiet.opacity(0.5))) }
                    }
                    RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.white, lineWidth: 2).frame(width: wide).offset(x: x)
                }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 3).onChanged { v in held = min(last, max(0, (v.location.x - wide / 2) / w * whole)) }.onEnded { _ in from = held; held = nil; Haptic.snap() })
                    .onTapGesture { p in from = min(last, max(0, (p.x - wide / 2) / w * whole)); Haptic.snap() }
            }.frame(height: 54)
        }.accessibilityElement(children: .ignore).accessibilityIdentifier("songPart").accessibilityLabel(L("සින්දුවේ කොටස", "Part of the song")).accessibilityValue(timecode(at)).accessibilityAdjustableAction { d in from = min(last, max(0, at + (d == .increment ? 5 : -5))) }
    }
}
/// The first half minute of beats, with the ones where the picture changes standing taller.
struct BeatStrip: View {
    let map: BeatMap, marks: [Double]
    var body: some View {
        Canvas { g, s in
            let from = marks.first ?? 0, span = min(30, max(4, map.source.duration - from)), chosen = Set(marks.map { Int(($0 * 1000).rounded()) })
            for b in map.beats where b.t >= from && b.t < from + span {
                let on = chosen.contains(Int((b.t * 1000).rounded())), h = s.height * (on ? 0.9 : 0.25 + 0.25 * b.strength), x = (b.t - from) / span * s.width
                g.fill(Path(roundedRect: CGRect(x: x, y: (s.height - h) / 2, width: on ? 3 : 2, height: h), cornerRadius: 1.5), with: .color(on ? Theme.accent : Theme.quiet.opacity(0.5)))
            }
        }.accessibilityLabel(L("Beats \(marks.count)ක් තෝරලා", "\(marks.count) beats chosen"))
    }
}

/// Plays a project that isn't saved yet, over and over. A new `key` means it has changed.
struct PlanPlayer: View {
    let project: Project, key: String
    @State private var player = AVPlayer()
    @State private var working = true
    @State private var held = false
    var body: some View {
        PlayerSurface(player: player).background(Color.black).overlay { if working { ProgressView().tint(.white) } else if held { Image(systemName: "play.fill").font(.system(size: 34)).foregroundStyle(.white).shadow(radius: 8) } }
            .contentShape(Rectangle()).onTapGesture { guard !working else { return }; held.toggle(); if held { player.pause() } else { player.play() } }.accessibilityElement(children: .ignore).accessibilityLabel(L("Preview එක", "Preview")).accessibilityAddTraits(.isButton).accessibilityIdentifier("planPreview")
            .task(id: key) {
                working = true; held = false; player.pause(); try? await Task.sleep(nanoseconds: 250_000_000); if Task.isCancelled { return }
                guard let b = try? await Builder.build(project), !Task.isCancelled else { return }
                let i = AVPlayerItem(asset: b.composition); i.audioMix = b.mix; i.videoComposition = b.video(project, width: 486, fps: 30)
                try? AVAudioSession.sharedInstance().setCategory(.playback); player.replaceCurrentItem(with: i); player.play(); working = false
            }
            .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { n in if n.object as? AVPlayerItem === player.currentItem { player.seek(to: .zero); if !held { player.play() } } }
            .onDisappear { player.pause(); player.replaceCurrentItem(with: nil) }
    }
}
private struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    final class V: UIView { override static var layerClass: AnyClass { AVPlayerLayer.self } }
    func makeUIView(context: Context) -> V { let v = V(); let l = v.layer as! AVPlayerLayer; l.player = player; l.videoGravity = .resizeAspect; return v }
    func updateUIView(_ v: V, context: Context) {}
}
