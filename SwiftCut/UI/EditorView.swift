import AVFoundation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

enum Panel: String, Identifiable { case speed, volume, look, adjust, fx, cutout, blend, place, transition, canvas, words, style, wordAnim, captions, music, fade; var id: String { rawValue } }

struct EditorView: View {
    @StateObject private var e: Editor
    @StateObject private var mic = Recorder()
    @Environment(\.dismiss) private var dismiss
    @State private var panel: Panel?
    @State private var picking: Picking?
    @State private var picked: [PhotosPickerItem] = []
    @State private var importing: Int?
    @State private var exporting = false
    @State private var savedTemplate = false
    enum Picking: Identifiable { case clips, overlay; var id: Self { self } }

    init(_ p: Project) { _e = StateObject(wrappedValue: Editor(p)) }

    var body: some View {
        VStack(spacing: 0) {
            top
            Preview(editPanel: { panel = .words }).frame(maxWidth: .infinity, maxHeight: .infinity)
            Transport()
            Divider().overlay(Theme.raised)
            if e.project.isEmpty { empty } else { TimelineArea().frame(height: 210) }
            Group {
                if let p = panel, fits(p) { PanelView(panel: p) { e.settle(); panel = nil } } else { tools }
            }.background(Theme.surface)
        }
        .background(Theme.base.ignoresSafeArea()).foregroundStyle(Theme.text).environmentObject(e)
        .statusBarHidden().persistentSystemOverlays(.hidden)
        .onChange(of: e.pick) { _, n in e.settle(); if case .joint = n { panel = .transition } else if let p = panel, !fits(p) || p == .transition { panel = nil } }
        .photosPicker(isPresented: Binding(get: { picking != nil }, set: { if !$0 { DispatchQueue.main.async { if picked.isEmpty { picking = nil } } } }), selection: $picked, maxSelectionCount: picking == .clips ? 60 : 1, selectionBehavior: .ordered, matching: .any(of: [.videos, .images]))
        .onChange(of: picked) { _, items in if !items.isEmpty { load(items) } }
        .sheet(isPresented: $exporting) { ExportView(project: e.project) }
        .overlay { if let n = importing { Busy(text: L("ගන්නවා… \(n + 1)/\(picked.count)", "Importing… \(n + 1)/\(picked.count)")) } }
        .errorAlert($e.problem)
        .alert(L("Template එක save වුණා", "Template saved"), isPresented: $savedTemplate) { Button(L("හරි", "OK")) {} } message: { Text(L("Templates tab එකේ \"මගේ\" කොටසේ තියෙනවා.", "You'll find it under Templates, in Mine.")) }
        .onDisappear { e.close() }
    }

    private func load(_ items: [PhotosPickerItem]) {
        let mode = picking ?? .clips
        picking = nil; importing = 0
        Task {
            defer { importing = nil; picked = [] }
            do {
                let m = try await bring(items, into: e.project.id) { importing = $0 }
                switch mode {
                case .clips: e.add(m)
                case .overlay: if let f = m.first { e.addOverlay(f) }
                }
            } catch { e.problem = error.localizedDescription }
        }
    }

    private var top: some View {
        HStack(spacing: 18) {
            Button { dismiss() } label: { Image(systemName: "chevron.down").frame(width: 40, height: 40) }.accessibilityLabel(L("වහන්න", "Close")).accessibilityIdentifier("close")
            Button { panel = panel == .canvas ? nil : .canvas } label: { HStack(spacing: 4) { Image(systemName: "aspectratio"); Text(e.project.aspect.rawValue).font(.subheadline.monospacedDigit()) }.frame(height: 40) }
            Spacer()
            Menu {
                Button { saveTemplate() } label: { Label(L("Template එකක් විදිහට save කරන්න", "Save as template"), systemImage: "square.on.square.dashed") }.disabled(e.project.clips.isEmpty)
            } label: { Image(systemName: "ellipsis").frame(width: 36, height: 40) }.accessibilityLabel(L("තව", "More"))
            Button { e.pause(); e.settle(); exporting = true } label: { Text(L("Export", "Export")).font(.subheadline.bold()).foregroundStyle(Theme.ink).padding(.horizontal, 16).frame(height: 34).background(Theme.head, in: RoundedRectangle(cornerRadius: 8)) }
                .disabled(e.project.isEmpty).opacity(e.project.isEmpty ? 0.4 : 1).accessibilityIdentifier("export")
        }.padding(.horizontal, 12).frame(height: 46)
    }
    private func saveTemplate() { do { try TemplateStore.save(try Template.from(e.project)); savedTemplate = true } catch { e.problem = error.localizedDescription } }

    private var empty: some View {
        Button { picking = .clips } label: {
            VStack(spacing: 10) {
                Image(systemName: "plus").font(.title2.bold()).foregroundStyle(Theme.ink).frame(width: 54, height: 54).background(Theme.head, in: RoundedRectangle(cornerRadius: 10))
                Text(L("වීඩියෝ සහ ෆොටෝ එකතු කරන්න", "Add videos and photos")).font(.subheadline)
            }.frame(maxWidth: .infinity).frame(height: 210)
        }
    }

