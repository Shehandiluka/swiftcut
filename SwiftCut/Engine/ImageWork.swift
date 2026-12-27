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

    static func look(_ img: CIImage, _ look: Look, _ amount: Double) -> CIImage {
        var o = img
        switch look {
        case .none: return img
        case .vivid: o = controls(img, 1.45, 1.1)
        case .warm: o = controls(warm(img, 0.55), 1.1, 1.03)
        case .cool: o = controls(warm(img, -0.55), 1.02, 1.05)
        case .film: o = matrix(controls(img, 0.82, 1.08), r: (0.94, 0.92, 0.86), bias: (0.045, 0.035, 0.05))
        case .teal:
            let f = CIFilter.colorPolynomial(); f.inputImage = controls(img, 1.1, 1.08)
            f.redCoefficients = CIVector(x: -0.03, y: 0.92, z: 0.18, w: 0)
            f.greenCoefficients = CIVector(x: 0.02, y: 0.98, z: 0, w: 0)
            f.blueCoefficients = CIVector(x: 0.08, y: 1.0, z: -0.2, w: 0)
            o = f.outputImage ?? img
        case .mono: o = controls(img, 0, 1.05)
        case .noir: o = vignette(controls(img, 0, 1.3, 0), 0.6)
        case .fade: o = matrix(controls(img, 0.75, 0.95), r: (0.86, 0.86, 0.86), bias: (0.09, 0.09, 0.1))
        case .sunset: o = matrix(controls(warm(img, 0.35), 1.2, 1.04), r: (1.08, 0.95, 0.9), bias: (0.02, 0, 0.03))
        case .dreamy:
            let b = CIFilter.bloom(); b.inputImage = controls(img, 1.05, 0.96); b.radius = Float(img.extent.width / 60); b.intensity = 0.7
            o = b.outputImage ?? img
        case .crisp:
            let f = CIFilter.sharpenLuminance(); f.inputImage = controls(img, 1.12, 1.14); f.sharpness = 0.8; o = f.outputImage ?? img
        }
        return mix(o.cropped(to: img.extent), img, amount)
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
    private static let photoMasks = NSCache<NSString, CIImage>()
    static func cutout(_ img: CIImage, photo: String?, best: Bool) -> CIImage {
        if let p = photo, let m = photoMasks.object(forKey: p as NSString) { return masked(img, m) }
        let req = VNGeneratePersonSegmentationRequest()
        req.qualityLevel = photo != nil || best ? .accurate : .balanced
        req.outputPixelFormat = kCVPixelFormatType_OneComponent8
        try? VNImageRequestHandler(ciImage: img).perform([req])
        guard let b = req.results?.first?.pixelBuffer else { return img }
        let m = CIImage(cvPixelBuffer: b)
        if let p = photo { photoMasks.setObject(m, forKey: p as NSString) }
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

    static func fx(_ img: CIImage, _ fx: Fx, t: Double, length: Double) -> CIImage {
        let e = img.extent, w = e.width, c = CGPoint(x: e.midX, y: e.midY)
        let step = (t * 12).rounded(.down)
        switch fx {
        case .none: return img
        case .pulse:
            let p = exp(-6 * (t * 2).truncatingRemainder(dividingBy: 1))
            return scaled(img, 1 + 0.07 * p, about: c).cropped(to: e)
        case .shake:
            let dx = (noise(step) - 0.5) * w * 0.035, dy = (noise(step + 50) - 0.5) * w * 0.035
            return scaled(img, 1.06, dx: dx, dy: dy, turn: (noise(step + 90) - 0.5) * 2, about: c).cropped(to: e)
        case .rgb: return split(img, w * (0.006 + 0.004 * sin(t * 9)))
        case .glitch:
            guard noise(step) > 0.55 else { return img }
            var o = split(img, w * 0.018)
            for i in 0..<4 {
                let y = e.minY + noise(step * 7 + Double(i)) * e.height, h = e.height * (0.02 + 0.06 * noise(step + Double(i) * 3))
                let band = CGRect(x: e.minX, y: y, width: w, height: h)
                let dx = (noise(step + Double(i) * 11) - 0.5) * w * 0.2
                o = o.cropped(to: band).transformed(by: CGAffineTransform(translationX: dx, y: 0)).composited(over: o)
            }
            return o.cropped(to: e)
        case .vhs:
            let g = CIFilter.randomGenerator().outputImage ?? CIImage.empty()
            let grain = controls(g.transformed(by: CGAffineTransform(translationX: -noise(step) * 500, y: -noise(step + 1) * 500)).transformed(by: CGAffineTransform(scaleX: 6, y: 1.5)).cropped(to: e.offsetBy(dx: -e.minX, dy: -e.minY)).transformed(by: CGAffineTransform(translationX: e.minX, y: e.minY)), 0, 1)
            let base = split(controls(img, 1.25, 0.94, 0.02), w * 0.004)
            return blend(fade(grain, 0.13), over: base, .softLight).cropped(to: e)
        case .flash:
            let p = max(0, 1 - t / 0.35)
            return controls(img, 1, 1, Float(p * 0.9)).cropped(to: e)
        case .strobe: return Int(t * 8) % 2 == 0 ? img : controls(img, 0.4, 1.3, -0.25).cropped(to: e)
        case .mirror:
            let half = img.cropped(to: CGRect(x: e.minX, y: e.minY, width: w / 2, height: e.height))
            let m = CGAffineTransform(scaleX: -1, y: 1).concatenating(CGAffineTransform(translationX: 2 * c.x, y: 0))
            return half.transformed(by: m).composited(over: half).cropped(to: e)
        case .drift: return scaled(img, 1.02 + 0.12 * t / max(0.1, length), about: c).cropped(to: e)
        case .blurIn: return blur(img, max(0, 1 - t / 0.6) * w * 0.03, crop: e)
        }
    }
}
