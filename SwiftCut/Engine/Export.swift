import AVFoundation
import SwiftUI
import UIKit

struct ExportOptions: Codable, Equatable {
    enum Codec: String, Codable, CaseIterable { case h264, hevc; var name: String { self == .h264 ? "H.264" : "HEVC" } }
    enum Rate: String, Codable, CaseIterable { case small, recommended, high
        var name: String { self == .small ? L("කුඩා", "Small") : self == .recommended ? L("සාමාන්‍ය", "Recommended") : L("උසස්", "High") }
        var factor: Double { self == .small ? 0.5 : self == .recommended ? 1 : 1.9 }
    }
    var height = 1080
    var fps = 30
    var codec = Codec.h264
    var rate = Rate.recommended
    static let rates = [24, 25, 30, 60]
    var quality: Exporter.Quality { Exporter.Quality(rawValue: height) ?? .full }
    /// Bits a second for a canvas of this shape.
    func bits(_ a: Aspect) -> Int {
        let s = a.size, k = Double(height) / Double(min(s.width, s.height)), px = Double(s.width) * k * Double(s.height) * k
        return Int(px * Double(fps) * (codec == .hevc ? 0.115 : 0.19) * (fps == 60 ? 0.75 : 1) * rate.factor)
    }
    func bytes(_ p: Project) -> Int64 { Int64(p.duration * Double(bits(p.aspect) + 192_000) / 8) }
    /// 4K needs a phone that can encode it at that speed; asking for more would only fail at the end.
    static func supported(_ height: Int, _ fps: Int) -> Bool { height < 2160 || fps <= 30 || ProcessInfo.processInfo.physicalMemory > 5_000_000_000 }
    struct Preset: Identifiable { let id: String, icon: String, options: ExportOptions }
    static var presets: [Preset] { [
        .init(id: "TikTok · Reels", icon: "play.rectangle.on.rectangle", options: .init()),
        .init(id: "YouTube", icon: "play.tv", options: .init(height: 1080, fps: 60, codec: .h264, rate: .high)),
        .init(id: "WhatsApp", icon: "message", options: .init(height: 720, fps: 30, codec: .h264, rate: .small)),
        .init(id: "4K", icon: "sparkles.tv", options: .init(height: 2160, fps: 30, codec: .hevc, rate: .recommended))] }
}

