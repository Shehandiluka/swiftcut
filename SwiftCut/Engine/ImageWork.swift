import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit
import Vision

extension UIColor {
    convenience init(hex: String) {
        let v = UInt32(hex, radix: 16) ?? 0
        self.init(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}
extension CIColor { static func hex(_ s: String) -> CIColor { CIColor(color: UIColor(hex: s)) } }

/// Per-picture work on Core Image, which runs on the GPU through Metal. No state except small caches.
enum ImageWork {
    static func mix(_ over: CIImage, _ under: CIImage, _ amount: Double) -> CIImage {
        if amount >= 0.999 { return over }
        let f = CIFilter.dissolveTransition()
        f.inputImage = under; f.targetImage = over; f.time = Float(amount)
        return f.outputImage ?? over
    }

    static func adjust(_ img: CIImage, _ a: Adjust) -> CIImage {
        guard a != Adjust() else { return img }
        var o = img
        if a.brightness != 0 || a.contrast != 0 || a.saturation != 0 {
            let f = CIFilter.colorControls(); f.inputImage = o
            f.brightness = Float(a.brightness * 0.25); f.contrast = Float(1 + a.contrast * 0.4); f.saturation = Float(1 + a.saturation)
            o = f.outputImage ?? o
        }
        if a.warmth != 0 { o = warm(o, a.warmth) }
        if a.highlights != 0 || a.shadows != 0 {
            let f = CIFilter.highlightShadowAdjust(); f.inputImage = o
            f.highlightAmount = Float(1 + min(0, a.highlights) * 0.7); f.shadowAmount = Float(a.shadows)
            o = f.outputImage ?? o
        }
        if a.sharpen > 0 {
            let f = CIFilter.sharpenLuminance(); f.inputImage = o; f.sharpness = Float(a.sharpen * 1.5); o = f.outputImage ?? o
        }
        if a.vignette > 0 { o = vignette(o, a.vignette) }
        return o.cropped(to: img.extent)
    }
    static func warm(_ img: CIImage, _ w: Double) -> CIImage {
        let f = CIFilter.temperatureAndTint(); f.inputImage = img
        f.neutral = CIVector(x: 6500 + w * 2200, y: 0); f.targetNeutral = CIVector(x: 6500, y: 0)
        return f.outputImage ?? img
    }
    static func vignette(_ img: CIImage, _ v: Double) -> CIImage {
        let f = CIFilter.vignetteEffect(); f.inputImage = img
        f.center = CGPoint(x: img.extent.midX, y: img.extent.midY)
        f.radius = Float(max(img.extent.width, img.extent.height) * 0.55); f.intensity = Float(v); f.falloff = 0.5
        return f.outputImage ?? img
    }
    static func controls(_ img: CIImage, _ sat: Float, _ con: Float, _ bri: Float = 0) -> CIImage {
        let f = CIFilter.colorControls(); f.inputImage = img; f.saturation = sat; f.contrast = con; f.brightness = bri
        return f.outputImage ?? img
    }
    static func matrix(_ img: CIImage, r: (CGFloat, CGFloat, CGFloat), bias: (CGFloat, CGFloat, CGFloat)) -> CIImage {
        let f = CIFilter.colorMatrix(); f.inputImage = img
        f.rVector = CIVector(x: r.0, y: 0, z: 0, w: 0); f.gVector = CIVector(x: 0, y: r.1, z: 0, w: 0); f.bVector = CIVector(x: 0, y: 0, z: r.2, w: 0)
        f.biasVector = CIVector(x: bias.0, y: bias.1, z: bias.2, w: 0)
        return f.outputImage ?? img
    }

    /// Saturation, contrast, brightness, warmth, colour gains, colour lifts.
    private struct Recipe { var sat: Float = 1, con: Float = 1, bri: Float = 0, warm = 0.0, gain: (CGFloat, CGFloat, CGFloat) = (1, 1, 1), lift: (CGFloat, CGFloat, CGFloat) = (0, 0, 0), vignette = 0.0, bloom: Float = 0, sharp: Float = 0 }
    private static func recipe(_ l: Look) -> Recipe {
        switch l {
        case .none: return Recipe()
        case .vivid: return Recipe(sat: 1.45, con: 1.1)
        case .warm: return Recipe(sat: 1.1, con: 1.03, warm: 0.55)
        case .cool: return Recipe(sat: 1.02, con: 1.05, warm: -0.55)
        case .film: return Recipe(sat: 0.82, con: 1.08, gain: (0.94, 0.92, 0.86), lift: (0.045, 0.035, 0.05))
        case .teal: return Recipe(sat: 1.12, con: 1.12, gain: (1.06, 0.98, 0.92), lift: (-0.03, 0.015, 0.05), vignette: 0.25)
        case .mono: return Recipe(sat: 0, con: 1.05)
        case .noir: return Recipe(sat: 0, con: 1.3, vignette: 0.6)
        case .fade: return Recipe(sat: 0.75, con: 0.95, gain: (0.86, 0.86, 0.86), lift: (0.09, 0.09, 0.1))
        case .sunset: return Recipe(sat: 1.2, con: 1.04, warm: 0.35, gain: (1.08, 0.95, 0.9), lift: (0.02, 0, 0.03))
        case .dreamy: return Recipe(sat: 1.05, con: 0.96, bloom: 0.7)
        case .crisp: return Recipe(sat: 1.12, con: 1.14, sharp: 0.8)
        case .portrait: return Recipe(sat: 1.04, con: 0.98, bri: 0.025, warm: 0.14, gain: (1.03, 1, 0.98), bloom: 0.22)
        case .golden: return Recipe(sat: 1.08, con: 1.05, warm: 0.7, gain: (1.05, 1, 0.86), lift: (0.02, 0.01, 0))
        case .moody: return Recipe(sat: 0.72, con: 1.2, bri: -0.04, warm: -0.12, gain: (0.96, 0.98, 1), lift: (0.01, 0.02, 0.035), vignette: 0.45)
        case .emerald: return Recipe(sat: 0.95, con: 1.08, gain: (0.88, 1.04, 0.92), lift: (0, 0.03, 0.02))
        case .ocean: return Recipe(sat: 1.1, con: 1.06, warm: -0.3, gain: (0.88, 1.01, 1.08), lift: (0, 0.01, 0.03))
        case .rose: return Recipe(sat: 1.02, con: 0.98, gain: (1.05, 0.94, 0.99), lift: (0.03, 0.005, 0.03), bloom: 0.2)
        case .vintage: return Recipe(sat: 0.66, con: 0.96, warm: 0.4, gain: (0.98, 0.9, 0.76), lift: (0.075, 0.05, 0.045), vignette: 0.4)
        case .chrome: return Recipe(sat: 0.86, con: 1.24, gain: (1, 1.01, 1.03), sharp: 0.5)
        case .midnight: return Recipe(sat: 0.8, con: 1.1, bri: -0.07, warm: -0.6, gain: (0.8, 0.9, 1.08), lift: (0, 0.005, 0.045), vignette: 0.4)
        case .pastel: return Recipe(sat: 0.82, con: 0.84, bri: 0.05, gain: (0.98, 0.97, 1), lift: (0.05, 0.04, 0.06))
        case .bleach: return Recipe(sat: 0.42, con: 1.32, bri: 0.01)
        case .cinnamon: return Recipe(sat: 0.92, con: 1.08, warm: 0.3, gain: (1.03, 0.92, 0.82), lift: (0.03, 0.01, 0.01), vignette: 0.2)
        case .silver: return Recipe(sat: 0, con: 0.94, bri: 0.03, gain: (0.95, 0.98, 1), lift: (0.03, 0.035, 0.045))
        case .neon: return Recipe(sat: 1.55, con: 1.16, gain: (1.04, 0.92, 1.1), lift: (0.01, 0, 0.05), bloom: 0.4)
        }
    }
    static func look(_ img: CIImage, _ look: Look, _ amount: Double) -> CIImage {
        guard look != .none, amount > 0.005 else { return img }
        let r = recipe(look); var o = img
        if r.warm != 0 { o = warm(o, r.warm) }
        o = matrix(controls(o, r.sat, r.con, r.bri), r: r.gain, bias: r.lift)
        if r.bloom > 0 { let b = CIFilter.bloom(); b.inputImage = o; b.radius = Float(img.extent.width / 60); b.intensity = r.bloom; o = (b.outputImage ?? o).cropped(to: img.extent) }
        if r.sharp > 0 { let f = CIFilter.sharpenLuminance(); f.inputImage = o; f.sharpness = r.sharp; o = f.outputImage ?? o }
        if r.vignette > 0 { o = vignette(o, r.vignette) }
        return mix(o.cropped(to: img.extent), img, amount)
    }

    // MARK: curves, HSL and LUT, all baked into one colour cube
    static func tone(_ y: [Double], _ x: Double) -> Double {
        guard y.count == 5 else { return x }
        let p = min(max(x, 0), 1) * 4, i = min(Int(p), 3), t = p - Double(i)
        // A monotone cubic, so the line never swings past its points.
        func d(_ k: Int) -> Double { y[k + 1] - y[k] }
        func slope(_ k: Int) -> Double {
            if k == 0 { return d(0) }; if k == 4 { return d(3) }
            let a = d(k - 1), b = d(k); return a * b <= 0 ? 0 : 2 * a * b / (a + b)
        }
        let a = y[i], b = y[i + 1], m = slope(i), n = slope(i + 1), t2 = t * t, t3 = t2 * t
        return min(1, max(0, (2 * t3 - 3 * t2 + 1) * a + (t3 - 2 * t2 + t) * m + (3 * t2 - 2 * t3) * b + (t3 - t2) * n))
    }
    static func colour(_ rgb: (Double, Double, Double), _ g: Grade, lut: Lut?) -> (Double, Double, Double) {
        var c = [rgb.0, rgb.1, rgb.2]
        if g.hsl.contains(where: { $0 != HSL() }) {
            let hi = max(c[0], c[1], c[2]), lo = min(c[0], c[1], c[2]), d = hi - lo, l = (hi + lo) / 2
            if d > 0.004 {
                var h = hi == c[0] ? (c[1] - c[2]) / d : hi == c[1] ? 2 + (c[2] - c[0]) / d : 4 + (c[0] - c[1]) / d
                h = (h * 60 + 360).truncatingRemainder(dividingBy: 360)
                var s = d / max(0.0001, 1 - abs(2 * l - 1)), dh = 0.0, ds = 0.0, dl = 0.0
                let hues = HSL.hues
                for k in 0..<8 where g.hsl.indices.contains(k) {
                    let here = hues[k], next = hues[(k + 1) % 8] + (k == 7 ? 360 : 0), before = hues[(k + 7) % 8] - (k == 0 ? 360 : 0)
                    var off = h - here; if off > 180 { off -= 360 }; if off < -180 { off += 360 }
                    let w = max(0, off >= 0 ? 1 - off / (next - here) : 1 + off / (here - before)), v = g.hsl[k]
                    dh += w * v.h * 30; ds += w * v.s; dl += w * v.l
                }
                let k = min(1, s * 2.5)              // greys have no hue to move
                h = (h + dh * k + 360).truncatingRemainder(dividingBy: 360); s = min(1, max(0, s * (1 + ds)))
                let l2 = min(1, max(0, l + dl * 0.28 * k * (1 - abs(2 * l - 1)) * 1.4))
                let q = (1 - abs(2 * l2 - 1)) * s, x = q * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1)), m = l2 - q / 2
                let t: [Double] = h < 60 ? [q, x, 0] : h < 120 ? [x, q, 0] : h < 180 ? [0, q, x] : h < 240 ? [0, x, q] : h < 300 ? [x, 0, q] : [q, 0, x]
                c = t.map { $0 + m }
            }
        }
        if g.curves.count == 4 { for k in 0..<3 { c[k] = tone(g.curves[k + 1], tone(g.curves[0], c[k])) } }
        if let lut { let o = lut.at(c[0], c[1], c[2]), a = g.lutAmount; c = [c[0] + (o.0 - c[0]) * a, c[1] + (o.1 - c[1]) * a, c[2] + (o.2 - c[2]) * a] }
        return (min(1, max(0, c[0])), min(1, max(0, c[1])), min(1, max(0, c[2])))
    }
    static func grade(_ img: CIImage, _ g: Grade, lut: Lut?) -> CIImage {
        guard !g.isFlat else { return img }
        let n = 24, key = "g\(g)"
        lock.lock(); var data = cubes[key]; lock.unlock()
        if data == nil {
            var v = [Float](repeating: 1, count: n * n * n * 4), i = 0
            for b in 0..<n { for gr in 0..<n { for r in 0..<n {
                let o = colour((Double(r) / Double(n - 1), Double(gr) / Double(n - 1), Double(b) / Double(n - 1)), g, lut: lut)
                v[i] = Float(o.0); v[i + 1] = Float(o.1); v[i + 2] = Float(o.2); i += 4
            } } }
            data = v.withUnsafeBufferPointer { Data(buffer: $0) }
            lock.lock(); if cubes.count > 60 { cubes.removeAll() }; cubes[key] = data; lock.unlock()
        }
        let f = CIFilter.colorCubeWithColorSpace(); f.inputImage = img; f.cubeDimension = Float(n); f.cubeData = data!
        f.colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        return f.outputImage ?? img
    }

