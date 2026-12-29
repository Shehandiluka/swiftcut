import AVFoundation
import XCTest
@testable import SwiftCut

/// Files, permission, licences, beats and templates: the promises the app makes about people's work.
final class PlatformTests: XCTestCase {
    var id = UUID()
    override func setUpWithError() throws { id = UUID(); try FileManager.default.createDirectory(at: Store.folder(id), withIntermediateDirectories: true); Consent.forgetAll() }
    override func tearDown() { Store.delete(id); Consent.stand = nil; Consent.forgetAll() }
    func file(_ n: String) -> URL { Store.folder(id).appendingPathComponent(n) }
    func project() throws -> Project { var p = Project(name: "ගම"); p.id = id; p.clips = [Clip(media: try Store.importImage(XCTUnwrap(Samples.url(1)), into: id), sourceDuration: 2)]; return p }

    // MARK: projects are never lost in silence
    func testFormat1IsUpgradedAndKept() throws {
        var p = try project(); p.audios = [AudioItem(file: "v.m4a", name: Voice.name, total: 3, duration: 3), AudioItem(file: "s.m4a", name: "Calm", total: 3, duration: 3)]
        try Data([1, 2, 3]).write(to: file("s.m4a"))
        let old = try JSONEncoder().encode(p); try old.write(to: file("project.json"))
        let q = try XCTUnwrap(Store.all().first { $0.id == id }); XCTAssertEqual(q.audios[0].role, .voice); XCTAssertTrue(q.audios[0].isVoice)
        XCTAssertEqual(q.audios[1].role, .music); XCTAssertNil(q.audios[1].library, "someone's own Calm.mp3 isn't ours")
        try Store.save(q); XCTAssertEqual(try Data(contentsOf: file("project.v1.json")), old)
        let top = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file("project.json"))) as? [String: Any]); XCTAssertEqual(top["format"] as? String, "swiftcut.project"); XCTAssertEqual(top["version"] as? Int, 2)
        XCTAssertEqual(try XCTUnwrap(Store.all().first { $0.id == id }).audios, q.audios)
    }
    func testDamagedAndNewerProjectsAreShown() throws {
        var p = try project(); try Store.save(p); p.name = "දෙවෙනි"; try Store.save(p)
        try Data("{\"format\":\"swiftcut.project\",\"version\":2,\"minReader\":2,\"project\":{\"clips\":[{\"look\":\"hologram\"}]}}".utf8).write(to: file("project.json"))
        guard case .damaged(let can)? = Store.entries().first(where: { $0.id == id })?.state else { return XCTFail("it vanished") }; XCTAssertTrue(can)
        XCTAssertEqual(try ProjectFile.recover(id).name, "ගම"); XCTAssertNotNil(Store.all().first { $0.id == id }); XCTAssertTrue(FileManager.default.fileExists(atPath: file("project.damaged.json").path))
        try Data("{\"format\":\"swiftcut.project\",\"version\":9,\"minReader\":9}".utf8).write(to: file("project.json"))
        guard case .newer? = Store.entries().first(where: { $0.id == id })?.state else { return XCTFail("newer") }
        var bad = p; bad.clips[0].sourceDuration = -5; XCTAssertFalse(ProjectFile.sane(bad)); bad = p; bad.clips[0].speed = 0; XCTAssertFalse(ProjectFile.sane(bad))
    }
    func testFailedSaveIsReported() throws {
        let p = try project(), wall = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try Data([0]).write(to: wall); defer { try? FileManager.default.removeItem(at: wall) }
        XCTAssertThrowsError(try ProjectFile.write(p, in: wall.appendingPathComponent("x"))) { XCTAssertTrue($0 is ProjectFile.Failure) }
    }
    func testTidyKeepsWhatIsUsed() throws {
        let p = try project(); try Store.save(p); let old = [FileAttributeKey.modificationDate: Date().addingTimeInterval(-9000)]
        for n in ["left.mov", p.clips[0].media.file] { if n == "left.mov" { try Data(count: 5000).write(to: file(n)) }; try FileManager.default.setAttributes(old, ofItemAtPath: file(n).path) }
        XCTAssertEqual(ProjectFile.tidy(p), 5000); XCTAssertTrue(FileManager.default.fileExists(atPath: file(p.clips[0].media.file).path)); XCTAssertEqual(ProjectFile.missing(p), [])
    }

    // MARK: nothing is sent without a yes
    func testNothingIsSentWithoutPermission() async {
        var asked: [Consent.Purpose] = []; Consent.stand = { asked.append($0); return false }
        for f in [{ _ = try await Cloud.translate("අ", to: .en) }, { _ = try await Cloud.ask("අ") }, { _ = try await Speech.transcribe(Data(), language: .si, length: 1) }, { _ = try await Cloud.speak("අ", as: "Kore", .natural) }] as [() async throws -> Void] {
            do { try await f(); XCTFail("sent") } catch { XCTAssertTrue(error is Consent.Refused, "\(error)") }
        }
        XCTAssertEqual(asked, [.text, .text, .speech, .voice]); XCTAssertFalse(Consent.allowed(.text))
        Consent.set(.text, true); XCTAssertTrue(Consent.allowed(.text)); XCTAssertFalse(Consent.allowed(.speech)); Consent.set(.text, false); XCTAssertFalse(Consent.allowed(.text))
    }

    // MARK: licences and templates
    func testLicence() {
        var l = License(kind: "licensed", rights: .init(composition: true, master: true, sync: true, performers: true), uses: [.post], territories: ["LK", "IL"], except: nil, starts: "2026-01-01", ends: "2027-01-01", credit: nil, holder: "x")
        let d = ISO8601DateFormatter().date(from: "2026-06-01T00:00:00Z")!; XCTAssertTrue(l.allows(.post, in: "LK", on: d)); XCTAssertFalse(l.allows(.post, in: "US", on: d)); XCTAssertFalse(l.allows(.template, in: "LK", on: d)); XCTAssertFalse(l.allows(.post, in: "LK", on: d.addingTimeInterval(86400 * 400)))
        l.rights.sync = false; XCTAssertFalse(l.allows(.post, in: "LK", on: d)); l.rights.sync = true; l.territories = ["*"]; l.except = ["LK"]; XCTAssertFalse(l.allows(.post, in: "LK", on: d)); XCTAssertTrue(l.allows(.post, in: "DE", on: d))
    }
    func testTemplateKeepsTheEditAndNotTheSong() async throws {
        var p = try project(); p.clips.append(p.clips[0]); p.clips[1].id = UUID()
        p.clips[0].keys = [Key(t: 0, pose: Pose(x: 0.1)), Key(t: 1, pose: Pose(x: 0.3))]; p.clips[0].adjust.contrast = 0.4; p.clips[0].pro.mask.shape = .heart; p.clips[0].crop = Crop(x: 0.1, y: 0.1, w: 0.5, h: 0.5); p.clips[0].lookKeys = [Level(t: 0, v: 0), Level(t: 1, v: 1)]; p.clips[0].blend = .screen
        var o = p.clips[0]; o.id = UUID(); o.start = 1; p.overlays = [o]; p.effects = [FxItem(fx: .vhs, start: 0.5, duration: 1)]; p.duck = 0.5
        let song = try await Store.importAudio(Music.url("beat")!, name: "voice", into: id); XCTAssertFalse(song.isVoice, "a song called voice is still a song"); p.audios = [song]
        let t = try Template.from(p); XCTAssertNotNil(t.sound); XCTAssertNil(t.shareable.sound)
        let u = try XCTUnwrap(TemplateStore.shareable(t)), back = try TemplateStore.read(u); XCTAssertNil(back.sound); XCTAssertLessThan(Space.size(of: u), 60_000); XCTAssertEqual(back.places, 3)
        let q = try await back.project(with: [p.clips[0].media], id: id); let a = q.clips[0], b = p.clips[0]
        XCTAssertEqual(a.keys, b.keys); XCTAssertEqual(a.adjust, b.adjust); XCTAssertEqual(a.pro, b.pro); XCTAssertEqual(a.crop, b.crop); XCTAssertEqual(a.lookKeys, b.lookKeys); XCTAssertEqual(a.blend, .screen); XCTAssertEqual(q.overlays.count, 1); XCTAssertEqual(q.overlays[0].start, 1); XCTAssertEqual(q.effects.count, 1); XCTAssertEqual(q.duck, 0.5); XCTAssertEqual(q.from?.id, t.id)
        // Library music goes by name, with its exact place.
        var lib = try await Store.importAudio(Music.url("lofi")!, name: "Lo-fi", into: id, origin: .bundled, library: "lofi"); lib.sourceStart = 4; lib.duration = 3; p.audios = [lib]
        let s = try Template.from(p); XCTAssertNil(s.sound); XCTAssertEqual(s.sounds?.first?.id, "lofi"); XCTAssertEqual(s.sounds?.first?.from, 4)
        let r = try await s.project(with: [p.clips[0].media], id: id); XCTAssertEqual(r.audios.first?.sourceStart, 4); XCTAssertEqual(r.audios.first?.library, "lofi")
        // Something this app doesn't know is said, not dropped.
        var j = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]; j["requires"] = ["fx.hologram"]
        XCTAssertThrowsError(try TemplateStore.read(JSONSerialization.data(withJSONObject: j))) { XCTAssertEqual($0 as? TemplateStore.Failure, .newer) }
        j["requires"] = nil; j["schema"] = "swiftcut.template/7"; XCTAssertThrowsError(try TemplateStore.read(JSONSerialization.data(withJSONObject: j))) { XCTAssertEqual($0 as? TemplateStore.Failure, .newer) }
        if let d = ProcessInfo.processInfo.environment["OUT"] { try JSONEncoder().encode(s.shareable).write(to: URL(fileURLWithPath: d + "/template-example.json")); try ProjectFile.encode(p).write(to: URL(fileURLWithPath: d + "/project-example.json")) }
    }

    // MARK: beats
    func testFindsThePace() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("library")
        var list = Music.all.map { ($0.id, $0.bpm, Music.url($0.id)!) }; for s in try Library.read(Data(contentsOf: root.appendingPathComponent("index.json"))).music { list.append((s.id, s.bpm, root.appendingPathComponent("music/\(s.id).m4a"))) }
        var right = 0, near = 0
        for (n, bpm, u) in list {
            let began = Date(), m = try await BeatFinder.listen(u), ratio = m.tempo.bpm / bpm, exact = abs(ratio - 1) < 0.02, other = [0.5, 2].contains { abs(ratio / $0 - 1) < 0.02 }
            if exact { right += 1 }; if exact || other { near += 1 }
            print("BEATS \(n) \(bpm) found \(m.tempo.bpm) sure \(String(format: "%.2f", m.tempo.confidence)) beats \(m.beats.count) sections \(m.sections.count) in \(String(format: "%.1f", Date().timeIntervalSince(began)))s")
            XCTAssertEqual(m.beats.map(\.t), m.beats.map(\.t).sorted()); XCTAssertTrue(m.isSure, n)
        }
        XCTAssertGreaterThanOrEqual(right, list.count - 2); XCTAssertEqual(near, list.count)
    }
    func testNoiseHasNoPace() async throws {
        var g = SystemRandomNumberGenerator(); let x = (0..<(16000 * 20)).map { _ in Float.random(in: -0.2...0.2, using: &g) }; try Listen.wav(x[...]).write(to: file("n.wav"))
        let m = try await BeatFinder.listen(file("n.wav")); print("BEATS noise sure \(m.tempo.confidence)"); XCTAssertFalse(m.isSure)
    }
    func testCutsFallOnBeats() async throws {
        let song = try await Store.importAudio(Music.url("beat")!, name: "Beat", into: id, origin: .bundled, library: "beat"), m = try await BeatMap.of(Store.url(id, song.file)); XCTAssertTrue(FileManager.default.fileExists(atPath: Store.url(id, song.file + ".beats.json").path))
        let photo = try Store.importImage(XCTUnwrap(Samples.url(0)), into: id)
        for n in [5, 10, 20] { for mode in BeatSync.Mode.allCases where mode != .custom { for t in [Transition(), Transition(kind: .dissolve, duration: 0.4)] {
            let p = BeatSync.project(Array(repeating: photo, count: n), song: song, map: m, mode: mode, transition: t, look: .none, aspect: .tall, id: id, name: "x"); XCTAssertEqual(p.clips.count, n)
            for x in p.layout.dropLast().prefix(12) {
                let cut = x.end - (x.out?.duration ?? 0) / 2 + p.audios[0].sourceStart, off = m.beats.map { abs($0.t - cut) }.min() ?? 9; XCTAssertLessThan(off, 0.03, "\(mode) \(n)")
            }
            XCTAssertTrue(p.clips.allSatisfy { $0.duration > 0.2 }); XCTAssertEqual(p.audios[0].duration, min(p.mainEnd, song.total - p.audios[0].sourceStart), accuracy: 0.01)
        } } }
        XCTAssertEqual(try XCTUnwrap(BeatSync.tapped([0, 0.5, 1.01, 1.5, 2.0])), 120, accuracy: 2); XCTAssertEqual(BeatSync.halved(m).beats.count, m.beats.count / 2, accuracy: 1); XCTAssertEqual(BeatSync.doubled(m).beats.count, m.beats.count * 2 - 1)
        XCTAssertEqual(BeatSync.grid(bpm: 60, through: 2.25, duration: 5), [0.25, 1.25, 2.25, 3.25, 4.25])
        var v = Clip(media: Media(file: "v", kind: .video, duration: 1, width: 1, height: 1, hasAudio: false), sourceDuration: 1); v = v.fitted(to: 2); XCTAssertEqual(v.duration, 2, accuracy: 1e-6); XCTAssertEqual(v.speed, 0.5, accuracy: 1e-6)
    }

    // MARK: the new editing
    @MainActor func testLayersLocksAndLevels() throws {
        var p = try project(); p.texts = [TextItem(text: "1", start: 0, duration: 2), TextItem(text: "2", start: 0, duration: 2)]
        let e = Editor(p); defer { e.close() }
        e.pick = .text(p.texts[0].id); e.layer(.front); XCTAssertEqual(e.project.texts.map(\.text), ["2", "1"]); e.layer(.back); XCTAssertEqual(e.project.texts.map(\.text), ["1", "2"])
        e.toggleLocked(.text); XCTAssertEqual(e.pick, .none); e.pick = .text(p.texts[0].id); e.remove(); XCTAssertEqual(e.project.texts.count, 2); e.toggleLocked(.text)
        e.pick = .clip(p.clips[0].id); e.toggleVolumeKey(); XCTAssertEqual(e.clip?.volumeKeys?.count, 1); e.clock.t = 1; e.setVolume(0.2); XCTAssertEqual(e.clip?.volumeKeys?.count, 2); XCTAssertEqual(try XCTUnwrap(e.volumeHere), 0.2, accuracy: 1e-9); e.settle()
        e.clock.t = 1; e.split(); XCTAssertEqual(e.project.clips.count, 2); XCTAssertEqual(try XCTUnwrap(e.project.clips[0].volumeKeys?.last?.v), 0.2, accuracy: 1e-6)
        e.toggleHidden(.main); XCTAssertFalse(e.project.shows(.main)); e.saveNow(); XCTAssertEqual(e.saving, .saved); XCTAssertEqual(try XCTUnwrap(Store.all().first { $0.id == id }).hiddenTracks, [.main])
    }
    func testCropShowsThePart() async throws {
        // Left half red, right half blue; cropped to the right half only blue is left.
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; let img = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 400), format: f).image { c in UIColor.red.setFill(); c.fill(CGRect(x: 0, y: 0, width: 200, height: 400)); UIColor.blue.setFill(); c.fill(CGRect(x: 200, y: 0, width: 200, height: 400)) }
        try img.pngData()!.write(to: file("two.png")); var c = Clip(media: Media(file: "two.png", kind: .photo, duration: 0, width: 400, height: 400, hasAudio: false), sourceDuration: 1); c.fill = true; c.crop = Crop(x: 0.5, y: 0, w: 0.5, h: 1); XCTAssertEqual(c.shown, CGSize(width: 200, height: 400))
        var p = Project(name: "c"); p.id = id; p.aspect = .square; p.clips = [c]; let b = try await Builder.build(p), g = AVAssetImageGenerator(asset: b.composition); g.videoComposition = b.video(p, width: 200, fps: 30)
        let i = try await g.image(at: Builder.time(0.5)).image; var px = [UInt8](repeating: 0, count: 4); let x = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; x.draw(i, in: CGRect(x: -20, y: -100, width: 200, height: 200)); XCTAssertGreaterThan(px[2], 200); XCTAssertLessThan(px[0], 60)
    }
    func testExportOptions() async throws {
        var p = try project(); p.clips[0].sourceDuration = 1.2; p.audios = [try await Store.importAudio(Music.url("beat")!, name: "Beat", into: id)]
        for o in [ExportOptions(height: 720, fps: 25, codec: .h264, rate: .small), ExportOptions(height: 1080, fps: 30, codec: .h264, rate: .recommended), ExportOptions(height: 720, fps: 30, codec: .hevc, rate: .recommended)] {
            let u = file("out-\(o.height)-\(o.fps)-\(o.codec.rawValue).mp4"); try await Exporter.run(p, o, to: u) { _ in }
            let a = AVURLAsset(url: u), v = try await a.loadTracks(withMediaType: .video)[0], s = try await v.load(.naturalSize), r = try await v.load(.nominalFrameRate), d = try await v.load(.formatDescriptions)[0]
            XCTAssertEqual(min(s.width, s.height), CGFloat(o.height)); XCTAssertEqual(Double(r), Double(o.fps), accuracy: 1); XCTAssertEqual(CMFormatDescriptionGetMediaSubType(d), o.codec == .hevc ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264); let n = try await a.loadTracks(withMediaType: .audio).count; XCTAssertEqual(n, 1)
            print("EXPORT \(o.height)p\(o.fps) \(o.codec.rawValue) \(Space.size(of: u)) bytes")
        }
        // Stopped half-way, it leaves no file; with a file missing, it says so.
        let u = file("stop.mp4"), q = p, t = Task { try await Exporter.run(q, ExportOptions(height: 2160, fps: 30, codec: .hevc), to: u) { _ in } }; try await Task.sleep(nanoseconds: 150_000_000); t.cancel(); do { try await t.value } catch { XCTAssertTrue(error is CancellationError, "\(error)"); XCTAssertFalse(FileManager.default.fileExists(atPath: u.path)) }
        try FileManager.default.removeItem(at: Store.url(id, p.clips[0].media.file)); do { try await Exporter.run(p, .init(), to: u) { _ in }; XCTFail("missing") } catch { XCTAssertTrue(error is Exporter.Failure) }
    }
    func testCloudAddresses() async {
        let was = Services.shared.now; defer { Services.shared.set(was) }
        Services.shared.set(.init()); XCTAssertFalse(Services.shared.has(.studio)); Services.shared.set(.init(features: ["ai"])); let u = await Services.shared.ai("voice"); XCTAssertEqual(u.host, "cut.swiftlabslk.com")
        XCTAssertNil(try Library.read(Data(#"{"music":[],"templates":[],"voice":"http://x.y"}"#.utf8)).link)
    }
}
