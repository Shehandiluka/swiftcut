import AVFoundation
import CoreImage
import Vision

/// Small brightness-only frames of a video, for anything that has to watch how it moves.
enum Frames {
    /// Calls `each` with frames no wider than `width`; return false to stop early.
    static func grey(_ url: URL, from: Double, length: Double, width: Int, each: (_ px: [UInt8], _ w: Int, _ h: Int, _ t: Double) throws -> Bool) async throws {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Store.ImportError.unreadable }
        let (size, range) = try await track.load(.naturalSize, .timeRange)
        let w = width, h = max(16, Int((Double(width) * size.height / max(1, size.width) / 2).rounded()) * 2)
        let r = try AVAssetReader(asset: asset); r.timeRange = CMTimeRange(start: range.start + Builder.time(from), duration: Builder.time(length))
        let o = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange), kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        o.alwaysCopiesSampleData = false; r.add(o)
        guard r.startReading() else { throw r.error ?? Store.ImportError.unreadable }
        while let s = o.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let b = CMSampleBufferGetImageBuffer(s) else { continue }
            CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
            guard let p = CVPixelBufferGetBaseAddressOfPlane(b, 0)?.assumingMemoryBound(to: UInt8.self) else { continue }
            let row = CVPixelBufferGetBytesPerRowOfPlane(b, 0); var px = [UInt8](repeating: 0, count: w * h)
            px.withUnsafeMutableBufferPointer { d in for y in 0..<h { (d.baseAddress! + y * w).update(from: p + y * row, count: w) } }
            let more = try each(px, w, h, CMSampleBufferGetPresentationTimeStamp(s).seconds - range.start.seconds)
            if !more { r.cancelReading(); return }
        }
        if r.status == .failed { throw r.error ?? Store.ImportError.unreadable }
    }
}

/// Measures how the camera moved, so the picture can be moved the other way.
enum Stabilizer {
    /// The camera's path: how far the scene has drifted since the first frame, as shares of the picture's width, and its turn in radians.
    struct Path: Codable { var t: [Double] = [], x: [Double] = [], y: [Double] = [], r: [Double] = [] }

