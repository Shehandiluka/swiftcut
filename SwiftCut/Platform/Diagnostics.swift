import Foundation
import MetricKit

/// Crash and speed reports made by iOS itself, plus a few counters. They stay on the phone unless the person has allowed sending them.
/// No names, texts, files or identifiers are in them.
final class Diagnostics: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    static let shared = Diagnostics()
    private let lock = NSLock(), key = "counters"
    private static let dir: URL = { let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Reports", isDirectory: true); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); return d }()
    func start() { MXMetricManager.shared.add(self); Task.detached(priority: .background) { await self.send() } }
    func count(_ what: String) { lock.withLock { var c = UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]; c[what, default: 0] += 1; UserDefaults.standard.set(c, forKey: key) } }
    var counters: [String: Int] { UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:] }

    func didReceive(_ payloads: [MXMetricPayload]) { payloads.forEach { keep($0.jsonRepresentation(), "metric") } }
    func didReceive(_ payloads: [MXDiagnosticPayload]) { payloads.forEach { keep($0.jsonRepresentation(), "diagnostic") } }
    private func keep(_ d: Data, _ kind: String) {
        guard d.count < 1_000_000 else { return }
        try? d.write(to: Diagnostics.dir.appendingPathComponent("\(kind)-\(Int(Date().timeIntervalSince1970)).json"))
        for f in waiting.dropLast(20) { try? FileManager.default.removeItem(at: f) }       // never more than twenty
    }
    private var waiting: [URL] { ((try? FileManager.default.contentsOfDirectory(at: Diagnostics.dir, includingPropertiesForKeys: nil)) ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent } }
    /// Only with permission, and only to SwiftCut's own address.
    func send() async {
        guard Consent.allowed(.diagnostics), let u = Services.shared.base?.appendingPathComponent("v1/diagnostics"), !Services.shared.now.features.isEmpty else { return }
        for f in waiting {
            guard let d = try? Data(contentsOf: f), let j = try? JSONSerialization.jsonObject(with: d) else { try? FileManager.default.removeItem(at: f); continue }
            let kind = f.lastPathComponent.hasPrefix("metric") ? "metric" : "diagnostic", v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
            guard (try? await Speech.post(u, [:], ["kind": kind, "app": v, "report": j, "counters": counters])) != nil else { return }
            try? FileManager.default.removeItem(at: f)
        }
    }
    func erase() { for f in waiting { try? FileManager.default.removeItem(at: f) }; UserDefaults.standard.removeObject(forKey: key) }
}
