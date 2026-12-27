import AVFoundation
import XCTest
@testable import SwiftCut

/// These build real videos, export them, and look at the frames that come out.
final class RenderTests: XCTestCase {
    var id = UUID()
    override func setUpWithError() throws { id = UUID(); try FileManager.default.createDirectory(at: Store.folder(id), withIntermediateDirectories: true) }
    override func tearDown() { Store.delete(id) }

    func keep(_ c: CGImage, _ name: String) {
        guard let d = ProcessInfo.processInfo.environment["OUT"] else { return }
        try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        try? UIImage(cgImage: c).jpegData(compressionQuality: 0.85)?.write(to: URL(fileURLWithPath: d + "/" + name + ".jpg"))
    }
    func frame(_ u: URL, _ t: Double) async throws -> CGImage {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: u)); g.appliesPreferredTrackTransform = true
        g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
        return try await g.image(at: Builder.time(t)).image
    }
    func pixel(_ c: CGImage, _ x: Double, _ y: Double) -> [Int] {
        var b = [UInt8](repeating: 0, count: 4)
        let g = CGContext(data: &b, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let w = Double(c.width), h = Double(c.height)
        g.draw(c, in: CGRect(x: -x * w, y: -(1 - y) * h, width: w, height: h))
        return b.prefix(3).map(Int.init)
    }
    func solid(_ name: String, _ hexes: [String], hold: Double, size: CGSize = CGSize(width: 320, height: 568)) throws -> Media {
        try MediaFactory.video(Store.url(id, name), size: size, seconds: hold * Double(hexes.count), fps: 30) { g, t in
            g.setFillColor(UIColor(hex: hexes[min(hexes.count - 1, Int(t / hold + 0.001))]).cgColor); g.fill(CGRect(origin: .zero, size: size))
        }
        return Media(file: name, kind: .video, duration: hold * Double(hexes.count), width: size.width, height: size.height, hasAudio: false)
    }

    func testWholeProjectExports() async throws {
        var p = Project(name: "render"); p.id = id
        for k in 0..<3 { var c = Clip(media: try Demo.media(id, k, seconds: 3), sourceDuration: 2); c.transition = Transition(kind: [.circle, .spin, .none][k], duration: 0.6); p.clips.append(c) }
        p.clips[1].look = .noir; p.clips[1].fx = .glitch; p.clips[2].speed = 0.5
        var o = p.clips[0]; o.id = UUID(); o.start = 1; o.pose = Pose(x: 0.2, y: -0.25, scale: 0.4, rotation: 10); p.overlays = [o]
        p.texts = Captions.lines(Captions.align("අද අපි ආවේ කඳුකරේ බලන්න හරිම ලස්සනයි මේ පැත්ත", to: [.init(start: 0.2, end: 6)]), style: Captions.styles[1].style, perLine: 3)
        p.audios = [try await Store.importAudio(Music.url("baila")!, name: "Baila", into: id)]
        let began = Date()
        let u = try await Exporter.run(p, quality: .hd, fps: 30) { _ in }
        print("EXPORT \(p.duration)s in \(Date().timeIntervalSince(began))s")
        let a = AVURLAsset(url: u), v = try await a.loadTracks(withMediaType: .video)[0], size = try await v.load(.naturalSize), len = try await a.load(.duration).seconds
        XCTAssertEqual(size, CGSize(width: 720, height: 1280)); XCTAssertEqual(len, p.duration, accuracy: 0.1)
        let sound = try await a.loadTracks(withMediaType: .audio); XCTAssertEqual(sound.count, 1)
        for t in [0.5, 1.6, 2.5, 3.1, 4.0, 6.0] { keep(try await frame(u, t), "project-\(t)") }
        let end = pixel(try await frame(u, p.duration - 0.05), 0.5, 0.1); XCTAssertGreaterThan(end.reduce(0, +), 60, "last frame is black")
        try? FileManager.default.removeItem(at: u)
    }
    /// The camera writes sideways pictures with a turn attached: they must come out as Apple's own player shows them.
    func testSidewaysVideoComesOutUpright() async throws {
        for (n, t) in [CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 360, ty: 0), CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 640), CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 640, ty: 360)].enumerated() {
            let raw = FileManager.default.temporaryDirectory.appendingPathComponent("turn\(n).mov")
            try MediaFactory.video(raw, size: CGSize(width: 640, height: 360), seconds: 1, fps: 30, transform: t) { g, _ in
                for (i, c) in ["FF0000", "00FF00", "0000FF", "FFFF00"].enumerated() { g.setFillColor(UIColor(hex: c).cgColor); g.fill(CGRect(x: i % 2 * 320, y: i / 2 * 180, width: 320, height: 180)) }
            }
            let m = try await Store.importMedia(raw, into: id)
            var p = Project(name: "turn"); p.id = id; p.aspect = m.width > m.height ? .wide : .tall; p.clips = [Clip(media: m, sourceDuration: 1)]
            let u = try await Exporter.run(p, quality: .hd, fps: 30) { _ in }
            let mine = try await frame(u, 0.5), apple = try await frame(raw, 0.5)
            for (x, y) in [(0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)] {
                for (a, b) in zip(pixel(mine, x, y), pixel(apple, x, y)) { XCTAssertEqual(Double(a), Double(b), accuracy: 40, "turn \(n) at \(x),\(y)") }
            }
        }
    }
    func testTransitionsSpeedAndPhotos() async throws {
        let m = try solid("two.mov", ["FF0000", "0000FF"], hold: 1)
        let png = FileManager.default.temporaryDirectory.appendingPathComponent("g.png")
        try UIGraphicsImageRenderer(size: CGSize(width: 90, height: 160)).pngData { c in UIColor(hex: "00C000").setFill(); c.fill(CGRect(x: 0, y: 0, width: 90, height: 160)) }.write(to: png)
        var p = Project(name: "speed"); p.id = id
        var c = Clip(media: m, sourceDuration: 2); c.speed = 2
        p.clips = [c, Clip(media: try Store.importImage(png, into: id), sourceDuration: 1)]
        let u = try await Exporter.run(p, quality: .hd, fps: 30) { _ in }
        let a = pixel(try await frame(u, 0.25), 0.5, 0.5), b = pixel(try await frame(u, 0.75), 0.5, 0.5), g = pixel(try await frame(u, 1.5), 0.5, 0.5)
        XCTAssertGreaterThan(a[0], 180); XCTAssertLessThan(a[2], 80); XCTAssertGreaterThan(b[2], 180); XCTAssertGreaterThan(g[1], 140); XCTAssertLessThan(g[0], 90)
        for k in TransitionKind.allCases where k != .none {
            var q = Project(name: "t"); q.id = id; var x = Clip(media: try Store.importImage(XCTUnwrap(Samples.url(0)), into: id), sourceDuration: 1); x.transition = Transition(kind: k, duration: 0.4)
            q.clips = [x, Clip(media: try Store.importImage(XCTUnwrap(Samples.url(1)), into: id), sourceDuration: 1)]
            let built = try await Builder.build(q)
            let gen = AVAssetImageGenerator(asset: built.composition); gen.videoComposition = built.video(q, width: 270, fps: 30); gen.requestedTimeToleranceBefore = .zero; gen.requestedTimeToleranceAfter = .zero
            keep(try await gen.image(at: Builder.time(0.78)).image, "transition-\(k.rawValue)")
        }
    }
    func testLooksFxAndGreenScreen() async throws {
        var p = Project(name: "fx"); p.id = id; var c = Clip(media: try Store.importImage(XCTUnwrap(Samples.url(1)), into: id), sourceDuration: 1); p.clips = [c]
        let built = try await Builder.build(p)
        func shot(_ c: Clip, _ name: String) async throws {
            var q = p; var d = c; d.id = p.clips[0].id; q.clips = [d]
            let g = AVAssetImageGenerator(asset: built.composition); g.videoComposition = built.video(q, width: 270, fps: 30); g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
            keep(try await g.image(at: Builder.time(0.2)).image, name)
        }
        for l in Look.allCases { c.look = l; try await shot(c, "look-\(l.rawValue)") }; c.look = .none
        for f in Fx.allCases { c.fx = f; try await shot(c, "fx-\(f.rawValue)") }
        XCTAssertLessThan(ImageWork.chromaAlpha(0.1, 0.9, 0.1, Chroma()), 0.05)
        XCTAssertGreaterThan(ImageWork.chromaAlpha(0.9, 0.7, 0.6, Chroma()), 0.95); XCTAssertEqual(ImageWork.chromaAlpha(0.5, 0.5, 0.5, Chroma()), 1)
        for (i, s) in Captions.styles.enumerated() {
            var t = TextItem(text: "අපේ ශ්‍රී ලංකාව", start: 0, duration: 1, style: s.style); t.words = Captions.align(t.text, to: [.init(start: 0, end: 1)])
            let img = try XCTUnwrap(TextDrawing.draw(t, active: 1, shown: 99, width: 1080)); keep(img, "style-\(i)")
        }
    }
    func testReverseAndFreeze() async throws {
        let m = try solid("ab.mov", ["FF0000", "0000FF"], hold: 1)
        let out = Store.url(id, "back.mov"); try await Reverser.run(Store.url(id, m.file), out, start: 0, length: 2) { _ in }
        let a = pixel(try await frame(out, 0.3), 0.5, 0.5), b = pixel(try await frame(out, 1.7), 0.5, 0.5)
        XCTAssertGreaterThan(a[2], 150); XCTAssertLessThan(a[0], 90); XCTAssertGreaterThan(b[0], 150)
        let len = try await AVURLAsset(url: out).load(.duration).seconds; XCTAssertEqual(len, 2, accuracy: 0.05)
        var p = Project(name: "f"); p.id = id; p.clips = [Clip(media: m, sourceDuration: 2)]
        let e = await Editor(p)
        await MainActor.run { e.pick = .clip(p.clips[0].id); e.clock.t = 0.5 }
        await e.freeze()
        let q = await e.project; XCTAssertEqual(q.clips.count, 3); XCTAssertEqual(q.duration, 5, accuracy: 0.05); XCTAssertEqual(q.clips[1].media.kind, .photo)
        await e.close()
    }
    func testMasksAndTemplatePreviews() async throws {
        let s = CGSize(width: 270, height: 480), base = try XCTUnwrap(Samples.image(0, s))
        for m in MaskShape.allCases where m != .none {
            var k = Mask(); k.shape = m; k.feather = 0.05
            let i = ImageWork.mask(base, k).composited(over: CIImage(color: .white)).cropped(to: CGRect(origin: .zero, size: s))
            keep(try XCTUnwrap(Compositor.context.createCGImage(i, from: CGRect(origin: .zero, size: s))), "mask-\(m.rawValue)")
        }
        for (n, t) in BuiltIn.all.enumerated() where n % 3 == 0 { for x in [0.6, 3.2] {
            let i = TemplateMotion.scene(t).render(at: x, size: s) { _ in nil }
            keep(try XCTUnwrap(Compositor.context.createCGImage(i, from: CGRect(origin: .zero, size: s))), "template-\(n)-\(x)")
        } }
    }
    func testLearnsCuts() async throws {
        let m = try solid("cuts.mov", ["AA3322", "2255CC", "22AA55", "DDDD22"], hold: 0.8)
        let t = try await Template.learn(from: Store.url(id, m.file), keepSound: false, name: "x") { _ in }
        XCTAssertEqual(t.slots.count, 4); for s in t.slots { XCTAssertEqual(s.length, 0.8, accuracy: 0.05) }; XCTAssertEqual(t.aspect, .tall)
        let q = try await BuiltIn.all[0].project(with: [m], id: id)
        XCTAssertEqual(q.clips.count, BuiltIn.all[0].slots.count); XCTAssertEqual(q.duration, BuiltIn.all[0].length, accuracy: 0.05); XCTAssertEqual(q.audios.count, 1)
        let saved = try Template.from(q); XCTAssertEqual(saved.slots.count, q.clips.count)
        let file = try XCTUnwrap(TemplateStore.shareable(saved)); XCTAssertEqual(try TemplateStore.read(file).slots.count, saved.slots.count)
    }
}
