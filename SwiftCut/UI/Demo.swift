import UIKit

/// Test runs only: starts the app with a finished project made of drawn scenes. Does nothing without the -demo argument.
enum Demo {
    private(set) static var project: Project?
    static func prepare() {
        #if DEBUG
        let a = ProcessInfo.processInfo.arguments
        if a.contains("-english") { UserDefaults.standard.set("en", forKey: "language") } else if a.contains("-sinhala") { UserDefaults.standard.set("si", forKey: "language") }
        guard a.contains("-demo") else { return }
        try? FileManager.default.removeItem(at: Store.projects)
        project = try? make(); if let p = project { Store.save(p) }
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
        try MediaFactory.video(Store.url(id, n), size: s, seconds: seconds, fps: 30) { g, t in scene(g, s, t, kind) }
        return Media(file: n, kind: .video, duration: seconds, width: s.width, height: s.height, hasAudio: false)
    }
    private static func make() throws -> Project {
        var p = Project(name: "කඳුකරේ දවසක්"); let id = p.id
        for k in 0..<3 { var c = Clip(media: try media(id, k, seconds: 4), sourceDuration: 3); c.transition = Transition(kind: [.zoom, .circle, .none][k], duration: 0.5); p.clips.append(c) }
        p.clips[1].look = .film; p.clips[2].curve = [1, 1, 3, 0.5, 1]
        var o = p.clips[2]; o.id = UUID(); o.start = 3.2; o.sourceDuration = 2; o.curve = []; o.pose = Pose(x: 0.22, y: -0.25, scale: 0.35, rotation: 6); p.overlays = [o]
        p.texts = Captions.lines(Captions.align("අද අපි ආවේ කඳුකරේ බලන්න හරිම ලස්සනයි මේ පැත්ත", to: [.init(start: 0.3, end: 5.5)]), style: Captions.styles[0].style, perLine: 3)
        if let u = Music.url("baila") { try FileManager.default.copyItem(at: u, to: Store.url(id, "baila.m4a")); p.audios = [AudioItem(file: "baila.m4a", name: "Baila", total: 31, duration: p.mainEnd, fadeOut: 0.5)] }
        return p
    }
    #endif
}
