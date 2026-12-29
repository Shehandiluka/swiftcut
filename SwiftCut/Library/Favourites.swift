import SwiftUI

/// Hearts. Kept on the phone; when someone is signed in as a creator the server is told too, so that the numbers creators see are real.
@MainActor final class Favourites: ObservableObject {
    static let shared = Favourites()
    enum Kind: String { case music, template }
    @Published private var ids: [String: [String]] = (UserDefaults.standard.dictionary(forKey: "favourites") as? [String: [String]]) ?? [:]
    func has(_ k: Kind, _ id: String) -> Bool { ids[k.rawValue]?.contains(id) == true }
    func all(_ k: Kind) -> [String] { ids[k.rawValue] ?? [] }
    func toggle(_ k: Kind, _ id: String, code: String? = nil) {
        var l = ids[k.rawValue] ?? []; let on = !l.contains(id); if on { l.insert(id, at: 0) } else { l.removeAll { $0 == id } }
        ids[k.rawValue] = Array(l.prefix(500)); UserDefaults.standard.set(ids, forKey: "favourites"); Haptic.snap()
        if let code { Task { try? await Gallery.shared.favourite(code, on) } }
    }
}
struct Heart: View {
    @ObservedObject private var f = Favourites.shared
    let kind: Favourites.Kind, id: String; var code: String?
    var body: some View { let on = f.has(kind, id); Button { f.toggle(kind, id, code: code) } label: { Image(systemName: on ? "heart.fill" : "heart").font(.system(size: 16, weight: .medium)).foregroundStyle(on ? Color(UIColor(hex: "FF4B6B")) : Theme.text).frame(width: 40, height: 44).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(on ? L("Favourites වලින් අයින් කරන්න", "Remove from favourites") : L("Favourites වලට දාන්න", "Add to favourites")) }
}
