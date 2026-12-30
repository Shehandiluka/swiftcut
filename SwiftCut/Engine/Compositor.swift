import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins

/// A frozen picture of the project that the compositor draws from.
final class Scene: @unchecked Sendable {
    struct Layer {
        var clip: Clip
        var start: Double
        var length: Double
        var track: CMPersistentTrackID?       // nil for photos
        var orient: CGAffineTransform         // how the camera held the video
        var photo: URL?
        var lut: URL?
        var stab: URL?
        var into: Transition?
        var out: Transition?
        var end: Double { start + length }
        func on(_ t: Double) -> Bool { t >= start - 0.0005 && t < end - 0.0005 }
    }
    let main: [Layer], overlays: [Layer], texts: [TextItem], effects: [FxItem], background: String, best: Bool
    init(main: [Layer], overlays: [Layer], texts: [TextItem], effects: [FxItem] = [], background: String, best: Bool) {
        self.main = main; self.overlays = overlays; self.texts = texts; self.effects = effects; self.background = background; self.best = best
    }

    private static let photos: NSCache<NSURL, CIImage> = { let c = NSCache<NSURL, CIImage>(); c.countLimit = 12; return c }()
    static func photo(_ url: URL) -> CIImage? {
        if let c = photos.object(forKey: url as NSURL) { return c }
        guard let i = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else { return nil }
        photos.setObject(i, forKey: url as NSURL); return i
    }

    func render(at t: Double, size: CGSize, frame: (CMPersistentTrackID) -> CVPixelBuffer?) -> CIImage {
        let canvas = CGRect(origin: .zero, size: size)
        let black = CIImage(color: background == "blur" ? .black : .hex(background)).cropped(to: canvas)
        var out = black
        let live = main.filter { $0.on(t) }
        // The end of the video can fall a hair after the last clip: keep showing it rather than a black frame.
        let shown = live.isEmpty && !main.isEmpty && t >= main.last!.end - 0.05 && t < main.last!.end + 0.05 ? [main.last!] : live
        // A splitting clip opens over the next one, so it is drawn last.
        let order = shown.count == 2 && shown[0].out?.kind == .split ? [shown[1], shown[0]] : shown
        for layer in order {
            if let m = layer.clip.move, let img = perform(layer, m, t: t, size: size, frame: frame) { out = img.cropped(to: canvas); continue }
            guard let raw = picture(layer, t: t, frame: frame) else { continue }
            let local = min(max(0, t - layer.start), layer.length)
            var img = place(raw, layer.clip, local, size, blurBack: background == "blur", over: black)
            var clear = false
            if let tr = layer.into, local < tr.duration { img = Scene.transition(img, tr.kind, local / tr.duration, entering: true, canvas); clear = true }
            if let tr = layer.out, local > layer.length - tr.duration {
                img = Scene.transition(img, tr.kind, (local - (layer.length - tr.duration)) / tr.duration, entering: false, canvas)
            }
            out = layer.clip.blend == .normal || clear ? img.composited(over: out) : ImageWork.blend(img, over: out, layer.clip.blend)
            out = out.cropped(to: canvas)
        }
        for layer in overlays where layer.on(t) {
            guard let raw = picture(layer, t: t, frame: frame) else { continue }
            let img = Scene.put(raw, layer.clip.pose(at: t - layer.start), size, fill: false)
            out = ImageWork.blend(img.cropped(to: canvas), over: out, layer.clip.blend).cropped(to: canvas)
        }
        for f in effects where t >= f.start - 0.0005 && t < f.end - 0.0005 {
            out = ImageWork.fx(out.cropped(to: canvas), f.fx, t: t - f.start, length: f.duration, amount: f.amount).composited(over: black).cropped(to: canvas)
        }
        for item in texts where t >= item.start - 0.0005 && t < item.end - 0.0005 {
            let local = t - item.start
            guard let img = TextDrawing.image(item, at: local, canvas: size) else { continue }
            let p = TextDrawing.animated(item.pose(at: local), item.style.anim, out: item.style.extra.out, loop: item.style.extra.loop, t: local, length: item.duration)
            out = Scene.put(TextDrawing.moving(img, item.style, t: local), p, size, fill: false, natural: true).composited(over: out).cropped(to: canvas)
        }
        return out
    }

