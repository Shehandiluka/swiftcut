import AVFoundation
import SwiftUI

/// A project that couldn't be written when its editor closed. It is held here, and offered again, until it has been saved or the person gives up on it.
@MainActor final class SaveTrouble: ObservableObject {
    static let shared = SaveTrouble()
    @Published private(set) var waiting: [UUID: Project] = [:]
    @Published var message: String?
    func report(_ p: Project, _ e: Error) { waiting[p.id] = p; message = e.localizedDescription }
    func retry() { for (id, p) in waiting { do { try Store.save(p); waiting[id] = nil } catch { message = error.localizedDescription; return } }; message = nil }
    func drop() { waiting = [:]; message = nil }
}

/// Tracks, layers, crop, volume over time, exact steps and beats.
extension Editor {
    // MARK: tracks
    func track(of s: Pick) -> TrackKind? {
        switch s { case .none: return nil; case .clip, .joint: return .main; case .overlay: return .overlay; case .text: return .text; case .audio: return .audio; case .effect: return .effect }
    }
    var pickLocked: Bool { track(of: pick).map(project.locked) ?? false }
    func toggleHidden(_ k: TrackKind) { edit { p in var h = p.hiddenTracks ?? []; if let i = h.firstIndex(of: k) { h.remove(at: i) } else { h.append(k) }; p.hiddenTracks = h.isEmpty ? nil : h } }
    func toggleLocked(_ k: TrackKind) {
        edit { p in var h = p.lockedTracks ?? []; if let i = h.firstIndex(of: k) { h.remove(at: i) } else { h.append(k) }; p.lockedTracks = h.isEmpty ? nil : h }
        if pickLocked { pick = .none }
    }

    // MARK: layers: later in the list is nearer to the viewer
    enum Layer { case front, forward, backward, back }
    func layer(_ to: Layer) {
        func shift<T: Identifiable>(_ list: inout [T], _ id: T.ID) {
            guard let i = list.firstIndex(where: { $0.id == id }) else { return }
            let j: Int
            switch to { case .front: j = list.count - 1; case .forward: j = min(list.count - 1, i + 1); case .backward: j = max(0, i - 1); case .back: j = 0 }
            let x = list.remove(at: i); list.insert(x, at: j)
        }
        switch pick {
        case .overlay(let id): edit { shift(&$0.overlays, id) }
        case .text(let id): edit { shift(&$0.texts, id) }
        case .effect(let id): edit { shift(&$0.effects, id) }
        default: return
        }
        Haptic.select()
    }

    // MARK: exact steps
    static let frame = 1.0 / 30
    func step(_ frames: Int) { pause(); seek((clock.t / Editor.frame).rounded() * Editor.frame + Double(frames) * Editor.frame) }
    /// Moves what is chosen by whole frames.
    func nudge(_ frames: Int) {
        let d = Double(frames) * Editor.frame, s = pick; guard s != .none, !pickLocked else { return }
        if case .clip = s { let o = project; trim(s, from: o, head: false, by: d); settle(); return }
        begin(); _ = move(s, from: project, by: d, snap: 0); settle()
    }

