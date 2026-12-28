import AVFoundation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// The options for one tool. They replace the toolbar, so the picture stays in view while they change it.
struct PanelView: View {
    @EnvironmentObject var e: Editor
    let panel: Panel, target: CGRect
    @Binding var follow: Bool
    let list: () -> Void, close: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.system(size: 15, weight: .semibold))
                Spacer()
                Button { if e.typing { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil); e.settle() } else { close() } } label: { Image(systemName: "checkmark").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).frame(width: 46, height: 42) }.accessibilityLabel(L("හරි", "Done")).accessibilityIdentifier("done")
            }.padding(.leading, 18).padding(.trailing, 6).frame(height: 42)
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }.frame(height: e.typing ? 118 : height).background(Theme.surface)
    }
    private var height: CGFloat {
        switch panel {
        case .look, .fx, .transition, .style, .captions, .music, .sfx, .adjust, .speed, .words, .stickers, .ask, .speak: return 296
        case .stab, .track: return 176
        case .erase: return 180
        case .auto: return 262
        case .retouch: return 252
        case .translate: return 218
        case .cutout, .volume, .fade: return 190
        case .canvas: return 236
        default: return 226
        }
    }
    private var title: String {
        switch panel {
        case .speed: return "Speed"; case .volume: return "Volume"; case .look: return "Filters"; case .adjust: return "Adjust"; case .fx: return "Effects"; case .cutout: return "Cutout"; case .blend: return "Blend"; case .place: return "Position"
        case .transition: return "Transition"; case .canvas: return "Canvas"; case .words: return "Edit text"; case .style: return "Text style"; case .captions: return "Auto captions"; case .music: return "Music"; case .sfx: return "Sound FX"; case .fade: return "Fade"; case .mask: return "Mask"; case .chroma: return "Chroma key"; case .stickers: return "Stickers"; case .track: return "Track"; case .stab: return "Stabilize"; case .voice: return "Voice"
        case .auto: return "One-tap edit"; case .ask: return "Ask"; case .speak: return "AI voice"; case .translate: return "Translate captions"; case .retouch: return "Retouch"; case .erase: return "Remove object"
        }
    }
    @ViewBuilder private var content: some View {
        switch panel {
        case .speed: SpeedPanel()
        case .volume: pad {
            if let c = e.clip { Slide("Level", c.volume, 0...2, percent: true, rest: 1) { v in e.liveClip { $0.volume = v } } }
            if let a = e.audio { Slide("Level", a.volume, 0...2, percent: true, rest: 1) { v in e.liveAudio { $0.volume = v } } } }
        case .fade: pad { if let a = e.audio {
            Slide("Fade in", a.fadeIn, 0...5, unit: "s", rest: 0) { v in e.liveAudio { $0.fadeIn = v } }
            Slide("Fade out", a.fadeOut, 0...5, unit: "s", rest: 0) { v in e.liveAudio { $0.fadeOut = v } } } }
        case .look: LookPanel()
        case .adjust: AdjustPanel()
        case .fx: FxPanel()
        case .blend: VStack(spacing: 10) {
            Strip(Blend.allCases, now: e.clip?.blend, name: \.name) { v in e.liveClip { $0.blend = v }; e.settle() }
            pad { if let p = e.pose { Slide("Opacity", p.opacity, 0...1, percent: true, rest: 1) { v in var q = p; q.opacity = v; e.setPose(q) } } } }
        case .cutout: CutoutPanel()
        case .chroma: ChromaPanel()
        case .mask: MaskPanel()
        case .place: PlacePanel()
        case .transition: TransitionPanel()
        case .canvas: CanvasPanel()
        case .words: WordsPanel()
        case .style: StylePanel()
        case .captions: CaptionPanel(list: list, close: close)
        case .stickers: StickerPanel()
        case .track: TrackPanel(target: target, follow: $follow, close: close)
        case .stab: StabPanel()
        case .voice: VoicePanel()
        case .auto: AutoPanel(close: close)
        case .ask: AskPanel()
        case .speak: SpeakPanel(close: close)
        case .translate: TranslatePanel(close: close)
        case .retouch: RetouchPanel()
        case .erase: ErasePanel(target: target, close: close)
        case .music: MusicPanel(close: close)
        case .sfx: SfxPanel(close: close)
        }
    }
    private func pad<V: View>(@ViewBuilder _ v: () -> V) -> some View { VStack(spacing: 6) { v() }.padding(.horizontal, 18).padding(.top, 6) }
}

// MARK: controls
/// A slider that fills from its resting value, clicks as it passes it, and goes back there on a double tap.
struct Slide: View {
    @EnvironmentObject var e: Editor
    let name: String, value: Double, range: ClosedRange<Double>, percent: Bool, unit: String, rest: Double?, set: (Double) -> Void
    init(_ n: String, _ v: Double, _ r: ClosedRange<Double>, percent: Bool = false, unit: String = "", rest: Double? = nil, set: @escaping (Double) -> Void) { name = n; value = v; range = r; self.percent = percent; self.unit = unit; self.rest = rest; self.set = set }
    @State private var from: Double?
    private var shown: String { percent ? "\(Int((value * 100).rounded()))" : unit == "°" ? "\(Int(value.rounded()))°" : unit.isEmpty ? "\(Int(value.rounded()))" : String(format: "%.1f", value) + unit }
    var body: some View {
        HStack(spacing: 12) {
            if !name.isEmpty { Text(name).font(.system(size: 13)).foregroundStyle(Theme.quiet).frame(width: 74, alignment: .leading).lineLimit(1).minimumScaleFactor(0.75) }
            GeometryReader { g in
                let w = g.size.width - 20, span = range.upperBound - range.lowerBound
                let at = (min(max(value, range.lowerBound), range.upperBound) - range.lowerBound) / span * w, zero = ((rest ?? range.lowerBound) - range.lowerBound) / span * w
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.raised).frame(width: w, height: 3)
                    Capsule().fill(.white).frame(width: abs(at - zero), height: 3).offset(x: min(at, zero))
                    if rest != nil, zero > 1, zero < w - 1 { Circle().fill(Theme.quiet).frame(width: 5, height: 5).offset(x: zero - 2.5) }
                    Circle().fill(.white).frame(width: 20, height: 20).shadow(color: .black.opacity(0.4), radius: 2, y: 1).offset(x: at - 10).scaleEffect(from == nil ? 1 : 1.0)
                }.padding(.horizontal, 10).frame(maxHeight: .infinity).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 2).onChanged { v in
                    if from == nil { from = value; e.begin() }
                    var x = min(range.upperBound, max(range.lowerBound, from! + v.translation.width / w * span))
                    if let r = rest, abs(x - r) < span * 0.018 { x = r }
                    if x != value { if x == rest || x == range.lowerBound || x == range.upperBound { Haptic.snap() }; set(x) }
                }.onEnded { _ in from = nil; e.settle() })
                .onTapGesture(count: 2) { if let r = rest { e.begin(); set(r); e.settle(); Haptic.snap() } }
            }.frame(height: 40)
            Text(shown).font(.system(size: 13, weight: .medium).monospacedDigit()).frame(width: 42, alignment: .trailing)
        }
        .accessibilityElement().accessibilityLabel(name).accessibilityValue(shown)
        .accessibilityAdjustableAction { d in e.begin(); let s = (range.upperBound - range.lowerBound) / 20; set(min(range.upperBound, max(range.lowerBound, value + (d == .increment ? s : -s)))); e.settle() }
    }
}

