import Foundation

/// The public side of templates: codes, creators, browsing, publishing.
struct GalleryItem: Codable, Identifiable, Equatable {
    /// A template inside a list. One this app is too old for doesn't spoil the rest.
    struct Peek: Codable, Equatable { var value: Template?
        init(from d: Decoder) throws { value = (try? Template(from: d)).flatMap { t in Template.supported.isSuperset(of: t.requires ?? []) ? (try? TemplateStore.check(t)) : nil } }
        func encode(to e: Encoder) throws { try value?.encode(to: e) }
    }
    var template: Peek?
    /// Ready to use, with its code and maker on it; nil when it needs a newer app.
    var ready: Template? { guard var t = template?.value else { return nil }; t.code = code; t.creator = handle; t.version = version ?? t.version; t.premium = premium; return t }
    var code: String, name: String, handle: String, creator: String, clips: Int, length: Double
    var uses: Int?, rating: Double?, ratings: Int?, favourites: Int?, categories: [String]?, premium: Bool?, version: Int?, status: String?, about: String?, at: Date?
    var id: String { code }
}
struct CreatorPage: Codable, Equatable { var handle: String, name: String, about: String?, templates: [GalleryItem], uses: Int? }

@MainActor final class Gallery: ObservableObject {
    static let shared = Gallery()
    static let categories = ["sinhala", "romantic", "birthday", "wedding", "travel", "family", "cinematic", "social", "reels", "tiktok", "shorts", "slideshow", "ai"]
    static func title(_ c: String) -> String {
        switch c { case "sinhala": return L("සිංහල", "Sinhala"); case "romantic": return L("ආදරය", "Romantic"); case "birthday": return L("උපන්දින", "Birthday"); case "wedding": return L("මගුල්", "Wedding"); case "travel": return L("ට්‍රිප්", "Travel"); case "family": return L("පවුල", "Family"); case "cinematic": return "Cinematic"; case "social": return "Social"; case "reels": return "Reels"; case "tiktok": return "TikTok"; case "shorts": return "Shorts"; case "slideshow": return L("ෆොටෝ", "Slideshow"); case "ai": return "AI"; default: return c.capitalized }
    }
    @Published private(set) var me: CreatorPage?
    @Published private(set) var shelves: [String: [GalleryItem]] = [:]
    private var blocked: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "blockedCreators") ?? [])
    var open: Bool { Services.shared.has(.gallery) }
    var isCreator: Bool { Vault.read(.creator) != nil || me != nil }

    private struct Page: Decodable { var templates: [GalleryItem]; var next: String? }
    func browse(sort: String, category: String? = nil, find: String? = nil, after: String? = nil) async throws -> (items: [GalleryItem], next: String?) {
        var q = ["sort": sort]; if let category { q["category"] = category }; if let find, !find.isEmpty { q["q"] = String(find.prefix(60)) }; if let after { q["after"] = after }
        let p = try await API.get(Page.self, "templates", q); return (p.templates.filter { !blocked.contains($0.handle) }, p.next)
    }
    func fillShelves() async {
        guard open else { return }
        for s in ["featured", "trending", "new"] { if let l = try? await browse(sort: s).items { shelves[s] = l } }
        if let l = try? await browse(sort: "trending", category: "sinhala").items { shelves["sinhala"] = l }
    }
    struct Opened { var item: GalleryItem; var template: Template }
    /// Opens a template by its code. What arrives is checked exactly like a file from a stranger, because it is one.
    func open(_ code: String) async throws -> Opened {
        let c = code.filter(\.isNumber); guard (5...6).contains(c.count) else { throw API.Failure(code: "not_found", status: 404) }
        let d = try await API.send(API.request("GET", "templates/" + c))
        guard let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let body = j["template"] else { throw API.Failure(code: "bad_answer", status: 200) }
        var t = try TemplateStore.read(JSONSerialization.data(withJSONObject: body)); let i = try API.decoder.decode(GalleryItem.self, from: d)
        guard !blocked.contains(i.handle) else { throw API.Failure(code: "not_found", status: 404) }
        t.code = i.code; t.creator = i.handle; t.version = i.version ?? t.version; return Opened(item: i, template: t)
    }
    func creator(_ handle: String) async throws -> CreatorPage { try await API.get(CreatorPage.self, "creators/" + handle) }

    // MARK: publishing
    private struct Joined: Decodable { var token: String?; var handle: String; var name: String }
    func join(handle: String, name: String) async throws {
        var r = try await API.request("POST", "creators", body: JSONSerialization.data(withJSONObject: ["handle": handle, "name": name, "agreed": true] as [String: Any]))
        if let t = try? await Account.shared.token() { r.setValue("Bearer " + t, forHTTPHeaderField: "Authorization") }
        let j = try API.decoder.decode(Joined.self, from: await API.send(r)); if let t = j.token { Vault.write(.creator, t) }; await load()
    }
    /// A profile made before signing in moves to the account, so it survives a lost phone.
    private func link() async {
        guard Account.shared.signedIn, let t = Vault.read(.creator) else { return }
        do { _ = try await API.call(API.Ok.self, "POST", "me/link", ["token": t], as: .account); Vault.write(.creator, nil) } catch let e as API.Failure { if e.status == 404 { Vault.write(.creator, nil) } } catch {}
    }
    func load() async { if open { await link() }; guard open, Vault.read(.creator) != nil || Account.shared.signedIn else { me = nil; return }; do { me = try await API.get(CreatorPage.self, "me", as: .creator) } catch let e as API.Failure { if e.status == 401 || e.status == 404 { me = nil } } catch {} }
    private struct Made: Decodable { var code: String; var version: Int?; var status: String? }
    /// Nothing recorded leaves the phone: `shareable` has already taken any embedded sound out, and the server refuses music that may not be published.
    func publish(_ t: Template, about: String, categories: [String], list: Bool, over code: String? = nil) async throws -> String {
        let s = t.shareable, body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s))
        let m = try await API.call(Made.self, code == nil ? "POST" : "PUT", code.map { "templates/" + $0 } ?? "templates", ["template": body, "about": about, "categories": categories, "list": list], as: .creator); await load(); return m.code
    }
    func remove(_ code: String) async throws { _ = try await API.call(API.Ok.self, "DELETE", "templates/" + code, as: .creator); await load() }
    func leave() async throws { _ = try await API.call(API.Ok.self, "DELETE", "me", as: .creator); Vault.write(.creator, nil); me = nil }
    func edit(name: String, about: String) async throws { _ = try await API.call(API.Ok.self, "PATCH", "me", ["name": name, "about": about], as: .creator); await load() }

    // MARK: what viewers do
    func used(_ code: String) async { _ = try? await API.call(API.Ok.self, "POST", "templates/\(code)/use", as: .none) }
    func favourite(_ code: String, _ on: Bool) async throws { guard isCreator || Account.shared.signedIn else { return }; _ = try await API.call(API.Ok.self, on ? "PUT" : "DELETE", "templates/\(code)/favourite", as: .creator) }
    func rate(_ code: String, _ stars: Int) async throws { _ = try await API.call(API.Ok.self, "PUT", "templates/\(code)/rating", ["stars": stars], as: .creator) }
    func report(_ code: String, _ why: String) async throws { _ = try await API.call(API.Ok.self, "POST", "templates/\(code)/report", ["reason": why], as: .none) }
    func block(_ handle: String) { blocked.insert(handle); UserDefaults.standard.set(Array(blocked), forKey: "blockedCreators"); for (k, v) in shelves { shelves[k] = v.filter { $0.handle != handle } } }
    var blockedCreators: [String] { blocked.sorted() }
    func unblock(_ handle: String) { blocked.remove(handle); UserDefaults.standard.set(Array(blocked), forKey: "blockedCreators"); objectWillChange.send() }
}