    static func measure(_ url: URL, from: Double, length: Double, progress: (Double) -> Void) async throws -> Path {
        var last: [UInt8] = [], p = Path(), X = 0.0, Y = 0.0, R = 0.0, guess = (0, 0), n = 0
        try await Frames.grey(url, from: from, length: length, width: 192) { px, w, h, t in
            if !last.isEmpty {
                let m = shift(last, px, w, h, guess); guess = (Int(m.dx.rounded()), Int(m.dy.rounded()))
                X += m.dx / Double(w); Y += m.dy / Double(w); R += m.turn
            }
            p.t.append(t); p.x.append(X); p.y.append(Y); p.r.append(R); last = px; n += 1
            if n % 15 == 0 { progress(min(1, (t - from) / max(0.1, length))) }
            return true
        }
        return p
    }
    /// Movement from frame a to frame b in pixels, y down: many small blocks vote, so something crossing the picture is outvoted.
    static func shift(_ a: [UInt8], _ b: [UInt8], _ w: Int, _ h: Int, _ guess: (Int, Int)) -> (dx: Double, dy: Double, turn: Double) {
        let s = 20, reach = 9; var votes: [(x: Double, y: Double, dx: Double, dy: Double)] = []
        a.withUnsafeBufferPointer { A in b.withUnsafeBufferPointer { B in
            func cost(_ x: Int, _ y: Int, _ dx: Int, _ dy: Int, _ limit: Int) -> Int {
                var c = 0
                for j in stride(from: 0, to: s, by: 1) {
                    let p = (y + j) * w + x, q = (y + j + dy) * w + x + dx
                    for i in 0..<s { c += abs(Int(A[p + i]) - Int(B[q + i])) }
                    if c > limit { return c }
                }
                return c
            }
            let cols = 6, rows = max(3, 6 * h / max(w, 1)), edge = reach + 14
            for gy in 0..<min(8, rows) { for gx in 0..<cols {
                let x = edge + (w - 2 * edge - s) * gx / (cols - 1), y = edge + (h - 2 * edge - s) * gy / max(1, min(8, rows) - 1)
                guard x >= 0, y >= 0, x + s < w, y + s < h else { continue }
                var lo = 255, hi = 0
                for j in stride(from: 0, to: s, by: 3) { for i in stride(from: 0, to: s, by: 3) { let v = Int(A[(y + j) * w + x + i]); lo = min(lo, v); hi = max(hi, v) } }
                guard hi - lo > 22 else { continue }
                var best = Int.max, bx = 0, by = 0
                for dy in (guess.1 - reach)...(guess.1 + reach) { for dx in (guess.0 - reach)...(guess.0 + reach) {
                    guard x + dx >= 0, y + dy >= 0, x + dx + s <= w, y + dy + s <= h else { continue }
                    let c = cost(x, y, dx, dy, best); if c < best { best = c; bx = dx; by = dy }
                } }
                guard best < s * s * 26, x + bx > 0, y + by > 0, x + bx + s < w, y + by + s < h else { continue }
                // The true lowest point lies between pixels.
                func fine(_ l: Int, _ c: Int, _ r: Int) -> Double { let d = Double(l - 2 * c + r); return d > 0 ? min(0.5, max(-0.5, Double(l - r) / (2 * d))) : 0 }
                let fx = fine(cost(x, y, bx - 1, by, .max), best, cost(x, y, bx + 1, by, .max)), fy = fine(cost(x, y, bx, by - 1, .max), best, cost(x, y, bx, by + 1, .max))
                votes.append((Double(x + s / 2) - Double(w) / 2, Double(y + s / 2) - Double(h) / 2, Double(bx) + fx, Double(by) + fy))
            } }
        } }
        guard votes.count >= 4 else { return (0, 0, 0) }
        func median(_ v: [Double]) -> Double { let s = v.sorted(); return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2 }
        let mx = median(votes.map(\.dx)), my = median(votes.map(\.dy))
        var turns: [Double] = []
        for v in votes { let q: Double = v.x * v.x + v.y * v.y; if q > 400 { let c: Double = v.x * (v.dy - my) - v.y * (v.dx - mx); turns.append(c / q) } }
        let turn = turns.isEmpty ? 0 : median(turns)
        return (mx, my, abs(turn) < 0.06 ? turn : 0)
    }

