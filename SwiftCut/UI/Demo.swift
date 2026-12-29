import UIKit

/// Test runs only: starts the app with a finished project made of drawn scenes. Does nothing without the -demo argument.
enum Demo {
    private(set) static var project: Project?
    /// A day's worth of made-up clips, for looking at the vlog screens without anyone's own videos.
    static var vlog: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-vlog")
        #else
        return false
        #endif
    }
    static func day(into id: UUID) async -> [Media]? {
        #if DEBUG
        return await Task.detached { () -> [Media]? in
            var out: [Media] = []; for k in 0..<4 { if let m = try? media(id, k, seconds: 6) { out.append(m) } }
            for k in 0..<4 { if let u = Samples.url(k), let m = try? Store.importImage(u, into: id) { out.append(m) } }; return out
        }.value
        #else
        return nil
        #endif
    }
    static func prepare() {
        #if DEBUG
        let a = ProcessInfo.processInfo.arguments
        if a.contains("-english") { UserDefaults.standard.set("en", forKey: "language") } else if a.contains("-sinhala") { UserDefaults.standard.set("si", forKey: "language") }
        guard a.contains("-demo") else { return }
        try? FileManager.default.removeItem(at: Store.projects)
        project = try? make(); if let p = project { try? Store.save(p) }
        #endif
    }
    #if DEBUG
    static func scene(_ g: CGContext, _ s: CGSize, _ t: Double, _ kind: Int) {
        let sky: [[String]] = [["F6A24B", "7A3B69"], ["9AD1D4", "2C7DA0"], ["CDE7BE", "4B8F6B"]]
        let c = sky[kind % 3].map { UIColor(hex: $0).cgColor }
        g.drawLinearGradient(CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: c as CFArray, locations: [0, 1])!, start: .zero, end: CGPoint(x: 0, y: s.height), options: [])
        g.setFillColor(UIColor(hex: "FFE9B8").cgColor); g.fillEllipse(in: CGRect(x: s.width * (0.2 + 0.1 * t), y: s.height * 0.62, width: s.width * 0.3, height: s.width * 0.3))
        for i in 0..<3 {
            g.setFillColor(UIColor(hex: ["3B4A6B", "2A3654", "1B243B"][i]).cgColor)
            g.move(to: .zero)
            for x in stride(from: 0.0, through: 1.0, by: 0.04) { g.addLine(to: CGPoint(x: x * s.width, y: s.height * (0.34 - 0.09 * Double(i) + 0.06 * sin(x * (5 + Double(i) * 3) + t * 0.6 + Double(kind + i) * 2)))) }
            g.addLine(to: CGPoint(x: s.width, y: 0)); g.closePath(); g.fillPath()
        }
    }
    static func media(_ id: UUID, _ kind: Int, seconds: Double) throws -> Media {
        try FileManager.default.createDirectory(at: Store.folder(id), withIntermediateDirectories: true)
        let s = CGSize(width: 540, height: 960), n = "scene\(kind).mov"
        try MediaFactory.video(Store.url(id, n), size: s, seconds: seconds, fps: 30) { g, t in
            guard let u = Samples.url(kind + 5), let i = UIImage(contentsOfFile: u.path)?.cgImage else { scene(g, s, t, kind); return }
            let k = CGFloat(1.05 + 0.05 * t), w: CGFloat = s.width * k, h: CGFloat = s.height * k; g.interpolationQuality = .medium
            let x: CGFloat = (s.width - w) * 0.5, y: CGFloat = (s.height - h) * 0.5
            g.draw(i, in: CGRect(x: x, y: y, width: w, height: h))
        }
        return Media(file: n, kind: .video, duration: seconds, width: s.width, height: s.height, hasAudio: false)
    }
    private static func make() throws -> Project {
        var p = Project(name: "Upcountry morning"); let id = p.id
        try FileManager.default.createDirectory(at: Store.folder(id), withIntermediateDirectories: true)
        for k in 0..<4 {
            guard let u = Samples.url(k) else { continue }
            var c = Clip(media: try Store.importImage(u, into: id), sourceDuration: 3); c.fill = true; c.fx = .drift
            c.transition = Transition(kind: [.warp, .dissolve, .whip, .none][k], duration: 0.5); p.clips.append(c)
        }
        p.clips.insert(Clip(media: try media(id, 0, seconds: 3), sourceDuration: 3), at: 2)
        p.clips[0].look = .teal
        p.effects = [FxItem(fx: .leak, start: 1, duration: 3)]
        var o = p.clips[3]; o.id = UUID(); o.start = 3.4; o.sourceDuration = 2.4; o.transition = Transition(); o.pose = Pose(x: 0.22, y: -0.27, scale: 0.36); p.overlays = [o]
        p.texts = Captions.lines(Captions.align("අද අපි ආවේ කඳුකරේ බලන්න හරිම ලස්සනයි මේ පැත්ත", to: [.init(start: 0.3, end: 6.5)]), style: Captions.styles[0].style, perLine: 3)
        if let u = Music.url("lofi") { try FileManager.default.copyItem(at: u, to: Store.url(id, "lofi.m4a")); p.audios = [AudioItem(file: "lofi.m4a", name: "Lo-fi", total: 34, duration: p.mainEnd, fadeOut: 0.5)] }
        return p
    }
    #endif
}
