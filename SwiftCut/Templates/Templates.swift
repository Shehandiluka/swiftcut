import AVFoundation
import Foundation

/// A project with holes: how long each clip lasts, everything that happens to it, the words and the music. No one's pictures or recordings are in it.
/// Written as `swiftcut.template/1`; the field-by-field description is in docs/product/template-format.md and spec/template.schema.json.
struct Template: Codable, Identifiable, Equatable {
    struct Slot: Codable, Equatable {
        enum Accepts: String, Codable { case any, photo, video }
        var length: Double
        var transition = Transition()
        var fx = Fx.none
        var look = Look.none
        var curve: [Double] = []
        var fill = true
        /// The clip as it was edited, with everything but its media: place, keyframes, colour, masks, crop, speed, volume.
        var clip: Clip?
        var accepts: Accepts?
        var label: String?
        var move: Move?           // how a picture placed here performs, when `clip` doesn't say
    }
    struct Music: Codable, Equatable { var id: String; var start = 0.0, from = 0.0, duration: Double; var volume = 1.0, fadeIn = 0.0, fadeOut = 0.0; var volumeKeys: [Level]? }
    static let schema = "swiftcut.template/1", blank = "-"
    var id = UUID()
    var name: String
    var aspect = Aspect.tall
    var background = "000000"
    var slots: [Slot]
    var texts: [TextItem] = []
    var music: String?            // the catalogue's id of a track
    var sound: Data?              // its own soundtrack: only ever in templates that stay on this phone
    var volume = 1.0
    var tint = "3E7CB1"
    // Added in 2.0; templates from before read as version 1 without them.
    var schema: String?
    var version: Int?
    var requires: [String]?
    var overlays: [Slot]?         // each takes a picture of its own, after the main ones
    var effects: [FxItem]?
    var sounds: [Music]?          // library music with its exact placing; replaces `music`
    var duck: Double?
    var bpm: Double?
    var categories: [String]?
    var premium: Bool?
    var creator: String?          // the handle of whoever published it
    var code: String?
    var note: String?
    var drop: Double?             // seconds in, where the music opens up

    var length: Double { var p = Project(name: ""); p.clips = slots.map(Template.empty); return p.duration }
    var places: Int { slots.count + (overlays?.count ?? 0) }
    static func empty(_ s: Slot) -> Clip {
        var c = Clip(media: Media(file: blank, kind: .photo, duration: 0, width: 1, height: 1, hasAudio: false), sourceDuration: s.length)
        c.transition = s.transition; return c
    }

