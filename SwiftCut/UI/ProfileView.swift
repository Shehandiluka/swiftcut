import SwiftUI

struct ProfileView: View {
    @EnvironmentObject var r: Router
    @ObservedObject private var account = Account.shared
    @ObservedObject private var gallery = Gallery.shared
    @ObservedObject private var shop = Shop.shared
    @ObservedObject private var hearts = Favourites.shared
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if account.signedIn { NavigationLink { AccountView() } label: { Label2(icon: "person.crop.circle.fill", title: account.email ?? "", detail: account.details.map { "Credits \($0.credits.available)" } ?? L("Account එක", "Your account")) } }
                    else if Services.shared.has(.accounts) { NavigationLink { SignInView() } label: { Label2(icon: "person.crop.circle", title: L("Sign in වෙන්න", "Sign in"), detail: L("Cloud projects සහ AI වීඩියෝ වලට. Edit කරන්න ඕන නැහැ.", "For cloud projects and AI video. Editing doesn't need it.")) }.accessibilityIdentifier("signIn") }
                    else { Label2(icon: "iphone", title: L("හැමදේම මේ ෆෝන් එකේ", "Everything is on this phone"), detail: L("Accounts තාම පටන් අරන් නැහැ. Edit කරන්න ඒවා ඕන නැහැ.", "Accounts haven't started yet, and editing doesn't need one.")) }
                    Button { r.cover = .premium } label: { Label2(icon: "crown", title: shop.premium ? "Premium" : "SwiftCut Premium", detail: shop.premium ? (shop.until.map { L("දක්වා ", "Until ") + $0.formatted(date: .abbreviated, time: .omitted) } ?? "") : L("AI credits සහ premium templates", "AI credits and premium templates")) }
                }
                if gallery.open { Section("Creator") { NavigationLink { MyCreatorView() } label: { Label2(icon: "at", title: gallery.me.map { "@" + $0.handle } ?? L("Creator profile එකක් හදන්න", "Make a creator profile"), detail: gallery.me.map { L("Templates \($0.templates.count)", "\($0.templates.count) templates") } ?? L("ඔයාගේ templates publish කරන්න", "Publish templates of your own")) } } }
                Section(L("මගේ දේවල්", "My things")) {
                    Button { r.find = ""; r.tab = .templates } label: { LabeledContent(L("කැමති templates", "Favourite templates"), value: "\(hearts.all(.template).count)") }.foregroundStyle(Theme.text)
                    LabeledContent(L("කැමති music", "Favourite music"), value: "\(hearts.all(.music).count)")
                }
                Section {
                    NavigationLink { PrivacyView() } label: { Label("Privacy", systemImage: "hand.raised") }.accessibilityIdentifier("privacy")
                    NavigationLink { BackupView() } label: { Label("Backup", systemImage: "externaldrive") }
                    NavigationLink { SettingsView() } label: { Label("Settings", systemImage: "gearshape") }.accessibilityIdentifier("settings")
                    NavigationLink { StorageView() } label: { Label(L("ෆෝන් එකේ ඉඩ", "Storage"), systemImage: "internaldrive") }
                }
                Section { if let u = Services.page("support") { Link(L("උදව්", "Help"), destination: u) }; LabeledContent("SwiftCut", value: "\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""))") } footer: { Text(L("Swift Labs. අකුරු: SIL Open Font License.", "Swift Labs. Fonts: SIL Open Font License.")) }
            }.scrollContentBackground(.hidden).background(Theme.base).navigationTitle("Profile")
        }.tint(Theme.accent).foregroundStyle(Theme.text).task { await account.refresh(); await gallery.load() }
    }
}

