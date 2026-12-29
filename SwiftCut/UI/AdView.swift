import PhotosUI
import SwiftUI

/// Product photos, a name and a price in; a finished ad out, open in the editor.
struct AdView: View {
    let done: (Project) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var ad = Ad()
    @State private var items: [PhotosPickerItem] = []
    @State private var thumbs: [UIImage] = []
    @State private var lift = true
    @State private var writing = false
    @State private var step: String?
    @State private var problem: String?
    @AppStorage("adShop") private var shop = ""
    @AppStorage("adPhone") private var phone = ""
    var body: some View {
        VStack(spacing: 0) {
            HStack { Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 16, weight: .medium)).frame(width: 44, height: 44) }.accessibilityLabel(L("වහන්න", "Close")).accessibilityIdentifier("closeAd"); Spacer() }.padding(.leading, 4)
            ScrollView { VStack(alignment: .leading, spacing: 22) {
                Text("Ad maker").font(.system(size: 26, weight: .bold)).tracking(-0.4)
                PhotosPicker(selection: $items, maxSelectionCount: 6, selectionBehavior: .ordered, matching: .any(of: [.images, .videos])) {
                    if thumbs.isEmpty {
                        HStack(spacing: 13) { Image(systemName: "photo.badge.plus").font(.system(size: 20)).foregroundStyle(Theme.ink).frame(width: 46, height: 46).background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous)); VStack(alignment: .leading, spacing: 3) { Text(L("බඩු වල ෆොටෝ දාන්න", "Add product photos")).font(.system(size: 16, weight: .semibold)); Text(L("1 සිට 6 දක්වා", "One to six")).font(.system(size: 13)).foregroundStyle(Theme.quiet) }; Spacer() }.padding(16).background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { ForEach(Array(thumbs.enumerated()), id: \.offset) { _, i in Image(uiImage: i).resizable().scaledToFill().frame(width: 88, height: 110).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)) }; Image(systemName: "arrow.triangle.2.circlepath").frame(width: 56, height: 110).background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous)) } }
                    }
                }.buttonStyle(Press()).foregroundStyle(Theme.text)
                VStack(spacing: 1) {
                    row(L("බඩුවේ නම", "Product"), $ad.product, id: "adProduct"); row(L("මිල", "Price"), $ad.price, keys: .numbersAndPunctuation, id: "adPrice"); row(L("පරණ මිල", "Old price"), $ad.old, keys: .numbersAndPunctuation, note: L("තියෙනවා නම්", "optional"))
                    row(L("කඩේ නම", "Shop"), $shop); row("WhatsApp", $phone, keys: .phonePad)
                }.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 10) {
                    HStack { Text(L("Ad එකේ වචන", "Wording")).font(.system(size: 15, weight: .semibold)); Spacer(); Button { write() } label: { HStack(spacing: 6) { if writing { ProgressView().controlSize(.small).tint(.white) } else { Image(systemName: "sparkles") }; Text("Write with AI") }.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 13).frame(height: 34).background(Theme.raised, in: Capsule()) }.buttonStyle(Press()).disabled(writing || ad.product.isEmpty).opacity(ad.product.isEmpty ? 0.4 : 1) }
                    VStack(spacing: 1) { ForEach(0..<4, id: \.self) { i in line(i) } }.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                HStack(spacing: 10) { ForEach(Ad.Style.allCases) { s in look(s) } }
                Toggle(isOn: $lift) { VStack(alignment: .leading, spacing: 2) { Text(L("ෆොටෝ වල පසුබිම අයින් කරන්න", "Remove photo backgrounds")).font(.system(size: 15)); Text(L("බඩුව විතරක් පාට පසුබිමක් උඩ පෙන්නනවා", "Shows just the product on a coloured wall")).font(.system(size: 12)).foregroundStyle(Theme.quiet) } }.tint(Theme.accent)
            }.padding(.horizontal, 18).padding(.bottom, 20) }.scrollDismissesKeyboard(.interactively)
            Button("Create ad") { make() }.buttonStyle(BigButton()).disabled(items.isEmpty || ad.product.isEmpty).opacity(items.isEmpty || ad.product.isEmpty ? 0.4 : 1).padding(.horizontal, 18).padding(.vertical, 10).accessibilityIdentifier("createAd")
        }.background(Theme.base.ignoresSafeArea()).foregroundStyle(Theme.text)
        .overlay { if let s = step { Busy(text: s) } }.errorAlert($problem)
        .onChange(of: items) { _, l in Task { var t: [UIImage] = []; for i in l { if let d = try? await i.loadTransferable(type: Data.self), let u = UIImage(data: d)?.preparingThumbnail(of: CGSize(width: 264, height: 330)) { t.append(u) } }; thumbs = t } }
    }
    private func row(_ n: String, _ v: Binding<String>, keys: UIKeyboardType = .default, note: String = "", id: String = "") -> some View {
        HStack(spacing: 12) { Text(n).font(.system(size: 14)).foregroundStyle(Theme.quiet).frame(width: 84, alignment: .leading); TextField(note, text: v).font(.system(size: 16)).keyboardType(keys).accessibilityIdentifier(id) }.padding(.horizontal, 14).frame(height: 48).background(Theme.surface)
    }
    private func line(_ i: Int) -> some View {
        let b = Binding<String>(get: { i < ad.lines.count ? ad.lines[i] : "" }, set: { v in while ad.lines.count <= i { ad.lines.append("") }; ad.lines[i] = v })
        return TextField(ad.copy[i], text: b).font(.system(size: 15)).padding(.horizontal, 14).frame(height: 44).background(Theme.surface)
    }
    private func look(_ s: Ad.Style) -> some View {
        let on = ad.style == s
        return Button { Haptic.select(); ad.style = s } label: {
            VStack(spacing: 7) {
                ZStack { LinearGradient(colors: s.back.map { Color(hexString: $0) }, startPoint: .top, endPoint: .bottom); VStack(spacing: 6) { Text("අලුත්").font(.custom(s.title, size: 20)).foregroundStyle(Color(hexString: s.ink)); Text("1,990").font(.custom(s.title, size: 14)).foregroundStyle(Color(hexString: s.popInk)).padding(.horizontal, 8).padding(.vertical, 3).background(Color(hexString: s.pop), in: Capsule()) } }
                    .frame(height: 92).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(on ? Color.white : Theme.line, lineWidth: on ? 2 : 1) }
                Text(s.name).font(.system(size: 12, weight: .medium)).foregroundStyle(on ? Theme.text : Theme.quiet)
            }
        }.buttonStyle(Press())
    }
    private func write() { writing = true; var a = ad; a.shop = shop; Task { defer { writing = false }; do { ad.lines = try await Ad.write(a) } catch { problem = error.localizedDescription } } }
    private func make() {
        var a = ad; a.shop = shop.trimmingCharacters(in: .whitespaces); a.phone = phone.trimmingCharacters(in: .whitespaces); let l = items, cut = lift, id = UUID(); step = L("ෆොටෝ ගන්නවා…", "Bringing in the photos…")
        Task {
            do {
                let m = try await bring(l, into: id) { _ in }
                if cut { step = L("පසුබිම අයින් කරනවා…", "Removing backgrounds…") }
                let c = cut ? await Ad.cutouts(m, id: id) : []; step = L("Ad එක හදනවා…", "Making the ad…")
                let p = try await a.project(m, cuts: c, id: id); try Store.save(p); step = nil; done(p)
            } catch { Store.delete(id); step = nil; problem = error.localizedDescription }
        }
    }
}
