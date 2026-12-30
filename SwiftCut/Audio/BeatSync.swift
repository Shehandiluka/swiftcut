import Foundation

/// Lays pictures on the beats of a song.
enum BeatSync {
    enum Mode: String, CaseIterable, Identifiable { case auto, every, second, fourth, strong, custom
        var id: String { rawValue }
        var name: String { switch self { case .auto: return "Auto rhythm"; case .every: return "Every beat"; case .second: return "Every 2nd"; case .fourth: return "Every 4th"; case .strong: return "Strong beats"; case .custom: return "Custom" } }
    }
    /// The moments of the song where the picture may change. Nothing closer together than `shortest` seconds: the eye needs that long.
    static func marks(_ m: BeatMap, _ mode: Mode, custom: Set<Int> = [], shortest: Double = 0.24) -> [Double] {
        let b = m.beats; guard !b.isEmpty else { return [] }
        let first = b.firstIndex(where: \.downbeat) ?? 0
        var out: [Double]
        switch mode {
        case .every: out = b[first...].map(\.t)
        case .second: out = stride(from: first, to: b.count, by: 2).map { b[$0].t }
        case .fourth: out = stride(from: first, to: b.count, by: 4).map { b[$0].t }
        case .strong:
            let s = b.map(\.strength).sorted(), gate = s[s.count * 65 / 100]
            out = b.filter { $0.strength >= gate || $0.downbeat }.map(\.t)
        case .custom: out = custom.sorted().filter { b.indices.contains($0) }.map { b[$0].t }
        case .auto:
            // Calm parts hold each picture for a bar; busy parts change on every beat or two, whichever is comfortable to watch.
            out = []; var i = first; let beat = m.tempo.bpm > 0 ? 60 / m.tempo.bpm : 0.5
            while i < b.count {
                out.append(b[i].t)
                let e = m.sections.first { b[i].t >= $0.start && b[i].t < $0.end }?.energy ?? .medium
                var step = e == .low ? 4 : e == .medium ? 2 : 1; while Double(step) * beat < 0.42 { step *= 2 }
                i += step
            }
        }
        var clean: [Double] = []; for t in out { if let l = clean.last, t - l < shortest { continue }; clean.append(t) }
        return clean
    }
    /// The length of each of `count` pictures, starting from the first mark. A song that ends too soon is finished off with its own average.
    static func lengths(_ marks: [Double], count: Int, end: Double) -> [Double] {
        guard count > 0, marks.count > 1 else { return [] }
        var g = zip(marks, marks.dropFirst()).map { $1 - $0 }; let usual = g.reduce(0, +) / Double(g.count)
        if g.count < count, let l = marks.last, end - l > usual * 0.5 { g.append(min(usual, end - l)) }
        return (0..<count).map { $0 < g.count ? g[$0] : usual }
    }

    /// Gives the main clips lengths that make each cut fall on a mark. Marks are on the timeline. The middle of a transition falls on the mark, because that is when the picture is seen to change.
    static func fit(_ p: Project, marks: [Double], transition: Transition? = nil) -> Project {
        var q = p; let m = marks.filter { $0 > 0.12 }, n = p.clips.count; guard !m.isEmpty, n > 0 else { return p }
        var cuts: [Double] = []; for t in m where cuts.count < n { if t - (cuts.last ?? 0) >= 0.12 { cuts.append(t) } }
        let usual = cuts.last! / Double(cuts.count); while cuts.count < n { cuts.append(cuts.last! + usual) }
        var before = 0.0           // half of the transition into this clip
        for i in 0..<n {
            let last = i == n - 1, start = i == 0 ? 0 : cuts[i - 1]
            if let t = transition { q.clips[i].transition = last ? Transition() : t }
            var half = 0.0
            if !last, q.clips[i].transition.kind != .none {
                half = min(q.clips[i].transition.duration, (cuts[i] - start) * 0.4, (cuts[i + 1] - cuts[i]) * 0.4) / 2
                q.clips[i].transition.duration = half * 2
            }
            // The clip runs half a transition past its cut; the next one begins half a transition before it.
            q.clips[i] = q.clips[i].fitted(to: cuts[i] + half - (start - before)); before = half
        }
        return q
    }
    /// Pictures and a song in; a finished project out.
    static func project(_ media: [Media], song: AudioItem, map: BeatMap, mode: Mode, custom: Set<Int> = [], transition: Transition, look: Look, aspect: Aspect, id: UUID, name: String) -> Project {
        var p = Project(name: name); p.id = id; p.aspect = aspect
        p.clips = media.enumerated().map { i, m in
            var c = Clip(media: m, sourceDuration: m.kind == .photo ? 2 : max(0.1, m.duration)); c.fill = true; c.look = look; c.volume = 0; if m.kind == .photo { c.fx = .drift; c.pro.fxAmount = 0.6 }; return c
        }
        let t = marks(map, mode, custom: custom), start = t.first ?? 0
        p = fit(p, marks: t.dropFirst().map { $0 - start }, transition: transition)
        var a = song; a.start = 0; a.sourceStart = start; a.duration = min(max(0.2, a.total - start), p.mainEnd); a.fadeOut = min(1, a.duration / 5); mark(&a, map); p.audios = [a]
        return p
    }
    static func mark(_ a: inout AudioItem, _ m: BeatMap) { a.beats = m.beats.map(\.t); a.strong = m.beats.filter(\.downbeat).map(\.t); a.bpm = m.tempo.bpm; a.sure = m.tempo.confidence; a.drop = drop(m).map { m.beats[$0].t } }