struct SignInView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var password = ""
    @State private var new = false
    @State private var working = false
    @State private var said: String?
    @State private var problem: String?
    private var ok: Bool { email.contains("@") && email.contains(".") && password.count >= (new ? 8 : 1) }
    var body: some View {
        Form {
            Section { Picker("", selection: $new) { Text("Sign in").tag(false); Text(L("අලුත් account එකක්", "New account")).tag(true) }.pickerStyle(.segmented).listRowBackground(Color.clear) }
            Section {
                TextField("Email", text: $email).textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Password", text: $password).textContentType(new ? .newPassword : .password)
            } footer: { if new { Text(L("අකුරු 8ක් හෝ වැඩියෙන්. Account එකේ තියෙන්නේ ඔයාගේ email එකයි, ඔයා sync කරන දේවලුයි විතරයි.", "At least 8 characters. The account holds only your email and what you choose to sync.")) } }
            Section { Button { go() } label: { HStack { Text(new ? L("Account එක හදන්න", "Create account") : "Sign in"); if working { Spacer(); ProgressView() } } }.disabled(!ok || working); if !new { Button(L("Password එක අමතක වුණාද?", "Forgot your password?")) { forgot() }.disabled(!email.contains("@") || working) } }
        }.scrollContentBackground(.hidden).background(Theme.base).navigationTitle(new ? L("අලුත් account එකක්", "New account") : "Sign in").navigationBarTitleDisplayMode(.inline).errorAlert($problem).alert(said ?? "", isPresented: Binding(get: { said != nil }, set: { if !$0 { said = nil } })) { Button("OK") {} }
    }
    private func go() { working = true; let m = email.trimmingCharacters(in: .whitespaces), p = password; Task { defer { working = false }; do { if new { if try await Account.shared.signUp(m, p) { dismiss() } else { said = L("Email එකක් යැව්වා. ඒකේ link එක ඔබලා ආයෙ sign in වෙන්න.", "We sent you an email. Open its link, then sign in."); new = false } } else { try await Account.shared.signIn(m, p); dismiss() }; password = ""; Sync.shared.run() } catch { problem = error.localizedDescription } } }
    private func forgot() { working = true; Task { defer { working = false }; do { try await Account.shared.recover(email.trimmingCharacters(in: .whitespaces)); said = L("ඒ email එකෙන් account එකක් තියෙනවා නම් link එකක් යනවා.", "If there is an account with that email, a link is on its way.") } catch { problem = error.localizedDescription } } }
}

