import Foundation

/// Listens to where a song is quiet, where it opens up and where its beats are, and writes a template for exactly that song.
/// The dances come in phrases of eight beats taken from the motion templates; which one goes where follows the song's energy, and `seed` gives another.
enum SongTemplate {
    struct Made { var template: Template; var from: Double }        // from: where in the song the video begins
    private struct Dice { var s: UInt64; mutating func pick(_ n: Int) -> Int { s = s &* 6364136223846793005 &+ 1442695040888963407; return n > 0 ? Int((s >> 33) % UInt64(n)) : 0 } }

    /// The song's own beats, at a pace that is good to watch: every other one of a very fast count, halves of a very slow one.
    static func grid(_ m: BeatMap, floor: Double = 0) -> [Double] {
        var g = m.beats.map(\.t); guard g.count > 8 else { return g }
        func pace(_ x: [Double]) -> Double { (x[x.count - 1] - x[0]) / Double(x.count - 1) }
        while g.count > 16, pace(g) < 0.36 {
            let one = m.beats.first(where: \.downbeat).flatMap { d in g.firstIndex { abs($0 - d.t) < 0.01 } } ?? 0
            g = g.enumerated().filter { ($0.offset - one) % 2 == 0 }.map(\.element)
        }
        while pace(g) > 0.85 { g = zip(g, g.dropFirst()).flatMap { [$0, ($0 + $1) / 2] } + [g[g.count - 1]] }
        // The first beats of a quiet opening are easily missed: the count goes on back to the start.
        let p = pace(Array(g.prefix(17))); while g[0] - p > floor - 0.08 { g.insert(max(floor, g[0] - p), at: 0) }
        return g
    }
    static func make(_ m: BeatMap, seconds: Double, seed: Int, look given: Look = .none, aspect: Aspect = .tall, name: String = "", mood: Bool = false, photos: Int = 9, floor: Double = 0) -> Made? {
        var look = given
        let g = grid(m, floor: floor), bank = MotionTemplates.phrases; guard g.count >= 17, !bank.isEmpty else { return nil }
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
        if mood {
            let fit = MotionTemplates.moods.filter { photos > 1 || $0.one }; guard !fit.isEmpty else { return nil }
            let m = fit[dice.pick(fit.count)]; if given == .none { look = m.look }
            shots = [m.opening] + stretch(m.rest, to: Double(beats - 8))
        } else { for k in 0..<(beats / 8) {
            let e = energy(time(Double(start + k * 8) + 0.5)), last = k == beats / 8 - 1
            let want: MotionTemplates.Part = k == 0 && opening ? .opening : opening && k == 1 ? .drop : last ? .ending : e == .low ? .opening : k == 0 ? .drop : .middle
            var from = bank.indices.filter { bank[$0].part == want && !used.contains($0) }; if from.isEmpty { from = bank.indices.filter { bank[$0].part == want } }
            guard !from.isEmpty else { return nil }
            let i = from[dice.pick(from.count)]; used.append(i); var next = bank[i].shots
            join(&shots, &next); shots += next
        } }
        var at = Double(start), slots: [Template.Slot] = []
        for s in shots {
            let a = time(at), b = time(at + s.beats); var v = Move(stage: s.stage, enter: s.enter, leave: s.leave, hold: s.hold, power: s.power, count: s.count)
            // The cues that come at once are what the eye hears: each is moved onto the nearest thing in the song.
            var pins: [(beat: Double, t: Double)] = []
            for q in Set((s.score?["g"] ?? []).filter { $0[2] == 3 && $0[0] > 0.3 && $0[0] < s.beats - 0.3 }.map { $0[0] }).sorted() {
                let want = time(at + q); if let n = m.onsets.min(by: { abs($0 - want) < abs($1 - want) }), abs(n - want) < beat * 0.2, n - a > (pins.last?.t ?? 0) + 0.05 { pins.append((q, n - a)) }
            }
            func when(_ q: Double) -> Double {
                let l = [(beat: 0.0, t: 0.0)] + pins + [(beat: s.beats, t: b - a)]; guard let i = l.firstIndex(where: { q <= $0.beat }), i > 0 else { return q <= 0 ? 0 : b - a }
                let u = l[i - 1], w = l[i]; return u.t + (w.t - u.t) * (q - u.beat) / max(0.001, w.beat - u.beat)
            }
            v.score = s.score?.mapValues { $0.map { [when($0[0]), $0[1], $0[2]] } }
            v.hits = s.hits.map { h -> Move.Hit in
                let from = max(0, time(at + h.t) - a); return Move.Hit(t: from, kind: h.kind, power: h.power, length: h.length.map { max(0.02, time(at + h.t + $0) - a - from) })
            }
            var o = Template.Slot(length: max(0.12, b - a)); o.move = v; o.look = look; o.accepts = .any; slots.append(o); at += s.beats
        }
        var t = Template(name: name, slots: slots); t.aspect = aspect; t.bpm = 60 / beat; if opening { t.drop = time(Double(start + 8)) - time(Double(start)) }
        return Made(template: t, from: time(Double(start)))
    }
    /// The part after the drop, made as long as is needed: the last picture stays longer or leaves sooner, with a swell on every bar.
    private static func stretch(_ l: [MotionTemplates.Shot], to n: Double) -> [MotionTemplates.Shot] {
        var out: [MotionTemplates.Shot] = [], sum = 0.0
        for s in l where sum < n - 0.01 { var x = s; x.beats = min(s.beats, n - sum); out.append(x); sum += x.beats }
        guard let k = out.indices.last else { return out }
        let old = out[k].beats, all = old + n - sum; out[k].beats = all
        out[k].hits.removeAll { $0.kind == .dust || $0.t > all - 1 }; out[k].hits.append(.init(t: 0, kind: .dust, power: 1, length: all))
        // One bar of the score, played again for as long as the picture stays; the light goes down at the very end.
        for (c, cues) in out[k].score ?? [:] {
            var x = cues.filter { $0[0] < min(old, all) - (c == "g" ? 2.61 : 0) }; let bar = cues.filter { $0[0] >= 3.98 && $0[0] < 7.98 && (c != "g" || $0[0] < old - 2.61) }
            if all > old + 1, !bar.isEmpty { x.removeAll { $0[0] >= old - 4.02 }; var o = old - 8; while o + 4 < all - 2 { x += bar.map { [$0[0] + o, $0[1], $0[2]] }; o += 4 } }
            x = x.filter { $0[0] < all - 0.05 }
            if c == "g" { x.removeAll { $0[0] > all - 2.62 }; x += [[all - 2.6, 1, 0], [all - 0.3, 0, 4]] } else if let l = x.last, let rest = Move.rest[c], l[1] != rest { x.append([min(all, l[0] + 0.3), rest, 1]) }
            out[k].score?[c] = x
        }
        return out
    }
    /// Two phrases that weren't written for each other: the second comes in the way the first goes out.
    private static func join(_ a: inout [MotionTemplates.Shot], _ b: inout [MotionTemplates.Shot]) {
        guard let l = a.indices.last, !b.isEmpty else { return }
        let free: Set<Move.Stage> = [.full, .card, .depth, .ring, .pile]
        if free.contains(b[0].stage) { if a[l].leave == .none, a[l].stage != .wall { a[l].leave = b[0].enter == .none ? .zoom : b[0].enter }; b[0].enter = a[l].leave == .none ? .none : a[l].leave } else { a[l].leave = .none }
    }
    /// Pictures and a song in; a finished project out.
    static func project(_ media: [Media], song: AudioItem, map: BeatMap, seconds: Double, seed: Int, look: Look, aspect: Aspect, id: UUID, mood: Bool = false, words: String = "", floor: Double = 0) -> Project? {
        guard !media.isEmpty, let m = make(map.starting(at: floor), seconds: seconds, seed: seed, look: look, aspect: aspect, name: song.name, mood: mood, photos: media.count, floor: floor) else { return nil }
        var p = Project(name: song.name); p.id = id; p.aspect = aspect
        p.clips = m.template.slots.enumerated().map { Template.fit(media[$0.offset % media.count], $0.element, round: $0.offset / media.count) }
        var a = song; a.start = 0; a.sourceStart = m.from; a.duration = min(max(0.2, a.total - m.from), p.mainEnd); a.fadeOut = min(1, a.duration / 5); BeatSync.mark(&a, map); p.audios = [a]
        let start = mood ? p.clips[0].duration : (m.template.drop ?? 0); if let t = lyrics(words, map, songFrom: m.from, start: start, end: p.mainEnd - 0.4) { p.texts.append(t) }
        return p
    }
    /// Words someone typed, one at a time, each beginning where something is heard. Longer words stay longer.
    static func lyrics(_ s: String, _ m: BeatMap, songFrom: Double, start: Double, end: Double) -> TextItem? {
        let w = s.split(whereSeparator: { $0.isWhitespace }).prefix(200).map(String.init); guard !w.isEmpty, end - start > 1 else { return nil }
        let heard = m.onsets.map { $0 - songFrom }.filter { $0 > start - 0.05 && $0 < end }, size = w.map { 2 + Double($0.count) }, total = size.reduce(0, +)
        let pace = min((end - start) / total, 0.95 / (total / Double(w.count)))       // never slower than about a word a second
        var at = start, begins: [Double] = []
        for z in size {
            var t = at; if let n = heard.min(by: { abs($0 - at) < abs($1 - at) }), abs(n - at) < 0.16 { t = n }
            if let l = begins.last, t - l < 0.14 { t = l + 0.14 }; begins.append(min(t, end)); at += z * pace
        }
        let stop = min(end, max(at, (begins.last ?? start) + 0.3)), first = begins[0]; var x = TextItem(text: w.joined(separator: " "), start: first, duration: max(0.3, stop - first))
        x.words = w.enumerated().map { i, v in Word(text: v, t: begins[i] - first, d: max(0.1, (i + 1 < w.count ? begins[i + 1] : stop) - begins[i])) }
        x.style.words = .oneByOne; x.style.font = "SCHeavy"; x.style.size = 96; x.pose.y = -0.34; return x
    }
}
