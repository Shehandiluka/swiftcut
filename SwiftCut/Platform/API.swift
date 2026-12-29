import Foundation

/// Talks to SwiftCut's own server. One place for addresses, sign-in, limits and errors.
enum API {
    struct Failure: LocalizedError, Equatable { let code: String, status: Int
        var errorDescription: String? {
            switch code {
            case "offline": return L("Internet නැහැ. Connection එක බලන්න.", "You're offline. Check your connection.")
            case "unavailable": return L("මේ service එක තාම පටන් අරන් නැහැ.", "This service hasn't started yet.")
            case "unauthorized": return L("ආයෙ sign in වෙන්න.", "Please sign in again.")
            case "slow_down": return L("ඉල්ලීම් වැඩියි. ටිකකින් උත්සාහ කරන්න.", "Too many requests. Try again in a while.")
            case "handle_taken": return L("ඒ නම දැනටමත් අරගෙන. වෙන එකක් දාන්න.", "That name is taken. Choose another.")
            case "bad_handle": return L("අකුරු 3-20ක්: a-z, 0-9, _ සහ . විතරයි.", "Use 3 to 20 characters: a-z, 0-9, _ and .")
            case "not_allowed": return L("මේකේ දාන්න බැරි වචනයක්, link එකක් හෝ phone number එකක් තියෙනවා.", "This holds a word, link or phone number that can't be published.")
            case "music_rights": return L("මේ template එකේ music එක publish කරන්න අවසර නැහැ. SwiftCut library එකෙන් එකක් දාන්න.", "This template's music may not be published. Use a track from the SwiftCut library.")
            case "not_found": return L("ඒක හම්බුණේ නැහැ. අයින් කරලා වෙන්න පුළුවන්.", "That wasn't found. It may have been removed.")
            case "too_many": return L("උපරිම ගාණට ඇවිත්. පරණ එකක් මකන්න.", "You've reached the limit. Delete an old one first.")
            case "no_credits": return L("Credits මදි.", "Not enough credits.")
            case "spending_limit": return L("අද සීමාව ඉවරයි. හෙට උත්සාහ කරන්න.", "Today's limit is used up. Try again tomorrow.")
            case "unsafe": return L("මේ විස්තරයෙන් වීඩියෝ හදන්න බැහැ. වෙන විදියකට ලියන්න.", "A video can't be made from this description. Please change it.")
            case "too_large": return L("File එක ලොකු වැඩියි.", "The file is too large.")
            case "already_running": return L("හදන්න පටන් අරන් නිසා නවත්තන්න බැහැ.", "It has already started, so it can't be stopped.")
            case "price_changed": return L("ගාණ වෙනස් වෙලා. ආයෙ බලලා පටන් ගන්න.", "The price has changed. Look again before you start.")
            case "other_account": return L("මේ purchase එක වෙන SwiftCut account එකකට අයිති.", "This purchase belongs to another SwiftCut account.")
            case "bad_receipt": return L("Apple එකේ receipt එක තහවුරු කරගන්න බැරි වුණා.", "Apple's receipt couldn't be confirmed.")
            case "quota": return L("Cloud ඉඩ ඉවරයි.", "Your cloud space is full.")
            case "invalid_login": return L("Email එක හෝ password එක වැරදියි.", "The email or password is wrong.")
            case "email_unconfirmed": return L("Email එකට ආපු link එක ඔබලා confirm කරන්න.", "Open the link in the email we sent to confirm your address.")
            case "weak_password": return L("Password එක අකුරු 8කට වැඩිය ඕන.", "Use a password of at least 8 characters.")
            case "email_used": return L("ඒ email එකෙන් account එකක් තියෙනවා. Sign in වෙන්න.", "There is already an account with that email. Sign in instead.")
            default: return L("Service එක දැන් වැඩ නැහැ (\(code)). ටිකකින් උත්සාහ කරන්න.", "The service isn't working right now (\(code)). Try again in a while.")
            }
        }
    }
    enum Who { case none, creator, account }
    static func url(_ path: String, _ query: [String: String] = [:]) throws -> URL {
        guard let b = Services.shared.base, var c = URLComponents(url: b.appendingPathComponent("v1/" + path), resolvingAgainstBaseURL: false) else { throw Failure(code: "unavailable", status: 0) }
        if !query.isEmpty { c.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        guard let u = c.url else { throw Failure(code: "unavailable", status: 0) }; return u
    }
    static func request(_ method: String, _ path: String, _ query: [String: String] = [:], as who: Who = .none, body: Data? = nil, type: String = "application/json", headers: [String: String] = [:]) async throws -> URLRequest {
        var r = URLRequest(url: try url(path, query)); r.httpMethod = method; r.timeoutInterval = 60; r.httpBody = body
        if body != nil { r.setValue(type, forHTTPHeaderField: "Content-Type") }
        r.setValue(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, forHTTPHeaderField: "X-SwiftCut-Version")
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        switch who {
        case .none: break
        case .account: r.setValue("Bearer " + (try await Account.shared.token()), forHTTPHeaderField: "Authorization")
        case .creator:
            if let t = try? await Account.shared.token() { r.setValue("Bearer " + t, forHTTPHeaderField: "Authorization") } else if let t = Vault.read(.creator) { r.setValue("Bearer " + t, forHTTPHeaderField: "Authorization") } else { throw Failure(code: "unauthorized", status: 401) }
        }
        return r
    }
    static func send(_ r: URLRequest) async throws -> Data {
        let d: Data, a: URLResponse
        do { (d, a) = try await URLSession.shared.data(for: r) } catch let e as URLError { if e.code == .cancelled { throw CancellationError() }; throw Failure(code: "offline", status: 0) }
        try check(d, a); return d
    }
    static func check(_ d: Data, _ a: URLResponse) throws {
        let s = (a as? HTTPURLResponse)?.statusCode ?? 0; guard !(200..<300).contains(s) else { return }
        let code = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["error"] as? String
        throw Failure(code: code.flatMap { $0.count < 40 ? $0 : nil } ?? (s == 429 ? "slow_down" : s == 401 ? "unauthorized" : "\(s)"), status: s)
    }
    static var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
    static func get<T: Decodable>(_ t: T.Type, _ path: String, _ query: [String: String] = [:], as who: Who = .none) async throws -> T { try read(t, await send(request("GET", path, query, as: who))) }
    static func call<T: Decodable>(_ t: T.Type, _ method: String, _ path: String, _ body: [String: Any] = [:], as who: Who, headers: [String: String] = [:]) async throws -> T {
        try read(t, await send(request(method, path, as: who, body: method == "GET" || (method == "DELETE" && body.isEmpty) ? nil : try JSONSerialization.data(withJSONObject: body), headers: headers)))
    }
    private static func read<T: Decodable>(_ t: T.Type, _ d: Data) throws -> T { do { return try decoder.decode(t, from: d) } catch { throw Failure(code: "bad_answer", status: 200) } }
    struct Ok: Decodable { var ok: Bool? }
}

import Security
/// Secrets in the Keychain: on this phone only, and only while it is unlocked.
enum Vault {
    enum Item: String { case creator, refresh, access, email, user }
    private static func base(_ i: Item) -> [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.swiftlabslk.swiftcut.account", kSecAttrAccount: i.rawValue] }
    static func read(_ i: Item) -> String? {
        var q = base(i); q[kSecReturnData] = true; var o: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &o) == errSecSuccess, let d = o as? Data else { return nil }; return String(data: d, encoding: .utf8)
    }
    static func write(_ i: Item, _ s: String?) {
        SecItemDelete(base(i) as CFDictionary); guard let s, !s.isEmpty else { return }
        var q = base(i); q[kSecValueData] = Data(s.utf8); q[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly; SecItemAdd(q as CFDictionary, nil)
    }
}