/// A ruler that slides under a fixed mark, for one value at a time.
struct Dial: View {
    @EnvironmentObject var e: Editor
    let value: Double, range: ClosedRange<Double>, set: (Double) -> Void
    @State private var from: Double?
    var body: some View {
        let steps = 100.0, gap = 7.0, unit = max(abs(range.lowerBound), abs(range.upperBound))
        Canvas { g, s in
            let mid = s.width / 2, v = value / unit * steps
            for k in stride(from: (range.lowerBound / unit * steps).rounded(), through: (range.upperBound / unit * steps).rounded(), by: 2.5) {
                let x = mid + (k - v) * gap / 2.5
                guard x > 0, x < s.width else { continue }
                let big = Int(k * 10) % 250 == 0, near = 1 - min(1, abs(x - mid) / mid)
                let h: CGFloat = big ? 16 : 9
                g.fill(Path(CGRect(x: x - 0.5, y: 22 - h / 2, width: k == 0 ? 2 : 1, height: h)), with: .color(.white.opacity(0.12 + 0.6 * near)))
            }
            g.fill(Path(roundedRect: CGRect(x: mid - 1.25, y: 6, width: 2.5, height: 32), cornerRadius: 1.2), with: .color(Theme.accent))
        }
        .frame(height: 44).contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 1).onChanged { d in
            if from == nil { from = value; e.begin() }
            var x = from! - d.translation.width / gap * 2.5 / steps * unit
            x = (min(range.upperBound, max(range.lowerBound, x)) * 100 / unit).rounded() / 100 * unit
            if x != value { if x == 0 { Haptic.snap() } else { Haptic.select() }; set(x) }
        }.onEnded { _ in from = nil; e.settle() })
        .onTapGesture(count: 2) { e.begin(); set(0); e.settle(); Haptic.snap() }
        .accessibilityHidden(true)
    }
}

struct Strip<T: Hashable>: View {
    let all: [T], now: T?, name: (T) -> String, set: (T) -> Void
    init(_ a: [T], now: T?, name: @escaping (T) -> String, set: @escaping (T) -> Void) { all = a; self.now = now; self.name = name; self.set = set }
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) { ForEach(all, id: \.self) { v in
                Button { Haptic.select(); set(v) } label: { Text(name(v)).font(.system(size: 13, weight: .medium)).padding(.horizontal, 14).frame(height: 34).foregroundStyle(v == now ? Theme.ink : Theme.text).background(v == now ? Color.white : Theme.raised, in: Capsule()) }.buttonStyle(Press())
            } }.padding(.horizontal, 18)
        }.frame(height: 40)
    }
}
struct Tabs<T: Hashable>: View {
    let all: [T], now: T, name: (T) -> String, set: (T) -> Void
    init(_ a: [T], now: T, name: @escaping (T) -> String, set: @escaping (T) -> Void) { all = a; self.now = now; self.name = name; self.set = set }
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 20) { ForEach(all, id: \.self) { v in
                Button { Haptic.select(); set(v) } label: { VStack(spacing: 6) { Text(name(v)).font(.system(size: 13, weight: v == now ? .semibold : .medium)).foregroundStyle(v == now ? Theme.text : Theme.quiet); Capsule().fill(v == now ? Color.white : .clear).frame(width: 16, height: 2) } }.accessibilityIdentifier("tab-" + name(v))
            } }.padding(.horizontal, 18)
        }.frame(height: 34)
    }
}
/// One square in a library: a moving picture with its name under it.
struct Swatch<V: View>: View {
    let name: String, on: Bool, act: () -> Void
    var size = CGSize(width: 66, height: 66)
    @ViewBuilder let picture: V
    var body: some View {
        Button { Haptic.select(); act() } label: {
            VStack(spacing: 6) {
                picture.frame(width: size.width, height: size.height).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(on ? Color.white : Theme.line, lineWidth: on ? 2 : 1) }
                Text(name).font(.system(size: 10.5, weight: .medium)).foregroundStyle(on ? Theme.text : Theme.quiet).lineLimit(1).frame(width: size.width + 6)
            }
        }.buttonStyle(Press()).accessibilityLabel(name)
    }
}
struct NoneTile: View { var body: some View { ZStack { Theme.raised; Image(systemName: "nosign").font(.system(size: 20)).foregroundStyle(Theme.quiet) } } }

struct Swatches: View {
    static let all = ["FFFFFF", "0C0D0F", "FFD84D", "FF8A3D", "FF4B3E", "FF2E88", "9B6BFF", "3D7BFF", "18B7C9", "46E58B", "FFF1B8", "8D939E"]
    let now: String, none: Bool, set: (String) -> Void
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 11) {
                ColorPicker("", selection: Binding(get: { Color(hexString: now.isEmpty || now == "-" ? "FFFFFF" : now) }, set: { set($0.hex) }), supportsOpacity: false).labelsHidden()
                if none { Button { set("") } label: { Image(systemName: "nosign").font(.system(size: 14)).frame(width: 28, height: 28).background(Theme.raised, in: Circle()).overlay { Circle().strokeBorder(now.isEmpty ? Color.white : .clear, lineWidth: 2).padding(-3) } }.accessibilityLabel("None") }
                ForEach(Swatches.all, id: \.self) { c in
                    Button { Haptic.select(); set(c) } label: { Circle().fill(Color(hexString: c)).frame(width: 28, height: 28).overlay { Circle().strokeBorder(Theme.line, lineWidth: 1) }.overlay { Circle().strokeBorder(now == c ? Color.white : .clear, lineWidth: 2).padding(-3) } }.accessibilityLabel(c)
                }
            }.padding(.horizontal, 18).padding(.vertical, 4)
        }.frame(height: 38)
    }
}
extension Color { var hex: String {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
    func n(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
    return String(format: "%02X%02X%02X", n(r), n(g), n(b))
} }


/// A still of the chosen clip for the preview lists.
private struct WithSource<V: View>: View {
    @EnvironmentObject var e: Editor
    @ViewBuilder let content: (PreviewSource) -> V
    @State private var source: PreviewSource?
    var body: some View {
        ZStack { if let source { content(source) } else { Color.clear } }
            .task(id: clip?.media.file) {
                guard let c = clip else { source = PreviewSource(); return }
                let i = await Thumbs.shared.image(Store.url(e.project.id, c.media.file), kind: c.media.kind, at: c.sourceStart + min(0.5, c.sourceDuration / 2))
                source = i?.cgImage.map { PreviewSource(id: c.media.file, image: CIImage(cgImage: $0)) } ?? PreviewSource()
            }
    }
    private var clip: Clip? {
        if let c = e.clip { return c }
        if case .joint(let id) = e.pick { return e.project.clips.first { $0.id == id } }
        return e.project.layout.last { e.clock.t >= $0.start - 0.01 }?.clip ?? e.project.clips.first
    }
}

// MARK: libraries
private struct LookPanel: View {
    @EnvironmentObject var e: Editor
    @State private var group = Look.groups[0].0
    var body: some View {
        if let c = e.clip {
            VStack(spacing: 10) {
                Tabs(Look.groups.map(\.0), now: group, name: { $0 }) { group = $0 }
                WithSource { src in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            Swatch(name: "Original", on: c.look == .none, act: { choose(.none) }, size: CGSize(width: 66, height: 84)) { NoneTile() }
                            ForEach(Look.groups.first { $0.0 == group }?.1 ?? [], id: \.self) { l in
                                Swatch(name: l.name, on: c.look == l, act: { choose(l) }, size: CGSize(width: 66, height: 84)) {
                                    let s = CGSize(width: 132, height: 168)
                                    Loop10(key: "lk-\(l.rawValue)-\(src.id)", count: 1, size: s) { _ in src.fitted(s).map { ImageWork.look($0, l, 1) } }
                                }
                            }
                        }.padding(.horizontal, 18)
                    }
                }.frame(height: 108)
                if c.look != .none { Slide("Intensity", c.lookAmount, 0...1, percent: true) { v in e.liveClip { $0.lookAmount = v } }.padding(.horizontal, 18) }
                HStack { Spacer(); Button("Apply to all clips") { let l = c.look, a = c.lookAmount; e.edit { p in for i in p.clips.indices { p.clips[i].look = l; p.clips[i].lookAmount = a } }; e.note = L("Clips ඔක්කොටම දැම්මා", "Applied to every clip") }.font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.quiet) }.padding(.horizontal, 18)
            }
        }
    }
    private func choose(_ l: Look) { e.liveClip { $0.look = l }; e.settle() }
}