    private func fits(_ p: Panel) -> Bool {
        switch p {
        case .canvas, .captions, .music: return true
        case .transition: if case .joint = e.pick { return true }; return false
        case .words, .style, .wordAnim: return e.text != nil
        case .fade: return e.audio != nil
        case .volume: return e.audio != nil || e.clip?.media.hasAudio == true
        case .place: return e.pose != nil
        case .speed: return e.clip?.media.kind == .video
        default: return e.clip != nil
        }
    }

    // MARK: tools — they follow what is chosen
    private var tools: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                switch e.pick {
                case .clip, .overlay: clipTools
                case .text:
                    tool(L("වචන", "Edit"), "pencil") { panel = .words }
                    tool(L("Style", "Style"), "paintbrush.fill") { panel = .style }
                    tool(L("Animation", "Animate"), "wand.and.stars") { panel = .wordAnim }
                    tool(L("තැන", "Position"), "arrow.up.and.down.and.arrow.left.and.right") { panel = .place }
                    common
                case .audio:
                    tool(L("සද්දය", "Volume"), "speaker.wave.2.fill") { panel = .volume }
                    tool(L("Fade", "Fade"), "chart.line.uptrend.xyaxis") { panel = .fade }
                    tool(L("Beats හොයන්න", "Find beats"), "metronome.fill") { Task { await e.findBeats() } }
                    if e.audio?.beats.isEmpty == false { tool(L("Beats වලට කපන්න", "Cut to beats"), "scissors.badge.ellipsis") { e.cutToBeats() } }
                    common
                default:
                    tool(L("Clip", "Clip"), "plus.rectangle.on.rectangle") { picking = .clips }
                    tool(L("Text", "Text"), "textformat") { e.addText(L("මෙතන ලියන්න", "Your text")); panel = .words }
                    tool(L("Captions", "Captions"), "captions.bubble.fill") { panel = .captions }
                    tool(L("සින්දු", "Music"), "music.note") { panel = .music }
                    tool(mic.on ? L("නවත්තන්න", "Stop") : L("කටහඬ", "Voice"), mic.on ? "stop.circle.fill" : "mic.fill", hot: mic.on) { Task { mic.on ? await mic.stop(e) : await mic.start(e) } }
                    tool(L("උඩින් දාන්න", "Overlay"), "square.stack.fill") { picking = .overlay }
                    tool(L("Split", "Split"), "scissors") { e.split() }
                    tool(L("Canvas", "Canvas"), "aspectratio") { panel = .canvas }
                }
            }.padding(.horizontal, 8)
        }.frame(height: 76)
    }
    @ViewBuilder private var clipTools: some View {
        tool(L("Split", "Split"), "scissors") { e.split() }
        if e.clip?.media.kind == .video { tool(L("වේගය", "Speed"), "speedometer") { panel = .speed } }
        if e.clip?.media.hasAudio == true { tool(L("සද්දය", "Volume"), "speaker.wave.2.fill") { panel = .volume } }
        tool(L("Filters", "Filters"), "camera.filters") { panel = .look }
        tool(L("පාට හදන්න", "Adjust"), "slider.horizontal.3") { panel = .adjust }
        tool(L("Effects", "Effects"), "sparkles") { panel = .fx }
        tool(L("Background", "Background"), "person.crop.rectangle") { panel = .cutout }
        tool(L("තැන", "Position"), "arrow.up.and.down.and.arrow.left.and.right") { panel = .place }
        tool(L("Blend", "Blend"), "circle.lefthalf.filled") { panel = .blend }
        tool(L("හරවන්න", "Rotate"), "rotate.right") { e.liveClip { $0.quarterTurns = ($0.quarterTurns + 1) % 4 }; e.settle() }
        tool(L("Flip", "Flip"), "arrow.left.and.right.righttriangle.left.righttriangle.right") { e.liveClip { $0.flipped.toggle() }; e.settle() }
        if case .clip = e.pick {
            tool(L("කලින් එකට", "Move left"), "arrow.left.to.line") { e.moveClip(-1) }
            tool(L("ඊළඟට", "Move right"), "arrow.right.to.line") { e.moveClip(1) }
            tool(L("උඩට ගන්න", "To overlay"), "square.stack.fill") { e.changeTrack() }
        } else { tool(L("පහළට ගන්න", "To main"), "square.3.layers.3d.down.right") { e.changeTrack() } }
        if e.clip?.media.hasAudio == true { tool(L("සද්දය වෙන් කරන්න", "Detach audio"), "waveform") { Task { await e.detachSound() } } }
        tool(L("Copy", "Duplicate"), "plus.square.on.square") { e.duplicate() }
        tool(L("මකන්න", "Delete"), "trash") { e.remove() }
    }
    @ViewBuilder private var common: some View {
        tool(L("Split", "Split"), "scissors") { e.split() }
        tool(L("Copy", "Duplicate"), "plus.square.on.square") { e.duplicate() }
        tool(L("මකන්න", "Delete"), "trash") { e.remove() }
    }
    private func tool(_ name: String, _ icon: String, hot: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(spacing: 6) { Image(systemName: icon).font(.system(size: 19)).frame(height: 24); Text(name).font(.system(size: 11)).lineLimit(1) }
                .foregroundStyle(hot ? Theme.head : Theme.text).padding(.horizontal, 6).frame(minWidth: 64, minHeight: 64).contentShape(Rectangle())
        }
    }
}

