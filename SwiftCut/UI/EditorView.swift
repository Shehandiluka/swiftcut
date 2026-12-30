import AVFoundation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

enum Panel: String, Identifiable { case speed, volume, look, adjust, fx, cutout, blend, place, transition, canvas, words, style, captions, music, sfx, fade, mask, chroma, stickers, track, stab, voice, auto, ask, speak, translate, retouch, erase, crop, arrange, tracks, beats, move; var id: String { rawValue } }
/// What a new project should do as soon as its first clips are in.
enum Intent: String { case captions, cutout, silence, auto, retouch, music, none }

struct EditorView: View {
    @StateObject private var e: Editor
    @StateObject private var mic = Recorder()
    @Environment(\.dismiss) private var dismiss
    @State private var panel: Panel?
    @State private var group: Group2?
    @State private var picking: Picking?
    @State private var showPicker = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var importing: Int?
    @State private var exporting = false
    @State private var templating = false
    @State private var full = false
    @State private var listing = false
    @State private var byWords = false
    @State private var target = CGRect(x: 0.35, y: 0.38, width: 0.3, height: 0.18)
    @State private var follow = true
    @State private var intent: Intent
    private let fresh: Bool
    enum Picking { case clips, overlay, replace }
    enum Group2 { case audio, text }

    init(_ p: Project, intent: Intent = .none) { _e = StateObject(wrappedValue: Editor(p)); _intent = State(initialValue: intent); fresh = p.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            top
            Preview(editPanel: { open(.words) }, masking: panel == .mask, target: panel == .track || panel == .erase ? $target : nil).frame(maxWidth: .infinity, maxHeight: .infinity).padding(.vertical, 6)
            if !e.typing { Transport(full: { full = true }) }
            if e.typing { EmptyView() } else if e.project.isEmpty { empty } else {
                TimelineArea(add: { ask(.clips) }, music: { open(.music) }, text: { addText() }).frame(height: panel == nil ? 232 : 118)
            }
            ZStack {
                if let p = panel, fits(p) { PanelView(panel: p, target: target, follow: $follow, list: { listing = true }) { close() }.transition(.move(edge: .bottom).combined(with: .opacity)) } else { tools.transition(.opacity) }
            }.background(Theme.surface.ignoresSafeArea(edges: .bottom))
        }
        .background(Theme.base.ignoresSafeArea()).foregroundStyle(Theme.text).environmentObject(e)
        .statusBarHidden().persistentSystemOverlays(.hidden)
        .animation(.spring(duration: 0.28, bounce: 0.05), value: panel).animation(.easeOut(duration: 0.2), value: e.typing)
        .onChange(of: e.pick) { _, n in
            e.settle(); Haptic.select()
            if n != .none { group = nil }
            if case .joint = n { panel = .transition } else if let p = panel, !fits(p) || p == .transition { panel = nil }
        }
        .photosPicker(isPresented: $showPicker, selection: $picked, maxSelectionCount: picking == .clips ? 60 : 1, selectionBehavior: .ordered, matching: .any(of: [.videos, .images]))
        .onChange(of: picked) { _, items in if !items.isEmpty { load(items) } }
        .sheet(isPresented: $listing) { CaptionList().environmentObject(e) }
        .sheet(isPresented: $byWords) { WordEditor().environmentObject(e) }
        .sheet(isPresented: $exporting) { ExportView(project: e.project) }
        .sheet(isPresented: $templating) { SaveTemplateView(project: e.project) { e.note = $0 } }
        .fullScreenCover(isPresented: $full) { FullPreview().environmentObject(e) }
        .overlay {
            if let n = importing { Busy(text: L("Import වෙනවා \(n + 1)/\(picked.count)", "Importing \(n + 1) of \(picked.count)"), value: Double(n) / Double(max(1, picked.count))) }
            else if let b = e.busy { Busy(text: b, value: e.busyValue) { e.cancelWork() } }
        }
        .overlay(alignment: .top) { if let n = e.note { Text(n).font(.system(size: 13, weight: .medium)).multilineTextAlignment(.center).padding(.horizontal, 16).padding(.vertical, 11).background(.ultraThinMaterial, in: Capsule()).padding(.top, 54).padding(.horizontal, 20).transition(.move(edge: .top).combined(with: .opacity)).task(id: n) { try? await Task.sleep(nanoseconds: 3_200_000_000); withAnimation { e.note = nil } } } }
        .errorAlert($e.problem)
        .onAppear { e.reopen(); if fresh, !ProcessInfo.processInfo.arguments.contains("-nopicker") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { if e.project.isEmpty { ask(.clips) } } } }
        .onDisappear { e.close(); Backup.afterEditing(); Sync.shared.touch(e.project.id) }
    }
    private func ask(_ p: Picking) { e.pause(); picking = p; picked = []; showPicker = true }
    private func open(_ p: Panel) { Haptic.select(); e.settle(); panel = p }
    private func aim() { let t = e.clock.t; if let s = e.text.map({ ($0.start, $0.end) }) ?? e.clip.map({ ($0.start, $0.start + $0.duration) }), t < s.0 || t > s.1 - 0.05 { e.seek(s.0 + 0.05) }; open(.track) }
    /// Moves the playhead to where the chosen clip is seen by itself, not halfway through a transition.
    private func alone() {
        guard let c = e.clip else { return }
        var a = e.start(of: c.id), b = a + c.duration
        if let x = e.project.layout.first(where: { $0.clip.id == c.id }) { a += x.into?.duration ?? 0; b -= x.out?.duration ?? 0 }
        if e.clock.t < a + 0.02 { e.seek(min(b, a + 0.05)) } else if e.clock.t > b - 0.05 { e.seek(max(a, b - 0.1)) }
    }
    private func close() { e.settle(); panel = nil; if case .joint = e.pick { e.pick = .none } }
    private func addText() { e.addText(L("ඔයාගේ text එක", "Your text"), style: Captions.styles.first { $0.id == "Clean" }!.style); if let t = e.text { e.seek(t.start + 0.6) }; open(.words) }

    private func load(_ items: [PhotosPickerItem]) {
        let mode = picking ?? .clips
        importing = 0
        Task {
            defer { importing = nil; picked = [] }
            do {
                let m = try await bring(items, into: e.project.id) { importing = $0 }
                switch mode {
                case .clips: e.add(m)
                case .overlay: if let f = m.first { e.addOverlay(f) }
                case .replace: if let f = m.first { e.replace(with: f) }
                }
                let i = intent; intent = .none
                switch i { case .captions: e.pick = .none; panel = .captions; case .cutout: panel = .cutout; case .silence: await e.cutSilence(); case .auto: e.pick = .none; panel = .auto; case .retouch: panel = .retouch; case .music: e.pick = .none; panel = .music; case .none: break }
            } catch { e.problem = error.localizedDescription }
        }
    }

    private var top: some View {
        HStack(spacing: 4) {
            Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 16, weight: .medium)).frame(width: 44, height: 44) }.accessibilityLabel(L("වහන්න", "Close")).accessibilityIdentifier("close")
            SaveMark()
            Spacer()
            Menu {
                Button { e.pause(); e.settle(); templating = true } label: { Label("Save as template", systemImage: "square.on.square.dashed") }.disabled(e.project.clips.isEmpty)
                Button { e.arranging = true } label: { Label("Reorder clips", systemImage: "arrow.left.arrow.right") }.disabled(e.project.clips.count < 2)
            } label: { Image(systemName: "ellipsis").font(.system(size: 16, weight: .medium)).frame(width: 40, height: 44) }.accessibilityLabel(L("තව", "More"))
            Button { e.pause(); e.settle(); exporting = true } label: { Text("Export").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 15).frame(height: 32).background(Theme.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous)) }
                .buttonStyle(Press()).disabled(e.project.isEmpty).opacity(e.project.isEmpty ? 0.35 : 1).accessibilityIdentifier("export")
        }.padding(.leading, 4).padding(.trailing, 14).frame(height: 44)
    }
    private var empty: some View {
        Button { ask(.clips) } label: {
            VStack(spacing: 12) {
                Image(systemName: "plus").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink).frame(width: 52, height: 52).background(.white, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                Text(L("වීඩියෝ සහ ෆොටෝ තෝරන්න", "Choose videos and photos")).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.quiet)
            }.frame(maxWidth: .infinity).frame(height: 232)
        }.buttonStyle(Press())
    }

    private func fits(_ p: Panel) -> Bool {
        switch p {
        case .canvas, .captions, .music, .sfx, .fx, .stickers, .auto, .ask, .speak, .translate, .tracks: return true
        case .arrange: return e.pick != .none
        case .beats: return e.audio.map { !$0.isVoice } ?? false
        case .erase, .retouch: return e.clip != nil
        case .track: if case .overlay = e.pick { return true }; return e.text != nil
        case .stab: return e.clip?.media.kind == .video
        case .voice: return e.audio != nil || e.clip?.media.hasAudio == true
        case .transition: if case .joint = e.pick { return true }; return false
        case .words, .style: return e.text != nil
        case .fade: return e.audio != nil
        case .volume: return e.audio != nil || e.clip?.media.hasAudio == true
        case .place: return e.pose != nil
        case .move: if case .overlay = e.pick { return false }; return e.clip != nil
        case .speed: return e.clip?.media.kind == .video
        default: return e.clip != nil
        }
    }
    /// Tools for a clip also work with nothing chosen: they take the clip under the playhead.
    private func onClip(_ p: Panel) {
        if e.clip == nil { let t = e.clock.t; if let c = e.project.layout.last(where: { t >= $0.start - 0.01 }) { e.pick = .clip(c.clip.id) } }
        DispatchQueue.main.async { if fits(p) { open(p) } }
    }

    // MARK: tools
    private var tools: some View {
        HStack(spacing: 0) {
            if e.pick != .none || group != nil {
                Button { group = nil; e.pick = .none } label: { Image(systemName: "chevron.left").font(.system(size: 15, weight: .semibold)).frame(width: 34, height: 52).background(Theme.raised, in: RoundedRectangle(cornerRadius: 9, style: .continuous)) }.buttonStyle(Press()).padding(.leading, 10).accessibilityLabel(L("ආපසු", "Back")).accessibilityIdentifier("back")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    switch e.pick {
                    case .clip, .overlay: clipTools
                    case .text:
                        if e.text?.isCaption == true { tool("All captions", "list.bullet.rectangle") { listing = true } }
                        if e.text?.style.extra.drawn == nil { tool("Edit", "keyboard") { open(.words) } }
                        tool("Style", "textformat.size") { open(.style) }
                        tool("Track", "viewfinder") { aim() }
                        tool("Position", "arrow.up.and.down.and.arrow.left.and.right") { open(.place) }
                        common
                    case .audio:
                        tool("Volume", "speaker.wave.2") { open(.volume) }
                        tool("Fade", "chart.line.uptrend.xyaxis") { open(.fade) }
                        tool("Voice", "waveform.and.mic") { open(.voice) }
                        if e.audio?.isVoice == false {
                            tool("Beat sync", "metronome") { open(.beats) }
                            tool("Replace", "arrow.triangle.2.circlepath") { open(.music) }
                        }
                        common
                    case .effect:
                        tool("Change", "arrow.triangle.2.circlepath") { open(.fx) }
                        common
                    default:
                        if group == .audio {
                            tool("Music", "music.note") { open(.music) }
                            tool("Sound FX", "waveform.badge.plus") { open(.sfx) }
                            tool("AI voice", "person.wave.2") { open(.speak) }
                            tool(mic.on ? "Stop" : "Voice-over", mic.on ? "stop.circle.fill" : "mic", hot: mic.on) { Task { mic.on ? await mic.stop(e) : await mic.start(e) } }
                            if !e.project.audios.isEmpty { tool("Auto duck", "arrow.down.right.and.arrow.up.left", lit: e.project.duck != nil) { e.toggleDuck() } }
                        } else if group == .text {
                            tool("Add text", "plus.square.dashed") { addText() }
                            tool("Auto captions", "captions.bubble") { open(.captions) }
                            tool("Edit by words", "text.badge.minus") { e.pause(); byWords = true }
                            tool("Translate", "character.bubble") { open(.translate) }
                            tool("AI voice", "person.wave.2") { open(.speak) }
                        } else {
                            tool("One-tap", "wand.and.stars") { open(.auto) }
                            tool("Ask", "mic") { open(.ask) }
                            tool("Edit", "scissors") { let t = e.clock.t; if let c = e.project.layout.last(where: { t >= $0.start - 0.01 }) { e.pick = .clip(c.clip.id) } }
                            tool("Audio", "music.note") { group = .audio }
                            tool("Text", "textformat") { group = .text }
                            tool("Stickers", "face.smiling") { open(.stickers) }
                            tool("Captions", "captions.bubble") { open(.captions) }
                            tool("Words", "text.badge.minus") { e.pause(); byWords = true }
                            tool("Overlay", "square.on.square") { ask(.overlay) }
                            tool("Effects", "sparkles") { open(.fx) }
                            tool("Filters", "camera.filters") { onClip(.look) }
                            tool("Adjust", "slider.horizontal.3") { onClip(.adjust) }
                            tool("Canvas", "aspectratio") { open(.canvas) }
                            tool("Smart cut", "wand.and.rays") { Task { await e.cutSilence() } }
                            tool("Tracks", "eye") { open(.tracks) }
                        }
                    }
                }.padding(.horizontal, 6)
            }
        }.frame(height: 74).disabled(e.project.isEmpty).opacity(e.project.isEmpty ? 0.35 : 1)
    }
    @ViewBuilder private var clipTools: some View {
        let video = e.clip?.media.kind == .video, sound = e.clip?.media.hasAudio == true
        tool("Split", "square.split.2x1") { e.split() }
        if case .overlay = e.pick {} else { tool("Motion", "move.3d") { open(.move) } }
        if video { tool("Speed", "gauge.with.needle") { open(.speed) } }
        if sound { tool("Volume", "speaker.wave.2") { open(.volume) }; tool("Voice", "waveform.and.mic") { open(.voice) } }
        tool("Delete", "trash") { e.remove() }
        tool("Filters", "camera.filters") { open(.look) }
        tool("Adjust", "slider.horizontal.3") { open(.adjust) }
        tool("Retouch", "face.dashed") { open(.retouch) }
        tool("Remove", "eraser") { alone(); open(.erase) }
        tool("Cutout", "person.crop.rectangle") { open(.cutout) }
        if video { tool("Stabilize", "hand.raised.slash") { open(.stab) } }
        tool("Reframe", "person.crop.rectangle.stack") { e.reframe(all: false) }
        if case .overlay = e.pick { tool("Track", "viewfinder") { aim() } }
        tool("Crop", "crop") { open(.crop) }
        tool("Mask", "circle.dashed.inset.filled") { open(.mask) }
        tool("Chroma", "eyedropper") { open(.chroma) }
        tool("Position", "arrow.up.and.down.and.arrow.left.and.right") { open(.place) }
        tool("Blend", "circle.lefthalf.filled") { open(.blend) }
        if video { tool("Reverse", "backward") { Task { await e.reverse() } }; tool("Freeze", "snowflake") { Task { await e.freeze() } } }
        tool("Replace", "arrow.triangle.2.circlepath") { ask(.replace) }
        tool("Rotate", "rotate.right") { e.liveClip { $0.quarterTurns = ($0.quarterTurns + 1) % 4 }; e.settle() }
        tool("Flip", "arrow.left.and.right.righttriangle.left.righttriangle.right") { e.liveClip { $0.flipped.toggle() }; e.settle() }
        if sound { tool("Extract audio", "waveform") { Task { await e.detachSound() } } }
        if case .clip = e.pick { tool("To overlay", "square.stack.3d.up") { e.changeTrack() } } else { tool("To main", "square.stack.3d.down.right") { e.changeTrack() } }
        tool("Copy", "plus.square.on.square") { e.duplicate() }
        tool("Arrange", "square.3.layers.3d") { open(.arrange) }
    }
    @ViewBuilder private var common: some View {
        tool("Split", "square.split.2x1") { e.split() }
        tool("Copy", "plus.square.on.square") { e.duplicate() }
        tool("Arrange", "square.3.layers.3d") { open(.arrange) }
        tool("Delete", "trash") { e.remove() }
    }
    private func tool(_ name: String, _ icon: String, hot: Bool = false, lit: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button { Haptic.select(); act() } label: {
            VStack(spacing: 7) { Image(systemName: icon).font(.system(size: 19, weight: .regular)).frame(height: 22); Text(name).font(.system(size: 10.5, weight: .medium)).lineLimit(1).fixedSize() }
                .foregroundStyle(hot ? Color.red : lit ? Theme.accent : Theme.text.opacity(0.92)).frame(minWidth: 62, minHeight: 62).padding(.horizontal, 2).contentShape(Rectangle())
        }.buttonStyle(Press())
    }
}

