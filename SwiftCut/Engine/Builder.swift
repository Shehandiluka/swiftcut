import AVFoundation
import CoreImage

/// Turns a project into something AVFoundation can play and export.
struct Built {
    let composition: AVComposition
    let mix: AVAudioMix
    let duration: Double
    fileprivate let tracks: [UUID: (CMPersistentTrackID, CGAffineTransform)]

    /// Pictures only: used while a slider moves, when the media itself hasn't changed.
    func video(_ p: Project, width: CGFloat, fps: Int32, best: Bool = false) -> AVVideoComposition {
        let full = p.aspect.size, s = width / min(full.width, full.height)
        func even(_ v: CGFloat) -> CGFloat { (v * s / 2).rounded() * 2 }
        func layer(_ c: Clip, _ start: Double, _ into: Transition?, _ out: Transition?) -> Scene.Layer {
            let t = tracks[c.id]
            return Scene.Layer(clip: c, start: start, length: c.duration, track: t?.0, orient: t?.1 ?? .identity,
                               photo: c.media.kind == .photo ? Store.url(p.id, c.media.file) : nil, lut: c.pro.grade.lut.map { Store.url(p.id, $0) }, stab: c.stab.map { Store.url(p.id, $0.file) }, into: into, out: out)
        }
        let main = p.shows(.main) ? p.layout.map { layer($0.clip, $0.start, $0.into, $0.out) } : []
        let over = p.shows(.overlay) ? p.overlays.map { layer($0, $0.start, nil, nil) } : []
        let scene = Scene(main: main, overlays: over, texts: p.shows(.text) ? p.texts : [], effects: p.shows(.effect) ? p.effects : [], background: p.background, best: best)
        if !best { scene.warm(min(even(full.width), even(full.height))) }

        var cuts = Set<CMTimeValue>([0, Builder.time(duration).value])
        for l in main + over { cuts.insert(Builder.time(l.start).value); cuts.insert(Builder.time(l.end).value) }
        let edges = cuts.filter { $0 >= 0 && $0 <= Builder.time(duration).value }.sorted()
        var list: [Instruction] = []
        for i in 1..<max(1, edges.count) {
            let a = CMTime(value: edges[i - 1], timescale: Builder.scale), b = CMTime(value: edges[i], timescale: Builder.scale)
            let mid = (a.seconds + b.seconds) / 2
            let ids = (main + over).filter { $0.on(mid) }.compactMap(\.track)
            list.append(Instruction(range: CMTimeRange(start: a, end: b), tracks: Array(Set(ids)), scene: scene))
        }
        let v = AVMutableVideoComposition()
        v.customVideoCompositorClass = Compositor.self
        v.instructions = list
        v.renderSize = CGSize(width: even(full.width), height: even(full.height))
        v.frameDuration = CMTime(value: 1, timescale: fps)
        v.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        v.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        v.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        return v
    }
}

enum Builder {
    static let scale: CMTimeScale = 6000
    static func time(_ s: Double) -> CMTime { CMTime(value: CMTimeValue((s * Double(scale)).rounded()), timescale: scale) }

    private struct Source { var video: AVAssetTrack?; var audio: AVAssetTrack?; var orient: CGAffineTransform; var videoRange: CMTimeRange; var audioRange: CMTimeRange }
    private actor Cache {
        private var spoken: [URL: [Listen.Span]] = [:]
        func talk(_ u: URL) async -> [Listen.Span] {
            if let s = spoken[u] { return s }
            let s = (try? await Listen.speech(u)) ?? []; spoken[u] = s; return s
        }
        private var known: [URL: (AVURLAsset, Source)] = [:]
        func source(_ url: URL) async throws -> Source {
            if let k = known[url] { return k.1 }
            let a = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            let v = try await a.loadTracks(withMediaType: .video).first, s = try await a.loadTracks(withMediaType: .audio).first
            let src = Source(video: v, audio: s, orient: try await v?.load(.preferredTransform) ?? .identity,
                             videoRange: try await v?.load(.timeRange) ?? .zero, audioRange: try await s?.load(.timeRange) ?? .zero)
            if known.count > 60 { known.removeAll() }
            known[url] = (a, src); return src
        }
    }
    private static let cache = Cache()