    // MARK: masks
    private static let masks: NSCache<NSString, CIImage> = { let c = NSCache<NSString, CIImage>(); c.countLimit = 30; return c }()
    static func path(_ m: Mask, in s: CGSize) -> CGPath {
        let p = CGMutablePath(), big = max(s.width, s.height) * 3
        let w = CGFloat(m.w) * s.width, h = CGFloat(m.h) * s.width
        switch m.shape {
        case .none: p.addRect(CGRect(x: -big, y: -big, width: big * 2, height: big * 2))
        case .line: p.addRect(CGRect(x: -big, y: 0, width: big * 2, height: big))
        case .mirror: p.addRect(CGRect(x: -big, y: -h / 2, width: big * 2, height: h))
        case .circle: p.addEllipse(in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
        case .rect: let r = min(w, h) / 2 * CGFloat(min(1, max(0, m.round))); p.addRoundedRect(in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), cornerWidth: r, cornerHeight: r)
        case .heart:
            p.move(to: CGPoint(x: 0, y: h * 0.5))
            p.addCurve(to: CGPoint(x: 0, y: -h * 0.24), control1: CGPoint(x: -w * 0.95, y: -h * 0.05), control2: CGPoint(x: -w * 0.42, y: -h * 0.78))
            p.addCurve(to: CGPoint(x: 0, y: h * 0.5), control1: CGPoint(x: w * 0.42, y: -h * 0.78), control2: CGPoint(x: w * 0.95, y: -h * 0.05))
        case .star:
            for i in 0..<10 { let a = CGFloat(i) * .pi / 5 - .pi / 2, r: CGFloat = i % 2 == 0 ? 0.5 : 0.21, q = CGPoint(x: cos(a) * w * r, y: sin(a) * h * r); i == 0 ? p.move(to: q) : p.addLine(to: q) }
            p.closeSubpath()
        }
        let c = CGFloat(m.rotation) * .pi / 180
        var t = CGAffineTransform(rotationAngle: c).concatenating(CGAffineTransform(translationX: s.width * (0.5 + CGFloat(m.x)), y: s.height * (0.5 + CGFloat(m.y))))
        return p.copy(using: &t) ?? p
    }
    static func mask(_ img: CIImage, _ m: Mask) -> CIImage {
        guard m.shape != .none else { return img }
        let e = img.extent, k = 640 / max(e.width, e.height), size = CGSize(width: max(2, (e.width * k).rounded()), height: max(2, (e.height * k).rounded()))
        let key = "\(m)|\(Int(size.width))x\(Int(size.height))" as NSString
        var pic = masks.object(forKey: key)
        if pic == nil {
            let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
            let u = UIGraphicsImageRenderer(size: size, format: f).image { c in
                (m.inverted ? UIColor.white : .black).setFill(); c.fill(CGRect(origin: .zero, size: size))
                (m.inverted ? UIColor.black : .white).setFill(); c.cgContext.addPath(path(m, in: size)); c.cgContext.fillPath()
            }
            if let cg = u.cgImage { let i = CIImage(cgImage: cg); pic = blur(i, m.feather * Double(size.width) * 0.22, crop: i.extent); masks.setObject(pic!, forKey: key) }
        }
        return pic.map { masked(img, $0) } ?? img
    }

