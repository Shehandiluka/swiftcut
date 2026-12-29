import AVFoundation
import CoreImage
import Vision

/// Takes something out of a video. The real background is borrowed from moments when it was visible; only what was never seen is invented.
enum Eraser {
    struct Frame { var px: [UInt8]; var hole: [UInt8]; var t: Double }

    /// A box on the canvas as a box on the clip's own frames, before the camera's rotation is applied. Both in shares, y down.
    static func onFrame(_ box: CGRect, clip c: Clip, at local: Double, canvas: CGSize, natural: CGSize, orient: CGAffineTransform) -> CGRect {
        let mw = Double(c.shown.width), mh = Double(c.shown.height), cut = c.crop?.safe ?? Crop(), p = c.pose(at: local)
        let a: Double = Double(canvas.width) / max(1, mw), b: Double = Double(canvas.height) / max(1, mh), k: Double = (c.fill ? max(a, b) : min(a, b)) * p.scale, r: Double = -p.rotation * Double.pi / 180
        let shown = CGRect(origin: .zero, size: natural).applying(orient), back = orient.inverted()
        func point(_ q: CGPoint) -> CGPoint {
            let cw = Double(canvas.width), ch = Double(canvas.height), co: Double = cos(r), si: Double = sin(r)
            let dx: Double = (Double(q.x) - 0.5 - p.x) * cw, dy: Double = (Double(q.y) - 0.5 - p.y) * ch
            let rx: Double = dx * co - dy * si, ry: Double = dx * si + dy * co
            var x: Double = rx / k / mw, y: Double = ry / k / mh
            x = cut.x + (x + 0.5) * cut.w - 0.5; y = cut.y + (y + 0.5) * cut.h - 0.5
            if c.flipped { x = -x }
            for _ in 0..<((4 - c.quarterTurns % 4) % 4) { let o = x; x = -y; y = o }        // turns the rest of the way round, back to upright
            let ux: CGFloat = shown.minX + CGFloat(x + 0.5) * shown.width, uy: CGFloat = shown.minY + CGFloat(y + 0.5) * shown.height, up = CGPoint(x: ux, y: uy).applying(back)
            return CGPoint(x: up.x / natural.width, y: up.y / natural.height)
        }
        let v = [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.maxX, y: box.maxY)].map(point)
        let xs = v.map(\.x), ys = v.map(\.y), out = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        return out.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    static func hole(_ b: CGRect, _ w: Int, _ h: Int) -> [UInt8] {
        var m = [UInt8](repeating: 0, count: w * h)
        let x0 = max(0, Int(b.minX * CGFloat(w))), x1 = min(w, Int((b.maxX * CGFloat(w)).rounded(.up))), y0 = max(0, Int(b.minY * CGFloat(h))), y1 = min(h, Int((b.maxY * CGFloat(h)).rounded(.up)))
        guard x1 > x0, y1 > y0 else { return m }
        for y in y0..<y1 { for x in x0..<x1 { m[y * w + x] = 1 } }
        return m
    }
    private static func bytes(_ b: CVPixelBuffer, _ w: Int, _ h: Int) -> [UInt8] {
        CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        var o = [UInt8](repeating: 0, count: w * h * 4); guard let p = CVPixelBufferGetBaseAddress(b)?.assumingMemoryBound(to: UInt8.self) else { return o }
        let row = CVPixelBufferGetBytesPerRow(b)
        o.withUnsafeMutableBufferPointer { d in for y in 0..<h { (d.baseAddress! + y * w * 4).update(from: p + y * row, count: w * 4) } }
        return o
    }
    private static func reader(_ asset: AVAsset, _ track: AVAssetTrack, from a: Double, to b: Double, _ w: Int, _ h: Int) throws -> (AVAssetReader, AVAssetReaderTrackOutput) {
        let r = try AVAssetReader(asset: asset); r.timeRange = CMTimeRange(start: Builder.time(a), end: Builder.time(b))
        let o = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA), kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        r.add(o); guard r.startReading() else { throw r.error ?? Store.ImportError.unreadable }
        return (r, o)
    }

    // MARK: photos
    static func photo(_ u: URL, box: CGRect, to out: URL) throws {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), let c = CGImageSourceCreateImageAtIndex(s, 0, nil) else { throw Store.ImportError.unreadable }
        let w = c.width, h = c.height; var px = [UInt8](repeating: 0, count: w * h * 4), m = hole(box, w, h)
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue, space = CGColorSpace(name: CGColorSpace.sRGB)!
        let img: CGImage? = px.withUnsafeMutableBytes { p in
            guard let g = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: info) else { return nil }
            g.draw(c, in: CGRect(x: 0, y: 0, width: w, height: h))
            sc_fill(p.baseAddress!.assumingMemoryBound(to: UInt8.self), Int32(w), Int32(h), Int32(w * 4), &m)
            return g.makeImage()
        }
        guard let img, let d = CGImageDestinationCreateWithURL(out as CFURL, "public.png" as CFString, 1, nil) else { throw Store.ImportError.unreadable }
        CGImageDestinationAddImage(d, img, nil); guard CGImageDestinationFinalize(d) else { throw Store.ImportError.unreadable }
    }

    // MARK: videos
    /// Where the thing is over time, followed from `at` in both directions through the clip's own frames.
    static func follow(_ asset: AVAsset, _ track: AVAssetTrack, box: CGRect, at: Double, from: Double, to: Double, size: CGSize, tell: (Double) -> Void) throws -> [(t: Double, box: CGRect)] {
        let k = min(1, 480 / max(size.width, size.height)), w = Int(size.width * k / 2) * 2, h = Int(size.height * k / 2) * 2
        func way(back: Bool) throws -> [(t: Double, box: CGRect)] {
            var out: [(t: Double, box: CGRect)] = [], edge = at, lost = 0; let watch = VNSequenceRequestHandler()
            var seen = VNDetectedObjectObservation(boundingBox: CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height))
            while back ? edge > from + 0.02 : edge < to - 0.02 {
                try Task.checkCancellation()
                let next = back ? max(from, edge - 1.5) : min(to, edge + 1.5); var list: [(CVPixelBuffer, Double)] = []
                let (_, o) = try reader(asset, track, from: min(edge, next), to: max(edge, next), w, h)
                while let s = o.copyNextSampleBuffer() { if let b = CMSampleBufferGetImageBuffer(s) { list.append((b, CMSampleBufferGetPresentationTimeStamp(s).seconds)) } }
                for (b, t) in back ? list.reversed() : list {
                    let q = VNTrackObjectRequest(detectedObjectObservation: seen); q.trackingLevel = .accurate; try watch.perform([q], on: b)
                    guard let r = q.results?.first as? VNDetectedObjectObservation else { return out }
                    lost = r.confidence < 0.25 ? lost + 1 : 0; if lost > 8 { return out }
                    seen = r; out.append((t: t, box: CGRect(x: r.boundingBox.minX, y: 1 - r.boundingBox.maxY, width: r.boundingBox.width, height: r.boundingBox.height)))
                }
                edge = next; tell(abs(edge - at) / max(0.1, to - from))
            }
            return out
        }
        let a = try way(back: false), b = try way(back: true); return b.reversed() + a
    }
    /// The box at a moment, a little bigger than what was tracked so that no edge is left behind. Outside the tracked time the thing is gone.
    static func box(_ path: [(t: Double, box: CGRect)], at t: Double, still: CGRect) -> CGRect? {
        guard let f = path.first, let l = path.last else { return still }
        if t < f.t - 0.2 || t > l.t + 0.2 { return nil }
        let i = path.firstIndex { $0.t >= t } ?? path.count - 1, near = path[max(0, i - 1)...min(path.count - 1, i + 1)].map(\.box), u = near.dropFirst().reduce(near[0]) { $0.union($1) }
        return u.insetBy(dx: -u.width * 0.06, dy: -u.height * 0.06)
    }

    /// Writes the part of the video from `start` for `length` seconds, without the thing in `box`, keeping its sound.
    static func run(_ url: URL, sound: URL?, start: Double, length: Double, box still: CGRect, at: Double, moves: Bool, to out: URL, tell: @escaping (Double) -> Void) async throws {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Store.ImportError.unreadable }
        let (size, tf, range) = try await track.load(.naturalSize, .preferredTransform, .timeRange)
        let k = min(1, 1920 / max(size.width, size.height)), w = Int(size.width * k / 2) * 2, h = Int(size.height * k / 2) * 2
        let first = range.start.seconds + start, stop = min(range.end.seconds, first + length), total = stop - first
        let path = moves ? try follow(asset, track, box: still, at: range.start.seconds + at, from: first, to: stop, size: size) { tell($0 * 0.15) } : []
        let camera = try await Stabilizer.measure(url, from: start, length: length) { tell(0.15 + $0 * 0.1) }
        func seen(_ t: Double) -> (Double, Double, Double) {
            let s = t - range.start.seconds; guard let i = camera.t.indices.min(by: { abs(camera.t[$0] - s) < abs(camera.t[$1] - s) }) else { return (0, 0, 0) }
            return (camera.x[i] * Double(w), camera.y[i] * Double(w), camera.r[i])
        }
        /// Fills what is still missing in `a` from `b`.
        func borrow(_ a: inout Frame, _ b: Frame, limit: Float) {
            let p = seen(a.t), q = seen(b.t)
            _ = sc_borrow(&a.px, &a.hole, b.px, b.hole, Int32(w), Int32(h), Int32(w * 4), Float(q.0 - p.0), Float(q.1 - p.1), Float(q.2 - p.2), limit)
        }
        func left(_ f: Frame) -> Bool { f.hole.contains(1) }

        // A dozen moments spread over the clip, where the background may be free.
        let g = AVAssetImageGenerator(asset: asset); g.appliesPreferredTrackTransform = false; g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = CMTime(seconds: 0.04, preferredTimescale: 600); g.maximumSize = CGSize(width: w, height: h)
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue, space = CGColorSpace(name: CGColorSpace.sRGB)!
        func grab(_ t: Double) async throws -> Frame {
            let r = try await g.image(at: Builder.time(min(t, stop - 0.05))); var px = [UInt8](repeating: 0, count: w * h * 4)
            px.withUnsafeMutableBytes { p in if let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: info) { c.interpolationQuality = .high; c.draw(r.image, in: CGRect(x: 0, y: 0, width: w, height: h)) } }
            let s = r.actualTime.seconds; return Frame(px: px, hole: box(path, at: s, still: still).map { hole($0, w, h) } ?? [UInt8](repeating: 0, count: w * h), t: s)
        }
        var pool: [Frame] = []; let n = max(2, min(12, Int(total / 0.25)))
        for i in 0..<n { try Task.checkCancellation(); pool.append(try await grab(first + total * (Double(i) + 0.5) / Double(n))); tell(0.25 + 0.05 * Double(i) / Double(n)) }

        // Clean plates every three seconds; each starts from the one before, so invented background never changes its mind.
        let count = max(1, Int((total / 3).rounded(.up))), gap = total / Double(count); var plates: [Int: Frame] = [:]
        func plate(_ i: Int) async throws -> Frame {
            if let p = plates[i] { return p }
            var f = try await grab(first + gap * Double(i))
            for p in pool.sorted(by: { abs($0.t - f.t) < abs($1.t - f.t) }) where left(f) && abs(p.t - f.t) > 0.05 { try Task.checkCancellation(); borrow(&f, p, limit: 26) }
            if i > 0, left(f), let b = plates[i - 1] { borrow(&f, b, limit: 60) }
            if left(f) { sc_fill(&f.px, Int32(w), Int32(h), Int32(w * 4), &f.hole) }
            for j in f.hole.indices where f.hole[j] == 2 { f.hole[j] = 0 }
            plates[i] = f; plates[i - 2] = nil; return f
        }

        let silent = out.deletingPathExtension().appendingPathExtension("part.mov"); try? FileManager.default.removeItem(at: silent); defer { try? FileManager.default.removeItem(at: silent) }
        let writer = try AVAssetWriter(outputURL: silent, fileType: .mov)
        let colour: [String: Any] = [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h, AVVideoColorPropertiesKey: colour, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 20_000_000]])
        input.transform = CGAffineTransform(a: tf.a, b: tf.b, c: tf.c, d: tf.d, tx: tf.tx * k, ty: tf.ty * k); input.expectsMediaDataInRealTime = false
        let sink = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA), kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        writer.add(input); guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        let (source, o) = try reader(asset, track, from: first, to: stop, w, h)
        do {
            while let s = o.copyNextSampleBuffer() {
                try Task.checkCancellation()
                guard let b = CMSampleBufferGetImageBuffer(s) else { continue }
                let t = CMSampleBufferGetPresentationTimeStamp(s).seconds; guard t >= first - 0.001 else { continue }
                var f = Frame(px: bytes(b, w, h), hole: [], t: t)
                if let q = box(path, at: t, still: still) {
                    f.hole = hole(q, w, h); let was = f.px, x = (t - first) / gap, i = min(count, Int(x)), mix = x - Double(i)
                    let p0 = try await plate(i); var one = f; borrow(&one, p0, limit: 255)
                    if i < count, mix > 0.02 {
                        let p1 = try await plate(i + 1); var two = f; borrow(&two, p1, limit: 255); let m = Int(mix * 256)
                        for j in one.hole.indices where one.hole[j] == 2 && two.hole[j] == 2 { for c in 0..<3 { let z = j * 4 + c; one.px[z] = UInt8((Int(one.px[z]) * (256 - m) + Int(two.px[z]) * m) >> 8) } }
                    }
                    f = one
                    if left(f) { for p in pool where left(f) { borrow(&f, p, limit: 40) } }
                    if left(f) { sc_fill(&f.px, Int32(w), Int32(h), Int32(w * 4), &f.hole) }
                    sc_feather(&f.px, was, f.hole, Int32(w), Int32(h), Int32(w * 4), Int32(max(2, min(w, h) / 180)))
                }
                while !input.isReadyForMoreMediaData { if writer.status == .failed { throw writer.error ?? CocoaError(.fileWriteUnknown) }; try await Task.sleep(nanoseconds: 3_000_000) }
                var nb: CVPixelBuffer?; guard let pool = sink.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &nb) == kCVReturnSuccess, let nb else { throw CocoaError(.fileWriteUnknown) }
                CVPixelBufferLockBaseAddress(nb, []); let row = CVPixelBufferGetBytesPerRow(nb)
                if let d = CVPixelBufferGetBaseAddress(nb)?.assumingMemoryBound(to: UInt8.self) { f.px.withUnsafeBufferPointer { p in for y in 0..<h { (d + y * row).update(from: p.baseAddress! + y * w * 4, count: w * 4) } } }
                CVPixelBufferUnlockBaseAddress(nb, []); CVBufferPropagateAttachments(b, nb)
                sink.append(nb, withPresentationTime: Builder.time(max(0, t - first))); tell(0.3 + 0.68 * (t - first) / total)
            }
            if source.status == .failed { throw source.error ?? Store.ImportError.unreadable }
        } catch { source.cancelReading(); writer.cancelWriting(); throw error }
        input.markAsFinished(); writer.endSession(atSourceTime: Builder.time(total)); await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        try await join(silent, sound: sound, from: start, length: total, orient: input.transform, to: out)
    }
    static func join(_ v: URL, sound: URL?, from: Double, length: Double, orient: CGAffineTransform, to out: URL) async throws {
        // The assets are held until the end: a track is useless once its asset is gone.
        let heard = sound.map { AVURLAsset(url: $0, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true]) }
        guard let a = try await heard?.loadTracks(withMediaType: .audio).first else { try FileManager.default.moveItem(at: v, to: out); return }
        let c = AVMutableComposition(), src = AVURLAsset(url: v); guard let t = try await src.loadTracks(withMediaType: .video).first else { throw Store.ImportError.unreadable }
        let vr = try await t.load(.timeRange), ar = try await a.load(.timeRange)
        let x = c.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid); try x?.insertTimeRange(vr, of: t, at: .zero); x?.preferredTransform = orient
        let want = CMTimeRange(start: ar.start + Builder.time(from), duration: Builder.time(length)).intersection(ar)
        if want.duration > .zero { try c.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)?.insertTimeRange(want, of: a, at: .zero) }
        var last: Error?
        for preset in [AVAssetExportPresetPassthrough, AVAssetExportPresetHighestQuality] {      // copied as it is; written again only if the sound's format doesn't allow that
            guard let e = AVAssetExportSession(asset: c, presetName: preset) else { continue }
            try? FileManager.default.removeItem(at: out); e.outputURL = out; e.outputFileType = .mov; await e.export()
            if e.status == .completed { withExtendedLifetime((heard, src)) {}; return }
            print("ERASE join \(preset): \(e.error.map { "\($0)" } ?? "")"); last = e.error
        }
        withExtendedLifetime((heard, src)) {}; throw last ?? CocoaError(.fileWriteUnknown)
    }
}

