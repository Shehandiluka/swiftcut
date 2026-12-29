import Foundation

/// Where SwiftCut's own services live and which of them are switched on. The app works in full without any of them.
///
/// The address comes from the build settings (SWIFTCUT_API in project.yml). The server then says what it can do at `/v1/config`,
/// so a feature whose keys or accounts aren't set up yet is shown as not available instead of failing half-way.
final class Services: @unchecked Sendable {
    static let shared = Services()
    enum Feature: String, Codable { case gallery, ai, voice, accounts, sync, studio, store }
    struct Config: Codable, Equatable {
        struct Auth: Codable, Equatable { var url: String; var key: String }      // Supabase address and its public key, which is meant to be public
        var features: [String] = []
        var auth: Auth?
        var minApp: String?
    }
    let base: URL?
    private let lock = NSLock(); private var config: Config
    private static let kept = "servicesConfig"
    private init() {
        let s = Bundle.main.object(forInfoDictionaryKey: "SwiftCutAPI") as? String ?? ""
        base = URL(string: s).flatMap { $0.scheme == "https" ? $0 : nil }
        config = UserDefaults.standard.data(forKey: Services.kept).flatMap { try? JSONDecoder().decode(Config.self, from: $0) } ?? Config()
    }
    var now: Config { lock.withLock { config } }
    func has(_ f: Feature) -> Bool { base != nil && now.features.contains(f.rawValue) }
    static func page(_ path: String) -> URL? { shared.base?.appendingPathComponent(path) }

    /// Asked once at launch. No answer leaves the last known state as it was.
    @discardableResult func refresh() async -> Bool {
        guard let u = base?.appendingPathComponent("v1/config") else { return false }
        var r = URLRequest(url: u); r.timeoutInterval = 12; r.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (d, a) = try? await URLSession.shared.data(for: r), (a as? HTTPURLResponse)?.statusCode == 200, d.count < 20_000, let c = try? JSONDecoder().decode(Config.self, from: d) else { return false }
        lock.withLock { config = c }; UserDefaults.standard.set(d, forKey: Services.kept); return true
    }
    func set(_ c: Config) { lock.withLock { config = c } }          // tests

    /// SwiftCut's own AI address once it is running; until then the Swift Labs service that SwiftCut 1.x used.
    func ai(_ path: String) async -> URL {
        if has(.ai), let b = base { return b.appendingPathComponent("v1/ai/" + path) }
        return URL(string: "https://swiftakuru-chat.shehandsandeep.workers.dev/v1/app/" + path)!
    }
}
