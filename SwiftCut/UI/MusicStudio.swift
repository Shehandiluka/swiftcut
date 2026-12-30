import AVFoundation
import PhotosUI
import SwiftUI

/// Plays one sound at a time while someone is choosing.
@MainActor final class Listener: ObservableObject {
    @Published var now: String?
    private var p: AVAudioPlayer?
    func toggle(_ id: String, _ u: URL) {
        if now == id { stop(); return }
        try? AVAudioSession.sharedInstance().setCategory(.playback); p = try? AVAudioPlayer(contentsOf: u); p?.play(); now = id
        let q = p; Task { try? await Task.sleep(nanoseconds: UInt64((q?.duration ?? 0) * 1e9)); if self.p === q { self.now = nil } }
    }
    func stop() { p?.stop(); p = nil; now = nil }
}
struct SoundRow: View {
    let name: String, detail: String, on: Bool, play: () -> Void, add: () -> Void
    var heart: String?, wait = false
    var body: some View {
        HStack(spacing: 12) {
            Button(action: play) { ZStack { if wait { ProgressView().tint(.white) } else { Image(systemName: on ? "pause.fill" : "play.fill").font(.system(size: 13)) } }.frame(width: 40, height: 40).background(Theme.raised, in: RoundedRectangle(cornerRadius: 9, style: .continuous)) }.buttonStyle(Press()).accessibilityLabel(L("අහන්න", "Listen") + ", " + name)
            VStack(alignment: .leading, spacing: 2) { Text(name).font(.system(size: 14, weight: .medium)).lineLimit(1); if !detail.isEmpty { Text(detail).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1) } }
            Spacer(minLength: 4)
            if let h = heart { Heart(kind: .music, id: h) }
            Button(action: add) { Image(systemName: "plus").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).frame(width: 34, height: 34).background(.white, in: Circle()).frame(width: 44, height: 44) }.buttonStyle(Press()).accessibilityLabel(L("එකතු කරන්න", "Add") + ", " + name)
        }.frame(minHeight: 52)
    }
}

/// What was chosen: a file, and what is known about it.
struct Song { var url: URL; var name: String; var origin: AudioOrigin; var library: String? }

/// SwiftCut's own music and the person's, side by side and never mixed up.
struct MusicList: View {
    let chosen: (Song) -> Void
    @StateObject private var ear = Listener()
    @StateObject private var library = LibraryStore()
    @ObservedObject private var hearts = Favourites.shared
    @AppStorage("musicMood") private var mood = "All"
    @State private var find = ""
    @State private var files = false
    @State private var video = false
    @State private var item: PhotosPickerItem?
    @State private var fetching: String?
    @State private var problem: String?
    @State private var mine: Song?
    @AppStorage("musicRights") private var told = false

