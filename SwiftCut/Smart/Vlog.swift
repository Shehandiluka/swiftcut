import AVFoundation
import Foundation

/// Makes a finished vlog out of a day's clips.
///
/// 1. `look` watches and listens to each clip once, on the phone: which moments are sharp, lit and lively, where someone talks, where the face is.
/// 2. `choose` picks what goes in: whole sentences first, then the best pictures of every clip, until the wished length is full.
/// 3. `lay` turns the choice into an ordinary project: cuts on the beat, slow motion, movement, colour, titles and sound.
///
/// Everything is kept beside the project, so a change ("shorter", "another shot there") is made on the plan and laid again without watching anything twice.
struct Vlog: Codable, Equatable {
    static let file = "vlog.json"
    enum Style: String, Codable, CaseIterable, Identifiable { case travel, daily, energy, calm
        var id: String { rawValue }
        var name: String { switch self { case .travel: return "Travel"; case .daily: return "Daily"; case .energy: return "Energy"; case .calm: return "Calm" } }
        var about: String { switch self { case .travel: return L("Cinematic පාට, slow motion, ලොකු දසුන්", "Cinematic colour, slow motion, wide views"); case .daily: return L("ස්වාභාවික, කතාවට මුල් තැන", "Natural, the talking leads"); case .energy: return L("ඉක්මන් cuts, beat එකට", "Quick cuts on the beat"); case .calm: return L("හෙමින්, දිග shots, මෘදු", "Slow, long and soft") } }
        var icon: String { switch self { case .travel: return "airplane"; case .daily: return "sun.max"; case .energy: return "flame"; case .calm: return "leaf" } }
        /// How long an ordinary shot stays, in seconds.
        var shot: Double { switch self { case .travel: return 2.6; case .daily: return 2.3; case .energy: return 1.25; case .calm: return 3.8 } }
        var rhythm: [Double] { switch self { case .travel: return [1.3, 0.8, 1, 0.7, 1.2]; case .daily: return [1.1, 0.9, 1]; case .energy: return [1.6, 0.8, 0.8, 1.15, 0.65]; case .calm: return [1.1, 1] } }
        var look: Look { switch self { case .travel: return .teal; case .daily: return .golden; case .energy: return .vivid; case .calm: return .film } }
        var joins: [TransitionKind] { switch self { case .travel: return [.warp, .dissolve, .whip]; case .daily: return [.dissolve, .slide]; case .energy: return [.whip, .flash, .zoom]; case .calm: return [.dissolve, .fadeBlack] } }
        /// Short accents: light, a mirrored picture, blur.
        var accents: [Fx] { switch self { case .travel: return [.leak, .blurIn, .mirror]; case .daily: return [.leak, .blurIn]; case .energy: return [.mirror, .rgb, .zoomBlur]; case .calm: return [.blurIn] } }
        var song: String { switch self { case .travel: return "beat"; case .daily: return "lofi"; case .energy: return "baila"; case .calm: return "calm" } }
        var font: String { switch self { case .travel: return "SCPoster"; case .daily: return "SCRound"; case .energy: return "SCHeavy"; case .calm: return "SCClassic" } }
    }
    enum Slow: String, Codable, CaseIterable { case none, some, much }

    /// The answers to what the app asks.
    struct Options: Codable, Equatable {
        var length = 60.0
        var shapes: [Aspect] = [.tall]
        var style = Style.travel
        var talk = true
        var subtitles = true
        var language = "si"
        var music = 0.8               // 0: none
        var slow = Slow.some
        var effects = true
        var ambient = true
        var byTime = true
        var title = "", place = "", ending = ""
        var pace = 1.0                // above 1: longer shots
    }
    struct Span: Codable, Equatable { var a: Double, b: Double; var length: Double { b - a } }
    struct Mark: Codable, Equatable { var t: Double, good: Double, move: Double, light: Double }
    /// One clip, once it has been watched.
    struct Shot: Codable, Equatable {
        var media: Media
        var filmed: Date?
        var fps = 30.0
        var marks: [Mark] = []
        var talk: [Span] = []
        var faceX: Double?, faceY: Double?
        var length: Double { media.kind == .photo ? 0 : media.duration }
    }
    struct Moment: Codable, Equatable { var shot: Int, from: Double, length: Double; var score = 0.0, move = 0.0
        func meets(_ o: Moment) -> Bool { shot == o.shot && min(from + length, o.from + o.length) - max(from, o.from) > min(length, o.length) * 0.4 }
    }
    /// One picture of the finished vlog.
    struct Cut: Codable, Equatable, Identifiable {
        enum Kind: String, Codable { case talk, scene, hook }
        var id = UUID()
        var kind: Kind
        var moment: Moment
        var speed = 1.0
        var ramp = false
        var over: Moment?             // shown on top of a long sentence
        /// Seconds on the timeline, before the beat has its say.
        var length: Double { moment.length / speed }
    }
    struct Heard: Codable, Equatable { var shot: Int, from: Double, length: Double; var words: [Word] }