    // MARK: motion
    private func perform(_ l: Layer, _ m: Move, t: Double, size: CGSize, frame: (CMPersistentTrackID) -> CVPixelBuffer?) -> CIImage? {
        guard Stagehand.shared.isReady, let at = main.firstIndex(where: { $0.clip.id == l.clip.id }) else { return nil }
        let local = min(max(0, t - l.start), l.length), long = min(best ? 2400 : 1500, max(size.width, size.height) * 1.2), short = min(1100, size.width * 0.9)
        let me: Moves.Still, small: Moves.Still
        if l.photo != nil {
            guard let a = still(l, long) else { return nil }; me = a; small = m.stage == .full || m.stage == .depth ? a : still(l, short) ?? a
        } else {
            guard let p = picture(l, t: t, plain: true, frame: frame), let x = Stagehand.shared.texture(p, longest: max(size.width, size.height)) else { return nil }
            me = Moves.Still(id: UUID().uuidString, big: x, wide: Double(p.extent.width), tall: Double(p.extent.height), focus: Props.shared.focus(p, key: "video-\(l.clip.media.file)-\(Int(l.clip.sourceStart))")); small = me
        }
        // The project's other photos, each once, starting after this one.
        var rest: [Moves.Still] = [], seen: Set<String> = [l.clip.media.file]
        if m.stage != .full, m.stage != .card, m.stage != .depth { for k in 1..<max(2, main.count) { let o = main[(at + k) % main.count]; if o.photo != nil, seen.insert(o.clip.media.file).inserted, let s = still(o, short) { rest.append(s) } } }
        let before = at > 0 && main[at - 1].photo != nil && (m.stage == .cube || m.stage == .slats || m.stage == .trio) ? still(main[at - 1], m.stage == .cube ? long : short) : nil
        let out = Moves.draw(m, me: me, small: small, others: rest, before: before, soft: { Props.shared.blurred($0) }, layers: {
            guard let u = l.photo else { return nil }; return Props.shared.layers(l.clip, u, longest: long) { self.picture(l, t: l.start, plain: true, frame: { _ in nil }) }
        }, at: local, length: l.length, index: at, pose: l.clip.pose, size: size, best: best)
        return out.map { l.clip.fx == .none ? $0 : ImageWork.fx($0, l.clip.fx, t: local, length: l.length, amount: l.clip.pro.fxAmount) }
    }
    private func still(_ l: Layer, _ longest: CGFloat) -> Moves.Still? {
        guard let u = l.photo else { return nil }
        return Props.shared.still(l.clip, u, longest: longest) { self.picture(l, t: l.start, plain: true, frame: { _ in nil }) }
    }
    /// Gets the small copies ready before a wall of them is needed.
    func warm(_ width: CGFloat) {
        guard main.contains(where: { $0.clip.move.map { ![.full, .card, .depth].contains($0.stage) } ?? false }) else { return }
        Task.detached(priority: .utility) { [self] in for l in main where l.photo != nil { autoreleasepool { _ = still(l, min(1100, width * 0.9)) } } }
    }