private struct FxPanel: View {
    @EnvironmentObject var e: Editor
    @State private var group = Fx.groups[0].0
    private var now: Fx? { e.effect?.fx ?? (e.clip != nil ? e.clip?.fx : nil) }
    var body: some View {
        VStack(spacing: 10) {
            Tabs(Fx.groups.map(\.0), now: group, name: { $0 }) { group = $0 }
            WithSource { src in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        if e.clip != nil { Swatch(name: "None", on: now == Fx.none, act: { choose(.none) }) { NoneTile() } }
                        ForEach(Fx.groups.first { $0.0 == group }?.1 ?? [], id: \.self) { f in Swatch(name: f.name, on: now == f, act: { choose(f) }) { FxPreview(fx: f, source: src) } }
                    }.padding(.horizontal, 18)
                }
            }.frame(height: 90)
            if let x = e.effect { Slide("Intensity", x.amount, 0...1, percent: true) { v in e.liveEffect { $0.amount = v } }.padding(.horizontal, 18) }
            else if let c = e.clip, c.fx != .none { Slide("Intensity", c.pro.fxAmount, 0...1, percent: true) { v in e.liveClip { $0.pro.fxAmount = v } }.padding(.horizontal, 18) }
            else { Text(L("Effect එකක් තේරුවම timeline එකේ වෙනම track එකක් විදිහට එකතු වෙනවා", "An effect you choose is added to the timeline on its own track")).font(.system(size: 12)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center).padding(.horizontal, 30).padding(.top, 8) }
        }
    }
    private func choose(_ f: Fx) {
        if e.clip != nil { e.liveClip { $0.fx = f }; e.settle(); return }
        guard f != .none else { return }
        e.addEffect(f); if let x = e.effect { e.seek(x.start); e.play() }
    }
}

private struct TransitionPanel: View {
    @EnvironmentObject var e: Editor
    @State private var group = TransitionKind.groups[0].0
    var body: some View {
        if case .joint(let id) = e.pick, let c = e.project.clips.first(where: { $0.id == id }) {
            VStack(spacing: 10) {
                Tabs(TransitionKind.groups.map(\.0), now: group, name: { $0 }) { group = $0 }
                WithSource { src in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            Swatch(name: "None", on: c.transition.kind == .none, act: { choose(id, .none) }) { NoneTile() }
                            ForEach(TransitionKind.groups.first { $0.0 == group }?.1 ?? [], id: \.self) { k in Swatch(name: k.name, on: c.transition.kind == k, act: { choose(id, k) }) { TransitionPreview(kind: k, source: src) } }
                        }.padding(.horizontal, 18)
                    }
                }.frame(height: 90)
                if c.transition.kind != .none {
                    Slide("Duration", c.transition.duration, 0.1...2, unit: "s") { v in e.live { Editor.change(id, in: &$0) { $0.transition.duration = v } } }.padding(.horizontal, 18)
                    HStack { Spacer(); Button("Apply to all") { e.edit { p in for i in p.clips.indices { p.clips[i].transition = c.transition } } }.font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.quiet) }.padding(.horizontal, 18)
                }
            }
        }
    }
    private func choose(_ id: UUID, _ v: TransitionKind) {
        e.edit { Editor.change(id, in: &$0) { $0.transition.kind = v } }
        if let p = e.project.layout.first(where: { $0.clip.id == id }), v != .none { e.seek(max(0, p.end - (p.out?.duration ?? 0) - 0.4)); e.play() }
    }
}

