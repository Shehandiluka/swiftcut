import AVFoundation
import UIKit

/// Makes small videos in code: the black strip under every project, and the pictures for the demo and the tests.
enum MediaFactory {
    private static let lock = NSLock()
    static func blank() throws -> URL {
        lock.lock(); defer { lock.unlock() }
        let u = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("blank-1.mov")
        if FileManager.default.fileExists(atPath: u.path) { return u }
        try video(u, size: CGSize(width: 64, height: 64), seconds: 1, fps: 30) { g, _ in g.setFillColor(UIColor.black.cgColor); g.fill(CGRect(x: 0, y: 0, width: 64, height: 64)) }
        return u
    }
    static func video(_ url: URL, size: CGSize, seconds: Double, fps: Int32, transform: CGAffineTransform = .identity, draw: (CGContext, Double) -> Void) throws {
        try? FileManager.default.removeItem(at: url)
        let w = try AVAssetWriter(outputURL: url, fileType: .mov)
        let i = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height)])
        i.transform = transform
        let a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA), kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height)])
        w.add(i)
        guard w.startWriting() else { throw w.error ?? CocoaError(.fileWriteUnknown) }
        w.startSession(atSourceTime: .zero)
        let n = Int(seconds * Double(fps))
        for f in 0..<n {
            while !i.isReadyForMoreMediaData { usleep(2000); if w.status == .failed { throw w.error ?? CocoaError(.fileWriteUnknown) } }
            var b: CVPixelBuffer?
            guard let pool = a.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &b) == kCVReturnSuccess, let b else { throw CocoaError(.fileWriteUnknown) }
            CVPixelBufferLockBaseAddress(b, [])
            if let g = CGContext(data: CVPixelBufferGetBaseAddress(b), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b), space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                draw(g, Double(f) / Double(fps))
            }
            CVPixelBufferUnlockBaseAddress(b, [])
            a.append(b, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: fps))
        }
        i.markAsFinished()
        w.endSession(atSourceTime: CMTime(value: CMTimeValue(n), timescale: fps))
        let done = DispatchSemaphore(value: 0)
        w.finishWriting { done.signal() }
        done.wait()
        guard w.status == .completed else { throw w.error ?? CocoaError(.fileWriteUnknown) }
    }
}

/// Small pictures for the timeline.
final class Thumbs {
    static let shared = Thumbs()
    private let cache: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.countLimit = 900; return c }()
    private let lock = NSLock()
    private var makers: [URL: AVAssetImageGenerator] = [:]

    func cached(_ url: URL, _ t: Double) -> UIImage? { cache.object(forKey: key(url, t)) }
    private func key(_ u: URL, _ t: Double) -> NSString { "\(u.lastPathComponent)@\(Int(t * 2))" as NSString }
    func image(_ url: URL, kind: MediaKind, at t: Double) async -> UIImage? {
        let k = key(url, t)
        if let c = cache.object(forKey: k) { return c }
        var made: UIImage?
        if kind == .photo {
            let opt: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 400]
            if let s = CGImageSourceCreateWithURL(url as CFURL, nil), let c = CGImageSourceCreateThumbnailAtIndex(s, 0, opt as CFDictionary) { made = UIImage(cgImage: c) }
        } else if let c = try? await maker(url).image(at: Builder.time(max(0, t))).image { made = UIImage(cgImage: c) }
        if let made { cache.setObject(made, forKey: k) }
        return made
    }
    private func maker(_ url: URL) -> AVAssetImageGenerator {
        lock.lock(); defer { lock.unlock() }
        if let g = makers[url] { return g }
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 240, height: 240)
        g.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600); g.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
        if makers.count > 30 { makers.removeAll() }
        makers[url] = g; return g
    }
}