/// Says quietly whether the work is safe on the phone, and loudly when it isn't.
private struct SaveMark: View {
    @EnvironmentObject var e: Editor
    var body: some View {
        switch e.saving {
        case .saved: Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.quiet).frame(width: 24, height: 44).accessibilityLabel(L("Save වෙලා", "Saved"))
        case .saving: ProgressView().controlSize(.mini).tint(Theme.quiet).frame(width: 24, height: 44).accessibilityLabel(L("Save වෙනවා", "Saving"))
        case .failed: Button { e.retrySave() } label: { Label(L("Save වුණේ නැහැ", "Not saved"), systemImage: "exclamationmark.triangle.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(.orange).frame(height: 44) }.accessibilityHint(L("ආයෙ උත්සාහ කරන්න", "Try again"))
        }
    }
}
private struct Transport: View {
    @EnvironmentObject var e: Editor
    let full: () -> Void
    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                TimeText(clock: e.clock, total: e.project.duration)
                Spacer()
                if e.pose != nil { KeyButton(clock: e.clock) }
                icon("chevron.left", L("Frame එකක් පස්සට", "Back one frame"), "frameBack", !e.project.isEmpty) { e.step(-1) }
                icon("chevron.right", L("Frame එකක් ඉස්සරහට", "Forward one frame"), "frameOn", !e.project.isEmpty) { e.step(1) }
                icon("arrow.uturn.backward", L("Undo", "Undo"), "undo", e.canUndo) { e.undo() }
                icon("arrow.uturn.forward", L("Redo", "Redo"), "redo", e.canRedo) { e.redo() }
                icon("arrow.up.left.and.arrow.down.right", L("Full screen", "Full screen"), "full", !e.project.isEmpty, full)
            }
            Button { e.toggle() } label: { Image(systemName: e.playing ? "pause.fill" : "play.fill").font(.system(size: 20)).frame(width: 60, height: 42) }.buttonStyle(Press()).accessibilityLabel(e.playing ? "Pause" : "Play").accessibilityIdentifier("play")
        }.padding(.leading, 14).padding(.trailing, 6).frame(height: 42)
    }
    private func icon(_ n: String, _ l: String, _ id: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: n).font(.system(size: 15, weight: .medium)).frame(width: 32, height: 42) }.buttonStyle(Press()).disabled(!on).opacity(on ? 1 : 0.3).accessibilityLabel(l).accessibilityIdentifier(id)
    }
    private struct KeyButton: View {
        @EnvironmentObject var e: Editor
        @ObservedObject var clock: Clock
        var body: some View {
            Button { Haptic.snap(); e.toggleKey() } label: { Image(systemName: e.keyHere ? "diamond.fill" : "diamond").font(.system(size: 15, weight: .medium)).foregroundStyle(e.keyHere ? Theme.accent : Theme.text).frame(width: 36, height: 42) }.buttonStyle(Press()).accessibilityLabel("Keyframe").accessibilityIdentifier("key")
        }
    }
}
private struct TimeText: View {
    @ObservedObject var clock: Clock; let total: Double
    var body: some View { HStack(spacing: 5) { Text(timecode(clock.t, frames: true)).foregroundStyle(Theme.text); Text(timecode(total, frames: true)).foregroundStyle(Theme.quiet) }.font(.system(size: 12, weight: .medium).monospacedDigit()) }
}
private struct FullPreview: View {
    @EnvironmentObject var e: Editor
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Screen(player: e.player, fit: true).ignoresSafeArea().onTapGesture { e.toggle() }
            VStack { HStack { Spacer(); Button { dismiss() } label: { Image(systemName: "arrow.down.right.and.arrow.up.left").font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44).background(.ultraThinMaterial, in: Circle()) }.accessibilityLabel(L("වහන්න", "Close")) }; Spacer(); Scrub(clock: e.clock) }.padding(18).foregroundStyle(.white)
        }.statusBarHidden()
    }
    private struct Scrub: View {
        @EnvironmentObject var e: Editor
        @ObservedObject var clock: Clock
        var body: some View {
            HStack(spacing: 14) {
                Button { e.toggle() } label: { Image(systemName: e.playing ? "pause.fill" : "play.fill").font(.system(size: 20)).frame(width: 32, height: 44) }
                Slider(value: Binding(get: { min(clock.t, e.project.duration) }, set: { e.pause(); e.seek($0) }), in: 0...max(0.1, e.project.duration)).tint(.white)
                Text(timecode(clock.t)).font(.system(size: 12, weight: .medium).monospacedDigit())
            }
        }
    }
}

