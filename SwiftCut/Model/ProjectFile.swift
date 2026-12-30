import Foundation

/// How a project is kept on disk: `project.json` holds a header and the project; `project.prev.json` is the last good one before it.
///
/// Format 2 wraps the project so that any app can tell which version it is before reading it. Format 1 (SwiftCut 1.x) was the bare project;
/// it is still read, and the original file is kept as `project.v1.json` when it is first written again.
enum ProjectFile {
    static let format = "swiftcut.project", version = 2
    static let main = "project.json", previous = "project.prev.json", first = "project.v1.json"

    struct Header: Codable { var format: String; var version: Int; var minReader: Int; var writer: String; var savedAt: Date }
    private struct Whole: Codable { var format: String; var version: Int; var minReader: Int; var writer: String; var savedAt: Date; var project: Project }

    enum Failure: LocalizedError, Equatable {
        case newer, damaged(String), full, write(String)
        var errorDescription: String? {
            switch self {
            case .newer: return L("මේ project එක හදලා තියෙන්නේ SwiftCut අලුත් version එකකින්. App එක update කරන්න.", "This project was made with a newer SwiftCut. Update the app to open it.")
            case .damaged: return L("මේ project එකේ file එක කියවන්න බැහැ.", "This project's file can't be read.")
            case .full: return L("ෆෝන් එකේ ඉඩ මදි. ටිකක් ඉඩ හදලා ආයෙ උත්සාහ කරන්න.", "This iPhone is out of space. Free some and try again.")
            case .write(let why): return L("Project එක save වුණේ නැහැ. ", "The project wasn't saved. ") + why
            }
        }
    }
    enum State { case ready(Project), newer, damaged(recoverable: Bool) }
    struct Entry: Identifiable {
        let id: UUID; var state: State; var changed: Date
        var project: Project? { if case .ready(let p) = state { return p }; return nil }
    }