// MARK: colour
private struct AdjustPanel: View {
    @EnvironmentObject var e: Editor
    enum Mode: String, CaseIterable { case basic = "Basic", hsl = "HSL", curves = "Curves", lut = "LUT" }
    @State private var mode = Mode.basic
    var body: some View {
        VStack(spacing: 8) {
            HStack { Tabs(Mode.allCases, now: mode, name: \.rawValue) { mode = $0 }
                Button("Reset") { e.liveClip { if mode == .basic { $0.adjust = Adjust() } else if mode == .hsl { $0.pro.grade.hsl = Grade().hsl } else if mode == .curves { $0.pro.grade.curves = Grade().curves } else { $0.pro.grade.lut = nil } }; e.settle() }.font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.quiet).padding(.trailing, 18) }
            switch mode { case .basic: Basic(); case .hsl: Hsl(); case .curves: Curves(); case .lut: Luts() }
        }
    }
    private struct Basic: View {
        @EnvironmentObject var e: Editor
        @State private var now = 0
        private let all: [(String, String, WritableKeyPath<Adjust, Double>, ClosedRange<Double>)] = [("Brightness", "sun.max", \.brightness, -1...1), ("Contrast", "circle.lefthalf.filled", \.contrast, -1...1), ("Saturation", "drop.halffull", \.saturation, -1...1), ("Warmth", "thermometer.medium", \.warmth, -1...1), ("Shadows", "circle.bottomhalf.filled", \.shadows, -1...1), ("Highlights", "circle.tophalf.filled", \.highlights, -1...0), ("Sharpen", "triangle", \.sharpen, 0...1), ("Vignette", "circle.dotted.circle", \.vignette, 0...1)]
        var body: some View {
            if let c = e.clip {
                let a = all[now], v = c.adjust[keyPath: a.2]
                VStack(spacing: 6) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(all.indices, id: \.self) { i in
                                let x = c.adjust[keyPath: all[i].2]
                                Button { Haptic.select(); now = i } label: {
                                    ZStack {
                                        Circle().stroke(Theme.raised, lineWidth: 2.5)
                                        Circle().trim(from: 0, to: abs(x)).stroke(x < 0 ? Theme.quiet : Theme.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90)).scaleEffect(x: x < 0 ? -1 : 1)
                                        if i == now && x != 0 { Text("\(Int((x * 100).rounded()))").font(.system(size: 14, weight: .semibold).monospacedDigit()) } else { Image(systemName: all[i].1).font(.system(size: 17)) }
                                    }.foregroundStyle(i == now ? Theme.text : Theme.quiet).frame(width: 50, height: 50)
                                }.buttonStyle(Press()).accessibilityLabel(all[i].0).accessibilityValue("\(Int(x * 100))")
                            }
                        }.padding(.horizontal, 18).padding(.vertical, 4)
                    }
                    Text(a.0).font(.system(size: 13, weight: .medium)).padding(.top, 4)
                    Dial(value: v, range: a.3) { n in e.liveClip { $0.adjust[keyPath: a.2] = n } }.padding(.horizontal, 18)
                }
            }
        }
    }
    private struct Hsl: View {
        @EnvironmentObject var e: Editor
        @State private var now = 0
        var body: some View {
            if let c = e.clip, c.pro.grade.hsl.count == 8 {
                let v = c.pro.grade.hsl[now]
                VStack(spacing: 4) {
                    HStack { ForEach(0..<8, id: \.self) { i in
                        Button { Haptic.select(); now = i } label: { Circle().fill(Color(hue: HSL.hues[i] / 360, saturation: 0.78, brightness: 0.95)).frame(width: 25, height: 25).overlay { Circle().strokeBorder(now == i ? Color.white : .clear, lineWidth: 2).padding(-4) }.overlay(alignment: .bottom) { if c.pro.grade.hsl[i] != HSL() { Circle().fill(.white).frame(width: 4, height: 4).offset(y: 10) } }.frame(maxWidth: .infinity, minHeight: 40) }
                    } }.padding(.horizontal, 12)
                    VStack(spacing: 0) {
                        Slide("Hue", v.h * 100, -100...100, rest: 0) { x in e.liveClip { $0.pro.grade.hsl[now].h = x / 100 } }
                        Slide("Saturation", v.s * 100, -100...100, rest: 0) { x in e.liveClip { $0.pro.grade.hsl[now].s = x / 100 } }
                        Slide("Lightness", v.l * 100, -100...100, rest: 0) { x in e.liveClip { $0.pro.grade.hsl[now].l = x / 100 } }
                    }.padding(.horizontal, 18)
                }
            }
        }
    }
    private struct Curves: View {
        @EnvironmentObject var e: Editor
        @State private var ch = 0
        @State private var held: Int?
        private let tint = [Color.white, Color(red: 1, green: 0.36, blue: 0.33), Color(red: 0.32, green: 0.85, blue: 0.47), Color(red: 0.35, green: 0.56, blue: 1)]
        var body: some View {
            if let c = e.clip, c.pro.grade.curves.count == 4 {
                HStack(spacing: 14) {
                    VStack(spacing: 10) { ForEach(0..<4, id: \.self) { i in Button { Haptic.select(); ch = i } label: { Circle().fill(tint[i]).frame(width: 22, height: 22).overlay { Circle().strokeBorder(ch == i ? Color.white : .clear, lineWidth: 2).padding(-4) }.frame(width: 38, height: 34) }.accessibilityLabel(["RGB", "Red", "Green", "Blue"][i]) } }
                    GeometryReader { g in
                        let w = g.size.width, h = g.size.height, y = c.pro.grade.curves[ch]
                        ZStack {
                            Canvas { x, s in
                                for k in 0...4 { let p = s.width * Double(k) / 4, q = s.height * Double(k) / 4; x.fill(Path(CGRect(x: p, y: 0, width: 0.5, height: s.height)), with: .color(Theme.line)); x.fill(Path(CGRect(x: 0, y: q, width: s.width, height: 0.5)), with: .color(Theme.line)) }
                                for i in 0..<4 where i == ch || c.pro.grade.curves[i] != Grade.flat {
                                    var p = Path(); for n in 0...60 { let t = Double(n) / 60, q = CGPoint(x: t * s.width, y: (1 - ImageWork.tone(c.pro.grade.curves[i], t)) * s.height); n == 0 ? p.move(to: q) : p.addLine(to: q) }
                                    x.stroke(p, with: .color(tint[i].opacity(i == ch ? 1 : 0.35)), lineWidth: i == ch ? 2 : 1)
                                }
                            }
                            ForEach(0..<5, id: \.self) { i in Circle().fill(Theme.surface).overlay { Circle().strokeBorder(tint[ch], lineWidth: 2) }.frame(width: held == i ? 18 : 12, height: held == i ? 18 : 12).position(x: w * Double(i) / 4, y: (1 - y[i]) * h) }
                        }.contentShape(Rectangle().inset(by: -14)).gesture(DragGesture(minimumDistance: 0).onChanged { d in
                            if held == nil { held = min(4, max(0, Int((d.startLocation.x / w * 4).rounded()))); e.begin(); Haptic.snap() }
                            let k = held!, v = min(1, max(0, 1 - d.location.y / h)), n = ch
                            e.liveClip { $0.pro.grade.curves[n][k] = v }
                        }.onEnded { _ in held = nil; e.settle() })
                    }.background(Theme.base).padding(.vertical, 8).padding(.trailing, 14)
                }.padding(.leading, 12).padding(.bottom, 10)
            }
        }
    }
    private struct Luts: View {
        @EnvironmentObject var e: Editor
        @State private var files = false
        var body: some View {
            VStack(spacing: 14) {
                if let g = e.clip?.pro.grade, g.lut != nil { Slide("Intensity", g.lutAmount, 0...1, percent: true) { v in e.liveClip { $0.pro.grade.lutAmount = v } } }
                Button(e.clip?.pro.grade.lut == nil ? "Import .cube" : "Replace LUT") { files = true }.buttonStyle(BigButton(fill: Theme.raised, ink: Theme.text))
                Text(L("Lightroom, DaVinci Resolve හෝ Premiere වලින් හදපු .cube color LUT එකක් පාවිච්චි කරන්න", "Use a .cube colour table made in DaVinci Resolve, Premiere or another program")).font(.system(size: 12)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center)
            }.padding(.horizontal, 18).padding(.top, 10)
            .fileImporter(isPresented: $files, allowedContentTypes: [UTType(filenameExtension: "cube") ?? .data, .data]) { r in
                guard case .success(let u) = r else { return }
                let ok = u.startAccessingSecurityScopedResource(); defer { if ok { u.stopAccessingSecurityScopedResource() } }
                e.importLut(u)
            }
        }
    }
}

