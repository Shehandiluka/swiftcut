import Foundation

/// What can be asked for in words. The phone understands the usual ways of saying these itself; only a request it can't place is sent to the AI, which answers in the same short form.
extension String {
    /// Finds letters even inside a joined Sinhala letter, which `contains` treats as one unbreakable character.
    func holds(_ w: String) -> Bool { (self as NSString).range(of: w, options: .literal).location != NSNotFound }
}
enum Command: Equatable {
    case speed(Double), volume(Double), music(Double), look(Look), bright(Double), contrast(Double), colour(Double), warm(Double)
    case silence, captions, translate(Captions.Language), text(String), trimStart(Double), trimEnd(Double), keepFirst(Double), split, delete, reverse, freeze, stabilize, denoise, duck, reframe, retouch, cutout, blurBack
    case aspect(Aspect), song(String), transition(TransitionKind), effect(Fx), fillers, auto, undo, mute

    static let guide = "speed <0.25-4> | volume <0-200> | music <0-200> | filter <\(Look.allCases.map(\.rawValue).joined(separator: ","))> | bright <-100-100> | contrast <-100-100> | colour <-100-100> | warm <-100-100> | silence | fillers | captions | translate <si,en,ta> | text <words> | trimstart <seconds> | trimend <seconds> | keepfirst <seconds> | split | delete | reverse | freeze | stabilize | denoise | duck | reframe | retouch | cutout | blurback | aspect <9:16,4:5,1:1,16:9> | song <baila,beat,lofi,calm> | transition <\(TransitionKind.allCases.map(\.rawValue).joined(separator: ","))> | effect <\(Fx.allCases.map(\.rawValue).joined(separator: ","))> | auto | undo | mute"