// MARK: the picture, with fingers on it
struct Screen: UIViewRepresentable {
    let player: AVPlayer
    var fit = false
    var shown: (() -> Void)?
    final class V: UIView { override class var layerClass: AnyClass { AVPlayerLayer.self }; var shown: (() -> Void)?; override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { shown?() } } }
    func makeUIView(context: Context) -> V { let v = V(); v.shown = shown; let l = v.layer as! AVPlayerLayer; l.player = player; l.videoGravity = fit ? .resizeAspect : .resize; return v }
    func updateUIView(_ v: V, context: Context) {}
}

private struct Preview: View {
    @EnvironmentObject var e: Editor
    let editPanel: () -> Void, masking: Bool, target: Binding<CGRect>?
    @State private var from: Pose?
    @State private var move = CGSize.zero
    @State private var zoom = 1.0
    @State private var turn = 0.0
    var body: some View {
        GeometryReader { g in
            let s = e.project.aspect.size, k = min(g.size.width / s.width, (g.size.height - 8) / s.height), size = CGSize(width: s.width * k, height: s.height * k)
            ZStack {
                Color.black
                Screen(player: e.player, shown: { let e = e; Task { @MainActor in try? await Task.sleep(nanoseconds: 200_000_000); e.repaint() } })
                if let target { TargetBox(box: target, size: size) } else if masking { MaskHandles(clock: e.clock, size: size) } else { Outline(clock: e.clock, size: size) }
            }
            .frame(width: size.width, height: size.height).clipped().contentShape(Rectangle())
            .onTapGesture(count: 2) { p in if hit(p, size) != .none { e.pick = hit(p, size); if e.text != nil { editPanel() } } }
            .onTapGesture { p in if masking || target != nil { return }; e.pause(); e.pick = hit(p, size) }
            .gesture(drag(size).simultaneously(with: MagnifyGesture().onChanged { zoom = $0.magnification; apply(size) }.onEnded { _ in finish() })
                .simultaneously(with: RotateGesture().onChanged { turn = $0.rotation.degrees; apply(size) }.onEnded { _ in finish() }))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("preview")
        }
    }
    private func drag(_ size: CGSize) -> some Gesture { DragGesture(minimumDistance: 4).onChanged { move = $0.translation; apply(size) }.onEnded { _ in finish() } }
    private func apply(_ size: CGSize) {
        if masking || target != nil { return }
        guard let p = from ?? e.pose else { return }
        if from == nil { from = p; e.pause() }
        var q = p
        q.x += move.width / size.width; q.y += move.height / size.height
        let wasX = (e.pose?.x ?? 1) == 0, wasY = (e.pose?.y ?? 1) == 0
        if abs(q.x) < 0.012 { q.x = 0; if !wasX { Haptic.snap() } }
        if abs(q.y) < 0.008 { q.y = 0; if !wasY { Haptic.snap() } }
        q.scale = min(20, max(0.05, p.scale * zoom)); q.rotation = p.rotation + turn
        if abs(q.rotation.remainder(dividingBy: 90)) < 3 { q.rotation = (q.rotation / 90).rounded() * 90 }
        e.setPose(q)
    }
    private func finish() { from = nil; move = .zero; zoom = 1; turn = 0; e.settle() }
    /// The topmost thing under a finger.
    private func hit(_ p: CGPoint, _ size: CGSize) -> Pick {
        let t = e.clock.t
        for x in e.project.texts.reversed() where t >= x.start && t <= x.end { if Box.text(x, t, e.project.aspect.size)?.contains(p, size) == true { return .text(x.id) } }
        for c in e.project.overlays.reversed() where t >= c.start && t <= c.start + c.duration { if Box.clip(c, t - c.start, e.project.aspect.size).contains(p, size) { return .overlay(c.id) } }
        if let c = e.project.layout.last(where: { t >= $0.start && t <= $0.end }) { return e.pick == .clip(c.clip.id) ? .none : .clip(c.clip.id) }
        return .none
    }
}
/// Where something sits on the canvas, as shares of its size.
private struct Box {
    var w: Double, h: Double, pose: Pose
    static func text(_ x: TextItem, _ t: Double, _ c: CGSize) -> Box? {
        guard let i = TextDrawing.image(x, at: t - x.start, canvas: CGSize(width: 540, height: 540 * c.height / c.width)) else { return nil }
        let p = x.pose(at: t - x.start), k = p.scale
        return Box(w: i.extent.width / 540 * k, h: i.extent.height / (540 * c.height / c.width) * k, pose: p)
    }
    static func clip(_ m: Clip, _ t: Double, _ c: CGSize) -> Box {
        let mw = Double(m.shown.width), mh = Double(m.shown.height)
        let a = c.width / max(1, mw), b = c.height / max(1, mh), p = m.pose(at: t), k = (m.fill ? max(a, b) : min(a, b)) * p.scale
        return Box(w: mw * k / c.width, h: mh * k / c.height, pose: p)
    }
    func contains(_ p: CGPoint, _ s: CGSize) -> Bool {
        let sw = Double(s.width), sh = Double(s.height), r: Double = -pose.rotation * Double.pi / 180
        let dx: Double = Double(p.x) - sw * (0.5 + pose.x), dy: Double = Double(p.y) - sh * (0.5 + pose.y)
        let c: Double = cos(r), n: Double = sin(r)
        let x: Double = dx * c - dy * n, y: Double = dx * n + dy * c
        return abs(x) <= max(22, w * sw / 2) && abs(y) <= max(22, h * sh / 2)
    }
}
private struct Outline: View {
    @EnvironmentObject var e: Editor
    @ObservedObject var clock: Clock
    let size: CGSize
    var body: some View {
        if let b = box, !e.playing {
            Rectangle().strokeBorder(.white, lineWidth: 1.5).shadow(color: .black.opacity(0.4), radius: 1).frame(width: b.w * size.width, height: b.h * size.height)
                .rotationEffect(.degrees(b.pose.rotation)).offset(x: b.pose.x * size.width, y: b.pose.y * size.height).allowsHitTesting(false)
        }
    }
    private var box: Box? {
        let t = clock.t, c = e.project.aspect.size
        if let x = e.text, t >= x.start - 0.01, t <= x.end + 0.01 { return Box.text(x, min(t, x.end - 0.01), c) }
        if let m = e.clip { let s = e.start(of: m.id); if t >= s - 0.01, t <= s + m.duration + 0.01 { return Box.clip(m, t - s, c) } }
        return nil
    }
}