extension Editor {
    /// Removes what is inside `box` on the canvas from the chosen clip.
    func erase(_ box: CGRect, moves: Bool) {
        guard let c = clip else { return }
        let id = project.id, canvas = project.aspect.size, local = min(max(0, clock.t - start(of: c.id)), max(0, c.duration - 0.05)), from = Store.url(id, c.media.file)
        slowly(L("අයින් කරනවා…", "Removing it…")) { tell in
            var m = c.media
            if c.media.kind == .photo {
                let name = UUID().uuidString + ".png", b = Eraser.onFrame(box, clip: c, at: local, canvas: canvas, natural: CGSize(width: m.width, height: m.height), orient: .identity); self.busyValue = nil
                try await Task.detached(priority: .userInitiated) { try Eraser.photo(from, box: b, to: Store.url(id, name)) }.value
                m.file = name; self.edit { p in Editor.change(c.id, in: &p) { $0.media = m } }; return
            }
            let asset = AVURLAsset(url: from); guard let t = try await asset.loadTracks(withMediaType: .video).first else { throw Store.ImportError.unreadable }
            let (size, tf) = try await t.load(.naturalSize, .preferredTransform); withExtendedLifetime(asset) {}
            let b = Eraser.onFrame(box, clip: c, at: local, canvas: canvas, natural: size, orient: tf), name = UUID().uuidString + ".mov"
            guard b.width > 0.005, b.height > 0.005 else { throw Store.ImportError.unreadable }
            let sound = c.media.hasAudio ? Store.url(id, c.sound?.file ?? c.media.file) : nil, at = c.sourceStart + c.sourceOffset(at: local)
            try await Task.detached(priority: .userInitiated) { try await Eraser.run(from, sound: sound, start: c.sourceStart, length: c.sourceDuration, box: b, at: at, moves: moves, to: Store.url(id, name), tell: tell) }.value
            try Task.checkCancellation()
            m.file = name; m.duration = c.sourceDuration
            self.edit { p in Editor.change(c.id, in: &p) { $0.media = m; $0.sourceStart = 0; $0.stab = nil; $0.sound = nil } }
            self.note = L("අයින් කළා. හරි නැත්නම් Undo කරලා කොටුව ටිකක් ලොකු කරලා බලන්න.", "Removed. If it isn't clean, undo and make the box a little bigger.")
        }
    }
}
