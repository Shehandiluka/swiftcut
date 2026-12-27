import AVKit
import Photos
import SwiftUI

struct ExportView: View {
    let project: Project
    @Environment(\.dismiss) private var dismiss
    @AppStorage("exportQuality") private var quality = Exporter.Quality.full
    @AppStorage("exportFps") private var fps = 30
    @State private var job: Task<Void, Never>?
    @State private var value = 0.0
    @State private var out: URL?
    @State private var saved = false
    @State private var problem: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack { Text(out == nil ? "Export" : L("වීඩියෝ එක ලෑස්තියි", "Your video is ready")).font(.system(size: 20, weight: .semibold)); Spacer(); Button { job?.cancel(); dismiss() } label: { Image(systemName: "xmark").frame(width: 40, height: 40) }.foregroundStyle(Theme.quiet).accessibilityLabel(L("වහන්න", "Close")) }
            if let out {
                VideoPlayer(player: AVPlayer(url: out)).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).frame(maxHeight: .infinity)
                Button(saved ? L("Photos වලට save වුණා", "Saved to Photos") : L("Photos වලට save කරන්න", "Save to Photos")) { save(out) }.buttonStyle(BigButton()).disabled(saved).accessibilityIdentifier("save")
                ShareLink(item: out) { Text("Share").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text).frame(maxWidth: .infinity, minHeight: 52).background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous)) }
            } else if job != nil {
                Spacer()
                VStack(spacing: 14) { Text("\(Int(value * 100))%").font(.system(size: 54, weight: .semibold).monospacedDigit()); ProgressView(value: value).tint(Theme.accent); Text(L("ඉවර වෙනකම් app එක වහන්න එපා", "Keep the app open until it's done")).font(.subheadline).foregroundStyle(Theme.quiet) }
                Spacer()
                Button(L("නවත්තන්න", "Cancel")) { job?.cancel() }.buttonStyle(BigButton(fill: Theme.raised, ink: Theme.text))
            } else {
                choice("Resolution", Exporter.Quality.allCases, quality, \.label) { quality = $0 }
                choice("Frame rate", [24, 30, 60], fps, { "\($0)" }) { fps = $0 }
                Text(L("දිග \(timecode(project.duration)). Watermark එකක් නැහැ.", "Length \(timecode(project.duration)). No watermark.")).font(.subheadline).foregroundStyle(Theme.quiet)
                Spacer()
                Button("Export") { run() }.buttonStyle(BigButton()).accessibilityIdentifier("runExport")
            }
        }.padding(20).background(Theme.base.ignoresSafeArea()).foregroundStyle(Theme.text).interactiveDismissDisabled(job != nil).errorAlert($problem)
            .onDisappear { job?.cancel(); UIApplication.shared.isIdleTimerDisabled = false; if let out { try? FileManager.default.removeItem(at: out) } }
    }
    private func choice<T: Hashable>(_ t: String, _ all: [T], _ now: T, _ name: @escaping (T) -> String, _ set: @escaping (T) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t).font(.subheadline).foregroundStyle(Theme.quiet)
            HStack(spacing: 8) { ForEach(all, id: \.self) { v in Button { set(v) } label: { Text(name(v)).font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 48).foregroundStyle(v == now ? Theme.ink : Theme.text).background(v == now ? Color.white : Theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous)) } } }
        }
    }
    private func run() {
        value = 0; UIApplication.shared.isIdleTimerDisabled = true
        job = Task {
            defer { job = nil; UIApplication.shared.isIdleTimerDisabled = false }
            do { out = try await Exporter.run(project, quality: quality, fps: fps) { v in Task { @MainActor in value = v } } } catch is CancellationError {} catch { problem = error.localizedDescription }
        }
    }
    private func save(_ u: URL) {
        Task {
            guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else { problem = L("Photos වලට save කරන්න අවසරය නැහැ. iPhone Settings → SwiftCut වලින් දෙන්න.", "SwiftCut can't add to Photos. Allow it in iPhone Settings → SwiftCut."); return }
            do { try await PHPhotoLibrary.shared().performChanges { PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: u, options: nil) }; saved = true } catch { problem = error.localizedDescription }
        }
    }
}
