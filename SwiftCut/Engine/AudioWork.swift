import Accelerate
import AVFoundation

/// Noise removal and voice effects. Both write a new file beside the original, so they can always be undone.
enum AudioWork {
    enum Failure: LocalizedError { case long, engine
        var errorDescription: String? { self == .long ? L("විනාඩි 15කට වඩා දිග සද්ද මේකට දිග වැඩියි. Clip එක split කරලා බලන්න.", "Sounds over 15 minutes are too long for this. Split the clip first.") : L("සද්දය process කරන්න බැරි වුණා.", "The sound couldn't be processed.") }
    }
    static let rate = 44100.0

    static func run(_ src: URL, to out: URL, noise: Double, fx: VoiceFx) async throws {
        var ch = try await read(src)
        guard !ch[0].isEmpty else { throw Store.ImportError.unreadable }
        if noise > 0 { for i in ch.indices { try Task.checkCancellation(); ch[i] = clean(ch[i], amount: noise) } }
        if fx == .robot { ch = ch.map(robot) }
        if fx != .none { ch = try colour(ch, fx) }
        try Task.checkCancellation()
        try write(ch, to: out)
    }

    private static func read(_ u: URL) async throws -> [[Float]] {
        let asset = AVURLAsset(url: u)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw Store.ImportError.unreadable }
        guard try await asset.load(.duration).seconds < 900 else { throw Failure.long }
        let r = try AVAssetReader(asset: asset)
        let o = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
        r.add(o); guard r.startReading() else { throw r.error ?? Store.ImportError.unreadable }
        var l: [Float] = [], ri: [Float] = []
        while let s = o.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let b = CMSampleBufferGetDataBuffer(s) else { continue }
            let n = CMBlockBufferGetDataLength(b) / 4; var t = [Float](repeating: 0, count: n)
            t.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(b, atOffset: 0, dataLength: n * 4, destination: $0.baseAddress!) }
            for i in stride(from: 0, to: n - 1, by: 2) { l.append(t[i]); ri.append(t[i + 1]) }
        }
        if r.status == .failed { throw r.error ?? Store.ImportError.unreadable }
        return [l, ri]
    }
    private static func write(_ ch: [[Float]], to u: URL) throws {
        // Lossless, because every pass of a lossy format would add its own noise and a little delay.
        let f = try AVAudioFile(forWriting: u, settings: [AVFormatIDKey: kAudioFormatAppleLossless, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2, AVEncoderBitDepthHintKey: 16], commonFormat: .pcmFormatFloat32, interleaved: false)
        var at = 0; let n = ch[0].count
        while at < n {
            let k = min(32768, n - at)
            guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(k)), let d = b.floatChannelData else { throw Failure.engine }
            b.frameLength = AVAudioFrameCount(k)
            for c in 0..<2 { for i in 0..<k { d[c][i] = max(-1, min(1, ch[c][at + i])) } }
            try f.write(from: b); at += k
        }
    }

    /// Learns the steady noise from the quietest moments of each frequency, then turns down whatever doesn't rise above it.
    static func clean(_ x: [Float], amount: Double) -> [Float] {
        let n = 1024, hop = 256, half = n / 2
        guard x.count > n * 4, let setup = vDSP_create_fftsetup(10, FFTRadix(kFFTRadix2)) else { return x }
        defer { vDSP_destroy_fftsetup(setup) }
        let win = (0..<n).map { Float(sin(Double.pi * (Double($0) + 0.5) / Double(n))) }
        let frames = (x.count - n) / hop + 1
        var re = [Float](repeating: 0, count: half), im = re, buf = [Float](repeating: 0, count: n)
        func forward(_ f: Int) {
            for i in 0..<n { buf[i] = x[f * hop + i] * win[i] }
            for i in 0..<half { re[i] = buf[2 * i]; im[i] = buf[2 * i + 1] }
            re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { m in var s = DSPSplitComplex(realp: r.baseAddress!, imagp: m.baseAddress!); vDSP_fft_zrip(setup, &s, 1, 10, FFTDirection(FFT_FORWARD)) } }
        }
        let step = max(1, frames / 1200), looked = stride(from: 0, to: frames, by: step).map { $0 }
        var seen = [[Float]](repeating: [], count: half)
        for f in looked { forward(f); for k in 0..<half { seen[k].append(k == 0 ? abs(re[0]) : (re[k] * re[k] + im[k] * im[k]).squareRoot()) } }
        let floorOf = seen.map { v -> Float in let s = v.sorted(); return s[s.count / 7] }
        let a = Float(amount), over: Float = 1.6 + 2.2 * a, least: Float = max(0.04, 1 - 0.95 * a)
        var out = [Float](repeating: 0, count: x.count), gain = [Float](repeating: 1, count: half), g = gain
        for f in 0..<frames {
            forward(f)
            for k in 0..<half {
                let m = k == 0 ? abs(re[0]) : (re[k] * re[k] + im[k] * im[k]).squareRoot()
                g[k] = max(least, min(1, (m - floorOf[k] * over) / max(m, 1e-9) * 1.25))
            }
            for k in 0..<half {
                let near = (g[max(0, k - 1)] + 2 * g[k] + g[min(half - 1, k + 1)]) / 4
                gain[k] = near > gain[k] ? near * 0.7 + gain[k] * 0.3 : near * 0.25 + gain[k] * 0.75      // opens fast, closes gently
                re[k] *= gain[k]; im[k] *= gain[k]
            }
            re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { m in var s = DSPSplitComplex(realp: r.baseAddress!, imagp: m.baseAddress!); vDSP_fft_zrip(setup, &s, 1, 10, FFTDirection(FFT_INVERSE)) } }
            let k = 1 / Float(2 * n) / 2                  // the transform's own scale, then the fourfold overlap
            for i in 0..<half { out[f * hop + 2 * i] += re[i] * win[2 * i] * k; out[f * hop + 2 * i + 1] += im[i] * win[2 * i + 1] * k }
        }
        return out
    }
    private static func robot(_ x: [Float]) -> [Float] {
        let d = Int(rate * 0.011)
        return x.indices.map { i in let w: Double = sin(2 * Double.pi * 78 * Double(i) / rate), s: Float = x[i] * Float(0.35 + 0.65 * w), late: Float = i >= d ? x[i - d] * 0.45 : 0; return (s + late) * 1.1 }
    }

    private static func colour(_ ch: [[Float]], _ fx: VoiceFx) throws -> [[Float]] {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2), let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(ch[0].count)), let d = input.floatChannelData else { throw Failure.engine }
        input.frameLength = AVAudioFrameCount(ch[0].count)
        for c in 0..<2 { ch[c].withUnsafeBufferPointer { d[c].update(from: $0.baseAddress!, count: $0.count) } }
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
        case .none: return ch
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
        try engine.start(); player.scheduleBuffer(input, at: nil); player.play()
        defer { player.stop(); engine.stop() }
        guard let part = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096) else { throw Failure.engine }
        let skip = Int(late * rate), want = ch[0].count
        var out: [[Float]] = [[], []]; out[0].reserveCapacity(want + skip + 4096); out[1].reserveCapacity(want + skip + 4096)
        while out[0].count < want + skip {
            try Task.checkCancellation()
            guard try engine.renderOffline(4096, to: part) == .success, let p = part.floatChannelData else { throw Failure.engine }
            for c in 0..<2 { out[c].append(contentsOf: UnsafeBufferPointer(start: p[c], count: Int(part.frameLength))) }
        }
        return out.map { Array($0[skip..<(skip + want)]) }
    }

    /// Volume over time as a few straight lines: fades, and a dip wherever someone speaks.
    static func envelope(start: Double, length: Double, volume: Double, fadeIn: Double, fadeOut: Double, talk: [Listen.Span], dip: Double) -> [(t: Double, v: Double)] {
        let end = start + length, i = min(fadeIn, length / 2), o = min(fadeOut, length / 2), slide = 0.25
        var spans: [Listen.Span] = []
        for s in talk.sorted(by: { $0.start < $1.start }) where s.end > start && s.start < end { if let l = spans.last, s.start - l.end < 0.9 { spans[spans.count - 1].end = max(l.end, s.end) } else { spans.append(s) } }
        var marks: Set<Double> = [start, end, start + i, end - o]
        for s in spans { let four: [Double] = [s.start - slide, s.start, s.end, s.end + slide * 2]; for t in four where t > start && t < end { marks.insert(t) } }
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
            let edge: Double = max(0, min(a, b)); return (t: t, v: volume * edge * low(t))
        }
    }
}
