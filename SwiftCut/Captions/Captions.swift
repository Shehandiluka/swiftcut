import Foundation
import Security

/// Sinhala captions. The phone finds where someone is speaking; only those pieces of sound go to the speech service;
/// the words that come back are laid over the speech that the phone measured.
enum Captions {
    enum Failure: LocalizedError {
        case noSpeech, offline, limit, badKey, service(String)
        var errorDescription: String? {
            switch self {
            case .noSpeech: return L("වීඩියෝ එකේ කතාවක් හම්බුණේ නැහැ. Volume එක බලලා ආයෙ උත්සාහ කරන්න.", "No speech was found. Check the clip's volume and try again.")
            case .offline: return L("Internet නැහැ. Captions හදන්න connection එකක් ඕනේ.", "You're offline. Captions need a connection.")
            case .limit: return L("අද captions සීමාව ඉවරයි. හෙට උත්සාහ කරන්න, නැත්නම් Settings වලට Gemini key එකක් දාන්න.", "Today's caption limit is used up. Try tomorrow, or add a Gemini key in Settings.")
            case .badKey: return L("Gemini key එක වැරදියි. Settings වලින් බලන්න.", "The Gemini key was refused. Check it in Settings.")
            case .service(let s): return L("Captions සේවාව දැන් වැඩ නැහැ (\(s)). ටිකකින් උත්සාහ කරන්න.", "The caption service isn't working right now (\(s)). Try again in a while.")
            }
        }
    }
    enum Language: String, CaseIterable, Identifiable { case si, ta, en; var id: String { rawValue }
        var name: String { self == .si ? "සිංහල" : self == .ta ? "தமிழ்" : "English" }
        var english: String { self == .si ? "Sinhala" : self == .ta ? "Tamil" : "English" }
    }

    static func make(_ p: Project, language: Language, style: TextStyle, perLine: Int, voiceOnly: Bool, progress: @escaping (Double) -> Void) async throws -> [TextItem] {
        // When nobody speaks in the clips themselves, the words are in the song.
        var x: [Float] = [], chunks: [[Listen.Span]] = []
        for alone in voiceOnly ? [true, false] : [false] where chunks.isEmpty { x = try await heard(p, voiceOnly: alone); chunks = group(Listen.speech(x)) }
        let levels = Listen.levels(x, step: 160)
        guard !chunks.isEmpty else { throw Failure.noSpeech }
        var words: [Word] = []
        for (i, c) in chunks.enumerated() {
            progress(Double(i) / Double(chunks.count))
            let a = max(0, Int(c.first!.start * Listen.rate)), b = min(x.count, Int(c.last!.end * Listen.rate))
            guard b > a else { continue }
            let from = Double(a) / Listen.rate, len = Double(b - a) / Listen.rate
            for piece in try await Speech.transcribe(Listen.wav(x[a..<b]), language: language, length: len) {
                // With times from the service each phrase is laid only over its own stretch of speech.
                let own = piece.span.map { s in c.compactMap { v -> Listen.Span? in let l = max(v.start, from + s.start - 0.15), h = min(v.end, from + s.end + 0.15); return h - l > 0.08 ? .init(start: l, end: h) : nil } } ?? c
                words += snap(align(Fixes.apply(piece.text), to: own.isEmpty ? c : own), levels)
            }
        }
        guard !words.isEmpty else { throw Failure.noSpeech }
        words.sort { $0.t < $1.t }
        return lines(words, style: style, perLine: perLine)
    }

    static func heard(_ p: Project, voiceOnly: Bool) async throws -> [Float] {
        guard let f = try await Exporter.sound(p, voiceOnly: voiceOnly) else { return [] }
        defer { try? FileManager.default.removeItem(at: f) }; return polish(try await Listen.samples(f))
    }
    /// Takes rumble off and brings a quiet voice up, which is most of what a speech service needs.
    static func polish(_ x: [Float]) -> [Float] {
        var o = x, last: Float = 0, prev: Float = 0
        for i in x.indices { let v = x[i]; last = 0.969 * (last + v - prev); prev = v; o[i] = last }
        let loud = stride(from: 0, to: o.count, by: 7).map { abs(o[$0]) }.sorted(), top = loud.isEmpty ? 0 : loud[loud.count * 995 / 1000]
        guard top > 0.0005 else { return o }
        let g = min(12, 0.6 / top); return o.map { max(-1, min(1, $0 * g)) }
    }
    /// Moves the border between two words to the quietest moment nearby; `levels` has 100 values a second.
    static func snap(_ w: [Word], _ levels: [Float]) -> [Word] {
        var o = w
        for i in o.indices.dropFirst() {
            let gap = o[i].t - (o[i - 1].t + o[i - 1].d); guard gap < 0.06 else { continue }
            let c = Int(o[i].t * 100), short: Double = min(o[i - 1].d, o[i].d) * 0.45, r = Int(min(0.14, short) * 100)
            let a = max(0, c - r), b = min(levels.count - 1, c + r); guard r > 1, a < b else { continue }
            var at = c, low = Float.infinity
            for k in a...b { let far = Float(abs(k - c)), v: Float = levels[k] * (1 + 0.02 * far); if v < low { low = v; at = k } }
            let t = Double(at) / 100, end = o[i].t + o[i].d
            o[i - 1].d = max(0.05, t - o[i - 1].t); o[i].t = t; o[i].d = max(0.05, end - t)
        }
        return o
    }