    /// The path with its shake taken out, ready to be asked for any moment.
    final class Plan {
        let t: [Double], dx: [Double], dy: [Double], turn: [Double], zoom: Double
        init(_ p: Path, strength: Double) {
            t = p.t
            let step = p.t.count > 1 ? (p.t.last! - p.t[0]) / Double(p.t.count - 1) : 1.0 / 30, sigma = max(0.5, (0.12 + 0.9 * strength) / max(0.001, step))
            func calm(_ v: [Double]) -> [Double] {
                let r = min(Int(sigma * 3), 240), two = 2 * sigma * sigma, k: [Double] = (-r...r).map { (n: Int) -> Double in exp(-Double(n * n) / two) }
                return v.indices.map { i in
                    var s = 0.0, w = 0.0
                    for j in -r...r {
                        // Past the ends the path is continued as its own reflection, so the first and last second aren't dragged.
                        var q = i + j, flip = 0.0
                        if q < 0 { q = min(v.count - 1, -q); flip = 1 } else if q >= v.count { q = max(0, 2 * v.count - 2 - q); flip = 2 }
                        var x = v[q]; if flip == 1 { x = 2 * v[0] - x } else if flip == 2 { x = 2 * v[v.count - 1] - x }
                        s += x * k[j + r]; w += k[j + r]
                    }
                    return s / w
                }
            }
            let most = 0.03 + 0.09 * strength
            func fix(_ v: [Double], _ lim: Double) -> [Double] { zip(calm(v), v).map { max(-lim, min(lim, $0 - $1)) } }
            dx = fix(p.x, most); dy = fix(p.y, most); turn = fix(p.r, 0.05)
            let far = zip(dx, dy).map { max(abs($0), abs($1)) }.max() ?? 0, bent = turn.map(abs).max() ?? 0
            zoom = 1 + 2 * far + 1.8 * bent + 0.004
        }
        func at(_ s: Double) -> (dx: Double, dy: Double, turn: Double) {
            guard let i = t.firstIndex(where: { $0 >= s }) else { return (dx.last ?? 0, dy.last ?? 0, turn.last ?? 0) }
            guard i > 0 else { return (dx[0], dy[0], turn[0]) }
            let f = (s - t[i - 1]) / max(1e-6, t[i] - t[i - 1])
            func m(_ v: [Double]) -> Double { v[i - 1] + (v[i] - v[i - 1]) * f }
            return (m(dx), m(dy), m(turn))
        }
    }
    private static let plans = NSCache<NSString, Plan>()
    static func plan(_ u: URL, _ strength: Double) -> Plan? {
        let k = "\(u.lastPathComponent)|\(Int(strength * 100))" as NSString
        if let p = plans.object(forKey: k) { return p }
        guard let d = try? Data(contentsOf: u), let p = try? JSONDecoder().decode(Path.self, from: d), p.t.count > 1, [p.x.count, p.y.count, p.r.count].allSatisfy({ $0 == p.t.count }) else { return nil }
        let q = Plan(p, strength: strength); plans.setObject(q, forKey: k); return q
    }
    /// Moves an upright picture (Core Image, y up). `orient` is how the camera held it, because the path was measured sideways too.
    static func apply(_ img: CIImage, _ p: Plan, source: Double, orient: CGAffineTransform, naturalWidth: Double) -> CIImage {
        let e = img.extent, m = p.at(source), x = m.dx * naturalWidth, y = m.dy * naturalWidth
        let ux = Double(orient.a) * x + Double(orient.c) * y, uy = Double(orient.b) * x + Double(orient.d) * y
        let mirrored = orient.a * orient.d - orient.b * orient.c < 0
        return ImageWork.scaled(img, p.zoom, dx: ux, dy: -uy, turn: m.turn * 180 / .pi * (mirrored ? -1 : 1), about: CGPoint(x: e.midX, y: e.midY)).cropped(to: e)
    }
}