    /// One lane of the composition: things are only ever added at its end.
    private final class Lane {
        let track: AVMutableCompositionTrack
        let level = AVMutableAudioMixInputParameters()
        var end = CMTime.zero
        init?(_ c: AVMutableComposition, _ type: AVMediaType) {
            guard let t = c.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid) else { return nil }
            track = t; level.trackID = t.trackID
        }
        func add(_ src: AVAssetTrack, _ available: CMTimeRange, clip: Clip, at start: Double) throws {
            var used = clip.sourceStart, at = start
            for p in clip.pieces {
                let from = Builder.time(at), to = Builder.time(at + p.length)
                try add(src, available, from: used, length: p.source, start: from, end: to)
                used += p.source; at += p.length
            }
        }
        func add(_ src: AVAssetTrack, _ available: CMTimeRange, from: Double, length: Double, start: CMTime, end stop: CMTime) throws {
            guard stop > start else { return }
            if start > end { track.insertEmptyTimeRange(CMTimeRange(start: end, end: start)); end = start }
            let begin = stop > end ? CMTimeMaximum(start, end) : start
            guard stop > begin else { return }
            let want = CMTimeRange(start: available.start + Builder.time(from), duration: Builder.time(length))
            let got = want.intersection(available)
            guard got.duration > .zero else { return }      // the lane stays short; the next add fills the gap
            try track.insertTimeRange(got, of: src, at: begin)
            let target = stop - begin
            if got.duration != target { track.scaleTimeRange(CMTimeRange(start: begin, duration: got.duration), toDuration: target) }
            end = stop
        }
    }

    static func build(_ p: Project) async throws -> Built {
        let comp = AVMutableComposition()
        let duration = max(p.duration, 0.1)
        var tracks: [UUID: (CMPersistentTrackID, CGAffineTransform)] = [:]
        var levels: [AVMutableAudioMixInputParameters] = []

        // A plain black strip under everything gives photos, texts and gaps a video track to be drawn on.
        let blank = try await cache.source(try MediaFactory.blank())
        if let v = blank.video, let base = Lane(comp, .video) {
            try base.add(v, blank.videoRange, from: 0, length: blank.videoRange.duration.seconds, start: .zero, end: time(duration))
        }

        // Where someone speaks, on the timeline: music makes room for it.
        var talk: [Listen.Span] = []
        if p.duck != nil, p.audios.contains(where: { !$0.isVoice }) {
            for (c, s) in p.layout.map({ ($0.clip, $0.start) }) + p.overlays.map({ ($0, $0.start) }) where c.media.kind == .video && c.media.hasAudio && c.volume > 0.02 {
                let rate = c.duration / max(0.001, c.sourceDuration)
                for x in await cache.talk(Store.url(p.id, c.sound?.file ?? c.media.file)) where x.end > c.sourceStart && x.start < c.sourceStart + c.sourceDuration {
                    talk.append(.init(start: s + max(0, x.start - c.sourceStart) * rate, end: s + min(c.sourceDuration, x.end - c.sourceStart) * rate))
                }
            }
            for a in p.audios where a.isVoice && a.volume > 0.02 {
                for x in await cache.talk(Store.url(p.id, a.sound?.file ?? a.file)) where x.end > a.sourceStart && x.start < a.sourceStart + a.duration { talk.append(.init(start: a.start + max(0, x.start - a.sourceStart), end: a.start + min(a.duration, x.end - a.sourceStart))) }
            }
        }

        // Neighbouring clips go on alternate lanes so that they can overlap during a transition.
        var video: [Lane] = [], sound: [Lane] = []
        for (i, item) in p.layout.enumerated() where item.clip.media.kind == .video && p.shows(.main) {
            let c = item.clip, src = try await cache.source(Store.url(p.id, c.media.file))
            if video.isEmpty { video = (0..<2).compactMap { _ in Lane(comp, .video) } }
            if let v = src.video, video.count == 2 {
                try video[i % 2].add(v, src.videoRange, clip: c, at: item.start)
                tracks[c.id] = (video[i % 2].track.trackID, src.orient)
            }
            let heard = c.sound == nil ? src : try await cache.source(Store.url(p.id, c.sound!.file))
            if let a = heard.audio {
                if sound.isEmpty { sound = (0..<2).compactMap { _ in Lane(comp, .audio) }; levels += sound.map(\.level) }
                guard sound.count == 2 else { continue }
                let lane = sound[i % 2]
                try lane.add(a, heard.audioRange, clip: c, at: item.start)
                ramp(lane.level, start: item.start, length: c.duration, volume: c.volume, keys: c.volumeKeys, fadeIn: item.into?.duration ?? 0, fadeOut: item.out?.duration ?? 0)
            }
        }
        for row in Project.lanes(p.overlays.filter { $0.media.kind == .video && p.shows(.overlay) }, start: \.start, end: { $0.start + $0.duration }) {
            var v: Lane?, s: Lane?
            for c in row {
                let src = try await cache.source(Store.url(p.id, c.media.file))
                if let t = src.video {
                    if v == nil { v = Lane(comp, .video) }
                    if let v { try v.add(t, src.videoRange, clip: c, at: c.start); tracks[c.id] = (v.track.trackID, src.orient) }
                }
                let heard = c.sound == nil ? src : try await cache.source(Store.url(p.id, c.sound!.file))
                if let t = heard.audio {
                    if s == nil { s = Lane(comp, .audio); if let s { levels.append(s.level) } }
                    if let s { try s.add(t, heard.audioRange, clip: c, at: c.start); ramp(s.level, start: c.start, length: c.duration, volume: c.volume, keys: c.volumeKeys, fadeIn: 0, fadeOut: 0) }
                }
            }
        }
        for row in Project.lanes(p.shows(.audio) ? p.audios : [], start: \.start, end: \.end) {
            guard let lane = Lane(comp, .audio) else { continue }
            levels.append(lane.level)
            for a in row where a.start < duration {
                let src = try await cache.source(Store.url(p.id, a.sound?.file ?? a.file))
                guard let t = src.audio else { continue }
                let len = min(a.duration, duration - a.start)
                try lane.add(t, src.audioRange, from: a.sourceStart, length: len, start: time(a.start), end: time(a.start + len))
                if let d = p.duck, !a.isVoice, !talk.isEmpty {
                    lay(AudioWork.envelope(start: a.start, length: len, volume: a.volume, fadeIn: a.fadeIn, fadeOut: a.fadeOut, talk: talk, dip: 1 - d, keys: a.volumeKeys), on: lane.level)
                } else { ramp(lane.level, start: a.start, length: len, volume: a.volume, keys: a.volumeKeys, fadeIn: a.fadeIn, fadeOut: a.fadeOut) }
            }
        }
        let mix = AVMutableAudioMix(); mix.inputParameters = levels
        return Built(composition: comp, mix: mix, duration: duration, tracks: tracks)
    }

    private static func lay(_ e: [(t: Double, v: Double)], on l: AVMutableAudioMixInputParameters) {
        for (x, y) in zip(e, e.dropFirst()) where time(y.t) > time(x.t) { l.setVolumeRamp(fromStartVolume: Float(x.v), toEndVolume: Float(y.v), timeRange: CMTimeRange(start: time(x.t), end: time(y.t))) }
    }
    private static func ramp(_ l: AVMutableAudioMixInputParameters, start: Double, length: Double, volume: Double, keys: [Level]? = nil, fadeIn: Double, fadeOut: Double) {
        if let k = keys, !k.isEmpty { lay(AudioWork.envelope(start: start, length: length, volume: volume, fadeIn: fadeIn, fadeOut: fadeOut, talk: [], dip: 1, keys: k), on: l); return }
        let v = Float(volume), i = min(fadeIn, length / 2), o = min(fadeOut, length / 2)
        if i > 0.01 { l.setVolumeRamp(fromStartVolume: 0, toEndVolume: v, timeRange: CMTimeRange(start: time(start), end: time(start + i))) } else { l.setVolume(v, at: time(start)) }
        if o > 0.01 { l.setVolumeRamp(fromStartVolume: v, toEndVolume: 0, timeRange: CMTimeRange(start: time(start + length - o), end: time(start + length))) }
    }
}

