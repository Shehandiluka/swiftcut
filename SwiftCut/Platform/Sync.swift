import Foundation

/// Cloud copies of projects. The phone's copy always comes first: editing never waits for this, and nothing here replaces unsent work.
///
/// A project is a list of files, each named by its fingerprint. Only files the server doesn't have are sent. Every save on the server has a number;
/// if the server has moved on since this phone last looked, both versions are kept as two projects and the person decides.
@MainActor final class Sync: ObservableObject {
    static let shared = Sync()
    enum State: Equatable { case off, waiting, working(Double), synced(Date), conflict, failed(String) }
    struct Mark: Codable, Equatable { var revision: Int; var sha256: String; var at: Date }
    struct Remote: Codable, Identifiable, Equatable { var id: String; var name: String; var revision: Int; var bytes: Int64; var updated: Date; var deleted: Bool? }
    struct File: Codable, Equatable { var name: String; var sha256: String; var bytes: Int64 }
    struct Manifest: Codable, Equatable { var format: String; var version: Int; var files: [File] }
    private struct Book: Codable { var marks: [String: Mark] = [:]; var on: [String] = []; var gone: [String] = [] }
    @Published private(set) var states: [UUID: State] = [:]
    @Published private(set) var remote: [Remote] = []
    private var book: Book, work: Task<Void, Never>?, again = false
    private static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("sync.json")
    init() { book = (try? Data(contentsOf: Sync.file)).flatMap { try? JSONDecoder().decode(Book.self, from: $0) } ?? Book(); for s in book.on { if let i = UUID(uuidString: s) { states[i] = book.marks[s].map { .synced($0.at) } ?? .waiting } } }
    private func keep() { try? FileManager.default.createDirectory(at: Sync.file.deletingLastPathComponent(), withIntermediateDirectories: true); if let d = try? JSONEncoder().encode(book) { try? d.write(to: Sync.file, options: .atomic) } }
    var available: Bool { Services.shared.has(.sync) && Account.shared.signedIn }
    func isOn(_ id: UUID) -> Bool { book.on.contains(id.uuidString) }
    func state(_ id: UUID) -> State { states[id] ?? .off }

    func turnOn(_ id: UUID) async throws { try await Consent.need(.cloud); if !isOn(id) { book.on.append(id.uuidString) }; book.gone.removeAll { $0 == id.uuidString }; keep(); states[id] = .waiting; run() }
    /// Stops syncing and removes the server's copy.
    func turnOff(_ id: UUID) { book.on.removeAll { $0 == id.uuidString }; book.marks[id.uuidString] = nil; book.gone.append(id.uuidString); keep(); states[id] = .off; run() }
    /// Called when a project closes. Sending waits for a quiet moment, and for a connection.
    func touch(_ id: UUID) { guard isOn(id) else { return }; states[id] = .waiting; run() }
    func run() {
        guard available else { return }; if work != nil { again = true; return }
        work = Task { repeat { again = false; await pass() } while again && !Task.isCancelled; work = nil }
    }
    private func pass() async {
        for g in book.gone { do { _ = try await API.call(API.Ok.self, "DELETE", "projects/" + g, as: .account); book.gone.removeAll { $0 == g }; keep() } catch let e as API.Failure where e.status == 404 { book.gone.removeAll { $0 == g }; keep() } catch {} }
        for s in book.on { guard let id = UUID(uuidString: s) else { continue }; if states[id] == .conflict { continue }; do { try await push(id) } catch is CancellationError { return } catch { states[id] = .failed(error.localizedDescription) } }
        await list()
    }
    func list() async { struct P: Decodable { var projects: [Remote] }; if available, let p = try? await API.get(P.self, "projects", as: .account).projects { remote = p } }