/// Follows something in the finished picture, so whatever is pinned to it moves along.
enum Tracker {
    struct Point: Equatable { var t: Double; var box: CGRect }      // shares of the canvas, y down
    /// `box` is where the thing is at `at`. Looks forward to `to` and back to `from`, and stops where it is lost.
    static func run(_ project: Project, box: CGRect, at: Double, from: Double, to: Double, progress: @escaping (Double) -> Void) async throws -> [Point] {
        var p = project; p.texts = []; p.overlays = []; p.effects = []
        let built = try await Builder.build(p), video = built.video(p, width: 360, fps: 20)
        let end = min(to, p.mainEnd), total = max(0.1, end - from); var done = 0.0
        func read(_ a: Double, _ b: Double) async throws -> [(CVPixelBuffer, Double)] {
            let r = try AVAssetReader(asset: built.composition); r.timeRange = CMTimeRange(start: Builder.time(a), end: Builder.time(b))
            let o = AVAssetReaderVideoCompositionOutput(videoTracks: try await built.composition.loadTracks(withMediaType: .video), videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)])
            o.videoComposition = video; r.add(o)
            guard r.startReading() else { throw r.error ?? Store.ImportError.unreadable }
            var out: [(CVPixelBuffer, Double)] = []
            while let s = o.copyNextSampleBuffer() { if let b = CMSampleBufferGetImageBuffer(s) { out.append((b, CMSampleBufferGetPresentationTimeStamp(s).seconds)) } }
            if r.status == .failed { throw r.error ?? Store.ImportError.unreadable }
            return out
        }
        func follow(back: Bool) async throws -> [Point] {
            var out: [Point] = [], edge = at
            let watch = VNSequenceRequestHandler()
            var seen = VNDetectedObjectObservation(boundingBox: CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)), lost = 0
            while back ? edge > from + 0.02 : edge < end - 0.02 {
                try Task.checkCancellation()
                let next = back ? max(from, edge - 1.5) : min(end, edge + 1.5)
                var frames = try await read(min(edge, next), max(edge, next)); if back { frames.reverse() }
                for (b, t) in frames {
                    let q = VNTrackObjectRequest(detectedObjectObservation: seen); q.trackingLevel = .accurate
                    try watch.perform([q], on: b)
                    guard let r = q.results?.first as? VNDetectedObjectObservation else { return out }
                    lost = r.confidence < 0.3 ? lost + 1 : 0
                    if lost > 5 { return Array(out.dropLast(5)) }
                    seen = r; out.append(Point(t: t, box: CGRect(x: r.boundingBox.minX, y: 1 - r.boundingBox.maxY, width: r.boundingBox.width, height: r.boundingBox.height)))
                }
                done += abs(next - edge); edge = next; progress(min(1, done / total))
            }
            return out
        }
        let ahead = try await follow(back: false), behind = try await follow(back: true)
        return behind.reversed() + ahead
    }
    /// Keyframes that keep `pose` in the same place relative to the thing being followed.
    static func keys(_ path: [Point], pose: Pose, anchor: CGRect, start: Double, length: Double, size: Bool) -> [Key] {
        guard !path.isEmpty else { return [] }
        let r = 2
        let calm = path.indices.map { i -> Point in      // a five-frame average takes the jitter off
            let s = path[max(0, i - r)...min(path.count - 1, i + r)], n = CGFloat(s.count)
            func avg(_ f: (CGRect) -> CGFloat) -> CGFloat { s.reduce(0) { $0 + f($1.box) } / n }
            return Point(t: path[i].t, box: CGRect(x: avg(\.minX), y: avg(\.minY), width: avg(\.width), height: avg(\.height)))
        }
        var out: [Key] = []
        for p in calm {
            let t = min(length, max(0, p.t - start)); if let l = out.last, t - l.t < 0.095 { continue }
            var q = pose, k = 1.0
            if size { let a = Double(p.box.width / max(0.001, anchor.width)), b = Double(p.box.height / max(0.001, anchor.height)); k = (a + b) / 2 }
            let ax = Double(anchor.midX) - 0.5, ay = Double(anchor.midY) - 0.5, bx = Double(p.box.midX) - 0.5, by = Double(p.box.midY) - 0.5
            q.x = bx + (pose.x - ax) * k
            q.y = by + (pose.y - ay) * k
            q.scale = pose.scale * k; out.append(Key(t: t, pose: q, ease: .linear))
        }
        return out
    }
}

