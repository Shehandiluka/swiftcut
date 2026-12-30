import Foundation

extension BeatMap {
    /// The same song as if it began at `t`. Times stay the song's own.
    func starting(at t: Double) -> BeatMap {
        guard t > 0 else { return self }
        var m = self; m.beats = beats.filter { $0.t >= t - 0.05 }; m.onsets = onsets.filter { $0 >= t - 0.05 }
        return m.beats.count >= 17 ? m : self
    }
    /// The pace as it is felt: 150 and 75 are the same walk.
    static func felt(_ bpm: Double) -> Double { guard bpm > 1 else { return 100 }; var b = bpm; while b < 72 { b *= 2 }; while b >= 144 { b /= 2 }; return b }
    var isCalm: Bool { BeatMap.felt(tempo.bpm) < 100 }
    /// How loud the song is from beginning to end, for drawing.
    func shape(_ n: Int) -> [Double] {
        var sum = [Double](repeating: 0, count: n), many = [Double](repeating: 0, count: n); let d = max(0.1, source.duration)
        for b in beats { let i = min(n - 1, max(0, Int(b.t / d * Double(n)))); sum[i] += b.loud ?? b.strength; many[i] += 1 }
        var last = 0.15; return (0..<n).map { if many[$0] > 0 { last = sum[$0] / many[$0] }; return min(1, max(0.08, last)) }
    }
}

/// Which of the ready templates suit a song someone brings, and putting one on it.
enum SongFit {
    /// Nearest in pace first; slow songs get the moods first, fast ones the dances. One photo or many decides between the rest.
    static func ranked(_ m: BeatMap, photos: Int) -> [Template] {
        let pace = BeatMap.felt(m.tempo.bpm), calm = m.isCalm
        func off(_ t: Template) -> Double {
            let apart = abs(log2(pace / BeatMap.felt(t.bpm ?? 120))); var s = min(apart, 1 - min(1, apart))
            if MotionTemplates.moody.contains(t.id) != calm { s += 0.5 }
            if photos > 0, MotionTemplates.single.contains(t.id) != (photos == 1) { s += 0.2 }
            return s
        }
        return MotionTemplates.all.enumerated().map { ($0.offset, off($0.element), $0.element) }.sorted { ($0.1, $0.0) < ($1.1, $1.0) }.map(\.2)
    }
    /// The template with these pictures, on this song's beats, no longer than the song itself.
    static func project(_ media: [Media], like t: Template, song: AudioItem, map: BeatMap, floor: Double = 0, look: Look = .none, aspect: Aspect, id: UUID, words: String = "") -> Project? {
        let pics = MotionTemplates.single.contains(t.id) ? Array(media.prefix(1)) : media; guard !pics.isEmpty else { return nil }
        var p = Project(name: song.name); p.id = id; p.aspect = aspect
        p.clips = t.slots.enumerated().map { Template.fit(pics[$0.offset % pics.count], $0.element, round: $0.offset / pics.count) }
        if look != .none { for i in p.clips.indices { p.clips[i].look = look } }
        let m = map.starting(at: floor), first = max(floor, m.beats.first(where: \.downbeat)?.t ?? floor); var from = first
        if let f = BeatSync.follow(p, t, m, floor: floor) { p = f.project; from = f.from }
        // A drop near the end of a short song would leave hardly any video: then it begins where the song does.
        if song.total - from < min(p.mainEnd, (song.total - floor) * 0.7) { from = first }
        from = min(max(0, from), max(0, song.total - 2)); cut(&p, to: song.total - from)
        var a = song; a.start = 0; a.sourceStart = from; a.duration = min(max(0.2, a.total - from), p.mainEnd); a.fadeOut = min(1, a.duration / 5); BeatSync.mark(&a, map); p.audios = [a]
        if let x = SongTemplate.lyrics(words, map, songFrom: from, start: p.clips.first?.duration ?? 0, end: p.mainEnd - 0.4) { p.texts.append(x) }
        return p
    }
    /// A short song ends the video with it.
    private static func cut(_ p: inout Project, to end: Double) {
        guard end > 1, p.mainEnd > end + 0.05 else { return }
        var at = 0.0, kept: [Clip] = []
        for c in p.clips {
            let left = end - at; if left < 0.15 { break }
            if c.duration <= left + 0.02 { kept.append(c) } else { kept.append(c.split(at: left)?.0 ?? c); break }
            at += c.duration - (c.transition.kind == .none ? 0 : c.transition.duration)
        }
        if let l = kept.indices.last { kept[l].transition = Transition() }; p.clips = kept
    }
}