// MARK: speed
private struct SpeedPanel: View {
    @EnvironmentObject var e: Editor
    @State private var curve = false
    @State private var held: Int?
    private let presets: [(String, [Double])] = [("Montage", [1, 1, 4, 4, 0.5, 0.5, 4, 1]), ("Hero", [3, 3, 0.4, 0.4, 0.4, 3, 3]), ("Bullet", [5, 5, 0.4, 0.4, 5, 5]), ("Jump", [0.5, 0.5, 5, 5, 0.5, 0.5]), ("Ramp in", [6, 4, 2, 1, 1]), ("Ramp out", [1, 1, 2, 4, 6]), ("Custom", [1, 1, 1, 1, 1])]
    var body: some View {
        if let c = e.clip {
            VStack(spacing: 8) {
                HStack { Tabs([false, true], now: curve, name: { $0 ? "Curve" : "Normal" }) { curve = $0 }; Spacer(); Text("\(String(format: "%.1f", c.sourceDuration))s → \(String(format: "%.1f", c.duration))s").font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(Theme.quiet).padding(.trailing, 18) }
                if curve {
                    ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) {
                        chip("None", [], c)
                        ForEach(presets, id: \.0) { chip($0.0, $0.1, c) }
                    }.padding(.horizontal, 18) }.frame(height: 62)
                    graph(c)
                } else {
                    Text(String(format: "%.2f", c.speed) + "x").font(.system(size: 34, weight: .semibold).monospacedDigit()).padding(.top, 10)
                    Dial(value: log10(c.speed), range: -1...1) { v in e.liveClip { x in x.speed = pow(10, v); let d = x.duration; x.keys.removeAll { k in k.t > d } } }.padding(.horizontal, 18)
                    HStack { ForEach([0.25, 0.5, 1, 2, 4, 8], id: \.self) { s in Button { Haptic.select(); e.liveClip { $0.speed = s }; e.settle() } label: { Text(s < 1 ? String(format: "%.2g", s) + "x" : "\(Int(s))x").font(.system(size: 13, weight: .medium)).frame(maxWidth: .infinity, minHeight: 34).foregroundStyle(abs(c.speed - s) < 0.001 ? Theme.ink : Theme.text).background(abs(c.speed - s) < 0.001 ? Color.white : Theme.raised, in: Capsule()) } } }.padding(.horizontal, 18).padding(.top, 8)
                }
            }.onAppear { curve = !c.curve.isEmpty }
        }
    }
    private func chip(_ n: String, _ v: [Double], _ c: Clip) -> some View {
        Button { Haptic.select(); e.liveClip { $0.curve = v }; e.settle() } label: {
            VStack(spacing: 4) { Line(v: v).stroke(c.curve == v ? Theme.ink : Color.white, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)).frame(width: 40, height: 20); Text(n).font(.system(size: 10.5, weight: .medium)) }
                .frame(width: 68, height: 56).foregroundStyle(c.curve == v ? Theme.ink : Theme.text).background(c.curve == v ? Color.white : Theme.raised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }.buttonStyle(Press())
    }
    /// 0.1x at the bottom, 1x in the middle, 10x at the top.
    private func graph(_ c: Clip) -> some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, v = c.curve
            ZStack {
                Canvas { x, s in
                    for k in 1...3 { x.fill(Path(CGRect(x: 0, y: s.height * Double(k) / 4, width: s.width, height: 0.5)), with: .color(.white.opacity(k == 2 ? 0.25 : 0.08))) }
                    x.draw(Text("10x").font(.system(size: 9)).foregroundColor(Theme.quiet), at: CGPoint(x: 6, y: 9), anchor: .leading); x.draw(Text("0.1x").font(.system(size: 9)).foregroundColor(Theme.quiet), at: CGPoint(x: 6, y: s.height - 9), anchor: .leading)
                }
                if v.count > 1 {
                    Line(v: v, full: true).stroke(Theme.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    ForEach(v.indices, id: \.self) { i in Circle().fill(.white).frame(width: held == i ? 18 : 12, height: held == i ? 18 : 12).position(x: w * Double(i) / Double(v.count - 1), y: h * (0.5 - log10(v[i]) / 2)) }
                    if let k = held, v.indices.contains(k) { Text(String(format: "%.1fx", v[k])).font(.system(size: 12, weight: .semibold).monospacedDigit()).padding(.horizontal, 8).padding(.vertical, 3).background(Theme.raised, in: Capsule()).position(x: w / 2, y: 14) }
                } else { Text(L("Preset එකක් හෝ Custom තෝරලා points අදින්න", "Choose a preset or Custom, then drag the points")).font(.system(size: 12)).foregroundStyle(Theme.quiet) }
            }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0).onChanged { d in
                guard v.count > 1 else { return }
                if held == nil { held = min(v.count - 1, max(0, Int((d.startLocation.x / w * Double(v.count - 1)).rounded()))); e.begin(); Haptic.snap() }
                let k = held!; var s = pow(10, (0.5 - min(1, max(0, d.location.y / h))) * 2); if abs(log10(s)) < 0.04 { s = 1 }
                e.liveClip { if $0.curve.indices.contains(k) { $0.curve[k] = s } }
            }.onEnded { _ in held = nil; e.settle() })
        }.background(Theme.base, in: RoundedRectangle(cornerRadius: 9, style: .continuous)).padding(.horizontal, 18).padding(.bottom, 12)
    }
    private struct Line: Shape {
        let v: [Double]; var full = false
        func path(in r: CGRect) -> Path {
            var p = Path(); let v = v.count > 1 ? v : [1, 1]
            for (i, s) in v.enumerated() { let q = CGPoint(x: r.minX + r.width * Double(i) / Double(v.count - 1), y: r.midY - r.height * 0.5 * log10(s) / (full ? 1 : 0.85)); i == 0 ? p.move(to: q) : p.addLine(to: q) }
            return p
        }
    }
}

// MARK: picture tools
private struct PlacePanel: View {
    @EnvironmentObject var e: Editor
    var body: some View {
        if let p = e.pose {
            VStack(spacing: 2) {
                Slide("Scale", p.scale * 100, 10...400, rest: 100) { v in var q = p; q.scale = v / 100; e.setPose(q) }
                Slide("Rotation", p.rotation, -180...180, unit: "°", rest: 0) { v in var q = p; q.rotation = v; e.setPose(q) }
                Slide("Opacity", p.opacity, 0...1, percent: true, rest: 1) { v in var q = p; q.opacity = v; e.setPose(q) }
                HStack(spacing: 8) {
                    if let c = e.clip { small(c.fill ? "Fit" : "Fill", c.fill ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") { e.liveClip { $0.fill.toggle() }; e.settle() } }
                    small("Reset", "arrow.counterclockwise") { e.setPose(Pose()); e.settle() }
                    if let k = here { Menu { ForEach(Ease.allCases, id: \.self) { x in Button(x.name) { setEase(x) } } } label: { Label((k.ease ?? .smooth).name, systemImage: "point.topleft.down.to.point.bottomright.curvepath").font(.system(size: 13, weight: .medium)).padding(.horizontal, 13).frame(height: 34).background(Theme.raised, in: Capsule()) } }
                    Spacer()
                }.padding(.top, 4)
            }.padding(.horizontal, 18)
        }
    }
    private func small(_ n: String, _ i: String, _ a: @escaping () -> Void) -> some View { Button(action: a) { Label(n, systemImage: i).font(.system(size: 13, weight: .medium)).padding(.horizontal, 13).frame(height: 34).background(Theme.raised, in: Capsule()) }.buttonStyle(Press()) }
    private var here: Key? {
        if let c = e.clip { let l = e.clock.t - e.start(of: c.id); return c.keys.first { abs($0.t - l) < 0.05 } }
        if let t = e.text { let l = e.clock.t - t.start; return t.keys.first { abs($0.t - l) < 0.05 } }
        return nil
    }
    private func setEase(_ x: Ease) {
        guard let k = here else { return }
        if e.clip != nil { e.liveClip { c in if let i = c.keys.firstIndex(where: { $0.t == k.t }) { c.keys[i].ease = x } } } else { e.liveText { c in if let i = c.keys.firstIndex(where: { $0.t == k.t }) { c.keys[i].ease = x } } }
        e.settle()
    }
}

private struct MaskPanel: View {
    @EnvironmentObject var e: Editor
    var body: some View {
        if let c = e.clip {
            VStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 10) { ForEach(MaskShape.allCases, id: \.self) { m in
                    Swatch(name: m.name, on: c.pro.mask.shape == m, act: { e.liveClip { $0.pro.mask.shape = m }; e.settle() }, size: CGSize(width: 54, height: 48)) { ZStack { Theme.raised; Image(systemName: m.icon).font(.system(size: 19)) } }
                } }.padding(.horizontal, 18) }.frame(height: 72)
                if c.pro.mask.shape != .none {
                    VStack(spacing: 0) {
                        Slide("Feather", c.pro.mask.feather, 0...1, percent: true) { v in e.liveClip { $0.pro.mask.feather = v } }
                        if c.pro.mask.shape == .rect { Slide("Corners", c.pro.mask.round, 0...1, percent: true) { v in e.liveClip { $0.pro.mask.round = v } } }
                        else { Toggle("Invert", isOn: Binding(get: { c.pro.mask.inverted }, set: { v in e.liveClip { $0.pro.mask.inverted = v }; e.settle() })).font(.system(size: 13)).foregroundStyle(Theme.quiet).tint(Theme.accent).frame(height: 40) }
                    }.padding(.horizontal, 18)
                } else { Text(L("හැඩයක් තෝරලා, preview එක උඩ ඇදලා තැන සහ ප්‍රමාණය හදන්න", "Choose a shape, then drag and pinch it on the preview")).font(.system(size: 12)).foregroundStyle(Theme.quiet).padding(.top, 8) }
            }
        }
    }
}