    // MARK: volume and look over time
    private var local: Double? { if let c = clip { return min(max(0, clock.t - start(of: c.id)), c.duration) }; if let a = audio { return min(max(0, clock.t - a.start), a.duration) }; return nil }
    var volumeHere: Double? { guard let t = local else { return nil }; if let c = clip { return Level.value(c.volumeKeys, rest: c.volume, at: t) }; return audio.map { Level.value($0.volumeKeys, rest: $0.volume, at: t) } }
    var volumeKeyed: Bool { clip?.volumeKeys?.isEmpty == false || audio?.volumeKeys?.isEmpty == false }
    var volumeKeyHere: Bool { guard let t = local else { return false }; return (clip?.volumeKeys ?? audio?.volumeKeys ?? []).contains { abs($0.t - t) < 0.05 } }
    func setVolume(_ v: Double) {
        guard let t = local else { return }
        if clip != nil { liveClip { if $0.volumeKeys?.isEmpty == false { Level.set(&$0.volumeKeys, at: t, v) } else { $0.volume = v } } }
        else { liveAudio { if $0.volumeKeys?.isEmpty == false { Level.set(&$0.volumeKeys, at: t, v) } else { $0.volume = v } } }
    }
    func toggleVolumeKey() {
        guard let t = local, let now = volumeHere else { return }; let there = volumeKeyHere
        func flip(_ k: inout [Level]?, _ rest: inout Double) { if there { k?.removeAll { abs($0.t - t) < 0.05 }; if k?.isEmpty == true { k = nil; rest = now } } else { Level.set(&k, at: t, now) } }
        if clip != nil { liveClip { var r = $0.volume; flip(&$0.volumeKeys, &r); $0.volume = r } } else { liveAudio { var r = $0.volume; flip(&$0.volumeKeys, &r); $0.volume = r } }
        settle()
    }
    var lookHere: Double { guard let c = clip, let t = local else { return 1 }; return Level.value(c.lookKeys, rest: c.lookAmount, at: t) }
    var lookKeyHere: Bool { guard let t = local else { return false }; return (clip?.lookKeys ?? []).contains { abs($0.t - t) < 0.05 } }
    func setLook(_ v: Double) { guard let t = local else { return }; liveClip { if $0.lookKeys?.isEmpty == false { Level.set(&$0.lookKeys, at: t, v) } else { $0.lookAmount = v } } }
    func toggleLookKey() {
        guard let t = local else { return }; let there = lookKeyHere, now = lookHere
        liveClip { if there { $0.lookKeys?.removeAll { abs($0.t - t) < 0.05 }; if $0.lookKeys?.isEmpty == true { $0.lookKeys = nil; $0.lookAmount = now } } else { Level.set(&$0.lookKeys, at: t, now) } }; settle()
    }

    // MARK: sound
    /// Another song in the same place, for the same time.
    func replaceAudio(_ new: AudioItem) {
        guard let a = audio else { addAudio(new); return }
        edit { p in
            guard let i = p.audios.firstIndex(where: { $0.id == a.id }) else { return }
            var n = new; n.id = a.id; n.start = a.start; n.volume = a.volume; n.fadeIn = a.fadeIn; n.fadeOut = a.fadeOut; n.role = a.role ?? n.role; n.volumeKeys = a.volumeKeys; n.duration = min(n.total, a.duration); p.audios[i] = n
        }
    }

    // MARK: beats
    func beatMap() async -> BeatMap? {
        guard let a = audio else { return nil }; let u = Store.url(project.id, a.file)
        do { return try await Task.detached(priority: .userInitiated) { try await BeatMap.of(u) }.value } catch is CancellationError { return nil } catch { problem = error.localizedDescription; return nil }
    }
    /// Lays the main clips on the marks of the chosen song.
    func sync(_ map: BeatMap, _ mode: BeatSync.Mode, custom: Set<Int>, transition: Transition?) {
        guard let a = audio, !project.clips.isEmpty else { return }
        let marks = BeatSync.marks(map, mode, custom: custom).filter { $0 >= a.sourceStart - 0.01 && $0 <= a.sourceStart + (a.total - a.sourceStart) }.map { $0 - a.sourceStart + a.start }
        guard marks.contains(where: { $0 > 0.12 }) else { note = L("මේ සින්දුවේ beats හම්බුණේ නැහැ.", "No beats were found in this song."); return }
        edit { p in
            p = BeatSync.fit(p, marks: marks, transition: transition)
            if let i = p.audios.firstIndex(where: { $0.id == a.id }) { BeatSync.mark(&p.audios[i], map); p.audios[i].duration = min(a.total - a.sourceStart, max(a.duration, p.mainEnd - a.start)) }
        }
        seek(0); play()
    }
    func toggleBeatHere() {
        guard let a = audio else { return }; let t = clock.t - a.start + a.sourceStart
        edit { p in if let i = p.audios.firstIndex(where: { $0.id == a.id }) { if let n = p.audios[i].beats.firstIndex(where: { abs($0 - t) < 0.08 }) { p.audios[i].beats.remove(at: n) } else { p.audios[i].beats.append(t); p.audios[i].beats.sort() } } }
        Haptic.snap()
    }
}
