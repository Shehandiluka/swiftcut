import Accelerate
import Foundation

/// What was heard in a piece of music: its pace, where the beats fall, and how its energy moves. Written as plain JSON (docs/product/beat-map.md).
/// It knows nothing about words: lyrics need lyric text or speech recognition, see `Captions`.
struct BeatMap: Codable, Equatable {
    static let schema = "swiftcut.beatmap/1", analyser = "1.1.0"
    struct Source: Codable, Equatable { var sha256: String; var duration: Double }
    struct Tempo: Codable, Equatable { var bpm: Double; var confidence: Double; var alternatives: [Double] }
    struct Beat: Codable, Equatable { var t: Double; var strength: Double; var downbeat: Bool; var loud: Double? }     // loud: until the next beat, against the song's loud parts
    /// A stretch of similar energy. The name says how loud and busy it is, not what part of the song it is.
    struct Section: Codable, Equatable { enum Energy: String, Codable { case low, medium, high }; var start: Double; var end: Double; var energy: Energy; var confidence: Double }
    var schema = BeatMap.schema
    var analyser = BeatMap.analyser
    var source: Source
    var tempo: Tempo
    var beats: [Beat]
    var onsets: [Double]
    var sections: [Section]
    /// Below this the beats are shown as a rough guess, and the person is asked to check them.
    static let sureEnough = 0.25
    var isSure: Bool { tempo.confidence >= BeatMap.sureEnough && beats.count >= 8 }

    /// Kept beside the sound, so a song is only listened to once.
    static func of(_ u: URL, progress: @escaping (Double) -> Void = { _ in }) async throws -> BeatMap {
        let kept = u.deletingLastPathComponent().appendingPathComponent(u.lastPathComponent + ".beats.json")
        if let d = try? Data(contentsOf: kept), let m = try? JSONDecoder().decode(BeatMap.self, from: d), m.analyser == analyser, m.schema == schema { return m }
        let m = try await BeatFinder.listen(u, progress: progress)
        if let d = try? JSONEncoder().encode(m) { try? d.write(to: kept, options: .atomic) }       // the app's own bundle can't be written to, and needn't be
        return m
    }
}

/// Finds the pace and the beats of a recording.
///
/// 1. A short-time Fourier transform every 11.6 ms; the rise in low, middle and high frequencies is the onset strength.
/// 2. Autocorrelation of that strength, with its multiples, gives the pace; paces near 112 are slightly preferred.
/// 3. Dynamic programming lays beats that are both strong and evenly spaced (after Ellis, 2007).
/// 4. The strongest of the four positions in the bar, by bass, is taken as the first beat.
final class BeatFinder {
    static let rate = 22050.0, size = 1024, hop = 256
    static var frames: Double { rate / Double(hop) }

    private let setup: FFTSetup
    private var window: [Float], pend: [Float] = [], last: [Float] = [], re: [Float], im: [Float], buf: [Float]
    private(set) var low: [Float] = [], mid: [Float] = [], high: [Float] = [], bass: [Float] = [], loud: [Float] = []
    init() {
        setup = vDSP_create_fftsetup(10, FFTRadix(kFFTRadix2))!
        window = [Float](repeating: 0, count: BeatFinder.size); vDSP_hann_window(&window, vDSP_Length(BeatFinder.size), Int32(vDSP_HANN_DENORM))
        re = [Float](repeating: 0, count: 512); im = re; buf = [Float](repeating: 0, count: 1024)
    }
    deinit { vDSP_destroy_fftsetup(setup) }