    var options = Options()
    var shots: [Shot] = []
    var cuts: [Cut] = []
    var spare: [Moment] = []
    var removed: [Moment] = []
    var heard: [Heard] = []
    var song: AudioItem?
    var map: BeatMap?
    var take = 0

    var talks: Bool { shots.contains { !$0.talk.isEmpty } }
    /// All the footage there is, in seconds.
    var footage: Double { shots.reduce(0) { $0 + $1.length } }

    static func url(_ id: UUID) -> URL { Store.folder(id).appendingPathComponent(file) }
    static func read(_ id: UUID) -> Vlog? { (try? Data(contentsOf: url(id))).flatMap { try? ProjectFile.decoder.decode(Vlog.self, from: $0) } }
    func write(_ id: UUID) throws { try ProjectFile.encoder.encode(self).write(to: Vlog.url(id), options: .atomic) }
}

// MARK: watching
extension Vlog {
    static func look(_ m: Media, in id: UUID) async throws -> Shot {
        let u = Store.url(id, m.file); var s = Shot(media: m)
        guard m.kind == .video else { if let f = await AutoEdit.face(u, at: 0) { s.faceX = f.x; s.faceY = f.y }; return s }
        let asset = AVURLAsset(url: u)
        if let d = try? await asset.load(.creationDate), let v = try? await d.load(.dateValue) { s.filmed = v }
        if let t = try? await asset.loadTracks(withMediaType: .video).first, let r = try? await t.load(.nominalFrameRate), r > 1 { s.fps = Double(r) }
        s.marks = try await marks(u, length: m.duration)
        if m.hasAudio { let c = Clip(media: m, sourceDuration: min(300, m.duration)); if let t = try await AutoEdit.talk(c, u) { s.talk = Editor.spoken(t, length: m.duration).map { Span(a: $0.start, b: $0.end) } } }
        let at = s.talk.first.map { $0.a + min(1, $0.length / 2) } ?? m.duration / 2
        if let f = await AutoEdit.face(u, at: at) { s.faceX = f.x; s.faceY = f.y }
        return s
    }
    /// How good one frame is: sharp, neither dark nor burnt out, alive but not shaking.
    private static func mark(_ px: [UInt8], _ w: Int, _ h: Int, _ t: Double, last: [UInt8], before: Double) -> Mark {
        var edge = 0, sum = 0, move = 0
        for y in stride(from: 1, to: h - 1, by: 2) { for x in stride(from: 1, to: w - 1, by: 2) {
            let i = y * w + x, v = Int(px[i]), a = Int(px[i + 1]), b = Int(px[i + w]); edge += abs(v - a); edge += abs(v - b); sum += v
            if !last.isEmpty { let l = Int(last[i]); move += abs(v - l) }
        } }
        let k = Double(max(1, (w / 2 - 1) * (h / 2 - 1)))
        let light: Double = Double(sum) / k / 255, sharp: Double = min(1, Double(edge) / k / 22), motion: Double = Double(move) / k / 255
        let lit: Double = 1 - min(1, abs(light - 0.48) * 1.8)
        let lively: Double = motion < 0.12 ? min(1, motion * 14) : max(0, 1 - (motion - 0.12) * 6)
        let jerk: Double = min(1, abs(motion - before) * 8)
        var good: Double = sharp * 0.42; good += lit * 0.28; good += lively * 0.3; good -= jerk * 0.25
        return Mark(t: t, good: max(0, good), move: motion, light: light)
    }
    /// Six looks a second. Of a long clip five stretches are watched, spread over all of it.
    static func marks(_ u: URL, length: Double) async throws -> [Mark] {
        var parts: [(Double, Double)] = [(0, length)]
        if length > 40 { let gap: Double = (length - 8) / 4; parts = []; for i in 0..<5 { parts.append((gap * Double(i), 8)) } }
        var out: [Mark] = []
        for (from, len) in parts {
            var last: [UInt8] = [], seen = -1.0, before = 0.0
            try await Frames.grey(u, from: from, length: len, width: 96) { (px: [UInt8], w: Int, h: Int, t: Double) -> Bool in
                if t - seen < 0.16 { return true }
                let m: Mark = Vlog.mark(px, w, h, t, last: last, before: before)
                seen = t; last = px; before = m.move; out.append(m); return true
            }
        }
        return out.sorted { $0.t < $1.t }
    }
}