/// The mask's outline over the picture: drag to move, pinch to resize, turn to rotate.
private struct MaskHandles: View {
    @EnvironmentObject var e: Editor
    @ObservedObject var clock: Clock
    let size: CGSize
    @State private var from: Mask?
    @State private var move = CGSize.zero
    @State private var zoom = 1.0
    @State private var turn = 0.0
    var body: some View {
        if let c = e.clip, c.pro.mask.shape != .none {
            let b = Box.clip(c, min(max(0, clock.t - e.start(of: c.id)), c.duration), e.project.aspect.size)
            let w = b.w * size.width, h = b.h * size.height
            Path(ImageWork.path(c.pro.mask, in: CGSize(width: w, height: h))).stroke(Color.white, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])).shadow(color: .black, radius: 1)
                .frame(width: w, height: h).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 2).onChanged { move = $0.translation; apply(w, h) }.onEnded { _ in finish() }
                    .simultaneously(with: MagnifyGesture().onChanged { zoom = $0.magnification; apply(w, h) }.onEnded { _ in finish() })
                    .simultaneously(with: RotateGesture().onChanged { turn = $0.rotation.degrees; apply(w, h) }.onEnded { _ in finish() }))
                .rotationEffect(.degrees(b.pose.rotation)).offset(x: b.pose.x * size.width, y: b.pose.y * size.height)
        }
    }
    private func apply(_ w: Double, _ h: Double) {
        guard let m = from ?? e.clip?.pro.mask else { return }
        if from == nil { from = m; e.pause() }
        let dx = move.width / max(1, w), dy = move.height / max(1, h), z = zoom, r = turn
        e.liveClip { c in c.pro.mask.x = m.x + dx; c.pro.mask.y = m.y + dy; c.pro.mask.w = min(4, max(0.03, m.w * z)); c.pro.mask.h = min(4, max(0.03, m.h * z)); c.pro.mask.rotation = m.rotation + r }
    }
    private func finish() { from = nil; move = .zero; zoom = 1; turn = 0; e.settle() }
}