    // MARK: use
    func project(with media: [Media], id: UUID, song: URL? = nil, songName: String? = nil) async throws -> Project {
        var p = Project(name: name); p.id = id; p.aspect = aspect; p.background = background; p.duck = duck; p.effects = (effects ?? []).map { var x = $0; x.id = UUID(); return x }
        p.from = TemplateOrigin(id: self.id, version: version ?? 1, code: code, creator: creator)
        if !media.isEmpty {
            for (i, s) in slots.enumerated() { p.clips.append(Template.fit(media[i % media.count], s, round: i / media.count)) }
            for (i, s) in (overlays ?? []).enumerated() { let n = slots.count + i; var c = Template.fit(media[n % media.count], s, round: n / media.count); c.start = s.clip?.start ?? 0; p.overlays.append(c) }
        }
        p.texts = texts.map { var t = $0; t.id = UUID(); return t }
        let len = p.mainEnd
        if let u = song {
            var a = try await Store.importAudio(u, name: songName ?? u.deletingPathExtension().lastPathComponent, into: id); a.duration = min(a.total, len); a.fadeOut = min(0.8, len / 4); p.audios = [a]
        } else if let d = sound {
            let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
            try d.write(to: u); defer { try? FileManager.default.removeItem(at: u) }
            var a = try await Store.importAudio(u, name: name, into: id); a.duration = min(a.total, len); a.volume = volume; a.fadeOut = min(0.8, len / 4); p.audios = [a]
        } else if let all = sounds {
            for m in all {
                guard let u = try? await Library.shared.track(m.id) else { continue }
                var a = try await Store.importAudio(u, name: SwiftCut.Music.title(m.id), into: id, origin: SwiftCut.Music.origin(m.id), library: m.id)
                a.start = m.start; a.sourceStart = min(m.from, max(0, a.total - 0.2)); a.duration = min(m.duration, a.total - a.sourceStart); a.volume = m.volume; a.fadeIn = m.fadeIn; a.fadeOut = m.fadeOut; a.volumeKeys = m.volumeKeys; p.audios.append(a)
            }
        } else if let m = music, let u = try? await Library.shared.track(m) {
            var a = try await Store.importAudio(u, name: SwiftCut.Music.title(m), into: id, origin: SwiftCut.Music.origin(m), library: m); a.duration = min(a.total, len); a.volume = volume; a.fadeOut = min(0.8, len / 4); p.audios = [a]
        }
        return p
    }
    /// A video is cut to the slot, from a different place each time it is used again; one that is too short is slowed down.
    static func fit(_ m: Media, _ s: Slot, round: Int) -> Clip {
        var c = s.clip ?? Clip(media: m, sourceDuration: s.length)
        c.id = UUID(); c.media = m; c.sourceStart = 0; c.sound = nil; c.stab = nil
        if s.clip == nil { c.fill = s.fill; c.fx = s.fx; c.look = s.look; c.sourceDuration = s.length; c.move = s.move }
        c.transition = s.transition
        guard m.kind == .video else { c.sourceDuration = s.length; c.speed = 1; c.curve = []; return c }
        if s.clip == nil { c.curve = s.curve; c.volume = 0 } else if s.clip?.media.kind == .photo { c.speed = 1; c.curve = [] }
        c.sourceDuration = s.length
        let per = c.duration / c.sourceDuration            // timeline seconds for each source second
        let need = s.length / per
        if need <= m.duration {
            c.sourceDuration = need
            c.sourceStart = min(Double(round) * need, m.duration - need)
        } else { c.sourceDuration = m.duration; c.speed = max(0.1, c.speed * m.duration * per / s.length) }
        return c
    }