// MARK: choosing
extension Vlog {
    /// Small, repeatable differences, so "another version" really is another one and the same request gives the same answer.
    struct Dice { var s: UInt64; mutating func roll() -> Double { s &+= 0x9E37_79B9_7F4A_7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return Double((z ^ (z >> 31)) >> 11) / 9_007_199_254_740_992 } }

    var order: [Int] {
        let all = Array(shots.indices); guard options.byTime, !shots.isEmpty, shots.allSatisfy({ $0.filmed != nil }) else { return all }
        return all.sorted { a, b in let x = shots[a].filmed!, y = shots[b].filmed!; return x == y ? a < b : x < y }
    }
    /// The best places of a clip, `length` source seconds long, none of them over another.
    func moments(_ i: Int, length: Double, avoiding used: [Moment]) -> [Moment] {
        let s = shots[i]
        if s.media.kind == .photo { let m = Moment(shot: i, from: 0, length: length, score: 0.55); return (used + removed).contains { $0.shot == i } ? [] : [m] }
        let len = min(length, max(0.4, s.length - 0.05)); guard s.length > 0.4 else { return [] }
        var all: [Moment] = []
        for m in s.marks where m.t + len <= s.length - 0.02 {
            let inside = s.marks.filter { $0.t >= m.t && $0.t <= m.t + len }; guard !inside.isEmpty else { continue }
            var sum = 0.0, low = 9.0, move = 0.0; for x in inside { sum += x.good; low = min(low, x.good); move += x.move }
            let n = Double(inside.count); var score: Double = sum / n * 0.7 + low * 0.3
            // Half a sentence behind music is worse than none.
            if s.talk.contains(where: { min($0.b, m.t + len) - max($0.a, m.t) > 0.3 }) { score -= 0.18 }
            all.append(Moment(shot: i, from: m.t, length: len, score: score, move: move / n))
        }
        if all.isEmpty { all = [Moment(shot: i, from: max(0, (s.length - len) / 2), length: len, score: 0.3)] }
        var out: [Moment] = []
        for m in all.sorted(by: { $0.score > $1.score }) where out.count < 4 && !(out + used + removed).contains(where: { $0.meets(m) }) { out.append(m) }
        return out
    }
    /// Decides what is in the vlog. Returns nil-free, ordered cuts; `spare` keeps good moments for later changes.
    mutating func choose() {
        let o = options, path = order, avg = max(0.7, o.style.shot * o.pace); var dice = Dice(s: UInt64(take) &* 7919 &+ 17), said: [Cut] = [], used: [Moment] = []
        // Sentences. Each clip with talk gets its share, and what is left over goes round again.
        if o.talk {
            let speakers = path.filter { !shots[$0].talk.isEmpty }, room = o.length * (o.style == .energy ? 0.4 : 0.6)
            var left = room, next = [Int](repeating: 0, count: shots.count); let share = room / Double(max(1, speakers.count))
            for round in 0..<2 {
                for i in speakers {
                    var mine = round == 0 ? share : left
                    while next[i] < shots[i].talk.count, mine > 0.5, left > 0.5 {
                        let t = shots[i].talk[next[i]]; var len = t.length; let first = next[i] == 0 && round == 0
                        if len > mine * 1.35 { if first { len = min(len, max(4, mine * 1.35)) } else { break } }
                        next[i] += 1; let m = Moment(shot: i, from: t.a, length: len, score: 1)
                        if len < 0.6 || removed.contains(where: { $0.meets(m) }) { continue }
                        said.append(Cut(kind: .talk, moment: m)); used.append(m); mine -= len; left -= len
                    }
                }
            }
        }
        // Pictures.
        let spoken = said.reduce(0) { $0 + $1.length }, room = max(0, o.length - spoken)
        var pool: [Moment] = []
        for i in path { for m in moments(i, length: avg * 1.15, avoiding: used) { var x = m; if take > 0 { x.score += (dice.roll() - 0.5) * 0.24 }; if o.talk, !shots[i].talk.isEmpty { x.score -= 0.12 }; pool.append(x) } }
        var want = Int((room / avg).rounded()); if room > 0.8 { want = max(1, want) }
        var picked: [Moment] = [], count: [Int: Int] = [:]
        // First one from every clip, if there is room; otherwise the best clips, keeping the beginning and the end of the day.
        var best: [Moment] = []; for i in path { if let m = pool.filter({ $0.shot == i }).max(by: { $0.score < $1.score }), !(o.talk && said.contains { $0.moment.shot == i }) { best.append(m) } }
        if best.count > want {
            let ends = [best.first?.shot, best.last?.shot]
            best = Array(best.sorted { a, b in let x = a.score + (ends.contains(a.shot) ? 1 : 0), y = b.score + (ends.contains(b.shot) ? 1 : 0); return x > y }.prefix(want))
        }
        for m in best { picked.append(m); count[m.shot, default: 0] += 1 }
        pool.removeAll { m in picked.contains(m) }
        while picked.count < want, !pool.isEmpty {
            func worth(_ m: Moment) -> Double { m.score - 0.1 * Double(count[m.shot] ?? 0) }
            let k = pool.indices.max { worth(pool[$0]) < worth(pool[$1]) }!, m = pool.remove(at: k); picked.append(m); count[m.shot, default: 0] += 1
        }
        // With too few pictures each may stay a little longer.
        let stretch = picked.isEmpty ? 1 : min(1.6, max(1, room / (Double(picked.count) * avg))), place = Dictionary(uniqueKeysWithValues: path.enumerated().map { ($1, $0) })
        picked.sort { a, b in a.shot == b.shot ? a.from < b.from : (place[a.shot] ?? 0) < (place[b.shot] ?? 0) }
        var scenes: [Cut] = []
        for (n, m) in picked.enumerated() { scenes.append(scene(m, seconds: avg * stretch * o.style.rhythm[n % o.style.rhythm.count], n: n)) }
        var all = said + scenes
        all.sort { a, b in a.moment.shot == b.moment.shot ? a.moment.from < b.moment.from : (place[a.moment.shot] ?? 0) < (place[b.moment.shot] ?? 0) }
        // Something else to look at during a long sentence.
        if o.effects { for i in all.indices where all[i].kind == .talk && all[i].length > 6 { if let k = pool.indices.filter({ pool[$0].shot != all[i].moment.shot }).max(by: { pool[$0].score < pool[$1].score }) { var m = pool.remove(at: k); m.length = min(m.length, 2.6); all[i].over = m } } }
        // Three quick glimpses of what is to come.
        if o.effects, o.length >= 40, o.style != .calm, scenes.count >= 7 {
            let top = scenes.dropFirst(2).filter { $0.moment.length > 1 }.sorted { $0.moment.score > $1.moment.score }.prefix(3)
            all.insert(contentsOf: top.map { (c: Cut) -> Cut in var m = c.moment; m.from += min(0.4, m.length * 0.2); m.length = 0.7; return Cut(kind: .hook, moment: m) }, at: 0)
        }
        cuts = all; spare = pool.sorted { $0.score > $1.score }
    }
    /// A picture with its speed. Only clips filmed at 50 frames a second or more are really slowed; slowing others would stutter.
    func scene(_ m: Moment, seconds: Double, n: Int) -> Cut {
        var c = Cut(kind: .scene, moment: m); let s = shots[m.shot]
        guard s.media.kind == .video else { c.moment.length = seconds; return c }
        let calm = m.move > 0.008 && m.move < 0.11
        if options.slow != .none, calm, options.slow == .much || n % 3 == 1 { c.speed = s.fps >= 100 ? 0.4 : s.fps >= 50 ? 0.5 : options.slow == .much ? 0.8 : 1 }
        else if options.effects, options.style == .travel || options.style == .energy, n % 5 == 3, seconds > 1.1 { c.ramp = true }
        let need = seconds * c.speed; c.moment.length = min(need, max(0.3, s.length - 0.05))
        let mid = m.from + m.length / 2; c.moment.from = min(max(0, need <= m.length ? m.from : mid - need / 2), max(0, s.length - c.moment.length))
        return c
    }
}

