import Foundation
import StoreKit

/// Premium and credits, bought through Apple. What someone owns is decided by Apple's signed receipts and SwiftCut's server, never by a switch on the phone.
@MainActor final class Shop: ObservableObject {
    static let shared = Shop()
    static let plans = ["com.swiftlabslk.swiftcut.premium.monthly", "com.swiftlabslk.swiftcut.premium.yearly"], packs = ["com.swiftlabslk.swiftcut.credits.100", "com.swiftlabslk.swiftcut.credits.500"]
    @Published private(set) var products: [Product] = []
    @Published private(set) var premium = false
    @Published private(set) var until: Date?
    @Published private(set) var loading = false
    @Published var note: String?
    private var listening: Task<Void, Never>?
    func start() {
        guard listening == nil else { return }
        listening = Task { for await r in Transaction.updates { await take(r) } }
        Task { await check(); for await r in Transaction.unfinished { await take(r) } }
    }
    func load() async { guard products.isEmpty, !loading else { return }; loading = true; defer { loading = false }; products = ((try? await Product.products(for: Shop.plans + Shop.packs)) ?? []).sorted { $0.price < $1.price } }
    /// Apple's own record of what is active on this Apple account, checked by its signature. It works offline.
    func check() async {
        var on = false, end: Date?
        for await r in Transaction.currentEntitlements { if case .verified(let t) = r, Shop.plans.contains(t.productID), t.revocationDate == nil { on = true; end = max(end ?? .distantPast, t.expirationDate ?? .distantFuture) } }
        premium = on; until = end
    }
    func buy(_ p: Product) async throws {
        var o: Set<Product.PurchaseOption> = []
        // Credits belong to an account, because they live on the server. Premium can be bought without one.
        if Shop.packs.contains(p.id) { guard Account.shared.signedIn, Services.shared.has(.store) else { throw API.Failure(code: "unauthorized", status: 401) } }
        if let u = Account.shared.userID.flatMap(UUID.init(uuidString:)) { o.insert(.appAccountToken(u)) }
        switch try await p.purchase(options: o) {
        case .success(let r): await take(r)
        case .pending: note = L("අනුමැතිය එනකම් ඉන්නවා.", "Waiting for approval.")
        case .userCancelled: break
        @unknown default: break
        }
    }
    func restore() async throws { try await AppStore.sync(); await check(); for await r in Transaction.currentEntitlements { await take(r) } }
    /// Finished only after the server has written it down, so a purchase made without a connection isn't lost.
    private func take(_ r: VerificationResult<Transaction>) async {
        guard case .verified(let t) = r else { return }
        let credits = Shop.packs.contains(t.productID)
        if Account.shared.signedIn, Services.shared.has(.store) {
            do { _ = try await API.call(API.Ok.self, "POST", "store/transactions", ["jws": r.jwsRepresentation], as: .account); await t.finish(); await Account.shared.refresh() } catch { if !credits { await t.finish() } }
        } else if !credits { await t.finish() }
        await check()
    }
}
