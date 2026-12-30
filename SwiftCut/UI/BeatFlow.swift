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
    @State private var seconds = 20.0
    /// The video as it stands, worked out away from the screen each time something it depends on changes.
    @State private var plan: Project?
    @State private var planned = ""          // the recipe `plan` was made from
    private var recipe: String { "\(seed)-\(mood)-\(words)-\(dance)-\(seconds)-\(mode.rawValue)-\(joins.rawValue)-\(look.rawValue)-\(aspect.rawValue)-\(media.map(\.file).joined())-\(map?.tempo.bpm ?? 0)-\(map?.beats.first?.t ?? 0)-\(map?.beats.count ?? 0)-\(song?.file ?? "")" }
    private func work() async {
        let now = recipe
        guard !media.isEmpty, let a = song, let m = map else { plan = nil; return }
        let (pics, dance, seconds, seed, mood, words, look, aspect, mode, joins, id) = (media, self.dance, self.seconds, self.seed, self.mood, self.words, self.look, self.aspect, self.mode, self.joins, self.id)
        let p = await Task.detached(priority: .userInitiated) { () -> Project in
            if dance, let p = SongTemplate.project(pics, song: a, map: m, seconds: seconds, seed: seed, look: look, aspect: aspect, id: id, mood: mood, words: words) { return p }
            return BeatSync.project(pics, song: a, map: m, mode: mode, transition: joins == .none ? Transition() : Transition(kind: joins, duration: 0.35), look: look, aspect: aspect, id: id, name: a.name)
        }.value
        if !Task.isCancelled { plan = p; planned = now }
    }
    private var ready: Bool { plan != nil && media.count >= (dance ? 1 : 2) }
    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: L("සින්දුවෙන් template", "Song to template")) { EmptyView() }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    part(1, L("ෆොටෝ හෝ වීඩියෝ", "Photos or videos")) {
                        if !media.isEmpty { ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 6) { ForEach(media, id: \.file) { Thumb(id: id, m: $0) } } } }
                        PhotosPicker(selection: $items, maxSelectionCount: 60, selectionBehavior: .ordered, matching: .any(of: [.images, .videos])) { Text(media.isEmpty ? L("1ත් 60ත් අතර තෝරන්න", "Choose 1 to 60") : L("\(media.count)ක් තේරුවා, වෙනස් කරන්න", "\(media.count) chosen, change")).font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 46).background(Theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous)) }.accessibilityIdentifier("beatPhotos")
                    }
                    part(2, L("සින්දුව", "The song")) {
                        Button { choosing = true } label: { HStack { Image(systemName: "music.note"); Text(song?.name ?? L("සින්දුවක් තෝරන්න", "Choose a song")).lineLimit(1); Spacer(); if song != nil { Text(L("මාරු කරන්න", "Change")).foregroundStyle(Theme.quiet) } }.font(.system(size: 15, weight: .semibold)).padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 46).background(Theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous)) }.buttonStyle(Press()).accessibilityIdentifier("beatSong")
                        if song == nil { Text(L("TikTok එකේ සින්දුවක් නම්: ඒ video එකේ Share → Save video කරලා, මෙතන \"TikTok / වීඩියෝ එකකින්\" තෝරන්න.", "For a song on TikTok: tap Share, Save video there, then choose \"From TikTok / a video\" here.")).font(.system(size: 13)).foregroundStyle(Theme.quiet) }
                        if let m = map { BeatFix(map: Binding(get: { m }, set: { map = $0 })).padding(.horizontal, -18); BeatStrip(map: m, marks: BeatSync.marks(m, mode)).frame(height: 40) }
                    }
                    if map != nil { part(3, L("රිද්මය", "The rhythm")) {
                        Toggle(L("Beat එකට නටවන්න (zoom, spin, 3D)", "Make them dance (zoom, spin, 3D)"), isOn: $dance).font(.system(size: 15, weight: .medium)).tint(Theme.accent)
                        if dance {
                            Strip([false, true], now: mood, name: { $0 ? L("හැඟීම් (මූඩ්)", "Mood") : L("වේගවත්", "Fast") }) { mood = $0 }.padding(.horizontal, -18)
                            Strip([15.0, 20, 30, 45, 60], now: seconds, name: { L("තත්පර \(Int($0))", "\(Int($0)) s") }) { seconds = $0 }.padding(.horizontal, -18)
                            if ready, let p = plan { PlanPlayer(project: p, key: planned).aspectRatio(aspect.size.width / aspect.size.height, contentMode: .fit).frame(maxHeight: 420).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)) }
                            TextField(L("සින්දුවේ වචන, ඕන නම් (එකින් එක පේනවා)", "Words to show one by one, if you like"), text: $words, axis: .vertical).lineLimit(1...4).font(.system(size: 15)).padding(12).background(Theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous)).accessibilityIdentifier("beatWords")
                            Button { Haptic.snap(); seed += 1 } label: { Label(L("වෙන විදියකට", "Another way"), systemImage: "dice") }.buttonStyle(BigButton(fill: Theme.raised, ink: Theme.text)).accessibilityIdentifier("beatShuffle")
                        } else { Strip(BeatSync.Mode.allCases.filter { $0 != .custom }, now: mode, name: \.name) { mode = $0 }.padding(.horizontal, -18)
                            Strip([.none, .dissolve, .zoom, .whip, .flash, .warp, .blur, .push], now: joins, name: { $0 == .none ? "Cut" : $0.name }) { joins = $0 }.padding(.horizontal, -18) }
                        Strip([.none, .vivid, .golden, .film, .teal, .dreamy, .mono], now: look, name: \.name) { look = $0 }.padding(.horizontal, -18)
                        Strip(Aspect.allCases, now: aspect, name: \.rawValue) { aspect = $0 }.padding(.horizontal, -18)
                    } }
                    if let p = plan { Text(L("ෆොටෝ \(media.count), තත්පර \(Int(p.mainEnd.rounded()))ක වීඩියෝ එකක්. ඊළඟට editor එකේ ඕන දෙයක් වෙනස් කරන්න පුළුවන්.", "\(media.count) pictures, \(Int(p.mainEnd.rounded())) seconds. You can change anything in the editor next.")).font(.system(size: 13)).foregroundStyle(Theme.quiet) }
                }.padding(18)
            }
            Button(L("වීඩියෝ එක හදන්න", "Make the video")) { make() }.buttonStyle(BigButton()).disabled(!ready).opacity(ready ? 1 : 0.4).padding(.horizontal, 18).padding(.bottom, 12).accessibilityIdentifier("beatMake")
        }.background(Theme.base.ignoresSafeArea()).foregroundStyle(Theme.text)
        .overlay { if let busy { Busy(text: busy) } }.errorAlert($problem)
        .sheet(isPresented: $choosing) { NavigationStack { MusicList { s in choosing = false; take(s) }.padding(.top, 8).background(Theme.surface.ignoresSafeArea()).foregroundStyle(Theme.text).navigationTitle("Music").navigationBarTitleDisplayMode(.inline) }.preferredColorScheme(.dark) }
        .onChange(of: items) { _, l in guard !l.isEmpty else { return }; busy = L("ෆොටෝ ගන්නවා…", "Bringing in the photos…"); Task { defer { busy = nil }; do { media = try await bring(l, into: id) { _ in }; if let m = media.first { let k = m.width / max(1, m.height); if media.count == 1 || media.allSatisfy({ ($0.width > $0.height) == (m.width > m.height) }) { aspect = k > 1.3 ? .wide : .tall } } } catch { problem = error.localizedDescription } } }
        .task(id: recipe) { await work() }.onDisappear { if !kept { Store.delete(id) } }.onAppear { if song == nil, let c = r.carried { take(c) } }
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
        Task { defer { busy = nil }; do { let a = try await Store.importAudio(s.url, name: s.name, into: id, origin: s.origin, library: s.library), u = Store.url(id, a.file); map = try await Task.detached(priority: .userInitiated) { try await BeatMap.of(u) }.value; song = a } catch { problem = error.localizedDescription } }
    }
    private func make() { guard let p = plan else { return }; do { try Store.save(p); kept = true; r.launch(p) } catch { problem = error.localizedDescription } }
    private struct Thumb: View { let id: UUID, m: Media; @State private var img: UIImage?
        var body: some View { Theme.raised.overlay { if let img { Image(uiImage: img).resizable().scaledToFill() } }.frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)).task { img = await Thumbs.shared.image(Store.url(id, m.file), kind: m.kind, at: 0.2) } }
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
    var body: some View {
        PlayerSurface(player: player).background(Color.black).overlay { if working { ProgressView().tint(.white) } }
            .task(id: key) {
                working = true; player.pause(); try? await Task.sleep(nanoseconds: 250_000_000); if Task.isCancelled { return }
                guard let b = try? await Builder.build(project), !Task.isCancelled else { return }
                let i = AVPlayerItem(asset: b.composition); i.audioMix = b.mix; i.videoComposition = b.video(project, width: 486, fps: 30)
                try? AVAudioSession.sharedInstance().setCategory(.playback); player.replaceCurrentItem(with: i); player.play(); working = false
            }
            .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { n in if n.object as? AVPlayerItem === player.currentItem { player.seek(to: .zero); player.play() } }
            .onDisappear { player.pause(); player.replaceCurrentItem(with: nil) }
    }
}
private struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    final class V: UIView { override static var layerClass: AnyClass { AVPlayerLayer.self } }
    func makeUIView(context: Context) -> V { let v = V(); let l = v.layer as! AVPlayerLayer; l.player = player; l.videoGravity = .resizeAspect; return v }
    func updateUIView(_ v: V, context: Context) {}
}