    /// The clip's own picture: straightened, cut out, coloured. Its size is unchanged. `plain` leaves out the effect, which a performance gets afterwards.
    private func picture(_ l: Layer, t: Double, plain: Bool = false, frame: (CMPersistentTrackID) -> CVPixelBuffer?) -> CIImage? {
        var img: CIImage, wide = 1.0
        if let u = l.photo { guard let p = Scene.photo(u) else { return nil }; img = p }
        else if let id = l.track, let b = frame(id) {
            img = CIImage(cvPixelBuffer: b)
            // The camera's transform is written for a y-down picture; Core Image is y-up.
            let h = img.extent.height; wide = img.extent.width
            let flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: h)
            img = img.transformed(by: flip.concatenating(l.orient))
            img = img.transformed(by: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: img.extent.maxY + img.extent.minY))
        } else { return nil }
        let c = l.clip
        img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
        if let s = c.stab, let u = l.stab, let p = Stabilizer.plan(u, s.strength) {
            img = Stabilizer.apply(img, p, source: c.sourceStart + c.sourceOffset(at: min(max(0, t - l.start), l.length)), orient: l.orient, naturalWidth: wide)
        }
        if c.quarterTurns % 4 != 0 {
            img = img.transformed(by: CGAffineTransform(rotationAngle: -CGFloat(c.quarterTurns % 4) * .pi / 2))
            img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
        }
        if c.flipped { img = img.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: img.extent.width, ty: 0)) }
        let source = l.photo == nil ? c.sourceStart + c.sourceOffset(at: min(max(0, t - l.start), l.length)) : 0
        let seen = "\(c.media.file)-\(c.quarterTurns)-\(c.flipped)-\(c.stab?.strength ?? 0)"
        if let r = c.retouch { img = Face.retouch(img, r, faces: Face.find(img, key: seen, at: source, exact: best)) }
        if c.cutout { img = ImageWork.cutout(img, key: seen, at: source, photo: l.photo != nil, best: best) }
        if let k = c.crop?.safe, !k.isWhole {
            let e = img.extent, box = CGRect(x: e.minX + e.width * k.x, y: e.minY + e.height * (1 - k.y - k.h), width: e.width * k.w, height: e.height * k.h)
            img = img.cropped(to: box).transformed(by: CGAffineTransform(translationX: -box.minX, y: -box.minY))
        }
        if let k = c.chroma { img = ImageWork.chroma(img, k) }
        img = ImageWork.adjust(img, c.adjust)
        img = ImageWork.grade(img, c.pro.grade, lut: l.lut.flatMap(Lut.load))
        img = ImageWork.look(img, c.look, Level.value(c.lookKeys, rest: c.lookAmount, at: t - l.start))
        if !plain { img = ImageWork.fx(img, c.fx, t: t - l.start, length: l.length, amount: c.pro.fxAmount) }
        return ImageWork.mask(img, c.pro.mask)
    }

    private func place(_ img: CIImage, _ c: Clip, _ local: Double, _ size: CGSize, blurBack: Bool, over black: CIImage) -> CIImage {
        let canvas = CGRect(origin: .zero, size: size)
        let front = Scene.put(img, c.pose(at: local), size, fill: c.fill).cropped(to: canvas)
        if blurBack {
            // Blurred at a quarter of the size: it looks the same and costs a fraction.
            let small = CGSize(width: size.width / 4, height: size.height / 4)
            let b = ImageWork.blur(Scene.put(img, Pose(scale: 1.08), small, fill: true), small.width * 0.045, crop: CGRect(origin: .zero, size: small))
            let back = ImageWork.controls(b.clampedToExtent().transformed(by: CGAffineTransform(scaleX: 4, y: 4)).cropped(to: canvas), 0.9, 1, -0.12)
            return front.composited(over: back.composited(over: black))
        }
        // Without a cut-out or a blend mode the clip carries its background with it, so transitions move the whole frame.
        if c.cutout || c.chroma != nil || c.blend != .normal || c.pro.mask.shape != .none { return front }
        return front.composited(over: black)
    }

    /// Fits a picture to the canvas and moves it to its pose. `natural` keeps the picture's own size (texts).
    static func put(_ img: CIImage, _ p: Pose, _ size: CGSize, fill: Bool, natural: Bool = false) -> CIImage {
        let e = img.extent
        guard e.width > 0, e.height > 0, !e.isInfinite else { return img }
        let sx = size.width / e.width, sy = size.height / e.height
        let s = (natural ? 1 : fill ? max(sx, sy) : min(sx, sy)) * CGFloat(max(0.01, p.scale))
        let t = CGAffineTransform(translationX: -e.midX, y: -e.midY)
            .concatenating(CGAffineTransform(scaleX: s, y: s))
            .concatenating(CGAffineTransform(rotationAngle: -CGFloat(p.rotation) * .pi / 180))
            .concatenating(CGAffineTransform(translationX: size.width * (0.5 + CGFloat(p.x)), y: size.height * (0.5 - CGFloat(p.y))))
        return ImageWork.fade(img.transformed(by: t, highQualityDownsample: s < 0.7), p.opacity)
    }

    static func transition(_ img: CIImage, _ kind: TransitionKind, _ raw: Double, entering: Bool, _ c: CGRect) -> CIImage {
        let p = min(1, max(0, raw)), e = p * p * (3 - 2 * p), w = c.width, h = c.height, mid = CGPoint(x: c.midX, y: c.midY)
        func move(_ x: CGFloat, _ y: CGFloat) -> CIImage { img.transformed(by: CGAffineTransform(translationX: x, y: y)) }
        func masked(_ m: CIImage) -> CIImage {
            let f = CIFilter.blendWithMask(); f.inputImage = img; f.maskImage = m.cropped(to: c); f.backgroundImage = CIImage.empty(); return (f.outputImage ?? img).cropped(to: c)
        }
        switch kind {
        case .none: return img
        case .dissolve: return entering ? ImageWork.fade(img, e) : img
        case .slide: return entering ? move((1 - e) * w, 0) : img
        case .slideUp: return entering ? move(0, -(1 - e) * h) : img
        case .push: return move(entering ? (1 - e) * w : -e * w, 0)
        case .zoom:
            let s = entering ? 0.6 + 0.4 * e : 1 + 0.8 * e
            return ImageWork.fade(ImageWork.scaled(img, s, about: mid).cropped(to: c), entering ? min(1, p * 1.6) : 1)
        case .spin:
            let s = entering ? 0.4 + 0.6 * e : 1 + 0.8 * e
            return ImageWork.fade(ImageWork.scaled(img, s, turn: entering ? -90 * (1 - e) : 25 * e, about: mid).cropped(to: c), entering ? min(1, p * 1.6) : 1)
        case .wipe:
            guard entering else { return img }
            let soft = w * 0.12, x = -soft + (w + soft * 2) * e
            let g = CIFilter.linearGradient()
            g.point0 = CGPoint(x: x - soft, y: 0); g.point1 = CGPoint(x: x + soft * 0.01, y: 0); g.color0 = .white; g.color1 = .black
            return masked(g.outputImage ?? CIImage(color: .white))
        case .circle:
            guard entering else { return img }
            let r = hypot(w, h) / 2 * e
            let g = CIFilter.radialGradient()
            g.center = mid; g.radius0 = Float(max(0, r - 4)); g.radius1 = Float(max(1, r)); g.color0 = .white; g.color1 = .black
            return masked(g.outputImage ?? CIImage(color: .white))
        case .blur:
            let b = ImageWork.blur(img, (entering ? 1 - e : e) * w * 0.045, crop: c)
            return entering ? ImageWork.fade(b, e) : b
        case .flash:
            let light = Float(entering ? max(0, 1 - (p - 0.5) * 2) : min(1, p * 2))
            if entering && p < 0.5 { return CIImage.empty() }
            return ImageWork.controls(img, 1, 1, light).cropped(to: c)
        case .whip:
            let f = CIFilter.motionBlur(); f.inputImage = img.clampedToExtent(); f.radius = Float(w * 0.09 * sin(p * .pi)); f.angle = 0
            return (f.outputImage ?? img).cropped(to: c).transformed(by: CGAffineTransform(translationX: entering ? (1 - e) * w : -e * w, y: 0))
        case .pushUp: return move(0, entering ? -(1 - e) * h : e * h)
        case .warp:
            let f = CIFilter.zoomBlur(); f.inputImage = ImageWork.scaled(img, entering ? 1.5 - 0.5 * e : 1 + 0.7 * e, about: mid).clampedToExtent(); f.center = mid; f.amount = Float(w / 1080 * 70 * sin(p * .pi))
            return ImageWork.fade((f.outputImage ?? img).cropped(to: c), entering ? min(1, max(0, (p - 0.35) * 3)) : 1)
        case .pixel:
            let f = CIFilter.pixellate(); f.inputImage = img.clampedToExtent(); f.center = mid; f.scale = Float(max(1, w * 0.09 * sin(p * .pi)))
            return ImageWork.fade((f.outputImage ?? img).cropped(to: c), entering ? (p > 0.5 ? 1 : 0) : 1)
        case .split:
            if entering { return img }
            let l = img.cropped(to: CGRect(x: 0, y: 0, width: w / 2, height: h)), r = img.cropped(to: CGRect(x: w / 2, y: 0, width: w / 2, height: h))
            return l.transformed(by: CGAffineTransform(translationX: -e * w / 2, y: 0)).composited(over: r.transformed(by: CGAffineTransform(translationX: e * w / 2, y: 0)))
        case .blinds:
            guard entering else { return img }
            var m = CIImage(color: .black).cropped(to: c); let n = 9, bh = h / CGFloat(n)
            for i in 0..<n { let q = min(1, max(0, e * 1.6 - Double(i) / Double(n) * 0.6)); if q > 0 { m = CIImage(color: .white).cropped(to: CGRect(x: 0, y: CGFloat(i) * bh, width: w, height: bh * CGFloat(q) + 1)).composited(over: m) } }
            return masked(m)
        case .ink:
            guard entering, let n = CIFilter.randomGenerator().outputImage else { return img }
            let soft = ImageWork.controls(n.transformed(by: CGAffineTransform(scaleX: w / 9, y: w / 9)).cropped(to: c.insetBy(dx: -w / 4, dy: -w / 4)), 0, 1).clampedToExtent().applyingGaussianBlur(sigma: Double(w) / 16).cropped(to: c)
            let opaque = ImageWork.matrix(soft, r: (1, 1, 1), bias: (0, 0, 0)).composited(over: CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5)).cropped(to: c))
            let clamp = CIFilter.colorClamp(); clamp.inputImage = ImageWork.controls(opaque, 0, 9, Float(e * 1.3 - 0.65))
            return masked(clamp.outputImage ?? opaque)
        case .fadeBlack:
            let q = entering ? max(0, p * 2 - 1) : max(0, 1 - p * 2)
            if entering && p < 0.5 { return CIImage.empty() }
            return ImageWork.matrix(img, r: (q, q, q), bias: (0, 0, 0)).cropped(to: c)
        case .glitch:
            if entering && p < 0.5 { return CIImage.empty() }
            let k = 1 - abs(p - 0.5) * 2, step = (p * 8).rounded(.down)
            return ImageWork.scaled(ImageWork.split(img, w * 0.05 * k), 1 + 0.12 * k, dx: (ImageWork.noise(step) - 0.5) * w * 0.12 * k, about: mid).cropped(to: c)
        }
    }
}