    // MARK: make
    init(name: String, slots: [Slot]) { self.name = name; self.slots = slots }
    private static func slot(_ c: Clip) -> Slot {
        var x = c; x.media = Media(file: blank, kind: c.media.kind, duration: 0, width: c.media.width, height: c.media.height, hasAudio: false); x.sound = nil; x.stab = nil; x.pro.grade.lut = nil; x.sourceStart = 0
        return Slot(length: c.duration, transition: c.transition, fx: c.fx, look: c.look, curve: c.media.kind == .video ? c.curve : [], fill: c.fill, clip: x, accepts: .any)
    }
    static func from(_ p: Project) throws -> Template {
        var t = Template(name: p.name, slots: p.clips.map(slot))
        t.schema = schema; t.version = 1; t.aspect = p.aspect; t.background = p.background; t.texts = p.texts.filter { !$0.isCaption }
        if !p.overlays.isEmpty { t.overlays = p.overlays.map(slot) }
        if !p.effects.isEmpty { t.effects = p.effects }
        t.duck = p.duck
        let songs = p.audios.filter { !$0.isVoice }
        let known = songs.compactMap { a in a.library.map { Music(id: $0, start: a.start, from: a.sourceStart, duration: a.duration, volume: a.volume, fadeIn: a.fadeIn, fadeOut: a.fadeOut, volumeKeys: a.volumeKeys) } }
        if !known.isEmpty { t.sounds = known; t.music = known[0].id; t.volume = known[0].volume }
        else if let a = songs.first(where: { $0.role != .effect }) { t.sound = try Data(contentsOf: Store.url(p.id, a.sound?.file ?? a.file)); t.volume = a.volume }
        t.bpm = songs.compactMap(\.bpm).first ?? known.first.flatMap { SwiftCut.Music.find($0.id)?.bpm }
        if let a = songs.first(where: { $0.role != .effect }), let d = a.drop, d >= a.sourceStart, d < a.sourceStart + a.duration { t.drop = d - a.sourceStart + a.start }
        t.requires = t.features; return t
    }
    /// What a template can't hold, said to the person instead of dropped in silence.
    static func left(_ p: Project) -> [String] {
        var o: [String] = []
        if p.texts.contains(where: \.isCaption) { o.append(L("Captions (කතාව වෙනස් වෙන නිසා)", "Captions, because the speech will be different")) }
        if p.audios.contains(where: \.isVoice) { o.append(L("ඔයාගේ කටහඬ", "Voice-overs")) }
        let own = p.audios.filter { !$0.isVoice && $0.library == nil }
        if own.count > 1 || (own.count == 1 && p.audios.contains { $0.library != nil }) { o.append(L("ඔයා දාපු සද්ද files", "Sounds from your own files")) }
        if (p.clips + p.overlays).contains(where: { $0.pro.grade.lut != nil }) { o.append(L("LUT files", "LUT files")) }
        if (p.clips + p.overlays).contains(where: { $0.stab != nil }) { o.append(L("Stabilize (වීඩියෝ එකට විශේෂයි)", "Stabilising, which belongs to each video")) }
        if (p.clips + p.overlays).contains(where: { $0.sound != nil }) { o.append(L("Voice effects", "Voice effects")) }
        return o
    }
    /// The form that may leave this phone: a recording inside it stays behind.
    var shareable: Template { var t = self; t.sound = nil; t.schema = Template.schema; t.version = t.version ?? 1; t.requires = features; for i in t.texts.indices { t.texts[i].words = [] }; return t }

    /// The names of the looks, effects and movements it needs, so an app without one of them can say so instead of getting it wrong.
    var features: [String] {
        var s = Set<String>()
        for x in slots + (overlays ?? []) {
            s.insert("look." + x.look.rawValue); s.insert("fx." + x.fx.rawValue); s.insert("transition." + x.transition.kind.rawValue)
            if let c = x.clip { s.insert("look." + c.look.rawValue); s.insert("fx." + c.fx.rawValue); s.insert("blend." + c.blend.rawValue); s.insert("mask." + c.pro.mask.shape.rawValue); s.formUnion(c.move?.needs ?? []) }
            s.formUnion(x.move?.needs ?? [])
        }
        for e in effects ?? [] { s.insert("fx." + e.fx.rawValue) }
        for t in texts { s.insert("font." + t.style.font); s.insert("text." + t.style.anim.rawValue); if let o = t.style.extra.out { s.insert("text." + o.rawValue) }; if let l = t.style.extra.loop { s.insert("loop." + l.rawValue) }; if let b = t.style.extra.badge { s.insert("badge." + b.rawValue) }; if let d = t.style.extra.drawn { s.insert("drawn." + d.rawValue) } }
        return s.filter { !$0.hasSuffix(".none") && $0 != "blend.normal" }.sorted()
    }
    static let supported: Set<String> = {
        var s = Set(Look.allCases.map { "look." + $0.rawValue }); s.formUnion(Fx.allCases.map { "fx." + $0.rawValue }); s.formUnion(TransitionKind.allCases.map { "transition." + $0.rawValue }); s.formUnion(Blend.allCases.map { "blend." + $0.rawValue }); s.formUnion(MaskShape.allCases.map { "mask." + $0.rawValue })
        s.formUnion(TextAnim.allCases.map { "text." + $0.rawValue }); s.formUnion(LoopAnim.allCases.map { "loop." + $0.rawValue }); s.formUnion(Badge.allCases.map { "badge." + $0.rawValue }); s.formUnion(Drawn.allCases.map { "drawn." + $0.rawValue }); s.formUnion(TextDrawing.fonts.map { "font." + $0.id }); s.formUnion(Move.known)
        return s
    }()

