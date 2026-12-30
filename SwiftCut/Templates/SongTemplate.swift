import Foundation

/// Listens to where a song is quiet, where it opens up and where its beats are, and writes a template for exactly that song.
/// The dances come in phrases of eight beats taken from the motion templates; which one goes where follows the song's energy, and `seed` gives another.
enum SongTemplate {
    struct Made { var template: Template; var from: Double }        // from: where in the song the video begins
    private struct Dice { var s: UInt64; mutating func pick(_ n: Int) -> Int { s = s &* 6364136223846793005 &+ 1442695040888963407; return n > 0 ? Int((s >> 33) % UInt64(n)) : 0 } }

    /// The song's own beats, at a pace that is good to watch: every other one of a very fast count, halves of a very slow one.
    static func grid(_ m: BeatMap) -> [Double] {
        var g = m.beats.map(\.t); guard g.count > 8 else { return g }
        func pace(_ x: [Double]) -> Double { (x[x.count - 1] - x[0]) / Double(x.count - 1) }
        while g.count > 16, pace(g) < 0.36 {
            let one = m.beats.first(where: \.downbeat).flatMap { d in g.firstIndex { abs($0 - d.t) < 0.01 } } ?? 0
            g = g.enumerated().filter { ($0.offset - one) % 2 == 0 }.map(\.element)
        }
        while pace(g) > 0.85 { g = zip(g, g.dropFirst()).flatMap { [$0, ($0 + $1) / 2] } + [g[g.count - 1]] }
        // The first beats of a quiet opening are easily missed: the count goes on back to the start.
        let p = pace(Array(g.prefix(17))); while g[0] - p > -0.08 { g.insert(max(0, g[0] - p), at: 0) }
        return g
    }
    static func make(_ m: BeatMap, seconds: Double, seed: Int, look: Look = .none, aspect: Aspect = .tall, name: String = "") -> Made? {
        let g = grid(m), bank = MotionTemplates.phrases; guard g.count >= 17, !bank.isEmpty else { return nil }
        let beat = (g[g.count - 1] - g[0]) / Double(g.count - 1)
        func near(_ t: Double) -> Int { g.indices.min { abs(g[$0] - t) < abs(g[$1] - t) } ?? 0 }
        func time(_ x: Double) -> Double { let i = min(g.count - 2, max(0, Int(x))); return g[i] + (g[i + 1] - g[i]) * (x - Double(i)) }
        func energy(_ t: Double) -> BeatMap.Section.Energy { m.sections.first { t >= $0.start && t < $0.end }?.energy ?? .medium }

        // Eight beats that hold back, then the drop. A song without one begins on its first full bar.
        var beats = max(16, Int((seconds / beat / 8).rounded()) * 8), start = near(m.beats.first(where: \.downbeat)?.t ?? g[0]), opening = false
        if let d = BeatSync.drop(m).map({ near(m.beats[$0].t) }), d >= 8, d + 8 < g.count { start = d - 8; opening = true }
        beats = min(beats, (g.count - 1 - start) / 8 * 8)
        if beats < 16 { start = max(0, g.count - 17); beats = 16; opening = false }

        var dice = Dice(s: UInt64(truncatingIfNeeded: seed &* 7919 &+ 17)), used: [Int] = [], shots: [MotionTemplates.Shot] = []
        for k in 0..<(beats / 8) {
            let e = energy(time(Double(start + k * 8) + 0.5)), last = k == beats / 8 - 1
            let want: MotionTemplates.Part = k == 0 && opening ? .opening : opening && k == 1 ? .drop : last ? .ending : e == .low ? .opening : k == 0 ? .drop : .middle
            var from = bank.indices.filter { bank[$0].part == want && !used.contains($0) }; if from.isEmpty { from = bank.indices.filter { bank[$0].part == want } }
            guard !from.isEmpty else { return nil }
            let i = from[dice.pick(from.count)]; used.append(i); var next = bank[i].shots
            join(&shots, &next); shots += next
        }
        var at = Double(start), slots: [Template.Slot] = []
        for s in shots {
            let a = time(at), b = time(at + s.beats); var v = Move(stage: s.stage, enter: s.enter, leave: s.leave, hold: s.hold, power: s.power, count: s.count)
            v.hits = s.hits.map { Move.Hit(t: max(0, time(at + $0.t) - a), kind: $0.kind, power: $0.power) }
            var o = Template.Slot(length: max(0.12, b - a)); o.move = v; o.look = look; o.accepts = .any; slots.append(o); at += s.beats
        }
        var t = Template(name: name, slots: slots); t.aspect = aspect; t.bpm = 60 / beat; if opening { t.drop = time(Double(start + 8)) - time(Double(start)) }
        return Made(template: t, from: time(Double(start)))
    }
    /// Two phrases that weren't written for each other: the second comes in the way the first goes out.
    private static func join(_ a: inout [MotionTemplates.Shot], _ b: inout [MotionTemplates.Shot]) {
        guard let l = a.indices.last, !b.isEmpty else { return }
        let free: Set<Move.Stage> = [.full, .card, .depth, .ring, .pile]
        if free.contains(b[0].stage) { if a[l].leave == .none, a[l].stage != .wall { a[l].leave = b[0].enter == .none ? .zoom : b[0].enter }; b[0].enter = a[l].leave == .none ? .none : a[l].leave } else { a[l].leave = .none }
    }
    /// Pictures and a song in; a finished project out.
    static func project(_ media: [Media], song: AudioItem, map: BeatMap, seconds: Double, seed: Int, look: Look, aspect: Aspect, id: UUID) -> Project? {
        guard !media.isEmpty, let m = make(map, seconds: seconds, seed: seed, look: look, aspect: aspect, name: song.name) else { return nil }
        var p = Project(name: song.name); p.id = id; p.aspect = aspect
        p.clips = m.template.slots.enumerated().map { Template.fit(media[$0.offset % media.count], $0.element, round: $0.offset / media.count) }
        var a = song; a.start = 0; a.sourceStart = m.from; a.duration = min(max(0.2, a.total - m.from), p.mainEnd); a.fadeOut = min(1, a.duration / 5); BeatSync.mark(&a, map); p.audios = [a]; return p
    }
}
