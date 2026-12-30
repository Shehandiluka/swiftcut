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
    private var plan: Project? { guard !media.isEmpty, let a = song, let m = map else { return nil }; var p = BeatSync.project(media, song: a, map: m, mode: mode, transition: dance || joins == .none ? Transition() : Transition(kind: joins, duration: 0.35), look: look, aspect: aspect, id: id, name: a.name); if dance { p.clips = Move.choreograph(p.clips) }; return p }
    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: "Photos to music") { EmptyView() }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    part(1, L("ෆොටෝ හෝ වීඩියෝ", "Photos or videos")) {
                        if !media.isEmpty { ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 6) { ForEach(media, id: \.file) { Thumb(id: id, m: $0) } } } }
                        PhotosPicker(selection: $items, maxSelectionCount: 60, selectionBehavior: .ordered, matching: .any(of: [.images, .videos])) { Text(media.isEmpty ? L("2ත් 60ත් අතර තෝරන්න", "Choose 2 to 60") : L("\(media.count)ක් තේරුවා, වෙනස් කරන්න", "\(media.count) chosen, change")).font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 46).background(Theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous)) }.accessibilityIdentifier("beatPhotos")
                    }
                    part(2, L("සින්දුව", "The song")) {
                        Button { choosing = true } label: { HStack { Image(systemName: "music.note"); Text(song?.name ?? L("සින්දුවක් තෝරන්න", "Choose a song")).lineLimit(1); Spacer(); if song != nil { Text(L("මාරු කරන්න", "Change")).foregroundStyle(Theme.quiet) } }.font(.system(size: 15, weight: .semibold)).padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 46).background(Theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous)) }.buttonStyle(Press()).accessibilityIdentifier("beatSong")
                        if let m = map { BeatFix(map: Binding(get: { m }, set: { map = $0 })).padding(.horizontal, -18); BeatStrip(map: m, marks: BeatSync.marks(m, mode)).frame(height: 40) }
                    }
                    if map != nil { part(3, L("රිද්මය", "The rhythm")) {
                        Strip(BeatSync.Mode.allCases.filter { $0 != .custom }, now: mode, name: \.name) { mode = $0 }.padding(.horizontal, -18)
                        Toggle(L("Beat එකට නටවන්න (zoom, spin, 3D)", "Make them dance (zoom, spin, 3D)"), isOn: $dance).font(.system(size: 15, weight: .medium)).tint(Theme.accent)
                        if !dance { Strip([.none, .dissolve, .zoom, .whip, .flash, .warp, .blur, .push], now: joins, name: { $0 == .none ? "Cut" : $0.name }) { joins = $0 }.padding(.horizontal, -18) }
                        Strip([.none, .vivid, .golden, .film, .teal, .dreamy, .mono], now: look, name: \.name) { look = $0 }.padding(.horizontal, -18)
                        Strip(Aspect.allCases, now: aspect, name: \.rawValue) { aspect = $0 }.padding(.horizontal, -18)
                    } }
                    if let p = plan { Text(L("ෆොටෝ \(media.count), තත්පර \(Int(p.mainEnd.rounded()))ක වීඩියෝ එකක්. ඊළඟට editor එකේ ඕන දෙයක් වෙනස් කරන්න පුළුවන්.", "\(media.count) pictures, \(Int(p.mainEnd.rounded())) seconds. You can change anything in the editor next.")).font(.system(size: 13)).foregroundStyle(Theme.quiet) }
                }.padding(18)
            }
            Button(L("වීඩියෝ එක හදන්න", "Make the video")) { make() }.buttonStyle(BigButton()).disabled(plan == nil || media.count < 2).opacity(plan == nil || media.count < 2 ? 0.4 : 1).padding(.horizontal, 18).padding(.bottom, 12).accessibilityIdentifier("beatMake")
        }.background(Theme.base.ignoresSafeArea()).foregroundStyle(Theme.text)
        .overlay { if let busy { Busy(text: busy) } }.errorAlert($problem)
        .sheet(isPresented: $choosing) { NavigationStack { MusicList { s in choosing = false; take(s) }.padding(.top, 8).background(Theme.surface.ignoresSafeArea()).foregroundStyle(Theme.text).navigationTitle("Music").navigationBarTitleDisplayMode(.inline) }.preferredColorScheme(.dark) }
        .onChange(of: items) { _, l in guard !l.isEmpty else { return }; busy = L("ෆොටෝ ගන්නවා…", "Bringing in the photos…"); Task { defer { busy = nil }; do { media = try await bring(l, into: id) { _ in }; if let m = media.first { let k = m.width / max(1, m.height); if media.count == 1 || media.allSatisfy({ ($0.width > $0.height) == (m.width > m.height) }) { aspect = k > 1.3 ? .wide : .tall } } } catch { problem = error.localizedDescription } } }
        .onDisappear { if !kept { Store.delete(id) } }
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