    private struct Row: Identifiable { var id: String, si: String, en: String, bpm: Double, mood: String; var song: Library.Index.Song? }
    private var rows: [Row] {
        let own = Music.all.map { Row(id: $0.id, si: $0.si, en: $0.en, bpm: $0.bpm, mood: "Basics", song: nil) }
        // A track whose licence doesn't cover this country or this day isn't shown at all.
        let online = Library.shared.songs.filter { $0.license?.allows(.post) ?? false }.map { Row(id: $0.id, si: $0.si, en: $0.en, bpm: $0.bpm, mood: $0.mood, song: $0) }
        return online + own
    }
    private var moods: [String] { var o = ["All"]; if !hearts.all(.music).isEmpty { o.append("♥") }; if rows.contains(where: { $0.song?.vocals == true }) { o.append("Songs") }; for r in rows where !o.contains(r.mood) { o.append(r.mood) }; return o }
    private var shown: [Row] {
        let q = find.trimmingCharacters(in: .whitespaces).lowercased()
        return rows.filter { r in
            (mood == "All" || (mood == "♥" ? hearts.has(.music, r.id) : mood == "Songs" ? r.song?.vocals == true : r.mood == mood) || !q.isEmpty)
                && (q.isEmpty || r.en.lowercased().holds(q) || r.si.holds(q) || r.mood.lowercased().holds(q) || (r.song?.genre ?? "").lowercased().holds(q) || (r.song?.artist ?? "").lowercased().holds(q) || String(Int(r.bpm)) == q)
        }
    }
    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) { source("From Files", "folder") { files = true }; source(L("TikTok / වීඩියෝ එකකින්", "From TikTok / a video"), "film") { video = true } }.padding(.horizontal, 18)
            HStack(spacing: 8) { Image(systemName: "magnifyingglass").font(.system(size: 14)).foregroundStyle(Theme.quiet); TextField(L("සින්දු හොයන්න", "Search music"), text: $find).font(.system(size: 15)).autocorrectionDisabled().textInputAutocapitalization(.never).accessibilityIdentifier("musicSearch"); if !find.isEmpty { Button { find = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.quiet) }.accessibilityLabel(L("මකන්න", "Clear")) } }.padding(.horizontal, 12).frame(height: 40).background(Theme.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous)).padding(.horizontal, 18)
            Strip(moods, now: moods.contains(mood) ? mood : "All", name: { $0 }) { mood = $0 }
            ScrollView { LazyVStack(spacing: 4) {
                ForEach(shown) { r in
                    SoundRow(name: UserDefaults.standard.string(forKey: "language") == "en" ? r.en : r.si, detail: detail(r), on: ear.now == r.id, play: { get(r) { ear.toggle(r.id, $0) } }, add: { get(r) { pick(Song(url: $0, name: r.en, origin: Music.origin(r.id), library: r.id)) } }, heart: r.id, wait: fetching == r.id)
                }
                if shown.isEmpty, !library.loading { Text(find.isEmpty ? L("තාම කිසිවක් නැහැ", "Nothing here yet") : L("ඒ වගේ සින්දුවක් නැහැ. වෙන වචනයක් බලන්න.", "No music matches that. Try another word.")).font(.system(size: 14)).foregroundStyle(Theme.quiet).padding(.vertical, 24) }
                if library.loading { ProgressView().tint(.white).padding() } else if library.failed { Text(L("Online music ගන්න බැරි වුණා. Internet බලන්න.", "The online music couldn't be loaded. Check your connection.")).font(.system(size: 12)).foregroundStyle(Theme.quiet).padding(.vertical, 10) }
            }.padding(.horizontal, 18).padding(.bottom, 12) }
        }
        .onDisappear { ear.stop() }.task { await library.load() }.errorAlert($problem)
        .fileImporter(isPresented: $files, allowedContentTypes: [.audio]) { r in
            guard case .success(let u) = r else { return }
            let ok = u.startAccessingSecurityScopedResource(); defer { if ok { u.stopAccessingSecurityScopedResource() } }
            do { own(Song(url: try copy(u), name: u.deletingPathExtension().lastPathComponent, origin: .imported)) } catch { problem = error.localizedDescription }
        }
        .photosPicker(isPresented: $video, selection: $item, matching: .videos)
        .onChange(of: item) { _, i in
            guard let i else { return }
            Task { defer { item = nil }; do { guard let f = try await i.loadTransferable(type: PickedFile.self) else { throw Store.ImportError.unreadable }; own(Song(url: f.url, name: L("වීඩියෝ සද්දය", "Video sound"), origin: .imported)) } catch { problem = error.localizedDescription } }
        }
        .alert(L("මේ සද්දය ඔයාට පාවිච්චි කරන්න පුළුවන්ද?", "Are you allowed to use this sound?"), isPresented: Binding(get: { mine != nil }, set: { if !$0 { mine = nil } }), presenting: mine) { s in
            Button(L("ඔව්, දාන්න", "Yes, add it")) { told = true; pick(s) }; Button(L("එපා", "Cancel"), role: .cancel) {}
        } message: { _ in Text(L("ඔයාගේ, නැත්නම් අවසර තියෙන music විතරක් post කරන්න. නැත්නම් TikTok, Facebook, YouTube ඒක mute කරන්න හෝ අයින් කරන්න පුළුවන්. මේ file එක templates එක්ක යන්නේ නැහැ.", "Post only music that is yours or that you have permission for. Otherwise TikTok, Facebook or YouTube may mute or remove it. This file never goes into shared templates.")) }
    }
    private func detail(_ r: Row) -> String {
        var s = ["\(Int(r.bpm)) BPM"]; if let a = r.song?.artist { s.insert(a, at: 0) }; if let g = r.song?.genre { s.append(g) }; if let t = r.song?.seconds { s.append(timecode(t)) }
        s.append(r.song?.license?.badge ?? L("නිදහසේ post කරන්න", "Free to post")); return s.joined(separator: " · ")
    }
    private func copy(_ u: URL) throws -> URL { let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); let to = d.appendingPathComponent(u.lastPathComponent); try FileManager.default.copyItem(at: u, to: to); return to }
    private func own(_ s: Song) { if told { pick(s) } else { mine = s } }
    private func pick(_ s: Song) { ear.stop(); chosen(s) }
    private func get(_ r: Row, _ f: @escaping (URL) -> Void) {
        if let u = Music.url(r.id) { f(u); return }
        fetching = r.id; Task { defer { fetching = nil }; do { f(try await Library.shared.track(r.id)) } catch { problem = error.localizedDescription } }
    }
    private func source(_ n: String, _ i: String, _ a: @escaping () -> Void) -> some View { Button(action: a) { Label(n, systemImage: i).font(.system(size: 13, weight: .medium)).frame(maxWidth: .infinity, minHeight: 44).background(Theme.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous)) }.buttonStyle(Press()) }
}
/// The same list inside the editor.
struct MusicPanel: View {
    @EnvironmentObject var e: Editor
    let close: () -> Void
    var body: some View {
        MusicList { s in Task { do { let a = try await Store.importAudio(s.url, name: s.name, into: e.project.id, origin: s.origin, library: s.library); if let old = e.audio, !old.isVoice, old.role != .effect { e.replaceAudio(a) } else { e.addAudio(a) }; close() } catch { e.problem = error.localizedDescription } } }.simultaneousGesture(TapGesture().onEnded { e.pause() })
    }
}
