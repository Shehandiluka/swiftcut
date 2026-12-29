import AVFoundation
import SoundAnalysis
import Vision

/// Turns raw clips into a finished edit. If someone talks, the talk leads: pauses go, the picture punches in, words appear.
/// If nobody does, the music leads: the best moments are cut to its beats.
enum AutoEdit {
    enum Vibe: String, CaseIterable, Identifiable { case punchy, clean, vlog, hype
        var id: String { rawValue }
        var name: String { rawValue.capitalized }
        var icon: String { switch self { case .punchy: return "bolt"; case .clean: return "sparkle"; case .vlog: return "sun.max"; case .hype: return "flame" } }
        var music: String { switch self { case .punchy: return "beat"; case .clean: return "calm"; case .vlog: return "lofi"; case .hype: return "baila" } }
        var preset: String { switch self { case .punchy: return "Punch"; case .clean: return "Paper"; case .vlog: return "Focus"; case .hype: return "Heat" } }
        var look: Look { switch self { case .punchy: return .crisp; case .clean: return .portrait; case .vlog: return .golden; case .hype: return .vivid } }
        var zoom: [Double] { switch self { case .punchy: return [1, 1.16, 1.06, 1.24]; case .clean: return [1, 1.07]; case .vlog: return [1, 1.1, 1.04]; case .hype: return [1, 1.2, 1.1, 1.3] } }
        var joins: [TransitionKind] { switch self { case .punchy: return [.whip, .zoom]; case .clean: return [.dissolve]; case .vlog: return [.dissolve, .blur, .slide]; case .hype: return [.flash, .warp, .whip] } }
    }
    struct Options: Equatable { var vibe = Vibe.punchy; var captions = true; var music = true; var emoji = true; var language = Captions.Language.si }

    /// The loud parts of a clip, in seconds from its start; nil when it isn't speech.
    static func talk(_ c: Clip, _ url: URL) async throws -> [Listen.Span]? {
        guard c.media.kind == .video, c.media.hasAudio, c.volume > 0.02 else { return nil }
        let y = try await Listen.samples(url, from: c.sourceStart, length: min(120, c.sourceDuration)); guard y.count > Int(Listen.rate), speaks(y) else { return nil }
        return try await Listen.speech(url, from: c.sourceStart, length: c.sourceDuration)
    }
    /// Asks the phone's own sound classifier; the simple listener below only decides when that isn't available.
    static func speaks(_ x: [Float]) -> Bool {
        final class Ear: NSObject, SNResultsObserving { var voice = 0, all = 0
            func request(_ r: SNRequest, didProduce s: SNResult) {
                guard let c = s as? SNClassificationResult else { return }; all += 1
                let v = c.classification(forIdentifier: "speech")?.confidence ?? 0, m = c.classification(forIdentifier: "singing")?.confidence ?? 0; if v > 0.45 && v > m { voice += 1 }
            }
        }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav"), ear = Ear(); defer { try? FileManager.default.removeItem(at: u) }
        guard (try? Listen.wav(x.prefix(Int(Listen.rate) * 120)).write(to: u)) != nil, let a = try? SNAudioFileAnalyzer(url: u), let r = try? SNClassifySoundRequest(classifierIdentifier: .version1), (try? a.add(r, withObserver: ear)) != nil else { return isSpeech(x) }
        a.analyze(); return ear.all == 0 ? isSpeech(x) : ear.voice >= 1 && Double(ear.voice) / Double(ear.all) > 0.15
    }
    /// Speech comes in syllables: its loudness rises and falls three to seven times a second and it has pauses. Wind, engines and most music don't.
    static func isSpeech(_ x: [Float]) -> Bool {
        let l = Listen.levels(x, step: 320); guard l.count > 60 else { return false }      // 50 a second
        let s = l.sorted(), top = s[s.count * 9 / 10], low = s[s.count * 15 / 100]; guard top > 0.012 else { return false }
        var peaks = 0, last = -10
        let gate: Float = top * 0.35
        for i in 2..<(l.count - 2) {
            let v = l[i]; if v <= gate || i - last <= 5 { continue }
            if v < l[i - 1] || v <= l[i + 1] || v < l[i - 2] || v < l[i + 2] { continue }
            peaks += 1; last = i
        }
        let talking = Listen.speech(x).reduce(0) { $0 + $1.length }, pace = Double(peaks) / max(0.5, talking)
        return low < top * 0.22 && pace > 2.2 && pace < 9
    }