private struct CutoutPanel: View {
    @EnvironmentObject var e: Editor
    var body: some View {
        if let c = e.clip {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Swatch(name: "Off", on: !c.cutout, act: { set(false) }, size: CGSize(width: 84, height: 60)) { ZStack { Theme.raised; Image(systemName: "person.fill.viewfinder").font(.system(size: 22)) } }
                    Swatch(name: "Remove background", on: c.cutout, act: { set(true) }, size: CGSize(width: 130, height: 60)) { ZStack { Theme.raised; Image(systemName: "person.crop.rectangle.badge.plus").font(.system(size: 22)) } }
                    Spacer()
                }
                Text(L("AI එක ෆෝන් එකේම වැඩ කරනවා. වීඩියෝ එක upload වෙන්නේ නැහැ.", "The AI runs on your iPhone. The video isn't uploaded.")).font(.system(size: 12)).foregroundStyle(Theme.quiet)
            }.padding(.horizontal, 18).padding(.top, 6)
        }
    }
    private func set(_ v: Bool) { e.liveClip { $0.cutout = v }; e.settle() }
}
private struct ChromaPanel: View {
    @EnvironmentObject var e: Editor
    var body: some View {
        if let c = e.clip {
            VStack(spacing: 2) {
                HStack(spacing: 14) {
                    dot(nil, Theme.raised, c); dot(120, .green, c); dot(220, .blue, c); dot(0, .red, c)
                    if let k = c.chroma { Slide("", k.hue, 0...359, unit: "°") { v in e.liveClip { $0.chroma?.hue = v } } } else { Spacer() }
                }.frame(height: 48)
                if let k = c.chroma {
                    Slide("Strength", k.tolerance, 0.05...0.8, percent: true) { v in e.liveClip { $0.chroma?.tolerance = v } }
                    Slide("Edge", k.softness, 0.02...0.4, percent: true) { v in e.liveClip { $0.chroma?.softness = v } }
                } else { Text(L("Green screen එකේ පාට තෝරන්න", "Choose the colour of your screen")).font(.system(size: 12)).foregroundStyle(Theme.quiet).padding(.top, 14) }
            }.padding(.horizontal, 18)
        }
    }
    private func dot(_ h: Double?, _ col: Color, _ c: Clip) -> some View {
        Button { Haptic.select(); e.liveClip { if let h { var k = $0.chroma ?? Chroma(); k.hue = h; $0.chroma = k } else { $0.chroma = nil } }; e.settle() } label: { ZStack { Circle().fill(col); if h == nil { Image(systemName: "nosign").font(.system(size: 14)) } }.frame(width: 30, height: 30).overlay { Circle().strokeBorder(c.chroma?.hue == h ? Color.white : .clear, lineWidth: 2).padding(-4) } }
    }
}

private struct CanvasPanel: View {
    @EnvironmentObject var e: Editor
    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                ForEach(Aspect.allCases, id: \.self) { a in
                    let on = e.project.aspect == a, k = 24 / max(a.size.width, a.size.height)
                    Button { Haptic.select(); e.edit { $0.aspect = a } } label: {
                        VStack(spacing: 7) { RoundedRectangle(cornerRadius: 2.5).strokeBorder(lineWidth: 1.6).frame(width: a.size.width * k, height: a.size.height * k).frame(height: 24); Text(a.rawValue).font(.system(size: 12, weight: .medium).monospacedDigit()) }
                            .frame(maxWidth: .infinity, minHeight: 62).foregroundStyle(on ? Theme.ink : Theme.text).background(on ? Color.white : Theme.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }.buttonStyle(Press())
                }
            }.padding(.horizontal, 18)
            if !e.project.clips.isEmpty { Button { e.reframe(all: true) } label: { Label(L("මනුස්සයා මැදට ගන්න (Auto reframe)", "Auto reframe all clips"), systemImage: "person.crop.rectangle.stack").font(.system(size: 13, weight: .medium)).frame(maxWidth: .infinity, minHeight: 40).background(Theme.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous)) }.buttonStyle(Press()).padding(.horizontal, 18) }
            HStack(spacing: 0) {
                Button { Haptic.select(); e.edit { $0.background = $0.background == "blur" ? "000000" : "blur" } } label: { Text("Blur").font(.system(size: 13, weight: .medium)).padding(.horizontal, 14).frame(height: 32).foregroundStyle(e.project.background == "blur" ? Theme.ink : Theme.text).background(e.project.background == "blur" ? Color.white : Theme.raised, in: Capsule()) }.padding(.leading, 18)
                Swatches(now: e.project.background == "blur" ? "-" : e.project.background, none: false) { c in e.edit { $0.background = c } }
            }
        }.padding(.top, 4)
    }
}

