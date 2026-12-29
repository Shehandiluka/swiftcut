import PhotosUI
import SwiftUI

    /// Slowly drifts through the sample scenes.
struct Hero: View {
        @Environment(\.accessibilityReduceMotion) private var still
        var body: some View {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { t in
                let s = still ? 0 : t.date.timeIntervalSinceReferenceDate / 6, i = Int(s), f = s - Double(i)
                GeometryReader { g in ZStack { pic(i, g.size, f + 1); pic(i + 1, g.size, f).opacity(max(0, (f - 0.78) / 0.22)) } }
            }
        }
        private func pic(_ i: Int, _ s: CGSize, _ f: Double) -> some View { Group { if let u = Samples.url(i), let im = Hero.load(u) { Image(uiImage: im).resizable().scaledToFill() } }.scaleEffect(1 + 0.05 * f).offset(y: 14 - 14 * f).frame(width: s.width, height: s.height).clipped() }
        @MainActor private static var kept: [URL: UIImage] = [:]
        @MainActor private static func load(_ u: URL) -> UIImage? { if let k = kept[u] { return k }; let i = UIImage(contentsOfFile: u.path); kept[u] = i; return i }
    }

struct TemplateCard: View {
    let t: Template
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TemplateMotion(t: t).aspectRatio(t.aspect.size.width / t.aspect.size.height, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(alignment: .bottomTrailing) { Text(timecode(t.length)).font(.system(size: 11, weight: .semibold).monospacedDigit()).padding(.horizontal, 7).padding(.vertical, 3).background(.black.opacity(0.55), in: Capsule()).padding(8) }
            VStack(alignment: .leading, spacing: 2) { Text(t.name).font(.system(size: 14, weight: .medium)).lineLimit(1); Text("\(t.slots.count) clips").font(.system(size: 12)).foregroundStyle(Theme.quiet) }
        }.foregroundStyle(Theme.text).accessibilityElement(children: .ignore).accessibilityLabel(t.name).accessibilityAddTraits(.isButton)
    }
}

struct LearnView: View {
    let done: (Template) -> Void
    @State private var item: PhotosPickerItem?
    @State private var keep = false
    @State private var value: Double?
    @State private var job: Task<Void, Never>?
    @State private var problem: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L("වීඩියෝ එකකින් template එකක්", "Template from a video")).font(.system(size: 20, weight: .semibold)).padding(.top, 8)
            Text(L("වීඩියෝ එකේ cuts සහ beats හොයාගෙන, ඒ රිද්මයටම ඔයාගේ clips දාන්න පුළුවන් template එකක් හදනවා. Effects සහ text ගන්නේ නැහැ.", "SwiftCut finds the video's cuts and beats and makes a template with the same rhythm. Its effects and text aren't copied.")).font(.system(size: 14)).foregroundStyle(Theme.quiet)
            Toggle(L("සද්දයත් ගන්න", "Keep its sound"), isOn: $keep).font(.system(size: 15)).tint(Theme.accent)
            Spacer()
            Text(L("ඔයාගේම, නැත්නම් අවසර තියෙන වීඩියෝ විතරක් පාවිච්චි කරන්න. ගත්ත සද්දය මේ ෆෝන් එකේ විතරයි තියෙන්නේ, share කරද්දී යන්නේ නැහැ.", "Use only videos that are yours or that you have permission to use. A sound you keep stays on this phone and isn't shared.")).font(.system(size: 12)).foregroundStyle(Theme.quiet)
            PhotosPicker(selection: $item, matching: .videos) { Text(L("වීඩියෝ එක තෝරන්න", "Choose a video")).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 50).background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous)) }
        }.padding(20).background(Theme.surface.ignoresSafeArea()).foregroundStyle(Theme.text).presentationDetents([.height(390)]).presentationDragIndicator(.visible)
            .overlay { if let v = value { Busy(text: L("වීඩියෝ එක analyse කරනවා", "Analysing the video"), value: v) { job?.cancel() } } }
            .errorAlert($problem)
            .onChange(of: item) { _, i in
                guard let i else { return }
                value = 0
                job = Task {
                    defer { value = nil; item = nil }
                    do {
                        guard let f = try await i.loadTransferable(type: PickedFile.self) else { throw Store.ImportError.unreadable }
                        defer { f.discard() }
                        let k = keep, u = f.url
                        let work = Task.detached { try await Template.learn(from: u, keepSound: k, name: L("මගේ template", "My template")) { v in Task { @MainActor in value = value == nil ? nil : v } } }
                        let t = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                        try TemplateStore.save(t); done(t)
                    } catch is CancellationError {} catch { problem = error.localizedDescription }
                }
            }
    }
}