    /// Cuts the pauses out of a talking clip and lets each sentence have its own framing.
    static func talking(_ c: Clip, _ spans: [Listen.Span], zoom: [Double], turn: inout Int, focus: CGPoint?) -> [Clip] {
        let keep = Editor.spoken(spans, length: c.sourceDuration); guard !keep.isEmpty else { return [c] }
        var out: [Clip] = []
        for s in keep {
            var from = s.start
            // A long sentence is reframed on the way, so the picture never stands still for long.
            let parts = max(1, Int((s.length / 4.5).rounded())), step = s.length / Double(parts)
            for _ in 0..<parts {
                var n = c; if !out.isEmpty { n.id = UUID() }
                n.sourceStart = c.sourceStart + from; n.sourceDuration = step; n.curve = []; n.keys = []; n.transition = Transition()
                n.pose = framed(c.pose, zoom[turn % zoom.count], focus); turn += 1; from += step; out.append(n)
            }
        }
        return out
    }
    /// Zooms towards a point of the picture without showing its edge.
    static func framed(_ p: Pose, _ z: Double, _ f: CGPoint?) -> Pose {
        var q = p; q.scale = p.scale * z; let room = (z - 1) / 2
        if let f { q.x += min(room, max(-room, (0.5 - f.x) * z * 0.8)); q.y += min(room, max(-room, (0.42 - f.y) * z * 0.8)) }
        return q
    }

    /// The best stretch of a clip: sharp, well lit, moving but not shaking.
    static func best(_ url: URL, _ m: Media, length: Double) async throws -> Double {
        guard m.kind == .video, m.duration > length + 0.4 else { return 0 }
        var marks: [(Double, Double)] = [], last: [UInt8] = [], n = 0
        try await Frames.grey(url, from: 0, length: min(m.duration, 90), width: 96) { px, w, h, t in
            n += 1; if n % 5 != 1 { return true }
            var edge = 0, sum = 0, move = 0
            for y in stride(from: 1, to: h - 1, by: 2) { for x in stride(from: 1, to: w - 1, by: 2) {
                let i = y * w + x, v = Int(px[i]), a = Int(px[i + 1]), b = Int(px[i + w])
                edge += abs(v - a); edge += abs(v - b); sum += v
                if !last.isEmpty { move += abs(v - Int(last[i])) }
            } }
            let cells = max(1, (w / 2 - 1) * (h / 2 - 1)), k = Double(cells)
            let light: Double = Double(sum) / k / 255, sharp: Double = min(1, Double(edge) / k / 22), motion: Double = Double(move) / k / 255
            let lit: Double = 1 - min(1, abs(light - 0.48) * 1.8)
            let lively: Double = motion < 0.12 ? min(1, motion * 14) : max(0, 1 - (motion - 0.12) * 6)
            var mark: Double = sharp * 0.45; mark += lit * 0.3; mark += lively * 0.25
            marks.append((t, mark)); last = px; return true
        }
        return window(marks, length: length, total: m.duration)
    }
    static func window(_ m: [(Double, Double)], length: Double, total: Double) -> Double {
        var top = -1.0, at = 0.0
        for (t, _) in m where t + length <= total - 0.05 {
            let inside = m.filter { $0.0 >= t && $0.0 <= t + length }; guard !inside.isEmpty else { continue }
            var sum = 0.0, low = 9.0; for x in inside { sum += x.1; low = min(low, x.1) }
            let s: Double = sum / Double(inside.count) + low * 0.5; if s > top { top = s; at = t }
        }
        return at
    }
    /// How long each shot of a montage lasts, in beats: it opens slowly, then gathers pace, and holds the last one.
    static func shots(_ n: Int, beat: Double, vibe: Vibe) -> [Double] {
        let run: [Double] = vibe == .hype ? [2, 1, 1, 2, 1, 1] : vibe == .punchy ? [2, 2, 1, 1, 2] : vibe == .vlog ? [4, 3, 2, 3] : [4, 4]
        return (0..<n).map { i in
            var b = i == 0 || i == n - 1 ? 4 : run[(i - 1) % run.count]
            while b * beat < 0.7 { b *= 2 }; while b * beat > 4.2 { b /= 2 }
            return b * beat
        }
    }

