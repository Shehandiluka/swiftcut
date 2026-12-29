import SwiftUI
import UIKit

/// Asks before anything of the person's leaves the phone, once for each kind of thing, and remembers the answer.
/// The check sits in the network layer itself (`Speech.call`, `Speech.transcribe`, `Cloud.speak`, `StudioAPI`), so no screen can forget it.
enum Consent {
    /// Raise this when what is sent, or who receives it, changes: everyone is asked again.
    static let version = 1
    enum Purpose: String, CaseIterable, Identifiable, Codable { case speech, text, voice, pictures, cloud, diagnostics
        var id: String { rawValue }
        var title: String {
            switch self {
            case .speech: return L("කතාව text වලට හරවන්න", "Turning speech into text")
            case .text: return L("පරිවර්තනය සහ ලිවීම", "Translation and writing")
            case .voice: return L("AI කටහඬ", "AI voice")
            case .pictures: return L("AI වීඩියෝ", "AI video")
            case .cloud: return L("Cloud projects", "Cloud projects")
            case .diagnostics: return L("App එකේ දෝෂ වාර්තා", "App problem reports")
            }
        }
        /// What is sent and who gets it, in one breath.
        var detail: String {
            switch self {
            case .speech: return L("වීඩියෝ එකේ කතා කරන කොටස් වල සද්දය Swift Labs server එක හරහා Google (Gemini AI) වෙත යනවා. ඔයාගේම Gemini key එකක් තියෙනවා නම් කෙලින්ම Google එකට යනවා, ඔයා හරිගස්සපු වචන 80ක් දක්වාත් එක්ක. වීඩියෝ සහ ෆොටෝ යන්නේ නැහැ.", "The sound of the parts where someone speaks goes through the Swift Labs server to Google (Gemini AI). With your own Gemini key it goes straight to Google, together with up to 80 words you have corrected. Videos and photos are not sent.")
            case .text: return L("Captions, Ad විස්තර හෝ Ask එකේ ඉල්ලීම් වල text එක Swift Labs server එක හරහා Google (Translate සහ Gemini AI) වෙත යනවා.", "The text of captions, ad details or requests in Ask goes through the Swift Labs server to Google (Translate and Gemini AI).")
            case .voice: return L("කියවන්න දෙන text එක Google (Gemini AI) වෙත යනවා.", "The text you want read aloud goes to Google (Gemini AI).")
            case .pictures: return L("ඔයා තෝරන ෆොටෝ එක සහ විස්තරය Swift Labs server එක හරහා වීඩියෝ හදන AI සේවාවට (screen එකේ නම තියෙනවා) යනවා. හදපු වීඩියෝ එක දවස් 30ක් තියෙනවා.", "The photo you choose and your description go through the Swift Labs server to the AI video service named on the screen. The finished video is kept for 30 days.")
            case .cloud: return L("ඔයා sync කරන projects සහ ඒවායේ වීඩියෝ, ෆොටෝ, සද්ද ඔයාගේ account එක යටතේ Swift Labs server එකේ තියෙනවා.", "Projects you sync, with their videos, photos and sounds, are kept on the Swift Labs server under your account.")
            case .diagnostics: return L("App එක crash වුණොත් හෝ හිර වුණොත් තාක්ෂණික වාර්තාවක් Swift Labs එකට යනවා. වීඩියෝ, text, නම් කිසිවක් ඒකේ නැහැ.", "If the app crashes or hangs, a technical report goes to Swift Labs. It holds no videos, text or names.")
            }
        }
    }
    struct Answer: Codable, Equatable { var version: Int; var allowed: Bool; var at: Date }
    struct Refused: LocalizedError { let purpose: Purpose
        var errorDescription: String? { L("අවසර නැති නිසා මේක කළේ නැහැ. කැමති නම් Profile → Privacy වලින් දෙන්න.", "This needs your permission, so nothing was sent. You can allow it in Profile → Privacy.") }
    }
    private static let key = "consent"
    private static func book() -> [String: Answer] { (UserDefaults.standard.data(forKey: key)).flatMap { try? JSONDecoder().decode([String: Answer].self, from: $0) } ?? [:] }
    static func answer(_ p: Purpose) -> Answer? { let a = book()[p.rawValue]; return a?.version == version ? a : nil }
    static func allowed(_ p: Purpose) -> Bool { answer(p)?.allowed == true }
    static func set(_ p: Purpose, _ allowed: Bool) {
        var b = book(); b[p.rawValue] = Answer(version: version, allowed: allowed, at: Date())
        if let d = try? JSONEncoder().encode(b) { UserDefaults.standard.set(d, forKey: key) }
    }
    static func forgetAll() { UserDefaults.standard.removeObject(forKey: key) }

    /// Tests answer here instead of a person.
    nonisolated(unsafe) static var stand: ((Purpose) -> Bool)?
    /// Returns when the person has said yes; throws when they haven't. A "not now" is asked again next time, because they came back for it.
    static func need(_ p: Purpose) async throws {
        if allowed(p) { return }
        let yes: Bool
        if let s = stand { yes = s(p) } else { yes = await ConsentSheet.ask(p) }
        set(p, yes); if !yes { throw Refused(purpose: p) }
    }
}

struct ConsentSheet: View {
    let purpose: Consent.Purpose, done: (Bool) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: purpose == .pictures ? "photo.badge.arrow.down" : purpose == .speech ? "waveform" : "text.bubble").font(.system(size: 26, weight: .medium)).foregroundStyle(Theme.accent).frame(width: 54, height: 54).background(Theme.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous)).accessibilityHidden(true)
            Text(purpose.title).font(.system(size: 24, weight: .bold))
            ScrollView { VStack(alignment: .leading, spacing: 14) {
                Text(purpose.detail).font(.system(size: 16)).lineSpacing(4)
                Text(L("එපා කිව්වත් අනිත් හැමදේම වැඩ කරනවා. මේක ඕන වෙලාවක Profile → Privacy වලින් වෙනස් කරන්න පුළුවන්.", "Everything else works if you say no. You can change this at any time in Profile → Privacy.")).font(.system(size: 14)).foregroundStyle(Theme.quiet)
                if let u = Services.page("privacy") { Link(L("Privacy policy එක කියවන්න", "Read the privacy policy"), destination: u).font(.system(size: 14, weight: .medium)) }
            }.frame(maxWidth: .infinity, alignment: .leading) }
            Button(L("අවසර දෙනවා", "Allow")) { done(true) }.buttonStyle(BigButton()).accessibilityIdentifier("consentAllow")
            Button(L("දැන් එපා", "Not now")) { done(false) }.buttonStyle(BigButton(fill: Theme.raised, ink: Theme.text)).accessibilityIdentifier("consentRefuse")
        }.padding(24).background(Theme.surface.ignoresSafeArea()).foregroundStyle(Theme.text).preferredColorScheme(.dark)
    }
    /// Shown over whatever is on the screen. Without a window there is nobody to ask, and the answer is no.
    @MainActor static func ask(_ p: Consent.Purpose) async -> Bool {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        guard var top = scene?.keyWindow?.rootViewController else { return false }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        return await withCheckedContinuation { c in
            var host: UIHostingController<ConsentSheet>?
            let h = UIHostingController(rootView: ConsentSheet(purpose: p) { yes in host?.dismiss(animated: true); host = nil; c.resume(returning: yes) })
            h.isModalInPresentation = true; h.modalPresentationStyle = .pageSheet; h.sheetPresentationController?.detents = [.medium(), .large()]
            host = h; top.present(h, animated: true)
        }
    }
}