    /// Learns the rhythm of a finished video: where its cuts are, moved to the nearest beat.
    static func learn(from url: URL, keepSound: Bool, name: String, progress: @escaping (Double) -> Void) async throws -> Template {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Store.ImportError.unreadable }
        let (size, tf, range) = try await track.load(.naturalSize, .preferredTransform, .timeRange)
        let total = range.duration.seconds
        let cuts = try findCuts(asset, track, total: total, progress: progress)
        var beats: [Double] = [], sound: Data?
        if try await !asset.loadTracks(withMediaType: .audio).isEmpty {
            beats = try await BeatMap.of(url).onsets
            if keepSound {
                let id = UUID(); defer { Store.delete(id) }
                let a = try await Store.importAudio(url, name: name, into: id)
                sound = try Data(contentsOf: Store.url(id, a.file))
            }
        }
        let r = CGRect(origin: .zero, size: size).applying(tf), ratio = abs(r.width / max(1, abs(r.height)))
        var t = Template(name: name, slots: slots(cuts: cuts, beats: beats, total: total))
        // The cuts are its own; the dance between them is made to suit.
        for (i, c) in Move.choreograph(t.slots.map(Template.empty)).enumerated() { t.slots[i].move = c.move; t.slots[i].transition = Transition() }
        t.aspect = ratio < 0.7 ? .tall : ratio < 0.92 ? .feed : ratio < 1.3 ? .square : .wide
        t.sound = sound
        return t
    }
    static func slots(cuts: [Double], beats: [Double], total: Double) -> [Slot] {
        var marks = [0.0]
        for c in cuts {
            let near = beats.min { abs($0 - c) < abs($1 - c) }
            let m = near.map { abs($0 - c) < 0.09 ? $0 : c } ?? c
            if m - marks.last! > 0.15, total - m > 0.15 { marks.append(m) }
        }
        marks.append(total)
        return zip(marks, marks.dropFirst()).map { Slot(length: $1 - $0) }
    }
    /// A cut is a jump in the picture much bigger than the movement around it.
    private static func findCuts(_ asset: AVURLAsset, _ track: AVAssetTrack, total: Double, progress: (Double) -> Void) throws -> [Double] {
        let r = try AVAssetReader(asset: asset), w = 48, h = 48
        let o = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA), kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        o.alwaysCopiesSampleData = false
        r.add(o)
        guard r.startReading() else { throw r.error ?? Store.ImportError.unreadable }
        var last: [UInt8] = [], times: [Double] = [], jumps: [Double] = []
        while let s = o.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let b = CMSampleBufferGetImageBuffer(s) else { continue }
            CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
            guard let p = CVPixelBufferGetBaseAddress(b)?.assumingMemoryBound(to: UInt8.self) else { continue }
            let row = CVPixelBufferGetBytesPerRow(b), bw = CVPixelBufferGetWidth(b), bh = CVPixelBufferGetHeight(b)
            var now = [UInt8](); now.reserveCapacity(w * h * 3)
            for y in 0..<h { for x in 0..<w { let q = p + (y * bh / h) * row + (x * bw / w) * 4; now.append(q[0]); now.append(q[1]); now.append(q[2]) } }
            var d = 0
            if !last.isEmpty { for i in 0..<now.count { d += abs(Int(now[i]) - Int(last[i])) } }
            let t = CMSampleBufferGetPresentationTimeStamp(s).seconds
            times.append(t); jumps.append(Double(d) / Double(now.count) / 255); last = now
            if times.count % 30 == 0 { progress(min(1, t / max(0.1, total))) }
        }
        if r.status == .failed { throw r.error ?? Store.ImportError.unreadable }
        return cuts(times: times, jumps: jumps)
    }
    static func cuts(times: [Double], jumps: [Double]) -> [Double] {
        var out: [Double] = []
        for i in jumps.indices where jumps[i] > 0.07 {
            let around = (max(0, i - 8)...min(jumps.count - 1, i + 8)).filter { $0 != i }.map { jumps[$0] }.sorted()
            let usual = around.isEmpty ? 0 : around[around.count / 2]
            if jumps[i] > usual * 3 + 0.03, out.last.map({ times[i] - $0 > 0.12 }) ?? true { out.append(times[i]) }
        }
        return out
    }
}