    /// Packs speech into pieces of up to 16 seconds, cutting only in pauses (or, in an endless monologue, every 16 seconds).
    static func group(_ spans: [Listen.Span], limit: Double = 16) -> [[Listen.Span]] {
        var out: [[Listen.Span]] = []
        for s in spans {
            var s = s
            while s.length > limit { out.append([.init(start: s.start, end: s.start + limit)]); s.start += limit }
            if let first = out.last?.first, s.end - first.start <= limit { out[out.count - 1].append(s) } else { out.append([s]) }
        }
        return out
    }

    /// Spreads the words over the measured speech; longer words get more time, pauses get none.
    static func align(_ text: String, to spans: [Listen.Span]) -> [Word] {
        let parts = text.split(whereSeparator: { $0.isWhitespace }).map(String.init).filter { $0.contains { $0.isLetter || $0.isNumber } }
        guard !parts.isEmpty else { return [] }
        let total = spans.reduce(0) { $0 + $1.length }
        let weight = parts.map { Double($0.count) + 1.5 }, sum = weight.reduce(0, +)
        func real(_ s: Double) -> Double {
            var left = s
            for (i, sp) in spans.enumerated() { if left <= sp.length || i == spans.count - 1 { return sp.start + min(left, sp.length) }; left -= sp.length }
            return 0
        }
        var used = 0.0
        return zip(parts, weight).map { w, k in
            let a = real(used + 0.0001), len = k / sum * total
            used += len
            return Word(text: w, t: a, d: max(0.08, real(used) - a))
        }
    }

    static func lines(_ words: [Word], style: TextStyle, perLine: Int) -> [TextItem] {
        var out: [[Word]] = []
        for w in words {
            if let l = out.last, let p = l.last, l.count < perLine, l.reduce(0, { $0 + $1.text.count + 1 }) + w.text.count <= 26, w.t - (p.t + p.d) < 0.4, !".?!".contains(p.text.last ?? " ") {
                out[out.count - 1].append(w)
            } else { out.append([w]) }
        }
        return out.enumerated().map { i, l in
            let start = l[0].t, next = i + 1 < out.count ? out[i + 1][0].t : .infinity
            let end = min(next, l.last!.t + l.last!.d + 0.35)
            var t = TextItem(text: l.map(\.text).joined(separator: " "), start: start, duration: max(0.2, end - start), style: style)
            t.pose.y = 0.24; t.isCaption = true
            t.words = l.map { Word(text: $0.text, t: $0.t - start, d: $0.d) }
            return t
        }
    }
    /// After the words of a caption are edited by hand, its timings are spread again.
    static func retime(_ t: inout TextItem) {
        guard !t.words.isEmpty else { return }
        t.words = align(t.text, to: [.init(start: 0, end: t.duration)])
    }