// MARK: text
private struct WordsPanel: View {
    @EnvironmentObject var e: Editor
    @FocusState private var typing: Bool
    var body: some View {
        if let t = e.text {
            VStack(spacing: 12) {
                TextField(L("මෙතන type කරන්න", "Type here"), text: Binding(get: { t.text }, set: { v in e.liveText { $0.text = v; Captions.retime(&$0) } }), axis: .vertical).font(.system(size: 16)).lineLimit(1...3).focused($typing)
                    .padding(.horizontal, 14).padding(.vertical, 12).background(Theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous)).padding(.horizontal, 18).accessibilityIdentifier("words")
                    .submitLabel(.return)
                if !e.typing { FontRow(); PresetStrip(now: t.style) { apply($0) } }
            }.onChange(of: typing) { _, v in e.typing = v; if v { e.pause(); if e.clock.t < t.start + 0.45 || e.clock.t >= t.end - 0.25 { e.seek(t.start + min(0.6, t.duration / 2)) } } }.onDisappear { e.typing = false }
            .onAppear { if t.text == L("ඔයාගේ text එක", "Your text") { typing = true } }
        }
    }
    private func apply(_ s: TextStyle) { e.liveText { var n = s; if $0.words.isEmpty { n.words = .none }; $0.style = n }; e.settle() }
}
private struct FontRow: View {
    @EnvironmentObject var e: Editor
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { ForEach(TextDrawing.fonts, id: \.id) { f in
            let on = e.text?.style.font == f.id
            Button { Haptic.select(); e.liveText { $0.style.font = f.id }; e.settle() } label: { Text(f.name).font(.custom(f.id, size: 18)).padding(.horizontal, 15).frame(height: 40).foregroundStyle(on ? Theme.ink : Theme.text).background(on ? Color.white : Theme.raised, in: RoundedRectangle(cornerRadius: 9, style: .continuous)) }.buttonStyle(Press())
        } }.padding(.horizontal, 18) }.frame(height: 42)
    }
}
private struct PresetStrip: View {
    let now: TextStyle?; var group: Int?; let set: (TextStyle) -> Void
    init(now: TextStyle?, group: Int? = nil, set: @escaping (TextStyle) -> Void) { self.now = now; self.group = group; self.set = set }
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 10) { ForEach(Captions.styles.filter { group == nil || $0.group == group }) { p in
            Swatch(name: p.id, on: now == p.style, act: { set(p.style) }, size: CGSize(width: 104, height: 58)) { TextPreview(style: p.style, text: "අපේ කතාව", id: p.id) }
        } }.padding(.horizontal, 18) }.frame(height: 82)
    }
}
private struct StylePanel: View {
    @EnvironmentObject var e: Editor
    enum Mode: String, CaseIterable { case presets = "Presets", font = "Font", colour = "Colour", effect = "Effects", move = "Animation" }
    @State private var mode = Mode.presets
    @State private var out = false
    var body: some View {
        if let t = e.text {
            VStack(spacing: 8) {
                Tabs(Mode.allCases, now: mode, name: \.rawValue) { mode = $0 }
                ScrollView { VStack(spacing: 8) {
                    switch mode {
                    case .presets:
                        PresetStrip(now: t.style, group: 1, set: apply)
                        PresetStrip(now: t.style, group: 0, set: apply)
                    case .font:
                        FontRow()
                        VStack(spacing: 0) {
                            Slide("Size", t.style.size, 24...260) { v in e.liveText { $0.style.size = v } }
                            Slide("Spacing", t.style.extra.tracking, 0...1, percent: true) { v in e.liveText { $0.style.extra.tracking = v } }
                            Slide("Line height", t.style.extra.leading, 0...1, percent: true) { v in e.liveText { $0.style.extra.leading = v } }
                        }.padding(.horizontal, 18)
                        Strip([0, 1, 2], now: t.style.align, name: { ["Left", "Centre", "Right"][$0] }) { v in e.liveText { $0.style.align = v }; e.settle() }
                    case .colour:
                        colour("Text", t.style.color, false) { $0.style.color = $1 }
                        colour(t.style.extra.glow > 0.01 ? "Glow" : "Gradient", t.style.extra.second, true) { $0.style.extra.second = $1 }
                        colour("Background", t.style.background, true) { $0.style.background = $1 }
                        if !t.words.isEmpty { colour("Spoken word", t.style.spoken, false) { $0.style.spoken = $1 } }
                    case .effect:
                        VStack(spacing: 0) {
                            Slide("Outline", t.style.strokeWidth, 0...1, percent: true) { v in e.liveText { $0.style.strokeWidth = v } }
                            Slide("Glow", t.style.extra.glow, 0...1, percent: true) { v in e.liveText { $0.style.extra.glow = v } }
                            Toggle("Shadow", isOn: Binding(get: { t.style.shadow }, set: { v in e.liveText { $0.style.shadow = v }; e.settle() })).font(.system(size: 13)).foregroundStyle(Theme.quiet).tint(Theme.accent).frame(height: 40)
                        }.padding(.horizontal, 18)
                        colour("Outline colour", t.style.stroke, false) { $0.style.stroke = $1 }
                    case .move:
                        Strip([false, true], now: out, name: { $0 ? "Out" : "In" }) { out = $0 }
                        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 10) { ForEach(TextAnim.allCases.filter { !out || ![.typewriter, .wave, .flicker].contains($0) }, id: \.self) { a in
                            let on = out ? (t.style.extra.out ?? .none) == a : t.style.anim == a
                            Swatch(name: a.name, on: on, act: { e.liveText { if out { $0.style.extra.out = a == .none ? nil : a } else { $0.style.anim = a } }; e.settle(); e.seek(out ? max(t.start, t.end - 0.8) : t.start); e.play() }, size: CGSize(width: 92, height: 52)) { TextPreview(style: sample(a), text: "අකුරු", id: "an\(out)") }
                        } }.padding(.horizontal, 18) }.frame(height: 76)
                        if !out { Strip(LoopAnim.choices, now: .some(t.style.extra.loop), name: LoopAnim.label) { (v: LoopAnim?) in e.liveText { $0.style.extra.loop = v }; e.settle(); e.seek(t.start); e.play() } }
                        if !t.words.isEmpty { Strip(WordStyle.allCases, now: t.style.words, name: \.name) { v in e.liveText { $0.style.words = v }; e.settle() } }
                    }
                    if t.isCaption { Button("Apply to all captions") { e.edit { p in for i in p.texts.indices where p.texts[i].isCaption { p.texts[i].style = t.style; p.texts[i].pose = t.pose } }; e.note = L("Captions ඔක්කොටම දැම්මා", "Applied to every caption") }.font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accent).frame(height: 36) }
                }.padding(.bottom, 10) }
            }
        }
    }
    private func sample(_ a: TextAnim) -> TextStyle { var s = TextStyle(); s.font = "SCRound"; s.size = 90; if out { s.extra.out = a == .none ? nil : a } else { s.anim = a }; return s }
    private func apply(_ s: TextStyle) { e.liveText { var n = s; if $0.words.isEmpty { n.words = .none }; $0.style = n }; e.settle() }
    private func colour(_ n: String, _ now: String, _ none: Bool, _ set: @escaping (inout TextItem, String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) { Text(n).font(.system(size: 12)).foregroundStyle(Theme.quiet).padding(.leading, 18); Swatches(now: now, none: none) { c in e.liveText { set(&$0, c) }; e.settle() } }
    }
}

private struct CaptionPanel: View {
    @EnvironmentObject var e: Editor
    let list: () -> Void, close: () -> Void
    @AppStorage("captionLanguage") private var lang = Captions.Language.si
    @AppStorage("captionPreset") private var preset = "Focus"
    @AppStorage("captionWords") private var perLine = 3
    @State private var voiceOnly = false
    @State private var job: Task<Void, Never>?
    @State private var done = 0.0
    var body: some View {
        Group {
            if job != nil {
                VStack(spacing: 18) {
                    ZStack { Circle().stroke(Theme.raised, lineWidth: 4); Circle().trim(from: 0, to: max(0.03, done)).stroke(Theme.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90)); Image(systemName: "waveform").font(.system(size: 20)).symbolEffect(.variableColor.iterative) }.frame(width: 64, height: 64)
                    Text(L("කතාව text වලට හැරෙනවා…", "Turning speech into text…")).font(.system(size: 14))
                    Button(L("නවත්තන්න", "Cancel")) { job?.cancel(); job = nil }.font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.quiet)
                }.padding(.top, 24)
            } else {
                VStack(spacing: 10) {
                    HStack(spacing: 0) {
                        Strip(Captions.Language.allCases, now: lang, name: \.name) { lang = $0 }
                        Menu { ForEach(1...6, id: \.self) { n in Button(L("වචන \(n)", "\(n) words")) { perLine = n } } } label: { HStack(spacing: 5) { Text(L("වචන \(perLine)", "\(perLine) words")); Image(systemName: "chevron.up.chevron.down").font(.system(size: 10)) }.font(.system(size: 13, weight: .medium)).padding(.horizontal, 13).frame(height: 34).background(Theme.raised, in: Capsule()) }.padding(.trailing, 18)
                    }
                    PresetStrip(now: style) { s in preset = Captions.styles.first { $0.style == s }?.id ?? "Focus" }
                    VStack(spacing: 8) {
                        if e.project.audios.contains(where: { $0.name != Voice.name }) { Toggle(L("සින්දු ignore කරන්න", "Ignore music"), isOn: $voiceOnly).font(.system(size: 13)).foregroundStyle(Theme.quiet).tint(Theme.accent).onAppear { voiceOnly = true } }
                        HStack(spacing: 8) {
                            if e.project.texts.contains(where: \.isCaption) { Button("Edit all") { list() }.buttonStyle(BigButton(fill: Theme.raised, ink: Theme.text)).accessibilityIdentifier("editCaptions") }
                            Button(L("Captions හදන්න", "Generate captions")) { make() }.buttonStyle(BigButton()).accessibilityIdentifier("makeCaptions")
                        }
                        Text(L("සද්දය විතරක් AI සේවාවකට යනවා. වීඩියෝ එක යන්නේ නැහැ.", "Only the sound is sent to an AI service, never the video.")).font(.system(size: 11)).foregroundStyle(Theme.quiet)
                    }.padding(.horizontal, 18)
                }
            }
        }.frame(maxWidth: .infinity).onDisappear { job?.cancel() }
    }
    private var style: TextStyle { (Captions.styles.first { $0.id == preset } ?? Captions.styles[0]).style }
    private func make() {
        e.pause(); done = 0
        let p = e.project, st = style
        job = Task {
            defer { job = nil }
            do { let t = try await Captions.make(p, language: lang, style: st, perLine: perLine, voiceOnly: voiceOnly) { v in Task { @MainActor in done = v } }
                guard !Task.isCancelled else { return }
                e.setCaptions(t); close(); e.note = L("Captions \(t.count)ක් හැදුවා. වැරදි වචන තියෙනවද බලන්න.", "Made \(t.count) captions. Check them for wrong words."); list() } catch is CancellationError {} catch { e.problem = error.localizedDescription }
        }
    }
}