private struct Transport: View {
    @EnvironmentObject var e: Editor
    var body: some View {
        HStack(spacing: 0) {
            Time(clock: e.clock, total: e.project.duration).frame(maxWidth: .infinity, alignment: .leading)
            Button { e.toggle() } label: { Image(systemName: e.playing ? "pause.fill" : "play.fill").font(.title3).frame(width: 60, height: 44) }.accessibilityLabel(e.playing ? L("නවත්තන්න", "Pause") : L("Play", "Play")).accessibilityIdentifier("play")
            HStack(spacing: 4) {
                if e.pose != nil { KeyButton(clock: e.clock) }
                Button { e.undo() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 38, height: 44) }.disabled(!e.canUndo).opacity(e.canUndo ? 1 : 0.35).accessibilityLabel(L("ආපස්සට", "Undo")).accessibilityIdentifier("undo")
                Button { e.redo() } label: { Image(systemName: "arrow.uturn.forward").frame(width: 38, height: 44) }.disabled(!e.canRedo).opacity(e.canRedo ? 1 : 0.35).accessibilityLabel(L("ආයෙත්", "Redo"))
            }.frame(maxWidth: .infinity, alignment: .trailing)
        }.padding(.horizontal, 12).frame(height: 44)
    }
    private struct Time: View {
        @ObservedObject var clock: Clock; let total: Double
        var body: some View { Text("\(timecode(clock.t, frames: true)) / \(timecode(total, frames: true))").font(.caption.monospacedDigit()).foregroundStyle(Theme.quiet) }
    }
    private struct KeyButton: View {
        @EnvironmentObject var e: Editor
        @ObservedObject var clock: Clock
        var body: some View {
            Button { e.toggleKey() } label: { Image(systemName: e.keyHere ? "diamond.fill" : "diamond").foregroundStyle(e.keyHere ? Theme.head : Theme.text).frame(width: 38, height: 44) }.accessibilityLabel(L("Keyframe", "Keyframe"))
        }
    }
}

// MARK: the picture, with fingers on it
private struct Screen: UIViewRepresentable {
    let player: AVPlayer
    final class V: UIView { override class var layerClass: AnyClass { AVPlayerLayer.self } }
    func makeUIView(context: Context) -> V { let v = V(); let l = v.layer as! AVPlayerLayer; l.player = player; l.videoGravity = .resize; return v }
    func updateUIView(_ v: V, context: Context) {}
}

private struct Preview: View {
    @EnvironmentObject var e: Editor
    let editPanel: () -> Void
    @State private var from: Pose?
    @State private var move = CGSize.zero
    @State private var zoom = 1.0
    @State private var turn = 0.0
    var body: some View {
        GeometryReader { g in
            let s = e.project.aspect.size, k = min(g.size.width / s.width, (g.size.height - 8) / s.height), size = CGSize(width: s.width * k, height: s.height * k)
            ZStack {
                Color.black
                Screen(player: e.player)
                Outline(clock: e.clock, size: size)
            }
            .frame(width: size.width, height: size.height).clipped().contentShape(Rectangle())
            .onTapGesture(count: 2) { p in if hit(p, size) != .none { e.pick = hit(p, size); if e.text != nil { editPanel() } } }
            .onTapGesture { p in e.pause(); e.pick = hit(p, size) }
            .gesture(drag(size).simultaneously(with: MagnifyGesture().onChanged { zoom = $0.magnification; apply(size) }.onEnded { _ in finish() })
                .simultaneously(with: RotateGesture().onChanged { turn = $0.rotation.degrees; apply(size) }.onEnded { _ in finish() }))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("preview")
        }
    }
    private func drag(_ size: CGSize) -> some Gesture { DragGesture(minimumDistance: 4).onChanged { move = $0.translation; apply(size) }.onEnded { _ in finish() } }
    private func apply(_ size: CGSize) {
        guard let p = from ?? e.pose else { return }
        if from == nil { from = p; e.pause() }
        var q = p
        q.x += move.width / size.width; q.y += move.height / size.height
        if abs(q.x) < 0.012 { q.x = 0 }
        if abs(q.y) < 0.008 { q.y = 0 }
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
        let odd = m.quarterTurns % 2 == 1, mw = odd ? m.media.height : m.media.width, mh = odd ? m.media.width : m.media.height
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
            Rectangle().strokeBorder(Theme.head, lineWidth: 1.5).frame(width: b.w * size.width, height: b.h * size.height)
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