struct AccountView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var account = Account.shared
    @State private var entries: [Account.Entry] = []
    @State private var deleting = false
    @State private var working = false
    @State private var problem: String?
    private func name(_ k: String) -> String { switch k { case "grant": return L("Premium එකෙන්", "From Premium"); case "purchase": return L("මිලට ගත්තා", "Bought"); case "reserve": return L("AI වීඩියෝවකට වෙන් කළා", "Held for a video"); case "settle": return L("AI වීඩියෝවක්", "AI video"); case "release": return L("ආපහු ආවා", "Returned"); case "refund": return "Refund"; case "expire": return L("කල් ඉකුත් වුණා", "Expired"); default: return k } }
    var body: some View {
        Form {
            if let d = account.details {
                Section { LabeledContent("Email", value: d.email ?? account.email ?? ""); LabeledContent("Plan", value: d.plan.premium ? "Premium" : "Free"); if let u = d.plan.until { LabeledContent(d.plan.renews == false ? L("ඉවර වෙන්නේ", "Ends") : L("Renew වෙන්නේ", "Renews"), value: u.formatted(date: .abbreviated, time: .omitted)) }; LabeledContent("Cloud", value: "\(ByteCountFormatter.string(fromByteCount: d.cloudBytes, countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: d.cloudLimit, countStyle: .file))") }
                Section { LabeledContent("Credits", value: "\(d.credits.available)" + (d.credits.reserved > 0 ? " (+\(d.credits.reserved) held)" : "")); LabeledContent(L("අද වියදම", "Spent today"), value: "\(d.spentToday) / \(d.dailyLimit)"); Picker(L("දවසක සීමාව", "Daily limit"), selection: Binding(get: { d.dailyLimit }, set: { n in Task { do { try await account.setLimit(n) } catch { problem = error.localizedDescription } } })) { ForEach(Array(Set([50, 100, 200, 500, d.dailyLimit])).sorted(), id: \.self) { Text("\($0)").tag($0) } } } header: { Text("AI credits") }
            }
            if !entries.isEmpty { Section(L("Credits ඉතිහාසය", "Credit history")) { ForEach(entries) { e in HStack { VStack(alignment: .leading, spacing: 2) { Text(name(e.kind)).font(.system(size: 15)); Text(e.at, format: .dateTime.day().month().hour().minute()).font(.system(size: 12)).foregroundStyle(Theme.quiet) }; Spacer(); Text(e.amount > 0 ? "+\(e.amount)" : "\(e.amount)").font(.system(size: 15, weight: .medium).monospacedDigit()) } } } }
            Section { Button(L("Sign out", "Sign out")) { Task { await account.signOut(); Sync.shared.forget(); dismiss() } } } footer: { Text(L("මේ ෆෝන් එකේ projects වලට කිසිවක් වෙන්නේ නැහැ.", "Projects on this phone stay.")) }
            Section { Button(L("Account එක මකන්න", "Delete account"), role: .destructive) { deleting = true }.disabled(working) } footer: { Text(L("Profile එක, publish කරපු templates, cloud projects, හදපු AI වීඩියෝ සහ ඉතුරු credits ඔක්කොම මැකෙනවා. App Store subscription එක වෙනම cancel කරන්න ඕන.", "Removes your profile, published templates, cloud projects, AI videos and remaining credits. An App Store subscription has to be cancelled separately.")) }
        }.scrollContentBackground(.hidden).background(Theme.base).navigationTitle("Account").navigationBarTitleDisplayMode(.inline).errorAlert($problem).overlay { if working { Busy(text: L("මකනවා…", "Deleting…")) } }
        .task { await account.refresh(); entries = (try? await account.entries()) ?? [] }
        .confirmationDialog(L("Account එක සදහටම මකන්නද?", "Delete your account for good?"), isPresented: $deleting, titleVisibility: .visible) { Button(L("සදහටම මකන්න", "Delete for good"), role: .destructive) { working = true; Task { defer { working = false }; do { try await account.delete(); Sync.shared.forget(); dismiss() } catch { problem = error.localizedDescription } } } }
    }
}

