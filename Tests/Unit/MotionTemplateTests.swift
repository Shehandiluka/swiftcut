import AVFoundation
import XCTest
@testable import SwiftCut

/// Photos that perform: the numbers, the drawing on the graphics chip, and moving a template to another song.
final class MotionTemplateTests: XCTestCase {
    func keep(_ i: CIImage, _ s: CGSize, _ name: String) throws {
        let c = try XCTUnwrap(Compositor.context.createCGImage(i, from: CGRect(origin: .zero, size: s)))
        guard let d = ProcessInfo.processInfo.environment["OUT"] else { return }
        try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); try? UIImage(cgImage: c).jpegData(compressionQuality: 0.8)?.write(to: URL(fileURLWithPath: d + "/" + name + ".jpg"))
    }
    func testAllAreThere() throws {
        XCTAssertEqual(MotionTemplates.all.count, 30)
        for t in MotionTemplates.all {
            XCTAssertNoThrow(try TemplateStore.check(t), t.name); XCTAssertNotNil(Music.url(t.music!), t.name); XCTAssertNotNil(MotionTemplates.film(t), t.name)
            XCTAssertTrue(Template.supported.isSuperset(of: t.features)); XCTAssertLessThan(t.length, 26)
            // A picture changes at the drop.
            var at = 0.0; let cuts = t.slots.map { s -> Double in at += s.length; return at }; XCTAssertTrue(cuts.contains { abs($0 - t.drop!) < 0.001 }, t.name)
            let back = try TemplateStore.read(JSONEncoder().encode(t)); XCTAssertEqual(back.slots, t.slots)
        }
    }
    func testPace() {
        for f in [Moves.out(0, 5.5), Moves.gone(0, 5.5), Moves.back(0), Moves.soft(0)] { XCTAssertEqual(f, 0, accuracy: 1e-9) }
        for f in [Moves.out(1, 5.5), Moves.gone(1, 5.5), Moves.back(1), Moves.soft(1)] { XCTAssertEqual(f, 1, accuracy: 1e-9) }
        // At rest a plate that fills the canvas is exactly the canvas.
        let m = Moves.matrix(Moves.Spot()), p = m * SIMD3(0.5, 0.25, 1); XCTAssertEqual(p.x / p.z, 0.5, accuracy: 1e-9); XCTAssertEqual(p.y / p.z, 0.25, accuracy: 1e-9)
    }
    /// Every template, drawn at six moments, and how long a frame takes.
    func testDrawing() throws {
        XCTAssertTrue(Stagehand.shared.isReady); let s = CGSize(width: 270, height: 480)
        for (n, t) in MotionTemplates.all.enumerated() {
            let part = MotionTemplates.moody.contains(t.id) ? 0.4 : 1.0       // most of a mood happens in its opening
            let scene = TemplateMotion.scene(t); var sheet = CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: s.width * 12, height: s.height)); let from = Date()
            for k in 0..<12 { let i = scene.render(at: part * t.length * (Double(k) + 0.35) / 12, size: s) { _ in nil }; sheet = i.transformed(by: CGAffineTransform(translationX: CGFloat(k) * s.width, y: 0)).composited(over: sheet) }
            try keep(sheet.transformed(by: CGAffineTransform(scaleX: 0.5, y: 0.5)), CGSize(width: s.width * 6, height: s.height / 2), String(format: "motion-%02d", n)); print("MOTION \(n) \(String(format: "%.0f", Date().timeIntervalSince(from) * 1000 / 12)) ms")
        }
        // Up, down, left and right are where they should be: a card on its backdrop, upright.
        var c = Clip(media: Media(file: "a", kind: .photo, duration: 0, width: 1, height: 1, hasAudio: false), sourceDuration: 2); c.move = Move(hold: .none)
        let l = Scene.Layer(clip: c, start: 0, length: 2, track: nil, orient: .identity, photo: Samples.url(0)), shape = try XCTUnwrap(Samples.url(0).flatMap(Scene.photo)).extent, full = CGSize(width: 480, height: (480 * shape.height / shape.width / 2).rounded() * 2)
        let moved = Scene(main: [l], overlays: [], texts: [], background: "000000", best: true).render(at: 1, size: full) { _ in nil }
        var q = l; q.clip.move = nil; q.clip.fill = true; let plain = Scene(main: [q], overlays: [], texts: [], background: "000000", best: true).render(at: 1, size: full) { _ in nil }
        func row(_ i: CIImage, _ y: CGFloat) -> Double { var px = [UInt8](repeating: 0, count: 4); let a = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: i, kCIInputExtentKey: CIVector(cgRect: CGRect(x: 120, y: y, width: 240, height: 90))])!.outputImage!; Compositor.context.render(a, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!); return Double(px[0]) + Double(px[1]) + Double(px[2]) }
        let top = full.height - 150; XCTAssertEqual(row(moved, top), row(plain, top), accuracy: 70); XCTAssertEqual(row(moved, 60), row(plain, 60), accuracy: 60); try keep(moved, full, "motion-upright"); try keep(plain, full, "motion-plain")
    }
    func testFollowsAnotherSong() async throws {
        let t = try XCTUnwrap(MotionTemplates.all.first), u = try XCTUnwrap(Music.url("drop-baila")), map = try await BeatMap.of(u)
        print("DROP bpm \(map.tempo.bpm) at \(BeatSync.drop(map).map { map.beats[$0].t } ?? -1), expected \(8 * 60 / 126.0)")
        var p = Project(name: "x"); p.clips = t.slots.map { var c = Template.empty($0); c.move = $0.move; return c }
        let f = try XCTUnwrap(BeatSync.follow(p, t, map)), k = f.project.duration / p.duration
        XCTAssertEqual(k, 130 / map.tempo.bpm, accuracy: 0.5); XCTAssertGreaterThanOrEqual(f.from, 0)
        let a = try XCTUnwrap(p.clips.first?.move?.hits.last), b = try XCTUnwrap(f.project.clips.first?.move?.hits.last); XCTAssertEqual(b.t / a.t, f.project.clips[0].duration / p.clips[0].duration, accuracy: 0.001)
        for (id, at) in [("drop-phonk", 3.69), ("drop-love", 5.22), ("drop-sky", 3.43), ("drop-raja", 4.62), ("drop-baila", 3.81)] { let m = try await BeatMap.of(XCTUnwrap(Music.url(id))); let d = BeatSync.drop(m).map { m.beats[$0].t } ?? -1; print("DROP \(id) \(m.tempo.bpm) \(d)"); XCTAssertEqual(d, at, accuracy: 0.2, id) }
    }
    func testChoreography() {
        let m = Media(file: "a", kind: .photo, duration: 0, width: 3, height: 4, hasAudio: false), c = (0..<12).map { Clip(media: m, sourceDuration: $0 % 4 == 0 ? 2 : 0.6) }, d = Move.choreograph(c)
        XCTAssertEqual(d.map(\.duration), c.map(\.duration)); XCTAssertEqual(d[0].move?.enter, Move.Swing.none); XCTAssertEqual(d[11].move?.leave, Move.Swing.none)
        for i in 1..<12 { XCTAssertEqual(d[i].move?.enter, d[i - 1].move?.leave) }
        let s = d[4].split(at: 1)!; XCTAssertEqual((s.0.move?.hits.count ?? 0) + (s.1.move?.hits.count ?? 0), d[4].move?.hits.count); XCTAssertEqual(s.0.move?.leave, Move.Swing.none)
    }
    /// A real export of one template with real files, start to finish.
    func testExport() async throws {
        let id = UUID(); defer { Store.delete(id) }; try FileManager.default.createDirectory(at: Store.folder(id), withIntermediateDirectories: true)
        var media: [Media] = []; for i in 0..<5 { media.append(try await Store.importMedia(try XCTUnwrap(Samples.url(i)), into: id)) }
        let t = MotionTemplates.all[1], p = try await t.project(with: media, id: id), from = Date(), u = try await Exporter.run(p, quality: .hd, fps: 30) { _ in }
        let length = try await AVURLAsset(url: u).load(.duration).seconds; XCTAssertEqual(length, t.length, accuracy: 0.2); print("MOTION export \(String(format: "%.1f", Date().timeIntervalSince(from))) s for \(String(format: "%.1f", length)) s")
    }
    /// A song in, a template for that song out: every cut on one of its beats, and something big where it opens up.
    func testTemplateFromASong() async throws {
        XCTAssertTrue(Set(MotionTemplates.phrases.map(\.part)).isSuperset(of: [.opening, .drop, .middle, .ending]))
        for id in ["drop-phonk", "drop-baila", "beat", "calm", "baila"] {
            let m = try await BeatMap.of(XCTUnwrap(Music.url(id))), g = SongTemplate.grid(m)
            for seed in 1...4 { for s in [15.0, 30] {
                guard let o = SongTemplate.make(m, seconds: s, seed: seed) else { XCTAssertLessThan(g.count, 17, id); continue }
                XCTAssertTrue(o.template.slots.allSatisfy { $0.move?.isSane == true }); XCTAssertNoThrow(try TemplateStore.check(o.template)); XCTAssertLessThanOrEqual(o.from + o.template.length, m.source.duration + 0.1, id)
                var at = o.from
                for x in o.template.slots { at += x.length; if x.length > 0.3 { XCTAssertLessThan((g + zip(g, g.dropFirst()).map { ($0 + $1) / 2 }).map { abs($0 - at) }.min()!, 0.12, "\(id) cut off the beat") } }
            } }
            print("DROP song \(id) bpm \(m.tempo.bpm) slots \(SongTemplate.make(m, seconds: 20, seed: 1)?.template.slots.count ?? 0) from \(SongTemplate.make(m, seconds: 20, seed: 1)?.from ?? -1)")
        }
        // Moods of every length, with words that stay inside the video and in order.
        let n = try await BeatMap.of(XCTUnwrap(Music.url("drop-night")))
        for seed in 1...8 { for s in [15.0, 20, 30] {
            let o = try XCTUnwrap(SongTemplate.make(n, seconds: s, seed: seed, mood: true, photos: seed % 2 == 0 ? 1 : 4)); XCTAssertNoThrow(try TemplateStore.check(o.template)); let g = try XCTUnwrap(o.template.slots.last?.move?.score?["g"]); XCTAssertEqual(try XCTUnwrap(g.last)[1], 0); for x in o.template.slots { for (c, l) in x.move?.score ?? [:] { XCTAssertTrue(zip(l, l.dropFirst()).allSatisfy { $0[0] <= $1[0] + 1e-6 }, "\(c) out of order") } }
            let w = try XCTUnwrap(SongTemplate.lyrics("ඔයා නැති මේ රෑ අහස දිහා බලාගෙන", n, songFrom: o.from, start: 5, end: o.template.length - 0.4)); XCTAssertEqual(w.words.count, 7); XCTAssertLessThanOrEqual(w.end, o.template.length); XCTAssertTrue(zip(w.words, w.words.dropFirst()).allSatisfy { $0.t < $1.t })
        } }
        let m = try await BeatMap.of(XCTUnwrap(Music.url("drop-phonk"))), a = SongTemplate.make(m, seconds: 20, seed: 1), b = SongTemplate.make(m, seconds: 20, seed: 2), c = SongTemplate.make(m, seconds: 20, seed: 1)
        XCTAssertNotEqual(a?.template.slots, b?.template.slots); XCTAssertEqual(a?.template.slots, c?.template.slots)
    }
    /// Every ready template on songs it wasn't made for, from the start, from a chosen place and on a very short song.
    func testReadyTemplatesOnAnySong() async throws {
        let media = (0..<4).map { Media(file: "p\($0)", kind: .photo, duration: 0, width: 900, height: 1600, hasAudio: false) }
        for id in ["drop-phonk", "drop-night", "baila", "lofi"] {
            let m = try await BeatMap.of(XCTUnwrap(Music.url(id))), all = SongFit.ranked(m, photos: 4); XCTAssertEqual(Set(all.map(\.id)), Set(MotionTemplates.all.map(\.id)))
            XCTAssertEqual(MotionTemplates.moody.contains(all[0].id), m.isCalm, id); print("FIT \(id) \(m.tempo.bpm) calm \(m.isCalm): \(all.prefix(4).map(\.name))")
            for total in [m.source.duration, 9] { for floor in [0, 4.0] { for t in all {
                let song = AudioItem(file: "s", name: id, total: total, duration: total), p = try XCTUnwrap(SongFit.project(media, like: t, song: song, map: m, floor: floor, aspect: .tall, id: UUID())), a = try XCTUnwrap(p.audios.first)
                XCTAssertFalse(p.clips.isEmpty); XCTAssertGreaterThanOrEqual(a.sourceStart, floor - 0.06); XCTAssertLessThanOrEqual(a.sourceStart + p.mainEnd, total + 0.1, "\(id) \(t.name) outlasts the song"); XCTAssertGreaterThan(p.mainEnd, min(12, (total - floor) * 0.55), "\(id) \(t.name) is too short"); XCTAssertTrue(p.clips.allSatisfy { $0.move?.isSane != false })
            } } }
            if let o = SongTemplate.make(m.starting(at: 4), seconds: 15, seed: 1, floor: 4) { XCTAssertGreaterThanOrEqual(o.from, 3.95) }
        }
    }
}