    // MARK: green screen — a colour cube that makes the chosen hue see-through and takes its spill off the edges
    private static var cubes: [String: Data] = [:]
    private static let lock = NSLock()
    static func chroma(_ img: CIImage, _ c: Chroma) -> CIImage {
        let n = 32, key = String(format: "%.0f-%.2f-%.2f", c.hue, c.tolerance, c.softness)
        lock.lock(); var data = cubes[key]; lock.unlock()
        if data == nil {
            var v = [Float](); v.reserveCapacity(n * n * n * 4)
            for b in 0..<n { for g in 0..<n { for r in 0..<n {
                let rgb = [Double(r), Double(g), Double(b)].map { $0 / Double(n - 1) }
                let a = chromaAlpha(rgb[0], rgb[1], rgb[2], c)
                let grey = (rgb[0] + rgb[1] + rgb[2]) / 3
                let spill = a < 1 ? 0.8 : 0
                for x in rgb { v.append(Float((x + (grey - x) * spill) * a)) }
                v.append(Float(a))
            } } }
            data = v.withUnsafeBufferPointer { Data(buffer: $0) }
            lock.lock(); if cubes.count > 40 { cubes.removeAll() }; cubes[key] = data; lock.unlock()
        }
        let f = CIFilter.colorCubeWithColorSpace(); f.inputImage = img; f.cubeDimension = Float(n); f.cubeData = data!
        f.colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        return f.outputImage ?? img
    }
    static func chromaAlpha(_ r: Double, _ g: Double, _ b: Double, _ c: Chroma) -> Double {
        let hi = max(r, g, b), lo = min(r, g, b), d = hi - lo
        guard hi > 0.08, d / max(hi, 0.001) > 0.18 else { return 1 }
        var h = hi == r ? (g - b) / d : hi == g ? 2 + (b - r) / d : 4 + (r - g) / d
        h = (h * 60 + 360).truncatingRemainder(dividingBy: 360)
        let away = min(abs(h - c.hue), 360 - abs(h - c.hue)) / 180
        let edge = c.tolerance * 0.5
        return min(1, max(0, (away - edge) / max(0.01, c.softness)))
    }

