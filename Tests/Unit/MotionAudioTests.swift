import AVFoundation
import XCTest
@testable import SwiftCut

final class MotionAudioTests: XCTestCase {
    var id = UUID()
    override func setUpWithError() throws { id = UUID(); try FileManager.default.createDirectory(at: Store.folder(id), withIntermediateDirectories: true) }
    override func tearDown() { Store.delete(id); UserDefaults.standard.removeObject(forKey: Fixes.key) }
    func rms(_ x: ArraySlice<Float>) -> Float { (x.reduce(0) { $0 + $1 * $1 } / Float(max(1, x.count))).squareRoot() }
    /// A picture seen through a window that moves with time.
    func film(_ name: String, seconds: Double, at: @escaping (Double) -> (x: Double, y: Double, turn: Double), over: ((CGContext, Double) -> Void)? = nil) throws -> Media {
        let s = CGSize(width: 540, height: 960), pic = try XCTUnwrap(UIImage(contentsOfFile: XCTUnwrap(Samples.url(2)).path)?.cgImage)
        try MediaFactory.video(Store.url(id, name), size: s, seconds: seconds, fps: 30) { g, t in
            let p = at(t); g.saveGState(); g.interpolationQuality = .medium
            g.translateBy(x: 270 + p.x, y: 480 - p.y); g.rotate(by: -p.turn); g.scaleBy(x: 1.35, y: 1.35)
            g.draw(pic, in: CGRect(x: -270, y: -480, width: 540, height: 960)); g.restoreGState(); over?(g, t)
        }
        return Media(file: name, kind: .video, duration: seconds, width: 540, height: 960, hasAudio: false)
    }

