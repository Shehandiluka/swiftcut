import SwiftUI

struct TimelineArea: View {
    @EnvironmentObject var e: Editor
    @State private var scale = 56.0            // points per second
    @State private var pinch: Double?
    @State private var grab: Double?
    @State private var sideways: Bool?

    var body: some View {
        GeometryReader { g in
            ScrollView(.vertical, showsIndicators: false) {
                Follow(clock: e.clock, scale: scale, middle: g.size.width / 2) { Rows(scale: scale) }
                    .frame(width: g.size.width, alignment: .leading)
                    .frame(minHeight: g.size.height, alignment: .top)
                    .contentShape(Rectangle())
                    .onTapGesture { e.pick = .none }
                    .simultaneousGesture(scrub)
            }
            .overlay(alignment: .top) { Playhead().frame(width: 16, height: g.size.height).allowsHitTesting(false) }
            .clipped()
        }
        .simultaneousGesture(MagnifyGesture().onChanged { v in
            if pinch == nil { pinch = scale }
            scale = min(260, max(8, pinch! * v.magnification))
        }.onEnded { _ in pinch = nil })
        .accessibilityIdentifier("timeline")
    }
    private var scrub: some Gesture {
        DragGesture(minimumDistance: 6).onChanged { v in
            if sideways == nil { sideways = abs(v.translation.width) > abs(v.translation.height); if sideways! { grab = e.clock.t; e.pause() } }
            if sideways == true, pinch == nil, let s = grab { e.seek(s - v.translation.width / scale) }
        }.onEnded { v in
            if sideways == true, pinch == nil, let s = grab, abs(v.predictedEndTranslation.width - v.translation.width) > 60 { e.seek(s - (v.translation.width + (v.predictedEndTranslation.width - v.translation.width) * 0.35) / scale) }
            sideways = nil; grab = nil
        }
    }
}

/// Only this moves while the video plays; the rows inside are not rebuilt.
private struct Follow<C: View>: View {
    @ObservedObject var clock: Clock
    let scale: Double, middle: CGFloat
    @ViewBuilder let content: C
    var body: some View { content.offset(x: middle - clock.t * scale) }
}

private struct Playhead: View {
    var body: some View {
        VStack(spacing: 0) {
            Path { p in p.move(to: .zero); p.addLine(to: CGPoint(x: 16, y: 0)); p.addLine(to: CGPoint(x: 16, y: 7)); p.addLine(to: CGPoint(x: 8, y: 14)); p.addLine(to: CGPoint(x: 0, y: 7)); p.closeSubpath() }.fill(Theme.head).frame(width: 16, height: 14)
            Rectangle().fill(Theme.head).frame(width: 2)
        }.shadow(color: .black.opacity(0.5), radius: 2)
    }
}

private struct Rows: View {
    @EnvironmentObject var e: Editor
    let scale: Double
    var body: some View {
        let p = e.project
        VStack(alignment: .leading, spacing: 5) {
            Ruler(length: p.duration, scale: scale).frame(height: 20)
            ZStack(alignment: .topLeading) {
                ForEach(Array(p.layout.enumerated()), id: \.element.clip.id) { i, item in
                    let next = i + 1 < p.clips.count ? p.layout[i + 1].start : item.end
                    ClipBlock(clip: item.clip, project: p.id, pick: .clip(item.clip.id), scale: scale, width: max(6, (next - item.start) * scale - 2), height: 56)
                        .offset(x: item.start * scale)
                }
                ForEach(Array(p.layout.dropLast()), id: \.clip.id) { item in
                    Joint(id: item.clip.id, on: item.out != nil).offset(x: (item.end - (item.out?.duration ?? 0)) * scale - 12, y: 16)
                }
            }.frame(height: 56, alignment: .topLeading)
            ForEach(Array(Project.lanes(p.overlays, start: \.start, end: { $0.start + $0.duration }).enumerated()), id: \.offset) { _, row in
                ZStack(alignment: .topLeading) { ForEach(row) { c in
                    ClipBlock(clip: c, project: p.id, pick: .overlay(c.id), scale: scale, width: max(6, c.duration * scale - 1), height: 36, tint: Theme.layer).offset(x: c.start * scale)
                } }.frame(height: 36, alignment: .topLeading)
            }
            ForEach(Array(Project.lanes(p.texts, start: \.start, end: \.end).enumerated()), id: \.offset) { _, row in
                ZStack(alignment: .topLeading) { ForEach(row) { t in
                    Block(pick: .text(t.id), scale: scale, width: max(6, t.duration * scale - 1), height: 28, tint: Theme.words) {
                        HStack(spacing: 4) { Image(systemName: t.isCaption ? "captions.bubble" : "textformat").font(.system(size: 10)); Text(t.text.replacingOccurrences(of: "\n", with: " ")).font(.caption2).lineLimit(1) }.padding(.horizontal, 6)
                    }.offset(x: t.start * scale)
                } }.frame(height: 28, alignment: .topLeading)
            }
            ForEach(Array(Project.lanes(p.audios, start: \.start, end: \.end).enumerated()), id: \.offset) { _, row in
                ZStack(alignment: .topLeading) { ForEach(row) { a in
                    Block(pick: .audio(a.id), scale: scale, width: max(6, a.duration * scale - 1), height: 36, tint: Theme.sound) { Sound(item: a, url: Store.url(p.id, a.file), scale: scale) }.offset(x: a.start * scale)
                } }.frame(height: 36, alignment: .topLeading)
            }
        }.padding(.bottom, 24)
    }
}