    // MARK: background removal, on the phone
    /// Masks already found, by clip and moment, so scrubbing and replaying don't ask Vision again. Small grey pictures, about 40 MB at most.
    private static let cutouts: NSCache<NSString, CIImage> = { let c = NSCache<NSString, CIImage>(); c.totalCostLimit = 40_000_000; return c }()
    static func cutout(_ img: CIImage, key: String, at source: Double, photo: Bool, best: Bool) -> CIImage {
        // The preview shares one mask between frames closer than a thirtieth of a second; the export looks at every frame.
        let k = "\(key)@\(photo ? 0 : best ? Int((source * 1000).rounded()) : Int((source * 30).rounded()))-\(best || photo)" as NSString
        if let m = cutouts.object(forKey: k) { return masked(img, m) }
        let req = VNGeneratePersonSegmentationRequest()
        req.qualityLevel = photo || best ? .accurate : .balanced
        req.outputPixelFormat = kCVPixelFormatType_OneComponent8
        try? VNImageRequestHandler(ciImage: img).perform([req])
        guard let b = req.results?.first?.pixelBuffer else { return img }
        let m = CIImage(cvPixelBuffer: b)
        if photo || !best { cutouts.setObject(m, forKey: k, cost: CVPixelBufferGetDataSize(b)) }
        return masked(img, m)
    }
    private static func masked(_ img: CIImage, _ mask: CIImage) -> CIImage {
        let e = img.extent
        let m = mask.transformed(by: CGAffineTransform(scaleX: e.width / mask.extent.width, y: e.height / mask.extent.height))
            .transformed(by: CGAffineTransform(translationX: e.minX, y: e.minY))
        let f = CIFilter.blendWithRedMask(); f.inputImage = img; f.maskImage = m; f.backgroundImage = CIImage.empty()
        return (f.outputImage ?? img).cropped(to: e)
    }