    // MARK: putting it right by hand
    /// An even grid from a pace and one known beat.
    static func grid(bpm: Double, through t: Double, duration: Double) -> [Double] {
        guard bpm > 20, bpm < 400 else { return [] }
        let s = 60 / bpm; var x = t - (t / s).rounded(.down) * s, out: [Double] = []; while x < duration { out.append(x); x += s }; return out
    }
    /// The pace of a series of taps, leaving out the odd one that came late.
    static func tapped(_ t: [Double]) -> Double? {
        guard t.count > 3 else { return nil }
        let g = zip(t, t.dropFirst()).map { $1 - $0 }.sorted(), mid = g[g.count / 2], good = g.filter { abs($0 - mid) < mid * 0.25 }
        guard !good.isEmpty, mid > 0.2, mid < 2 else { return nil }
        return 60 / (good.reduce(0, +) / Double(good.count))
    }
    static func with(_ m: BeatMap, times: [Double], bpm: Double) -> BeatMap {
        var o = m; let near = m.beats
        let first = near.first(where: \.downbeat)?.t ?? times.first ?? 0, one = times.indices.min { abs(times[$0] - first) < abs(times[$1] - first) } ?? 0
        o.beats = times.enumerated().map { i, t -> BeatMap.Beat in let k = near.min { abs($0.t - t) < abs($1.t - t) }; return BeatMap.Beat(t: t, strength: k?.strength ?? 0.5, downbeat: (i - one) % 4 == 0, loud: k?.loud) }
        o.tempo = .init(bpm: bpm, confidence: 1, alternatives: m.tempo.alternatives); return o
    }
    static func doubled(_ m: BeatMap) -> BeatMap { let t = m.beats.map(\.t); return with(m, times: zip(t, t.dropFirst()).flatMap { [$0, ($0 + $1) / 2] } + (t.last.map { [$0] } ?? []), bpm: m.tempo.bpm * 2) }
    static func halved(_ m: BeatMap) -> BeatMap {
        let one = m.beats.firstIndex(where: \.downbeat) ?? 0; return with(m, times: m.beats.enumerated().filter { ($0.offset - one) % 2 == 0 }.map(\.element.t), bpm: m.tempo.bpm / 2)
    }
    static func shifted(_ m: BeatMap, by d: Double) -> BeatMap { var o = m; o.beats = m.beats.map { var b = $0; b.t += d; return b }.filter { $0.t >= 0 }; return o }
}

extension Clip {
    /// The same clip, lasting `length` seconds on the timeline. A video that is too short starts earlier, and only then slows down.
    func fitted(to length: Double) -> Clip {
        var c = self; let length = max(0.1, length)
        c.move = move?.scaled(length / max(0.01, duration))
        guard media.kind == .video else { c.sourceDuration = length; return c }
        let per = duration / max(0.001, sourceDuration), need = length / per
        if need <= media.duration { c.sourceDuration = need; c.sourceStart = max(0, min(sourceStart, media.duration - need)) } else { c.sourceStart = 0; c.sourceDuration = media.duration; c.speed = max(0.1, speed * media.duration / need) }
        c.keys = keys.filter { $0.t <= length + 0.01 }; c.volumeKeys = volumeKeys?.filter { $0.t <= length + 0.01 }; c.lookKeys = lookKeys?.filter { $0.t <= length + 0.01 }
        return c
    }
}