    // MARK: words into pictures
    static let signs: [(String, [String])] = [
        ("❤️", ["ආදර", "love", "හිත"]), ("😂", ["හිනා", "විහිළු", "funny", "lol"]), ("😭", ["අඬ", "දුක", "sad", "cry"]), ("💰", ["සල්ලි", "මුදල", "රුපියල්", "money", "cash", "ලාභ"]), ("🔥", ["සිරා", "පට්ට", "සුපිරි", "fire", "best"]),
        ("🏠", ["ගෙදර", "ගෙවල්", "home", "house"]), ("🍛", ["කෑම", "බත්", "කන්න", "food", "රස"]), ("🚗", ["කාර්", "වාහන", "car", "drive"]), ("✈️", ["ගුවන්", "රට ය", "flight", "travel"]), ("🌧️", ["වැස්ස", "වහි", "rain"]), ("☀️", ["අව්ව", "sun"]),
        ("🎉", ["සුබ", "පාටි", "party", "congrat"]), ("🎂", ["උපන්දින", "birthday"]), ("📱", ["ෆෝන්", "phone", "app", "ඇප්"]), ("💻", ["කොම්පියුට", "laptop", "computer"]), ("⏰", ["වෙලාව", "ඉක්මන", "time", "late"]), ("💡", ["අදහස", "idea", "tip", "රහස"]),
        ("⚠️", ["පරිස්සම", "අනතුර", "danger", "careful"]), ("✅", ["හරිම", "හරියට", "correct"]), ("❌", ["වැරදි", "එපා", "wrong", "never"]), ("🎵", ["සින්දු", "music", "song"]), ("☕️", ["තේ ", "කෝපි", "tea", "coffee"]), ("🏖️", ["මුහුද", "වෙරළ", "beach"]), ("⛰️", ["කන්ද", "කඳු", "mountain"]), ("👶", ["බබා", "ළමයි", "baby"]), ("🐶", ["බල්ල", "dog"]), ("🙏", ["ස්තූති", "ස්තුති", "thank"]), ("👀", ["බලන්න", "look", "watch"]), ("🤔", ["ඇයි", "මොකද", "why"]), ("🏆", ["ජය", "දිනු", "win"])]
    static func sign(_ w: String) -> String? {
        let s = Fixes.bare(w).lowercased() + " "; guard s.count > 2 else { return nil }
        for (e, k) in signs where k.contains(where: { (s as NSString).range(of: $0, options: [.literal, .anchored]).location == 0 }) { return e }
        return nil
    }
    /// Emoji that pop up as something is mentioned: never two at once, never the same one twice in a row.
    static func stickers(_ caps: [TextItem], every: Double = 2.6) -> [TextItem] {
        var out: [TextItem] = [], free = 0.4, last = "", side = 1.0
        for c in caps.sorted(by: { $0.start < $1.start }) { for w in c.words {
            let t = c.start + w.t; guard t >= free, let e = sign(w.text), e != last else { continue }
            var x = TextItem(text: e, start: t, duration: 1.3, style: Stickers.emojiStyle(.beat)); x.style.size = 150; x.sticker = true; x.pose = Pose(x: 0.26 * side, y: c.pose.y - 0.17, rotation: 8 * side)
            x.style.extra.out = .pop; out.append(x); free = t + every; last = e; side = -side
        } }
        return out
    }
}

