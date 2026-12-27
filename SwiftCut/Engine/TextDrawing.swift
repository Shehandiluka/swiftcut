import CoreImage
import UIKit

/// Draws a text or caption to a picture. The same picture is used in the preview and in the export.
enum TextDrawing {
    private static let cache: NSCache<NSString, CIImage> = { let c = NSCache<NSString, CIImage>(); c.countLimit = 120; return c }()

    static let fonts: [(id: String, name: String)] = [("SCSans", "නෝටෝ"), ("SCRound", "යල්දේවි"), ("SCHeavy", "ගැමුණු"), ("SCPoster", "පෝස්ටර්"), ("SCSerif", "සෙරිෆ්"), ("SCClassic", "අභය")]

    static func font(_ id: String, _ size: CGFloat) -> UIFont { UIFont(name: id, size: size) ?? .boldSystemFont(ofSize: size) }

    /// Which word is being said, or nil between words before the first one.
    static func activeWord(_ item: TextItem, at t: Double) -> Int? { item.words.lastIndex { $0.t <= t + 0.001 } }

    static func image(_ item: TextItem, at t: Double, canvas: CGSize) -> CIImage? {
        let words = item.style.words != .none && !item.words.isEmpty
        let active = words ? activeWord(item, at: t) : nil
        var shown = item.text.count
        if item.style.anim == .typewriter { shown = min(shown, Int(t * 18) + 1) }
        let key = "\(item.text)|\(item.style)|\(active ?? -1)|\(shown)|\(Int(canvas.width))" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let cg = draw(item, active: active, shown: shown, width: canvas.width) else { return nil }
        let img = CIImage(cgImage: cg)
        cache.setObject(img, forKey: key)
        return img
    }