// MARK: sound
@MainActor private final class Listener: ObservableObject {
    @Published var now: String?
    private var p: AVAudioPlayer?
    func toggle(_ id: String, _ u: URL) {
        if now == id { stop(); return }
        try? AVAudioSession.sharedInstance().setCategory(.playback); p = try? AVAudioPlayer(contentsOf: u); p?.play(); now = id
        let q = p; Task { try? await Task.sleep(nanoseconds: UInt64((q?.duration ?? 0) * 1e9)); if self.p === q { self.now = nil } }
    }
    func stop() { p?.stop(); p = nil; now = nil }
}
private struct SoundRow: View {
    let name: String, detail: String, on: Bool, play: () -> Void, add: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Button(action: play) { Image(systemName: on ? "pause.fill" : "play.fill").font(.system(size: 13)).frame(width: 38, height: 38).background(Theme.raised, in: RoundedRectangle(cornerRadius: 9, style: .continuous)) }.buttonStyle(Press()).accessibilityLabel(L("අහන්න", "Listen"))
            VStack(alignment: .leading, spacing: 2) { Text(name).font(.system(size: 14, weight: .medium)); if !detail.isEmpty { Text(detail).font(.system(size: 12)).foregroundStyle(Theme.quiet) } }
            Spacer()
            Button(action: add) { Image(systemName: "plus").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).frame(width: 32, height: 32).background(.white, in: Circle()) }.buttonStyle(Press()).accessibilityLabel(L("එකතු කරන්න", "Add"))
        }.frame(height: 50)
    }
}
private struct MusicPanel: View {
    @EnvironmentObject var e: Editor
    let close: () -> Void
    @StateObject private var ear = Listener()
    @State private var files = false
    @State private var video = false
    @State private var item: PhotosPickerItem?
    @State private var fetching: String?
    @StateObject private var library = LibraryStore()
    var body: some View {
        ScrollView { LazyVStack(spacing: 4) {
            HStack(spacing: 8) { source("From Files", "folder") { files = true }; source("From a video", "film") { video = true } }.padding(.bottom, 4)
            ForEach(Music.all) { m in SoundRow(name: m.en, detail: "\(Int(m.bpm)) BPM", on: ear.now == m.id, play: { if let u = Music.url(m.id) { e.pause(); ear.toggle(m.id, u) } }) { if let u = Music.url(m.id) { Task { await bringIn(u, m.en) } } } }
            ForEach(Library.shared.moods, id: \.0) { mood, songs in
                Text(mood).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.quiet).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
                ForEach(songs) { m in online(m) }
            }
            if library.loading { ProgressView().tint(.white).padding() } else if library.failed { Text(L("Online music ගන්න බැරි වුණා. Internet බලන්න.", "The online music couldn't be loaded. Check your connection.")).font(.system(size: 12)).foregroundStyle(Theme.quiet).padding(.vertical, 10) }
        }.padding(.horizontal, 18).padding(.bottom, 12) }
        .onDisappear { ear.stop() }.task { await library.load() }
        .fileImporter(isPresented: $files, allowedContentTypes: [.audio]) { r in
            guard case .success(let u) = r else { return }
            Task { let ok = u.startAccessingSecurityScopedResource(); defer { if ok { u.stopAccessingSecurityScopedResource() } }; await bringIn(u, u.deletingPathExtension().lastPathComponent) }
        }
        .photosPicker(isPresented: $video, selection: $item, matching: .videos)
        .onChange(of: item) { _, i in
            guard let i else { return }
            Task { defer { item = nil }; guard let f = try? await i.loadTransferable(type: PickedFile.self) else { e.problem = Store.ImportError.unreadable.localizedDescription; return }; defer { f.discard() }; await bringIn(f.url, L("වීඩියෝ සද්දය", "Video sound")) }
        }
    }
    private func online(_ m: Loop) -> some View { SoundRow(name: m.en, detail: fetching == m.id ? L("Download වෙනවා…", "Downloading…") : "\(Int(m.bpm)) BPM", on: ear.now == m.id, play: { get(m) { u in e.pause(); ear.toggle(m.id, u) } }) { get(m) { u in Task { await bringIn(u, m.en) } } } }
    private func get(_ m: Loop, _ f: @escaping (URL) -> Void) { fetching = m.id; Task { defer { fetching = nil }; do { f(try await Library.shared.track(m.id)) } catch { e.problem = error.localizedDescription } } }
    private func source(_ n: String, _ i: String, _ a: @escaping () -> Void) -> some View { Button(action: a) { Label(n, systemImage: i).font(.system(size: 13, weight: .medium)).frame(maxWidth: .infinity, minHeight: 42).background(Theme.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous)) }.buttonStyle(Press()) }
    private func bringIn(_ u: URL, _ n: String) async { ear.stop(); do { e.addAudio(try await Store.importAudio(u, name: n, into: e.project.id)); close() } catch { e.problem = error.localizedDescription } }
}
private struct SfxPanel: View {
    @EnvironmentObject var e: Editor
    let close: () -> Void
    @StateObject private var ear = Listener()
    static let all = [("whoosh", "Whoosh"), ("swipe", "Swipe"), ("deep-whoosh", "Deep whoosh"), ("impact", "Impact"), ("riser", "Riser"), ("pop", "Pop"), ("click", "Click"), ("shutter", "Camera shutter"), ("ding", "Ding"), ("glitch", "Glitch"), ("heartbeat", "Heartbeat"), ("shimmer", "Shimmer")]
    var body: some View {
        ScrollView { VStack(spacing: 4) { ForEach(SfxPanel.all, id: \.0) { id, n in
            let u = Bundle.main.url(forResource: "sfx-" + id, withExtension: "m4a")
            SoundRow(name: n, detail: "", on: ear.now == id, play: { if let u { e.pause(); ear.toggle(id, u) } }) { if let u { Task { ear.stop(); do { e.addAudio(try await Store.importAudio(u, name: n, into: e.project.id)); close() } catch { e.problem = error.localizedDescription } } } }
        } }.padding(.horizontal, 18).padding(.bottom, 12) }.onDisappear { ear.stop() }
    }
}