extension Editor {
    /// One tap: everything above, as a single step that can be undone.
    func autoEdit(_ o: AutoEdit.Options) {
        guard !project.clips.isEmpty else { return }
        let p = project, id = p.id
        slowly(L("ඔයාගේ clips බලනවා…", "Looking at your clips…")) { tell in
            let made = try await Editor.assemble(p, o) { v in tell(v * 0.55) }
            try Task.checkCancellation()
            var q = made.0, words = "", trouble: String?
            if made.1, o.captions {
                self.busy = L("Captions හදනවා…", "Writing the captions…")
                do {
                    let style = Captions.styles.first { $0.id == o.vibe.preset }!.style
                    let c = try await Captions.make(q, language: o.language, style: style, perLine: o.vibe == .clean ? 4 : 3, voiceOnly: false) { v in tell(0.55 + v * 0.45) }
                    q.texts.removeAll { $0.isCaption }; q.texts += c; words = L(", captions \(c.count)", ", \(c.count) captions")
                    if o.emoji { q.texts += AutoEdit.stickers(c) }
                } catch is CancellationError { throw CancellationError() } catch { trouble = error.localizedDescription }
            }
            if o.music, let u = Music.url(o.vibe.music) {
                var a = try await Store.importAudio(u, name: Music.title(o.vibe.music), into: id, origin: Music.origin(o.vibe.music), library: o.vibe.music); let len = q.mainEnd
                q.audios.removeAll { !$0.isVoice && $0.auto == true }
                a.auto = true; a.volume = made.1 ? 0.35 : 0.9; var at = 0.0
                while at < len - 0.3 { var b = a; b.id = UUID(); b.start = at; b.duration = min(a.total, len - at); if at + a.total >= len { b.fadeOut = min(1, b.duration / 3) }; q.audios.append(b); at += a.total }
                if made.1 { q.duck = 0.6 }
            }
            self.pick = .none; self.edit { $0 = q }; self.seek(0); self.play()
            self.note = trouble ?? L("හරි! Clips \(q.clips.count)\(words). කැමති නැත්නම් Undo කරන්න.", "Done: \(q.clips.count) clips\(words). Undo if it isn't for you.")
        }
    }
    /// The cutting, without anything that needs a network. The second value tells whether someone talks.
    nonisolated static func assemble(_ p: Project, _ o: AutoEdit.Options, tell: @escaping (Double) -> Void) async throws -> (Project, Bool) {
        var q = p, spans: [UUID: [Listen.Span]] = [:]; let n = Double(p.clips.count)
        for (i, c) in p.clips.enumerated() { try Task.checkCancellation(); if let s = try await AutoEdit.talk(c, Store.url(p.id, c.media.file)), !s.isEmpty { spans[c.id] = s }; tell(Double(i + 1) / n * 0.4) }
        let talk = !spans.isEmpty; var out: [Clip] = [], turn = 0
        if talk {
            for (i, c) in p.clips.enumerated() {
                try Task.checkCancellation()
                var c = c; c.look = c.look == .none ? o.vibe.look : c.look; c.lookAmount = 0.6; c.fill = p.aspect == .tall || c.fill
                if let s = spans[c.id] {
                    let face = await AutoEdit.face(Store.url(p.id, c.media.file), at: c.sourceStart + min(1, c.sourceDuration / 2))
                    var part = AutoEdit.talking(c, s, zoom: o.vibe.zoom, turn: &turn, focus: face)
                    if i + 1 < p.clips.count, let l = part.indices.last { part[l].transition = Transition(kind: o.vibe.joins[i % o.vibe.joins.count], duration: 0.35) }
                    out += part
                } else { c.volume *= 0.4; if c.duration > 3.5 { c.sourceStart += try await AutoEdit.best(Store.url(p.id, c.media.file), c.media, length: 3 * c.speed); c.sourceDuration = min(3 * c.speed, c.media.kind == .photo ? 3 : c.media.duration - c.sourceStart) }; out.append(c) }
                tell(0.4 + Double(i + 1) / n * 0.6)
            }
        } else {
            let beat = 60 / (Music.find(o.vibe.music)?.bpm ?? 120), len = AutoEdit.shots(p.clips.count, beat: beat, vibe: o.vibe)
            for (i, c) in p.clips.enumerated() {
                try Task.checkCancellation()
                let last = i == p.clips.count - 1, kind = i % 3 == 2 && !last ? o.vibe.joins[i / 3 % o.vibe.joins.count] : .none, over = kind == .none ? 0 : min(0.3, len[i] * 0.4)
                var x = Template.fit(c.media, .init(length: len[i] + over, transition: Transition(kind: kind, duration: over), fx: c.media.kind == .photo ? .drift : i % 5 == 3 && o.vibe != .clean ? .pulse : .none, look: o.vibe.look), round: 0)
                x.id = c.id; x.lookAmount = 0.7; x.volume = 0
                if c.media.kind == .video { x.sourceStart = min(max(0, c.media.duration - x.sourceDuration), try await AutoEdit.best(Store.url(p.id, c.media.file), c.media, length: x.sourceDuration)) }
                out.append(x); tell(0.4 + Double(i + 1) / n * 0.6)
            }
        }
        q.clips = out; q.texts.removeAll { $0.isCaption || $0.sticker == true }
        return (q, talk)
    }
}
extension AutoEdit {
    static func face(_ u: URL, at t: Double) async -> CGPoint? {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: u)); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 480, height: 480)
        guard let i = try? await g.image(at: Builder.time(t)).image else { return nil }
        let r = VNDetectFaceRectanglesRequest(); try? VNImageRequestHandler(cgImage: i).perform([r])
        return (r.results ?? []).max { $0.boundingBox.width < $1.boundingBox.width }.map { CGPoint(x: $0.boundingBox.midX, y: 1 - $0.boundingBox.midY) }
    }
}