    static var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]; return e }
    static var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }

    static func encode(_ p: Project) throws -> Data {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        return try encoder.encode(Whole(format: format, version: version, minReader: 2, writer: "ios/" + v, savedAt: Date(), project: p))
    }
    /// Reads either format. What comes back is always complete and within sane limits.
    static func decode(_ d: Data) throws -> Project {
        guard let top = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { throw Failure.damaged("json") }
        var p: Project
        if top["format"] as? String == format {
            guard (top["minReader"] as? Int ?? .max) <= version else { throw Failure.newer }
            do { p = try decoder.decode(Whole.self, from: d).project } catch { throw Failure.damaged("\(error)") }
        } else {
            do { p = Migration.from1(try JSONDecoder().decode(Project.self, from: d)) } catch { throw Failure.damaged("\(error)") }
        }
        guard sane(p) else { throw Failure.damaged("values") }
        return p
    }
    /// Files can come from a backup or another phone, so impossible numbers are refused before the engine meets them.
    static func sane(_ p: Project) -> Bool {
        func ok(_ v: Double, _ lo: Double = -1e6, _ hi: Double = 1e6) -> Bool { v.isFinite && v >= lo && v <= hi }
        func pose(_ q: Pose) -> Bool { ok(q.x) && ok(q.y) && ok(q.scale, 0, 1000) && ok(q.rotation) && ok(q.opacity, -1, 2) }
        func clip(_ c: Clip) -> Bool { ok(c.start, 0) && ok(c.sourceStart, 0) && ok(c.sourceDuration, 0) && ok(c.speed, 0.01, 1000) && ok(c.volume, 0, 100) && pose(c.pose) && c.curve.allSatisfy { ok($0, 0.001, 1000) } && c.keys.allSatisfy { ok($0.t) && pose($0.pose) } && ok(c.media.width, 0) && ok(c.media.height, 0) && ok(c.media.duration, 0) && c.move?.isSane != false }
        return p.clips.count < 5000 && p.overlays.count < 5000 && p.texts.count < 20000 && p.audios.count < 5000 && (p.clips + p.overlays).allSatisfy(clip)
            && p.texts.allSatisfy { ok($0.start, 0) && ok($0.duration, 0) && ok($0.style.size, 0, 10000) && pose($0.pose) } && p.audios.allSatisfy { ok($0.start, 0) && ok($0.sourceStart, 0) && ok($0.duration, 0) && ok($0.volume, 0, 100) } && p.effects.allSatisfy { ok($0.start, 0) && ok($0.duration, 0) }
    }

    // MARK: disk
    private static let lock = NSLock()
    /// Writes, reads back what was written, and only then lets go of the previous good file.
    static func write(_ p: Project, in dir: URL) throws {
        let fm = FileManager.default, file = dir.appendingPathComponent(main)
        lock.lock(); defer { lock.unlock() }
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let d = try encode(p), fresh = dir.appendingPathComponent("project.new.json")
            try d.write(to: fresh); defer { try? fm.removeItem(at: fresh) }
            guard try Data(contentsOf: fresh) == d else { throw Failure.write("verify") }
            if let old = try? Data(contentsOf: file) {
                let one = dir.appendingPathComponent(first)
                if !isWrapped(old), !fm.fileExists(atPath: one.path), (try? decode(old)) != nil { try old.write(to: one, options: .atomic) }
                // A damaged file never replaces the good copy.
                if (try? decode(old)) != nil { try old.write(to: dir.appendingPathComponent(previous), options: .atomic) }
            }
            if fm.fileExists(atPath: file.path) { _ = try fm.replaceItemAt(file, withItemAt: fresh) } else { try fm.moveItem(at: fresh, to: file) }
        } catch let e as Failure { throw e } catch {
            let n = error as NSError
            if n.domain == NSCocoaErrorDomain && n.code == NSFileWriteOutOfSpaceError || n.domain == NSPOSIXErrorDomain && n.code == 28 { throw Failure.full }
            if let u = n.userInfo[NSUnderlyingErrorKey] as? NSError, u.domain == NSPOSIXErrorDomain, u.code == 28 { throw Failure.full }
            throw Failure.write(error.localizedDescription)
        }
    }
    private static func isWrapped(_ d: Data) -> Bool { ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["format"] as? String == format }

    static func entry(_ dir: URL) -> Entry? {
        guard let id = UUID(uuidString: dir.lastPathComponent) else { return nil }
        let file = dir.appendingPathComponent(main), date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        guard let d = try? Data(contentsOf: file) else { return recoverable(dir) ? Entry(id: id, state: .damaged(recoverable: true), changed: date) : nil }
        do { return Entry(id: id, state: .ready(try decode(d)), changed: date) } catch Failure.newer { return Entry(id: id, state: .newer, changed: date) } catch { return Entry(id: id, state: .damaged(recoverable: recoverable(dir)), changed: date) }
    }
    private static func good(_ dir: URL) -> Project? {
        for n in [previous, first] { if let d = try? Data(contentsOf: dir.appendingPathComponent(n)), let p = try? decode(d) { return p } }
        return nil
    }
    static func recoverable(_ dir: URL) -> Bool { good(dir) != nil }
    /// Goes back to the last good copy. The damaged file is kept beside it for whoever wants to look at it.
    static func recover(_ id: UUID) throws -> Project {
        let dir = Store.folder(id), fm = FileManager.default
        guard let p = good(dir) else { throw Failure.damaged("no copy") }
        let bad = dir.appendingPathComponent(main)
        if fm.fileExists(atPath: bad.path) { let keep = dir.appendingPathComponent("project.damaged.json"); try? fm.removeItem(at: keep); try fm.moveItem(at: bad, to: keep) }
        try write(p, in: dir); return p
    }
    /// Media that the project points at but that isn't there any more.
    static func missing(_ p: Project) -> [String] {
        let all = (p.clips + p.overlays).map(\.media.file) + p.audios.map(\.file)
        return Array(Set(all.filter { !FileManager.default.fileExists(atPath: Store.url(p.id, $0).path) })).sorted()
    }
    /// Every file a project uses. Anything else in its folder is left over from edits that were undone.
    static func used(_ p: Project) -> Set<String> {
        var s: Set<String> = [main, previous, first, "project.damaged.json", Vlog.file]
        for c in p.clips + p.overlays { s.insert(c.media.file); if let f = c.sound?.file { s.insert(f) }; if let f = c.stab?.file { s.insert(f) }; if let f = c.pro.grade.lut { s.insert(f) } }
        for a in p.audios { s.insert(a.file); if let f = a.sound?.file { s.insert(f) }; s.insert(a.file + ".beats.json") }
        return s
    }
    /// Removes left-over media. Only called when a project opens, because undo may still need it while it is open; both good copies are looked at.
    @discardableResult static func tidy(_ p: Project) -> Int64 {
        let dir = Store.folder(p.id), fm = FileManager.default
        var keep = used(p); for n in [previous, first] { if let d = try? Data(contentsOf: dir.appendingPathComponent(n)) { guard let q = try? decode(d) else { return 0 }; keep.formUnion(used(q)) } }
        var freed: Int64 = 0
        for f in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? [] where !keep.contains(f.lastPathComponent) {
            let v = try? f.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            guard let when = v?.contentModificationDate, Date().timeIntervalSince(when) > 3600 else { continue }      // something may still be writing it
            if (try? fm.removeItem(at: f)) != nil { freed += Int64(v?.fileSize ?? 0) }
        }
        return freed
    }
}

enum Migration {
    /// Format 1 told voices by their name and library music by its title. The title alone could be anyone's file, so the file itself is compared.
    static func from1(_ p: Project) -> Project {
        var q = p
        for i in q.audios.indices where q.audios[i].role == nil {
            let a = q.audios[i]
            if a.name == Voice.name { q.audios[i].role = .voice; q.audios[i].origin = .recorded; continue }
            q.audios[i].role = .music; q.audios[i].origin = .imported
            for l in Music.all + Library.shared.music where l.en == a.name {
                if let u = Music.url(l.id), Space.size(of: u) == Space.size(of: Store.url(p.id, a.file)) { q.audios[i].library = l.id; q.audios[i].origin = Music.origin(l.id) }
            }
        }
        return q
    }
}

/// Room on the phone.
enum Space {
    static func size(of u: URL) -> Int64 {
        let fm = FileManager.default; var dir: ObjCBool = false
        guard fm.fileExists(atPath: u.path, isDirectory: &dir) else { return 0 }
        if !dir.boolValue { return Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        var n: Int64 = 0
        for f in (try? fm.contentsOfDirectory(at: u, includingPropertiesForKeys: [.fileSizeKey])) ?? [] { n += Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        return n
    }
    static var free: Int64 { (try? Store.root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? .max }
    /// Throws before a big write when it would leave less than 200 MB.
    static func need(_ bytes: Int64) throws { let f = free; if f > 0, f < bytes + 200_000_000 { throw ProjectFile.Failure.full } }
}