extension Exporter {
    static func run(_ p: Project, _ o: ExportOptions, to out: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        try Space.need(o.bytes(p))
        let lost = ProjectFile.missing(p); guard lost.isEmpty else { throw Failure.missing(lost.count) }
        let built = try await Builder.build(p), v = built.video(p, width: CGFloat(o.height), fps: Int32(o.fps), best: true), size = v.renderSize
        try? FileManager.default.removeItem(at: out)
        let reader = try AVAssetReader(asset: built.composition), writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        reader.timeRange = CMTimeRange(start: .zero, duration: Builder.time(built.duration))
        let pictures = AVAssetReaderVideoCompositionOutput(videoTracks: try await built.composition.loadTracks(withMediaType: .video), videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)])
        pictures.videoComposition = v; pictures.alwaysCopiesSampleData = false; reader.add(pictures)
        var squeeze: [String: Any] = [AVVideoAverageBitRateKey: o.bits(p.aspect), AVVideoExpectedSourceFrameRateKey: o.fps, AVVideoMaxKeyFrameIntervalDurationKey: 2]
        if o.codec == .h264 { squeeze[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
        let colour: [String: Any] = [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]
        let film = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: o.codec == .hevc ? AVVideoCodecType.hevc : AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height), AVVideoColorPropertiesKey: colour, AVVideoCompressionPropertiesKey: squeeze])
        film.expectsMediaDataInRealTime = false; writer.add(film)
        let heard = try await built.composition.loadTracks(withMediaType: .audio)
        var sound: (AVAssetReaderAudioMixOutput, AVAssetWriterInput)?
        if !heard.isEmpty {
            let a = AVAssetReaderAudioMixOutput(audioTracks: heard, audioSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
            a.audioMix = built.mix; a.audioTimePitchAlgorithm = .spectral; a.alwaysCopiesSampleData = false; reader.add(a)
            let i = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000])
            i.expectsMediaDataInRealTime = false; writer.add(i); sound = (a, i)
        }
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadUnknown) }
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        let stop = Flag(), total = max(0.1, built.duration)
        await withTaskCancellationHandler {
            await withTaskGroup(of: Void.self) { g in
                g.addTask { await pump(film, pictures, stop) { t in progress(min(0.99, t / total)) } }
                if let s = sound { g.addTask { await pump(s.1, s.0, stop) { _ in } } }
            }
        } onCancel: { stop.raise() }
        if stop.up { reader.cancelReading(); writer.cancelWriting(); try? FileManager.default.removeItem(at: out); throw CancellationError() }
        if reader.status == .failed { let e = reader.error; writer.cancelWriting(); try? FileManager.default.removeItem(at: out); throw e ?? CocoaError(.fileReadUnknown) }
        writer.endSession(atSourceTime: Builder.time(built.duration)); await writer.finishWriting()
        guard writer.status == .completed else { try? FileManager.default.removeItem(at: out); throw writer.error ?? CocoaError(.fileWriteUnknown) }
        // The finished file is opened again: a file that can't be played is a failure, whatever the writer says.
        let made = AVURLAsset(url: out), len = try await made.load(.duration).seconds
        guard try await !made.loadTracks(withMediaType: .video).isEmpty, abs(len - built.duration) < max(0.5, built.duration * 0.02) else { throw CocoaError(.fileWriteUnknown) }
        progress(1)
    }
    enum Failure: LocalizedError { case missing(Int)
        var errorDescription: String? { if case .missing(let n) = self { return L("Project එකේ files \(n)ක් නැති වෙලා. ඒ clips replace කරලා ආයෙ export කරන්න.", "\(n) of this project's files are missing. Replace those clips and export again.") }; return nil }
    }
    private final class Flag: @unchecked Sendable { private let l = NSLock(); private var v = false; var up: Bool { l.withLock { v } }; func raise() { l.withLock { v = true } } }
    private static func pump(_ i: AVAssetWriterInput, _ o: AVAssetReaderOutput, _ stop: Flag, _ tell: @escaping (Double) -> Void) async {
        let q = DispatchQueue(label: "swiftcut.export"); let over = Flag()
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            i.requestMediaDataWhenReady(on: q) {
                while i.isReadyForMoreMediaData {
                    if over.up { return }
                    if !stop.up, let s = o.copyNextSampleBuffer(), i.append(s) { tell(CMSampleBufferGetPresentationTimeStamp(s).seconds); continue }
                    over.raise(); i.markAsFinished(); c.resume(); return
                }
            }
        }
    }
}

/// Runs exports, keeps what they made, and remembers one that was cut off.
///
/// iOS doesn't let an iPhone app use the graphics chip in the background, and every frame here is drawn on it. So an export that is left gets the
/// short time iOS allows; if that runs out it is stopped cleanly, and starting it again is one tap.
@MainActor final class ExportCenter: ObservableObject {
    static let shared = ExportCenter()
    struct Record: Codable, Identifiable, Equatable { var id = UUID(); var project: UUID; var name: String; var at = Date(); var options: ExportOptions; var seconds: Double; var bytes: Int64; var file: String }
    struct Unfinished: Codable, Equatable { var project: UUID; var name: String; var options: ExportOptions }
    enum State: Equatable { case idle, running(Double), done(Record), failed(String), cut }
    @Published private(set) var state = State.idle
    @Published private(set) var history: [Record] = []
    @Published private(set) var unfinished: Unfinished?
    private var job: Task<Void, Never>?, grace = UIBackgroundTaskIdentifier.invalid, left = false

