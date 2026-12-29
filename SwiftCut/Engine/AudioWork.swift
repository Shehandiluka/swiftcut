import Accelerate
import AVFoundation

/// Noise removal and voice effects. Both write a new file beside the original, so they can always be undone.
enum AudioWork {
    enum Failure: LocalizedError { case long, engine
        var errorDescription: String? { self == .long ? L("පැය 3කට වඩා දිග සද්ද මේකට දිග වැඩියි. Clip එක split කරලා බලන්න.", "Sounds over three hours are too long for this. Split the clip first.") : L("සද්දය process කරන්න බැරි වුණා.", "The sound couldn't be processed.") }
    }
    static let rate = 44100.0

    /// Works through the sound in blocks, so an hour takes no more memory than a minute.
    static func run(_ src: URL, to out: URL, noise: Double, fx: VoiceFx) async throws {
        let asset = AVURLAsset(url: src)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw Store.ImportError.unreadable }
        let length = try await asset.load(.duration).seconds
        guard length < 3 * 3600 else { throw Failure.long }
        try Space.need(Int64(length * rate * 4))
        let tint = fx != .none, first = tint ? out.deletingPathExtension().appendingPathExtension("part.caf") : out
        defer { if tint { try? FileManager.default.removeItem(at: first) } }
        do {
            let clean = noise > 0 ? try await learn(asset, track, frames: Int(length * rate), amount: noise) : []
            let robots = fx == .robot ? [Robot(), Robot()] : [], file = try writer(first)
            var total = 0
            try await read(asset, track) { l, r in
                total += l.count; var ch = [l, r]
                for c in 0..<2 { if !clean.isEmpty { ch[c] = clean[c].feed(ch[c]) }; if !robots.isEmpty { ch[c] = robots[c].feed(ch[c]) } }
                try write(ch, file)
            }
            guard total > 0 else { throw Store.ImportError.unreadable }
            if !clean.isEmpty { var ch = clean.map { $0.finish(total) }; if !robots.isEmpty { for c in 0..<2 { ch[c] = robots[c].feed(ch[c]) } }; try write(ch, file) }
        }
        if tint { try colour(first, to: out, fx) }
    }

    private static func read(_ asset: AVURLAsset, _ track: AVAssetTrack, _ each: ([Float], [Float]) throws -> Void) async throws {
        let r = try AVAssetReader(asset: asset)
        let o = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
        r.add(o); guard r.startReading() else { throw r.error ?? Store.ImportError.unreadable }
        defer { r.cancelReading() }
        while let s = o.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let b = CMSampleBufferGetDataBuffer(s) else { continue }
            let n = CMBlockBufferGetDataLength(b) / 4; var t = [Float](repeating: 0, count: n)
            t.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(b, atOffset: 0, dataLength: n * 4, destination: $0.baseAddress!) }
            var l = [Float](repeating: 0, count: n / 2), ri = l
            for i in 0..<(n / 2) { l[i] = t[2 * i]; ri[i] = t[2 * i + 1] }
            try each(l, ri)
        }
        if r.status == .failed { throw r.error ?? Store.ImportError.unreadable }
    }
    private static func writer(_ u: URL) throws -> AVAudioFile {
        // Lossless, because every pass of a lossy format would add its own noise and a little delay.
        try AVAudioFile(forWriting: u, settings: [AVFormatIDKey: kAudioFormatAppleLossless, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2, AVEncoderBitDepthHintKey: 16], commonFormat: .pcmFormatFloat32, interleaved: false)
    }
    private static func write(_ ch: [[Float]], _ f: AVAudioFile) throws {
        let n = ch[0].count; var at = 0
        while at < n {
            let k = min(32768, n - at)
            guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(k)), let d = b.floatChannelData else { throw Failure.engine }
            b.frameLength = AVAudioFrameCount(k)
            for c in 0..<2 { for i in 0..<k { d[c][i] = max(-1, min(1, ch[c][at + i])) } }
            try f.write(from: b); at += k
        }
    }

    /// Learns the steady noise from the quietest moments of each frequency. About 1,200 places are looked at, however long the sound is.
    private static func learn(_ asset: AVURLAsset, _ track: AVAssetTrack, frames: Int, amount: Double) async throws -> [Denoiser] {
        let a = [Noise(every: max(1, frames / Denoiser.hop / 1200)), Noise(every: max(1, frames / Denoiser.hop / 1200))]
        try await read(asset, track) { l, r in a[0].feed(l); a[1].feed(r) }
        return a.map { Denoiser(floor: $0.floor(), amount: amount) }
    }
    /// The same thing for a sound that is already in memory.
    static func clean(_ x: [Float], amount: Double) -> [Float] {
        guard x.count > Denoiser.size * 4 else { return x }
        let n = Noise(every: max(1, x.count / Denoiser.hop / 1200)); n.feed(x)
        let d = Denoiser(floor: n.floor(), amount: amount), a = d.feed(x); return a + d.finish(x.count)
    }
    fileprivate final class Fourier {
        let setup = vDSP_create_fftsetup(10, FFTRadix(kFFTRadix2))!
        let win = (0..<Denoiser.size).map { Float(sin(Double.pi * (Double($0) + 0.5) / Double(Denoiser.size))) }
        var re = [Float](repeating: 0, count: Denoiser.size / 2), im = [Float](repeating: 0, count: Denoiser.size / 2)
        deinit { vDSP_destroy_fftsetup(setup) }
        func run(_ way: Int) { re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { m in var s = DSPSplitComplex(realp: r.baseAddress!, imagp: m.baseAddress!); vDSP_fft_zrip(setup, &s, 1, 10, FFTDirection(way)) } } }
        func forward(_ x: [Float], _ at: Int) { for i in 0..<(Denoiser.size / 2) { re[i] = x[at + 2 * i] * win[2 * i]; im[i] = x[at + 2 * i + 1] * win[2 * i + 1] }; run(Int(FFT_FORWARD)) }
        func size(_ k: Int) -> Float { k == 0 ? abs(re[0]) : (re[k] * re[k] + im[k] * im[k]).squareRoot() }
    }
    fileprivate final class Noise {
        private let f = Fourier(), every: Int; private var pend: [Float] = [], n = 0, seen = [[Float]](repeating: [], count: Denoiser.size / 2)
        init(every: Int) { self.every = every }
        func feed(_ x: [Float]) {
            pend += x; var at = 0
            while pend.count - at >= Denoiser.size { if n % every == 0 { f.forward(pend, at); for k in seen.indices { seen[k].append(f.size(k)) } }; n += 1; at += Denoiser.hop }
            pend.removeFirst(at)
        }
        func floor() -> [Float] { seen.map { v in let s = v.sorted(); return s.isEmpty ? 0 : s[s.count / 7] } }
    }
    /// Turns down whatever doesn't rise above the noise. Give it the sound piece by piece; it gives back as much as is ready.
    fileprivate final class Denoiser {
        static let size = 1024, hop = 256
        private let f = Fourier(), floor: [Float], over: Float, least: Float
        private var pend: [Float] = [], sum = [Float](repeating: 0, count: size), gain = [Float](repeating: 1, count: size / 2), g = [Float](repeating: 1, count: size / 2), given = 0
        init(floor: [Float], amount: Double) { let a = Float(amount); self.floor = floor; over = 1.6 + 2.2 * a; least = max(0.04, 1 - 0.95 * a) }
        func feed(_ x: [Float]) -> [Float] {
            pend += x; var at = 0, out: [Float] = []; let half = Denoiser.size / 2
            while pend.count - at >= Denoiser.size {
                f.forward(pend, at)
                for k in 0..<half { let m = f.size(k); g[k] = max(least, min(1, (m - floor[k] * over) / max(m, 1e-9) * 1.25)) }
                for k in 0..<half {
                    let near = (g[max(0, k - 1)] + 2 * g[k] + g[min(half - 1, k + 1)]) / 4
                    gain[k] = near > gain[k] ? near * 0.7 + gain[k] * 0.3 : near * 0.25 + gain[k] * 0.75      // opens fast, closes gently
                    f.re[k] *= gain[k]; f.im[k] *= gain[k]
                }
                f.run(Int(FFT_INVERSE))
                let k = 1 / Float(2 * Denoiser.size) / 2                  // the transform's own scale, then the fourfold overlap
                for i in 0..<half { sum[2 * i] += f.re[i] * f.win[2 * i] * k; sum[2 * i + 1] += f.im[i] * f.win[2 * i + 1] * k }
                out += sum[0..<Denoiser.hop]; sum.removeFirst(Denoiser.hop); sum += [Float](repeating: 0, count: Denoiser.hop); at += Denoiser.hop
            }
            pend.removeFirst(at); given += out.count; return out
        }
        /// The tail, so that what comes out is exactly as long as what went in.
        func finish(_ total: Int) -> [Float] { let n = max(0, total - given); return Array(sum.prefix(n)) + [Float](repeating: 0, count: max(0, n - sum.count)) }
    }
    fileprivate final class Robot {
        private var late = [Float](repeating: 0, count: Int(rate * 0.011)), i = 0
        func feed(_ x: [Float]) -> [Float] {
            x.map { v in
                let w: Double = sin(2 * Double.pi * 78 * Double(i) / rate), s: Float = v * Float(0.35 + 0.65 * w), k = i % late.count, old = late[k]
                late[k] = v; i += 1; return (s + old * 0.45) * 1.1
            }
        }
    }

    private static func colour(_ src: URL, to out: URL, _ fx: VoiceFx) throws {
        let input = try AVAudioFile(forReading: src), format = input.processingFormat
        let engine = AVAudioEngine(), player = AVAudioPlayerNode(); engine.attach(player)
        var chain: [AVAudioNode] = [player], late = 0.0
        func pitch(_ cents: Float) { let p = AVAudioUnitTimePitch(); p.pitch = cents; p.overlap = 16; chain.append(p); late = p.auAudioUnit.latency }
        func band(_ lo: Float, _ hi: Float, _ gain: Float) {
            let q = AVAudioUnitEQ(numberOfBands: 3)
            q.bands[0].filterType = .highPass; q.bands[0].frequency = lo; q.bands[0].bypass = false
            q.bands[1].filterType = .lowPass; q.bands[1].frequency = hi; q.bands[1].bypass = false
            q.bands[2].filterType = .parametric; q.bands[2].frequency = 1600; q.bands[2].bandwidth = 1.2; q.bands[2].gain = 7; q.bands[2].bypass = false
            q.globalGain = gain; chain.append(q)
        }
        switch fx {
        case .none: break
        case .deep: pitch(-480)
        case .high: pitch(620)
        case .robot: pitch(-120)
        case .phone: band(420, 3000, 3)
        case .megaphone: band(500, 3800, 2); let x = AVAudioUnitDistortion(); x.loadFactoryPreset(.speechRadioTower); x.wetDryMix = 38; x.preGain = -4; chain.append(x)
        case .hall: let r = AVAudioUnitReverb(); r.loadFactoryPreset(.largeHall); r.wetDryMix = 36; chain.append(r)
        case .echo: let e = AVAudioUnitDelay(); e.delayTime = 0.28; e.feedback = 32; e.wetDryMix = 34; e.lowPassCutoff = 7000; chain.append(e)
        }
        for n in chain.dropFirst() { engine.attach(n) }
        for (a, b) in zip(chain, chain.dropFirst()) { engine.connect(a, to: b, format: format) }
        engine.connect(chain.last!, to: engine.mainMixerNode, format: format)
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        try engine.start(); player.scheduleFile(input, at: nil); player.play()
        defer { player.stop(); engine.stop() }
        guard let part = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096) else { throw Failure.engine }
        let file = try writer(out); var skip = Int(late * rate), left = Int(input.length)
        while left > 0 {
            try Task.checkCancellation()
            guard try engine.renderOffline(4096, to: part) == .success, let p = part.floatChannelData else { throw Failure.engine }
            let n = Int(part.frameLength), from = min(skip, n), k = min(left, n - from); skip -= from; guard k > 0 else { continue }
            try write((0..<2).map { Array(UnsafeBufferPointer(start: p[$0] + from, count: k)) }, file); left -= k
        }
    }

    /// Volume over time as a few straight lines: fades, and a dip wherever someone speaks.
    static func envelope(start: Double, length: Double, volume: Double, fadeIn: Double, fadeOut: Double, talk: [Listen.Span], dip: Double, keys: [Level]? = nil) -> [(t: Double, v: Double)] {
        let end = start + length, i = min(fadeIn, length / 2), o = min(fadeOut, length / 2), slide = 0.25
        var spans: [Listen.Span] = []
        for s in talk.sorted(by: { $0.start < $1.start }) where s.end > start && s.start < end { if let l = spans.last, s.start - l.end < 0.9 { spans[spans.count - 1].end = max(l.end, s.end) } else { spans.append(s) } }
        var marks: Set<Double> = [start, end, start + i, end - o]
        for s in spans { let four: [Double] = [s.start - slide, s.start, s.end, s.end + slide * 2]; for t in four where t > start && t < end { marks.insert(t) } }
        for k in keys ?? [] where k.t > 0 && k.t < length { marks.insert(start + k.t) }
        func low(_ t: Double) -> Double {
            var k = 1.0
            for s in spans {
                var x = 0.0; if t < s.start { x = (s.start - t) / slide } else if t > s.end { x = (t - s.end) / (slide * 2) }
                k = min(k, dip + (1 - dip) * min(1, max(0, x)))
            }
            return k
        }
        return marks.sorted().map { t in
            let a: Double = i > 0.01 ? min(1, (t - start) / i) : 1, b: Double = o > 0.01 ? min(1, (end - t) / o) : 1
            let edge: Double = max(0, min(a, b)); return (t: t, v: Level.value(keys, rest: volume, at: t - start) * edge * low(t))
        }
    }
}