    struct Preset: Identifiable { let id: String, group: Int, style: TextStyle }     // group 0: follows the voice, 1: titles
    static let styles: [Preset] = {
        func s(_ id: String, _ g: Int, _ f: (inout TextStyle) -> Void) -> Preset { var t = TextStyle(); t.size = 76; f(&t); return Preset(id: id, group: g, style: t) }
        return [
            s("Focus", 0) { $0.words = .colour; $0.font = "SCRound"; $0.strokeWidth = 0.32; $0.spoken = "FFD84D" },
            s("Marker", 0) { $0.words = .box; $0.spoken = "3D7BFF"; $0.font = "SCRound" },
            s("Punch", 0) { $0.words = .grow; $0.spoken = "46E58B"; $0.font = "SCHeavy"; $0.size = 94; $0.strokeWidth = 0.5 },
            s("Solo", 0) { $0.words = .oneByOne; $0.font = "SCHeavy"; $0.size = 136; $0.strokeWidth = 0.45 },
            s("Heat", 0) { $0.words = .box; $0.spoken = "FF4B3E"; $0.font = "SCHeavy"; $0.size = 88; $0.shadow = false },
            s("Paper", 0) { $0.background = "FFFFFF"; $0.color = "15161A"; $0.shadow = false; $0.words = .colour; $0.spoken = "2F6BFF"; $0.font = "SCRound"; $0.size = 64 },
            s("Glass", 0) { $0.background = "15161A"; $0.shadow = false; $0.words = .colour; $0.spoken = "8FE3FF"; $0.font = "SCSans"; $0.size = 58 },
            s("Whisper", 0) { $0.words = .colour; $0.color = "BFC3CC"; $0.spoken = "FFFFFF"; $0.font = "SCClassic"; $0.size = 78 },
            s("Clean", 1) { $0.anim = .fade; $0.font = "SCSans"; $0.size = 64 },
            s("Cinema", 1) { $0.anim = .fade; $0.font = "SCSerif"; $0.size = 62; $0.extra.tracking = 0.35 },
            s("Gold", 1) { $0.anim = .rise; $0.font = "SCClassic"; $0.size = 110; $0.color = "FFF1B8"; $0.extra.second = "C8862B" },
            s("Chrome", 1) { $0.anim = .zoomOut; $0.font = "SCHeavy"; $0.size = 116; $0.color = "FFFFFF"; $0.extra.second = "7F8CA3"; $0.strokeWidth = 0.15 },
            s("Neon", 1) { $0.anim = .flicker; $0.font = "SCRound"; $0.size = 96; $0.color = "FFFFFF"; $0.extra.second = "FF2E88"; $0.extra.glow = 1; $0.shadow = false },
            s("Aqua", 1) { $0.anim = .wave; $0.font = "SCRound"; $0.size = 98; $0.color = "E9FFFB"; $0.extra.second = "18B7C9"; $0.extra.glow = 0.7; $0.shadow = false },
            s("Dusk", 1) { $0.anim = .pop; $0.font = "SCHeavy"; $0.size = 112; $0.color = "FFB36B"; $0.extra.second = "C2347A"; $0.strokeWidth = 0.2 },
            s("Outline", 1) { $0.anim = .slide; $0.font = "SCHeavy"; $0.size = 116; $0.color = "15161A"; $0.stroke = "FFFFFF"; $0.strokeWidth = 0.35; $0.shadow = false },
            s("Stencil", 1) { $0.anim = .typewriter; $0.font = "SCPoster"; $0.size = 104 },
            s("News", 1) { $0.anim = .slide; $0.background = "C62828"; $0.shadow = false; $0.font = "SCSerif"; $0.size = 60 }
        ]
    }()
}

/// Corrections the user has made. A word fixed once is fixed in every later transcription.
enum Fixes {
    static let key = "captionFixes"
    static var all: [String: String] { get { UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:] } set { UserDefaults.standard.set(newValue, forKey: key) } }
    static func bare(_ s: String) -> String { s.trimmingCharacters(in: .punctuationCharacters) }
    static func learn(_ a: String, _ b: String) {
        let x = bare(a), y = bare(b); guard !x.isEmpty, !y.isEmpty, x != y, x.count < 60, y.count < 60 else { return }
        var d = all; for (k, v) in d where v == x { d[k] = y }; d[y] = nil; d[x] = y; if d.count > 500 { d.remove(at: d.startIndex) }; all = d
    }
    static func apply(_ s: String) -> String { let d = all; return d.isEmpty ? s : s.split(separator: " ", omittingEmptySubsequences: false).map { replace(String($0), d) }.joined(separator: " ") }
    static func replace(_ w: String, _ d: [String: String]) -> String { let b = bare(w); guard !b.isEmpty, let n = d[b], let r = w.range(of: b) else { return w }; return w.replacingCharacters(in: r, with: n) }
    /// The one word that changed between two versions of a line, if only one did.
    static func change(_ a: String, _ b: String) -> (String, String)? {
        let x = a.split(whereSeparator: \.isWhitespace).map(String.init), y = b.split(whereSeparator: \.isWhitespace).map(String.init)
        guard x.count == y.count else { return nil }
        let d = zip(x, y).filter { bare($0) != bare($1) }; return d.count == 1 ? (bare(d[0].0), bare(d[0].1)) : nil
    }
}

enum Speech {
    struct Piece { var text: String; var span: Listen.Span? }
    static func transcribe(_ wav: Data, language: Captions.Language, length: Double) async throws -> [Piece] {
        try await Consent.need(.speech)
        if let key = Secret.read(), !key.isEmpty { return pieces(try await gemini(wav, language, key), length: length) }
        return [Piece(text: try await server(wav, language))]
    }