    func feed(_ x: [Float]) {
        pend += x; var at = 0
        while pend.count - at >= BeatFinder.size { frame(at); at += BeatFinder.hop }
        pend.removeFirst(at)
    }
    private func frame(_ at: Int) {
        let n = BeatFinder.size, half = n / 2
        var rms: Float = 0
        pend.withUnsafeBufferPointer { p in
            vDSP_rmsqv(p.baseAddress! + at, 1, &rms, vDSP_Length(n))
            vDSP_vmul(p.baseAddress! + at, 1, window, 1, &buf, 1, vDSP_Length(n))
        }
        for i in 0..<half { re[i] = buf[2 * i]; im[i] = buf[2 * i + 1] }
        re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { m in
            var s = DSPSplitComplex(realp: r.baseAddress!, imagp: m.baseAddress!); vDSP_fft_zrip(setup, &s, 1, 10, FFTDirection(FFT_FORWARD))
        } }
        im[0] = 0                                   // holds the top frequency, which isn't needed
        var mag = [Float](repeating: 0, count: half)
        for k in 0..<half { mag[k] = log1p(100 * (re[k] * re[k] + im[k] * im[k]).squareRoot() / Float(n)) }
        // Edges of the bands: 180 Hz and 2.5 kHz.
        let a = 9, b = 117
        var l: Float = 0, m: Float = 0, h: Float = 0, deep: Float = 0
        for k in 0..<a { deep += mag[k] }
        if !last.isEmpty {
            for k in 0..<a { l += max(0, mag[k] - last[k]) }
            for k in a..<b { m += max(0, mag[k] - last[k]) }
            for k in b..<half { h += max(0, mag[k] - last[k]) }
        }
        low.append(l / Float(a)); mid.append(m / Float(b - a)); high.append(h / Float(half - b)); bass.append(deep); loud.append(rms); last = mag
    }

    static func listen(_ u: URL, progress: @escaping (Double) -> Void = { _ in }) async throws -> BeatMap {
        let f = BeatFinder()
        var n = 0; let sha = try Fingerprint.file(u)
        try await Listen.stream(u, rate: rate) { x in f.feed(x); n += x.count; if n % 64 == 0 { progress(0.5) } }
        progress(0.8)
        return f.map(sha: sha, duration: Double(n) / rate)
    }

    // MARK: from strength to beats
    /// Takes away the slow swell and makes the spread one, so quiet and loud recordings are treated alike.
    static func level(_ o: [Float]) -> [Float] {
        let w = Int(0.5 * frames), n = o.count; guard n > 2 else { return o }
        var sum = [Double](repeating: 0, count: n + 1); for i in 0..<n { sum[i + 1] = sum[i] + Double(o[i]) }
        var out = [Float](repeating: 0, count: n)
        for i in 0..<n { let a = max(0, i - w), b = min(n, i + w + 1); out[i] = max(0, o[i] - Float((sum[b] - sum[a]) / Double(2 * w + 1))) }
        var mean: Float = 0, sd: Float = 0; vDSP_normalize(out, 1, nil, 1, &mean, &sd, vDSP_Length(n))
        return sd > 0 ? out.map { $0 / sd } : out
    }
    func strength() -> [Float] {
        let a = BeatFinder.level(low), b = BeatFinder.level(mid), c = BeatFinder.level(high)
        return BeatFinder.level(a.indices.map { a[$0] + b[$0] + 0.7 * c[$0] })
    }
    static func tempo(_ o: [Float]) -> BeatMap.Tempo {
        let long = Int((frames * 60 / 55).rounded(.up)) * 4 + 2; guard o.count > long + 10 else { return .init(bpm: 0, confidence: 0, alternatives: []) }
        let mean = o.reduce(0, +) / Float(o.count), x = o.map { $0 - mean }
        var ac = [Double](repeating: 0, count: long + 1)
        x.withUnsafeBufferPointer { p in for l in 0...long { var v: Float = 0; vDSP_dotpr(p.baseAddress!, 1, p.baseAddress! + l, 1, &v, vDSP_Length(x.count - l)); ac[l] = Double(v) / Double(x.count - l) } }
        guard ac[0] > 0 else { return .init(bpm: 0, confidence: 0, alternatives: []) }
        func at(_ l: Double) -> Double { let i = Int(l), f = l - Double(i); return i + 1 < ac.count ? ac[i] * (1 - f) + ac[i + 1] * f : 0 }
        var all: [(score: Double, bpm: Double, raw: Double)] = []
        for q in 220...800 {
            let bpm = Double(q) / 4, l = frames * 60 / bpm
            let raw: Double = (at(l) + 0.5 * at(l * 2) + 0.25 * at(l * 3) + 0.5 * at(l * 4)) / 2.25 / ac[0], far: Double = log2(bpm / 112) / 0.9
            all.append((raw * exp(-0.5 * far * far), bpm, raw))
        }
        all.sort { $0.score > $1.score }
        var other: [Double] = []
        for a in all where other.count < 2 { if abs(log2(a.bpm / all[0].bpm)) > 0.3, !other.contains(where: { abs(log2(a.bpm / $0)) < 0.1 }) { other.append(a.bpm) } }
        return .init(bpm: all[0].bpm, confidence: min(1, max(0, all[0].raw)), alternatives: other)
    }
    /// Frame numbers of the beats.
    static func track(_ o: [Float], bpm: Double) -> [Int] {
        guard bpm > 0, o.count > 50 else { return [] }
        let p = frames * 60 / bpm, n = o.count, g = (-3...3).map { exp(-0.5 * pow(Double($0) / 1.5, 2)) }, total = g.reduce(0, +)
        var s = [Double](repeating: 0, count: n)
        for i in 0..<n { var v = 0.0; for j in -3...3 where i + j >= 0 && i + j < n { v += Double(o[i + j]) * g[j + 3] }; s[i] = v / total }
        let a = max(1, Int((p / 2).rounded())), b = Int((p * 2).rounded()), cost = (a...b).map { (l: Int) -> Double in let q = log(Double(l) / p); return -100 * q * q }
        var best = [Double](repeating: 0, count: n), from = [Int](repeating: -1, count: n)
        for i in 0..<n {
            var top = 0.0, who = -1
            if i >= a { for l in a...min(b, i) { let v = best[i - l] + cost[l - a]; if v > top { top = v; who = i - l } } }
            best[i] = s[i] + top; from[i] = who
        }
        var i = n - 1; for j in max(0, n - 1 - Int(p))..<n where best[j] > best[i] { i = j }
        var out: [Int] = []; while i >= 0 { out.append(i); i = from[i] }
        return out.reversed()
    }
    static func time(_ f: Int) -> Double { (Double(f * hop) + Double(size) / 2) / rate }

    func map(sha: String, duration: Double) -> BeatMap {
        let o = strength(), t = BeatFinder.tempo(o), f = BeatFinder.track(o, bpm: t.bpm)
        func near(_ v: [Float], _ i: Int, _ r: Int) -> Float { v[max(0, i - r)...min(v.count - 1, i + r)].max() ?? 0 }
        let raw = f.map { near(o, $0, 2) }, sorted = raw.sorted(), top = sorted.isEmpty ? 1 : max(0.001, sorted[min(sorted.count - 1, sorted.count * 95 / 100)])
        // Which of every four beats carries the bass.
        var bar = [Double](repeating: 0, count: 4); let rise = BeatFinder.level(low)
        for (n, i) in f.enumerated() { bar[n % 4] += Double(near(rise, i, 2)) + 0.05 * Double(near(bass, i, 3)) }
        let one = bar.indices.max { bar[$0] < bar[$1] } ?? 0
        let beats = f.enumerated().map { n, i in BeatMap.Beat(t: BeatFinder.time(i), strength: Double(min(1, raw[n] / top)), downbeat: n % 4 == one) }
        // How loud it is from each beat to the next.
        var level = f.indices.map { n -> Double in
            let a = min(max(0, loud.count - 1), f[n]), b = min(loud.count, max(a + 1, n + 1 < f.count ? f[n + 1] : f[n] + (n > 0 ? f[n] - f[n - 1] : 40))); guard a < b else { return 0 }
            return (loud[a..<b].reduce(0.0) { $0 + Double($1) * Double($1) } / Double(b - a)).squareRoot()
        }
        let full = level.sorted(); if let p = full[safe: full.count * 9 / 10], p > 0 { level = level.map { $0 / p } }
        let heard = beats.enumerated().map { n, b -> BeatMap.Beat in var x = b; x.loud = level[n]; return x }
        var hits: [Double] = []
        for i in 2..<max(2, o.count - 2) where o[i] > 1.2 && o[i] >= o[i - 1] && o[i] > o[i + 1] && o[i] >= o[i - 2] && o[i] >= o[i + 2] { let x = BeatFinder.time(i); if x - (hits.last ?? -1) > 0.09 { hits.append(x) } }
        return BeatMap(source: .init(sha256: sha, duration: duration), tempo: t, beats: heard, onsets: hits, sections: sections(beats, duration))
    }
    /// Bars are grouped by how loud they are; anything shorter than four bars joins its neighbour.
    private func sections(_ beats: [BeatMap.Beat], _ duration: Double) -> [BeatMap.Section] {
        let starts = beats.filter(\.downbeat).map(\.t); guard starts.count > 5, !loud.isEmpty else { return [] }
        var edges: [Double] = Array(starts); edges[0] = 0; edges.append(duration)
        func energy(_ a: Double, _ b: Double) -> Double {
            let i = min(loud.count - 1, Int(a * BeatFinder.frames)), j = min(loud.count, max(i + 1, Int(b * BeatFinder.frames))); return Double(loud[i..<j].reduce(0, +)) / Double(j - i)
        }
        let e = zip(edges, edges.dropFirst()).map { energy($0, $1) }, s = e.sorted(), lo = s[s.count / 10], hi = s[min(s.count - 1, s.count * 9 / 10)], span = hi - lo
        guard span > hi * 0.12 else { return [.init(start: 0, end: duration, energy: .medium, confidence: 0.5)] }
        var kind = e.map { v -> BeatMap.Section.Energy in let x = (v - lo) / span; return x < 0.33 ? .low : x < 0.7 ? .medium : .high }
        if kind.count > 2 { let was = kind; for i in 1..<(kind.count - 1) where was[i - 1] == was[i + 1] { kind[i] = was[i - 1] } }
        var out: [(from: Int, to: Int, kind: BeatMap.Section.Energy)] = []
        for (i, k) in kind.enumerated() {
            if let l = out.last, l.kind == k { out[out.count - 1].to = i }
            else if let l = out.last, l.to - l.from < 3 { out[out.count - 1].to = i; out[out.count - 1].kind = k }
            else { out.append((from: i, to: i, kind: k)) }
        }
        return out.map { .init(start: edges[$0.from], end: edges[$0.to + 1], energy: $0.kind, confidence: min(1, span / hi)) }
    }
}
