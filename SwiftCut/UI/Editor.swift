import AVFoundation
import Combine
import SwiftUI

enum Pick: Equatable { case none, clip(UUID), overlay(UUID), text(UUID), audio(UUID), joint(UUID) }

/// Kept apart from the editor so that a moving playhead redraws only what follows it.
final class Clock: ObservableObject { @Published var t = 0.0 }

@MainActor final class Editor: ObservableObject {
    @Published private(set) var project: Project
    @Published var pick = Pick.none
    @Published private(set) var playing = false
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    @Published var problem: String?
    let clock = Clock()
    let player = AVPlayer()

    private var undos: [Project] = [], redos: [Project] = []
    private var before: Project?               // the project as it was when a drag began
    private var built: Built?, builtKey = "", job: Task<Void, Never>?
    private var watcher: Any?, ended: AnyCancellable?
    private var seeking = false, wanted: Double?
    private var saver: Task<Void, Never>?

    init(_ p: Project) {
        project = p
        player.actionAtItemEnd = .pause
        watcher = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { guard let self, self.playing, !self.seeking else { return }; self.clock.t = min(t.seconds, self.project.duration) }
        }
        ended = NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification).receive(on: DispatchQueue.main).sink { [weak self] n in
            MainActor.assumeIsolated { guard let self, (n.object as? AVPlayerItem) === self.player.currentItem else { return }; self.playing = false; self.clock.t = self.project.duration }
        }
        refresh()
    }
    func close() {
        pause(); job?.cancel(); saver?.cancel()
        if let w = watcher { player.removeTimeObserver(w); watcher = nil }
        player.replaceCurrentItem(with: nil)
        Store.save(project)
    }

    // MARK: changing the project
    func edit(_ f: (inout Project) -> Void) { begin(); live(f); settle() }
    func begin() { if before == nil { before = project } }
    func live(_ f: (inout Project) -> Void) { begin(); var p = project; f(&p); guard p != project else { return }; project = p; refresh() }
    func settle() {
        guard let b = before else { return }
        before = nil
        guard b != project else { return }
        undos.append(b); if undos.count > 80 { undos.removeFirst() }
        redos = []; changed()
    }
    func undo() { guard let p = undos.popLast() else { return }; redos.append(project); project = p; changed(); refresh() }
    func redo() { guard let p = redos.popLast() else { return }; undos.append(project); project = p; changed(); refresh() }
    private func changed() {
        canUndo = !undos.isEmpty; canRedo = !redos.isEmpty
        if !exists(pick) { pick = .none }
        if clock.t > project.duration { seek(project.duration) }
        project.modified = Date()
        let p = project
        saver?.cancel(); saver = Task.detached(priority: .utility) { try? await Task.sleep(nanoseconds: 400_000_000); if !Task.isCancelled { Store.save(p) } }
    }
    private func exists(_ s: Pick) -> Bool {
        switch s {
        case .none: return true
        case .clip(let i), .joint(let i): return project.clips.contains { $0.id == i }
        case .overlay(let i): return project.overlays.contains { $0.id == i }
        case .text(let i): return project.texts.contains { $0.id == i }
        case .audio(let i): return project.audios.contains { $0.id == i }
        }
    }

    // MARK: preview
    /// What the media tracks depend on. When only looks change, the picture alone is redrawn, which is instant.
    private func key(_ p: Project) -> String {
        func k(_ c: Clip) -> String { "\(c.id)\(c.start)|\(c.sourceStart)|\(c.sourceDuration)|\(c.speed)|\(c.curve)|\(c.volume)|\(c.transition)" }
        let a = p.audios.map { "\($0.id)\($0.start)|\($0.sourceStart)|\($0.duration)|\($0.volume)|\($0.fadeIn)|\($0.fadeOut)" }
        return (p.clips.map(k) + ["#"] + p.overlays.map(k) + a + ["\(p.duration)"]).joined(separator: ";")
    }
    private func refresh() {
        let p = project, k = key(p)
        if let b = built, k == builtKey, let item = player.currentItem { item.videoComposition = b.video(p, width: 540, fps: 30); return }
        job?.cancel()
        job = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 60_000_000)
            guard !Task.isCancelled else { return }
            do {
                let b = try await Builder.build(p)
                guard let self, !Task.isCancelled else { return }
                self.built = b; self.builtKey = k
                let item = AVPlayerItem(asset: b.composition)
                item.videoComposition = b.video(self.project, width: 540, fps: 30)
                item.audioMix = b.mix; item.audioTimePitchAlgorithm = .timeDomain
                self.player.replaceCurrentItem(with: item)
                self.seeking = false; self.seek(self.clock.t)
                if self.playing { self.player.play() }
            } catch is CancellationError {} catch { self?.problem = error.localizedDescription }
        }
    }
    func seek(_ t: Double) {
        let t = min(max(0, t), project.duration)
        clock.t = t; wanted = t
        guard !seeking, player.currentItem != nil else { return }
        seeking = true; step()
    }
    private func step() {
        guard let t = wanted else { seeking = false; return }
        wanted = nil
        let safe = max(0, min(t, project.duration - 1.0 / 30))
        player.seek(to: Builder.time(safe), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in Task { @MainActor in self?.step() } }
    }
    func toggle() { playing ? pause() : play() }
    func play() {
        guard !project.isEmpty else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback); try? AVAudioSession.sharedInstance().setActive(true)
        if clock.t >= project.duration - 0.05 { seek(0) }
        playing = true; player.play()
    }
    func roll() { playing = true; player.play() }
    func pause() { playing = false; player.pause() }

    // MARK: what is chosen
    /// Main clips and overlays share their tools.
    var clip: Clip? {
        switch pick {
        case .clip(let i): return project.clips.first { $0.id == i }
        case .overlay(let i): return project.overlays.first { $0.id == i }
        default: return nil
        }
    }
    var text: TextItem? { if case .text(let i) = pick { return project.texts.first { $0.id == i } }; return nil }
    var audio: AudioItem? { if case .audio(let i) = pick { return project.audios.first { $0.id == i } }; return nil }
    static func change(_ id: UUID, in p: inout Project, _ f: (inout Clip) -> Void) {
        if let i = p.clips.firstIndex(where: { $0.id == id }) { f(&p.clips[i]) } else if let i = p.overlays.firstIndex(where: { $0.id == id }) { f(&p.overlays[i]) }
    }
    func liveClip(_ f: @escaping (inout Clip) -> Void) { if let c = clip { live { Editor.change(c.id, in: &$0, f) } } }
    func liveText(_ f: (inout TextItem) -> Void) { if let t = text { live { p in if let i = p.texts.firstIndex(where: { $0.id == t.id }) { f(&p.texts[i]) } } } }
    func liveAudio(_ f: (inout AudioItem) -> Void) { if let a = audio { live { p in if let i = p.audios.firstIndex(where: { $0.id == a.id }) { f(&p.audios[i]) } } } }
    func start(of id: UUID) -> Double { project.layout.first { $0.clip.id == id }?.start ?? project.overlays.first { $0.id == id }?.start ?? project.texts.first { $0.id == id }?.start ?? 0 }

    // MARK: pose and keyframes
    var pose: Pose? {
        if let c = clip { return c.pose(at: clock.t - start(of: c.id)) }
        if let t = text { return t.pose(at: clock.t - t.start) }
        return nil
    }
    func setPose(_ q: Pose) {
        let t = clock.t
        if let c = clip { let s = start(of: c.id); liveClip { if $0.keys.isEmpty { $0.pose = q } else { Keys.set(&$0.keys, at: min(max(0, t - s), $0.duration), pose: q) } } }
        else { liveText { if $0.keys.isEmpty { $0.pose = q } else { Keys.set(&$0.keys, at: min(max(0, t - $0.start), $0.duration), pose: q) } } }
    }
    var keyHere: Bool {
        if let c = clip { let l = clock.t - start(of: c.id); return c.keys.contains { abs($0.t - l) < 0.05 } }
        if let x = text { let l = clock.t - x.start; return x.keys.contains { abs($0.t - l) < 0.05 } }
        return false
    }
    func toggleKey() {
        guard let q = pose else { return }
        let t = clock.t, there = keyHere
        func flip(_ k: inout [Key], _ rest: inout Pose, _ l: Double, _ len: Double) {
            let l = min(max(0, l), len)
            if there { k.removeAll { abs($0.t - l) < 0.05 }; if k.isEmpty { rest = q } } else { Keys.set(&k, at: l, pose: q) }
        }
        if let c = clip { let s = start(of: c.id); edit { Editor.change(c.id, in: &$0) { let d = $0.duration; flip(&$0.keys, &$0.pose, t - s, d) } } }
        else if let x = text { edit { p in if let i = p.texts.firstIndex(where: { $0.id == x.id }) { var y = p.texts[i]; flip(&y.keys, &y.pose, t - x.start, y.duration); p.texts[i] = y } } }
    }

    // MARK: adding
    private func fresh(_ m: Media) -> Clip { Clip(media: m, sourceDuration: m.kind == .photo ? 3 : max(0.1, m.duration)) }
    func add(_ media: [Media]) {
        guard !media.isEmpty else { return }
        let new = media.map(fresh)
        edit { p in
            if p.clips.isEmpty, let m = media.first {
                let r = m.width / max(1, m.height)
                p.aspect = r < 0.7 ? .tall : r < 0.92 ? .feed : r < 1.3 ? .square : p.aspect
            }
            // After the clip under the playhead, or before it when the playhead is in its first half.
            let at = p.layout.firstIndex { clock.t >= $0.start && clock.t < $0.end }.map { clock.t - p.layout[$0].start < p.layout[$0].clip.duration / 2 && clock.t > 0.01 ? $0 : $0 + 1 } ?? p.clips.count
            p.clips.insert(contentsOf: new, at: at)
        }
        pick = .clip(new[0].id); seek(start(of: new[0].id))
    }
    func addOverlay(_ m: Media) {
        var c = fresh(m); c.start = clock.t; c.pose.scale = 0.5; c.sourceDuration = min(c.sourceDuration, max(1, project.mainEnd - clock.t)); if project.mainEnd <= clock.t { c.sourceDuration = fresh(m).sourceDuration }
        edit { $0.overlays.append(c) }; pick = .overlay(c.id)
    }
    func addText(_ s: String, style: TextStyle = TextStyle()) {
        let t = TextItem(text: s, start: clock.t, duration: 3, style: style)
        edit { $0.texts.append(t) }; pick = .text(t.id)
    }
    func addAudio(_ a: AudioItem) {
        var a = a; a.start = clock.t
        if project.mainEnd > clock.t { a.duration = min(a.total, project.mainEnd - clock.t) }
        edit { $0.audios.append(a) }; pick = .audio(a.id)
    }
    func setCaptions(_ items: [TextItem]) { edit { p in p.texts.removeAll(where: \.isCaption); p.texts += items } }

    // MARK: cutting and moving
    func split() {
        let t = clock.t
        switch pick {
        case .overlay(let id): edit { p in if let i = p.overlays.firstIndex(where: { $0.id == id }), let (a, b) = p.overlays[i].split(at: t - p.overlays[i].start) { p.overlays.replaceSubrange(i...i, with: [a, b]) } }
        case .text(let id): edit { p in
            guard let i = p.texts.firstIndex(where: { $0.id == id }) else { return }
            let x = p.texts[i], l = t - x.start
            guard l > 0.1, l < x.duration - 0.1 else { return }
            var a = x, b = x; b.id = UUID(); a.duration = l; b.start = t; b.duration = x.duration - l
            if x.words.count > 1 {
                let n = min(max(1, x.words.filter { $0.t < l }.count), x.words.count - 1)
                a.words = Array(x.words[..<n]); b.words = x.words[n...].map { Word(text: $0.text, t: max(0, $0.t - l), d: $0.d) }
                a.text = a.words.map(\.text).joined(separator: " "); b.text = b.words.map(\.text).joined(separator: " ")
            }
            a.keys = []; b.keys = []; a.pose = x.pose(at: 0); b.pose = x.pose(at: l)
            p.texts.replaceSubrange(i...i, with: [a, b]) }
        case .audio(let id): edit { p in
            guard let i = p.audios.firstIndex(where: { $0.id == id }) else { return }
            let x = p.audios[i], l = t - x.start
            guard l > 0.1, l < x.duration - 0.1 else { return }
            var a = x, b = x; b.id = UUID(); a.duration = l; a.fadeOut = 0; b.start = t; b.sourceStart += l; b.duration = x.duration - l; b.fadeIn = 0
            p.audios.replaceSubrange(i...i, with: [a, b]) }
        default:
            guard let n = project.layout.firstIndex(where: { t > $0.start && t < $0.end }) else { return }
            var second: UUID?
            edit { p in if let (a, b) = p.clips[n].split(at: t - p.layout[n].start) { p.clips.replaceSubrange(n...n, with: [a, b]); second = b.id } }
            if let second { pick = .clip(second) }
        }
    }
    func remove() {
        let s = pick; pick = .none
        edit { p in
            switch s {
            case .clip(let i): p.clips.removeAll { $0.id == i }
            case .overlay(let i): p.overlays.removeAll { $0.id == i }
            case .text(let i): p.texts.removeAll { $0.id == i }
            case .audio(let i): p.audios.removeAll { $0.id == i }
            case .joint(let i): Editor.change(i, in: &p) { $0.transition = Transition() }
            case .none: break
            }
        }
    }
    func duplicate() {
        let id = UUID(), s = pick
        edit { p in
            switch s {
            case .clip(let i): if let n = p.clips.firstIndex(where: { $0.id == i }) { var c = p.clips[n]; c.id = id; p.clips.insert(c, at: n + 1) }
            case .overlay(let i): if var c = p.overlays.first(where: { $0.id == i }) { c.id = id; c.start += c.duration; p.overlays.append(c) }
            case .text(let i): if var c = p.texts.first(where: { $0.id == i }) { c.id = id; c.start += c.duration; p.texts.append(c) }
            case .audio(let i): if var c = p.audios.first(where: { $0.id == i }) { c.id = id; c.start += c.duration; p.audios.append(c) }
            default: break
            }
        }
        switch s { case .clip: pick = .clip(id); case .overlay: pick = .overlay(id); case .text: pick = .text(id); case .audio: pick = .audio(id); default: break }
    }
    func moveClip(_ by: Int) {
        guard case .clip(let id) = pick, let i = project.clips.firstIndex(where: { $0.id == id }), project.clips.indices.contains(i + by) else { return }
        edit { $0.clips.swapAt(i, i + by) }
        seek(start(of: id))
    }
    /// Between the main track and the layers above it.
    func changeTrack() {
        switch pick {
        case .clip(let id): let s = start(of: id); edit { p in if let i = p.clips.firstIndex(where: { $0.id == id }) { var c = p.clips.remove(at: i); c.start = s; c.transition = Transition(); p.overlays.append(c) } }; pick = .overlay(id)
        case .overlay(let id): edit { p in
            guard let i = p.overlays.firstIndex(where: { $0.id == id }) else { return }
            let c = p.overlays.remove(at: i), at = p.layout.firstIndex { c.start < $0.start + $0.clip.duration / 2 } ?? p.clips.count
            p.clips.insert(c, at: at) }; pick = .clip(id)
        default: break
        }
    }

    // MARK: trimming, from the state at the start of the drag
    func trim(_ s: Pick, from o: Project, head: Bool, by d: Double) {
        live { p in
            switch s {
            case .clip(let id), .overlay(let id):
                guard let c = (o.clips + o.overlays).first(where: { $0.id == id }) else { return }
                Editor.change(id, in: &p) { $0 = Editor.trimmed(c, head: head, by: d) }
            case .text(let id):
                guard let x = o.texts.first(where: { $0.id == id }), let i = p.texts.firstIndex(where: { $0.id == id }) else { return }
                if head { let m = min(max(d, -x.start), x.duration - 0.2); p.texts[i].start = x.start + m; p.texts[i].duration = x.duration - m } else { p.texts[i].duration = max(0.2, x.duration + d) }
                if !x.words.isEmpty { let k = p.texts[i].duration / x.duration; p.texts[i].words = x.words.map { Word(text: $0.text, t: $0.t * k, d: $0.d * k) } }
            case .audio(let id):
                guard let x = o.audios.first(where: { $0.id == id }), let i = p.audios.firstIndex(where: { $0.id == id }) else { return }
                if head { let m = min(max(d, -min(x.start, x.sourceStart)), x.duration - 0.2); p.audios[i].start = x.start + m; p.audios[i].sourceStart = x.sourceStart + m; p.audios[i].duration = x.duration - m }
                else { p.audios[i].duration = min(max(0.2, x.duration + d), x.total - x.sourceStart) }
            default: break
            }
        }
    }
    nonisolated static func trimmed(_ c: Clip, head: Bool, by d: Double) -> Clip {
        var o = c
        if c.media.kind == .photo {
            let m = head ? min(max(d, -c.start), c.duration - 0.1) : max(d, 0.1 - c.duration)
            o.sourceDuration = c.sourceDuration + (head ? -m : m); if head { o.start = c.start + m }
            return o
        }
        let rate = c.sourceDuration / c.duration, least = 0.1 * rate
        if head {
            var m = min(max(d * rate, -c.sourceStart), c.sourceDuration - least)
            if c.start > 0 { m = max(m, -c.start * rate) }
            o.sourceStart += m; o.sourceDuration -= m; if c.start > 0 { o.start = max(0, c.start + m / rate) }
        } else { o.sourceDuration = min(max(least, c.sourceDuration + d * rate), max(least, c.media.duration - c.sourceStart)) }
        return o
    }
    func move(_ s: Pick, from o: Project, by d: Double, snap: Double) -> Bool {
        var from = 0.0, len = 0.0, me = UUID()
        switch s {
        case .overlay(let id): guard let c = o.overlays.first(where: { $0.id == id }) else { return false }; from = c.start; len = c.duration; me = id
        case .text(let id): guard let c = o.texts.first(where: { $0.id == id }) else { return false }; from = c.start; len = c.duration; me = id
        case .audio(let id): guard let c = o.audios.first(where: { $0.id == id }) else { return false }; from = c.start; len = c.duration; me = id
        default: return false
        }
        var at = max(0, from + d), hit = false
        if let n = Editor.snapped([at, at + len], to: magnets(o, except: me), within: snap) { at = max(0, at + n); hit = true }
        live { p in
            if let i = p.overlays.firstIndex(where: { $0.id == me }) { p.overlays[i].start = at }
            if let i = p.texts.firstIndex(where: { $0.id == me }) { p.texts[i].start = at }
            if let i = p.audios.firstIndex(where: { $0.id == me }) { p.audios[i].start = at }
        }
        return hit
    }
    /// The smallest move that brings one of the edges onto a magnet.
    nonisolated static func snapped(_ edges: [Double], to magnets: [Double], within: Double) -> Double? {
        var best: Double?
        for e in edges { for m in magnets where abs(m - e) <= within && abs(m - e) < abs(best ?? .infinity) { best = m - e } }
        return best
    }
    private func magnets(_ p: Project, except: UUID) -> [Double] {
        var m: [Double] = [0, clock.t]
        for c in p.layout { m += [c.start, c.end] }
        for x in p.texts where x.id != except && !x.isCaption { m += [x.start, x.end] }
        for x in p.overlays where x.id != except { m += [x.start, x.start + x.duration] }
        for a in p.audios where a.id != except { m += a.beats.filter { $0 >= a.sourceStart && $0 <= a.sourceStart + a.duration }.map { $0 - a.sourceStart + a.start } }
        return m
    }

    // MARK: beats
    func findBeats() async {
        guard let a = audio else { return }
        do {
            let b = Listen.beats(try await Listen.samples(Store.url(project.id, a.file)))
            edit { p in if let i = p.audios.firstIndex(where: { $0.id == a.id }) { p.audios[i].beats = b } }
        } catch { problem = error.localizedDescription }
    }
    /// Shortens or lengthens each main clip so that it ends on a beat.
    func cutToBeats() {
        guard let a = audio, !a.beats.isEmpty else { return }
        let beats = a.beats.map { $0 - a.sourceStart + a.start }.filter { $0 > 0 }
        edit { p in
            for i in p.clips.indices {
                p.clips[i].transition = Transition()
                let s = p.layout[i].start, len = p.clips[i].duration
                guard let b = beats.filter({ $0 > s + 0.3 }).min(by: { abs($0 - s - len) < abs($1 - s - len) }) else { continue }
                p.clips[i] = Editor.trimmed(p.clips[i], head: false, by: b - s - len)
            }
        }
    }
    func detachSound() async {
        guard let c = clip, c.media.kind == .video, c.media.hasAudio else { return }
        do {
            var a = try await Store.importAudio(Store.url(project.id, c.media.file), name: L("වීඩියෝ සද්දය", "Video sound"), into: project.id)
            a.start = start(of: c.id); a.sourceStart = c.sourceStart; a.duration = min(c.sourceDuration, a.total - c.sourceStart)
            edit { p in p.audios.append(a); Editor.change(c.id, in: &p) { $0.volume = 0 } }
            pick = .audio(a.id)
        } catch { problem = error.localizedDescription }
    }
}