    static func fade(_ img: CIImage, _ a: Double) -> CIImage {
        if a >= 0.999 { return img }
        let f = CIFilter.colorMatrix(); f.inputImage = img; f.aVector = CIVector(x: 0, y: 0, z: 0, w: CGFloat(max(0, a)))
        return f.outputImage ?? img
    }

    static func blend(_ top: CIImage, over base: CIImage, _ mode: Blend) -> CIImage {
        let f: (CIFilter & CICompositeOperation)
        switch mode {
        case .normal: return top.composited(over: base)
        case .screen: f = CIFilter.screenBlendMode()
        case .multiply: f = CIFilter.multiplyBlendMode()
        case .overlay: f = CIFilter.overlayBlendMode()
        case .softLight: f = CIFilter.softLightBlendMode()
        case .add: f = CIFilter.linearDodgeBlendMode()
        case .darken: f = CIFilter.darkenBlendMode()
        case .lighten: f = CIFilter.lightenBlendMode()
        case .difference: f = CIFilter.differenceBlendMode()
        }
        f.inputImage = top; f.backgroundImage = base
        return f.outputImage ?? top.composited(over: base)
    }

    static func blur(_ img: CIImage, _ r: Double, crop: CGRect) -> CIImage {
        guard r > 0.3 else { return img }
        return img.clampedToExtent().applyingGaussianBlur(sigma: r).cropped(to: crop)
    }
    /// Red and blue pulled apart sideways.
    static func split(_ img: CIImage, _ dx: Double) -> CIImage {
        let e = img.extent
        let wide = img.clampedToExtent()
        func only(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CIImage { matrix(wide, r: (r, g, b), bias: (0, 0, 0)) }
        func add(_ a: CIImage, _ b: CIImage) -> CIImage {
            let f = CIFilter.maximumCompositing(); f.inputImage = a; f.backgroundImage = b; return f.outputImage ?? a
        }
        let r = only(1, 0, 0).transformed(by: CGAffineTransform(translationX: dx, y: 0))
        let b = only(0, 0, 1).transformed(by: CGAffineTransform(translationX: -dx, y: 0))
        return add(add(r, b), only(0, 1, 0)).cropped(to: e)
    }
    static func scaled(_ img: CIImage, _ s: Double, dx: Double = 0, dy: Double = 0, turn: Double = 0, about c: CGPoint) -> CIImage {
        let t = CGAffineTransform(translationX: -c.x, y: -c.y)
            .concatenating(CGAffineTransform(scaleX: s, y: s)).concatenating(CGAffineTransform(rotationAngle: -turn * .pi / 180))
            .concatenating(CGAffineTransform(translationX: c.x + dx, y: c.y + dy))
        return img.transformed(by: t)
    }
    /// A repeatable 0..<1 value for a number, so preview and export shake the same way.
    static func noise(_ n: Double) -> Double { let x = sin(n * 127.1 + 311.7) * 43758.5453; return x - x.rounded(.down) }

    static func fx(_ img: CIImage, _ fx: Fx, t: Double, length: Double, amount k: Double = 1) -> CIImage {
        let e = img.extent, w = e.width, c = CGPoint(x: e.midX, y: e.midY)
        let step = (t * 12).rounded(.down), beat = exp(-6 * (t * 2).truncatingRemainder(dividingBy: 1))
        func through(_ f: CIFilter, wide: Bool = true) -> CIImage { f.setValue(wide ? img.clampedToExtent() : img, forKey: kCIInputImageKey); return (f.outputImage ?? img).cropped(to: e) }
        switch fx {
        case .none: return img
        case .pulse: return scaled(img, 1 + 0.09 * beat * k, about: c).cropped(to: e)
        case .shake:
            let dx = (noise(step) - 0.5) * w * 0.045 * k, dy = (noise(step + 50) - 0.5) * w * 0.045 * k
            return scaled(img, 1 + 0.08 * k, dx: dx, dy: dy, turn: (noise(step + 90) - 0.5) * 2.4 * k, about: c).cropped(to: e)
        case .rgb: return split(img, w * (0.008 + 0.005 * sin(t * 9)) * k)
        case .glitch:
            guard noise(step) > 0.45 else { return img }
            var o = split(img, w * 0.02 * k)
            for i in 0..<5 {
                let y = e.minY + noise(step * 7 + Double(i)) * e.height, h = e.height * (0.015 + 0.06 * noise(step + Double(i) * 3))
                let band = CGRect(x: e.minX, y: y, width: w, height: h)
                let dx = (noise(step + Double(i) * 11) - 0.5) * w * 0.25 * k
                o = o.cropped(to: band).transformed(by: CGAffineTransform(translationX: dx, y: 0)).composited(over: o)
            }
            return o.cropped(to: e)
        case .vhs:
            let base = split(controls(img, 1 + 0.25 * Float(k), 1 - 0.06 * Float(k), 0.02), w * 0.004 * k)
            return scan(grained(base, step, 0.16 * k, wide: 6), t, 0.10 * k)
        case .grain: return grained(img, step, 0.22 * k, wide: 1.6)
        case .bars: return scan(controls(img, 1.1, 1.06), t, 0.22 * k)
        case .flash: return controls(img, 1, 1, Float(max(0, 1 - (t * 2).truncatingRemainder(dividingBy: 1) / 0.35) * 0.75 * k)).cropped(to: e)
        case .strobe: return Int(t * 8) % 2 == 0 ? img : mix(controls(img, 0.4, 1.3, -0.25).cropped(to: e), img, k)
        case .mirror:
            let half = img.cropped(to: CGRect(x: e.minX, y: e.minY, width: w / 2, height: e.height))
            let m = CGAffineTransform(scaleX: -1, y: 1).concatenating(CGAffineTransform(translationX: 2 * c.x, y: 0))
            return half.transformed(by: m).composited(over: half).cropped(to: e)
        case .drift: return scaled(img, 1.02 + 0.16 * k * t / max(0.1, length), about: c).cropped(to: e)
        case .blurIn: return blur(img, max(0, 1 - t / 0.6) * w * 0.035 * k, crop: e)
        case .soul:
            let p = (t * 1.6).truncatingRemainder(dividingBy: 1)
            return fade(scaled(img, 1 + 0.35 * p, about: c), (1 - p) * 0.45 * k).composited(over: img).cropped(to: e)
        case .zoomBlur: let f = CIFilter.zoomBlur(); f.center = c; f.amount = Float(w / 1080 * 46 * k * (0.35 + 0.65 * beat)); return through(f)
        case .kaleido: let f = CIFilter.kaleidoscope(); f.center = CGPoint(x: c.x, y: c.y + e.height * 0.06 * sin(t)); f.count = Int(4 + 4 * k); f.angle = Float(t * 0.35); return through(f)
        case .pixel: let f = CIFilter.pixellate(); f.center = c; f.scale = Float(max(2, w * 0.045 * k * (0.5 + 0.5 * beat))); return through(f)
        case .halftone: let f = CIFilter.dotScreen(); f.center = c; f.angle = 0.4; f.width = Float(max(3, w * 0.012)); f.sharpness = 0.75; return mix(blend(through(f), over: img, .softLight).cropped(to: e), img, k * 0.6)
        case .edges:
            let f = CIFilter.edges(); f.intensity = Float(5 * k)
            let hue = CIFilter.hueAdjust(); hue.inputImage = controls(through(f), 2.4, 1.1); hue.angle = Float(t * 1.5)
            return blend(hue.outputImage ?? img, over: controls(img, 0.7, 1, Float(-0.16 * k)), .screen).cropped(to: e)
        case .leak:
            let g = CIFilter.radialGradient(), x = e.minX + w * (0.1 + 0.9 * (0.5 + 0.5 * sin(t * 1.1)))
            g.center = CGPoint(x: x, y: e.minY + e.height * (0.62 + 0.25 * cos(t * 0.8))); g.radius0 = 0; g.radius1 = Float(w * 0.85)
            g.color0 = CIColor(red: 1, green: 0.42, blue: 0.16, alpha: 0.8 * k); g.color1 = CIColor(red: 1, green: 0.2, blue: 0.3, alpha: 0)
            return blend((g.outputImage ?? img).cropped(to: e), over: img, .screen).cropped(to: e)
        case .spectrum: let f = CIFilter.hueAdjust(); f.inputImage = img; f.angle = Float(t * 2.4 * k); return (f.outputImage ?? img).cropped(to: e)
        case .bulge: let f = CIFilter.bumpDistortion(); f.center = c; f.radius = Float(w * 0.62); f.scale = Float(0.55 * k * (0.4 + 0.6 * beat)); return through(f)
        case .motion: let f = CIFilter.motionBlur(); f.radius = Float(w * 0.03 * k * abs(sin(t * 3))); f.angle = 0; return through(f)
        case .dim: return vignette(img, k * (0.75 + 0.25 * sin(t * 4))).cropped(to: e)
        }
    }
    private static func grained(_ img: CIImage, _ step: Double, _ a: Double, wide: Double) -> CIImage {
        let e = img.extent, u = max(1, e.width / 540)
        guard let g = CIFilter.randomGenerator().outputImage else { return img }
        let n = g.transformed(by: CGAffineTransform(translationX: -noise(step) * 500, y: -noise(step + 1) * 500)).transformed(by: CGAffineTransform(scaleX: u * wide / 1.6, y: u))
            .cropped(to: CGRect(origin: .zero, size: e.size)).transformed(by: CGAffineTransform(translationX: e.minX, y: e.minY))
        let solid = matrix(controls(n, 0, 1), r: (1, 1, 1), bias: (0, 0, 0)).composited(over: CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5)).cropped(to: e))
        return blend(fade(solid, a), over: img, .overlay).cropped(to: e)
    }
    private static func scan(_ img: CIImage, _ t: Double, _ a: Double) -> CIImage {
        let e = img.extent, f = CIFilter.stripesGenerator()
        f.center = CGPoint(x: 0, y: 0); f.width = Float(max(1.5, e.height / 420)); f.sharpness = 0.6; f.color0 = CIColor(red: 0, green: 0, blue: 0, alpha: a); f.color1 = CIColor(red: 0, green: 0, blue: 0, alpha: 0)
        let s = (f.outputImage ?? img).transformed(by: CGAffineTransform(rotationAngle: .pi / 2)).transformed(by: CGAffineTransform(translationX: 0, y: (t * 30).truncatingRemainder(dividingBy: 20)))
        return s.cropped(to: e).composited(over: img).cropped(to: e)
    }
}