final class Instruction: NSObject, AVVideoCompositionInstructionProtocol {
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID = kCMPersistentTrackID_Invalid
    let scene: Scene
    init(range: CMTimeRange, tracks: [CMPersistentTrackID], scene: Scene) {
        timeRange = range; self.scene = scene
        requiredSourceTrackIDs = tracks.map { NSNumber(value: $0) }
    }
}

final class Compositor: NSObject, AVVideoCompositing {
    static let context = CIContext(options: [.cacheIntermediates: false, .name: "SwiftCut", .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])  // colour work on screen values, as people judge it
    static let space = CGColorSpace(name: CGColorSpace.itur_709)!
    private let queue = DispatchQueue(label: "swiftcut.render", qos: .userInteractive)
    private let lock = NSLock()
    private var cancelled = 0, issued = 0

    let sourcePixelBufferAttributes: [String: any Sendable]? = [kCVPixelBufferPixelFormatTypeKey as String: [Int(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange), Int(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange), Int(kCVPixelFormatType_32BGRA)], kCVPixelBufferMetalCompatibilityKey as String: true]
    let requiredPixelBufferAttributesForRenderContext: [String: any Sendable] = [kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA), kCVPixelBufferMetalCompatibilityKey as String: true]

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}
    func startRequest(_ r: AVAsynchronousVideoCompositionRequest) {
        lock.lock(); issued += 1; let mine = issued; lock.unlock()
        queue.async { [self] in
            autoreleasepool {
                lock.lock(); let skip = mine <= cancelled; lock.unlock()
                if skip { r.finishCancelledRequest(); return }
                guard let i = r.videoCompositionInstruction as? Instruction, let out = r.renderContext.newPixelBuffer() else {
                    r.finish(with: NSError(domain: "SwiftCut", code: 1)); return
                }
                let size = CGSize(width: CVPixelBufferGetWidth(out), height: CVPixelBufferGetHeight(out))
                let img = i.scene.render(at: r.compositionTime.seconds, size: size) { r.sourceFrame(byTrackID: $0) }
                Compositor.context.render(img, to: out, bounds: CGRect(origin: .zero, size: size), colorSpace: Compositor.space)
                r.finish(withComposedVideoFrame: out)
            }
        }
    }
    func cancelAllPendingVideoCompositionRequests() { lock.lock(); cancelled = issued; lock.unlock() }
}