/// Records over the video while it plays.
@MainActor final class Recorder: ObservableObject {
    @Published private(set) var on = false
    private var rec: AVAudioRecorder?, from = 0.0
    func start(_ e: Editor) async {
        guard await AVAudioApplication.requestRecordPermission() else { e.problem = L("Microphone අවසරය නැහැ. iPhone Settings → SwiftCut වලින් දෙන්න.", "SwiftCut can't use the microphone. Allow it in iPhone Settings → SwiftCut."); return }
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playAndRecord, options: [.defaultToSpeaker, .allowBluetoothA2DP]); try s.setActive(true)
            let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
            let r = try AVAudioRecorder(url: u, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128000])
            guard r.record() else { throw CocoaError(.fileWriteUnknown) }
            rec = r; from = e.clock.t; on = true
            // The video plays silently, or its sound would be recorded too.
            e.player.isMuted = true
            if !e.project.isEmpty { e.roll() }
        } catch { e.problem = error.localizedDescription }
    }
    func stop(_ e: Editor) async {
        guard let r = rec else { return }
        r.stop(); rec = nil; on = false; e.pause(); e.player.isMuted = false
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        do {
            var a = try await Store.importAudio(r.url, name: Voice.name, into: e.project.id); a.start = from
            try? FileManager.default.removeItem(at: r.url)
            e.edit { $0.audios.append(a) }; e.pick = .audio(a.id); e.seek(from)
        } catch { e.problem = error.localizedDescription }
    }
}