/// Everything that listens to sound: waveforms, beats and where someone is speaking.
enum Listen {
    static let rate = 16000.0
    static func samples(_ url: URL) async throws -> [Float] {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return [] }
        let r = try AVAssetReader(asset: asset)
        let o = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
        r.add(o)
        guard r.startReading() else { throw r.error ?? CocoaError(.fileReadUnknown) }
        var out: [Float] = []
        while let s = o.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let b = CMSampleBufferGetDataBuffer(s) else { continue }
            let bytes = CMBlockBufferGetDataLength(b), n = bytes / 4, old = out.count
            out.append(contentsOf: repeatElement(0, count: n))
            out.withUnsafeMutableBytes { p in _ = CMBlockBufferCopyDataBytes(b, atOffset: 0, dataLength: n * 4, destination: p.baseAddress!.advanced(by: old * 4)) }
        }
        if r.status == .failed { throw r.error ?? CocoaError(.fileReadUnknown) }
        return out
    }
    static func levels(_ x: [Float], step: Int) -> [Float] {
        stride(from: 0, to: max(0, x.count - step + 1), by: step).map { i in
            var s: Float = 0; for j in i..<(i + step) { s += x[j] * x[j] }
            return (s / Float(step)).squareRoot()
        }
    }
    /// Peaks, 20 a second, 0...1.
    static func wave(_ x: [Float]) -> [Float] {
        let l = levels(x, step: Int(rate / 20)), top = max(l.max() ?? 1, 0.001)
        return l.map { $0 / top }
    }
    /// Beats: jumps in loudness, louder than their surroundings, at least a quarter of a second apart.
    static func beats(_ x: [Float]) -> [Double] {
        let hop = 256, l = levels(x, step: hop), dt = Double(hop) / rate
        guard l.count > 20 else { return [] }
        var rise = [Float](repeating: 0, count: l.count)
        for i in 2..<l.count { rise[i] = max(0, log10(l[i] + 0.002) - log10(l[i - 2] + 0.002)) }
        var out: [Double] = []
        for i in 3..<(l.count - 3) {
            let a = max(0, i - 30), b = min(l.count, i + 30)
            let mean = rise[a..<b].reduce(0, +) / Float(b - a)
            guard rise[i] > 0.12, rise[i] > mean * 2.2, rise[i] >= rise[(i - 3)...(i + 3)].max()! else { continue }
            let t = Double(i) * dt
            if let last = out.last, t - last < 0.25 { continue }
            out.append(t)
        }
        return out
    }
    struct Span: Equatable { var start: Double; var end: Double; var length: Double { end - start } }
    /// Where someone is speaking.
    static func speech(_ x: [Float]) -> [Span] {
        let dt = 0.03, l = levels(x, step: Int(rate * dt))
        guard !l.isEmpty else { return [] }
        let sorted = l.sorted(), floor = sorted[l.count / 10], loud = sorted[min(l.count - 1, l.count * 95 / 100)]
        guard loud > 0.004 else { return [] }
        let gate = max(0.003, min(floor * 2.5, loud * 0.35), loud * 0.07)
        var out: [Span] = []
        for (i, v) in l.enumerated() where v > gate {
            let t = Double(i) * dt
            if let last = out.last, t - last.end < 0.35 { out[out.count - 1].end = t + dt } else { out.append(Span(start: t, end: t + dt)) }
        }
        return out.filter { $0.length > 0.15 }.map { Span(start: max(0, $0.start - 0.04), end: $0.end + 0.06) }
    }
    static func wav(_ x: ArraySlice<Float>) -> Data {
        var d = Data()
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        let bytes = x.count * 2
        d.append(contentsOf: "RIFF".utf8); u32(36 + bytes); d.append(contentsOf: "WAVEfmt ".utf8); u32(16); u16(1); u16(1); u32(Int(rate)); u32(Int(rate) * 2); u16(2); u16(16)
        d.append(contentsOf: "data".utf8); u32(bytes)
        let pcm = x.map { Int16(max(-1, min(1, $0)) * 32767).littleEndian }
        pcm.withUnsafeBytes { d.append(contentsOf: $0) }
        return d
    }
}