    private static let home: URL = { let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Exports", isDirectory: true); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); return d }()
    static func url(_ r: Record) -> URL { home.appendingPathComponent(Store.safeName(r.file)) }
    static func here(_ r: Record) -> Bool { FileManager.default.fileExists(atPath: url(r).path) }
    init() {
        if let d = try? Data(contentsOf: ExportCenter.home.appendingPathComponent("history.json")) { history = (try? ProjectFile.decoder.decode([Record].self, from: d)) ?? [] }
        if let d = try? Data(contentsOf: ExportCenter.home.appendingPathComponent("unfinished.json")) { unfinished = try? ProjectFile.decoder.decode(Unfinished.self, from: d) }
        let c = NotificationCenter.default
        c.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { ExportCenter.shared.leaving() } }
        c.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { ExportCenter.shared.back() } }
    }
    var busy: Bool { if case .running = state { return true }; return false }
    func start(_ p: Project, _ o: ExportOptions) {
        guard !busy else { return }
        state = .running(0); left = false; UIApplication.shared.isIdleTimerDisabled = true
        note(Unfinished(project: p.id, name: p.name, options: o))
        let clean = p.name.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined().trimmingCharacters(in: .whitespaces), f = DateFormatter(); f.dateFormat = "MMdd-HHmmss"; f.locale = Locale(identifier: "en_US_POSIX")
        var r = Record(project: p.id, name: p.name, options: o, seconds: p.duration, bytes: 0, file: (clean.isEmpty ? "SwiftCut" : String(clean.prefix(40))) + " " + f.string(from: Date()) + ".mp4")
        let out = ExportCenter.url(r)
        job = Task {
            do {
                try await Exporter.run(p, o, to: out) { v in Task { @MainActor in if case .running = ExportCenter.shared.state { ExportCenter.shared.state = .running(v) } } }
                r.bytes = Space.size(of: out); history.insert(r, at: 0); keep(); note(nil); state = .done(r); Diagnostics.shared.count("export.ok")
            } catch is CancellationError {
                if left { state = .cut; Diagnostics.shared.count("export.cut") } else { note(nil); state = .idle }
            } catch { state = .failed(error.localizedDescription); if !(error is Exporter.Failure) { Diagnostics.shared.count("export.failed") } }
            UIApplication.shared.isIdleTimerDisabled = false; end(); job = nil
        }
    }
    func cancel() { left = false; job?.cancel() }
    func reset() { if !busy { state = .idle } }
    func forgetUnfinished() { note(nil); if state == .cut { state = .idle } }
    func remove(_ r: Record) { try? FileManager.default.removeItem(at: ExportCenter.url(r)); history.removeAll { $0.id == r.id }; keep() }
    /// The finished files, not the list of them.
    func clearFiles() { for r in history { try? FileManager.default.removeItem(at: ExportCenter.url(r)) }; objectWillChange.send() }
    static var used: Int64 { Space.size(of: home) }

    private func leaving() {
        guard busy else { return }
        grace = UIApplication.shared.beginBackgroundTask(withName: "export") { MainActor.assumeIsolated { let e = ExportCenter.shared; e.left = true; e.job?.cancel(); e.end() } }
    }
    private func back() { end() }
    private func end() { if grace != .invalid { UIApplication.shared.endBackgroundTask(grace); grace = .invalid } }
    private func note(_ u: Unfinished?) {
        unfinished = u; let f = ExportCenter.home.appendingPathComponent("unfinished.json")
        if let u, let d = try? ProjectFile.encoder.encode(u) { try? d.write(to: f, options: .atomic) } else { try? FileManager.default.removeItem(at: f) }
    }
    /// The newest five videos stay on the phone, up to two gigabytes; the list itself goes back fifty.
    private func keep() {
        history = Array(history.prefix(50)); var sum: Int64 = 0
        for (i, r) in history.enumerated() { sum += r.bytes; if i >= 5 || (i > 0 && sum > 2_000_000_000) { try? FileManager.default.removeItem(at: ExportCenter.url(r)) } }
        if let d = try? ProjectFile.encoder.encode(history) { try? d.write(to: ExportCenter.home.appendingPathComponent("history.json"), options: .atomic) }
    }
}
