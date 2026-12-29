import AVFoundation
import Foundation

/// The things that need a server: translating, writing and speaking. Only text is sent, never pictures.
enum Cloud {
    enum Failure: LocalizedError {
        case needsKey, empty
        var errorDescription: String? {
            switch self {
            case .needsKey: return L("AI voice වලට Gemini key එකක් ඕන. Settings වලට දාන්න.", "AI voice needs a Gemini key. Add one in Settings.")
            case .empty: return L("පිළිතුරක් ආවේ නැහැ. ආයෙ උත්සාහ කරන්න.", "No answer came back. Try again.")
            }
        }
    }
    static func translate(_ s: String, to l: Captions.Language) async throws -> String {
        let j = try await Speech.call("translate", for: .text, ["text": s, "target": l.rawValue, "targetName": l.english])
        guard let t = (j["translation"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { throw Failure.empty }
        return t
    }
    static func ask(_ s: String) async throws -> String {
        let j = try await Speech.call("ai", for: .text, ["action": "ask", "text": String(s.prefix(2900))])
        guard let t = (j["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { throw Failure.empty }
        return t
    }

    // MARK: speaking
    struct Speaker: Identifiable, Hashable { let id: String, name: String, woman: Bool }
    static let speakers = [Speaker(id: "Kore", name: "නිලූ", woman: true), Speaker(id: "Puck", name: "කසුන්", woman: false), Speaker(id: "Sulafat", name: "සඳුනි", woman: true), Speaker(id: "Charon", name: "රුවන්", woman: false), Speaker(id: "Zephyr", name: "තාරා", woman: true), Speaker(id: "Fenrir", name: "දිනේෂ්", woman: false)]
    enum Tone: String, CaseIterable { case natural, excited, calm, news
        var name: String { rawValue.capitalized }
        var style: String {
            switch self {
            case .natural: return "natural, warm and conversational, clear Sri Lankan pronunciation"
            case .excited: return "energetic and excited, like a radio advertisement"
            case .calm: return "slow, soft and calm, like a storyteller"
            case .news: return "confident and clear, like a television newsreader"
            }
        }
    }
    static var canSpeak: Bool { !(Secret.read() ?? "").isEmpty || Library.shared.voice != nil || Services.shared.has(.voice) }

    /// Reads the words aloud and writes them to a sound file.
    static func speak(_ s: String, as who: String, _ tone: Tone) async throws -> URL {
        try await Consent.need(.voice)
        let data: Data
        if let key = Secret.read(), !key.isEmpty { data = try await gemini(s, who, tone, key) }
        else if let u = Library.shared.voice {
            let j = try await Speech.post(u, [:], ["text": s, "voice": who, "style": tone.style, "installId": UserDefaults.standard.string(forKey: "installId") ?? UUID().uuidString])
            guard let d = (j["audio"] as? String).flatMap({ Data(base64Encoded: $0) }) else { throw Failure.empty }
            data = d
        } else if Services.shared.has(.voice) {
            let j = try await Speech.call("speak", for: .voice, ["text": s, "voice": who, "style": tone.style])
            guard let d = (j["audio"] as? String).flatMap({ Data(base64Encoded: $0) }) else { throw Failure.empty }
            data = d
        } else { throw Failure.needsKey }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        try sound(data).write(to: u); return u
    }
    private static func gemini(_ s: String, _ who: String, _ tone: Tone, _ key: String) async throws -> Data {
        let part: [String: Any] = ["text": s, "speech_metadata": ["style": tone.style]]
        let speech: [String: Any] = ["voiceConfig": ["voice": who]]
        let body: [String: Any] = ["contents": [["role": "user", "parts": [part]]], "generationConfig": ["responseModalities": ["AUDIO"], "speechConfig": speech]]
        let j = try await Speech.post(URL(string: "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash-lite-tts:generateContent")!, ["x-goog-api-key": key], body)
        let c = (j["candidates"] as? [[String: Any]])?.first?["content"] as? [String: Any]
        for p in (c?["parts"] as? [[String: Any]]) ?? [] {
            let d = (p["inlineData"] ?? p["inline_data"]) as? [String: Any]
            if let b = (d?["data"] as? String).flatMap({ Data(base64Encoded: $0) }), b.count > 200 { return b }
        }
        throw Failure.empty
    }
    /// Bare samples get the header that players need; a finished file is left as it is.
    static func sound(_ d: Data, rate: Int = 24000) -> Data {
        if d.prefix(4) == Data("RIFF".utf8) { return d }
        var o = Data()
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { o.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { o.append(contentsOf: $0) } }
        o.append(contentsOf: "RIFF".utf8); u32(36 + d.count); o.append(contentsOf: "WAVEfmt ".utf8); u32(16); u16(1); u16(1); u32(rate); u32(rate * 2); u16(2); u16(16)
        o.append(contentsOf: "data".utf8); u32(d.count); o.append(d); return o
    }
}

/// Captions in another language.
enum Subtitles {
    struct Group: Equatable { var ids: [UUID]; var text: String; var start: Double; var end: Double }
    /// Languages order their words differently, so whole phrases are translated: up to about five seconds, broken at pauses and full stops.
    static func groups(_ caps: [TextItem]) -> [Group] {
        var out: [Group] = []
        for c in caps.sorted(by: { $0.start < $1.start }) {
            if let l = out.last, c.start - l.end < 0.5, c.end - l.start < 5.2, !".?!".contains(l.text.last ?? " ") {
                out[out.count - 1].ids.append(c.id); out[out.count - 1].text += " " + c.text; out[out.count - 1].end = c.end
            } else { out.append(Group(ids: [c.id], text: c.text, start: c.start, end: c.end)) }
        }
        return out
    }
    /// Cuts a translation into lines short enough to read and gives each its share of the time.
    static func lay(_ s: String, from a: Double, to b: Double, style: TextStyle, perLine: Int) -> [TextItem] {
        let words = Captions.align(s, to: [.init(start: 0, end: max(0.3, b - a))]); guard !words.isEmpty else { return [] }
        let n = max(1, Int((Double(words.count) / Double(perLine)).rounded(.up))), size = Int((Double(words.count) / Double(n)).rounded(.up))
        return stride(from: 0, to: words.count, by: size).map { i in
            let w = Array(words[i..<min(words.count, i + size)]), s0 = w[0].t, e = i + size < words.count ? words[i + size].t : b - a
            var t = TextItem(text: w.map(\.text).joined(separator: " "), start: a + s0, duration: max(0.2, e - s0), style: style)
            t.isCaption = true; t.words = w.map { Word(text: $0.text, t: $0.t - s0, d: $0.d) }; return t
        }
    }
    /// `both` keeps the captions and puts the translation under them; otherwise it takes their place.
    static func apply(_ p: Project, _ done: [(Group, String)], both: Bool) -> Project {
        var q = p; q.texts.removeAll { $0.under == true }
        guard let first = q.texts.first(where: \.isCaption) else { return q }
        var st = first.style, pose = first.pose
        if both {
            st.size *= 0.62; st.words = .none; st.anim = .none; pose.y += 0.062
            let lines = done.flatMap { lay($0.1, from: $0.0.start, to: $0.0.end, style: st, perLine: 7) }
            q.texts += lines.map { var t = $0; t.under = true; t.pose = pose; return t }
        } else {
            q.texts.removeAll(where: \.isCaption)
            q.texts += done.flatMap { lay($0.1, from: $0.0.start, to: $0.0.end, style: st, perLine: 4) }.map { var t = $0; t.pose = pose; return t }
        }
        return q
    }
}
