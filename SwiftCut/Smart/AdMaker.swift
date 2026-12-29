import UIKit

/// A product and its price, made into a short vertical ad.
struct Ad: Equatable {
    enum Style: String, CaseIterable, Identifiable { case bold, fresh, luxe
        var id: String { rawValue }
        var name: String { rawValue.capitalized }
        var music: String { self == .bold ? "beat" : self == .fresh ? "lofi" : "calm" }
        var back: [String] { self == .bold ? ["FFD23F", "FF7A2F"] : self == .fresh ? ["DDF5E3", "7CCBA2"] : ["2B2620", "0D0B09"] }
        var ink: String { self == .luxe ? "F6E7C1" : "15161A" }
        var pop: String { self == .bold ? "E5262B" : self == .fresh ? "0B7A4B" : "D9A441" }
        var popInk: String { self == .luxe ? "15110A" : "FFFFFF" }
        var title: String { self == .bold ? "SCHeavy" : self == .fresh ? "SCRound" : "SCClassic" }
        var look: Look { self == .bold ? .vivid : self == .fresh ? .crisp : .golden }
        var joins: [TransitionKind] { self == .bold ? [.whip, .zoom, .push] : self == .fresh ? [.slideUp, .circle, .dissolve] : [.dissolve, .blur] }
    }
    var product = "", shop = "", price = "", old = "", phone = "", style = Style.bold
    var lines: [String] = []          // hook, why, today, call to action
    static let hooks = ["අලුත්ම!", "බලන්නකෝ!", "මේක දැක්කද?"], whys = ["හොඳම තත්ත්වය, සාධාරණ මිල", "ඔයා හොයපු දේ මෙතන", "කවුරුත් කැමති වෙන එකක්"], days = ["තොග ඉවර වෙන්න කලින්", "අදම ගන්න", "දැන්ම අරගන්න"], calls = ["දැන්ම message එකක් දාන්න", "අපිට කතා කරන්න"]
    /// Four usable lines whatever was written: missing ones are taken from the app's own.
    var copy: [String] {
        let n = abs(product.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }), own = [Ad.hooks[n % 3], Ad.whys[n % 3], Ad.days[n % 3], Ad.calls[n % 2]]
        return (0..<4).map { i in i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).isEmpty ? lines[i] : own[i] }
    }
    /// 2500 becomes රු. 2,500; anything with words in it is left alone.
    static func money(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ""); guard let v = Double(t), v.isFinite, v >= 0, v < 1e10 else { return s.trimmingCharacters(in: .whitespaces) }
        let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = Locale(identifier: "en_US"); f.maximumFractionDigits = v == v.rounded() ? 0 : 2; return "රු. " + (f.string(from: NSNumber(value: v)) ?? t)
    }
    /// How much cheaper it is now, when both prices are plain numbers.
    var saving: Int? {
        func n(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)) }
        guard let a = n(old), let b = n(price), a > b, b > 0 else { return nil }; let p = Int(((a - b) / a * 100).rounded(.down)); return p >= 1 ? p : nil
    }
    static func write(_ a: Ad) async throws -> [String] {
        let s = try await Cloud.ask("Write a short Sinhala video ad in everyday spoken Sinhala for a small Sri Lankan shop. Write exactly four lines and nothing else: a hook of at most 4 words; what is good about it, at most 6 words; a reason to buy today, at most 5 words; a call to action, at most 5 words. No emojis, no numbering, do not invent prices or facts.\nProduct: \(a.product.prefix(120))\nShop: \(a.shop.prefix(80))")
        return clean(s)
    }
    static func clean(_ s: String) -> [String] {
        s.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: #"\*\*|^[0-9]+[.)]\s*|^[-*•]\s*"#, with: "", options: .regularExpression) }.filter { !$0.isEmpty }.prefix(4).map { String($0.prefix(60)) }
    }

    /// Puts it all together. `cuts` are pictures of the product without its background, where that worked.
    func project(_ media: [Media], cuts: [Media?], id: UUID) async throws -> Project {
        var p = Project(name: product.isEmpty ? "Ad" : product); p.id = id; p.aspect = .tall; p.background = "blur"
        guard !media.isEmpty else { throw Store.ImportError.unreadable }
        let wall = try Ad.wall(style.back, into: id), c = copy, beat = 60 / (Music.find(style.music)?.bpm ?? 120)
        func beats(_ n: Double, near s: Double) -> Double { max(1, (s / beat / n).rounded()) * n * beat }
        let long = beats(2, near: 2.6), short = beats(1, near: 1.5)
        var at = 0.0, k = 0
        func scene(_ m: Media, _ d: Double, _ fill: Bool, last: Bool = false) {
            let j = last ? Transition() : Transition(kind: style.joins[k % style.joins.count], duration: 0.35)
            var x = Clip(media: m, sourceDuration: d + j.duration * (last ? 0 : 1)); x.fill = fill; x.transition = j
            if m.kind == .video { x.volume = 0; x.sourceDuration = min(x.sourceDuration, m.duration) }
            if m.file != wall.file { x.look = style.look; x.lookAmount = 0.5; x.keys = [Key(t: 0, pose: Pose(scale: 1.02), ease: .linear), Key(t: x.duration, pose: Pose(scale: 1.12), ease: .linear)] }
            p.clips.append(x); at += x.duration - (last ? 0 : min(j.duration, x.duration * 0.45)); k += 1
        }
        /// The product itself, standing on the coloured wall.
        func stand(_ i: Int, _ from: Double, _ d: Double, y: Double, scale: Double) {
            let i = i % media.count, free: Media? = i < cuts.count ? cuts[i] : nil, m = free ?? media[i]
            var o = Clip(media: m, sourceDuration: m.kind == .photo ? d : min(d, m.duration)); o.start = from; o.volume = 0; let s = free == nil ? scale * min(1.6, max(1, m.width / max(1, m.height))) : m.height > m.width * 1.3 ? scale * 0.72 : scale
            o.keys = [Key(t: 0, pose: Pose(y: y + 0.06, scale: s * 0.7, rotation: -4, opacity: 0), ease: .overshoot), Key(t: min(0.45, d / 2), pose: Pose(y: y, scale: s), ease: .linear), Key(t: d, pose: Pose(y: y - 0.008, scale: s * 1.05), ease: .linear)]
            if free == nil { o.pro.mask.shape = .rect; o.pro.mask.w = 1; o.pro.mask.h = 1; o.pro.mask.round = 0.08; o.pro.mask.feather = 0 }
            p.overlays.append(o)
        }
        func say(_ s: String, _ from: Double, _ d: Double, y: Double, size: Double, font: String? = nil, ink: String? = nil, anim: TextAnim = .rise, wide: Double = 22, _ f: (inout TextItem) -> Void = { _ in }) {
            guard !s.isEmpty else { return }
            var t = TextItem(text: s, start: from, duration: max(0.4, d)); t.style.font = font ?? style.title; t.style.color = ink ?? style.ink; t.style.shadow = false; t.style.anim = anim; t.style.extra.out = .fade; t.pose.y = y
            t.style.size = min(size, size * wide / Double(max(1, s.count))); f(&t); p.texts.append(t)
        }
        // 1. The hook, over the best photo.
        let dark = style == .luxe ? "F6E7C1" : "FFFFFF"
        scene(media[0], long, true); p.clips[0].adjust.brightness = -0.12; p.clips[0].adjust.vignette = 0.5
        say(c[0], 0.1, long - 0.15, y: -0.06, size: 215, ink: dark, anim: .zoomOut, wide: 9) { $0.style.shadow = true; $0.style.strokeWidth = style == .bold ? 0.35 : 0 }
        say(self.product, 0.45, long - 0.5, y: 0.11, size: 92, ink: style.popInk, anim: .slide, wide: 16) { $0.style.extra.badge = .pill; $0.style.background = style.pop }
        // 2. The product from every side.
        let rest = media.count > 1 ? Array(1..<min(media.count, 6)) : [0]
        for (n, i) in rest.enumerated() {
            let s = at; if n % 2 == 0 { scene(wall, short + 0.4, true); stand(i, s + 0.05, short + 0.2, y: -0.05, scale: 0.86) } else { scene(media[i], short, true) }
            if n == 0 { say(c[1], s + 0.2, short + 0.1, y: 0.34, size: 76) }
        }
        // 3. The price.
        if !price.isEmpty {
            let s = at; scene(wall, long + 0.4, true); stand(0, s + 0.05, long + 0.2, y: -0.14, scale: 0.74)
            if !old.isEmpty {
                say(Ad.money(old), s + 0.35, long - 0.1, y: 0.165, size: 104, anim: .fade)
                var x = TextItem(text: "strike", start: s + 0.75, duration: max(0.4, long - 0.5), style: Stickers.shape(.line)); x.style.color = style.pop; x.style.size = 96; x.pose = Pose(y: 0.165); x.sticker = true; p.texts.append(x)
            }
            say(Ad.money(price), s + 0.7, long - 0.45, y: 0.285, size: 150, ink: style.popInk, anim: .pop, wide: 11) { $0.style.extra.badge = .ribbon; $0.style.background = style.pop }
            if let v = saving { say("-\(v)%", s + 1.0, long - 0.75, y: -0.36, size: 92, font: "SCHeavy", ink: style.popInk, anim: .pop) { $0.style.extra.badge = .burst; $0.style.background = style.pop; $0.style.extra.loop = .beat; $0.pose.x = 0.27; $0.pose.rotation = 10 } }
        }
        // 4. Where to get it.
        let s = at; scene(wall, long + 0.8, true, last: true)
        say(shop, s + 0.15, long + 0.6, y: -0.21, size: 150, wide: 12)
        say(c[2], s + 0.4, long + 0.35, y: -0.06, size: 78, font: "SCRound")
        say(phone, s + 0.65, long + 0.1, y: 0.09, size: 116, font: "SCHeavy", ink: style.popInk, anim: .pop, wide: 14) { $0.style.extra.badge = .pill; $0.style.background = style.pop; $0.style.extra.loop = .beat }
        say(c[3], s + 0.9, long - 0.15, y: 0.24, size: 82, font: "SCRound")
        if let u = Music.url(style.music) { var a = try await Store.importAudio(u, name: Music.title(style.music), into: id, origin: Music.origin(style.music), library: style.music); a.duration = min(a.total, p.mainEnd); a.volume = 0.8; a.fadeOut = 0.8; p.audios = [a] }
        return p
    }
    /// A plain coloured wall with light falling on it.
    static func wall(_ c: [String], into id: UUID) throws -> Media {
        let s = CGSize(width: 1080, height: 1920), f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        let i = UIGraphicsImageRenderer(size: s, format: f).image { x in
            let g = x.cgContext, sp = CGColorSpace(name: CGColorSpace.sRGB), k = c.map { UIColor(hex: $0).cgColor }
            if let l = CGGradient(colorsSpace: sp, colors: [k[0], k[1]] as CFArray, locations: [0, 1]) { g.drawRadialGradient(l, startCenter: CGPoint(x: 540, y: 760), startRadius: 0, endCenter: CGPoint(x: 540, y: 900), endRadius: 1300, options: [.drawsAfterEndLocation]) }
            if let l = CGGradient(colorsSpace: sp, colors: [UIColor.black.withAlphaComponent(0.22).cgColor, UIColor.black.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1]) { g.saveGState(); g.translateBy(x: 540, y: 1240); g.scaleBy(x: 1, y: 0.16); g.drawRadialGradient(l, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 430, options: []); g.restoreGState() }
        }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg"); defer { try? FileManager.default.removeItem(at: u) }
        try i.jpegData(compressionQuality: 0.92)?.write(to: u); try FileManager.default.createDirectory(at: Store.folder(id), withIntermediateDirectories: true); return try Store.importImage(u, into: id)
    }
    /// Lifts the products out of their photos. Slow, so it runs off the main thread.
    static func cutouts(_ media: [Media], id: UUID) async -> [Media?] {
        await Task.detached(priority: .userInitiated) {
            media.map { m -> Media? in
                guard m.kind == .photo, let c = Subject.cut(Store.url(id, m.file)), let d = UIImage(cgImage: c).pngData() else { return nil }
                let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png"); defer { try? FileManager.default.removeItem(at: u) }
                return (try? d.write(to: u)).flatMap { try? Store.importImage(u, into: id) }
            }
        }.value
    }
}