struct Loop: Identifiable, Codable, Equatable { let id: String, si: String, en: String, bpm: Double }
enum Music {
    static let all = [Loop(id: "baila", si: "බයිලා", en: "Baila", bpm: 126), Loop(id: "beat", si: "බීට්", en: "Beat", bpm: 120), Loop(id: "lofi", si: "ලෝෆයි", en: "Lo-fi", bpm: 84), Loop(id: "calm", si: "සන්සුන්", en: "Calm", bpm: 72),
        Loop(id: "drop-phonk", si: "ෆොන්ක් ඩ්‍රොප්", en: "Phonk drop", bpm: 130), Loop(id: "drop-love", si: "ආදර ඩ්‍රොප්", en: "Love drop", bpm: 92), Loop(id: "drop-baila", si: "බයිලා ඩ්‍රොප්", en: "Baila drop", bpm: 126), Loop(id: "drop-sky", si: "අහස් ඩ්‍රොප්", en: "Sky drop", bpm: 140), Loop(id: "drop-raja", si: "රජ ඩ්‍රොප්", en: "Royal drop", bpm: 104),
        Loop(id: "drop-rain", si: "වැස්ස", en: "Rain", bpm: 88), Loop(id: "drop-night", si: "රෑ", en: "Night", bpm: 96), Loop(id: "drop-hope", si: "බලාපොරොත්තුව", en: "Hope", bpm: 80)]
    static func find(_ id: String) -> Loop? { all.first { $0.id == id } ?? Library.shared.music.first { $0.id == id } }
    static func title(_ id: String) -> String { find(id)?.en ?? id }
    /// Bundled, or fetched from the library before.
    static func origin(_ id: String) -> AudioOrigin { all.contains { $0.id == id } ? .bundled : .library }
    static func url(_ id: String) -> URL? { Bundle.main.url(forResource: id, withExtension: "m4a") ?? Library.saved(id) }
}

