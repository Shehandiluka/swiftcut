import PhotosUI
import StoreKit
import SwiftUI

struct StudioView: View {
    @EnvironmentObject var r: Router
    @ObservedObject private var studio = Studio.shared
    @ObservedObject private var account = Account.shared
    private enum Mode: String, CaseIterable { case image_to_video, text_to_video; var name: String { self == .image_to_video ? L("ෆොටෝ → වීඩියෝ", "Photo to video") : L("Text → වීඩියෝ", "Text to video") } }
    @State private var mode = Mode.image_to_video
    @State private var model: StudioModel?
    @State private var item: PhotosPickerItem?
    @State private var picture: UIImage?
    @State private var prompt = ""
    @State private var seconds = 5
    @State private var aspect = "9:16"
    @State private var confirming = false
    @State private var key = UUID().uuidString
    @State private var working = false
    @State private var bringing: String?
    @State private var problem: String?
    private var models: [StudioModel] { studio.models.filter { $0.kinds.contains(mode.rawValue) } }
    private var ready: Bool { model != nil && (mode == .text_to_video ? prompt.count > 5 : picture != nil) }
    private static let moves: [(String, String)] = [("Slow push in", "slow cinematic push in, subtle natural movement"), ("Wind", "gentle wind moves hair and leaves, calm mood"), ("Orbit", "camera slowly orbits the subject"), ("Smile", "the person smiles softly and looks at the camera"), ("Product spin", "the product rotates slowly on a clean surface, soft studio light")]
    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: "AI video") { if let c = account.details?.credits { Button { r.cover = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { r.cover = .premium } } label: { Label("\(c.available)", systemImage: "sparkles").font(.system(size: 13, weight: .semibold).monospacedDigit()).padding(.horizontal, 10).frame(height: 32).background(Theme.raised, in: Capsule()) }.accessibilityLabel("Credits \(c.available)") } }
            if !studio.open || studio.models.isEmpty && !studio.open { off } else if !account.signedIn { VStack { Empty(icon: "person.crop.circle", text: L("AI වීඩියෝ වලට credits ඕන, ඒවා තියෙන්නේ account එකක. Profile වලින් sign in වෙන්න.", "AI video uses credits, which belong to an account. Sign in from Profile."), button: "Profile") { r.cover = nil; r.tab = .profile }; Spacer() } } else { form }
        }.background(Theme.base.ignoresSafeArea()).foregroundStyle(Theme.text).errorAlert($problem).overlay { if let b = bringing { Busy(text: b) } }
        .task { await studio.load(); pickModel() }.onChange(of: mode) { _, _ in pickModel() }
        .onChange(of: item) { _, i in guard let i else { return }; Task { if let d = try? await i.loadTransferable(type: Data.self), let u = UIImage(data: d) { picture = u; aspect = u.size.width > u.size.height * 1.2 ? "16:9" : "9:16" } else { problem = Store.ImportError.unreadable.localizedDescription } } }
        .confirmationDialog(L("Credits \(cost)ක් යනවා", "This uses \(cost) credits"), isPresented: $confirming, titleVisibility: .visible) { Button(L("හදන්න", "Make it")) { go() } } message: { Text(L("\(model?.name ?? "") එකෙන් තත්පර \(seconds)ක වීඩියෝ එකක්. හැදුවේ නැත්නම් credits ආපහු එනවා.", "\(seconds) seconds made by \(model?.name ?? ""). Credits come back if it doesn't work out.")) }
    }
    private var cost: Int { model?.cost(seconds) ?? 0 }
    private func pickModel() { if model == nil || !(model!.kinds.contains(mode.rawValue)) { model = models.first }; if let m = model, !m.seconds.contains(seconds) { seconds = m.seconds.first ?? 5 } }
    /// Said plainly, with what can be done meanwhile.
    private var off: some View {
        VStack(alignment: .leading, spacing: 0) {
            Empty(icon: "sparkles", text: L("AI වීඩියෝ තාම පටන් අරන් නැහැ. ඒ වෙනකම් මේවා ෆෝන් එකේම වැඩ කරනවා.", "AI video hasn't started yet. Meanwhile, these work on this phone."))
            VStack(spacing: 0) {
                row("Photo beat", L("ෆොටෝ සින්දුවේ beat එකට", "Photos on the beat of a song"), "music.quarternote.3") { r.cover = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { r.cover = .beats } }
                row("One-tap edit", L("Clips වලින් ඉවර වීඩියෝ එකක්", "A finished video from your clips"), "wand.and.stars") { r.cover = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { r.start(.auto) } }
                row("Ad maker", L("ෆොටෝ සහ මිලකින් දැන්වීමක්", "An ad from photos and a price"), "tag") { r.cover = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { r.cover = .ad } }
            }.padding(.horizontal, 14).card().padding(.horizontal, 18); Spacer()
        }
    }
    private func row(_ n: String, _ d: String, _ i: String, _ a: @escaping () -> Void) -> some View { Button(action: a) { Label2(icon: i, title: n, detail: d).frame(minHeight: 62) }.buttonStyle(Press()) }
    private var form: some View {
        ScrollView { VStack(alignment: .leading, spacing: 16) {
            Tabs(Mode.allCases, now: mode, name: \.name) { mode = $0 }.padding(.horizontal, -18)
            if mode == .image_to_video {
                PhotosPicker(selection: $item, matching: .images) { ZStack { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.raised); if let p = picture { Image(uiImage: p).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).padding(8) } else { VStack(spacing: 10) { Image(systemName: "photo.badge.plus").font(.system(size: 28)); Text(L("ෆොටෝ එකක් තෝරන්න", "Choose a photo")).font(.system(size: 15, weight: .medium)) }.foregroundStyle(Theme.quiet) } }.frame(height: 230) }.buttonStyle(.plain)
                Strip(StudioView.moves.map(\.0), now: StudioView.moves.first { $0.1 == prompt }?.0, name: { $0 }) { n in prompt = StudioView.moves.first { $0.0 == n }?.1 ?? prompt }.padding(.horizontal, -18)
            }
            TextField(mode == .image_to_video ? L("මොනවද වෙන්න ඕන? (සිංහලෙන් වුණත් හොඳයි)", "What should happen? Sinhala works too") : L("වීඩියෝ එකේ මොනවද තියෙන්න ඕන?", "What should the video show?"), text: $prompt, axis: .vertical).lineLimit(3...6).font(.system(size: 16)).padding(14).background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous)).onChange(of: prompt) { _, s in if s.count > 900 { prompt = String(s.prefix(900)) } }
            if models.count > 1 { Strip(models, now: model, name: \.name) { model = $0; pickModel() }.padding(.horizontal, -18) }
            if let m = model { HStack(spacing: 14) { Strip(m.seconds, now: seconds, name: { "\($0)s" }) { seconds = $0 }.padding(.leading, -18); Strip(m.aspects, now: aspect, name: { $0 }) { aspect = $0 } }.padding(.trailing, -18); Text(L("හදන්නේ: \(m.provider)", "Made by: \(m.provider)") + (m.note.map { ". " + $0 } ?? "")).font(.system(size: 12)).foregroundStyle(Theme.quiet) }
            Button { confirming = true } label: { if working { ProgressView().tint(.white) } else { Text(L("හදන්න · credits \(cost)", "Make it · \(cost) credits")) } }.buttonStyle(BigButton()).disabled(!ready || working).opacity(ready ? 1 : 0.4)
            if !studio.jobs.isEmpty { Text(L("ඔයාගේ වීඩියෝ", "Your videos")).font(.system(size: 17, weight: .semibold)).padding(.top, 8) }
            ForEach(studio.jobs) { j in JobRow(j: j, open: { use(j) }, cancel: { Task { do { try await studio.cancel(j) } catch { problem = error.localizedDescription } } }) }
        }.padding(18) }
    }
    private func go() {
        guard let m = model else { return }; working = true
        Task { defer { working = false }; do { _ = try await studio.start(kind: mode.rawValue, model: m, seconds: seconds, aspect: aspect, prompt: prompt, picture: mode == .image_to_video ? picture.flatMap(Studio.picture) : nil, key: key); key = UUID().uuidString } catch let e as API.Failure where e.code == "no_credits" { r.cover = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { r.cover = .premium } } catch { problem = error.localizedDescription } }
    }
    private func use(_ j: StudioJob) { bringing = L("වීඩියෝ එක ගන්නවා…", "Bringing in the video…"); Task { defer { bringing = nil }; do { r.launch(try await studio.bring(j)) } catch { problem = error.localizedDescription } } }
    private struct JobRow: View {
        let j: StudioJob, open: () -> Void, cancel: () -> Void
        private var text: String { switch j.status { case "queued": return L("පෝලිමේ", "Waiting"); case "running": return L("හදනවා", "Making it"); case "succeeded": return L("ලෑස්තියි", "Ready"); case "cancelled": return L("නැවැත්තුවා", "Cancelled"); case "expired": return L("කල් ඉකුත් වෙලා", "Expired"); default: return L("හැදුණේ නැහැ, credits ආපහු ආවා", "It didn't work. Credits returned") } }
        var body: some View { HStack(spacing: 12) {
            ZStack { if j.over { Image(systemName: j.status == "succeeded" ? "play.fill" : "xmark") } else { ProgressView(value: j.progress ?? 0).progressViewStyle(.circular).tint(.white) } }.frame(width: 44, height: 44).background(Theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 3) { Text(j.prompt?.isEmpty == false ? j.prompt! : "AI video").font(.system(size: 14, weight: .medium)).lineLimit(1); Text(text + " · \(j.credits)").font(.system(size: 12)).foregroundStyle(Theme.quiet) }; Spacer()
            if j.status == "succeeded" { Button(L("Editor එකේ අරින්න", "Open in editor"), action: open).font(.system(size: 13, weight: .semibold)).frame(minHeight: 44) } else if !j.over { Button(L("නවත්තන්න", "Cancel"), action: cancel).font(.system(size: 13)).foregroundStyle(Theme.quiet).frame(minHeight: 44) }
        }.padding(10).card() }
    }
}

