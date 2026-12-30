import AVKit
import Photos
import SwiftUI

struct ExportView: View {
    let project: Project
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var center = ExportCenter.shared
    @State private var options = ExportView.kept
    @State private var more = false
    @State private var silent = false
    @State private var saved = false
    @State private var problem: String?
    static var kept: ExportOptions { UserDefaults.standard.data(forKey: "exportOptions").flatMap { try? JSONDecoder().decode(ExportOptions.self, from: $0) } ?? .init() }
    private var done: ExportCenter.Record? { if case .done(let r) = center.state { return r }; return nil }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack { Text(done == nil ? "Export" : L("වීඩියෝ එක ලෑස්තියි", "Your video is ready")).font(.system(size: 20, weight: .semibold)); Spacer(); Button { center.reset(); dismiss() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }.foregroundStyle(Theme.quiet).disabled(center.busy).opacity(center.busy ? 0 : 1).accessibilityLabel(L("වහන්න", "Close")) }
            switch center.state {
            case .done(let r): ready(r)
            case .running(let v): running(v)
            case .cut: message("moon.zzz", L("App එක වැහුව නිසා export එක නැවතුණා. මුල ඉඳන් ආයෙත් කරන්න පුළුවන්.", "The export stopped because the app was left. It can start again from the beginning."), L("ආයෙත් පටන් ගන්න", "Start again")) { center.start(sent, options) }
            case .failed(let s): message("exclamationmark.triangle", s, L("ආයෙ උත්සාහ කරන්න", "Try again")) { center.start(sent, options) }
            case .idle: choices
            }
        }.padding(20).background(Theme.base.ignoresSafeArea()).foregroundStyle(Theme.text).interactiveDismissDisabled(center.busy).errorAlert($problem)
            .onAppear { center.reset() }.onDisappear { center.reset() }
    }
    private func message(_ icon: String, _ s: String, _ b: String, _ act: @escaping () -> Void) -> some View {
        VStack(spacing: 18) { Spacer(); Image(systemName: icon).font(.system(size: 34)).foregroundStyle(Theme.quiet); Text(s).font(.system(size: 15)).multilineTextAlignment(.center).lineSpacing(3); Spacer(); Button(b, action: act).buttonStyle(BigButton()); Button(L("Settings වෙනස් කරන්න", "Change settings")) { center.reset(); center.forgetUnfinished() }.buttonStyle(BigButton(fill: Theme.raised, ink: Theme.text)) }.frame(maxWidth: .infinity)
    }
    @ViewBuilder private func ready(_ r: ExportCenter.Record) -> some View {
        let u = ExportCenter.url(r)
        VideoPlayer(player: AVPlayer(url: u)).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).frame(maxHeight: .infinity)
        Button(saved ? L("Photos වලට save වුණා", "Saved to Photos") : L("Photos වලට save කරන්න", "Save to Photos")) { save(u) }.buttonStyle(BigButton()).disabled(saved).accessibilityIdentifier("save")
        ShareLink(item: u) { Text("Share").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text).frame(maxWidth: .infinity, minHeight: 52).background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous)) }
    }
    @ViewBuilder private func running(_ v: Double) -> some View {
        Spacer()
        VStack(spacing: 14) {
            Text("\(Int(v * 100))%").font(.system(size: 54, weight: .semibold).monospacedDigit()); ProgressView(value: v).tint(Theme.accent)
            Text(ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue ? L("ෆෝන් එක රත් වෙලා නිසා ටිකක් හිමින් යනවා", "This iPhone is hot, so it's going slower") : L("ඉවර වෙනකම් app එක වහන්න එපා", "Keep the app open until it's done")).font(.subheadline).foregroundStyle(Theme.quiet)
        }
        Spacer()
        Button(L("නවත්තන්න", "Cancel")) { center.cancel() }.buttonStyle(BigButton(fill: Theme.raised, ink: Theme.text))
    }
    @ViewBuilder private var choices: some View {
        ScrollView { VStack(alignment: .leading, spacing: 20) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(ExportOptions.presets) { p in
                    let on = options == p.options
                    Button { Haptic.select(); options = p.options } label: {
                        HStack(spacing: 10) { Image(systemName: p.icon).font(.system(size: 17)).frame(width: 24); VStack(alignment: .leading, spacing: 2) { Text(p.id).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8); Text("\(p.options.quality.label) · \(p.options.fps)").font(.system(size: 12).monospacedDigit()).opacity(0.65) }; Spacer(minLength: 0) }
                            .padding(.horizontal, 13).frame(minHeight: 60).foregroundStyle(on ? Theme.ink : Theme.text).background(on ? Color.white : Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }.buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            Button { withAnimation(.easeOut(duration: 0.2)) { more.toggle() } } label: { HStack { Text(L("තව settings", "More settings")).font(.system(size: 15, weight: .medium)); Spacer(); Image(systemName: "chevron.down").rotationEffect(.degrees(more ? 180 : 0)) }.foregroundStyle(Theme.quiet).frame(minHeight: 44).contentShape(Rectangle()) }.accessibilityIdentifier("moreExport")
            if project.audios.contains(where: { !$0.isVoice && $0.role != .effect }) { VStack(alignment: .leading, spacing: 4) { Toggle(L("සින්දුව නැතුව export කරන්න", "Export without the song"), isOn: $silent).font(.system(size: 15, weight: .medium)).tint(Theme.accent); Text(L("TikTok එකේදී එතන තියෙන official sound එකම දාන්න. එතකොට mute වෙන්නේ නැහැ. Video එකේ පටන් ගන්න තැනට sound එක ගළපන්න.", "Then add the official sound inside TikTok, so the video isn't muted. Line the sound up with where your song starts.")).font(.system(size: 12)).foregroundStyle(Theme.quiet) } }
            if more {
                choice("Resolution", [720, 1080, 2160], options.height, { $0 == 2160 ? "4K" : "\($0)p" }) { options.height = $0; if !ExportOptions.supported($0, options.fps) { options.fps = 30 } }
                choice("Frame rate", ExportOptions.rates.filter { ExportOptions.supported(options.height, $0) }, options.fps, { "\($0)" }) { options.fps = $0 }
                choice("Quality", ExportOptions.Rate.allCases, options.rate, \.name) { options.rate = $0 }
                choice("Format", ExportOptions.Codec.allCases, options.codec, \.name) { options.codec = $0 }
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(L("දිග \(timecode(project.duration)), \(size) පමණ. Watermark එකක් නැහැ.", "\(timecode(project.duration)) long, about \(size). No watermark."))
                if (project.clips + project.overlays).contains(where: { $0.media.hdr == true }) { Text(L("HDR clips සාමාන්‍ය (SDR) පාට වලට හැරෙනවා.", "HDR clips are converted to standard (SDR) colour.")) }
                if small { Text(L("ඔයාගේ clips වලට වඩා ලොකු size එකක්. ඒකෙන් පැහැදිලි වෙන්නේ නැහැ.", "This is larger than your clips, so it won't look any sharper.")) }
            }.font(.subheadline).foregroundStyle(Theme.quiet)
        } }.scrollIndicators(.hidden)
        Button("Export") { if let d = try? JSONEncoder().encode(options) { UserDefaults.standard.set(d, forKey: "exportOptions") }; center.start(sent, options) }.buttonStyle(BigButton()).accessibilityIdentifier("runExport")
    }
    private var sent: Project { guard silent else { return project }; var p = project; p.audios.removeAll { !$0.isVoice && $0.role != .effect }; return p }
    private var size: String { ByteCountFormatter.string(fromByteCount: options.bytes(project), countStyle: .file) }
    private var small: Bool { let m = project.clips.map { min($0.media.width, $0.media.height) }.max() ?? 0; return m > 0 && options.height >= 2160 && m < 1400 }
    private func choice<T: Hashable>(_ t: String, _ all: [T], _ now: T, _ name: @escaping (T) -> String, _ set: @escaping (T) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t).font(.subheadline).foregroundStyle(Theme.quiet)
            HStack(spacing: 8) { ForEach(all, id: \.self) { v in Button { set(v) } label: { Text(name(v)).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 4).frame(maxWidth: .infinity, minHeight: 46).foregroundStyle(v == now ? Theme.ink : Theme.text).background(v == now ? Color.white : Theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous)) } } }
        }
    }
    private func save(_ u: URL) {
        Task {
            guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else { problem = L("Photos වලට save කරන්න අවසරය නැහැ. iPhone Settings → SwiftCut වලින් දෙන්න.", "SwiftCut can't add to Photos. Allow it in iPhone Settings → SwiftCut."); return }
            do { try await PHPhotoLibrary.shared().performChanges { PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: u, options: nil) }; saved = true } catch { problem = error.localizedDescription }
        }
    }
}