/// Saved and shared templates.
enum TemplateStore {
    static let ext = "swiftcut"
    private static var dir: URL { Store.root.appendingPathComponent("Templates", isDirectory: true) }
    static func all() -> [Template] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == ext }.compactMap { try? read($0) }.sorted { $0.name < $1.name }
    }
    static func file(_ t: Template) -> URL { dir.appendingPathComponent(t.id.uuidString + "." + ext) }
    static func save(_ t: Template) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try JSONEncoder().encode(t).write(to: file(t), options: .atomic)
    }
    static func delete(_ t: Template) { try? FileManager.default.removeItem(at: file(t)) }
    static func shareable(_ t: Template) -> URL? {
        let clean = t.name.components(separatedBy: CharacterSet(charactersIn: "/\\:")).joined()
        let u = FileManager.default.temporaryDirectory.appendingPathComponent((clean.isEmpty ? "template" : clean) + "." + ext)
        guard let d = try? JSONEncoder().encode(t.shareable) else { return nil }
        try? d.write(to: u); return u
    }
    /// Files come from other people, so every number is checked before anything uses it.
    static func read(_ u: URL) throws -> Template {
        let size = (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size < 40_000_000 else { throw Store.ImportError.unreadable }
        return try read(Data(contentsOf: u))
    }
    enum Failure: LocalizedError, Equatable { case newer
        var errorDescription: String? { L("මේ template එකට SwiftCut අලුත් version එකක් ඕන. App එක update කරන්න.", "This template needs a newer SwiftCut. Update the app to use it.") }
    }
    /// The header is looked at before the rest, because an unknown effect would otherwise look like a broken file.
    static func read(_ d: Data) throws -> Template {
        struct Head: Decodable { var schema: String?; var requires: [String]? }
        let h = try JSONDecoder().decode(Head.self, from: d)
        if let s = h.schema, s != Template.schema { throw Failure.newer }
        if let r = h.requires, !Template.supported.isSuperset(of: r) { throw Failure.newer }
        return try check(try JSONDecoder().decode(Template.self, from: d))
    }
    static func check(_ t: Template) throws -> Template {
        func ok(_ v: Double, _ r: ClosedRange<Double>) -> Bool { v.isFinite && r.contains(v) }
        guard (1...200).contains(t.slots.count), t.texts.count <= 300, t.name.count <= 200, ok(t.volume, 0...4),
              t.slots.allSatisfy({ ok($0.length, 0.05...600) && ok($0.transition.duration, 0...5) && $0.curve.count <= 50 && $0.curve.allSatisfy { ok($0, 0.05...20) } && $0.move?.isSane != false }), t.drop.map({ ok($0, 0...7200) }) ?? true,
              t.texts.allSatisfy({ x in x.text.count <= 2000 && ok(x.start, 0...7200) && ok(x.duration, 0.05...7200) && ok(x.style.size, 4...600) && ok(x.style.strokeWidth, 0...2)
                  && x.words.count <= 500 && x.keys.count <= 500 && ([x.pose] + x.keys.map(\.pose)).allSatisfy { ok($0.x, -5...5) && ok($0.y, -5...5) && ok($0.scale, 0...30) && ok($0.rotation, -36000...36000) } })
        else { throw Store.ImportError.unreadable }
        guard (t.overlays?.count ?? 0) <= 100, (t.effects?.count ?? 0) <= 200, (t.sounds?.count ?? 0) <= 40, (t.version ?? 1) >= 1, (t.categories?.count ?? 0) <= 12 else { throw Store.ImportError.unreadable }
        var p = Project(name: "check"); p.clips = t.slots.map { $0.clip ?? Template.empty($0) } + (t.overlays ?? []).map { $0.clip ?? Template.empty($0) }; p.texts = t.texts; p.effects = t.effects ?? []
        guard ProjectFile.sane(p), p.clips.allSatisfy({ $0.keys.count <= 500 && ($0.volumeKeys?.count ?? 0) <= 500 && $0.media.file == Template.blank && $0.pro.grade.lut == nil && $0.pro.grade.curves.count == 4 && $0.pro.grade.hsl.count == 8 && $0.sound == nil && $0.stab == nil }),
              (t.overlays ?? []).allSatisfy({ ok($0.length, 0.05...600) }), (t.sounds ?? []).allSatisfy({ $0.id.count < 60 && ok($0.start, 0...7200) && ok($0.from, 0...7200) && ok($0.duration, 0...7200) && ok($0.volume, 0...4) }) else { throw Store.ImportError.unreadable }
        return t
    }
}