// MARK: building the project
extension Vlog {
    /// When the picture may change, on the timeline.
    private func beats(until end: Double) -> [Double] {
        guard let a = song, let m = map, m.isSure, options.music > 0 else { return [] }
        let first = start, turn = a.total - first; guard turn > 1 else { return [] }
        let one = m.beats.map { $0.t - first }.filter { $0 >= 0 && $0 < turn }; var out: [Double] = [], at = 0.0
        while at < end { out += one.map { $0 + at }; at += turn }; return out
    }
    private var start: Double { guard let m = map, m.isSure else { return 0 }; return m.beats.first(where: \.downbeat)?.t ?? m.beats.first?.t ?? 0 }
    /// The moments where one picture gives way to the next: sentences keep their length, everything else moves to the nearest beat.
    func bounds() -> [Double] {
        let b = beats(until: options.length * 1.6 + 30); var out = [0.0], t = 0.0, k = 0
        for c in cuts {
            var end = t + c.length
            if c.kind != .talk, !b.isEmpty {
                while k < b.count, b[k] < end - 0.8 { k += 1 }
                let near = b[min(k, b.count)...].prefix(8).filter { $0 - t >= 0.45 }.min { abs($0 - end) < abs($1 - end) }
                if let n = near, abs(n - end) < 0.75 { end = n }
            }
            t = end; out.append(t)
        }
        return out
    }
    func project(_ id: UUID, _ shape: Aspect, name: String) -> Project {
        let o = options, at = bounds(), voice = cuts.contains { $0.kind == .talk }; var p = Project(name: name); p.id = id; p.aspect = shape; p.background = "blur"
        // Where a transition goes: between two pictures, never into a sentence.
        var half = [Double](repeating: 0, count: cuts.count + 1), kind = [TransitionKind](repeating: .none, count: cuts.count + 1), n = 0
        for i in cuts.indices.dropLast() {
            let a = cuts[i], b = cuts[i + 1]; guard a.kind != .talk, b.kind != .talk else { continue }
            n += 1; let gate = a.kind == .hook && b.kind != .hook; guard gate || (o.effects ? n % 3 == 0 : n % 6 == 0) else { continue }
            kind[i + 1] = gate ? .flash : o.style.joins[n / 3 % o.style.joins.count]
            half[i + 1] = min(gate ? 0.35 : o.style == .calm ? 0.7 : 0.4, (at[i + 1] - at[i]) * 0.4, (at[i + 2] - at[i + 1]) * 0.4) / 2
        }
        var zoomed = 0
        for (i, c) in cuts.enumerated() {
            let s = shots[c.moment.shot], len = at[i + 1] - at[i] + half[i] + half[i + 1]
            var x = clip(s, c.moment, shape, turn: i, talk: c.kind == .talk, zoom: zoomed); if c.kind == .talk { zoomed += 1 }
            x.speed = c.speed; if c.ramp { x.curve = [2.4, 2.2, 0.9, 0.8, 0.9, 1.8] }
            if c.kind == .talk { x.volume = 1; x.sourceDuration = min(c.moment.length, s.length - c.moment.from) } else { x.volume = o.ambient && c.speed == 1 && !c.ramp && c.kind == .scene ? 0.22 : 0; x = x.fitted(to: len) }
            if i + 1 < cuts.count { x.transition = Transition(kind: kind[i + 1], duration: half[i + 1] * 2) }
            if c.kind != .talk { x.keys = drift(x.pose, len, turn: i, still: s.media.kind == .photo || c.moment.move < 0.02) }
            p.clips.append(x)
            if let m = c.over, len > 5 { var y = clip(shots[m.shot], m, shape, turn: i, talk: false, zoom: 0); y.volume = 0; y.sourceDuration = m.length; y = y.fitted(to: min(2.6, m.length)); y.start = at[i] + 2.2; y.keys = drift(y.pose, y.duration, turn: i + 1, still: true); if !y.fill { y.fill = true; y.pose = Pose(); y.keys = [] }; p.overlays.append(y) }
        }
        accents(&p, at); titles(&p, at, shape); sound(&p, voice)
        if o.subtitles { p.texts += captions(at, shape) }
        return p
    }
    /// How a clip sits in the frame, and its colour.
    private func clip(_ s: Shot, _ m: Moment, _ shape: Aspect, turn: Int, talk: Bool, zoom: Int) -> Clip {
        var c = Clip(media: s.media, sourceDuration: max(0.1, m.length)); c.sourceStart = s.media.kind == .photo ? 0 : m.from; c.look = options.style.look; c.lookAmount = talk ? 0.35 : 0.55
        let own = s.media.width / max(1, s.media.height), want = Double(shape.size.width / shape.size.height), far = max(own / want, want / own)
        let face = s.faceX.flatMap { x in s.faceY.map { CGPoint(x: x, y: $0) } }
        if far < 1.9 { c.fill = true; if talk { c.pose = AutoEdit.framed(Pose(), [1, 1.12, 1.05][zoom % 3], face) } }
        else if own > want, talk, let f = face { c.fill = true; let room = (far - 1) / 2; c.pose.x = min(room, max(-room, (0.5 - f.x) * far)) }     // a wide clip in a tall video follows the face
        else if own > want { c.fill = false; c.pose.scale = 1.5 } else { c.fill = false }                                                          // the rest lies on its own blurred reflection
        let inside = s.marks.filter { $0.t >= m.from && $0.t <= m.from + m.length }.map(\.light)
        if !inside.isEmpty { let light = inside.reduce(0, +) / Double(inside.count); c.adjust.brightness = min(0.16, max(-0.12, (0.46 - light) * 0.5)) }
        return c
    }
    /// A slow push or pull, so that no picture stands quite still.
    private func drift(_ p: Pose, _ len: Double, turn: Int, still: Bool) -> [Key] {
        guard options.effects, len > 0.8 else { return [] }
        var a = p, b = p; let far = (still ? 0.09 : 0.045) * min(1.4, len / 2.5); if turn % 2 == 0 { b.scale = p.scale * (1 + far) } else { a.scale = p.scale * (1 + far) }
        return [Key(t: 0, pose: a, ease: .linear), Key(t: len, pose: b)]
    }
    private func accents(_ p: inout Project, _ at: [Double]) {
        guard options.effects else { return }; var n = 0
        for (i, c) in cuts.enumerated() where c.kind == .scene && i > 0 { n += 1; if n % 5 == 2 { let f = options.style.accents[n / 5 % options.style.accents.count], len = at[i + 1] - at[i]; p.effects.append(FxItem(fx: f, start: at[i], duration: min(f == .leak ? 1.6 : 0.55, len), amount: 0.8)) } }
    }
    private func titles(_ p: inout Project, _ at: [Double], _ shape: Aspect) {
        let k = shape == .wide ? 0.55 : 1, main = cuts.firstIndex { $0.kind != .hook } ?? 0, end = at.last ?? 0; guard at.indices.contains(main) else { return }
        func text(_ s: String, _ size: Double, _ y: Double, _ from: Double, _ len: Double) { let t = s.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty, len > 0.5 else { return }; var x = TextItem(text: String(t.prefix(120)), start: from, duration: len); x.style.font = options.style.font; x.style.size = size * k; x.style.anim = options.style == .energy ? .pop : .rise; x.style.extra.out = .fade; x.pose.y = y; p.texts.append(x) }
        let from = at[main] + 0.2, len = min(3.2, end - from - 0.2); text(options.title, 128, options.place.isEmpty ? 0 : -0.03, from, len); text(options.place, 58, options.title.isEmpty ? 0 : 0.07, from + 0.25, len - 0.25)
        text(options.ending, 92, 0, max(from + len, end - 3), min(3, end) - 0.15)
    }
    private func sound(_ p: inout Project, _ voice: Bool) {
        guard var a = song, options.music > 0.01 else { return }
        let end = p.mainEnd, from = start; a.sourceStart = from; a.volume = options.music * (voice ? 0.6 : 1); a.fadeIn = 0; a.fadeOut = 0; if let m = map { BeatSync.mark(&a, m) }
        var at = 0.0; let turn = max(1, a.total - from)
        while at < end - 0.3 { var b = a; b.id = UUID(); b.start = at; b.duration = min(turn, end - at); if at + turn >= end { b.fadeOut = min(1.8, b.duration / 3) }; p.audios.append(b); at += turn }
        if voice { p.duck = 0.65 }
    }
    static func style(_ s: Style, _ shape: Aspect) -> TextStyle { var t = Captions.styles.first { $0.id == "Focus" }?.style ?? TextStyle(); t.font = s.font == "SCPoster" ? "SCRound" : s.font; if shape == .wide { t.size *= 0.58 }; return t }
    /// Words belong to the clip they were said in, so they stay right however the cuts move.
    private func captions(_ at: [Double], _ shape: Aspect) -> [TextItem] {
        var out: [TextItem] = []
        for (i, c) in cuts.enumerated() where c.kind == .talk {
            let m = c.moment; guard let h = heard.first(where: { $0.shot == m.shot && abs($0.from - m.from) < 0.05 && $0.length >= m.length - 0.05 }) else { continue }
            let w = h.words.filter { $0.t < m.length - 0.05 }.map { Word(text: $0.text, t: $0.t + at[i], d: min($0.d, m.length - $0.t)) }
            out += Captions.lines(w, style: Vlog.style(options.style, shape), perLine: shape == .wide ? 6 : 4).map { (l: TextItem) -> TextItem in var x = l; if shape == .wide { x.pose.y = 0.36 }; x.duration = min(x.duration, at[i + 1] - x.start); return x }
        }
        return out.filter { $0.duration > 0.1 }
    }
    /// The sentences that are in the vlog but haven't been written down yet.
    var unheard: [Moment] { !options.subtitles ? [] : cuts.filter { c in c.kind == .talk && !heard.contains { $0.shot == c.moment.shot && abs($0.from - c.moment.from) < 0.05 && $0.length >= c.moment.length - 0.05 } }.map(\.moment) }
    static func write(_ m: Moment, _ s: Shot, in id: UUID, _ l: Captions.Language) async throws -> Heard {
        let x = Captions.polish(try await Listen.samples(Store.url(id, s.media.file), from: m.from, length: m.length)); var words: [Word] = []
        if x.count > 1600 {
            let spans = Listen.speech(x), whole = spans.isEmpty ? [Listen.Span(start: 0, end: Double(x.count) / Listen.rate)] : spans
            for g in Captions.group(whole) {
                let a = max(0, Int(g[0].start * Listen.rate)), b = min(x.count, Int(g[g.count - 1].end * Listen.rate)); guard b > a else { continue }
                for t in try await Speech.transcribe(Listen.wav(x[a..<b]), language: l, length: Double(b - a) / Listen.rate) { words += Captions.align(Fixes.apply(t.text), to: g) }
            }
            words = Captions.snap(words.sorted { $0.t < $1.t }, Listen.levels(x, step: 160))
        }
        return Heard(shot: m.shot, from: m.from, length: m.length, words: words)
    }
}

