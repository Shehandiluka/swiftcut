import SwiftUI

struct TimelineArea: View {
    @EnvironmentObject var e: Editor
    let add: () -> Void, music: () -> Void, text: () -> Void
    @State private var scale = 56.0            // points per second
    @State private var pinch: Double?
    @State private var grab: Double?
    @State private var sideways: Bool?

    var body: some View {
        GeometryReader { g in
            ScrollView(.vertical, showsIndicators: false) {
                Follow(clock: e.clock, scale: scale, middle: g.size.width / 2) { Rows(scale: scale, music: music, text: text) }
                    .frame(width: g.size.width, alignment: .leading)
                    .frame(minHeight: g.size.height, alignment: .top)
                    .contentShape(Rectangle())
                    .onTapGesture { e.pick = .none }
                    .simultaneousGesture(scrub)
            }
            .overlay(alignment: .top) { if !e.arranging { Capsule().fill(.white).frame(width: 2, height: g.size.height - 8).padding(.top, 4).shadow(color: .black.opacity(0.6), radius: 3).allowsHitTesting(false) } }
            .overlay(alignment: .topTrailing) {
                if !e.arranging { Button(action: add) { Image(systemName: "plus").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink).frame(width: 38, height: 38).background(.white, in: RoundedRectangle(cornerRadius: 9, style: .continuous)).shadow(color: .black.opacity(0.5), radius: 6) }.buttonStyle(Press()).padding(.top, 35).padding(.trailing, 10).accessibilityLabel(L("Clip එකතු කරන්න", "Add clips")).accessibilityIdentifier("addClip") }
            }
            .overlay { if e.arranging { Arrange() } }
            .clipped()
        }
        .background(Theme.base)
        .simultaneousGesture(MagnifyGesture().onChanged { v in
            if pinch == nil { pinch = scale }
            scale = min(320, max(6, pinch! * v.magnification))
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

/// Every clip as an equal square: hold one, then drag it to its new place.
private struct Arrange: View {
    @EnvironmentObject var e: Editor
    @State private var held: UUID?
    @State private var dx = 0.0
    var body: some View {
        let step = 62.0
        VStack(spacing: 10) {
            HStack { Text(L("ඇදලා තැන මාරු කරන්න", "Drag to reorder")).font(.system(size: 13)).foregroundStyle(Theme.quiet); Spacer(); Button(L("හරි", "Done")) { e.arranging = false }.font(.system(size: 14, weight: .semibold)).foregroundStyle(.white) }.padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(e.project.clips.enumerated()), id: \.element.id) { i, c in
                        Tile(url: Store.url(e.project.id, c.media.file), kind: c.media.kind, t: c.sourceStart).frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white, lineWidth: held == c.id ? 2 : 0) }
                            .scaleEffect(held == c.id ? 1.12 : 1).offset(x: held == c.id ? dx : 0).zIndex(held == c.id ? 1 : 0)
                            .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .global).onChanged { v in
                                if held == nil { held = c.id; e.begin(); Haptic.snap() }
                                dx = v.translation.width
                            }.onEnded { v in
                                let to = min(max(0, i + Int((v.translation.width / step).rounded())), e.project.clips.count - 1)
                                withAnimation(.spring(duration: 0.25)) { if to != i { e.live { p in let x = p.clips.remove(at: i); p.clips.insert(x, at: to) } }; held = nil; dx = 0 }
                                e.settle()
                            })
                    }
                }.padding(.horizontal, 16).padding(.vertical, 8)
            }
            Spacer(minLength: 0)
        }.padding(.top, 12).background(Theme.base)
    }
}

/// Only this moves while the video plays; the rows inside are not rebuilt.
private struct Follow<C: View>: View {
    @ObservedObject var clock: Clock
    let scale: Double, middle: CGFloat
    @ViewBuilder let content: C
    var body: some View { content.offset(x: middle - clock.t * scale) }
}

