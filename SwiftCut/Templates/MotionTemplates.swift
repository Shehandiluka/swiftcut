import Foundation

/// Templates where every photo performs. They are written in beats in Tools/motion/templates.py and kept in motion.json.
/// All of their songs hold back for two bars and then drop, so the ninth beat is where everything begins.
enum MotionTemplates {
    struct Shot: Decodable { var beats: Double, stage: Move.Stage, enter: Move.Swing, leave: Move.Swing, hold: Move.Hold, hits: [Move.Hit], power: Double, count: Int?, score: [String: [[Double]]]? }
    enum Part { case opening, drop, middle, ending }
    struct Phrase { var part: Part; var shots: [Shot] }
    private struct Line: Decodable {
        var id: UUID, key: String, si: String, en: String, song: String, look: Look, tint: String, group: String, one: Bool, mood: Bool, shots: [Shot]
    }
    static let dropBeat = 8.0
    private static let lines: [Line] = {
        guard let u = Bundle.main.url(forResource: "motion", withExtension: "json"), let d = try? Data(contentsOf: u) else { return [] }
        return (try? JSONDecoder().decode([Line].self, from: d)) ?? []
    }()
    /// Every eight beats that stand on their own, for making new templates out of.
    static let phrases: [Phrase] = lines.filter { !$0.mood }.flatMap { l -> [Phrase] in
        var out: [Phrase] = [], now: [Shot] = [], sum = 0.0, start = 0.0; let whole = l.shots.reduce(0.0) { $0 + $1.beats }
        for s in l.shots {
            now.append(s); sum += s.beats; guard sum.truncatingRemainder(dividingBy: 8) == 0 || sum == whole else { continue }
            if sum - start == 8 { out.append(Phrase(part: start == 0 ? .opening : sum == whole ? .ending : start == 8 ? .drop : .middle, shots: now)) }
            now = []; start = sum
        }
        return out
    }
    /// The dark opening and what follows it, for each mood; `one` is for a single photo.
    static let moods: [(one: Bool, look: Look, opening: Shot, rest: [Shot])] = lines.filter(\.mood).compactMap { l in l.shots.first.map { (l.one, l.look, $0, Array(l.shots.dropFirst())) } }
    static let moody: Set<UUID> = Set(lines.filter(\.mood).map(\.id))
    static let all: [Template] = lines.map { l in
        let bpm = Music.all.first { $0.id == l.song }?.bpm ?? 120, beat = 60 / bpm
        var t = Template(name: L(l.si, l.en), slots: l.shots.map { s in
            var m = Move(stage: s.stage, enter: s.enter, leave: s.leave, hold: s.hold, hits: s.hits, power: s.power, count: s.count, score: s.score); m = m.scaled(beat)
            var o = Template.Slot(length: s.beats * beat); o.look = l.look; o.move = m; o.accepts = .any; return o
        })
        t.id = l.id; t.music = l.song; t.tint = l.tint; t.bpm = bpm; t.drop = dropBeat * beat; return t
    }
    static let group: [UUID: String] = Dictionary(uniqueKeysWithValues: lines.map { ($0.id, $0.group) })
    static let groups: [String] = lines.reduce(into: []) { if !$0.contains($1.group) { $0.append($1.group) } }
    /// One photo is enough for these.
    static let single: Set<UUID> = Set(lines.filter(\.one).map(\.id))
    /// The film that shows it, drawn beforehand from the same numbers.
    static func film(_ t: Template) -> URL? { lines.first { $0.id == t.id }.flatMap { Bundle.main.url(forResource: "film-" + $0.key, withExtension: "mp4") } }
}

extension BeatSync {
    /// Where a song opens up: the beat after which it is much louder than before it. Early ones win when several are alike. Nil for a song that never changes.
    static func drop(_ m: BeatMap) -> Int? {
        let v = m.beats.map { $0.loud ?? $0.strength }; guard v.count > 16 else { return nil }
        func mean(_ a: Int, _ b: Int) -> Double { v[a..<b].reduce(0, +) / Double(b - a) }
        var best = (i: -1, score: 0.3)
        for i in 4..<(v.count - 8) {
            let far = mean(i, i + 8) - mean(max(0, i - 8), i), near = mean(i, i + 2) - mean(i - 2, i), score = far + 0.5 * near - 0.0015 * m.beats[i].t
            if score > best.score { best = (i, score) }
        }
        return best.i < 0 ? nil : best.i
    }
    /// Moves a motion template onto another song: its beats become the song's, and its drop falls on the song's drop.
    static func follow(_ p: Project, _ t: Template, _ map: BeatMap, floor: Double = 0) -> (project: Project, from: Double)? {
        guard let bpm = t.bpm, bpm > 30, t.slots.contains(where: { $0.move != nil || $0.clip?.move != nil }), map.isSure, map.tempo.bpm > 20 else { return nil }
        // A song counted at half or double pace is danced to at the pace the template was made for.
        var beat = 60 / map.tempo.bpm; let own = 60 / bpm
        while beat > own * 1.45 { beat /= 2 }; while beat < own / 1.45 { beat *= 2 }
        let lead = t.drop ?? 0, before = Int((lead / own).rounded()), first = map.beats.first(where: \.downbeat)?.t ?? 0
        var from = first
        if let d = drop(map) { from = map.beats[d].t - Double(before) * beat; while from < floor - 0.05 { from += beat * 4 } }
        var at = 0.0; let marks = p.clips.map { c -> Double in at += c.duration / own * beat; return at }
        return (fit(p, marks: marks), max(floor, from))
    }
}
