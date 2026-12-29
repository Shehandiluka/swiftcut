import AVFoundation
import Combine
import SwiftUI

enum Pick: Equatable { case none, clip(UUID), overlay(UUID), text(UUID), audio(UUID), joint(UUID), effect(UUID) }

/// Kept apart from the editor so that a moving playhead redraws only what follows it.
final class Clock: ObservableObject { @Published var t = 0.0 }

@MainActor final class Editor: ObservableObject {
    @Published private(set) var project: Project
    @Published var pick = Pick.none
    @Published private(set) var playing = false
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    @Published var problem: String?
    @Published var busy: String?
    @Published var busyValue: Double?
    @Published var note: String?
    @Published var arranging = false
    @Published var typing = false
    let clock = Clock()
    let player = AVPlayer()

    private var undos: [Project] = [], redos: [Project] = []
    private var before: Project?               // the project as it was when a drag began
    private var built: Built?, builtKey = "", job: Task<Void, Never>?
    private var watcher: Any?, ended: AnyCancellable?, loading: AnyCancellable?
    private var seeking = false, wanted: Double?
    private var saver: Task<Void, Never>?
    enum Saving: Equatable { case saved, saving, failed(String) }
    @Published private(set) var saving = Saving.saved
    private var watching: [AnyCancellable] = []
    /// Previews are drawn at this width. "Sharp" costs more battery; the phone goes back to the lighter one by itself when it is hot.
    private var previewWidth: CGFloat { let hot = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue; return !hot && UserDefaults.standard.bool(forKey: "sharpPreview") ? 1080 : 540 }
    private var previewRate: Int32 { let hot = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.fair.rawValue; return !hot && UserDefaults.standard.bool(forKey: "smoothPreview") ? 60 : 30 }

    /// An editor that isn't on the screen loads nothing: a phone can only decode a few videos at once.
    private var asleep = false
    func sleep() { guard !asleep else { return }; asleep = true; pause(); job?.cancel(); loading = nil; built = nil; builtKey = ""; player.replaceCurrentItem(with: nil) }
    func wake() { guard asleep else { return }; asleep = false; refresh() }