// MARK: changes, in the person's own words
enum VlogChange: Equatable {
    case shorter, longer, length(Double), faster, calmer, drop(Int), swap(Int), hold(Int), slow(Vlog.Slow), music(Double), newSong, captions(Bool), effects(Bool), ambient(Bool), talk(Bool), style(Vlog.Style), title(String), ending(String), again
    static let guide = "shorter | longer | length SECONDS | faster | calmer | drop SHOTNUMBER | swap SHOTNUMBER | hold SHOTNUMBER | slow none/some/much | music PERCENT | newsong | captions on/off | effects on/off | ambient on/off | talk on/off | style travel/daily/energy/calm | title WORDS | ending WORDS | again"

    static func parse(_ s: String) -> [VlogChange]? {
        var out: [VlogChange] = []; for p in Command.pieces(s) { guard let c = one(p) else { return nil }; out.append(c) }; return out.isEmpty ? nil : out
    }
    static let ordinals: [(String, String)] = [("පළවෙනි", "1 වැනි"), ("පලවෙනි", "1 වැනි"), ("දෙවෙනි", "2 වැනි"), ("තුන්වෙනි", "3 වැනි"), ("හතරවෙනි", "4 වැනි"), ("පස්වෙනි", "5 වැනි"), ("හයවෙනි", "6 වැනි"), ("වෙනි", " වැනි")]
    private static func one(_ line: String) -> VlogChange? {
        var s = line; if Command.quoted(line) == nil { for (a, b) in ordinals { s = s.replacingOccurrences(of: a, with: b, options: .literal) } }
        func has(_ w: String...) -> Bool { w.contains { s.holds($0) } }
        if let q = Command.quoted(s) { return has("අන්තිම", "අවසාන", "end") ? .ending(q) : .title(q) }
        let less = has("අඩු", "less", "lower", "quiet"), more = has("වැඩි", "more", "loud"), off = has("අයින්", "එපා", "නැතුව", "නැති", "remove", "without", "off", "no "), n = Command.number(s)
        if has("clip", "ක්ලිප්", "shot", "ෂොට්", "කෑල්ල"), let n, n >= 1, n == n.rounded() {
            if has("වෙන", "මාරු", "other", "change", "swap", "replace") { return .swap(Int(n)) }
            if off || has("delete", "මකන්න", "කපන්න") { return .drop(Int(n)) }
            if has("දික්", "දිග", "longer", "තියාගන්න") { return .hold(Int(n)) }
        }
        if has("slow", "ස්ලෝ", "හෙමින් යන") { return .slow(off ? .none : less ? .some : .much) }
        if has("සින්දු", "music", "සංගීත", "මියුසික්", "song") {
            if has("වෙන ", "මාරු", "another", "other", "change", "අලුත්") { return .newSong }
            if off && !less { return .music(0) }; if let n, has("%", "සීයට", "percent") { return .music(min(1.5, n / 100)) }; if less { return .music(0.35) }; if more { return .music(1.2) }; if has("දාන්න", "add") { return .music(0.8) }
        }
        if has("subtitle", "caption", "සබ්ටයිට", "කැප්ෂන්", "උපසිරැසි") { return .captions(!off) }
        if has("effect", "ඉෆෙක්ට්") { return .effects(!off && !less) }
        if has("පරිසර", "ambient", "background sound", "ඇත්ත සද්ද") { return .ambient(!off) }
        if has("කතා", "talk", "speech") { return .talk(!off && !less) }
        if has("විනාඩි", "minute"), let n { return .length(n * 60) }; if has("තත්පර", "second", "sec"), let n { return .length(n) }
        if has("ආයෙ", "වෙන විදිය", "වෙනස් විදිය", "again", "another version", "different", "අලුතින්") { return .again }
        if has("කෙටි", "shorter", "short") { return .shorter }; if has("දික්", "දිග", "longer") { return .longer }
        if has("ඉක්මන්", "වේග", "fast", "quick") { return .faster }; if has("සන්සුන්", "හෙමින්", "calm", "slower", "සැහැල්ලු") { return .calmer }
        if has("cinema", "සිනමා", "travel", "ට්‍රැවල්") { return .style(.travel) }; if has("energy", "පාටි", "party") { return .style(.energy) }; if has("daily", "සාමාන්‍ය", "natural") { return .style(.daily) }
        return nil
    }
    /// One line of an AI's answer. Only these words are accepted, so nothing else it writes can do anything.
    static func read(_ line: String) -> VlogChange? {
        let p = line.trimmingCharacters(in: CharacterSet(charactersIn: " -•*`\t")).split(separator: " ", maxSplits: 1).map(String.init); guard let h = p.first?.lowercased() else { return nil }
        let a = p.count > 1 ? p[1].trimmingCharacters(in: .whitespaces) : "", n = Double(a.replacingOccurrences(of: "%", with: "")), on = a.lowercased() == "on", flag = ["on", "off"].contains(a.lowercased())
        switch h {
        case "shorter": return .shorter; case "longer": return .longer; case "faster": return .faster; case "calmer": return .calmer; case "newsong": return .newSong; case "again": return .again
        case "length": return n.flatMap { (5...1200).contains($0) ? .length($0) : nil }
        case "drop", "swap", "hold": guard let n, n >= 1, n < 1000 else { return nil }; return h == "drop" ? .drop(Int(n)) : h == "swap" ? .swap(Int(n)) : .hold(Int(n))
        case "slow": return Vlog.Slow(rawValue: a.lowercased()).map { .slow($0) }
        case "music": return n.flatMap { (0...150).contains($0) ? .music($0 / 100) : nil }
        case "captions": return flag ? .captions(on) : nil; case "effects": return flag ? .effects(on) : nil; case "ambient": return flag ? .ambient(on) : nil; case "talk": return flag ? .talk(on) : nil
        case "style": return Vlog.Style(rawValue: a.lowercased()).map { .style($0) }
        case "title": return a.isEmpty ? nil : .title(String(a.prefix(80))); case "ending": return a.isEmpty ? nil : .ending(String(a.prefix(80)))
        default: return nil
        }
    }
    static func plan(_ s: String) async throws -> [VlogChange] {
        if let c = parse(s) { return c }
        let a = try await Cloud.ask("You help change a vlog that was edited automatically. Turn the request into commands, one per line, and write nothing else. Commands: \(guide). If nothing fits write: none.\nRequest: \(s.prefix(300))")
        return a.split(whereSeparator: \.isNewline).prefix(8).compactMap { read(String($0)) }
    }
}
extension Vlog {
    /// Returns false when the change needs something that isn't there, such as a shot with that number.
    @discardableResult mutating func apply(_ c: VlogChange) -> Bool {
        switch c {
        case .shorter: options.length = max(10, (options.length * 0.7).rounded()); choose()
        case .longer: options.length = min(1200, (options.length * 1.4).rounded()); choose()
        case .length(let s): options.length = min(1200, max(8, s)); choose()
        case .faster: options.pace = max(0.45, options.pace * 0.72); choose()
        case .calmer: options.pace = min(2.2, options.pace * 1.35); choose()
        case .drop(let n): guard cuts.indices.contains(n - 1), cuts.count > 1 else { return false }; removed.append(cuts[n - 1].moment); cuts.remove(at: n - 1)
        case .swap(let n):
            guard cuts.indices.contains(n - 1) else { return false }; let old = cuts[n - 1], secs = old.length; let taken = cuts.map(\.moment)
            var pool = moments(old.moment.shot, length: max(0.6, secs), avoiding: taken); if pool.isEmpty { pool = spare.filter { m in !taken.contains { $0.meets(m) } && !removed.contains { $0.meets(m) } } }
            guard let m = pool.first else { return false }; removed.append(old.moment); spare.removeAll { $0 == m }; var x = scene(m, seconds: old.kind == .talk ? min(secs, 3) : secs, n: n); x.id = old.id; if old.kind == .hook { x.kind = .hook }; cuts[n - 1] = x
        case .hold(let n):
            guard cuts.indices.contains(n - 1), cuts[n - 1].kind != .talk else { return false }; let k = cuts[n - 1], s = shots[k.moment.shot], want = k.moment.length * 1.6
            if s.media.kind == .photo { cuts[n - 1].moment.length = want } else { let len = min(want, max(0.3, s.length - 0.05)); cuts[n - 1].moment.length = len; cuts[n - 1].moment.from = min(k.moment.from, max(0, s.length - len)) }
        case .slow(let s): options.slow = s; choose()
        case .music(let v): options.music = v; if v > 0, song == nil { return false }
        case .newSong: return false                                  // the screen opens the list of songs
        case .captions(let v): options.subtitles = v
        case .effects(let v): options.effects = v; choose()
        case .ambient(let v): options.ambient = v
        case .talk(let v): options.talk = v; choose()
        case .style(let s): options.style = s; choose()
        case .title(let s): options.title = s
        case .ending(let s): options.ending = s
        case .again: take += 1; choose()
        }
        return true
    }
}
