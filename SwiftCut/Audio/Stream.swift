import AVFoundation
import CryptoKit

extension Listen {
    /// Reads a sound in small blocks, so its length doesn't matter to memory. One channel, 32-bit samples.
    static func stream(_ url: URL, rate: Double = Listen.rate, from: Double = 0, length: Double? = nil, _ each: ([Float]) throws -> Void) async throws {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return }
        let r = try AVAssetReader(asset: asset)
        if from > 0 || length != nil {
            let start = CMTime(seconds: max(0, from), preferredTimescale: 48000)
            r.timeRange = CMTimeRange(start: start, duration: length.map { CMTime(seconds: max(0.01, $0), preferredTimescale: 48000) } ?? .positiveInfinity)
        }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]
        let o = AVAssetReaderTrackOutput(track: track, outputSettings: settings); o.alwaysCopiesSampleData = false
        r.add(o); guard r.startReading() else { throw r.error ?? CocoaError(.fileReadUnknown) }
        defer { r.cancelReading() }
        while let s = o.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let b = CMSampleBufferGetDataBuffer(s) else { continue }
            let n = CMBlockBufferGetDataLength(b) / 4; guard n > 0 else { continue }
            var x = [Float](repeating: 0, count: n)
            x.withUnsafeMutableBytes { p in _ = CMBlockBufferCopyDataBytes(b, atOffset: 0, dataLength: n * 4, destination: p.baseAddress!) }
            try each(x)
        }
        if r.status == .failed { throw r.error ?? CocoaError(.fileReadUnknown) }
    }
    static func samples(_ url: URL, from: Double, length: Double) async throws -> [Float] {
        var out: [Float] = []; out.reserveCapacity(Int(min(length, 600) * rate)); try await stream(url, from: from, length: length) { out += $0 }; return out
    }
    /// Loudness of each `step` samples, without ever holding the sound itself.
    static func levels(_ url: URL, step: Int, from: Double = 0, length: Double? = nil) async throws -> [Float] {
        var out: [Float] = [], sum: Float = 0, n = 0
        try await stream(url, from: from, length: length) { x in
            for v in x { sum += v * v; n += 1; if n == step { out.append((sum / Float(step)).squareRoot()); sum = 0; n = 0 } }
        }
        return out
    }
    static let speechStep = Int(rate * 0.03)
    static func speech(_ url: URL, from: Double = 0, length: Double? = nil) async throws -> [Span] { speech(levels: try await levels(url, step: speechStep, from: from, length: length)) }
    static func wave(_ url: URL) async throws -> [Float] { let l = try await levels(url, step: Int(rate / 20)), top = max(l.max() ?? 1, 0.001); return l.map { $0 / top } }
}

enum Fingerprint {
    /// SHA-256 of a file, read a megabyte at a time.
    static func file(_ u: URL) throws -> String {
        let h = try FileHandle(forReadingFrom: u); defer { try? h.close() }
        var s = SHA256()
        while let d = try h.read(upToCount: 1 << 20), !d.isEmpty { s.update(data: d) }
        return s.finalize().map { String(format: "%02x", $0) }.joined()
    }
    static func data(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
}
