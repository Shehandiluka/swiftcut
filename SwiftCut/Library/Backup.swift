import Foundation

/// Copies projects to a folder the person picks: iCloud Drive, Google Drive or anything else in Files. SwiftCut can only see that one folder.
enum Backup {
    private static let key = "backupFolder", autoKey = "backupAuto", doneKey = "backupDone"
    static var auto: Bool { get { UserDefaults.standard.bool(forKey: autoKey) } set { UserDefaults.standard.set(newValue, forKey: autoKey) } }
    /// Why the last automatic backup didn't work, for the person to see when they look.
    static var trouble: String? { UserDefaults.standard.string(forKey: "backupTrouble") }
    static var last: Date? { UserDefaults.standard.object(forKey: doneKey) as? Date }
    enum Failure: LocalizedError { case gone
        var errorDescription: String? { L("Backup folder එක හම්බෙන්නේ නැහැ. ආයෙත් තෝරන්න.", "The backup folder can't be reached. Choose it again.") }
    }
    /// The projects this phone has backed up before. A folder from another phone is never touched.
    private static var known: Set<String> { get { Set(UserDefaults.standard.stringArray(forKey: "backupKnown") ?? []) } set { UserDefaults.standard.set(Array(newValue), forKey: "backupKnown") } }
    static func choose(_ u: URL) throws {
        let ok = u.startAccessingSecurityScopedResource(); defer { if ok { u.stopAccessingSecurityScopedResource() } }
        UserDefaults.standard.set(try u.bookmarkData(), forKey: key); auto = true
    }
    static func forget() { UserDefaults.standard.removeObject(forKey: key); auto = false }
    static var folder: URL? {
        guard let d = UserDefaults.standard.data(forKey: key) else { return nil }
        var old = false; guard let u = try? URL(resolvingBookmarkData: d, bookmarkDataIsStale: &old) else { return nil }
        if old, let n = try? u.bookmarkData() { UserDefaults.standard.set(n, forKey: key) }
        return u
    }
    private static func inside<T>(_ f: (URL) throws -> T) throws -> T {
        guard let u = folder else { throw Failure.gone }
        let ok = u.startAccessingSecurityScopedResource(); defer { if ok { u.stopAccessingSecurityScopedResource() } }
        guard FileManager.default.fileExists(atPath: u.path) else { throw Failure.gone }
        return try f(u.appendingPathComponent("SwiftCut Backup", isDirectory: true))
    }

    /// Copies what is new or changed. Media never changes once it is written, so a file of the same size is left alone; lists and templates are compared byte by byte. Projects deleted on the phone are moved aside in the backup, not erased.
    static func run(progress: (Double) -> Void = { _ in }) throws -> Int {
        try inside { root in
            let all = Store.all(); var n = 0
            for (i, p) in all.enumerated() {
                try Task.checkCancellation()
                try sync(Store.folder(p.id), root.appendingPathComponent(p.id.uuidString, isDirectory: true)); n += 1; progress(Double(i + 1) / Double(max(1, all.count)))
            }
            let t = Store.root.appendingPathComponent("Templates", isDirectory: true)
            if FileManager.default.fileExists(atPath: t.path) { try sync(t, root.appendingPathComponent("Templates", isDirectory: true)) }
            // What was deleted on this phone goes to a separate folder, so that restoring doesn't bring it back unasked.
            let fm = FileManager.default, have = Set(all.map { $0.id.uuidString }).union(Store.entries().map { $0.id.uuidString }), aside = root.appendingPathComponent("Deleted projects", isDirectory: true)
            for d in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] where UUID(uuidString: d.lastPathComponent) != nil && !have.contains(d.lastPathComponent) && known.contains(d.lastPathComponent) {
                try? fm.createDirectory(at: aside, withIntermediateDirectories: true); let to = aside.appendingPathComponent(d.lastPathComponent); try? fm.removeItem(at: to); try? fm.moveItem(at: d, to: to)
            }
            known = have; UserDefaults.standard.removeObject(forKey: "backupTrouble")
            UserDefaults.standard.set(Date(), forKey: doneKey); return n
        }
    }
    static func sync(_ from: URL, _ to: URL) throws {
        let fm = FileManager.default; try fm.createDirectory(at: to, withIntermediateDirectories: true)
        for f in try fm.contentsOfDirectory(at: from, includingPropertiesForKeys: [.fileSizeKey]) {
            let d = to.appendingPathComponent(f.lastPathComponent), a = try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize, b = try? d.resourceValues(forKeys: [.fileSizeKey]).fileSize
            let list = ["json", TemplateStore.ext, "path", "cube"].contains(f.pathExtension)
            if a != nil, a == b, !list || (try? Data(contentsOf: f)) == (try? Data(contentsOf: d)) { continue }
            try coordinated(write: d) { t in if fm.fileExists(atPath: t.path) { try fm.removeItem(at: t) }; try fm.copyItem(at: f, to: t) }
        }
    }
    private static func coordinated(write u: URL, _ f: (URL) throws -> Void) throws {
        var e: NSError?, inner: Error?
        NSFileCoordinator().coordinate(writingItemAt: u, options: .forReplacing, error: &e) { do { try f($0) } catch { inner = error } }
        let x: Error? = inner ?? e; if let x { throw x }
    }
    private static func coordinated(read u: URL, _ f: (URL) throws -> Void) throws {
        var e: NSError?, inner: Error?          // waits for a file that is still in the cloud
        NSFileCoordinator().coordinate(readingItemAt: u, options: [], error: &e) { do { try f($0) } catch { inner = error } }
        let x: Error? = inner ?? e; if let x { throw x }
    }
    /// Brings back every project that isn't on this phone. Nothing on the phone is replaced.
    static func restore(progress: (Double) -> Void = { _ in }) throws -> Int {
        try inside { root in
            let fm = FileManager.default, have = Set(Store.all().map { $0.id.uuidString }); var n = 0
            guard fm.fileExists(atPath: root.path) else { return 0 }
            let list = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil).filter { UUID(uuidString: $0.lastPathComponent) != nil && !have.contains($0.lastPathComponent) }
            for (i, d) in list.enumerated() {
                try Task.checkCancellation()
                let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true); defer { try? fm.removeItem(at: tmp) }
                try coordinated(read: d) { try fm.copyItem(at: $0, to: tmp) }
                // A folder that doesn't hold a readable project is left where it is.
                guard let j = try? Data(contentsOf: tmp.appendingPathComponent("project.json")), let p = try? ProjectFile.decode(j), p.id.uuidString == d.lastPathComponent else { continue }
                try fm.createDirectory(at: Store.projects, withIntermediateDirectories: true); try fm.moveItem(at: tmp, to: Store.folder(p.id)); n += 1; progress(Double(i + 1) / Double(list.count))
            }
            return n
        }
    }
    static func afterEditing() { guard auto, folder != nil else { return }; Task.detached(priority: .background) { do { _ = try run() } catch is CancellationError {} catch { UserDefaults.standard.set(error.localizedDescription, forKey: "backupTrouble") } } }
}
