import XCTest
@testable import SwiftCut

final class ModelTests: XCTestCase {
    func clip(_ s: Double, total: Double = 20) -> Clip { Clip(media: Media(file: "a.mov", kind: .video, duration: total, width: 1080, height: 1920, hasAudio: true), sourceDuration: s) }

    func testSpeedAndSplit() {
        var c = clip(8); c.speed = 2
        XCTAssertEqual(c.duration, 4, accuracy: 1e-6)
        c.curve = [1, 1, 4, 0.5, 1]; c.sourceStart = 3
        let whole = c.duration, (a, b) = c.split(at: whole * 0.4)!
        XCTAssertEqual(a.sourceDuration + b.sourceDuration, 8, accuracy: 1e-6)
        XCTAssertEqual(b.sourceStart, 3 + a.sourceDuration, accuracy: 1e-6)
        XCTAssertEqual(a.duration + b.duration, whole, accuracy: 0.12)
        XCTAssertNil(c.split(at: 0.01))
    }
    func testLayoutWithTransitions() {
        var p = Project(name: "t"); p.clips = [clip(4), clip(1), clip(4)]
        p.clips[0].transition = Transition(kind: .zoom, duration: 2); p.clips[1].transition = Transition(kind: .push, duration: 0.3)
        XCTAssertEqual(p.layout[1].start, 4 - 0.45, accuracy: 1e-6)
        XCTAssertEqual(p.duration, 9 - 0.45 - 0.3, accuracy: 1e-6)
        XCTAssertGreaterThanOrEqual(p.layout[2].start, p.layout[1].start + 0.45)
    }
    func testKeyframes() {
        var c = clip(4); Keys.set(&c.keys, at: 2, pose: Pose(x: 1)); Keys.set(&c.keys, at: 0, pose: Pose())
        XCTAssertEqual(c.pose(at: 1).x, 0.5, accuracy: 1e-6); XCTAssertEqual(c.pose(at: 9).x, 1)
        let (a, b) = c.split(at: 1)!
        XCTAssertEqual(a.pose(at: 1).x, 0.5, accuracy: 1e-6); XCTAssertEqual(b.pose(at: 0).x, 0.5, accuracy: 1e-6); XCTAssertEqual(b.pose(at: 1).x, 1, accuracy: 1e-6)
    }
    func testTrimStaysInsideTheSource() {
        var c = clip(4, total: 6); c.sourceStart = 1
        XCTAssertEqual(Editor.trimmed(c, head: false, by: 9).sourceDuration, 5, accuracy: 1e-6)
        XCTAssertEqual(Editor.trimmed(c, head: true, by: -9).sourceStart, 0, accuracy: 1e-6)
        XCTAssertEqual(Editor.trimmed(c, head: true, by: 9).duration, 0.1, accuracy: 1e-6)
    }
    @MainActor func testEditorUndoSplitDelete() {
        var p = Project(name: "t"); p.clips = [clip(4), clip(4)]
        let e = Editor(p); defer { e.close(); Store.delete(p.id) }
        e.clock.t = 2; e.split(); XCTAssertEqual(e.project.clips.count, 3); XCTAssertEqual(e.project.duration, 8, accuracy: 1e-6)
        e.remove(); XCTAssertEqual(e.project.duration, 6, accuracy: 1e-6)
        e.undo(); e.undo(); XCTAssertEqual(e.project.clips, p.clips); e.redo(); XCTAssertEqual(e.project.clips.count, 3)
        e.addText("ආයුබෝවන්"); e.setPose(Pose(x: 0.1)); e.settle(); XCTAssertEqual(e.text?.pose.x, 0.1)
        e.toggleKey(); XCTAssertTrue(e.keyHere); e.toggleKey(); XCTAssertFalse(e.keyHere); XCTAssertEqual(e.text?.pose.x, 0.1)
    }
    func testCaptionTiming() {
        let spans = [Listen.Span(start: 1, end: 3), .init(start: 5, end: 6)]
        let w = Captions.align("අද අපි කඳුකරේ යනවා හරිම ලස්සනයි", to: spans)
        XCTAssertEqual(w.count, 6); XCTAssertGreaterThanOrEqual(w[0].t, 1); XCTAssertLessThanOrEqual(w[5].t + w[5].d, 6.01)
        XCTAssertFalse(w.contains { $0.t > 3.01 && $0.t < 4.99 }); XCTAssertEqual(w.map(\.t), w.map(\.t).sorted())
        let l = Captions.lines(w, style: TextStyle(), perLine: 3)
        XCTAssertTrue(l.allSatisfy { $0.words.count <= 3 }); for (a, b) in zip(l, l.dropFirst()) { XCTAssertLessThanOrEqual(a.end, b.start + 1e-6) }
        XCTAssertTrue(Captions.group([.init(start: 0, end: 70)]).allSatisfy { $0.last!.end - $0.first!.start <= 24.001 })
    }
    func testHearsSpeechAndBeats() async throws {
        var x = [Float](repeating: 0.001, count: 16000 * 6)
        for i in 16000..<32000 { x[i] = 0.3 * sin(Float(i) * 0.1) }; for i in 64000..<80000 { x[i] = 0.2 * sin(Float(i) * 0.07) }
        let s = Listen.speech(x); XCTAssertEqual(s.count, 2); XCTAssertEqual(s[0].start, 1, accuracy: 0.1); XCTAssertEqual(s[1].end, 5, accuracy: 0.15)
        let b = Listen.beats(try await Listen.samples(Music.url("beat")!))
        let on = b.filter { abs(($0 / 0.25).rounded() * 0.25 - $0) < 0.06 }
        print("BEATS \(b.count) on grid \(on.count)"); XCTAssertGreaterThan(b.count, 25); XCTAssertGreaterThan(Double(on.count), Double(b.count) * 0.85)
    }
    func testTemplates() throws {
        XCTAssertEqual(BuiltIn.all.count, 20)
        for t in BuiltIn.all { XCTAssertNoThrow(try TemplateStore.check(t)); XCTAssertNotNil(Music.url(t.music!)); XCTAssertLessThan(t.length, 32, t.name) }
        var bad = BuiltIn.all[0]; bad.slots[0].length = .infinity; XCTAssertThrowsError(try TemplateStore.check(bad))
        bad = BuiltIn.all[0]; bad.slots = []; XCTAssertThrowsError(try TemplateStore.check(bad))
        XCTAssertEqual(Store.safeName("../../../etc/passwd"), "passwd"); XCTAssertEqual(Store.safeName(".."), "missing")
        let s = Template.slots(cuts: [1.02, 1.05, 2.5], beats: [1.0, 2.0], total: 4)
        XCTAssertEqual(s.map(\.length), [1, 1.5, 1.5])
        let short = Template.fit(Media(file: "a", kind: .video, duration: 1, width: 1, height: 1, hasAudio: false), .init(length: 2), round: 0)
        XCTAssertEqual(short.duration, 2, accuracy: 1e-6)
    }
    func testFontsAreThere() { for f in TextDrawing.fonts { XCTAssertNotNil(UIFont(name: f.id, size: 20), f.id) } }
}
