import AVFoundation
import XCTest
@testable import SwiftCut

final class SmartTests: XCTestCase {
    var id = UUID()
    override func setUpWithError() throws { id = UUID(); try FileManager.default.createDirectory(at: Store.folder(id), withIntermediateDirectories: true) }
    override func tearDown() { Store.delete(id) }
    func save(_ c: CGImage, _ n: String) { if let d = ProcessInfo.processInfo.environment["OUT"] { try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); try? UIImage(cgImage: c).pngData()?.write(to: URL(fileURLWithPath: d + "/" + n + ".png")) } }
    func still(_ p: Project, at t: Double, width: CGFloat = 360) async throws -> CGImage {
        let b = try await Builder.build(p), g = AVAssetImageGenerator(asset: b.composition); g.videoComposition = b.video(p, width: width, fps: 30); g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
        return try await g.image(at: Builder.time(t)).image
    }
    func pixels(_ c: CGImage) -> [UInt8] {
        var o = [UInt8](repeating: 0, count: c.width * c.height * 4)
        o.withUnsafeMutableBytes { p in let g = CGContext(data: p.baseAddress, width: c.width, height: c.height, bitsPerComponent: 8, bytesPerRow: c.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!; g.draw(c, in: CGRect(x: 0, y: 0, width: c.width, height: c.height)) }
        return o
    }
    func photo(_ n: Int) throws -> Media { try Store.importImage(XCTUnwrap(Samples.url(n)), into: id) }
    func clip(_ d: Double) -> Clip { Clip(media: Media(file: "x", kind: .video, duration: 60, width: 1080, height: 1920, hasAudio: true), sourceDuration: d) }

    func testCuttingTimeOut() {
        var p = Project(name: "t"); p.clips = [clip(4), clip(6)]
        p.texts = Captions.lines(Captions.align("එක දෙක තුන හතර පහ හය හත අට", to: [.init(start: 1, end: 9)]), style: TextStyle(), perLine: 4)
        var late = clip(1); late.start = 8; p.overlays = [late]
        p.audios = [AudioItem(file: "m", name: "Beat", total: 30, duration: 10), AudioItem(file: "v", name: Voice.name, total: 10, duration: 10)]
        let words = p.texts.flatMap(\.words).count
        p.remove(from: 3, to: 5)
        XCTAssertEqual(p.mainEnd, 8, accuracy: 0.02); XCTAssertEqual(p.clips.count, 2)
        XCTAssertEqual(p.clips[0].sourceDuration, 3, accuracy: 0.02); XCTAssertEqual(p.clips[1].sourceStart, 1, accuracy: 0.02)
        XCTAssertEqual(p.overlays[0].start, 6, accuracy: 0.02)
        XCTAssertEqual(p.audios[0].duration, 10); XCTAssertEqual(p.audios.filter { $0.name == Voice.name }.count, 2); XCTAssertEqual(p.audios.last!.sourceStart, 5, accuracy: 0.02); XCTAssertEqual(p.audios.last!.start, 3, accuracy: 0.02)
        XCTAssertEqual(p.texts.flatMap(\.words).count, words - 2); XCTAssertLessThanOrEqual(p.texts.map(\.end).max()!, 8.5)
        // Taking a piece out of the middle of one clip leaves two, with different names.
        var q = Project(name: "u"); q.clips = [clip(10)]; q.remove([.init(start: 6, end: 7), .init(start: 2, end: 3), .init(start: 2.5, end: 4)])
        XCTAssertEqual(q.mainEnd, 7, accuracy: 0.02); XCTAssertEqual(Set(q.clips.map(\.id)).count, 3)
    }
    func testTranscript() {
        var p = Project(name: "t"); p.clips = [clip(12)]
        let w = [Word(text: "අද", t: 0.5, d: 0.3), Word(text: "ම්ම්", t: 0.9, d: 0.4), Word(text: "අපි", t: 1.35, d: 0.3), Word(text: "අපි", t: 1.7, d: 0.3), Word(text: "යමු", t: 4, d: 0.4)]
        p.texts = Captions.lines(w, style: TextStyle(), perLine: 3); let t = Transcript(p)
        XCTAssertEqual(t.items.filter { !$0.pause }.map(\.text), ["අද", "ම්ම්", "අපි", "අපි", "යමු"]); XCTAssertEqual(t.pauses.count, 2)
        XCTAssertEqual(t.filler.count, 1); XCTAssertEqual(t.repeats.count, 1)
        p.remove(t.spans(t.filler)); XCTAssertEqual(Transcript(p).items.filter { !$0.pause }.map(\.text), ["අද", "අපි", "අපි", "යමු"]); XCTAssertEqual(p.mainEnd, 12 - 0.45, accuracy: 0.03)
    }
    func testCommands() {
        func c(_ s: String, _ w: [Command], line: UInt = #line) { XCTAssertEqual(Command.parse(s), w, s, line: line) }
        c("ටිකක් වේගවත් කරන්න", [.speed(1.25)]); c("වීඩියෝ එක 2x වේගවත් කරන්න", [.speed(2)]); c("1.5 speed", [.speed(1.5)]); c("හෙමින් යන්න හදන්න", [.speed(0.5)])
        c("සින්දුවේ සද්දෙ අඩු කරන්න", [.music(0.35)]); c("සින්දුව අයින් කරන්න", [.music(0)]); c("සද්දෙ වැඩි කරන්න", [.volume(1.6)])
        c("නිශ්ශබ්ද තැන් කපන්න", [.silence]); c("කළු සුදු කරන්න", [.look(.mono)]); c("මුල් තත්පර 2 කපන්න", [.trimStart(2)]); c("අන්තිම තත්පර 3 අයින් කරන්න", [.trimEnd(3)])
        c("Captions දාන්න", [.captions]); c("English වලට හරවන්න", [.translate(.en)]); c("හෙල්ලෙන එක හදන්න", [.stabilize]); c("YouTube size එකට හදන්න", [.aspect(.wide)])
        c("\"සුබ උදෑසනක්\" කියලා ලියන්න", [.text("සුබ උදෑසනක්")]); c("බයිලා සින්දුවක් දාන්න", [.song("baila")])
        c("ටිකක් වේගවත් කරලා සින්දුවේ සද්දෙ අඩු කරන්න", [.speed(1.25), .music(0.35)]); c("make it black and white, remove silence", [.look(.mono), .silence])
        for s in AskPanel.ideas { XCTAssertNotNil(Command.parse(s), s) }
        XCTAssertNil(Command.parse("මට බත් කන්න ඕන"))
        XCTAssertEqual(["speed 9", "filter mono", "text \"හෙලෝ\"", "aspect 1:1", "rm -rf", "filter evil", "volume nan"].compactMap(Command.read), [.speed(4), .look(.mono), .text("හෙලෝ"), .aspect(.square)])
    }
    func testTranslationLayout() {
        var p = Project(name: "t"); p.clips = [clip(12)]; p.texts = Captions.lines(Captions.align("අද අපි ආවේ කඳුකරේ බලන්න හරිම ලස්සනයි මේ පැත්ත", to: [.init(start: 0.5, end: 9)]), style: Captions.styles[0].style, perLine: 3)
        let g = Subtitles.groups(p.texts); XCTAssertGreaterThan(g.count, 1); XCTAssertEqual(g.map(\.text).joined(separator: " "), p.texts.map(\.text).joined(separator: " "))
        let both = Subtitles.apply(p, g.map { ($0, "Today we came to see the hills and it is lovely") }, both: true)
        XCTAssertEqual(both.texts.filter { $0.under != true }.count, p.texts.count); XCTAssertGreaterThan(both.texts.filter { $0.under == true }.count, 1)
        let one = Subtitles.apply(both, g.map { ($0, "Hello there") }, both: false); XCTAssertTrue(one.texts.allSatisfy { $0.under != true && $0.isCaption }); XCTAssertEqual(one.texts.count, g.count)
        XCTAssertEqual(Cloud.sound(Data(repeating: 0, count: 100)).count, 144)
    }
    func testSpeechIsTold() {
        var r = SystemRandomNumberGenerator(); let n = 16000 * 6
        let talk = (0..<n).map { i -> Float in let t = Double(i) / 16000, on = t.truncatingRemainder(dividingBy: 2.4) < 1.4, s = max(0, sin(t * 2 * Double.pi * 4.5)); let v: Double = sin(t * 2 * Double.pi * 170) * s * 0.3; return on ? Float(v) : 0.001 }
        XCTAssertTrue(AutoEdit.isSpeech(talk)); XCTAssertFalse(AutoEdit.isSpeech((0..<n).map { _ in Float.random(in: -0.2...0.2, using: &r) })); XCTAssertFalse(AutoEdit.isSpeech((0..<n).map { Float(0.3 * sin(Double($0) * 0.1)) }))
        var turn = 0; let parts = AutoEdit.talking(clip(6), Listen.speech(talk), zoom: [1, 1.2], turn: &turn, focus: CGPoint(x: 0.2, y: 0.4))
        XCTAssertGreaterThan(parts.count, 2); XCTAssertLessThan(parts.reduce(0) { $0 + $1.duration }, 5.7); XCTAssertEqual(parts[1].pose.scale, 1.2); XCTAssertLessThanOrEqual(abs(parts[1].pose.x), 0.1001)
        XCTAssertEqual(AutoEdit.sign("ආදරෙයි!"), "❤️"); XCTAssertNil(AutoEdit.sign("මේ"))
    }
    /// A recorded voice, made on the Mac that runs the tests, laid over a video.
    func testTalkingVideo() async throws {
        let voice = URL(fileURLWithPath: "/tmp/say.wav"); try XCTSkipUnless(FileManager.default.fileExists(atPath: voice.path))
        let x = try await Listen.samples(voice), d = Double(x.count) / Listen.rate; XCTAssertTrue(AutoEdit.isSpeech(x), "a real voice wasn't heard as one")
        for m in ["beat", "calm", "lofi", "baila"] { let y = try await Listen.samples(Music.url(m)!); let s = AutoEdit.speaks(Array(y.prefix(16000 * 12))); print("AUTO \(m) heard as speech: \(s)"); XCTAssertFalse(s, m) }
        print("AUTO voice heard as speech: \(AutoEdit.speaks(x))"); XCTAssertTrue(AutoEdit.speaks(x))
        _ = try Demo.media(id, 0, seconds: d); let both = Store.url(id, "talk.mov")
        try await Eraser.join(Store.url(id, "scene0.mov"), sound: voice, from: 0, length: d, orient: .identity, to: both)
        let song = Store.url(id, "song.mov"); try await Eraser.join(Store.url(id, "scene0.mov"), sound: Music.url("beat")!, from: 1, length: d, orient: .identity, to: song); let heard = try await Listen.samples(song); XCTAssertEqual(Double(heard.count) / 16000, d, accuracy: 0.2)
        let m = try await Store.importMedia(both, into: id); XCTAssertTrue(m.hasAudio)
        var p = Project(name: "talk"); p.id = id; p.clips = [Clip(media: m, sourceDuration: m.duration)]
        let (q, talk) = try await Editor.assemble(p, .init(vibe: .punchy)) { _ in }
        print("AUTO talk \(d)s became \(q.mainEnd)s in \(q.clips.count) pieces"); XCTAssertTrue(talk); XCTAssertGreaterThan(q.clips.count, 2); XCTAssertLessThan(q.mainEnd, d - 1.5)
        _ = try await Builder.build(q)
    }
    func testMontage() async throws {
        var p = Project(name: "m"); p.id = id; for i in 0..<5 { p.clips.append(Clip(media: try photo(i), sourceDuration: 3)) }
        let m = try Demo.media(id, 1, seconds: 4); p.clips.append(Clip(media: m, sourceDuration: 4))
        let (q, talk) = try await Editor.assemble(p, .init(vibe: .hype)) { _ in }
        XCTAssertFalse(talk); XCTAssertEqual(q.clips.count, 6); XCTAssertEqual(q.clips.map(\.id), p.clips.map(\.id))
        let beat = 60.0 / 126; for x in q.layout.dropLast() { let end = x.end - (x.out?.duration ?? 0); XCTAssertEqual((end / beat).rounded() * beat, end, accuracy: 0.06) }
        print("AUTO \(q.clips.count) clips, \(q.mainEnd)s"); save(try await still(q, at: 1), "auto-montage")
        XCTAssertEqual(AutoEdit.window([(0, 0.1), (1, 0.2), (2, 0.9), (3, 0.9), (4, 0.1)], length: 1, total: 5), 2)
    }
    func testErasing() async throws {
        let bg = try XCTUnwrap(UIImage(contentsOfFile: XCTUnwrap(Samples.url(2)).path)?.cgImage), s = CGSize(width: 360, height: 640)
        func film(_ n: String, ball: Bool, still: Bool = false) throws -> URL {
            let u = Store.url(id, n); try MediaFactory.video(u, size: s, seconds: 2, fps: 15) { g, t in
                g.interpolationQuality = .medium; g.draw(bg, in: CGRect(x: -40 + 10 * t, y: -60 + 6 * t, width: 440, height: 782))
                let t = still ? 1 : t
                if ball { g.setFillColor(UIColor.red.cgColor); g.fillEllipse(in: CGRect(x: 60 + 90 * t, y: 220, width: 60, height: 60)); g.setFillColor(UIColor.white.cgColor); g.fillEllipse(in: CGRect(x: 80 + 90 * t, y: 240, width: 20, height: 20)) }
            }; return u
        }
        let a = try film("ball.mov", ball: true), clean = try film("clean.mov", ball: false), out = Store.url(id, "out.mov")
        let box = CGRect(x: (60 + 90 - 8) / 360, y: (640 - 280 - 8) / 640, width: 76.0 / 360, height: 76.0 / 640)
        try await Eraser.run(a, sound: nil, start: 0, length: 2, box: box, at: 1, moves: true, to: out) { _ in }
        func frame(_ u: URL, _ t: Double) async throws -> CGImage { let g = AVAssetImageGenerator(asset: AVURLAsset(url: u)); g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero; return try await g.image(at: Builder.time(t)).image }
        for t in [0.2, 1.0, 1.8] {
            let x = pixels(try await frame(out, t)), y = pixels(try await frame(clean, t)), z = pixels(try await frame(a, t)); var red = 0, was = 0, e = 0.0, n = 0.0
            for i in stride(from: 0, to: x.count, by: 4) { if z[i] > 170, z[i + 1] < 90 { was += 1; e += abs(Double(x[i]) - Double(y[i])) + abs(Double(x[i + 1]) - Double(y[i + 1])); n += 2; if x[i] > 170, x[i + 1] < 90 { red += 1 } } }
            print("ERASE at \(t): \(was) red before, \(red) after, off by \(e / max(1, n))"); XCTAssertGreaterThan(was, 1000); XCTAssertLessThan(red, was / 50); XCTAssertLessThan(e / max(1, n), 14)
        }
        // Something that never moves, like a stain on the lens, while the camera pans.
        let fixed = try film("fixed.mov", ball: true, still: true), out2 = Store.url(id, "out2.mov"); try await Eraser.run(fixed, sound: nil, start: 0, length: 2, box: box, at: 1, moves: false, to: out2) { _ in }
        let z = pixels(try await frame(fixed, 1)), x = pixels(try await frame(out2, 1)); var red = 0, was = 0
        for i in stride(from: 0, to: x.count, by: 4) where z[i] > 170 && z[i + 1] < 90 { was += 1; if x[i] > 170, x[i + 1] < 90 { red += 1 } }
        print("ERASE fixed: \(was) red before, \(red) after"); XCTAssertLessThan(red, was / 50); save(try await frame(out2, 1), "erase-fixed")
        save(try await frame(out, 1), "erase-after"); save(try await frame(a, 1), "erase-before")
        let d = try await AVURLAsset(url: out).load(.duration).seconds; XCTAssertEqual(d, 2, accuracy: 0.1)
    }
    func testBoxOnTurnedVideo() {
        // A phone held upright stores its frames lying down: natural 1920 x 1080, turned a quarter clockwise to show.
        let c = Clip(media: Media(file: "x", kind: .video, duration: 1, width: 1080, height: 1920, hasAudio: false), sourceDuration: 1), up = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0)
        let b = Eraser.onFrame(CGRect(x: 0, y: 0, width: 0.2, height: 0.1), clip: c, at: 0, canvas: Aspect.tall.size, natural: CGSize(width: 1920, height: 1080), orient: up)
        XCTAssertEqual(b.minX, 0, accuracy: 0.001); XCTAssertEqual(b.width, 0.1, accuracy: 0.001); XCTAssertEqual(b.maxY, 1, accuracy: 0.001); XCTAssertEqual(b.height, 0.2, accuracy: 0.001)
        var t = c; t.quarterTurns = 1; t.media.width = 1920; t.media.height = 1080      // turned by hand: the top left of the screen is the bottom left of the picture
        let q = Eraser.onFrame(CGRect(x: 0, y: 0, width: 0.2, height: 0.1), clip: t, at: 0, canvas: Aspect.tall.size, natural: CGSize(width: 1920, height: 1080), orient: .identity)
        XCTAssertEqual(q.minX, 0, accuracy: 0.001); XCTAssertEqual(q.maxY, 1, accuracy: 0.001); XCTAssertEqual(q.width, 0.1, accuracy: 0.001)
    }
    func testRetouch() throws {
        // Skin-coloured noise at two sizes: blotches should fade, fine texture should stay.
        let w = 480, h = 640, f = UIGraphicsImageRendererFormat(); f.scale = 1
        func skin(_ blotch: Double, _ pore: Double) -> CIImage {
            CIImage(image: UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: f).image { c in for y in stride(from: 0, to: h, by: 2) { for x in stride(from: 0, to: w, by: 2) {
                let b: Double = blotch * sin(Double(x) / 5.5) * sin(Double(y) / 5.5), p: Double = (x / 2 + y / 2) % 2 == 0 ? pore : -pore, v = b + p
                UIColor(red: 0.8 + v, green: 0.6 + v, blue: 0.5 + v, alpha: 1).setFill(); c.fill(CGRect(x: x, y: y, width: 2, height: 2)) } } })!
        }
        let face = [Face.Marks(box: CGRect(x: 0.2, y: 0.25, width: 0.6, height: 0.5))], r = Retouch(smooth: 1, light: 0, even: 0, eyes: 0)
        func spread(_ i: CIImage) -> Double { let p = pixels(Compositor.context.createCGImage(i, from: CGRect(x: 0, y: 0, width: w, height: h))!); var v: [Double] = []; for y in 300..<340 { for x in 220..<260 { v.append(Double(p[(y * w + x) * 4])) } }; let m = v.reduce(0, +) / Double(v.count); return (v.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(v.count)).squareRoot() }
        let b0 = spread(skin(0.05, 0)), b1 = spread(Face.retouch(skin(0.05, 0), r, faces: face)), p0 = spread(skin(0, 0.03)), p1 = spread(Face.retouch(skin(0, 0.03), r, faces: face))
        print("SKIN blotches \(b0) -> \(b1), pores \(p0) -> \(p1)"); XCTAssertLessThan(b1, b0 * 0.6); XCTAssertGreaterThan(p1, p0 * 0.6)
        let img = skin(0.05, 0.02), all = Face.retouch(img, RetouchPanel.full, faces: face); XCTAssertEqual(all.extent, img.extent)
        if let c = Compositor.context.createCGImage(all, from: all.extent) { save(c, "retouch-after") }
        XCTAssertEqual(Face.retouch(img, r, faces: []).extent.width, CGFloat(w))
    }
    func testTemplateLinks() throws {
        var top = 0
        for t in BuiltIn.all { let u = try TemplateLink.make(t), r = try TemplateLink.read(URL(string: "swiftcut://t#" + u.fragment!)!); top = max(top, u.absoluteString.count); XCTAssertEqual(r.slots, t.slots); XCTAssertEqual(r.texts, t.texts); XCTAssertEqual(r.music, t.music) }
        print("LINK longest \(top)"); print("LINK sample \(try TemplateLink.make(BuiltIn.all[0]))")
        for s in ["swiftcut://t", "swiftcut://t#zzzz", "https://x.y/#" + String(repeating: "A", count: 20000)] { XCTAssertThrowsError(try TemplateLink.read(URL(string: s)!)) }
    }
    func testLibraryFiles() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("library")
        let i = try Library.read(Data(contentsOf: root.appendingPathComponent("index.json"))); XCTAssertGreaterThan(i.music.count, 10); XCTAssertGreaterThan(i.templates.count, 10)
        for t in i.templates { let x = try TemplateStore.read(root.appendingPathComponent("templates/\(t.id).swiftcut")); XCTAssertEqual(x.id, t.uuid); XCTAssertTrue(i.music.contains { $0.id == x.music }, t.id); XCTAssertGreaterThan(x.length, 4); XCTAssertLessThan(x.texts.map(\.end).max()!, x.length + 0.1, t.id) }
        for m in i.music { XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("music/\(m.id).m4a").path), m.id) }
        XCTAssertTrue(try Library.read(Data(#"{"music":[{"id":"../x","si":"","en":"","bpm":100,"mood":""}],"templates":[]}"#.utf8)).music.isEmpty)
    }
    func testBackup() throws {
        let box = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true); try FileManager.default.createDirectory(at: box, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: box); Backup.forget() }
        var p = Project(name: "keep me"); p.id = id; p.clips = [Clip(media: try photo(1), sourceDuration: 3)]; try Store.save(p)
        try Backup.choose(box); XCTAssertGreaterThan(try Backup.run(), 0); XCTAssertEqual(try Backup.restore(), 0)
        Store.delete(id); XCTAssertEqual(try Backup.restore(), 1); let q = try XCTUnwrap(Store.all().first { $0.id == id }); XCTAssertEqual(q.name, "keep me"); XCTAssertTrue(FileManager.default.fileExists(atPath: Store.url(id, q.clips[0].media.file).path))
    }
    func testAds() async throws {
        XCTAssertEqual(Ad.money("2500"), "රු. 2,500"); XCTAssertEqual(Ad.money("Rs 20 up"), "Rs 20 up"); XCTAssertEqual(Ad.clean("1. එක\n- දෙක\n\n**තුන**\nහතර\nපහ"), ["එක", "දෙක", "තුන", "හතර"])
        let media = try [5, 0, 3].map(photo)
        for s in Ad.Style.allCases {
            let a = Ad(product: "අතින් මහපු ගවුම්", shop: "නිල්මිණී Fashion", price: "2500", old: "3200", phone: "077 123 4567", style: s); XCTAssertEqual(a.saving, 21)
            let p = try await a.project(media, cuts: [], id: id); XCTAssertGreaterThan(p.mainEnd, 8); XCTAssertLessThan(p.mainEnd, 20); XCTAssertLessThanOrEqual(p.texts.map(\.end).max()!, p.mainEnd + 0.3)
            let price = p.texts.first { $0.text == "රු. 2,500" }!, end = p.mainEnd
            for (n, t) in [("1", 1.6), ("2", p.overlays[0].start + 1.2), ("3", price.start + 1.2), ("4", end - 0.8)] { save(try await still(p, at: t), "ad-\(s.rawValue)-\(n)") }
        }
    }
    func testBilingualLooksRight() async throws {
        var p = Project(name: "b"); p.id = id; p.clips = [Clip(media: try photo(4), sourceDuration: 6)]; p.clips[0].fill = true
        p.texts = Captions.lines(Captions.align("අද අපි ආවේ කඳුකරේ බලන්න", to: [.init(start: 0.2, end: 4)]), style: Captions.styles[0].style, perLine: 3)
        p = Subtitles.apply(p, Subtitles.groups(p.texts).map { ($0, "Today we came to see the hills") }, both: true); p.texts += AutoEdit.stickers(p.texts); save(try await still(p, at: 0.9), "bilingual")
        p = Subtitles.apply(p, Subtitles.groups(p.texts.filter { $0.under != true }).map { ($0, "இன்று நாங்கள் மலைகளைப் பார்க்க வந்தோம்") }, both: true); save(try await still(p, at: 0.9), "bilingual-tamil")
    }
}