private struct Ruler: View {
    let length: Double, scale: Double
    var body: some View {
        let step = [0.5, 1, 2, 5, 10, 30, 60, 120].first { $0 * scale >= 52 } ?? 300
        Canvas { g, size in
            var t = 0.0
            while t <= length + 0.001 {
                let x = t * scale
                g.draw(Text(step < 1 ? String(format: "%.1f", t) : timecode(t)).font(.system(size: 9).monospacedDigit()).foregroundColor(Theme.quiet), at: CGPoint(x: x + 2, y: 9), anchor: .leading)
                g.fill(Path(CGRect(x: x, y: 5, width: 1, height: 8)), with: .color(Theme.quiet.opacity(0.6)))
                t += step
            }
        }.frame(width: max(40, length * scale + 40))
    }
}

private struct Joint: View {
    @EnvironmentObject var e: Editor
    let id: UUID, on: Bool
    var body: some View {
        Button { e.pause(); e.pick = .joint(id) } label: {
            Image(systemName: on ? "rectangle.righthalf.inset.filled.arrow.right" : "plus").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.ink)
                .frame(width: 24, height: 24).background(e.pick == .joint(id) || on ? Theme.head : Theme.text, in: RoundedRectangle(cornerRadius: 6))
        }.accessibilityLabel(L("Transition එකක්", "Transition"))
    }
}

/// The shared behaviour of everything on the timeline: tap to choose, drag to move, drag the ends to trim.
private struct Block<C: View>: View {
    @EnvironmentObject var e: Editor
    let pick: Pick, scale: Double, width: CGFloat, height: CGFloat, tint: Color
    @ViewBuilder let content: C
    @State private var origin: Project?
    @State private var snapped = false

    private var chosen: Bool { e.pick == pick }
    private var movable: Bool { if case .clip = pick { return false }; return chosen }
    var body: some View {
        content.frame(width: width, height: height, alignment: .leading).background(tint).foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 5)).contentShape(Rectangle())
            .overlay { if chosen { RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.head, lineWidth: 2) } }
            .onTapGesture { e.pick = chosen ? .none : pick }
            .gesture(drag, including: movable ? .all : .subviews)
            .overlay(alignment: .leading) { if chosen { handle(head: true) } }
            .overlay(alignment: .trailing) { if chosen { handle(head: false) } }
            .zIndex(chosen ? 1 : 0)
    }
    private var drag: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global).onChanged { v in
            if origin == nil { origin = e.project; e.pause(); e.begin() }
            let hit = e.move(pick, from: origin!, by: v.translation.width / scale, snap: 8 / scale)
            if hit && !snapped { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
            snapped = hit
        }.onEnded { _ in origin = nil; e.settle() }
    }
    private func handle(head: Bool) -> some View {
        RoundedRectangle(cornerRadius: 4).fill(Theme.head).frame(width: 14, height: height)
            .overlay { RoundedRectangle(cornerRadius: 1).fill(Theme.ink).frame(width: 2, height: 12) }
            .padding(.horizontal, 8).contentShape(Rectangle()).offset(x: head ? -20 : 20)
            .highPriorityGesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { v in
                if origin == nil { origin = e.project; e.pause(); e.begin() }
                e.trim(pick, from: origin!, head: head, by: v.translation.width / scale)
            }.onEnded { _ in origin = nil; e.settle() })
            .accessibilityLabel(head ? L("මුල කපන්න", "Trim start") : L("අග කපන්න", "Trim end"))
    }
}

