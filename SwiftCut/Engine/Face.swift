import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit
import Vision

/// Skin retouching. Blotches between a pore and a cheek in size are flattened; pores and edges stay, so skin still looks like skin.
enum Face {
    /// What is known about one face, in shares of the picture, y up.
    struct Marks { var box: CGRect; var outline: [CGPoint] = []; var holes: [[CGPoint]] = []; var eyes: [[CGPoint]] = [] }

    private final class Kept { let m: [Marks]; init(_ m: [Marks]) { self.m = m } }
    private static let known: NSCache<NSString, Kept> = { let c = NSCache<NSString, Kept>(); c.countLimit = 900; return c }()
    /// Faces move little between frames: the preview looks fifteen times a second and remembers; the export looks at every frame.
    static func find(_ img: CIImage, key: String, at source: Double, exact: Bool) -> [Marks] {
        if exact { return find(img) }
        let k = "\(key)@\(Int((source * 15).rounded()))" as NSString
        if let h = known.object(forKey: k) { return h.m }
        let m = find(img); known.setObject(Kept(m), forKey: k); return m
    }
    static func find(_ img: CIImage) -> [Marks] {
        let r = VNDetectFaceLandmarksRequest(), k = min(1, 640 / max(img.extent.width, img.extent.height))
        try? VNImageRequestHandler(ciImage: img.transformed(by: CGAffineTransform(scaleX: k, y: k))).perform([r])
        return (r.results ?? []).filter { $0.boundingBox.width > 0.04 }.prefix(6).map { f in
            let b = f.boundingBox; var m = Marks(box: b); guard let l = f.landmarks else { return m }
            func pts(_ g: VNFaceLandmarkRegion2D?) -> [CGPoint] { (g?.normalizedPoints ?? []).map { CGPoint(x: b.minX + $0.x * b.width, y: b.minY + $0.y * b.height) } }
            m.outline = pts(l.faceContour); m.eyes = [pts(l.leftEye), pts(l.rightEye)].filter { $0.count > 3 }
            m.holes = ([pts(l.outerLips), pts(l.leftEyebrow), pts(l.rightEyebrow)] + m.eyes).filter { $0.count > 2 }; return m
        }
    }
    /// White where there is skin (or, with `eyes`, where the eyes are), softly edged and at most 320 pixels wide.
    static func mask(_ faces: [Marks], ratio: Double, eyes: Bool) -> CIImage? {
        let w = 320, h = max(8, Int(320 * ratio))
        guard let g = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        g.setFillColor(gray: 0, alpha: 1); g.fill(CGRect(x: 0, y: 0, width: w, height: h)); g.setLineJoin(.round)
        func at(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * CGFloat(w), y: p.y * CGFloat(h)) }
        var size: CGFloat = 0
        for f in faces {
            let fw = f.box.width * CGFloat(w); size = max(size, fw)
            if eyes { g.setFillColor(gray: 1, alpha: 1); for e in f.eyes { g.addLines(between: e.map(at)); g.closePath(); g.fillPath() }; continue }
            g.setFillColor(gray: 1, alpha: 1)
            if f.outline.count > 4, let a = f.outline.first, let z = f.outline.last {
                // The outline runs from ear to ear under the chin; the forehead is an arch over it.
                let p = f.outline.map(at), s = at(a), e = at(z), mid = CGPoint(x: (s.x + e.x) / 2, y: (s.y + e.y) / 2), chin = p.min { hypot($0.x - mid.x, $0.y - mid.y) > hypot($1.x - mid.x, $1.y - mid.y) }!
                let up = CGPoint(x: (mid.x - chin.x) * 0.95, y: (mid.y - chin.y) * 0.95)
                g.beginPath(); g.addLines(between: p); g.addCurve(to: s, control1: CGPoint(x: e.x + up.x, y: e.y + up.y), control2: CGPoint(x: s.x + up.x, y: s.y + up.y)); g.closePath(); g.fillPath()
            } else { g.fillEllipse(in: CGRect(x: f.box.minX * CGFloat(w), y: f.box.minY * CGFloat(h), width: fw, height: f.box.height * CGFloat(h) * 1.12)) }
            g.setFillColor(gray: 0, alpha: 1); g.setStrokeColor(gray: 0, alpha: 1); g.setLineWidth(max(1.5, fw * 0.035))
            for q in f.holes { g.addLines(between: q.map(at)); g.closePath(); g.drawPath(using: .fillStroke) }
        }
        guard let c = g.makeImage() else { return nil }
        let i = CIImage(cgImage: c, options: [.colorSpace: NSNull()]); return ImageWork.blur(i, Double(size) * (eyes ? 0.02 : 0.03), crop: i.extent)
    }
    static func retouch(_ img: CIImage, _ r: Retouch) -> CIImage { let f = find(img); return f.isEmpty ? img : retouch(img, r, faces: f) }
    static func retouch(_ img: CIImage, _ r: Retouch, faces: [Marks]) -> CIImage {
        let e = img.extent, ratio = e.height / e.width
        func fit(_ m: CIImage) -> CIImage { m.transformed(by: CGAffineTransform(scaleX: e.width / m.extent.width, y: e.height / m.extent.height)).transformed(by: CGAffineTransform(translationX: e.minX, y: e.minY)) }
        func through(_ top: CIImage, _ under: CIImage, _ m: CIImage) -> CIImage { let f = CIFilter.blendWithMask(); f.inputImage = top; f.backgroundImage = under; f.maskImage = m; return (f.outputImage ?? under).cropped(to: e) }
        guard let skin = mask(faces, ratio: ratio, eyes: false).map(fit) else { return img }
        let face = (faces.map(\.box.width).max() ?? 0.2) * e.width; var top = img
        if r.smooth > 0.01 {
            let small = ImageWork.blur(img, face * 0.006, crop: e), big = ImageWork.blur(img, face * 0.045, crop: e)
            // What lies between the two blurs, as a grey picture with 0.5 for "no change", taken out of the original.
            let inverted = CIFilter.colorInvert(); inverted.inputImage = small
            let diff = ImageWork.mix(inverted.outputImage ?? small, big, 0.5), calm = ImageWork.mix(CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5)).cropped(to: e), diff, 1 - min(1, r.smooth) * 0.85)
            let l = CIFilter.linearLightBlendMode(); l.inputImage = calm; l.backgroundImage = top; top = (l.outputImage ?? top).cropped(to: e)
        }
        if r.even > 0.01 {
            // Less red in the reds, a touch more of everything else.
            let k = CGFloat(r.even), m = CIFilter.colorMatrix(); m.inputImage = top
            m.rVector = CIVector(x: 1 - 0.035 * k, y: 0.04 * k, z: 0, w: 0); m.gVector = CIVector(x: 0.018 * k, y: 1 - 0.015 * k, z: 0, w: 0); m.bVector = CIVector(x: 0.012 * k, y: 0.01 * k, z: 1 - 0.015 * k, w: 0); top = m.outputImage ?? top
        }
        if r.light > 0.01 { let g = CIFilter.gammaAdjust(); g.inputImage = top; g.power = Float(1 - 0.22 * r.light); top = g.outputImage ?? top }
        var out = through(top.cropped(to: e), img, skin)
        if r.eyes > 0.01, let m = mask(faces, ratio: ratio, eyes: true).map(fit) {
            let s = CIFilter.unsharpMask(); s.inputImage = out.clampedToExtent(); s.radius = Float(face * 0.01); s.intensity = Float(0.8 * r.eyes)
            out = through(ImageWork.controls((s.outputImage ?? out).cropped(to: e), 1, Float(1 + 0.08 * r.eyes), Float(0.06 * r.eyes)), out, m)
        }
        return out
    }
}

/// Lifts the main thing out of a photo, for product shots.
enum Subject {
    /// A picture with a clear background, trimmed to the subject; nil when nothing stands out.
    static func cut(_ u: URL) -> CGImage? {
        let r = VNGenerateForegroundInstanceMaskRequest(), h = VNImageRequestHandler(url: u)
        guard (try? h.perform([r])) != nil, let o = r.results?.first, !o.allInstances.isEmpty, let b = try? o.generateMaskedImage(ofInstances: o.allInstances, from: h, croppedToInstancesExtent: true) else { return nil }
        let i = CIImage(cvPixelBuffer: b); guard i.extent.width > 40, i.extent.height > 40 else { return nil }
        return Compositor.context.createCGImage(i, from: i.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }
}
