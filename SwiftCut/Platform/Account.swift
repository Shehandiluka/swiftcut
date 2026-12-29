import Foundation

/// Signing in. The password goes straight to the sign-in service over HTTPS and is never kept; the tokens that come back live in the Keychain.
/// Nothing in the editor needs an account.
@MainActor final class Account: ObservableObject {
    static let shared = Account()
    struct Plan: Codable, Equatable { var premium: Bool; var product: String?; var status: String; var until: Date?; var renews: Bool? }
    struct Credits: Codable, Equatable { var available: Int; var reserved: Int }
    struct Details: Codable, Equatable { var id: String; var email: String?; var handle: String?; var name: String?; var plan: Plan; var credits: Credits; var dailyLimit: Int; var spentToday: Int; var cloudBytes: Int64; var cloudLimit: Int64 }
    struct Entry: Codable, Identifiable, Equatable { var id: String; var kind: String; var amount: Int; var at: Date; var job: String? }
    @Published private(set) var email: String? = Vault.read(.email)
    @Published private(set) var details: Details?
    var signedIn: Bool { email != nil }
    var userID: String? { Vault.read(.user) }
    private var expires = Date.distantPast, renewing: Task<String, Error>?

    private struct Session: Decodable { struct User: Decodable { var id: String; var email: String? }; var access_token: String?; var refresh_token: String?; var expires_in: Double?; var user: User?; var id: String? }
    private func auth(_ path: String, _ query: [String: String] = [:], _ body: [String: Any], token: String? = nil, method: String = "POST") async throws -> Data {
        guard let a = Services.shared.now.auth, let b = URL(string: a.url), b.scheme == "https", var c = URLComponents(url: b.appendingPathComponent("auth/v1/" + path), resolvingAgainstBaseURL: false) else { throw API.Failure(code: "unavailable", status: 0) }
        if !query.isEmpty { c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var r = URLRequest(url: c.url!); r.httpMethod = method; r.timeoutInterval = 30; r.setValue(a.key, forHTTPHeaderField: "apikey"); r.setValue("application/json", forHTTPHeaderField: "Content-Type"); if let token { r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        let d: Data, resp: URLResponse
        do { (d, resp) = try await URLSession.shared.data(for: r) } catch { throw API.Failure(code: "offline", status: 0) }
        let s = (resp as? HTTPURLResponse)?.statusCode ?? 0; if (200..<300).contains(s) { return d }
        let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], why = (j?["error_code"] as? String) ?? (j?["error"] as? String) ?? ""
        let map = ["invalid_credentials": "invalid_login", "invalid_grant": "invalid_login", "email_not_confirmed": "email_unconfirmed", "weak_password": "weak_password", "user_already_exists": "email_used", "email_exists": "email_used", "over_request_rate_limit": "slow_down", "over_email_send_rate_limit": "slow_down"]
        throw API.Failure(code: map[why] ?? (s == 429 ? "slow_down" : "auth_\(s)"), status: s)
    }
    private func keep(_ s: Session) -> Bool {
        guard let a = s.access_token, let r = s.refresh_token else { return false }
        Vault.write(.access, a); Vault.write(.refresh, r); expires = Date().addingTimeInterval((s.expires_in ?? 3600) - 90)
        if let u = s.user { Vault.write(.user, u.id); Vault.write(.email, u.email); email = u.email ?? email ?? "" }
        return true
    }
    /// Returns false when the address must first be confirmed by email.
    func signUp(_ mail: String, _ password: String) async throws -> Bool {
        guard password.count >= 8 else { throw API.Failure(code: "weak_password", status: 0) }
        let s = try JSONDecoder().decode(Session.self, from: await auth("signup", [:], ["email": mail, "password": password])); let ok = keep(s); if ok { await refresh() }; return ok
    }
    func signIn(_ mail: String, _ password: String) async throws {
        let s = try JSONDecoder().decode(Session.self, from: await auth("token", ["grant_type": "password"], ["email": mail, "password": password]))
        guard keep(s) else { throw API.Failure(code: "invalid_login", status: 0) }; await refresh()
    }
    /// The answer is the same whether or not there is such an account, so nobody can use this to look for people.
    func recover(_ mail: String) async throws { do { _ = try await auth("recover", [:], ["email": mail]) } catch let e as API.Failure where e.status >= 400 && e.status < 429 {} }
    func signOut() async {
        if let t = Vault.read(.access) { _ = try? await auth("logout", [:], [:], token: t) }; forget()
    }
    private func forget() { for i in [Vault.Item.access, .refresh, .email, .user] { Vault.write(i, nil) }; email = nil; details = nil; expires = .distantPast }
    /// Everything on the server under this account: profile, templates, cloud projects, generated videos. Projects on the phone stay.
    func delete() async throws { _ = try await API.call(API.Ok.self, "DELETE", "account", ["confirm": "delete"], as: .account); Vault.write(.creator, nil); forget() }

    func token() async throws -> String {
        guard let r = Vault.read(.refresh) else { throw API.Failure(code: "unauthorized", status: 401) }
        if expires > Date(), let a = Vault.read(.access) { return a }
        // Two screens asking at once share one renewal: a refresh token works only once.
        if let t = renewing { return try await t.value }
        let t = Task { () throws -> String in
            do {
                let s = try JSONDecoder().decode(Session.self, from: await auth("token", ["grant_type": "refresh_token"], ["refresh_token": r])); guard keep(s), let a = s.access_token else { throw API.Failure(code: "unauthorized", status: 401) }; return a
            } catch let e as API.Failure { if e.status == 400 || e.status == 401 || e.status == 403 { forget(); throw API.Failure(code: "unauthorized", status: 401) }; throw e }
        }
        renewing = t; defer { renewing = nil }; return try await t.value
    }
    func refresh() async { guard signedIn else { return }; if let d = try? await API.get(Details.self, "account", as: .account) { details = d } }
    func entries() async throws -> [Entry] { struct L: Decodable { var entries: [Entry] }; return try await API.get(L.self, "account/credits", as: .account).entries }
    func setLimit(_ n: Int) async throws { _ = try await API.call(API.Ok.self, "PATCH", "account", ["dailyLimit": n], as: .account); await refresh() }
}