struct PremiumView: View {
    @EnvironmentObject var r: Router
    @ObservedObject private var shop = Shop.shared
    @ObservedObject private var account = Account.shared
    @State private var buying: String?
    @State private var problem: String?
    private var plans: [Product] { shop.products.filter { Shop.plans.contains($0.id) } }
    private var packs: [Product] { shop.products.filter { Shop.packs.contains($0.id) } }
    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: "SwiftCut Premium") { EmptyView() }
            ScrollView { VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 13) {
                    point("sparkles", L("මාසෙකට AI credits", "AI credits every month")); point("rectangle.stack", L("Premium templates", "Premium templates")); point("icloud", L("Cloud ඉඩ වැඩියෙන්", "More cloud space"))
                    Text(L("Editing, export සහ 4K නොමිලේ, watermark නැතුව. ඒක වෙනස් වෙන්නේ නැහැ.", "Editing, exporting and 4K stay free and without a watermark.")).font(.system(size: 13)).foregroundStyle(Theme.quiet)
                }
                if shop.premium { Label(L("Premium වැඩ", "Premium is on") + (shop.until.map { " · " + $0.formatted(date: .abbreviated, time: .omitted) } ?? ""), systemImage: "checkmark.seal.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent); if let u = URL(string: "https://apps.apple.com/account/subscriptions") { Link(L("Subscription එක manage කරන්න", "Manage subscription"), destination: u).font(.system(size: 14)) } }
                if shop.products.isEmpty { if shop.loading { ProgressView().tint(.white).frame(maxWidth: .infinity) } else { Empty(icon: "bag", text: L("මිලට ගන්න දේවල් තාම App Store එකේ නැහැ.", "Nothing is on sale yet.")) } }
                if !shop.premium { ForEach(plans) { p in buy(p, p.subscription?.subscriptionPeriod.unit == .year ? L("අවුරුද්දකට", "a year") : L("මාසෙකට", "a month")) } }
                if !packs.isEmpty, Services.shared.has(.store) { Text("Credits").font(.system(size: 17, weight: .semibold)); ForEach(packs) { buy($0, "") } }
                Button(L("කලින් ගත්ත ඒවා ආපහු ගන්න", "Restore purchases")) { buying = "restore"; Task { defer { buying = nil }; do { try await shop.restore(); shop.note = shop.premium ? L("ආපහු ගත්තා", "Restored") : L("ආපහු ගන්න දෙයක් නැහැ", "Nothing to restore") } catch { problem = error.localizedDescription } } }.font(.system(size: 14, weight: .medium)).frame(minHeight: 44)
                Text(L("Subscription එක cancel කරනකම් ඉබේම renew වෙනවා. App Store Settings වලින් ඕන වෙලාවක නවත්තන්න පුළුවන්.", "A subscription renews by itself until cancelled. Cancel any time in App Store settings.")).font(.system(size: 12)).foregroundStyle(Theme.quiet)
                HStack(spacing: 18) { if let u = Services.page("terms") { Link("Terms", destination: u) }; if let u = Services.page("privacy") { Link("Privacy", destination: u) } }.font(.system(size: 13))
            }.padding(18) }
        }.background(Theme.base.ignoresSafeArea()).foregroundStyle(Theme.text).task { await shop.load() }.errorAlert($problem).alert(shop.note ?? "", isPresented: Binding(get: { shop.note != nil }, set: { if !$0 { shop.note = nil } })) { Button("OK") {} }
    }
    private func point(_ i: String, _ s: String) -> some View { Label { Text(s).font(.system(size: 16)) } icon: { Image(systemName: i).foregroundStyle(Theme.accent) } }
    private func buy(_ p: Product, _ per: String) -> some View { Button { buying = p.id; Task { defer { buying = nil }; do { try await shop.buy(p) } catch let e as API.Failure where e.code == "unauthorized" { problem = L("Credits ගන්න කලින් Profile එකෙන් sign in වෙන්න.", "Sign in from Profile before buying credits.") } catch { problem = error.localizedDescription } } } label: { HStack { VStack(alignment: .leading, spacing: 3) { Text(p.displayName).font(.system(size: 16, weight: .semibold)); if !p.description.isEmpty { Text(p.description).font(.system(size: 13)).foregroundStyle(Theme.quiet).multilineTextAlignment(.leading) } }; Spacer(); if buying == p.id { ProgressView().tint(.white) } else { Text(p.displayPrice + (per.isEmpty ? "" : " " + per)).font(.system(size: 15, weight: .semibold)) } }.padding(16).background(Theme.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous)) }.buttonStyle(Press()).disabled(buying != nil) }
}
