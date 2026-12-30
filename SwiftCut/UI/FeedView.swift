import SwiftUI

/// Templates one after another, a screen each, the way short videos are watched.
struct FeedView: View {
    @EnvironmentObject var r: Router
    @ObservedObject private var gallery = Gallery.shared
    @State private var now: UUID?
    @State private var all: [Template] = []
    var body: some View {
        GeometryReader { g in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 0) { ForEach(all) { t in page(t, g.size).id(t.id) } }.scrollTargetLayout()
            }.scrollTargetBehavior(.paging).scrollPosition(id: $now)
        }.background(Color.black.ignoresSafeArea()).foregroundStyle(.white)
        .overlay(alignment: .topLeading) { Button { r.cover = nil } label: { Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44).background(.black.opacity(0.35), in: Circle()) }.accessibilityLabel(L("වහන්න", "Close")).accessibilityIdentifier("feedClose").padding(.leading, 12) }
        .task {
            // What people published comes first when there is any.
            let online = (gallery.shelves["trending"] ?? []).compactMap(\.ready) + (gallery.shelves["new"] ?? []).compactMap(\.ready); var seen = Set<UUID>()
            all = (online + MotionTemplates.all).filter { seen.insert($0.id).inserted }; now = all.first?.id
        }
    }
    private func page(_ t: Template, _ s: CGSize) -> some View {
        ZStack(alignment: .bottom) {
            film(t).frame(width: s.width, height: s.height).clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom).allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 5) {
                        if let c = t.creator { Text("@" + c).font(.system(size: 15, weight: .semibold)) }
                        Text(t.name).font(.system(size: 21, weight: .bold)).lineLimit(2)
                        if let m = t.sounds?.first?.id ?? t.music { Label(Music.title(m), systemImage: "music.note").font(.system(size: 14, weight: .medium)).lineLimit(1) }
                    }
                    Spacer(); Heart(kind: .template, id: t.id.uuidString, code: t.code)
                }
                HStack(spacing: 10) {
                    Button(L("මගේ ෆොටෝ දාන්න", "Use my photos")) { go(.template(t)) }.buttonStyle(BigButton()).accessibilityIdentifier("feedUse")
                    Button(L("මගේ සින්දුවට", "My own song")) { go(.beats) }.buttonStyle(BigButton(fill: .white.opacity(0.22), ink: .white))
                }
            }.padding(.horizontal, 18).padding(.bottom, 20)
        }.frame(width: s.width, height: s.height)
    }
    @ViewBuilder private func film(_ t: Template) -> some View { if let u = MotionTemplates.film(t) { LoopLayer(url: u, muted: now != t.id) } else { TemplateMotion(t: t, large: true) } }
    private func go(_ c: Router.Cover) { r.cover = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { r.cover = c } }
}