    /// Reads one line of the short form. Anything out of range or unknown is refused.
    static func read(_ line: String) -> Command? {
        let p = line.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 1).map(String.init); guard let k = p.first?.lowercased() else { return nil }
        let a = p.count > 1 ? p[1].trimmingCharacters(in: .whitespaces) : ""
        func n(_ r: ClosedRange<Double>) -> Double? { guard let v = Double(a.replacingOccurrences(of: "%", with: "").replacingOccurrences(of: "x", with: "")), v.isFinite else { return nil }; return min(r.upperBound, max(r.lowerBound, v)) }
        switch k {
        case "speed": return n(0.25...4).map { .speed($0) }
        case "volume": return n(0...200).map { .volume($0 / 100) }
        case "music": return n(0...200).map { .music($0 / 100) }
        case "filter": return Look(rawValue: a).map { .look($0) }
        case "bright": return n(-100...100).map { .bright($0 / 100) }
        case "contrast": return n(-100...100).map { .contrast($0 / 100) }
        case "colour", "color": return n(-100...100).map { .colour($0 / 100) }
        case "warm": return n(-100...100).map { .warm($0 / 100) }
        case "silence": return .silence
        case "fillers": return .fillers
        case "captions": return .captions
        case "translate": return Captions.Language(rawValue: a).map { .translate($0) }
        case "text": let t = a.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”'")); return t.isEmpty ? nil : .text(String(t.prefix(200)))
        case "trimstart": return n(0.1...600).map { .trimStart($0) }
        case "trimend": return n(0.1...600).map { .trimEnd($0) }
        case "keepfirst": return n(0.5...3600).map { .keepFirst($0) }
        case "split": return .split
        case "delete": return .delete
        case "reverse": return .reverse
        case "freeze": return .freeze
        case "stabilize": return .stabilize
        case "denoise": return .denoise
        case "duck": return .duck
        case "reframe": return .reframe
        case "retouch": return .retouch
        case "cutout": return .cutout
        case "blurback": return .blurBack
        case "aspect": return Aspect(rawValue: a).map { .aspect($0) }
        case "song": return Music.all.contains { $0.id == a } ? .song(a) : nil
        case "transition": return TransitionKind(rawValue: a).map { .transition($0) }
        case "effect": return Fx(rawValue: a).map { .effect($0) }
        case "auto": return .auto
        case "undo": return .undo
        case "mute": return .mute
        default: return nil
        }
    }

    // MARK: on the phone
    static let numbers: [(String, Double)] = [("භාගයක්", 0.5), ("බාගයක්", 0.5), ("half", 0.5), ("එකහමාර", 1.5), ("දහය", 10), ("දෙක", 2), ("තුන", 3), ("හතර", 4), ("පහ", 5), ("හය", 6), ("හත", 7), ("අට", 8), ("නවය", 9), ("එකක්", 1), ("two", 2), ("three", 3), ("four", 4), ("five", 5), ("ten", 10)]
    static func number(_ s: String) -> Double? {
        if let r = s.range(of: #"[0-9]+(\.[0-9]+)?"#, options: .regularExpression) { return Double(s[r]) }
        return numbers.first { s.holds($0.0) }?.1
    }
    /// The usual ways of asking, in Sinhala, Singlish-free English and a mix of the two. Returns nil when any part of the request isn't understood.
    static func parse(_ request: String) -> [Command]? {
        var out: [Command] = []
        for part in pieces(request) { guard let c = one(part) else { return nil }; out += c }
        return out.isEmpty ? nil : out
    }
    static func pieces(_ s: String) -> [String] {
        // Words to be written on the video may hold anything, so they aren't taken apart.
        if quoted(s) != nil { return [s] }
        var t = s.lowercased().replacingOccurrences(of: "black and white", with: "b&w").replacingOccurrences(of: #"(?<![0-9])[.,]|[.,](?![0-9])|[;\n]"#, with: "|", options: .regularExpression)
        for j in [" සහ ", " ඊට පස්සේ ", " ඊළඟට ", " then ", " and "] { t = t.replacingOccurrences(of: j, with: "|") }
        for j in ["කරලා ", "දාලා ", "කපලා ", "අයින් කරලා "] { t = t.replacingOccurrences(of: j, with: j + "|") }
        return t.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    static func quoted(_ s: String) -> String? {
        for e in [#"[\"“']([^\"”']+)[\"”']\s*(කියලා|kiyala|text|අකුරු)"#, #"(?:write|add text|text)\s+[\"“']?([^\"”']+)[\"”']?$"#, #"^(.+?)\s+කියලා\s+(?:ලියන්න|text|දාන්න|අකුරු)"#] {
            guard let r = try? NSRegularExpression(pattern: e, options: .caseInsensitive), let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let g = Range(m.range(at: 1), in: s) else { continue }
            let v = s[g].trimmingCharacters(in: .whitespaces); if !v.isEmpty { return v }
        }
        return nil
    }
    private static func one(_ s: String) -> [Command]? {
        func has(_ w: String...) -> Bool { w.contains { s.holds($0) } }
        if let q = quoted(s) { return [.text(q)] }
        let less = has("අඩු", "less", "lower", "down", "reduce", "quiet"), more = has("වැඩි", "more", "louder", "up", "increase"), off = has("අයින්", "remove", "නැති", "off", "නවත්ත", "delete", "මකන්න", "කපන්න", "cut")
        if has("undo", "අන්ඩු", "ආපහු කලින්") { return [.undo] }
        if has("one tap", "auto edit", "ඔයාම edit", "ඔක්කොම edit", "ඔයාම හදන්න") { return [.auto] }
        if has("translate", "පරිවර්තන", "ට හරවන්න", "වලට හරවන්න") { return [.translate(has("සිංහල", "sinhala") && !has("සිංහලෙන්") ? .si : has("දෙමළ", "tamil") ? .ta : .en)] }
        if has("caption", "subtitle", "කැප්ෂන්", "උපසිරැසි", "සබ්ටයිට්ල්") { return [.captions] }
        if has("නිශ්ශබ්ද", "නිශ්ශබ්‍ද", "නිහඬ", "silence", "silent", "pause") { return [.silence] }
        if has("filler", "අහ් ", "ම්ම්") { return [.fillers] }
        if has("noise", "ඝෝෂා", "නොයිස්") { return [.denoise] }
        if has("tiktok", "reel", "ටික්ටොක්", "රීල්", "9:16", "vertical", "සිරස්") { return [.aspect(.tall)] }
        if has("youtube", "යූටියුබ්", "16:9", "තිරස්") { return [.aspect(.wide)] }
        if has("square", "සමචතුරස්‍ර", "1:1") { return [.aspect(.square)] }
        if has("4:5") { return [.aspect(.feed)] }
        let song = has("music", "සින්දු", "සංගීත", "මියුසික්", "song")
        if song {
            for m in Music.all where has(m.id, m.si, m.en.lowercased()) { return [.song(m.id)] }
            if has("කතා කරද්දි", "කතා කරද්දී", "while") { return [.duck] }
            if off && !less { return [.music(0)] }
            if let n = number(s), has("%", "සීයට", "percent") { return [.music(min(2, n / 100))] }
            if less { return [.music(has("ගොඩක්", "a lot") ? 0.15 : 0.35)] }
            if more { return [.music(1.4)] }
            if has("දාන්න", "add", "එකක්") { return [.song("beat")] }
        }
        if has("mute", "සද්දෙ අයින්", "සද්දය අයින්", "සද්ද නැති", "සද්දේ අයින්") { return [.mute] }
        if has("සද්ද", "volume", "සවුන්ඩ්", "sound") { if let n = number(s), has("%", "සීයට", "percent") { return [.volume(min(2, n / 100))] }; if less { return [.volume(0.5)] }; if more { return [.volume(1.6)] } }
        if has("වේගවත්", "වේගෙන්", "වේගය වැඩි", "ස්පීඩ්", "speed", "fast", "ඉක්මන්") && !has("slow", "අඩු") { return [.speed(number(s).map { min(4, max(1.05, $0)) } ?? (has("ටිකක්", "little", "bit") ? 1.25 : 1.5))] }
        if has("හෙමින්", "හෙමිහිට", "slow", "වේගය අඩු", "ස්ලෝ") { return [.speed(number(s).map { $0 >= 1 ? 1 / min(4, $0) : max(0.25, $0) } ?? 0.5)] }
        if has("අන්තිම", "අවසාන", "last"), has("තත්පර", "second") || has("sec"), let n = number(s) { return [.trimEnd(n)] }
        if has("මුල්", "පළමු", "first", "මුලින්"), has("තත්පර", "sec"), let n = number(s) { return off ? [.trimStart(n)] : [.keepFirst(n)] }
        if has("reverse", "ආපස්සට", "රිවර්ස්") { return [.reverse] }
        if has("freeze", "නවත්තලා පෙන්න") { return [.freeze] }
        if has("stabili", "හෙලවෙ", "හෙල්ලෙ", "ගැස්සෙ", "shak") { return [.stabilize] }
        if has("retouch", "හම ", "මූණ ලස්සන", "beauty", "මූණ") { return [.retouch] }
        if has("මැදට", "reframe", "center") { return [.reframe] }
        if has("පසුබිම", "background", "බැක්ග්‍රවුන්ඩ්") { return has("blur", "බොඳ") ? [.blurBack] : off ? [.cutout] : nil }
        if has("කළු සුදු", "කලු සුදු", "black and white", "black & white", "b&w", "mono") { return [.look(.mono)] }
        if has("filter", "ෆිල්ටර්", "look") { for l in Look.allCases where l != .none && s.contains(l.name.lowercased()) { return [.look(l)] }; return off ? [.look(.none)] : [.look(.vivid)] }
        if has("පරණ", "retro", "vintage") { return [.look(.vintage)] }
        if has("cinema", "සිනමා", "film") { return [.look(.teal)] }
        if has("එළිය", "ආලෝක", "bright", "light") { return [.bright(less || has("dark") ? -0.25 : 0.25)] }
        if has("අඳුරු", "dark") { return [.bright(-0.25)] }
        if has("contrast", "කොන්ට්‍රාස්ට්") { return [.contrast(less ? -0.25 : 0.25)] }
        if has("පාට", "වර්ණ", "colour", "color") { return [.colour(less ? -0.3 : 0.3)] }
        if has("උණුසුම්", "warm") { return [.warm(0.3)] }
        if has("transition", "ට්‍රාන්සිෂන්") { for t in TransitionKind.allCases where t != .none && s.contains(t.name.lowercased()) { return [.transition(t)] }; return [.transition(off ? .none : .dissolve)] }
        if has("effect", "ඉෆෙක්ට්") { for f in Fx.allCases where f != .none && s.contains(f.name.lowercased()) { return [.effect(f)] }; return nil }
        if has("split", "දෙකට කපන්න", "මෙතනින් කපන්න") { return [.split] }
        if off, has("clip", "ක්ලිප්", "මේක", "this") { return [.delete] }
        return nil
    }
    static func plan(_ request: String) async throws -> [Command] {
        if let c = parse(request) { return c }
        let a = try await Cloud.ask("You control a video editor. Turn the request into commands, one per line, and write nothing else. Commands: \(guide). If nothing fits write: none.\nRequest: \(request.prefix(300))")
        return a.split(whereSeparator: \.isNewline).prefix(8).compactMap { read(String($0)) }
    }
    var label: String {
        switch self {
        case .speed(let v): return "Speed \(String(format: "%g", v))x"
        case .volume(let v): return "Volume \(Int(v * 100))"
        case .music(let v): return "Music \(Int(v * 100))"
        case .look(let l): return "Filter: \(l.name)"
        case .bright(let v): return "Brightness \(Int(v * 100))"
        case .contrast(let v): return "Contrast \(Int(v * 100))"
        case .colour(let v): return "Saturation \(Int(v * 100))"
        case .warm(let v): return "Warmth \(Int(v * 100))"
        case .silence: return "Smart cut"
        case .fillers: return "Filler words"
        case .captions: return "Captions"
        case .translate(let l): return "Translate: \(l.english)"
        case .text(let s): return "Text: \(s)"
        case .trimStart(let v): return "Trim start \(String(format: "%g", v))s"
        case .trimEnd(let v): return "Trim end \(String(format: "%g", v))s"
        case .keepFirst(let v): return "Keep first \(String(format: "%g", v))s"
        case .aspect(let a): return "Canvas \(a.rawValue)"
        case .song(let s): return "Music: \(Music.title(s))"
        case .transition(let t): return "Transition: \(t.name)"
        case .effect(let f): return "Effect: \(f.name)"
        case .blurBack: return "Blur background"
        case .auto: return "One-tap edit"
        default: return "\(self)".capitalized
        }
    }
}

extension Editor {
    /// The clips a command is about: the chosen one, or all of them.
    private func each(_ p: inout Project, _ f: (inout Clip) -> Void) { if let c = clip { Editor.change(c.id, in: &p, f) } else { for i in p.clips.indices { f(&p.clips[i]) } } }
    /// Carries the commands out in order. Quick ones happen at once; slow ones run one after another.
    func carry(_ list: [Command]) async {
        for c in list {
            switch c {
            case .speed(let v): edit { p in each(&p) { if $0.media.kind == .video { $0.speed = v; $0.curve = [] } } }
            case .volume(let v): edit { p in each(&p) { $0.volume = v } }
            case .mute: edit { p in each(&p) { $0.volume = 0 } }
            case .music(let v): edit { p in for i in p.audios.indices where !p.audios[i].isVoice { p.audios[i].volume = v } }
            case .look(let l): edit { p in each(&p) { $0.look = l; $0.lookAmount = 1 } }
            case .bright(let v): edit { p in each(&p) { $0.adjust.brightness = min(1, max(-1, $0.adjust.brightness + v)) } }
            case .contrast(let v): edit { p in each(&p) { $0.adjust.contrast = min(1, max(-1, $0.adjust.contrast + v)) } }
            case .colour(let v): edit { p in each(&p) { $0.adjust.saturation = min(1, max(-1, $0.adjust.saturation + v)) } }
            case .warm(let v): edit { p in each(&p) { $0.adjust.warmth = min(1, max(-1, $0.adjust.warmth + v)) } }
            case .silence: await cutSilence()
            case .fillers: cutFillers()
            case .captions: await quickCaptions(.si)
            case .translate(let l): if !project.texts.contains(where: \.isCaption) { await quickCaptions(l == .si ? .en : .si) }; await translate(l, both: true)
            case .text(let s): let t = clock.t; addText(s, style: Captions.styles.first { $0.id == "Clean" }!.style); seek(t + 0.5)
            case .trimStart(let v): if v < project.duration - 0.3 { edit { $0.remove(from: 0, to: v) }; seek(0) }
            case .trimEnd(let v): let d = project.mainEnd; if v < d - 0.3 { edit { $0.remove(from: d - v, to: d) } }
            case .keepFirst(let v): let d = project.mainEnd; if v < d - 0.05 { edit { $0.remove(from: v, to: d) } }
            case .split: split()
            case .delete: if pick == .none { under() }; if pick != .none { remove() }
            case .reverse: if clip == nil { under() }; await reverse()
            case .freeze: if clip == nil { under() }; await freeze()
            case .stabilize: if clip == nil { under() }; stabilize(0.55); await idle()
            case .denoise: if clip == nil && audio == nil { under() }; voice(noise: 0.7, fx: .none); await idle()
            case .duck: if project.duck == nil { toggleDuck() }
            case .reframe: reframe(all: clip == nil); await idle()
            case .retouch: edit { p in each(&p) { $0.retouch = Retouch() } }
            case .cutout: edit { p in each(&p) { $0.cutout = true } }
            case .blurBack: edit { $0.background = "blur" }
            case .aspect(let a): edit { $0.aspect = a }
            case .song(let s): if let u = Music.url(s), let a = try? await Store.importAudio(u, name: Music.title(s), into: project.id, origin: Music.origin(s), library: s) { edit { p in p.audios.removeAll { !$0.isVoice && $0.start < 0.5 && $0.duration > 4 }; var b = a; b.duration = min(a.total, max(1, p.mainEnd)); b.volume = 0.6; b.fadeOut = 0.6; p.audios.append(b) } }
            case .transition(let t): edit { p in for i in p.clips.indices.dropLast() { p.clips[i].transition = Transition(kind: t, duration: 0.5) } }
            case .effect(let f): pick = .none; addEffect(f)
            case .auto: autoEdit(.init()); await idle()
            case .undo: undo()
            }
        }
    }
    private func under() { let t = clock.t; if let c = project.layout.last(where: { t >= $0.start - 0.01 }) { pick = .clip(c.clip.id) } }
    func idle() async { while busy != nil { try? await Task.sleep(nanoseconds: 100_000_000) } }

    // MARK: words
    func quickCaptions(_ l: Captions.Language) async {
        slowly(L("Captions හදනවා…", "Writing the captions…")) { tell in
            let t = try await Captions.make(self.project, language: l, style: Captions.styles[0].style, perLine: 3, voiceOnly: self.project.audios.contains { !$0.isVoice }, progress: tell)
            try Task.checkCancellation(); self.setCaptions(t)
        }
        await idle()
    }
    func translate(_ l: Captions.Language, both: Bool) async {
        let caps = project.texts.filter { $0.isCaption && $0.under != true }; guard !caps.isEmpty else { return }
        slowly(L("පරිවර්තනය කරනවා…", "Translating…")) { tell in
            let g = Subtitles.groups(caps); var done: [(Subtitles.Group, String)] = []
            for (i, x) in g.enumerated() { try Task.checkCancellation(); done.append((x, try await Cloud.translate(x.text, to: l))); tell(Double(i + 1) / Double(g.count)) }
            self.use(Subtitles.apply(self.project, done, both: both))
            self.note = L("පරිවර්තනය ලෑස්තියි. Post කරන්න කලින් කියවලා බලන්න.", "Translated. Read it through before you post.")
        }
        await idle()
    }
    func cutWords(_ ids: Set<Int>) { let t = Transcript(project), was = project.duration; guard !ids.isEmpty else { return }; pick = .none; edit { $0.remove(t.spans(ids)) }; note = L("තත්පර \(String(format: "%.1f", was - project.duration))ක් කැපුවා", "Cut \(String(format: "%.1f", was - project.duration))s") }
    func cutFillers() { let t = Transcript(project), f = t.filler.union(t.repeats); if f.isEmpty { note = t.items.isEmpty ? L("මුලින් captions හදන්න.", "Make captions first.") : L("අනවශ්‍ය වචන හම්බුණේ නැහැ.", "No filler words found.") } else { cutWords(f) } }
    /// Puts a voice reading `s` at the playhead, with captions that match it exactly.
    func speak(_ s: String, as who: String, _ tone: Cloud.Tone, captions: Bool) {
        let id = project.id, at = clock.t
        slowly(L("කටහඬ හදනවා…", "Making the voice…")) { _ in
            self.busyValue = nil
            let u = try await Cloud.speak(s, as: who, tone); defer { try? FileManager.default.removeItem(at: u) }
            var a = try await Store.importAudio(u, name: Voice.name, into: id, role: .voice, origin: .generated); a.start = at
            let heard = Listen.speech(try await Listen.samples(u)); try Task.checkCancellation()
            self.edit { p in
                p.audios.append(a)
                if captions {
                    let w = Captions.align(s, to: heard.isEmpty ? [.init(start: 0, end: a.duration)] : heard)
                    p.texts += Captions.lines(w, style: p.texts.first { $0.isCaption }?.style ?? Captions.styles[0].style, perLine: 3).map { var t = $0; t.start += at; return t }
                }
            }
            self.pick = .audio(a.id); self.seek(at); self.play()
        }
    }
}
