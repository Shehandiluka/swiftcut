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
        let file = try await Exporter.sound(p, voiceOnly: voiceOnly)
        defer { try? FileManager.default.removeItem(at: file) }
        let x = try await Listen.samples(file)
        let chunks = group(Listen.speech(x))
        guard !chunks.isEmpty else { throw Failure.noSpeech }
        var words: [Word] = []
        for (i, c) in chunks.enumerated() {
            progress(Double(i) / Double(chunks.count))
            let a = max(0, Int(c.first!.start * Listen.rate)), b = min(x.count, Int(c.last!.end * Listen.rate))
            guard b > a else { continue }
            let text = try await Speech.transcribe(Listen.wav(x[a..<b]), language: language)
            words += align(text, to: c)
        }
        guard !words.isEmpty else { throw Failure.noSpeech }
        return lines(words, style: style, perLine: perLine)
    }

    /// Packs speech into pieces of up to 24 seconds, cutting only in pauses (or, in an endless monologue, every 24 seconds).
    static func group(_ spans: [Listen.Span], limit: Double = 24) -> [[Listen.Span]] {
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
            s("Marker", 0) { $0.words = .box; $0.spoken = "3D7BFF"; $0.shadow = false; $0.strokeWidth = 0.12 },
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

enum Speech {
    static func transcribe(_ wav: Data, language: Captions.Language) async throws -> String {
        if let key = Secret.read(), !key.isEmpty { return try await gemini(wav, language, key) }
        return try await server(wav, language)
    }

    /// Swift Labs' own speech service, the one Swift Akuru uses. No key is stored in the app.
    private static func server(_ wav: Data, _ lang: Captions.Language) async throws -> String {
        let d = UserDefaults.standard
        let id = d.string(forKey: "installId") ?? { let v = UUID().uuidString; d.set(v, forKey: "installId"); return v }()
        let j = try await post(URL(string: "https://swiftakuru-chat.shehandsandeep.workers.dev/v1/app/voice")!, [:],
                               ["audio": wav.base64EncodedString(), "mime": "audio/wav", "target": lang.rawValue, "targetName": lang.english, "installId": id])
        return (j["transcript"] as? String) ?? (j["translation"] as? String) ?? ""
    }

    private static func gemini(_ wav: Data, _ lang: Captions.Language, _ key: String) async throws -> String {
        let ask = "Transcribe this recording word for word. The speaker mostly uses \(lang.english); write \(lang.english) words in \(lang.english) script and keep English words that are said in English in Latin letters. Return only the spoken words with normal punctuation, no timestamps, no notes. If nobody speaks, return nothing."
        let j = try await post(URL(string: "https://generativelanguage.googleapis.com/v1beta/models/gemini-flash-latest:generateContent")!, ["x-goog-api-key": key],
                               ["contents": [["role": "user", "parts": [["inline_data": ["mime_type": "audio/wav", "data": wav.base64EncodedString()]], ["text": ask]]]], "generationConfig": ["temperature": 0]])
        let c = (j["candidates"] as? [[String: Any]])?.first?["content"] as? [String: Any]
        return ((c?["parts"] as? [[String: Any]]) ?? []).compactMap { $0["text"] as? String }.joined()
    }

    private static func post(_ url: URL, _ headers: [String: String], _ body: [String: Any]) async throws -> [String: Any] {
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