struct MyCreatorView: View {
    @ObservedObject private var gallery = Gallery.shared
    @State private var handle = ""
    @State private var name = ""
    @State private var about = ""
    @State private var agreed = false
    @State private var working = false
    @State private var leaving = false
    @State private var removing: GalleryItem?
    @State private var problem: String?
    private func status(_ s: String?) -> String { switch s { case "listed": return L("හැමෝටම පේනවා", "Shown to everyone"); case "in_review": return L("අපි බලනවා", "Being checked"); case "hidden": return L("Reports නිසා හංගලා", "Hidden after reports"); case "rejected": return L("List කළේ නැහැ, code එක වැඩ", "Not listed; the code works"); default: return L("Code එකෙන් විතරයි", "By code only") } }
    var body: some View {
        Form {
            if let me = gallery.me {
                Section { LabeledContent("Handle", value: "@" + me.handle); TextField(L("නම", "Name"), text: $name); TextField(L("ඔයා ගැන", "About you"), text: $about, axis: .vertical).lineLimit(1...3); Button("Save") { run { try await gallery.edit(name: name, about: about) } }.disabled(name.isEmpty || (name == me.name && about == (me.about ?? ""))); if let u = Services.page("@" + me.handle) { ShareLink(L("මගේ page එක share කරන්න", "Share my page"), item: u) } } footer: { Text(L("Page එකේ link එක TikTok bio එකට දාන්න පුළුවන්.", "Put the page's link in your TikTok bio.")) }
                Section("Templates") {
                    if me.templates.isEmpty { Text(L("Project එකක ⋯ → Save as template වලින් publish කරන්න.", "Publish one from a project: ⋯, then Save as template.")).foregroundStyle(Theme.quiet) }
                    ForEach(me.templates) { t in HStack { VStack(alignment: .leading, spacing: 3) { Text(t.name).font(.system(size: 15, weight: .medium)); Text("\(t.code) · v\(t.version ?? 1) · " + status(t.status)).font(.system(size: 12)).foregroundStyle(Theme.quiet); Text(L("පාවිච්චි \(t.uses ?? 0)", "\(t.uses ?? 0) uses") + (t.rating.map { String(format: " · ★ %.1f", $0) } ?? "")).font(.system(size: 12)).foregroundStyle(Theme.quiet) }; Spacer(); Button { removing = t } label: { Image(systemName: "trash").foregroundStyle(Theme.quiet).frame(width: 44, height: 44) }.buttonStyle(.plain).accessibilityLabel("Delete") } }
                }
                Section { Button(L("Creator profile එක මකන්න", "Delete creator profile"), role: .destructive) { leaving = true } }
            } else {
                Section { TextField("handle", text: $handle).textInputAutocapitalization(.never).autocorrectionDisabled(); TextField(L("පේන නම", "Shown name"), text: $name); Toggle(L("නීති වලට එකඟයි", "I agree to the rules"), isOn: $agreed); if let u = Services.page("terms") { Link(L("නීති කියවන්න", "Read the rules"), destination: u) } } footer: { Text(Account.shared.signedIn ? L("ඔයාගේ account එකට සම්බන්ධයි.", "It belongs to your account.") : L("Sign in වෙලා නැත්නම් මේක තියෙන්නේ මේ ෆෝන් එකේ විතරයි. ෆෝන් එක නැති වුණොත් ආපහු ගන්න බැහැ.", "Without signing in it lives only on this phone, and can't be recovered if the phone is lost.")) }
                Section { Button(L("හදන්න", "Create")) { run { try await gallery.join(handle: handle, name: name) } }.disabled(handle.count < 3 || name.isEmpty || !agreed || working) }
            }
        }.scrollContentBackground(.hidden).background(Theme.base).navigationTitle("Creator").navigationBarTitleDisplayMode(.inline).errorAlert($problem).task { await gallery.load(); fill() }.onChange(of: gallery.me) { _, _ in fill() }
        .confirmationDialog(L("Template එක මකන්නද?", "Delete this template?"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { t in Button("Delete", role: .destructive) { run { try await gallery.remove(t.code) } } } message: { _ in Text(L("Code එක වැඩ කරන්නේ නැති වෙනවා. ඒකෙන් හදපු වීඩියෝ වලට කිසිවක් වෙන්නේ නැහැ.", "Its code stops working. Videos made with it stay.")) }
        .confirmationDialog(L("Profile එකයි templates ඔක්කොමයි මකන්නද?", "Delete the profile and all its templates?"), isPresented: $leaving, titleVisibility: .visible) { Button("Delete", role: .destructive) { run { try await gallery.leave() } } }
    }
    private func fill() { if let m = gallery.me { name = m.name; about = m.about ?? "" } }
    private func run(_ f: @escaping () async throws -> Void) { working = true; Task { defer { working = false }; do { try await f() } catch { problem = error.localizedDescription } } }
}

struct PrivacyView: View {
    @State private var on: [Consent.Purpose: Bool] = [:]
    @ObservedObject private var gallery = Gallery.shared
    private var shown: [Consent.Purpose] { Consent.Purpose.allCases.filter { switch $0 { case .pictures: return Services.shared.has(.studio) || Consent.answer($0) != nil; case .cloud: return Services.shared.has(.sync) || Consent.answer($0) != nil; default: return true } } }
    var body: some View {
        Form {
            Section { Text(L("වීඩියෝ සහ ෆොටෝ මේ ෆෝන් එකේ තියෙනවා. පහළ තියෙන දේවල් වලට අවසර දුන්නොත් විතරයි කිසිවක් පිට යන්නේ.", "Your videos and photos stay on this phone. Something leaves it only for the things you allow below.")).font(.system(size: 15)) }
            ForEach(shown) { p in Section { Toggle(p.title, isOn: Binding(get: { on[p] ?? false }, set: { v in on[p] = v; Consent.set(p, v); if p == .diagnostics, !v { Diagnostics.shared.erase() } })).accessibilityIdentifier("consent-" + p.rawValue) } footer: { Text(p.detail) } }
            if !gallery.blockedCreators.isEmpty { Section(L("Block කරපු creators", "Blocked creators")) { ForEach(gallery.blockedCreators, id: \.self) { h in HStack { Text("@" + h); Spacer(); Button(L("අයින් කරන්න", "Unblock")) { gallery.unblock(h) } } } } }
            if let u = Services.page("privacy") { Section { Link(L("සම්පූර්ණ privacy policy එක", "Full privacy policy"), destination: u) } }
        }.scrollContentBackground(.hidden).background(Theme.base).navigationTitle("Privacy").navigationBarTitleDisplayMode(.inline).onAppear { for p in Consent.Purpose.allCases { on[p] = Consent.allowed(p) } }
    }
}

struct BackupView: View {
    @AppStorage("backupAuto") private var auto = false
    @State private var choosing = false
    @State private var folder = Backup.folder?.lastPathComponent
    @State private var working: String?
    @State private var said: String?
    @State private var problem: String?
    private var stale: Bool { auto && folder != nil && (Backup.last.map { Date().timeIntervalSince($0) > 7 * 86400 } ?? true) }
    private func work(_ title: String, _ f: @escaping @Sendable () throws -> String) { working = title; Task { do { said = try await Task.detached(priority: .userInitiated) { try f() }.value } catch { problem = error.localizedDescription }; working = nil } }
    private func save() { work(L("Backup කරනවා…", "Backing up…")) { let n = try Backup.run(); return L("Projects \(n)ක් backup කළා", "Backed up \(n) projects") } }
    var body: some View {
        Form {
            Section {
                Button { choosing = true } label: { LabeledContent(L("Folder එක", "Folder"), value: folder ?? L("තෝරන්න", "Choose")) }.foregroundStyle(Theme.text).accessibilityIdentifier("backupFolder")
                if folder != nil {
                    Toggle(L("Edit කරලා ඉවර වුණාම auto backup", "Back up after editing"), isOn: $auto)
                    Button(L("දැන් backup කරන්න", "Back up now")) { save() }
                    Button(L("Backup එකෙන් ආපහු ගන්න", "Restore from backup")) { work(L("ආපහු ගන්නවා…", "Restoring…")) { let n = try Backup.restore(); return n == 0 ? L("අලුතින් ගන්න දෙයක් නැහැ", "Everything is already on this phone") : L("Projects \(n)ක් ආපහු ගත්තා", "Brought back \(n) projects") } }
                }
            } footer: { Text(said ?? Backup.last.map { L("අන්තිම backup එක ", "Last backup ") + $0.formatted(.relative(presentation: .named)) } ?? L("iCloud Drive හෝ Google Drive එකේ folder එකක් තෝරන්න. SwiftCut එකට පේන්නේ ඒ folder එක විතරයි.", "Choose a folder in iCloud Drive or Google Drive. SwiftCut can see only that folder.")) }
            if stale || Backup.trouble != nil { Section { Label(Backup.trouble ?? L("සතියකට වඩා backup වෙලා නැහැ.", "There has been no backup for over a week."), systemImage: "exclamationmark.triangle").foregroundStyle(.orange) } }
        }.scrollContentBackground(.hidden).background(Theme.base).navigationTitle("Backup").navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { r in do { let u = try r.get(); try Backup.choose(u); folder = u.lastPathComponent; auto = true; save() } catch { problem = error.localizedDescription } }
        .overlay { if let w = working { Busy(text: w) } }.errorAlert($problem)
    }
}

struct SettingsView: View {
    @AppStorage("language") private var language = "si"
    @AppStorage("sharpPreview") private var sharp = false
    @AppStorage("smoothPreview") private var smooth = false
    @State private var key = Secret.read() ?? ""
    var body: some View {
        Form {
            Section(L("භාෂාව", "Language")) { Picker(L("භාෂාව", "Language"), selection: $language) { Text("සිංහල").tag("si"); Text("English").tag("en") }.pickerStyle(.segmented) }
            Section { Toggle(L("පැහැදිලි preview එකක්", "Sharper preview"), isOn: $sharp); Toggle(L("60 fps preview", "60 fps preview"), isOn: $smooth) } header: { Text("Preview") } footer: { Text(L("Battery වැඩියෙන් යනවා. ෆෝන් එක රත් වුණාම ඉබේම අඩු වෙනවා. Export එකේ quality එකට බලපාන්නේ නැහැ.", "Uses more battery, and steps down by itself when the phone gets hot. Exports aren't affected.")) }
            Section { SecureField("Gemini API key", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled().onChange(of: key) { _, v in Secret.write(v) } } header: { Text("AI") } footer: { Text(L("Key එකක් නැතුවත් captions වැඩ කරනවා, දවසට සීමාවක් තියෙනවා. ඔයාගේ key එක තියෙන්නේ මේ ෆෝන් එකේ Keychain එකේ විතරයි, යන්නේ Google එකට විතරයි.", "Captions work without a key, up to a daily limit. Your key stays in this phone's Keychain and is sent only to Google.")) }
        }.scrollContentBackground(.hidden).background(Theme.base).navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
    }
}

struct StorageView: View {
    @State private var projects: Int64 = 0
    @State private var exports: Int64 = 0
    @State private var library: Int64 = 0
    @State private var clearing = false
    private func s(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
    var body: some View {
        Form {
            Section { LabeledContent("Projects", value: s(projects)); LabeledContent("Exports", value: s(exports)); LabeledContent(L("Music සහ templates", "Music and templates"), value: s(library)); LabeledContent(L("ෆෝන් එකේ ඉතුරු ඉඩ", "Free on this phone"), value: s(Space.free)) }
            Section { Button(L("Exported වීඩියෝ copies මකන්න", "Remove copies of exported videos"), role: .destructive) { clearing = true }.disabled(exports < 1_000_000); Button(L("Download කරපු music මකන්න", "Remove downloaded music")) { Library.clearMusic(); count() }.disabled(library < 100_000) } footer: { Text(L("Photos වලට save කරපු වීඩියෝ වලට කිසිවක් වෙන්නේ නැහැ. Projects මකන්න Projects tab එකට යන්න.", "Videos you saved to Photos stay. To remove projects, go to the Projects tab.")) }
        }.scrollContentBackground(.hidden).background(Theme.base).navigationTitle(L("ෆෝන් එකේ ඉඩ", "Storage")).navigationBarTitleDisplayMode(.inline).task { count() }
        .confirmationDialog(L("Exported copies මකන්නද?", "Remove the exported copies?"), isPresented: $clearing, titleVisibility: .visible) { Button("Delete", role: .destructive) { ExportCenter.shared.clearFiles(); count() } }
    }
    private func count() { exports = ExportCenter.used; library = Space.size(of: Library.dir); Task { projects = await Task.detached { ((try? FileManager.default.contentsOfDirectory(at: Store.projects, includingPropertiesForKeys: nil)) ?? []).reduce(Int64(0)) { $0 + Space.size(of: $1) } }.value } }
}