enum Exporter {
    enum Quality: Int, CaseIterable, Identifiable {
        case hd = 720, full = 1080, ultra = 2160
        var id: Int { rawValue }
        var label: String { self == .hd ? "720p" : self == .full ? "1080p" : "4K" }
    }
    /// Writes the finished video and returns where it is.
    static func run(_ p: Project, quality: Quality, fps: Int, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let built = try await Builder.build(p)
        let preset = quality == .ultra ? AVAssetExportPresetHEVCHighestQuality : AVAssetExportPresetHighestQuality
        guard let ex = AVAssetExportSession(asset: built.composition, presetName: preset) else { throw CocoaError(.fileWriteUnknown) }
        let name = p.name.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined()
        let out = FileManager.default.temporaryDirectory.appendingPathComponent((name.isEmpty ? "SwiftCut" : name) + ".mp4")
        try? FileManager.default.removeItem(at: out)
        ex.outputURL = out; ex.outputFileType = .mp4
        ex.videoComposition = built.video(p, width: CGFloat(quality.rawValue), fps: Int32(fps), best: true)
        ex.audioMix = built.mix; ex.audioTimePitchAlgorithm = .spectral
        ex.shouldOptimizeForNetworkUse = true
        ex.timeRange = CMTimeRange(start: .zero, duration: Builder.time(built.duration))
        let watch = Task { while !Task.isCancelled { progress(Double(ex.progress)); try? await Task.sleep(nanoseconds: 200_000_000) } }
        defer { watch.cancel() }
        await withTaskCancellationHandler { await ex.export() } onCancel: { ex.cancelExport() }
        if ex.status == .cancelled { throw CancellationError() }
        guard ex.status == .completed else { throw ex.error ?? CocoaError(.fileWriteUnknown) }
        return out
    }
    /// All the sound of the project as one file, for captions. Nil when there is nothing to hear: a sound file can't be made out of no sound.
    static func sound(_ p: Project, voiceOnly: Bool) async throws -> URL? {
        var q = p; q.texts = []
        if voiceOnly { q.audios = p.audios.filter { $0.isVoice } }
        let built = try await Builder.build(q)
        // Only the lanes that hold something, and no pictures.
        guard let c = built.composition.mutableCopy() as? AVMutableComposition else { throw CocoaError(.fileWriteUnknown) }
        for t in c.tracks where t.mediaType != .audio || !t.segments.contains(where: { !$0.isEmpty }) { c.removeTrack(t) }
        guard !c.tracks.isEmpty else { return nil }
        let left = Set(c.tracks.map(\.trackID)), mix = AVMutableAudioMix(); mix.inputParameters = built.mix.inputParameters.filter { left.contains($0.trackID) }
        guard let ex = AVAssetExportSession(asset: c, presetName: AVAssetExportPresetAppleM4A) else { throw CocoaError(.fileWriteUnknown) }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        ex.outputURL = out; ex.outputFileType = .m4a; ex.audioMix = mix
        await ex.export()
        guard ex.status == .completed else { throw ex.error ?? CocoaError(.fileWriteUnknown) }
        return out
    }
}
enum Voice { static let name = "voice" }