private struct Rows: View {
    @EnvironmentObject var e: Editor
    let scale: Double, music: () -> Void, text: () -> Void
    var body: some View {
        let p = e.project
        VStack(alignment: .leading, spacing: 4) {
            Ruler(length: p.duration, scale: scale).frame(height: 24)
            ZStack(alignment: .topLeading) {
                if p.clips.contains(where: { $0.media.hasAudio }) {
                    Button { e.muteAll() } label: { VStack(spacing: 4) { Image(systemName: e.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").font(.system(size: 14)); Text(e.muted ? "Unmute" : "Mute").font(.system(size: 9, weight: .medium)) }.foregroundStyle(Theme.quiet).frame(width: 52, height: 56) }.offset(x: -66)
                }
                ForEach(Array(p.layout.enumerated()), id: \.element.clip.id) { i, item in
                    let next = i + 1 < p.clips.count ? p.layout[i + 1].start : item.end
                    ClipBlock(clip: item.clip, project: p.id, pick: .clip(item.clip.id), scale: scale, width: max(6, (next - item.start) * scale - 1.5), height: 56)
                        .offset(x: item.start * scale)
                }
                ForEach(Array(p.layout.dropLast()), id: \.clip.id) { item in
                    Joint(id: item.clip.id, on: item.out != nil).offset(x: (item.end - (item.out?.duration ?? 0)) * scale - 11, y: 17)
                }
            }.frame(height: 56, alignment: .topLeading).padding(.bottom, 4)
            lane(Project.lanes(p.overlays, start: \.start, end: { $0.start + $0.duration }), 38) { c in
                ClipBlock(clip: c, project: p.id, pick: .overlay(c.id), scale: scale, width: max(6, c.duration * scale - 1), height: 38).offset(x: c.start * scale)
            }
            lane(Project.lanes(p.effects, start: \.start, end: \.end), 26) { x in
                Block(pick: .effect(x.id), scale: scale, width: max(6, x.duration * scale - 1), height: 26, tint: Theme.effect) { label(x.fx.name, "sparkles") }.offset(x: x.start * scale)
            }
            lane(Project.lanes(p.texts, start: \.start, end: \.end), 26) { t in
                Block(pick: .text(t.id), scale: scale, width: max(6, t.duration * scale - 1), height: 26, tint: Theme.words) { label(t.text.replacingOccurrences(of: "\n", with: " "), t.isCaption ? "captions.bubble" : "textformat") }.offset(x: t.start * scale)
            }
            lane(Project.lanes(p.audios, start: \.start, end: \.end), 36) { a in
                Block(pick: .audio(a.id), scale: scale, width: max(6, a.duration * scale - 1), height: 36, tint: Theme.sound) { Sound(item: a, url: Store.url(p.id, a.file), scale: scale) }.offset(x: a.start * scale)
            }
            if p.audios.isEmpty { hint(L("සද්ද එකතු කරන්න", "Add audio"), "music.note", p.duration, music) }
            if p.texts.isEmpty { hint(L("Text එකතු කරන්න", "Add text"), "textformat", p.duration, text) }
        }.padding(.bottom, 24)
    }
    private func lane<T: Identifiable, V: View>(_ rows: [[T]], _ h: CGFloat, @ViewBuilder _ cell: @escaping (T) -> V) -> some View {
        ForEach(Array(rows.enumerated()), id: \.offset) { _, row in ZStack(alignment: .topLeading) { ForEach(row) { cell($0) } }.frame(height: h, alignment: .topLeading) }
    }
    private func label(_ s: String, _ icon: String) -> some View { HStack(spacing: 5) { Image(systemName: icon).font(.system(size: 9, weight: .semibold)); Text(s).font(.system(size: 11, weight: .medium)).lineLimit(1) }.padding(.horizontal, 7) }
    private func hint(_ s: String, _ icon: String, _ len: Double, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { HStack(spacing: 6) { Image(systemName: icon).font(.system(size: 11)); Text(s).font(.system(size: 12, weight: .medium)); Spacer(minLength: 0) }.foregroundStyle(Theme.quiet).padding(.horizontal, 10).frame(width: max(150, len * scale), height: 30).background(Theme.surface, in: RoundedRectangle(cornerRadius: 6, style: .continuous)) }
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
                g.draw(Text(step < 1 ? String(format: "%.1f", t) : timecode(t)).font(.system(size: 9).monospacedDigit()).foregroundColor(Theme.quiet), at: CGPoint(x: x == 0 ? 6 : x, y: 12), anchor: x == 0 ? .leading : .center)
                for k in 1..<4 { let q = x + step * scale * Double(k) / 4; if q < length * scale { g.fill(Path(ellipseIn: CGRect(x: q - 1, y: 11, width: 2, height: 2)), with: .color(Theme.quiet.opacity(0.45))) } }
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
            Path { p in
                if on { p.move(to: CGPoint(x: 5, y: 6)); p.addLine(to: CGPoint(x: 17, y: 16)); p.addLine(to: CGPoint(x: 17, y: 6)); p.addLine(to: CGPoint(x: 5, y: 16)); p.closeSubpath() } else { p.addRect(CGRect(x: 10, y: 6, width: 2, height: 10)) }
            }.fill(e.pick == .joint(id) ? Color.white : Theme.ink)
                .frame(width: 22, height: 22).background(e.pick == .joint(id) ? Theme.accent : .white, in: RoundedRectangle(cornerRadius: 6, style: .continuous)).shadow(color: .black.opacity(0.4), radius: 2)
        }.accessibilityLabel("Transition").accessibilityIdentifier("joint")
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
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous)).contentShape(Rectangle())
            .overlay { if chosen { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white, lineWidth: 2) } }
            .onTapGesture { e.pick = chosen ? .none : pick }
            .gesture(drag, including: movable ? .all : .subviews)
            .onLongPressGesture(minimumDuration: 0.35) { if case .clip = pick, e.project.clips.count > 1 { e.pick = .none; e.arranging = true; Haptic.snap() } }
            .overlay(alignment: .leading) { if chosen { handle(head: true) } }
            .overlay(alignment: .trailing) { if chosen { handle(head: false) } }
            .zIndex(chosen ? 1 : 0)
    }
    private var drag: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global).onChanged { v in
            if origin == nil { origin = e.project; e.pause(); e.begin() }
            let hit = e.move(pick, from: origin!, by: v.translation.width / scale, snap: 8 / scale)
            if hit && !snapped { Haptic.snap() }
            snapped = hit
        }.onEnded { _ in origin = nil; e.settle() }
    }
    private func handle(head: Bool) -> some View {
        UnevenRoundedRectangle(topLeadingRadius: head ? 6 : 0, bottomLeadingRadius: head ? 6 : 0, bottomTrailingRadius: head ? 0 : 6, topTrailingRadius: head ? 0 : 6).fill(.white).frame(width: 14, height: height)
            .overlay { Capsule().fill(Theme.ink).frame(width: 2, height: 12) }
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
                    Image(systemName: "diamond.fill").font(.system(size: 8)).foregroundStyle(.white).shadow(radius: 1).offset(x: k.t * scale - 4, y: -height / 2 + 4)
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
                g.fill(p, with: .color(Theme.wave.opacity(0.85)))
                for b in item.beats where b >= item.sourceStart && b <= item.sourceStart + item.duration {
                    g.fill(Path(ellipseIn: CGRect(x: (b - item.sourceStart) * scale - 2, y: size.height - 6, width: 4, height: 4)), with: .color(.white))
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