/// The templates that come with the app. Rhythms are in beats of their music.
enum BuiltIn {
    private struct R { var beats: [Double]; var tr: [TransitionKind]; var fx: [Fx]; var look: Look; var curve: [Double] = [] }
    private static let rhythm: [String: R] = [
        "party": R(beats: [4, 2, 2, 4, 2, 2, 1, 1, 1, 1, 4], tr: [.none, .flash, .none, .warp, .none, .whip], fx: [.none, .pulse, .shake, .none], look: .vivid),
        "love": R(beats: [4, 4, 4, 4, 4, 4], tr: [.dissolve, .blur], fx: [.drift], look: .dreamy),
        "memory": R(beats: [4, 3, 3, 4, 3, 3], tr: [.dissolve, .ink], fx: [.drift, .none], look: .film),
        "shop": R(beats: [4, 4, 4, 4, 4], tr: [.push, .split, .pushUp], fx: [.none, .drift], look: .crisp),
        "travel": R(beats: [4, 2, 2, 4, 2, 2, 4], tr: [.warp, .whip, .spin], fx: [.none], look: .teal, curve: [1, 1, 3.5, 3.5, 0.6, 0.6, 1]),
        "retro": R(beats: [2, 2, 4, 2, 2, 4], tr: [.glitch, .none], fx: [.vhs, .grain], look: .vintage),
        "quick": R(beats: [2, 1, 1, 2, 1, 1, 2, 1, 1, 4], tr: [.none, .none, .flash], fx: [.pulse, .none, .shake], look: .vivid)
    ]
    private static func empty(_ s: Template.Slot) -> Clip { Template.empty(s) }
    private static func t(_ name: String, _ kind: String, _ music: String, _ tint: String, _ lines: [String], font: String = "SCRound", colour: String = "FFFFFF", aspect: Aspect = .tall) -> Template {
        let r = rhythm[kind]!, beat = 60 / (Music.all.first { $0.id == music }?.bpm ?? 120)
        var out = Template(name: name, slots: r.beats.enumerated().map { i, b in
            .init(length: b * beat, transition: Transition(kind: r.tr[i % r.tr.count], duration: 0.4), fx: r.fx[i % r.fx.count], look: r.look, curve: b >= 4 ? r.curve : [])
        })
        // Pictures perform here too: gently for quiet kinds, all out for the rest.
        let calm = kind == "love" || kind == "memory", moves = Move.choreograph(out.slots.map(empty), strength: calm ? 0.7 : 1)
        for i in out.slots.indices { out.slots[i].move = moves[i].move; if calm { out.slots[i].move?.hits.removeAll { $0.kind == .rgb } }; out.slots[i].transition = Transition(); if [.pulse, .shake, .drift].contains(out.slots[i].fx) { out.slots[i].fx = .none } }
        out.music = music; out.tint = tint; out.aspect = aspect
        let len = out.length, part = len / Double(max(1, lines.count))
        out.texts = lines.enumerated().map { i, s in
            var x = TextItem(text: s, start: Double(i) * part + 0.15, duration: part - 0.3)
            x.style.font = font; x.style.color = colour; x.style.size = i == 0 ? 118 : 72; x.style.strokeWidth = 0
            x.style.anim = i == 0 ? (kind == "party" || kind == "quick" ? .zoomOut : .rise) : .fade; x.style.extra.out = .fade; x.pose.y = i == 0 ? 0 : 0.3
            if i == 0, colour != "FFFFFF" { x.style.color = "FFF1B8"; x.style.extra.second = "D9962E" }
            return x
        }
        return out
    }
    static let groups: [(String, [String])] = [("Festive", ["සුබ අලුත් අවුරුද්දක්", "වෙසක් එළි", "නත්තල් සිරි", "උපන්දින සුබපැතුම්"]), ("Love", ["වෙඩින් කතාව", "ආදර මතක", "පවුලේ මතක", "පරණ කාලේ"]), ("Travel", ["ට්‍රිප් එක", "කඳුකරේ දවසක්", "මුහුදු වෙරළ", "ගොවිපල"]), ("Business", ["කඩේ දැන්වීම", "විශේෂ වට්ටම්", "කෑම රෙසිපි", "අලුත් ගෙදර", "වාහන විකිණීමට"]), ("Energy", ["යාළුවෝ", "ජිම් දවස", "නැටුම්"])]
    static let all: [Template] = [
        t("සුබ අලුත් අවුරුද්දක්", "party", "baila", "E0527A", ["සුබ අලුත්\nඅවුරුද්දක් වේවා!", "අවුරුදු සිරි", "හැමෝටම සුබ පැතුම්"], font: "SCHeavy", colour: "FFE9B8"),
        t("වෙසක් එළි", "memory", "calm", "C98A2B", ["සුබ වෙසක්\nමංගල්‍යයක්", "පහන් එළියෙන්", "සියල්ලෝ සුවපත් වෙත්වා"], font: "SCClassic", colour: "FFE9B8"),
        t("උපන්දින සුබපැතුම්", "party", "beat", "8A6FD1", ["සුබ උපන්දිනයක්!", "අදයි ඒ දවස", "ආදරෙයි ගොඩක්"], font: "SCHeavy"),
        t("වෙඩින් කතාව", "love", "calm", "B5656B", ["අපේ දවස", "හැමදාටම", "ආදරෙයි"], font: "SCSerif"),
        t("ආදර මතක", "love", "lofi", "D6336C", ["ඔයයි මමයි", "මතක ගොඩක්", "තව ගොඩක් දුර යමු"], font: "SCClassic"),
        t("කඩේ දැන්වීම", "shop", "beat", "2E9E8F", ["අලුත් තොග\nඇවිත්!", "හොඳම මිලට", "දැන්ම message එකක් දාන්න"], font: "SCPoster", colour: "FFE9B8"),
        t("විශේෂ වට්ටම්", "quick", "beat", "E4572E", ["වට්ටම්!", "අද විතරයි", "ඉක්මන් කරන්න"], font: "SCHeavy", colour: "FFE9B8"),
        t("කෑම රෙසිපි", "shop", "lofi", "D98324", ["අද කෑම", "ලේසියෙන් හදමු", "රස බලන්න"], font: "SCRound"),
        t("ට්‍රිප් එක", "travel", "beat", "3E7CB1", ["යමුද\nට්‍රිප් එකක්?", "පාර දිගට", "ආයෙ එනවාමයි"], font: "SCPoster"),
        t("කඳුකරේ දවසක්", "travel", "lofi", "4FA36B", ["කඳුකරේ", "මීදුම අතරින්", "හිතට සැනසීමක්"], font: "SCRound"),
        t("මුහුදු වෙරළ", "memory", "lofi", "2C7DA0", ["මුහුදට", "හිරු බහින වෙලාව", "ආයෙත් එමු"], font: "SCRound"),
        t("යාළුවෝ", "party", "baila", "F08A4B", ["යාළුවෝ සෙට් එක", "පිස්සු දවසක්", "මේ අපි තමයි"], font: "SCHeavy"),
        t("පවුලේ මතක", "memory", "calm", "7A6C5D", ["අපේ පවුල", "පොඩි පොඩි සතුට", "හැමදාම එකට"], font: "SCClassic"),
        t("පරණ කාලේ", "retro", "lofi", "6D597A", ["එදා වගේ", "පරණ මතක", "අමතක වෙන්නේ නෑ"], font: "SCSerif"),
        t("ජිම් දවස", "quick", "beat", "C1121F", ["පටන් ගමු", "තව එකක්!", "අත්හරින්න එපා"], font: "SCPoster"),
        t("අලුත් ගෙදර", "shop", "calm", "588157", ["අලුත් ගෙදර", "ඇතුළට එන්න", "අපේ හීනෙ"], font: "SCSerif"),
        t("වාහන විකිණීමට", "travel", "beat", "495867", ["විකිණීමට", "හොඳම තත්ත්වයේ", "කතා කරන්න"], font: "SCPoster", colour: "FFE9B8"),
        t("ගොවිපල", "memory", "lofi", "606C38", ["ගොවිපලේ දවස", "පොළොවෙන් කෑමට", "ස්තූතියි බැලුවට"], font: "SCRound"),
        t("නැටුම්", "quick", "baila", "9B5DE5", ["නටමු!", "බීට් එකට", "ආයෙ එකක්"], font: "SCHeavy"),
        t("නත්තල් සිරි", "love", "calm", "9B2226", ["සුබ නත්තලක්", "සාමයයි සතුටයි", "හැමෝටම"], font: "SCSerif", colour: "FFE9B8")
    ]
}