    nonisolated private static func manifest(_ p: Project) throws -> Manifest {
        let dir = Store.folder(p.id), names = ProjectFile.used(p).subtracting([ProjectFile.previous, ProjectFile.first, "project.damaged.json"]).filter { !$0.hasSuffix(".beats.json") }
        return Manifest(format: ProjectFile.format, version: ProjectFile.version, files: try names.sorted().compactMap { n in let u = dir.appendingPathComponent(n); guard FileManager.default.fileExists(atPath: u.path) else { return nil }; return File(name: n, sha256: try Fingerprint.file(u), bytes: Space.size(of: u)) })
    }
    private struct Need: Decodable { var missing: [String] }; private struct Saved: Decodable { var revision: Int; var updated: Date }
    private func push(_ id: UUID) async throws {
        guard let p = Store.all().first(where: { $0.id == id }) else { return }
        let m = try await Task.detached(priority: .utility) { try Sync.manifest(p) }.value, main = m.files.first { $0.name == ProjectFile.main }?.sha256 ?? "", mark = book.marks[id.uuidString]
        if mark?.sha256 == main { states[id] = .synced(mark!.at); return }
        states[id] = .working(0)
        let list = try JSONSerialization.jsonObject(with: JSONEncoder().encode(m)), miss = try await API.call(Need.self, "POST", "assets/missing", ["files": m.files.map { ["sha256": $0.sha256, "bytes": $0.bytes] as [String: Any] }], as: .account).missing
        for (n, h) in miss.enumerated() {
            guard let f = m.files.first(where: { $0.sha256 == h }) else { continue }
            let u = Store.folder(id).appendingPathComponent(f.name)
            if f.bytes > 60_000_000 { try await pieces(u, h, f.bytes) } else {
                let r = try await API.request("PUT", "assets/" + h, as: .account, headers: ["Content-Type": "application/octet-stream", "X-Bytes": "\(f.bytes)"])
                let (d, a) = try await URLSession.shared.upload(for: r, fromFile: u); try API.check(d, a)
            }
            states[id] = .working(Double(n + 1) / Double(miss.count + 1))
        }
        do {
            let s = try await API.call(Saved.self, "PUT", "projects/" + id.uuidString, ["name": p.name, "base": mark?.revision ?? 0, "manifest": list], as: .account)
            book.marks[id.uuidString] = Mark(revision: s.revision, sha256: main, at: s.updated); keep(); states[id] = .synced(s.updated)
        } catch let e as API.Failure where e.status == 409 { states[id] = .conflict }
    }
    private struct Begun: Decodable { var ready: Bool?; var upload: String?; var part: Int? }; private struct Piece: Decodable { var n: Int; var etag: String }
    /// Long videos go in pieces of about 32 MB, one after the other, so memory stays low.
    private func pieces(_ u: URL, _ h: String, _ bytes: Int64) async throws {
        let b = try await API.call(Begun.self, "POST", "assets/\(h)/parts", ["bytes": bytes], as: .account); if b.ready == true { return }
        guard let up = b.upload, let size = b.part, size > 1_000_000 else { throw API.Failure(code: "bad_answer", status: 200) }
        let f = try FileHandle(forReadingFrom: u); defer { try? f.close() }; var done: [[String: Any]] = [], n = 1
        while let d = try f.read(upToCount: size), !d.isEmpty {
            let r = try await API.request("PUT", "assets/\(h)/parts/\(n)", ["upload": up], as: .account, body: d, type: "application/octet-stream"), p = try JSONDecoder().decode(Piece.self, from: await API.send(r))
            done.append(["n": p.n, "etag": p.etag]); n += 1
        }
        var r = try await API.request("POST", "assets/\(h)/complete", ["upload": up], as: .account, body: JSONSerialization.data(withJSONObject: ["bytes": bytes, "parts": done] as [String: Any])); r.timeoutInterval = 120; _ = try await API.send(r)
    }
    private struct Full: Decodable { var id: String; var name: String; var revision: Int; var updated: Date; var manifest: Manifest }
    /// Brings a project down. `beside` gives it a new identity, so what is on the phone stays as it is.
    @discardableResult func pull(_ id: String, revision: Int? = nil, beside: Bool = false, progress: (Double) -> Void = { _ in }) async throws -> Project {
        let f = try await API.get(Full.self, "projects/" + id, revision.map { ["revision": "\($0)"] } ?? [:], as: .account), fm = FileManager.default
        guard let real = UUID(uuidString: f.id), f.manifest.files.count < 3000 else { throw API.Failure(code: "bad_answer", status: 200) }
        try Space.need(f.manifest.files.reduce(0) { $0 + $1.bytes })
        let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true); try fm.createDirectory(at: tmp, withIntermediateDirectories: true); defer { try? fm.removeItem(at: tmp) }
        for (n, x) in f.manifest.files.enumerated() {
            let (u, a) = try await URLSession.shared.download(for: API.request("GET", "assets/" + x.sha256, as: .account)); guard (a as? HTTPURLResponse)?.statusCode == 200 else { throw API.Failure(code: "not_found", status: 404) }
            guard try Fingerprint.file(u) == x.sha256 else { throw API.Failure(code: "bad_file", status: 200) }
            try fm.moveItem(at: u, to: tmp.appendingPathComponent(Store.safeName(x.name))); progress(Double(n + 1) / Double(f.manifest.files.count))
        }
        var p = try ProjectFile.decode(Data(contentsOf: tmp.appendingPathComponent(ProjectFile.main))); guard p.id == real else { throw API.Failure(code: "bad_answer", status: 200) }
        if beside { p.id = UUID(); p.name += " (cloud)" }
        let to = Store.folder(p.id); guard !fm.fileExists(atPath: to.path) else { throw API.Failure(code: "exists", status: 0) }
        try fm.createDirectory(at: Store.projects, withIntermediateDirectories: true); try fm.moveItem(at: tmp, to: to); try Store.save(p)
        if !beside { let sha = try Fingerprint.file(to.appendingPathComponent(ProjectFile.main)); book.marks[id] = Mark(revision: f.revision, sha256: sha, at: f.updated); if !book.on.contains(id) { book.on.append(id) }; keep(); states[p.id] = .synced(f.updated) }
        return p
    }
    struct Version: Decodable, Identifiable, Equatable { var revision: Int; var at: Date; var id: Int { revision } }
    /// The saves the server still has, newest first.
    func history(_ id: UUID) async throws -> [Version] { struct H: Decodable { var revisions: [Version] }; return try await API.get(H.self, "projects/" + id.uuidString, as: .account).revisions }
    enum Choice { case phone, both }
    /// Two versions exist. `both` brings the server's down beside this one; either way this phone's then becomes the newest on the server, where the other stays in the history.
    func settle(_ id: UUID, _ c: Choice) async throws {
        await list(); guard let r = remote.first(where: { $0.id.uppercased() == id.uuidString }) else { states[id] = .waiting; run(); return }
        if c == .both { try await pull(r.id, beside: true) }
        book.marks[id.uuidString] = Mark(revision: r.revision, sha256: "", at: Date()); keep(); states[id] = .waiting; run()
    }
    func forget() { work?.cancel(); work = nil; book = Book(); states = [:]; remote = []; keep() }
}