/// A .cube colour table made in another program.
final class Lut {
    let n: Int, v: [Float]
    init?(_ text: String) {
        var size = 0, out: [Float] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let p = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard let first = p.first, !first.hasPrefix("#") else { continue }
            if first == "LUT_3D_SIZE", p.count > 1 { size = Int(p[1]) ?? 0; guard (2...65).contains(size) else { return nil }; out.reserveCapacity(size * size * size * 3) }
            else if p.count == 3, let r = Float(p[0]), let g = Float(p[1]), let b = Float(p[2]), r.isFinite, g.isFinite, b.isFinite { out += [r, g, b]; if size > 0, out.count > size * size * size * 3 { return nil } }
        }
        guard size > 1, out.count == size * size * size * 3 else { return nil }
        n = size; v = out
    }
    func at(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        func s(_ x: Double) -> (Int, Double) { let p = min(max(x, 0), 1) * Double(n - 1), i = min(Int(p), n - 2); return (i, p - Double(i)) }
        let (ri, rf) = s(r), (gi, gf) = s(g), (bi, bf) = s(b); var o = (0.0, 0.0, 0.0)
        for k in 0..<8 {
            let dr = k & 1, dg = (k >> 1) & 1, db = (k >> 2) & 1
            let w = (dr == 1 ? rf : 1 - rf) * (dg == 1 ? gf : 1 - gf) * (db == 1 ? bf : 1 - bf)
            let i = ((bi + db) * n * n + (gi + dg) * n + ri + dr) * 3
            o.0 += w * Double(v[i]); o.1 += w * Double(v[i + 1]); o.2 += w * Double(v[i + 2])
        }
        return o
    }
    private static let cache = NSCache<NSURL, Lut>()
    static func load(_ u: URL) -> Lut? {
        if let c = cache.object(forKey: u as NSURL) { return c }
        guard ((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) < 12_000_000, let t = try? String(contentsOf: u, encoding: .utf8), let l = Lut(t) else { return nil }
        cache.setObject(l, forKey: u as NSURL); return l
    }
}