/// The box around the thing to follow: drag it onto the thing, pull its corner to fit.
private struct TargetBox: View {
    @Binding var box: CGRect
    let size: CGSize
    @State private var from: CGRect?
    var body: some View {
        let r = CGRect(x: box.minX * size.width, y: box.minY * size.height, width: box.width * size.width, height: box.height * size.height)
        ZStack(alignment: .topLeading) {
            Path { p in p.addRect(CGRect(origin: .zero, size: size)); p.addRoundedRect(in: r, cornerSize: CGSize(width: 6, height: 6)) }.fill(.black.opacity(0.45), style: FillStyle(eoFill: true)).allowsHitTesting(false)
            RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.accent, lineWidth: 2).background(Color.white.opacity(0.001)).frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
                .gesture(DragGesture().onChanged { v in
                    let b = from ?? box; if from == nil { from = box }
                    box.origin = CGPoint(x: min(1 - b.width, max(0, b.minX + v.translation.width / size.width)), y: min(1 - b.height, max(0, b.minY + v.translation.height / size.height)))
                }.onEnded { _ in from = nil; Haptic.snap() })
            Circle().fill(Theme.accent).frame(width: 18, height: 18).padding(12).contentShape(Rectangle()).offset(x: r.maxX - 21, y: r.maxY - 21)
                .gesture(DragGesture(coordinateSpace: .global).onChanged { v in
                    let b = from ?? box; if from == nil { from = box }
                    box.size = CGSize(width: min(1 - b.minX, max(0.06, b.width + v.translation.width / size.width)), height: min(1 - b.minY, max(0.04, b.height + v.translation.height / size.height)))
                }.onEnded { _ in from = nil })
        }.frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}
