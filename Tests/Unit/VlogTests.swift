import AVFoundation
import XCTest
@testable import SwiftCut

final class VlogTests: XCTestCase {
    var id = UUID()
    override func setUpWithError() throws { id = UUID(); try FileManager.default.createDirectory(at: Store.folder(id), withIntermediateDirectories: true); Consent.forgetAll() }
    override func tearDown() { Store.delete(id); Consent.stand = nil }

    /// Twenty-four clips of a day: wide and tall, some filmed at 60 frames a second, six with someone talking, two photos.
    func day(_ n: Int = 24) -> Vlog {
        var v = Vlog(), dice = Vlog.Dice(s: 5)
        for i in 0..<n {
            let photo = i % 11 == 10, wide = i % 3 == 0, len = photo ? 0 : 6 + dice.roll() * 24
            var s = Vlog.Shot(media: Media(file: "c\(i).mov", kind: photo ? .photo : .video, duration: len, width: wide ? 1920 : 1080, height: wide ? 1080 : 1920, hasAudio: !photo)); s.fps = i % 2 == 0 ? 60 : 30; s.faceX = 0.3; s.faceY = 0.4
            var t = 0.0; while t < len { s.marks.append(.init(t: t, good: dice.roll(), move: 0.02 + 0.05 * dice.roll(), light: 0.3 + 0.3 * dice.roll())); t += 0.17 }
            if i % 4 == 1, !photo { s.talk = [.init(a: 0.5, b: 3.2), .init(a: 3.8, b: 5.6)] }
            v.shots.append(s)
        }
        var a = AudioItem(file: "s.m4a", name: "Beat", total: 41, duration: 41); a.library = "beat"; v.song = a
        v.map = BeatMap(source: .init(sha256: "", duration: 41), tempo: .init(bpm: 120, confidence: 0.9, alternatives: []), beats: (0..<80).map { .init(t: 0.4 + Double($0) * 0.5, strength: 1, downbeat: $0 % 4 == 0) }, onsets: [], sections: [])
        return v
    }
    func whole(_ v: Vlog, _ why: String) {
        let at = v.bounds(), tall = v.project(id, .tall, name: "a"), wide = v.project(id, .wide, name: "b"); XCTAssertEqual(tall.clips.count, v.cuts.count, why)
        XCTAssertEqual(tall.mainEnd, at.last!, accuracy: 0.05, why); XCTAssertEqual(wide.layout.map(\.start), tall.layout.map(\.start), why); XCTAssertTrue(ProjectFile.sane(tall), why)
        for (i, c) in tall.clips.enumerated() {
            XCTAssertGreaterThan(c.duration, 0.3, why); XCTAssertGreaterThanOrEqual(c.sourceStart, 0, why)
            if c.media.kind == .video { XCTAssertLessThanOrEqual(c.sourceStart + c.sourceDuration, c.media.duration + 0.02, why) }
            if v.cuts[i].kind == .talk { XCTAssertEqual(c.speed, 1, why); XCTAssertEqual(c.duration, v.cuts[i].length, accuracy: 0.02, why); XCTAssertEqual(c.transition.kind, .none, why) }
        }
        let main = v.cuts.filter { $0.kind != .hook }, path = Dictionary(uniqueKeysWithValues: v.order.enumerated().map { ($1, $0) }); XCTAssertEqual(main.map { path[$0.moment.shot]! }, main.map { path[$0.moment.shot]! }.sorted(), "the day keeps its order, \(why)")
    }
    func testEveryLengthAndStyle() {
        for s in Vlog.Style.allCases { for l in [15.0, 30, 60, 120, 180] { for talk in [true, false] {
            var v = day(); v.options.style = s; v.options.length = l; v.options.talk = talk; v.choose(); let why = "\(s) \(l) \(talk)", got = v.bounds().last ?? 0; whole(v, why)
            print("VLOG \(why): \(v.cuts.count) cuts, \(String(format: "%.1f", got))s, talk \(v.cuts.filter { $0.kind == .talk }.count), slow \(v.cuts.filter { $0.speed < 1 }.count)")
            XCTAssertEqual(got, l, accuracy: l * 0.22 + 2, why); XCTAssertEqual(v.cuts.contains { $0.kind == .talk }, talk, why)
            // Whatever isn't a sentence ends on a beat, unless none is near.
            let ends = zip(v.cuts, v.bounds().dropFirst()).filter { $0.0.kind != .talk }.map(\.1), on = ends.filter { let x = ($0 / 0.5).rounded() * 0.5; return abs(x - $0) < 0.02 || $0 > 39 }; XCTAssertGreaterThan(Double(on.count), Double(ends.count) * 0.9, why)
            if l >= 120, !talk { XCTAssertEqual(Set(v.cuts.map(\.moment.shot)).count, 24, "every clip has its place, \(why)") }
        } } }
    }
    func testAnswersAreFollowed() {
        var v = day(); v.options.length = 90; v.options.title = "නුවරඑළිය"; v.options.place = "2026"; v.options.ending = "ස්තූතියි"; v.choose(); var p = v.project(id, .tall, name: "x")
        XCTAssertEqual(p.texts.map(\.text), ["නුවරඑළිය", "2026", "ස්තූතියි"]); XCTAssertGreaterThan(v.cuts.filter { $0.speed <= 0.5 }.count, 0); XCTAssertTrue(v.cuts.filter { $0.speed <= 0.5 }.allSatisfy { v.shots[$0.moment.shot].fps >= 50 }); XCTAssertEqual(p.duck, 0.65); XCTAssertGreaterThan(p.audios.count, 1); XCTAssertEqual(p.background, "blur"); XCTAssertFalse(p.effects.isEmpty)
        XCTAssertEqual(p.audios.last!.end, p.mainEnd, accuracy: 0.05)
        v.options.slow = .none; v.options.effects = false; v.options.music = 0; v.choose(); p = v.project(id, .tall, name: "x"); XCTAssertTrue(v.cuts.allSatisfy { $0.speed == 1 && !$0.ramp && $0.kind != .hook }); XCTAssertTrue(p.audios.isEmpty && p.effects.isEmpty); XCTAssertTrue(p.clips.allSatisfy(\.keys.isEmpty))
        // The order they were filmed in, whatever order they were chosen in.
        for i in v.shots.indices { v.shots[i].filmed = Date(timeIntervalSince1970: Double(1000 - i)) }; XCTAssertEqual(v.order.first, 23); v.options.byTime = false; XCTAssertEqual(v.order.first, 0)
        // Little material makes a shorter vlog, not a stretched one.
        var few = day(3); few.options.length = 300; few.choose(); whole(few, "few"); XCTAssertLessThan(few.bounds().last!, 120)
        XCTAssertEqual(try ProjectFile.decoder.decode(Vlog.self, from: ProjectFile.encoder.encode(v)).cuts, v.cuts)
    }
    func testChanges() throws {
        var v = day(); v.options.length = 60; v.choose(); let first = v.cuts, len = v.bounds().last!
        XCTAssertTrue(v.apply(.drop(3))); XCTAssertEqual(v.cuts.map(\.id), first.enumerated().filter { $0.offset != 2 }.map(\.element.id)); XCTAssertFalse(v.apply(.drop(500))); whole(v, "drop")
        let was = v.cuts[5].moment; XCTAssertTrue(v.apply(.swap(6))); XCTAssertFalse(v.cuts[5].moment.meets(was)); whole(v, "swap")
        v.apply(.shorter); XCTAssertLessThan(v.bounds().last!, len * 0.85); XCTAssertFalse(v.cuts.contains { $0.moment.meets(was) }, "what was refused stays out"); let n = v.cuts.count; v.apply(.faster); XCTAssertGreaterThan(v.cuts.count, n); whole(v, "faster")
        let a = v.cuts.map(\.moment.from); v.apply(.again); XCTAssertNotEqual(v.cuts.map(\.moment.from), a); whole(v, "again"); v.apply(.talk(false)); XCTAssertFalse(v.cuts.contains { $0.kind == .talk })
        for (s, c) in [("3 වෙනි clip එක අයින් කරන්න", [VlogChange.drop(3)]), ("දෙවෙනි clip එක මාරු කරන්න", [.swap(2)]), ("ටිකක් කෙටි කරන්න", [.shorter]), ("සින්දුව අඩු කරන්න", [.music(0.35)]), ("සින්දුව නැතුව", [.music(0)]), ("slow motion වැඩි කරන්න", [.slow(.much)]), ("slow motion එපා", [.slow(.none)]), ("subtitles අයින් කරන්න", [.captions(false)]), ("වෙන සින්දුවක් දාන්න", [.newSong]), ("තත්පර 45ක් කරන්න", [.length(45)]), ("විනාඩි 2ක් කරන්න", [.length(120)]), ("\"අපේ ට්‍රිප් එක\" කියලා දාන්න", [.title("අපේ ට්‍රිප් එක")]), ("make it shorter and faster", [.shorter, .faster]), ("remove clip 7", [.drop(7)])] { XCTAssertEqual(VlogChange.parse(s), c, s) }
        XCTAssertNil(VlogChange.parse("හඳට යමු")); XCTAssertEqual(VlogChange.read("- drop 4"), .drop(4)); XCTAssertNil(VlogChange.read("delete everything")); XCTAssertNil(VlogChange.read("length 999999")); XCTAssertEqual(VlogChange.read("title A day out"), .title("A day out"))
    }
    func testSubtitlesFollowTheirSentence() {
        var v = day(); v.options.length = 60; v.options.subtitles = true; v.choose(); let need = v.unheard; XCTAssertFalse(need.isEmpty)
        for m in need { v.heard.append(.init(shot: m.shot, from: m.from, length: m.length, words: [Word(text: "s\(m.shot)-\(Int(m.from * 10))", t: 0.2, d: 0.5), Word(text: "ලස්සනයි", t: 0.8, d: 0.5)])) }; XCTAssertTrue(v.unheard.isEmpty)
        func right(_ v: Vlog) { let at = v.bounds(), t = v.project(id, .tall, name: "").texts.filter(\.isCaption); for (i, c) in v.cuts.enumerated() where c.kind == .talk { let s = "s\(c.moment.shot)-\(Int(c.moment.from * 10))"; if v.heard.contains(where: { $0.shot == c.moment.shot && $0.from == c.moment.from }) { XCTAssertEqual(t.first { $0.text.hasPrefix(s) }?.start ?? -1, at[i] + 0.2, accuracy: 0.01, s) } } }
        right(v); if let i = v.cuts.firstIndex(where: { $0.kind != .talk }) { v.apply(.drop(i + 1)) }; right(v); XCTAssertTrue(v.unheard.isEmpty, "dropping a picture needs nothing new written")
    }
    /// The whole way with real files: clips in, watched, chosen, laid, built and drawn.
    func testFromClipsToPicture() async throws {
        var list: [Media] = []; for k in 0..<4 { list.append(try Demo.media(id, k, seconds: 5)) }; for k in 0..<2 { list.append(try Store.importImage(XCTUnwrap(Samples.url(k)), into: id)) }
        let voice = URL(fileURLWithPath: "/tmp/say.wav"), talks = FileManager.default.fileExists(atPath: voice.path)
        if talks { let both = Store.url(id, "talk.mov"); try await Eraser.join(Store.url(id, "scene0.mov"), sound: voice, from: 0, length: 5, orient: .identity, to: both); list.append(try await Store.importMedia(both, into: id)) }
        var v = Vlog(); let t = Date(); for m in list { v.shots.append(try await Vlog.look(m, in: id)) }; print("VLOG watched \(list.count) clips in \(String(format: "%.1f", Date().timeIntervalSince(t)))s"); XCTAssertTrue(v.shots.filter { $0.media.kind == .video }.allSatisfy { $0.marks.count > 15 }); if talks { XCTAssertTrue(v.talks) }
        let a = try await Store.importAudio(Music.url("beat")!, name: "Beat", into: id, origin: .bundled, library: "beat"); v.song = a; v.map = try await BeatMap.of(Store.url(id, a.file)); v.options.length = 15; v.options.title = "කඳුකරේ දවසක්"; v.options.place = "නුවරඑළිය"; v.choose()
        Consent.stand = { _ in false }; if let m = v.unheard.first { do { _ = try await Vlog.write(m, v.shots[m.shot], in: id, .si); XCTFail("sent without permission") } catch { XCTAssertTrue(error is Consent.Refused) } }
        for (s, n) in [(Aspect.tall, "tall"), (.wide, "wide")] {
            let p = v.project(id, s, name: "v"); try Store.save(p); try v.write(id); let b = try await Builder.build(p), g = AVAssetImageGenerator(asset: b.composition); g.videoComposition = b.video(p, width: s == .wide ? 640 : 360, fps: 30)
            for (k, x) in [1.0, p.mainEnd * 0.35, p.mainEnd * 0.6, p.mainEnd - 0.6].enumerated() { let i = try await g.image(at: Builder.time(x)).image; if let d = ProcessInfo.processInfo.environment["OUT"] { try? UIImage(cgImage: i).pngData()?.write(to: URL(fileURLWithPath: d + "/vlog-\(n)-\(k).png")) } }
        }
        XCTAssertEqual(Vlog.read(id)?.cuts, v.cuts); XCTAssertTrue(ProjectFile.used(v.project(id, .tall, name: "")).contains(Vlog.file))
    }
}