    /// Reads the timed answer; anything that doesn't add up is used as plain text instead.
    static func pieces(_ s: String, length: Double) -> [Piece] {
        guard let a = s.firstIndex(of: "["), let b = s.lastIndex(of: "]"), a < b, let j = (try? JSONSerialization.jsonObject(with: Data(s[a...b].utf8))) as? [[String: Any]] else { return [Piece(text: s)] }
        var out: [Piece] = [], last = 0.0, good = true
        for x in j {
            guard let t = x["text"] as? String else { continue }
            if let f = (x["start"] as? NSNumber)?.doubleValue, let e = (x["end"] as? NSNumber)?.doubleValue, e > f, f >= last - 0.3, e <= length + 0.8 { out.append(Piece(text: t, span: .init(start: f, end: e))); last = e } else { good = false; out.append(Piece(text: t)) }
        }
        return good ? out : [Piece(text: out.map(\.text).joined(separator: " "))]
    }

    /// Swift Labs' own speech service, the one Swift Akuru uses. No key is stored in the app.
    private static func server(_ wav: Data, _ lang: Captions.Language) async throws -> String {
        let j = try await call("voice", for: .speech, ["audio": wav.base64EncodedString(), "mime": "audio/wav", "target": lang.rawValue, "targetName": lang.english])
        return (j["transcript"] as? String) ?? (j["translation"] as? String) ?? ""
    }

    /// Every request to Swift Labs' own AI address passes here, and none leaves without the person's yes.
    static func call(_ path: String, for purpose: Consent.Purpose, _ body: [String: Any]) async throws -> [String: Any] {
        try await Consent.need(purpose)
        let d = UserDefaults.standard
        let id = d.string(forKey: "installId") ?? { let v = UUID().uuidString; d.set(v, forKey: "installId"); return v }()
        var b = body; b["installId"] = id
        return try await post(await Services.shared.ai(path), [:], b)
    }

    private static func gemini(_ wav: Data, _ lang: Captions.Language, _ key: String) async throws -> String {
        let known = Set(Fixes.all.values).sorted().prefix(80), names = known.isEmpty ? "" : " These spellings are correct when you hear them: " + known.joined(separator: ", ") + "."
        let ask = "Transcribe this recording word for word. The speaker mostly uses \(lang.english); write \(lang.english) words in \(lang.english) script and keep English words that are said in English in Latin letters. Return a JSON array with one item for each phrase of at most eight words: {\"start\": seconds, \"end\": seconds, \"text\": \"the words with normal punctuation\"}, timed to a tenth of a second from the start of the recording. If nobody speaks, return [].\(names)"
        let j = try await post(URL(string: "https://generativelanguage.googleapis.com/v1beta/models/gemini-flash-latest:generateContent")!, ["x-goog-api-key": key],
                               ["contents": [["role": "user", "parts": [["inline_data": ["mime_type": "audio/wav", "data": wav.base64EncodedString()]], ["text": ask]]]], "generationConfig": ["temperature": 0, "responseMimeType": "application/json"]])
        let c = (j["candidates"] as? [[String: Any]])?.first?["content"] as? [String: Any]
        return ((c?["parts"] as? [[String: Any]]) ?? []).compactMap { $0["text"] as? String }.joined()
    }

    static func post(_ url: URL, _ headers: [String: String], _ body: [String: Any]) async throws -> [String: Any] {
        var r = URLRequest(url: url); r.httpMethod = "POST"; r.timeoutInterval = 90
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        headers.forEach { r.setValue($1, forHTTPHeaderField: $0) }
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data, resp: URLResponse
        do { (data, resp) = try await URLSession.shared.data(for: r) } catch let e as URLError { if e.code == .cancelled { throw CancellationError() }; throw Captions.Failure.offline }
        let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            if code == 429 || (j["error"] as? String) == "daily_limit" { throw Captions.Failure.limit }
            if !headers.isEmpty, [400, 401, 403].contains(code) { throw Captions.Failure.badKey }
            throw Captions.Failure.service("\(code)")
        }
        return j
    }
}

/// The user's own Gemini key, kept in the Keychain on this phone only.
enum Secret {
    private static let base: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.swiftlabslk.swiftcut.gemini"]
    static func read() -> String? {
        var q = base; q[kSecReturnData] = true
        var o: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &o) == errSecSuccess, let d = o as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func write(_ s: String) {
        SecItemDelete(base as CFDictionary)
        let v = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty else { return }
        var q = base; q[kSecValueData] = Data(v.utf8); q[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }
}