    init(_ p: Project, asleep: Bool = false) {
        project = p; self.asleep = asleep
        listen()
        refresh()
    }
    private func listen() {
        player.actionAtItemEnd = .pause
        watcher = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { guard let self, self.playing, !self.seeking else { return }; self.clock.t = min(t.seconds, self.project.duration) }
        }
        ended = NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification).receive(on: DispatchQueue.main).sink { [weak self] n in
            MainActor.assumeIsolated { guard let self, (n.object as? AVPlayerItem) === self.player.currentItem else { return }; self.playing = false; self.clock.t = self.project.duration }
        }
        let c = NotificationCenter.default
        c.publisher(for: UIApplication.willResignActiveNotification).receive(on: DispatchQueue.main).sink { [weak self] _ in MainActor.assumeIsolated { self?.saveNow() } }.store(in: &watching)
        c.publisher(for: AVAudioSession.interruptionNotification).receive(on: DispatchQueue.main).sink { [weak self] n in
            MainActor.assumeIsolated { if (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue { self?.pause() } }
        }.store(in: &watching)
    }
    private var closed = false
    /// iOS can report a screen as gone and bring it back, for instance when it opens while another one is still leaving.
    func reopen() { guard closed else { return }; closed = false; builtKey = ""; listen(); refresh() }
    func close() {
        guard !closed else { return }; closed = true; pause(); job?.cancel(); saver?.cancel()
        if let w = watcher { player.removeTimeObserver(w); watcher = nil }
        loading = nil; player.replaceCurrentItem(with: nil)
        watching = []
        if project.isEmpty && undos.isEmpty { Store.delete(project.id) } else { saveNow() }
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
        saver?.cancel(); saving = .saving
        saver = Task { [weak self] in try? await Task.sleep(nanoseconds: 400_000_000); if !Task.isCancelled { await self?.save(tries: 3) } }
    }
    /// Writes away from the main thread. When it doesn't work it is tried again after a moment, and then the person is told; the edit itself stays open and safe in memory.
    private func save(tries: Int) async {
        let p = project
        for n in 1...tries {
            let trouble: String? = await Task.detached(priority: .utility) { do { try Store.save(p); return nil } catch { return error.localizedDescription } }.value
            guard let trouble else { if p == project { saving = .saved }; return }
            if n == tries { saving = .failed(trouble); problem = trouble; return }
            try? await Task.sleep(nanoseconds: UInt64(n) * 700_000_000); if Task.isCancelled { return }
        }
    }
    func retrySave() { saver?.cancel(); saving = .saving; saver = Task { await save(tries: 2) } }
    /// Used when the app or the editor is about to go away: there is no later.
    func saveNow() {
        guard saving != .saved || !undos.isEmpty else { return }
        saver?.cancel(); do { try Store.save(project); saving = .saved } catch { saving = .failed(error.localizedDescription); SaveTrouble.shared.report(project, error) }
    }
    func redraw() { builtKey = ""; refresh() }
    private func exists(_ s: Pick) -> Bool {
        switch s {
        case .none: return true
        case .clip(let i), .joint(let i): return project.clips.contains { $0.id == i }
        case .overlay(let i): return project.overlays.contains { $0.id == i }
        case .text(let i): return project.texts.contains { $0.id == i }
        case .audio(let i): return project.audios.contains { $0.id == i }
        case .effect(let i): return project.effects.contains { $0.id == i }
        }
    }

    // MARK: preview
    /// What the media tracks depend on. When only looks change, the picture alone is redrawn, which is instant.
    private func key(_ p: Project) -> String {
        func k(_ c: Clip) -> String { "\(c.id)\(c.start)|\(c.sourceStart)|\(c.sourceDuration)|\(c.speed)|\(c.curve)|\(c.volume)|\(c.volumeKeys?.description ?? "")|\(c.transition)|\(c.sound?.file ?? "")" }
        let a = p.audios.map { "\($0.id)\($0.start)|\($0.sourceStart)|\($0.duration)|\($0.volume)|\($0.fadeIn)|\($0.fadeOut)|\($0.volumeKeys?.description ?? "")|\($0.sound?.file ?? "")" }
        return (p.clips.map(k) + ["#"] + p.overlays.map(k) + a + ["\(p.duration)|\(p.duck ?? -1)|\(p.hiddenTracks?.map(\.rawValue).joined() ?? "")"]).joined(separator: ";")
    }
    private func refresh() {
        guard !asleep else { return }
        let p = project, k = key(p)
        if let b = built, k == builtKey, let item = player.currentItem { item.videoComposition = b.video(p, width: previewWidth, fps: previewRate); return }
        job?.cancel()
        job = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 60_000_000)
            guard !Task.isCancelled else { return }
            do {
                let b = try await Builder.build(p)
                guard let self, !Task.isCancelled else { return }
                self.built = b; self.builtKey = k
                let item = AVPlayerItem(asset: b.composition)
                item.videoComposition = b.video(self.project, width: self.previewWidth, fps: self.previewRate)
                item.audioMix = b.mix; item.audioTimePitchAlgorithm = .timeDomain
                self.player.replaceCurrentItem(with: item)
                self.loading = item.publisher(for: \.status).filter { $0 == .readyToPlay }.first().receive(on: DispatchQueue.main).sink { [weak self] _ in MainActor.assumeIsolated { self?.repaint(); Task { [weak self] in for wait in [300_000_000, 1_200_000_000] as [UInt64] { try? await Task.sleep(nanoseconds: wait); self?.repaint() } } } }
                self.seeking = false; self.seek(self.clock.t)
                if self.playing { self.player.play() }
            } catch is CancellationError {} catch { self?.problem = error.localizedDescription }
        }
    }
    /// Draws the still picture once more. A video that is loaded but was never played can otherwise stay black.
    func repaint() {
        guard !playing, let b = built, let item = player.currentItem else { return }
        item.videoComposition = b.video(project, width: previewWidth, fps: previewRate); seek(clock.t)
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
    var effect: FxItem? { if case .effect(let i) = pick { return project.effects.first { $0.id == i } }; return nil }
    func liveEffect(_ f: (inout FxItem) -> Void) { if let x = effect { live { p in if let i = p.effects.firstIndex(where: { $0.id == x.id }) { f(&p.effects[i]) } } } }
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
    func addEffect(_ f: Fx) {
        if case .effect = pick { liveEffect { $0.fx = f }; settle(); return }
        let x = FxItem(fx: f, start: clock.t, duration: max(0.5, min(3, project.duration - clock.t)))
        edit { $0.effects.append(x) }; pick = .effect(x.id)
    }
    func addAudio(_ a: AudioItem) {
        var a = a; a.start = clock.t
        if project.mainEnd > clock.t { a.duration = min(a.total, project.mainEnd - clock.t) }
        if a.duration < 0.05 { a.duration = a.total }
        edit { $0.audios.append(a) }; pick = .audio(a.id)
    }
    func use(_ p: Project) { pick = .none; edit { $0 = p } }
    func setCaptions(_ items: [TextItem]) { edit { p in p.texts.removeAll(where: \.isCaption); p.texts += items } }

    // MARK: cutting and moving
    func split() {
        if pickLocked { note = Editor.lockedNote; return }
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
        case .effect(let id): edit { p in
            guard let i = p.effects.firstIndex(where: { $0.id == id }) else { return }
            let x = p.effects[i], l = t - x.start
            guard l > 0.1, l < x.duration - 0.1 else { return }
            var a = x, b = x; b.id = UUID(); a.duration = l; b.start = t; b.duration = x.duration - l
            p.effects.replaceSubrange(i...i, with: [a, b]) }
        case .audio(let id): edit { p in
            guard let i = p.audios.firstIndex(where: { $0.id == id }) else { return }
            let x = p.audios[i], l = t - x.start
            guard l > 0.1, l < x.duration - 0.1 else { return }
            var a = x, b = x; b.id = UUID(); a.duration = l; a.fadeOut = 0; b.start = t; b.sourceStart += l; b.duration = x.duration - l; b.fadeIn = 0
            a.volumeKeys = Level.cut(x.volumeKeys, rest: x.volume, from: 0, to: l); b.volumeKeys = Level.cut(x.volumeKeys, rest: x.volume, from: l, to: x.duration)
            p.audios.replaceSubrange(i...i, with: [a, b]) }
        default:
            guard let n = project.layout.firstIndex(where: { t > $0.start && t < $0.end }) else { return }
            var second: UUID?
            edit { p in if let (a, b) = p.clips[n].split(at: t - p.layout[n].start) { p.clips.replaceSubrange(n...n, with: [a, b]); second = b.id } }
            if let second { pick = .clip(second) }
        }
    }
    static var lockedNote: String { L("මේ track එක lock කරලා.", "This track is locked.") }
    func remove() {
        if pickLocked { note = Editor.lockedNote; return }
        let s = pick; pick = .none
        edit { p in
            switch s {
            case .clip(let i): p.clips.removeAll { $0.id == i }
            case .overlay(let i): p.overlays.removeAll { $0.id == i }
            case .text(let i): p.texts.removeAll { $0.id == i }
            case .audio(let i): p.audios.removeAll { $0.id == i }
            case .effect(let i): p.effects.removeAll { $0.id == i }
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
            case .effect(let i): if var c = p.effects.first(where: { $0.id == i }) { c.id = id; c.start += c.duration; p.effects.append(c) }
            default: break
            }
        }
        switch s { case .clip: pick = .clip(id); case .overlay: pick = .overlay(id); case .text: pick = .text(id); case .audio: pick = .audio(id); case .effect: pick = .effect(id); default: break }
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

    // MARK: whole-clip tools
    var muted: Bool { !project.clips.isEmpty && project.clips.allSatisfy { $0.volume == 0 || !$0.media.hasAudio } }
    func muteAll() { let on = muted; edit { p in for i in p.clips.indices { p.clips[i].volume = on ? 1 : 0 } } }
    /// Holds the frame under the playhead for three seconds.
    func freeze() async {
        guard let c = clip, c.media.kind == .video else { return }
        let s = start(of: c.id), l = min(max(0, clock.t - s), c.duration - 0.02)
        do {
            let g = AVAssetImageGenerator(asset: AVURLAsset(url: Store.url(project.id, c.media.file)))
            g.appliesPreferredTrackTransform = true; g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = CMTime(seconds: 0.05, preferredTimescale: 600)
            let img = try await g.image(at: Builder.time(c.sourceStart + c.sourceOffset(at: l))).image
            let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
            try UIImage(cgImage: img).jpegData(compressionQuality: 0.95)?.write(to: u); defer { try? FileManager.default.removeItem(at: u) }
            var f = c; f.id = UUID(); f.media = try Store.importImage(u, into: project.id); f.sourceStart = 0; f.sourceDuration = 3; f.speed = 1; f.curve = []; f.pose = c.pose(at: l); f.keys = []; f.stab = nil; f.sound = nil
            edit { p in
                func put(_ list: inout [Clip], over: Bool) {
                    guard let i = list.firstIndex(where: { $0.id == c.id }) else { return }
                    f.start = c.start + l
                    if let (a, b) = c.split(at: l) { var b = b; if over { b.start += 3 }; f.transition = Transition(); list.replaceSubrange(i...i, with: [a, f, b]) }
                    else if l < 0.1 { f.transition = Transition(); if over { list[i].start += 3 }; list.insert(f, at: i) }
                    else { f.transition = c.transition; list[i].transition = Transition(); list.insert(f, at: i + 1) }
                }
                put(&p.clips, over: false); put(&p.overlays, over: true)
            }
            if case .overlay = pick { pick = .overlay(f.id) } else { pick = .clip(f.id) }
        } catch { problem = error.localizedDescription }
    }
    func reverse() async {
        guard let c = clip, c.media.kind == .video else { return }
        busy = L("Reverse කරනවා…", "Reversing…"); busyValue = 0
        defer { busy = nil; busyValue = nil }
        do {
            let name = UUID().uuidString + ".mov", from = Store.url(project.id, c.media.file), to = Store.url(project.id, name)
            try await Task.detached(priority: .userInitiated) { try await Reverser.run(from, to, start: c.sourceStart, length: c.sourceDuration) { v in Task { @MainActor [weak self] in if self?.busy != nil { self?.busyValue = v } } } }.value
            var m = c.media; m.file = name; m.duration = c.sourceDuration; m.hasAudio = false
            edit { Editor.change(c.id, in: &$0) { $0.media = m; $0.sourceStart = 0; $0.curve = $0.curve.reversed(); $0.stab = nil; $0.sound = nil } }
        } catch { problem = error.localizedDescription }
    }
    func replace(with m: Media) {
        guard let c = clip else { return }
        edit { Editor.change(c.id, in: &$0) { x in
            let want = x.duration
            x.media = m; x.stab = nil; x.sound = nil; x.sourceStart = 0; x.curve = m.kind == .photo ? [] : x.curve
            if m.kind == .photo { x.speed = 1; x.sourceDuration = want } else { let per = x.duration / x.sourceDuration; x.sourceDuration = min(m.duration, want / per) }
        } }
    }
    private var work: Task<Void, Never>?
    func cancelWork() { work?.cancel() }
    /// Runs something slow behind the progress card; a second one can't start until it is over.
    func slowly(_ title: String, _ f: @escaping (@escaping (Double) -> Void) async throws -> Void) {
        guard busy == nil else { return }
        pause(); busy = title; busyValue = 0
        work = Task {
            do { try await f { v in Task { @MainActor [weak self] in if self?.busy != nil { self?.busyValue = v } } } } catch is CancellationError {} catch { problem = error.localizedDescription }
            busy = nil; busyValue = nil; work = nil
        }
    }
    func stabilize(_ strength: Double?) {
        guard let c = clip, c.media.kind == .video else { return }
        guard let strength else { edit { Editor.change(c.id, in: &$0) { $0.stab = nil } }; return }
        if c.stab != nil { edit { Editor.change(c.id, in: &$0) { $0.stab?.strength = strength } }; return }
        let id = project.id
        slowly(L("වීඩියෝ එක smooth කරනවා…", "Smoothing the video…")) { tell in
            // The whole file is measured, so the clip can still be trimmed longer afterwards.
            let p = try await Task.detached(priority: .userInitiated) { try await Stabilizer.measure(Store.url(id, c.media.file), from: 0, length: c.media.duration, progress: tell) }.value
            try Task.checkCancellation()
            guard p.t.count > 2 else { throw Store.ImportError.unreadable }
            let name = UUID().uuidString + ".path"; try JSONEncoder().encode(p).write(to: Store.url(id, name))
            self.edit { q in Editor.change(c.id, in: &q) { $0.stab = Stab(file: name, strength: strength) } }
        }
    }
    func reframe(all: Bool) {
        let list = all ? project.clips : clip.map { [$0] } ?? [], canvas = project.aspect.size, id = project.id
        guard !list.isEmpty else { return }
        slowly(L("මනුස්සයා හොයාගෙන මැදට ගන්නවා…", "Keeping the person in frame…")) { tell in
            var done: [UUID: [Key]] = [:]
            for (i, c) in list.enumerated() {
                done[c.id] = try await Task.detached(priority: .userInitiated) { try await Reframer.run(Store.url(id, c.media.file), clip: c, canvas: canvas) { v in tell((Double(i) + v) / Double(list.count)) } }.value
                try Task.checkCancellation()
            }
            self.edit { q in for (k, v) in done { Editor.change(k, in: &q) { $0.fill = true; $0.crop = nil; $0.pose = v.first?.pose ?? Pose(); $0.keys = v.count > 1 ? v : [] } } }
            self.note = L("Clips \(done.count)ක් reframe කළා", "Reframed \(done.count) clips")
        }
    }
    /// Pins the chosen text, sticker or overlay to what is inside `box` on the picture under the playhead.
    func track(_ box: CGRect, size: Bool) {
        guard let was = pose else { return }
        let s: Double, len: Double, id: UUID, p = project, at = clock.t
        if let t = text { s = t.start; len = t.duration; id = t.id } else if case .overlay(let o) = pick, let c = clip { s = c.start; len = c.duration; id = o } else { return }
        slowly(L("Track කරනවා…", "Tracking…")) { tell in
            let path = try await Task.detached(priority: .userInitiated) { try await Tracker.run(p, box: box, at: at, from: s, to: s + len, progress: tell) }.value
            try Task.checkCancellation()
            let keys = Tracker.keys(path, pose: was, anchor: box, start: s, length: len, size: size)
            guard keys.count > 1 else { self.note = L("Track කරන්න බැරි වුණා. පැහැදිලි, contrast තියෙන තැනක් තෝරන්න.", "Couldn't follow that. Choose something clear with contrast."); return }
            self.edit { q in
                if let i = q.texts.firstIndex(where: { $0.id == id }) { q.texts[i].keys = keys }
                if let i = q.overlays.firstIndex(where: { $0.id == id }) { q.overlays[i].keys = keys }
            }
            self.seek(s); self.play()
        }
    }
    func voice(noise: Double, fx: VoiceFx) {
        let id = project.id, c = clip, a = audio
        guard let src = a?.file ?? c?.media.file else { return }
        func put(_ w: SoundWork?) { edit { q in if let a { if let i = q.audios.firstIndex(where: { $0.id == a.id }) { q.audios[i].sound = w } } else if let c { Editor.change(c.id, in: &q) { $0.sound = w } } } }
        if noise == 0 && fx == .none { put(nil); return }
        slowly(L("සද්දය හදනවා…", "Processing the sound…")) { _ in
            self.busyValue = nil
            let name = UUID().uuidString + ".m4a"
            try await Task.detached(priority: .userInitiated) { try await AudioWork.run(Store.url(id, src), to: Store.url(id, name), noise: noise, fx: fx) }.value
            try Task.checkCancellation()
            put(SoundWork(file: name, noise: noise, fx: fx)); self.play()
        }
    }
    func toggleDuck() {
        let on = project.duck == nil; edit { $0.duck = on ? 0.75 : nil }
        note = on ? L("කතා කරද්දී music එක අඩු වෙනවා", "Music now drops while someone speaks") : L("Auto duck නැවැත්තුවා", "Auto duck is off")
    }
    func addSticker(_ text: String, _ style: TextStyle, scale: Double = 1) {
        var t = TextItem(text: text, start: clock.t, duration: 3, style: style); t.sticker = true; t.pose = Pose(x: 0, y: -0.12, scale: scale)
        edit { $0.texts.append(t) }; pick = .text(t.id); seek(t.start + 0.6)
    }
    /// Changes a caption's words, and tells which single word was changed.
    func rewrite(_ id: UUID, _ s: String) -> (String, String)? {
        guard let i = project.texts.firstIndex(where: { $0.id == id }), project.texts[i].text != s else { return nil }
        let c = Fixes.change(project.texts[i].text, s)
        edit { $0.texts[i].text = s; Captions.retime(&$0.texts[i]) }
        if let c { Fixes.learn(c.0, c.1) }
        return c
    }
    func count(_ w: String) -> Int { project.texts.filter(\.isCaption).reduce(0) { $0 + $1.text.split(whereSeparator: \.isWhitespace).filter { Fixes.bare(String($0)) == w }.count } }
    func replaceAll(_ a: String, _ b: String) {
        edit { p in for i in p.texts.indices where p.texts[i].isCaption {
            let n = p.texts[i].text.split(separator: " ", omittingEmptySubsequences: false).map { Fixes.replace(String($0), [a: b]) }.joined(separator: " ")
            if n != p.texts[i].text { p.texts[i].text = n; Captions.retime(&p.texts[i]) }
        } }
    }
    func joinCaption(_ id: UUID) {
        let l = project.texts.filter { $0.isCaption && $0.under != true }.sorted { $0.start < $1.start }
        guard let i = l.firstIndex(where: { $0.id == id }), i + 1 < l.count else { return }
        var a = l[i]; let b = l[i + 1], off = b.start - a.start
        a.text += " " + b.text; a.words += b.words.map { Word(text: $0.text, t: $0.t + off, d: $0.d) }; a.duration = b.end - a.start
        edit { p in p.texts.removeAll { $0.id == b.id }; if let k = p.texts.firstIndex(where: { $0.id == a.id }) { p.texts[k] = a } }
    }
    func shiftCaptions(_ d: Double) { edit { p in for i in p.texts.indices where p.texts[i].isCaption { p.texts[i].start = max(0, p.texts[i].start + d) } } }

    /// Cuts out the parts of the main clips where nobody speaks.
    func cutSilence() async {
        busy = L("නිශ්ශබ්ද තැන් හොයනවා…", "Finding the silent parts…"); defer { busy = nil }
        let before = project.duration; var next: [Clip] = [], cuts = 0
        do {
            for c in project.clips {
                guard c.media.kind == .video, c.media.hasAudio, c.volume > 0, c.keys.isEmpty else { next.append(c); continue }
                let u = Store.url(project.id, c.media.file)
                let heard = try await Task.detached { try await Listen.speech(u, from: c.sourceStart, length: c.sourceDuration) }.value
                let keep = Editor.spoken(heard, length: c.sourceDuration)
                if keep.isEmpty { next.append(c); continue }
                for (i, s) in keep.enumerated() {
                    var n = c; if i > 0 { n.id = UUID() }
                    n.sourceStart = c.sourceStart + s.start; n.sourceDuration = s.length; n.curve = []
                    n.transition = i == keep.count - 1 ? c.transition : Transition(); next.append(n)
                }
                cuts += keep.count - 1 + (keep[0].start > 0 ? 1 : 0) + (keep.last!.end < c.sourceDuration ? 1 : 0)
            }
            guard cuts > 0 else { note = L("කපන්න තරම් නිශ්ශබ්ද තැන් හම්බුණේ නැහැ.", "There were no silent parts long enough to cut."); return }
            pick = .none; edit { $0.clips = next }
            note = L("නිශ්ශබ්ද තැන් \(cuts)ක් කැපුවා. තත්පර \(String(format: "%.1f", before - project.duration))ක් අඩු වුණා.", "Cut \(cuts) silent parts and saved \(String(format: "%.1f", before - project.duration)) seconds.")
        } catch { problem = error.localizedDescription }
    }
    nonisolated static func spoken(_ s: [Listen.Span], length: Double) -> [Listen.Span] {
        var o: [Listen.Span] = []
        for x in s {
            let a = max(0, x.start - 0.12), b = min(length, x.end + 0.18)
            if let l = o.last, a - l.end < 0.35 { o[o.count - 1].end = b } else if b - a > 0.2 { o.append(.init(start: a < 0.3 ? 0 : a, end: b)) }
        }
        if let l = o.last, length - l.end < 0.3 { o[o.count - 1].end = length }
        return o
    }
    func importLut(_ u: URL) {
        do {
            guard Lut.load(u) != nil else { problem = L("මේක .cube 3D LUT file එකක් නෙවෙයි.", "This isn't a .cube 3D LUT file."); return }
            let name = UUID().uuidString + ".cube"
            try FileManager.default.copyItem(at: u, to: Store.url(project.id, name))
            liveClip { $0.pro.grade.lut = name; $0.pro.grade.lutAmount = 1 }; settle()
        } catch { problem = error.localizedDescription }
    }

    // MARK: trimming, from the state at the start of the drag
    func trim(_ s: Pick, from o: Project, head: Bool, by d: Double) {
        if track(of: s).map(o.locked) == true { return }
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
            case .effect(let id):
                guard let x = o.effects.first(where: { $0.id == id }), let i = p.effects.firstIndex(where: { $0.id == id }) else { return }
                if head { let m = min(max(d, -x.start), x.duration - 0.2); p.effects[i].start = x.start + m; p.effects[i].duration = x.duration - m } else { p.effects[i].duration = max(0.2, x.duration + d) }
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
        if track(of: s).map(o.locked) == true { return false }
        var from = 0.0, len = 0.0, me = UUID()
        switch s {
        case .overlay(let id): guard let c = o.overlays.first(where: { $0.id == id }) else { return false }; from = c.start; len = c.duration; me = id
        case .text(let id): guard let c = o.texts.first(where: { $0.id == id }) else { return false }; from = c.start; len = c.duration; me = id
        case .audio(let id): guard let c = o.audios.first(where: { $0.id == id }) else { return false }; from = c.start; len = c.duration; me = id
        case .effect(let id): guard let c = o.effects.first(where: { $0.id == id }) else { return false }; from = c.start; len = c.duration; me = id
        default: return false
        }
        var at = max(0, from + d), hit = false
        if let n = Editor.snapped([at, at + len], to: magnets(o, except: me), within: snap) { at = max(0, at + n); hit = true }
        live { p in
            if let i = p.overlays.firstIndex(where: { $0.id == me }) { p.overlays[i].start = at }
            if let i = p.texts.firstIndex(where: { $0.id == me }) { p.texts[i].start = at }
            if let i = p.audios.firstIndex(where: { $0.id == me }) { p.audios[i].start = at }
            if let i = p.effects.firstIndex(where: { $0.id == me }) { p.effects[i].start = at }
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
            let u = Store.url(project.id, a.file); busy = L("Beats හොයනවා…", "Finding the beats…"); defer { busy = nil }
            let m = try await Task.detached(priority: .userInitiated) { try await BeatMap.of(u) }.value
            edit { p in if let i = p.audios.firstIndex(where: { $0.id == a.id }) { BeatSync.mark(&p.audios[i], m) } }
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
            var a = try await Store.importAudio(Store.url(project.id, c.media.file), name: L("වීඩියෝ සද්දය", "Video sound"), into: project.id, role: .clip, origin: .imported)
            a.sound = c.sound; a.start = start(of: c.id); a.sourceStart = c.sourceStart; a.duration = min(c.sourceDuration, a.total - c.sourceStart)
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
            var a = try await Store.importAudio(r.url, name: Voice.name, into: e.project.id, role: .voice, origin: .recorded); a.start = from
            try? FileManager.default.removeItem(at: r.url)
            e.edit { $0.audios.append(a) }; e.pick = .audio(a.id); e.seek(from)
        } catch { e.problem = error.localizedDescription }
    }
}