    func testStabilizerFindsAndRemovesShake() async throws {
        func shake(_ t: Double) -> (x: Double, y: Double, turn: Double) { let a: Double = 9 * sin(t * 19), b: Double = 5 * sin(t * 31), c: Double = 8 * cos(t * 23), d: Double = 0.008 * sin(t * 17); return (x: a + b, y: c, turn: d) }
        let m = try film("shaky.mov", seconds: 2, at: shake), u = Store.url(id, m.file)
        let p = try await Stabilizer.measure(u, from: 0, length: 2) { _ in }
        XCTAssertGreaterThan(p.t.count, 50)
        let z = shake(0); var worst = 0.0
        for (i, t) in p.t.enumerated() { let s = shake(t), ex: Double = p.x[i] * 540 - (s.x - z.x), ey: Double = p.y[i] * 540 - (s.y - z.y); worst = max(worst, abs(ex), abs(ey)) }
        print("STAB worst error \(worst) px of 540"); XCTAssertLessThan(worst, 5)
        let file = UUID().uuidString + ".path"; try JSONEncoder().encode(p).write(to: Store.url(id, file))
        var q = Project(name: "s"); q.id = id; var c = Clip(media: m, sourceDuration: 2); c.stab = Stab(file: file, strength: 1); q.clips = [c]
        let out = try await Exporter.run(q, quality: .hd, fps: 30) { _ in }
        let after = try await Stabilizer.measure(out, from: 0.3, length: 1.4) { _ in }, before = try await Stabilizer.measure(u, from: 0.3, length: 1.4) { _ in }
        func jump(_ p: Stabilizer.Path) -> Double { var s = 0.0; for i in 1..<p.x.count { s += abs(p.x[i] - p.x[i - 1]); s += abs(p.y[i] - p.y[i - 1]) }; return s }
        print("STAB movement \(jump(before)) -> \(jump(after))"); XCTAssertLessThan(jump(after), jump(before) * 0.4)
    }
    func testTrackerFollows() async throws {
        func spot(_ t: Double) -> CGPoint { CGPoint(x: 120 + 150 * t, y: 300 + 90 * t) }      // y down
        let face = try XCTUnwrap(UIImage(contentsOfFile: XCTUnwrap(Samples.url(5)).path)?.cgImage)
        let m = try film("ball.mov", seconds: 2, at: { _ in (0, 0, 0) }) { g, t in
            let p = spot(t), r = CGRect(x: p.x - 55, y: 960 - p.y - 55, width: 110, height: 110)
            g.saveGState(); g.addEllipse(in: r); g.clip(); g.draw(face, in: r.insetBy(dx: -20, dy: -70)); g.restoreGState()
            g.setStrokeColor(UIColor.white.cgColor); g.setLineWidth(6); g.strokeEllipse(in: r)
        }
        var p = Project(name: "t"); p.id = id; p.clips = [Clip(media: m, sourceDuration: 2)]
        let c = spot(1), box = CGRect(x: (c.x - 60) / 540, y: (c.y - 60) / 960, width: 120.0 / 540, height: 120.0 / 960)
        let path = try await Tracker.run(p, box: box, at: 1, from: 0, to: 2) { _ in }
        let first = try XCTUnwrap(path.first), last = try XCTUnwrap(path.last)
        print("TRACK \(path.count) points, \(first.t)...\(last.t), end \(last.box.midX * 540) want \(spot(last.t).x)")
        XCTAssertLessThan(first.t, 0.2); XCTAssertGreaterThan(last.t, 1.8)
        XCTAssertEqual(Double(first.box.midX), Double(spot(first.t).x) / 540, accuracy: 0.05); XCTAssertEqual(Double(last.box.midX), Double(spot(last.t).x) / 540, accuracy: 0.05); XCTAssertEqual(Double(last.box.midY), Double(spot(last.t).y) / 960, accuracy: 0.05)
        let k = Tracker.keys(path, pose: Pose(x: box.midX - 0.5, y: box.minY - 0.5), anchor: box, start: 0, length: 2, size: false)
        XCTAssertGreaterThan(k.count, 10); XCTAssertEqual(k.last!.pose.x, Double(spot(last.t).x) / 540 - 0.5, accuracy: 0.05)
    }
    func testReframing() async throws {
        let wide = Clip(media: Media(file: "w", kind: .video, duration: 4, width: 1920, height: 1080, hasAudio: false), sourceDuration: 4), tall = Aspect.tall.size
        let spots: [(Double, CGPoint?)] = [(0, CGPoint(x: 0.3, y: 0.5)), (1, CGPoint(x: 0.3, y: 0.5)), (2, CGPoint(x: 0.7, y: 0.5)), (3, CGPoint(x: 0.7, y: 0.5)), (4, CGPoint(x: 0.7, y: 0.5))]
        let k = Reframer.keys(spots, clip: wide, canvas: tall)
        let W = 1920 * (1920.0 / 1080) / 1080
        XCTAssertEqual(k.first!.pose.x, 0.2 * W, accuracy: 0.25); XCTAssertLessThan(k.last!.pose.x, 0)
        for x in k { XCTAssertLessThanOrEqual(abs(x.pose.x), (W - 1) / 2 + 1e-9) }
        XCTAssertTrue(Reframer.keys([(0, .zero)], clip: Clip(media: Media(file: "t", kind: .video, duration: 1, width: 1080, height: 1920, hasAudio: false), sourceDuration: 1), canvas: tall).isEmpty)
        let m = try film("r.mov", seconds: 1, at: { _ in (0, 0, 0) })
        _ = try await Reframer.run(Store.url(id, m.file), clip: Clip(media: m, sourceDuration: 1), canvas: Aspect.square.size) { _ in }
    }
    func testNoiseGoesAndVoiceStays() {
        var r = SystemRandomNumberGenerator(); let n = 44100 * 3
        var x = (0..<n).map { _ in Float.random(in: -0.03...0.03, using: &r) }
        for i in 44100..<88200 { let t = Double(i) / 44100; let a: Double = 0.25 * sin(2 * Double.pi * 220 * t), b: Double = 0.15 * sin(2 * Double.pi * 660 * t); x[i] += Float(a + b) }
        let y = AudioWork.clean(x, amount: 1)
        let quiet = rms(y[10000..<35000]) / rms(x[10000..<35000]), loud = rms(y[50000..<80000]) / rms(x[50000..<80000])
        print("NOISE left \(quiet), voice kept \(loud)"); XCTAssertLessThan(quiet, 0.25); XCTAssertEqual(loud, 1, accuracy: 0.2)
    }
    func testVoiceEffects() async throws {
        let src = Store.url(id, "s.wav"), tone = (0..<32000).map { (i: Int) -> Float in let a: Double = 2 * Double.pi * 300 * Double(i) / 16000; return Float(0.4 * sin(a)) }
        try Listen.wav(tone[...]).write(to: src)
        func pitch(_ x: [Float]) -> Double { let s = x[8000..<24000]; return Double(zip(s, s.dropFirst()).filter { $0 <= 0 && $1 > 0 }.count) }
        for f in VoiceFx.allCases {
            let out = Store.url(id, "\(f).m4a"); try await AudioWork.run(src, to: out, noise: 0, fx: f)
            let y = try await Listen.samples(out)
            XCTAssertEqual(Double(y.count), 32000, accuracy: 600, "\(f)"); XCTAssertGreaterThan(rms(y[8000..<24000]), 0.02, "\(f)")
            if f == .deep { XCTAssertEqual(pitch(y), 300 * pow(2, -480.0 / 1200), accuracy: 12) }; if f == .high { XCTAssertEqual(pitch(y), 300 * pow(2, 620.0 / 1200), accuracy: 15) }
        }
    }
    func testMusicMakesRoomForSpeech() async throws {
        let e = AudioWork.envelope(start: 0, length: 10, volume: 1, fadeIn: 1, fadeOut: 1, talk: [.init(start: 3, end: 4), .init(start: 4.5, end: 5)], dip: 0.25)
        func at(_ t: Double) -> Double { let i = e.firstIndex { $0.t >= t }!; if i == 0 { return e[0].v }; let a = e[i - 1], b = e[i]; return a.v + (b.v - a.v) * (t - a.t) / (b.t - a.t) }
        XCTAssertEqual(at(0), 0); XCTAssertEqual(at(2), 1, accuracy: 1e-6); XCTAssertEqual(at(3.5), 0.25, accuracy: 1e-6); XCTAssertEqual(at(4.2), 0.25, accuracy: 1e-6); XCTAssertEqual(at(7), 1, accuracy: 1e-6); XCTAssertEqual(at(10), 0)
        // And in a finished mix: a "voice" from 1 to 2 seconds over steady music.
        var v = [Float](repeating: 0, count: 48000); for i in 16000..<32000 { v[i] = 0.4 * sin(Float(i) * 0.02) }
        try Listen.wav(v[...]).write(to: Store.url(id, "v.wav")); let hum: [Float] = (0..<48000).map { (i: Int) -> Float in 0.2 * sin(Float(i) * 0.9) }; try Listen.wav(hum[...]).write(to: Store.url(id, "m.wav"))
        var p = Project(name: "d"); p.id = id; p.duck = 0.75
        p.audios = [AudioItem(file: "v.wav", name: Voice.name, total: 3, duration: 3), AudioItem(file: "m.wav", name: "Music", total: 3, duration: 3)]
        let made = try await Exporter.sound(p, voiceOnly: false), out = try XCTUnwrap(made), y = try await Listen.samples(out)
        func high(_ a: Int, _ b: Int) -> Float { var d: [Float] = []; for i in a..<b { d.append(y[i + 1] - y[i]) }; return rms(d[...]) }
        print("DUCK \(high(3000, 9000)) -> \(high(20000, 28000))"); XCTAssertLessThan(high(20000, 28000), high(3000, 9000) * 0.45)
    }
    func testCaptionAccuracyTools() {
        Fixes.learn("කදුකරේ", "කඳුකරේ"); XCTAssertEqual(Fixes.apply("අපි කදුකරේ, ගියා"), "අපි කඳුකරේ, ගියා")
        XCTAssertEqual(Fixes.change("අද අපි යනවා", "අද ඔයා යනවා").map { [$0.0, $0.1] }, ["අපි", "ඔයා"]); XCTAssertNil(Fixes.change("අද අපි", "හෙට ඔයා"))
        let j = Speech.pieces("[{\"start\":0.2,\"end\":1.1,\"text\":\"අද අපි\"},{\"start\":1.4,\"end\":2,\"text\":\"යනවා\"}]", length: 3)
        XCTAssertEqual(j.count, 2); XCTAssertEqual(j[1].span?.start, 1.4); XCTAssertNil(Speech.pieces("[{\"start\":5,\"end\":1,\"text\":\"අ\"}]", length: 3)[0].span); XCTAssertEqual(Speech.pieces("අද", length: 3)[0].text, "අද")
        var l = [Float](repeating: 1, count: 300); for i in 107...110 { l[i] = 0.05 }
        let w = Captions.snap([Word(text: "a", t: 0.5, d: 0.5), Word(text: "b", t: 1, d: 0.6)], l)
        XCTAssertEqual(w[1].t, 1.07, accuracy: 0.011); XCTAssertEqual(w[1].t + w[1].d, 1.6, accuracy: 1e-6)
        let faint: [Float] = (0..<16000).map { (i: Int) -> Float in 0.01 * sin(Float(i) * 0.3) }
        XCTAssertGreaterThan(rms(Captions.polish(faint)[8000...]), 0.05)
    }
    func testStickersDraw() throws {
        for (i, s) in Stickers.sinhala.enumerated() {
            let c = try XCTUnwrap(TextDrawing.draw(TextItem(text: s.text, start: 0, duration: 1, style: s.style), active: nil, shown: 99, width: 1080)); XCTAssertLessThan(c.width, 1080)
            if let d = ProcessInfo.processInfo.environment["OUT"] { try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); try? UIImage(cgImage: c).pngData()?.write(to: URL(fileURLWithPath: d + "/sticker-\(i).png")) }
        }
        for d in Drawn.allCases {
            let i = try XCTUnwrap(TextDrawing.drawn(d, Stickers.shape(d), t: 1, width: 1080)), c = try XCTUnwrap(Compositor.context.createCGImage(i, from: i.extent))
            if let o = ProcessInfo.processInfo.environment["OUT"] { try? UIImage(cgImage: c).pngData()?.write(to: URL(fileURLWithPath: o + "/shape-\(d).png")) }
        }
    }
    /// A clip without sound under a song: ignoring the song leaves nothing, which is not a failure.
    func testCaptionsHearTheSong() async throws {
        let id = UUID(); defer { Store.delete(id) }; try FileManager.default.createDirectory(at: Store.folder(id), withIntermediateDirectories: true)
        let m = try await Store.importMedia(try XCTUnwrap(Samples.url(0)), into: id); var p = Project(name: "x"); p.id = id; p.clips = [Clip(media: m, sourceDuration: 5)]
        let none = try await Exporter.sound(p, voiceOnly: false); XCTAssertNil(none)
        var a = try await Store.importAudio(try XCTUnwrap(Music.url("drop-phonk")), name: "s", into: id); a.duration = 5; p.audios = [a]
        let alone = try await Captions.heard(p, voiceOnly: true), all = try await Captions.heard(p, voiceOnly: false)
        XCTAssertTrue(alone.isEmpty); XCTAssertGreaterThan(all.count, Int(4 * Listen.rate)); XCTAssertGreaterThan(all.map(abs).max() ?? 0, 0.01)
    }
}