private struct ClipBlock: View {
    let clip: Clip, project: UUID, pick: Pick, scale: Double, width: CGFloat, height: CGFloat
    var tint = Theme.video
    var body: some View {
        let n = min(60, max(1, Int((width / height).rounded(.up)))), w = width / CGFloat(n), url = Store.url(project, clip.media.file)
        Block(pick: pick, scale: scale, width: width, height: height, tint: tint) {
            ZStack(alignment: .bottomLeading) {
                HStack(spacing: 0) {
                    ForEach(0..<n, id: \.self) { i in
                        Tile(url: url, kind: clip.media.kind, t: clip.media.kind == .photo ? 0 : clip.sourceStart + clip.sourceOffset(at: clip.duration * (Double(i) + 0.5) / Double(n))).frame(width: w, height: height).clipped()
                    }
                }
                HStack(spacing: 4) {
                    Text(timecode(clip.duration, frames: true)).font(.system(size: 9, weight: .medium).monospacedDigit())
                    if clip.speed != 1 || !clip.curve.isEmpty { Image(systemName: "speedometer").font(.system(size: 9)) }
                    if clip.volume == 0 && clip.media.hasAudio { Image(systemName: "speaker.slash.fill").font(.system(size: 9)) }
                    if !clip.keys.isEmpty { Image(systemName: "diamond.fill").font(.system(size: 8)) }
                    if clip.cutout || clip.chroma != nil { Image(systemName: "person.crop.rectangle").font(.system(size: 9)) }
                }.padding(.horizontal, 4).padding(.vertical, 1).background(.black.opacity(0.55)).fixedSize()
                ForEach(Array(clip.keys.enumerated()), id: \.offset) { _, k in
                    Image(systemName: "diamond.fill").font(.system(size: 8)).foregroundStyle(Theme.head).offset(x: k.t * scale - 4, y: -height / 2 + 4)
                }
            }
        }
    }
}
private struct Tile: View {
    let url: URL, kind: MediaKind, t: Double
    @State private var img: UIImage?
    var body: some View {
        Color.clear.overlay { if let i = img ?? Thumbs.shared.cached(url, t) { Image(uiImage: i).resizable().scaledToFill() } }
            .task(id: "\(url.lastPathComponent)\(Int(t * 2))") { img = await Thumbs.shared.image(url, kind: kind, at: t) }
    }
}

private struct Sound: View {
    let item: AudioItem, url: URL, scale: Double
    @State private var wave: [Float] = []
    @MainActor private static var known: [String: [Float]] = [:]
    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { g, size in
                guard !wave.isEmpty else { return }
                var p = Path(), x = 0.0
                while x < size.width {
                    let i = Int((item.sourceStart + x / scale) * 20)
                    let h = i < wave.count ? CGFloat(wave[i]) * (size.height - 8) * CGFloat(min(1, item.volume)) : 0
                    p.addRect(CGRect(x: x, y: size.height - 2 - h, width: 1.5, height: max(1, h))); x += 3
                }
                g.fill(p, with: .color(.white.opacity(0.55)))
                for b in item.beats where b >= item.sourceStart && b <= item.sourceStart + item.duration {
                    g.fill(Path(ellipseIn: CGRect(x: (b - item.sourceStart) * scale - 2, y: size.height - 6, width: 4, height: 4)), with: .color(Theme.head))
                }
            }
            Text(item.name == Voice.name ? L("මගේ කටහඬ", "Voice-over") : item.name).font(.system(size: 9, weight: .medium)).lineLimit(1).padding(.horizontal, 5).padding(.top, 2)
        }
        .task(id: item.file) {
            if let k = Sound.known[item.file] { wave = k; return }
            let u = url
            let w = await Task.detached(priority: .utility) { () -> [Float] in guard let s = try? await Listen.samples(u) else { return [] }; return Listen.wave(s) }.value
            Sound.known[item.file] = w; wave = w
        }
    }
}