    static func draw(_ item: TextItem, active: Int?, shown: Int, width: CGFloat) -> CGImage? {
        let s = item.style, unit = width / 1080, size = CGFloat(s.size) * unit
        var text = item.text
        if s.words == .oneByOne, !item.words.isEmpty { text = item.words[active ?? 0].text }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let para = NSMutableParagraphStyle()
        para.alignment = [.left, .center, .right][min(2, max(0, s.align))]
        para.lineBreakMode = .byWordWrapping
        para.lineSpacing = size * CGFloat(max(0, min(1, s.extra.leading))) * 0.8
        let str = NSMutableAttributedString(string: text, attributes: [.font: font(s.font, size), .foregroundColor: UIColor(hex: s.color), .paragraphStyle: para, .kern: size * CGFloat(max(0, min(1, s.extra.tracking))) * 0.35])
        let hidden = String(text.prefix(shown)).utf16.count
        if hidden < str.length { str.addAttribute(.foregroundColor, value: UIColor.clear, range: NSRange(location: hidden, length: str.length - hidden)) }

        var activeRange: NSRange?
        if let a = active, s.words != .oneByOne, s.words != .none { activeRange = range(ofWord: a, in: text) }
        if let r = activeRange, s.words == .colour || s.words == .grow { str.addAttribute(.foregroundColor, value: UIColor(hex: s.spoken), range: r) }
        if let r = activeRange, s.words == .grow { str.addAttribute(.font, value: font(s.font, size * 1.12), range: r) }

        let store = NSTextStorage(attributedString: str), manager = NSLayoutManager()
        let box = NSTextContainer(size: CGSize(width: width * 0.88, height: .greatestFiniteMagnitude))
        box.lineFragmentPadding = 0
        manager.addTextContainer(box); store.addLayoutManager(manager)
        manager.ensureLayout(for: box)
        let used = manager.usedRect(for: box)
        let pad = size * (0.45 + 0.5 * CGFloat(min(1, max(0, s.extra.glow))))
        let out = CGSize(width: ceil(used.width + pad * 2), height: ceil(used.height + pad * 2))
        guard out.width > 1, out.height > 1, out.width < 8000, out.height < 8000 else { return nil }
        let origin = CGPoint(x: pad - used.minX, y: pad - used.minY)
        let glyphs = manager.glyphRange(for: box)

        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = false; format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: out, format: format).image { ctx in
            let g = ctx.cgContext
            if !s.background.isEmpty {
                UIColor(hex: s.background).setFill()
                UIBezierPath(roundedRect: CGRect(origin: .zero, size: out).insetBy(dx: pad * 0.25, dy: pad * 0.35), cornerRadius: size * 0.22).fill()
            }
            if let r = activeRange, s.words == .box {
                // Sinhala vowel signs move around their letters, so the layout manager's word box is unreliable: measure the words instead.
                var line = NSRange()
                let glyph = manager.glyphIndexForCharacter(at: r.location)
                let row = manager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: &line)
                let first = manager.characterRange(forGlyphRange: line, actualGlyphRange: nil).location
                let lead = r.location > first ? str.attributedSubstring(from: NSRange(location: first, length: r.location - first)).size().width : 0
                let b = CGRect(x: row.minX + lead, y: row.minY, width: str.attributedSubstring(from: r).size().width, height: row.height).offsetBy(dx: origin.x, dy: origin.y)
                UIColor(hex: s.spoken).setFill()
                UIBezierPath(roundedRect: b.insetBy(dx: -size * 0.12, dy: size * 0.02), cornerRadius: size * 0.16).fill()
            }
            if s.shadow { g.setShadow(offset: CGSize(width: 0, height: size * 0.04), blur: size * 0.12, color: UIColor.black.withAlphaComponent(0.55).cgColor) }
            if s.strokeWidth > 0 {
                // The outline goes under the letters, so it never eats into them.
                let line = NSMutableAttributedString(attributedString: str)
                let all = NSRange(location: 0, length: hidden)
                line.addAttributes([.strokeColor: UIColor(hex: s.stroke), .strokeWidth: s.strokeWidth * 26, .foregroundColor: UIColor(hex: s.stroke)], range: all)
                store.setAttributedString(line)
                g.setLineJoin(.round)
                manager.drawGlyphs(forGlyphRange: glyphs, at: origin)
                g.setShadow(offset: .zero, blur: 0, color: nil)
                store.setAttributedString(str)
            }
            if s.extra.glow > 0.01 {
                for k in [0.55, 0.25] { g.setShadow(offset: .zero, blur: size * CGFloat(s.extra.glow) * CGFloat(k), color: UIColor(hex: s.extra.second.isEmpty ? s.color : s.extra.second).cgColor); manager.drawGlyphs(forGlyphRange: glyphs, at: origin) }
                g.setShadow(offset: .zero, blur: 0, color: nil)
            }
            if !s.extra.second.isEmpty, s.extra.glow <= 0.01, activeRange == nil {
                g.beginTransparencyLayer(auxiliaryInfo: nil)
                g.setShadow(offset: .zero, blur: 0, color: nil)
                manager.drawGlyphs(forGlyphRange: glyphs, at: origin)
                g.setBlendMode(.sourceIn)
                if let l = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [UIColor(hex: s.color).cgColor, UIColor(hex: s.extra.second).cgColor] as CFArray, locations: [0, 1]) {
                    g.drawLinearGradient(l, start: CGPoint(x: 0, y: pad), end: CGPoint(x: 0, y: out.height - pad), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                }
                g.endTransparencyLayer()
            } else { manager.drawGlyphs(forGlyphRange: glyphs, at: origin) }
        }.cgImage
    }

    static func range(ofWord n: Int, in text: String) -> NSRange? {
        var i = 0
        for part in text.split(whereSeparator: { $0 == " " || $0 == "\n" }) {
            if i == n { return NSRange(part.startIndex..<part.endIndex, in: text) }
            i += 1
        }
        return nil
    }

    /// Animations that change the drawing itself, not just its place.
    static func moving(_ img: CIImage, _ s: TextStyle, t: Double) -> CIImage {
        guard s.anim == .wave else { return img }
        let e = img.extent, n = 14, w = e.width / CGFloat(n); var o = CIImage.empty()
        for i in 0..<n {
            let part = img.cropped(to: CGRect(x: e.minX + CGFloat(i) * w, y: e.minY, width: w + 0.5, height: e.height))
            o = part.transformed(by: CGAffineTransform(translationX: 0, y: CGFloat(sin(t * 6 - Double(i) * 0.5)) * e.height * 0.06)).composited(over: o)
        }
        return o.cropped(to: e.insetBy(dx: 0, dy: -e.height * 0.08))
    }
    /// How the entrance animation changes the pose at `t`.
    static func animated(_ p: Pose, _ a: TextAnim, out: TextAnim? = nil, t: Double, length: Double) -> Pose {
        var q = p
        let into = min(1, max(0, t / 0.3)), ease = 1 - pow(1 - into, 3)
        let leave = min(1, max(0, (length - t) / 0.2))
        switch a {
        case .none, .typewriter, .wave: break
        case .slide: q.x -= (1 - ease) * 0.35; q.opacity *= ease * leave
        case .zoomOut: q.scale *= 1 + (1 - ease) * 1.4; q.opacity *= ease * leave
        case .spin: q.rotation -= (1 - ease) * 120; q.scale *= max(0.05, ease); q.opacity *= ease
        case .flicker: if t < 0.55 { q.opacity *= ImageWork.noise((t * 22).rounded(.down)) > 0.45 ? 1 : 0.12 }
        case .fade: q.opacity *= ease * leave
        case .pop:
            let over = into < 1 ? ease * (1 + 0.18 * sin(into * .pi)) : 1
            q.scale *= max(0.05, over); q.opacity *= min(1, into * 3)
        case .rise: q.y += (1 - ease) * 0.06; q.opacity *= ease * leave
        case .bounce:
            let b = min(1, t / 0.6)
            q.y -= abs(cos(b * .pi * 2.5)) * (1 - b) * 0.08; q.opacity *= min(1, t * 8)
        }
        if let x = out, x != .none, length - t < 0.35 {
            let k = max(0, (length - t) / 0.35), z = 1 - pow(1 - k, 3)
            switch x {
            case .pop, .zoomOut: q.scale *= max(0.05, z); q.opacity *= k
            case .rise, .bounce: q.y -= (1 - z) * 0.06; q.opacity *= k
            case .slide: q.x += (1 - z) * 0.35; q.opacity *= k
            case .spin: q.rotation += (1 - z) * 120; q.scale *= max(0.05, z); q.opacity *= k
            default: q.opacity *= k
            }
        }
        return q
    }
}