/// Finds the person (or whatever stands out) and pans a wide clip so that they stay in a tall frame.
enum Reframer {
    static func run(_ url: URL, clip: Clip, canvas: CGSize, progress: @escaping (Double) -> Void) async throws -> [Key] {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url)); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 480, height: 480)
        g.requestedTimeToleranceBefore = CMTime(seconds: 0.1, preferredTimescale: 600); g.requestedTimeToleranceAfter = CMTime(seconds: 0.1, preferredTimescale: 600)
        let len = clip.duration, step = max(0.3, len / 240); var spots: [(Double, CGPoint?)] = [], t = 0.0, last: CGPoint?
        while t <= len {
            try Task.checkCancellation()
            let at = min(t, len - 0.02), img: CGImage?
            if clip.media.kind == .photo { img = spots.isEmpty ? Scene.photo(url).flatMap { Compositor.context.createCGImage($0, from: $0.extent) } : nil } else { img = try? await g.image(at: Builder.time(clip.sourceStart + clip.sourceOffset(at: at))).image }
            if let img { last = subject(img, near: last) }
            spots.append((t, last)); progress(t / max(0.1, len))
            if clip.media.kind == .photo { break }
            t += step
        }
        return keys(spots, clip: clip, canvas: canvas)
    }
    /// The centre of the largest face, else body, else what draws the eye; y down.
    static func subject(_ img: CGImage, near: CGPoint?) -> CGPoint? {
        let h = VNImageRequestHandler(cgImage: img), f = VNDetectFaceRectanglesRequest(), b = VNDetectHumanRectanglesRequest(), s = VNGenerateAttentionBasedSaliencyImageRequest()
        b.upperBodyOnly = false
        func best(_ v: [CGRect]) -> CGPoint? {
            v.max { x, y in
                func score(_ r: CGRect) -> CGFloat { var k: CGFloat = 1; if let n = near { k = 1.4 - min(1, abs(r.midX - n.x)) }; return r.width * r.height * k }
                return score(x) < score(y)
            }.map { CGPoint(x: $0.midX, y: 1 - $0.midY) }
        }
        try? h.perform([f]); if let p = best((f.results ?? []).filter { $0.confidence > 0.5 }.map(\.boundingBox)) { return p }
        try? h.perform([b]); if let p = best((b.results ?? []).filter { $0.confidence > 0.5 }.map(\.boundingBox)) { return p }
        try? h.perform([s]); return best((s.results?.first?.salientObjects ?? []).map(\.boundingBox)) ?? near
    }
    static func keys(_ spots: [(Double, CGPoint?)], clip: Clip, canvas: CGSize) -> [Key] {
        let odd = clip.quarterTurns % 2 == 1, mw = odd ? clip.media.height : clip.media.width, mh = odd ? clip.media.width : clip.media.height
        let k = max(canvas.width / max(1, mw), canvas.height / max(1, mh)), W = mw * k / canvas.width, H = mh * k / canvas.height
        guard W > 1.01 || H > 1.01 else { return [] }
        var xs = spots.map { Double($0.1?.x ?? 0.5) }, ys = spots.map { Double($0.1?.y ?? 0.5) }
        // Stay put for small movements, as a camera operator would, then glide.
        func settle(_ v: inout [Double]) {
            guard var hold = v.first else { return }
            for i in v.indices { if abs(v[i] - hold) > 0.07 { hold = v[i] }; v[i] = hold }
            let u = v      // smoothed over time, not over samples: long clips are sampled further apart
            for i in v.indices {
                var sum = 0.0, n = 0.0
                for j in max(0, i - 2)...min(u.count - 1, i + 2) where abs(spots[j].0 - spots[i].0) < 0.65 { sum += u[j]; n += 1 }
                v[i] = sum / n
            }
        }
        settle(&xs); settle(&ys)
        func lim(_ c: Double, _ size: Double) -> Double { let m = max(0, (size - 1) / 2); return min(m, max(-m, (0.5 - c) * size)) }
        var out: [Key] = []
        for (i, s) in spots.enumerated() {
            var x = lim(xs[i], W); if clip.flipped { x = -x }
            let q = Pose(x: x, y: lim(ys[i] + 0.06, H))
            if i > 0, i < spots.count - 1, let l = out.last?.pose {
                let ahead = abs(lim(xs[i + 1], W) - lim(xs[i], W)) + abs(lim(ys[i + 1] + 0.06, H) - q.y)
                if abs(l.x - q.x) < 0.002, abs(l.y - q.y) < 0.002, ahead < 0.003 { continue }
            }
            out.append(Key(t: s.0, pose: q, ease: .linear))
        }
        return out
    }
}
