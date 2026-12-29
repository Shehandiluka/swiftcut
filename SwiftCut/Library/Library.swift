import Foundation

/// Music and templates that are added without an app update. Everything comes from one fixed address and is checked before use.
@MainActor final class LibraryStore: ObservableObject {
    @Published fileprivate(set) var templates: [Template] = []
    /// Which shelf each online template stands on.
    var group: [UUID: String] { Dictionary(templates.compactMap { t in Library.shared.shelf(t.id).map { (t.id, $0) } }, uniquingKeysWith: { a, _ in a }) }
    @Published fileprivate(set) var loading = false
    @Published fileprivate(set) var failed = false
    func load(force: Bool = false) async {
        guard force || templates.isEmpty, !loading else { return }
        loading = true; failed = false; defer { loading = false }
        do { templates = try await Library.shared.refresh() } catch { failed = true; if templates.isEmpty { templates = Library.shared.kept() } }
    }
}

final class Library: @unchecked Sendable {
    static let shared = Library()
    static let base = URL(string: "https://raw.githubusercontent.com/Shehandiluka/swiftcut/main/library/")!
    struct Index: Codable {
        struct Song: Codable { var id: String, si: String, en: String, bpm: Double, mood: String; var genre: String?, artist: String?, vocals: Bool?, seconds: Double?, sha256: String?, license: License?, added: String? }
        struct Entry: Codable { var id: String, uuid: UUID, group: String; var version: Int?, sha256: String?, premium: Bool? }
        var music: [Song] = [], templates: [Entry] = [], voice: String?, link: String?
    }
    private let lock = NSLock(); private var index = Index()
    static var dir: URL { let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Library", isDirectory: true); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); return d }
    private init() { if let d = try? Data(contentsOf: Library.dir.appendingPathComponent("index.json")), let i = try? Library.read(d) { index = i } }
    private func now() -> Index { lock.lock(); defer { lock.unlock() }; return index }

    static func read(_ d: Data) throws -> Index {
        var i = try JSONDecoder().decode(Index.self, from: d)
        func ok(_ s: String) -> Bool { !s.isEmpty && s.count < 40 && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") } }
        i.music = Array(i.music.filter { ok($0.id) && (40...220).contains($0.bpm) }.prefix(300)); i.templates = Array(i.templates.filter { ok($0.id) }.prefix(300)); return i
    }
    var music: [Loop] { now().music.map { Loop(id: $0.id, si: $0.si, en: $0.en, bpm: $0.bpm) } }
    var moods: [(String, [Loop])] {
        var o: [(String, [Loop])] = []
        for s in now().music { let l = Loop(id: s.id, si: s.si, en: s.en, bpm: s.bpm); if let i = o.firstIndex(where: { $0.0 == s.mood }) { o[i].1.append(l) } else { o.append((s.mood, [l])) } }
        return o
    }
    var groups: Set<String> { Set(now().templates.map(\.group)) }
    func shelf(_ id: UUID) -> String? { now().templates.first { $0.uuid == id }?.group }
    /// Where AI voices come from for people without a key of their own; empty until that service exists.
    var voice: URL? {
        guard let s = now().voice, let u = URL(string: s), u.scheme == "https", let h = u.host else { return nil }
        return h == "swiftlabslk.com" || h.hasSuffix(".swiftlabslk.com") ? u : nil
    }
    var link: String {
        if let s = now().link, s.hasPrefix("https://") { return s }
        return "https://shehandiluka.github.io/swiftcut/t/"
    }

    private func fetch(_ path: String, limit: Int) async throws -> Data {
        var r = URLRequest(url: Library.base.appendingPathComponent(path)); r.timeoutInterval = 30
        let (d, a): (Data, URLResponse)
        do { (d, a) = try await URLSession.shared.data(for: r) } catch let e as URLError { if e.code == .cancelled { throw CancellationError() }; throw Captions.Failure.offline }
        guard (a as? HTTPURLResponse)?.statusCode == 200, d.count < limit else { throw Captions.Failure.service("library") }
        return d
    }
    /// Fetches a file whose fingerprint is written in the index, and refuses anything else.
    private func fetch(_ path: String, limit: Int, sha256: String?) async throws -> Data {
        let d = try await fetch(path, limit: limit)
        if let s = sha256, Fingerprint.data(d) != s { throw Captions.Failure.service("library-hash") }
        return d
    }
    func song(_ id: String) -> Index.Song? { now().music.first { $0.id == id } }
    var songs: [Index.Song] { now().music }
    func refresh() async throws -> [Template] {
        let d = try await fetch("index.json", limit: 1_000_000), i = try Library.read(d)
        lock.withLock { index = i }; try? d.write(to: Library.dir.appendingPathComponent("index.json"))
        for e in i.templates {
            let f = Library.dir.appendingPathComponent(e.id + ".swiftcut")
            // A template that was corrected has a new fingerprint, and is fetched again. The old copy stays until the new one has arrived whole.
            let have = try? Data(contentsOf: f)
            if have == nil || e.sha256.map({ $0 != Fingerprint.data(have!) }) == true, let t = try? await fetch("templates/\(e.id).swiftcut", limit: 400_000, sha256: e.sha256) { try? t.write(to: f, options: .atomic) }
        }
        return kept()
    }
    func kept() -> [Template] { now().templates.compactMap { try? TemplateStore.read(Library.dir.appendingPathComponent($0.id + ".swiftcut")) } }
    static func clearMusic() { for f in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] where f.pathExtension == "m4a" { try? FileManager.default.removeItem(at: f) } }
    static func saved(_ id: String) -> URL? { let u = dir.appendingPathComponent(Store.safeName(id + ".m4a")); return FileManager.default.fileExists(atPath: u.path) ? u : nil }
    /// A track's file, fetched the first time it is wanted.
    func track(_ id: String) async throws -> URL {
        if let u = Music.url(id) { return u }
        guard let s = song(id), s.license?.allows(.post) != false else { throw Captions.Failure.service("library") }
        let d = try await fetch("music/\(id).m4a", limit: 12_000_000, sha256: s.sha256), u = Library.dir.appendingPathComponent(id + ".m4a"); try d.write(to: u); return u
    }
}

/// A template inside a link. The whole template travels in the part of the address after #, which browsers never send to any server.
enum TemplateLink {
    static let limit = 7000
    enum Failure: LocalizedError { case long, broken
        var errorDescription: String? { self == .long ? L("මේ template එක link එකකට ලොකු වැඩියි. File එකක් විදියට share කරන්න.", "This template is too big for a link. Share it as a file instead.") : L("මේ template link එක කියවන්න බැහැ.", "This template link can't be read.") }
    }
    /// A soundtrack of its own can't fit in a link; music from the app or the library is named instead.
    static func make(_ t: Template) throws -> URL {
        let x = t.schema == nil ? { var o = t; o.sound = nil; for i in o.texts.indices { o.texts[i].words = [] }; return o }() : t.shareable
        let d = try (JSONEncoder().encode(x) as NSData).compressed(using: .zlib) as Data, s = d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        guard s.count < limit, let u = URL(string: Library.shared.link + "#" + s) else { throw Failure.long }
        return u
    }
    /// Takes swiftcut://t#… and https://…#… alike.
    static func read(_ u: URL) throws -> Template {
        guard var s = u.fragment, s.count < limit * 2 else { throw Failure.broken }
        s = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/"); while s.count % 4 != 0 { s += "=" }
        guard let d = Data(base64Encoded: s), let j = try? (d as NSData).decompressed(using: .zlib) as Data, j.count < 2_000_000, j.first == UInt8(ascii: "{") else { throw Failure.broken }
        do { return try TemplateStore.read(j) } catch let e as TemplateStore.Failure { throw e } catch { throw Failure.broken }
    }
}
