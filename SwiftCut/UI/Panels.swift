import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// The options for one tool. They replace the toolbar, so the picture stays in view while they change it.
struct PanelView: View {
    @EnvironmentObject var e: Editor
    let panel: Panel, close: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            HStack { Text(title).font(.subheadline.weight(.semibold)); Spacer(); Button(action: close) { Image(systemName: "checkmark").font(.headline).foregroundStyle(Theme.head).frame(width: 44, height: 40) }.accessibilityLabel(L("හරි", "Done")).accessibilityIdentifier("done") }.padding(.leading, 16).padding(.trailing, 6)
            ScrollView { content.padding(.horizontal, 16).padding(.bottom, 14) }.scrollBounceBehavior(.basedOnSize)
        }.frame(height: tall ? 262 : 190)
    }
    private var tall: Bool { [.adjust, .style, .captions, .words, .music, .cutout].contains(panel) }
    private var title: String {
        switch panel {
        case .speed: return L("වේගය", "Speed"); case .volume: return L("සද්දය", "Volume"); case .look: return "Filters"; case .adjust: return L("පාට හදන්න", "Adjust")
        case .fx: return "Effects"; case .cutout: return L("Background අයින් කරන්න", "Remove background"); case .blend: return "Blend"; case .place: return L("තැන සහ ප්‍රමාණය", "Position and size")
        case .transition: return "Transition"; case .canvas: return "Canvas"; case .words: return L("වචන", "Text"); case .style: return L("Text style", "Text style"); case .wordAnim: return L("Text animation", "Text animation")
        case .captions: return L("Auto captions", "Auto captions"); case .music: return L("සින්දු සහ සද්ද", "Music and sound"); case .fade: return "Fade"
        }
    }
    @ViewBuilder private var content: some View {
        switch panel {
        case .speed: SpeedPanel()
        case .volume:
            if let c = e.clip { Slide(L("සද්දය", "Volume"), c.volume, 0...2, percent: true) { v in e.liveClip { $0.volume = v } } }
            if let a = e.audio { Slide(L("සද්දය", "Volume"), a.volume, 0...2, percent: true) { v in e.liveAudio { $0.volume = v } } }
        case .fade:
            if let a = e.audio {
                Slide(L("මුල", "In"), a.fadeIn, 0...5, unit: "s") { v in e.liveAudio { $0.fadeIn = v } }
                Slide(L("අග", "Out"), a.fadeOut, 0...5, unit: "s") { v in e.liveAudio { $0.fadeOut = v } }
            }
        case .look:
            if let c = e.clip {
                LookStrip(clip: c)
                if c.look != .none { Slide(L("ප්‍රමාණය", "Amount"), c.lookAmount, 0...1, percent: true) { v in e.liveClip { $0.lookAmount = v } } }
            }
        case .adjust: AdjustPanel()
        case .fx: Chips(all: Fx.allCases, now: e.clip?.fx, name: \.name) { v in e.liveClip { $0.fx = v }; e.settle() }
        case .blend:
            Chips(all: Blend.allCases, now: e.clip?.blend, name: \.name) { v in e.liveClip { $0.blend = v }; e.settle() }
            place(opacityOnly: true)
        case .cutout: CutoutPanel()
        case .place: place(opacityOnly: false)
        case .transition: TransitionPanel()
        case .canvas: CanvasPanel()
        case .words: WordsPanel()
        case .style: StylePanel()
        case .wordAnim:
            if let t = e.text {
                Chips(all: TextAnim.allCases, now: t.style.anim, name: \.name) { v in e.liveText { $0.style.anim = v }; e.settle() }
                if !t.words.isEmpty {
                    Text(L("කියන වචනය", "Spoken word")).font(.caption).foregroundStyle(Theme.quiet).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                    Chips(all: WordStyle.allCases, now: t.style.words, name: \.name) { v in e.liveText { $0.style.words = v }; e.settle() }
                }
            }
        case .captions: CaptionPanel(close: close)
        case .music: MusicPanel(close: close)
        }
    }
    @ViewBuilder private func place(opacityOnly: Bool) -> some View {
        if let p = e.pose {
            if !opacityOnly {
                Slide(L("ප්‍රමාණය", "Size"), p.scale, 0.1...4, percent: true) { v in var q = p; q.scale = v; e.setPose(q) }
                Slide(L("කැරකීම", "Rotation"), p.rotation, -180...180, unit: "°") { v in var q = p; q.rotation = v; e.setPose(q) }
            }
            Slide(L("පෙනීම", "Opacity"), p.opacity, 0...1, percent: true) { v in var q = p; q.opacity = v; e.setPose(q) }
            if !opacityOnly {
                HStack {
                    if let c = e.clip { Toggle(L("තිරේ පුරවන්න", "Fill the screen"), isOn: Binding(get: { c.fill }, set: { v in e.liveClip { $0.fill = v }; e.settle() })).font(.subheadline).tint(Theme.head).fixedSize() }
                    Spacer()
                    Button(L("මුල් තැනට", "Reset")) { e.setPose(Pose()); e.settle() }.font(.subheadline).foregroundStyle(Theme.head)
                }
            }
        }
    }
}

struct Slide: View {
    @EnvironmentObject var e: Editor
    let name: String, value: Double, range: ClosedRange<Double>, percent: Bool, unit: String, set: (Double) -> Void
    init(_ n: String, _ v: Double, _ r: ClosedRange<Double>, percent: Bool = false, unit: String = "", set: @escaping (Double) -> Void) { name = n; value = v; range = r; self.percent = percent; self.unit = unit; self.set = set }
    var body: some View {
        HStack(spacing: 12) {
            Text(name).font(.subheadline).frame(width: 84, alignment: .leading).lineLimit(1).minimumScaleFactor(0.7)
            Slider(value: Binding(get: { min(max(value, range.lowerBound), range.upperBound) }, set: set), in: range) { editing in editing ? e.begin() : e.settle() }.tint(Theme.head).accessibilityLabel(name)
            Text(percent ? "\(Int((value * 100).rounded()))%" : unit == "°" ? "\(Int(value))°" : String(format: "%.1f", value) + unit).font(.caption.monospacedDigit()).foregroundStyle(Theme.quiet).frame(width: 46, alignment: .trailing)
        }.frame(minHeight: 40)
    }
}

struct Chips<T: Hashable>: View {
    let all: [T], now: T?, name: (T) -> String, set: (T) -> Void
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
            ForEach(all, id: \.self) { v in
                Button { set(v) } label: { Text(name(v)).font(.subheadline).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 40).foregroundStyle(v == now ? Theme.ink : Theme.text).background(v == now ? Theme.head : Theme.raised, in: RoundedRectangle(cornerRadius: 7)) }
            }
        }
    }
}

struct Swatches: View {
    static let all = ["FFFFFF", "1D1F24", "FFC53D", "F08A4B", "E4572E", "E0527A", "8A6FD1", "3E7CB1", "2EC4B6", "6FE08A", "FFE9B8", "14213D"]
    let now: String, none: Bool, set: (String) -> Void
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if none { Button { set("") } label: { Image(systemName: "nosign").frame(width: 32, height: 32).overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(now.isEmpty ? Theme.head : Theme.raised, lineWidth: 2) } }.accessibilityLabel(L("නැත", "None")) }
                ForEach(Swatches.all, id: \.self) { c in
                    Button { set(c) } label: { RoundedRectangle(cornerRadius: 6).fill(Color(hexString: c)).frame(width: 32, height: 32).overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(now == c ? Theme.head : Theme.raised, lineWidth: now == c ? 3 : 1) } }.accessibilityLabel(c)
                }
                ColorPicker("", selection: Binding(get: { Color(hexString: now.isEmpty ? "FFFFFF" : now) }, set: { set($0.hex) }), supportsOpacity: false).labelsHidden()
            }.padding(.vertical, 2)
        }
    }
}
extension Color { var hex: String {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
    func n(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
    return String(format: "%02X%02X%02X", n(r), n(g), n(b))
} }

private struct SpeedPanel: View {
    @EnvironmentObject var e: Editor
    private let curves: [(String, [Double])] = [(L("ඒකාකාර", "Constant"), []), (L("මොන්ටාජ්", "Montage"), [1, 1, 4, 4, 0.5, 0.5, 4, 1]), (L("හීරෝ", "Hero"), [3, 3, 0.4, 0.4, 0.4, 3, 3]), (L("බුලට්", "Bullet"), [5, 5, 0.4, 0.4, 5, 5]), (L("වේගෙන් එන", "Ramp in"), [6, 4, 2, 1, 1]), (L("වේගෙන් යන", "Ramp out"), [1, 1, 2, 4, 6])]
    var body: some View {
        if let c = e.clip {
            // The slider is logarithmic: 1x sits in the middle.
            HStack(spacing: 12) {
                Text(String(format: "%.2fx", c.speed)).font(.headline.monospacedDigit()).frame(width: 70, alignment: .leading)
                Slider(value: Binding(get: { log10(c.speed) }, set: { v in e.liveClip { c in var s = pow(10, v); if abs(s - 1) < 0.05 { s = 1 }; c.speed = s; let d = c.duration; c.keys.removeAll { k in k.t > d } } }), in: -1...1) { $0 ? e.begin() : e.settle() }.tint(Theme.head).accessibilityLabel(L("වේගය", "Speed"))
            }.frame(minHeight: 44)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                ForEach(curves, id: \.0) { n, v in
                    Button { e.liveClip { $0.curve = v }; e.settle() } label: {
                        VStack(spacing: 3) { Curve(v: v).stroke(c.curve == v ? Theme.ink : Theme.head, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)).frame(height: 20).padding(.horizontal, 14); Text(n).font(.caption) }
                            .frame(maxWidth: .infinity, minHeight: 50).foregroundStyle(c.curve == v ? Theme.ink : Theme.text).background(c.curve == v ? Theme.head : Theme.raised, in: RoundedRectangle(cornerRadius: 7))
                    }
                }
            }
        }
    }
    private struct Curve: Shape {
        let v: [Double]
        func path(in r: CGRect) -> Path {
            var p = Path(); let v = v.isEmpty ? [1, 1] : v
            for (i, s) in v.enumerated() { let q = CGPoint(x: r.minX + r.width * Double(i) / Double(v.count - 1), y: r.midY - r.height * 0.5 * log10(s) / 0.8); i == 0 ? p.move(to: q) : p.addLine(to: q) }
            return p
        }
    }
}

private struct LookStrip: View {
    @EnvironmentObject var e: Editor
    let clip: Clip
    @State private var base: UIImage?
    @State private var shown: [Look: UIImage] = [:]
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Look.allCases, id: \.self) { l in
                    Button { e.liveClip { $0.look = l }; e.settle() } label: {
                        VStack(spacing: 5) {
                            Theme.raised.overlay { if let i = shown[l] { Image(uiImage: i).resizable().scaledToFill() } }.frame(width: 62, height: 78).clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(clip.look == l ? Theme.head : .clear, lineWidth: 2.5) }
                            Text(l.name).font(.system(size: 11)).foregroundStyle(clip.look == l ? Theme.head : Theme.text)
                        }
                    }
                }
            }
        }.task(id: clip.id) {
            guard let i = await Thumbs.shared.image(Store.url(e.project.id, clip.media.file), kind: clip.media.kind, at: clip.sourceStart), let c = i.cgImage else { return }
            shown = await Task.detached { () -> [Look: UIImage] in
                var o: [Look: UIImage] = [:]; let img = CIImage(cgImage: c)
                for l in Look.allCases { if let g = Compositor.context.createCGImage(ImageWork.look(img, l, 1), from: img.extent) { o[l] = UIImage(cgImage: g) } }
                return o
            }.value
        }
    }
}

private struct AdjustPanel: View {
    @EnvironmentObject var e: Editor
    var body: some View {
        if let c = e.clip {
            row(L("එළිය", "Brightness"), \.brightness, c); row(L("Contrast", "Contrast"), \.contrast, c); row(L("පාට", "Saturation"), \.saturation, c); row(L("උණුසුම", "Warmth"), \.warmth, c)
            row(L("අඳුරු තැන්", "Shadows"), \.shadows, c); row(L("දීප්ත තැන්", "Highlights"), \.highlights, c, -1...0); row(L("තියුණු බව", "Sharpen"), \.sharpen, c, 0...1); row("Vignette", \.vignette, c, 0...1)
            Button(L("ඔක්කොම මුල් තත්ත්වයට", "Reset all")) { e.liveClip { $0.adjust = Adjust() }; e.settle() }.font(.subheadline).foregroundStyle(Theme.head).frame(minHeight: 40)
        }
    }
    private func row(_ n: String, _ k: WritableKeyPath<Adjust, Double>, _ c: Clip, _ r: ClosedRange<Double> = -1...1) -> some View {
        Slide(n, c.adjust[keyPath: k], r, percent: true) { v in e.liveClip { $0.adjust[keyPath: k] = abs(v) < 0.03 ? 0 : v } }
    }
}

private struct CutoutPanel: View {
    @EnvironmentObject var e: Editor
    var body: some View {
        if let c = e.clip {
            Toggle(isOn: Binding(get: { c.cutout }, set: { v in e.liveClip { $0.cutout = v }; e.settle() })) {
                VStack(alignment: .leading, spacing: 2) { Text(L("මනුස්සයා විතරක් තියන්න", "Keep only the person")).font(.subheadline); Text(L("ෆෝන් එකේම වෙනවා, වීඩියෝ එක කොහෙවත් යන්නේ නැහැ", "Done on your phone. The video goes nowhere")).font(.caption).foregroundStyle(Theme.quiet) }
            }.tint(Theme.head).frame(minHeight: 52)
            Toggle(L("Green screen", "Green screen"), isOn: Binding(get: { c.chroma != nil }, set: { v in e.liveClip { $0.chroma = v ? Chroma() : nil }; e.settle() })).font(.subheadline).tint(Theme.head).frame(minHeight: 44)
            if let k = c.chroma {
                HStack { Text(L("පාට", "Colour")).font(.subheadline); Spacer()
                    ForEach([(L("කොළ", "Green"), 120.0), (L("නිල්", "Blue"), 220.0)], id: \.1) { n, h in
                        Button(n) { e.liveClip { $0.chroma?.hue = h }; e.settle() }.font(.subheadline).padding(.horizontal, 18).frame(height: 36).foregroundStyle(k.hue == h ? Theme.ink : Theme.text).background(k.hue == h ? Theme.head : Theme.raised, in: RoundedRectangle(cornerRadius: 7))
                    }
                }
                Slide(L("පරාසය", "Range"), k.tolerance, 0.05...0.8, percent: true) { v in e.liveClip { $0.chroma?.tolerance = v } }
                Slide(L("දාරය", "Edge"), k.softness, 0.02...0.4, percent: true) { v in e.liveClip { $0.chroma?.softness = v } }
            }
        }
    }
}

private struct TransitionPanel: View {
    @EnvironmentObject var e: Editor
    var body: some View {
        if case .joint(let id) = e.pick, let c = e.project.clips.first(where: { $0.id == id }) {
            Chips(all: TransitionKind.allCases, now: c.transition.kind, name: \.name) { v in
                e.edit { Editor.change(id, in: &$0) { $0.transition.kind = v } }
                if let p = e.project.layout.first(where: { $0.clip.id == id }), v != .none { e.seek(max(0, p.end - (p.out?.duration ?? 0) - 0.4)); e.play() }
            }
            if c.transition.kind != .none {
                Slide(L("දිග", "Length"), c.transition.duration, 0.1...2, unit: "s") { v in e.live { Editor.change(id, in: &$0) { $0.transition.duration = v } } }
                Button(L("ඔක්කොටම දාන්න", "Apply to all")) { e.edit { p in for i in p.clips.indices { p.clips[i].transition = c.transition } } }.font(.subheadline).foregroundStyle(Theme.head).frame(minHeight: 40)
            }
        }
    }
}

private struct CanvasPanel: View {
    @EnvironmentObject var e: Editor
    var body: some View {
        HStack(spacing: 8) {
            ForEach(Aspect.allCases, id: \.self) { a in
                let on = e.project.aspect == a, k = 26 / max(a.size.width, a.size.height)
                Button { e.edit { $0.aspect = a } } label: {
                    VStack(spacing: 6) { RoundedRectangle(cornerRadius: 2).strokeBorder(lineWidth: 2).frame(width: a.size.width * k, height: a.size.height * k).frame(height: 28); Text(a.rawValue).font(.caption.monospacedDigit()) }
                        .frame(maxWidth: .infinity, minHeight: 62).foregroundStyle(on ? Theme.ink : Theme.text).background(on ? Theme.head : Theme.raised, in: RoundedRectangle(cornerRadius: 7))
                }
            }
        }
        HStack {
            Button { e.edit { $0.background = $0.background == "blur" ? "000000" : "blur" } } label: { Text(L("බ්ලර්", "Blur")).font(.subheadline).padding(.horizontal, 14).frame(height: 32).foregroundStyle(e.project.background == "blur" ? Theme.ink : Theme.text).background(e.project.background == "blur" ? Theme.head : Theme.raised, in: RoundedRectangle(cornerRadius: 6)) }
            Swatches(now: e.project.background == "blur" ? "-" : e.project.background, none: false) { c in e.edit { $0.background = c } }
        }.padding(.top, 10)
    }
}

private struct WordsPanel: View {
    @EnvironmentObject var e: Editor
    @FocusState private var typing: Bool
    var body: some View {
        if let t = e.text {
            TextField(L("මෙතන ලියන්න", "Type here"), text: Binding(get: { t.text }, set: { v in e.liveText { $0.text = v; Captions.retime(&$0) } }), axis: .vertical).lineLimit(2...4).focused($typing)
                .padding(12).background(Theme.raised, in: RoundedRectangle(cornerRadius: 8)).accessibilityIdentifier("words")
                .toolbar { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button(L("හරි", "Done")) { typing = false; e.settle() } } }
            FontRow().padding(.top, 8)
        }
    }
}
private struct FontRow: View {
    @EnvironmentObject var e: Editor
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(TextDrawing.fonts, id: \.id) { f in
                    let on = e.text?.style.font == f.id
                    Button { e.liveText { $0.style.font = f.id }; e.settle() } label: { Text(f.name).font(.custom(f.id, size: 19)).padding(.horizontal, 14).frame(height: 44).foregroundStyle(on ? Theme.ink : Theme.text).background(on ? Theme.head : Theme.raised, in: RoundedRectangle(cornerRadius: 7)) }
                }
            }
        }
    }
}

private struct StylePanel: View {
    @EnvironmentObject var e: Editor
    var body: some View {
        if let t = e.text {
            VStack(alignment: .leading, spacing: 8) {
                StyleStrip(now: t.style) { s in e.liveText { var n = s; if $0.words.isEmpty { n.words = .none }; $0.style = n }; e.settle() }
                FontRow()
                Slide(L("ලොකුකම", "Size"), t.style.size, 24...260) { v in e.liveText { $0.style.size = v } }
                colour(L("අකුරු", "Letters"), t.style.color, false) { $0.style.color = $1 }
                Slide(L("වටේ ඉර", "Outline"), t.style.strokeWidth, 0...1, percent: true) { v in e.liveText { $0.style.strokeWidth = v } }
                if t.style.strokeWidth > 0 { colour(L("ඉරේ පාට", "Outline colour"), t.style.stroke, false) { $0.style.stroke = $1 } }
                colour(L("පිටිපස්ස", "Background"), t.style.background, true) { $0.style.background = $1 }
                if !t.words.isEmpty { colour(L("කියන වචනය", "Spoken word"), t.style.spoken, false) { $0.style.spoken = $1 } }
                HStack {
                    Picker("", selection: Binding(get: { t.style.align }, set: { v in e.liveText { $0.style.align = v }; e.settle() })) { Image(systemName: "text.alignleft").tag(0); Image(systemName: "text.aligncenter").tag(1); Image(systemName: "text.alignright").tag(2) }.pickerStyle(.segmented).frame(width: 150)
                    Spacer()
                    Toggle(L("සෙවණැල්ල", "Shadow"), isOn: Binding(get: { t.style.shadow }, set: { v in e.liveText { $0.style.shadow = v }; e.settle() })).font(.subheadline).tint(Theme.head).fixedSize()
                }
                if t.isCaption {
                    Button(L("Captions ඔක්කොටම මේ style එක සහ තැන", "Use this style and position for all captions")) { e.edit { p in for i in p.texts.indices where p.texts[i].isCaption { p.texts[i].style = t.style; p.texts[i].pose = t.pose } } }.font(.subheadline).foregroundStyle(Theme.head).frame(minHeight: 40)
                }
            }
        }
    }
    private func colour(_ n: String, _ now: String, _ none: Bool, _ set: @escaping (inout TextItem, String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 5) { Text(n).font(.caption).foregroundStyle(Theme.quiet); Swatches(now: now, none: none) { c in e.liveText { set(&$0, c) }; e.settle() } }
    }
}
private struct StyleStrip: View {
    let now: TextStyle?, set: (TextStyle) -> Void
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Captions.styles, id: \.name) { s in
                    Button { set(s.style) } label: {
                        ZStack { Color.gray.opacity(0.45); if let i = StyleStrip.sample(s.style) { Image(uiImage: i).resizable().scaledToFit().padding(5) } }
                            .frame(width: 104, height: 54).clipShape(RoundedRectangle(cornerRadius: 7)).overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(now == s.style ? Theme.head : .clear, lineWidth: 2.5) }
                    }.accessibilityLabel(s.name)
                }
            }
        }
    }
    private static var made: [String: UIImage] = [:]
    static func sample(_ s: TextStyle) -> UIImage? {
        let k = "\(s)"; if let m = made[k] { return m }
        let t = TextItem(text: "අපේ කතාව", start: 0, duration: 1, style: s, words: [Word(text: "අපේ", t: 0, d: 0.5), Word(text: "කතාව", t: 0.5, d: 0.5)])
        guard let c = TextDrawing.draw(t, active: 1, shown: 99, width: 540) else { return nil }
        let i = UIImage(cgImage: c); made[k] = i; return i
    }
}

private struct CaptionPanel: View {
    @EnvironmentObject var e: Editor
    let close: () -> Void
    @AppStorage("captionLanguage") private var lang = Captions.Language.si
    @AppStorage("captionStyle") private var style = 0
    @AppStorage("captionWords") private var perLine = 3
    @State private var voiceOnly = false
    @State private var job: Task<Void, Never>?
    @State private var done = 0.0
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if job != nil {
                VStack(spacing: 12) { ProgressView(value: done).tint(Theme.head); Text(L("කතාව අහනවා…", "Listening…")).font(.subheadline); Button(L("නවත්තන්න", "Cancel")) { job?.cancel(); job = nil }.foregroundStyle(Theme.head) }.frame(maxWidth: .infinity).padding(.vertical, 30)
            } else {
                HStack { Picker("", selection: $lang) { ForEach(Captions.Language.allCases) { Text($0.name).tag($0) } }.pickerStyle(.segmented)
                    Stepper(L("වචන \(perLine)", "\(perLine) words"), value: $perLine, in: 1...6).font(.subheadline).fixedSize() }
                StyleStrip(now: Captions.styles[min(style, Captions.styles.count - 1)].style) { s in style = Captions.styles.firstIndex { $0.style == s } ?? 0 }
                if e.project.audios.contains(where: { $0.name == Voice.name }) == false && !e.project.audios.isEmpty || e.project.audios.count > 1 {
                    Toggle(L("සින්දු අහන්න එපා, කතාව විතරයි", "Skip music, listen to speech only"), isOn: $voiceOnly).font(.subheadline).tint(Theme.head).onAppear { voiceOnly = true }
                }
                Button(L("Captions හදන්න", "Make captions")) { make() }.buttonStyle(BigButton()).accessibilityIdentifier("makeCaptions")
                Text(L("කතාව text කරන්න, සද්දය විතරක් internet එකෙන් AI සේවාවකට යනවා. වීඩියෝ එක යන්නේ නැහැ.", "To turn speech into text, the sound alone is sent to an AI service. The video is not.")).font(.caption).foregroundStyle(Theme.quiet)
            }
        }.onDisappear { job?.cancel() }
    }
    private func make() {
        e.pause(); done = 0
        let p = e.project, st = Captions.styles[min(style, Captions.styles.count - 1)].style
        job = Task {
            defer { job = nil }
            do { let t = try await Captions.make(p, language: lang, style: st, perLine: perLine, voiceOnly: voiceOnly) { v in Task { @MainActor in done = v } }
                guard !Task.isCancelled else { return }
                e.setCaptions(t); close() } catch is CancellationError {} catch { e.problem = error.localizedDescription }
        }
    }
}

private struct MusicPanel: View {
    @EnvironmentObject var e: Editor
    let close: () -> Void
    @State private var files = false
    @State private var video = false
    @State private var item: PhotosPickerItem?
    var body: some View {
        VStack(spacing: 8) {
            ForEach(Music.all) { m in
                Button { add(m) } label: { HStack { Image(systemName: "music.note").foregroundStyle(Theme.sound); Text(L(m.si, m.en)); Spacer(); Text("\(Int(m.bpm)) BPM").font(.caption.monospacedDigit()).foregroundStyle(Theme.quiet); Image(systemName: "plus").foregroundStyle(Theme.head) }.font(.subheadline).padding(.horizontal, 12).frame(height: 44).background(Theme.raised, in: RoundedRectangle(cornerRadius: 7)) }
            }
            HStack(spacing: 8) {
                Button(L("Files වලින්", "From Files")) { files = true }.buttonStyle(BigButton(fill: Theme.raised, ink: Theme.text))
                Button(L("වීඩියෝ එකකින්", "From a video")) { video = true }.buttonStyle(BigButton(fill: Theme.raised, ink: Theme.text))
            }
        }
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
    private func add(_ m: Loop) { guard let u = Music.url(m.id) else { return }; Task { await bringIn(u, m.en) } }
    private func bringIn(_ u: URL, _ n: String) async { do { e.addAudio(try await Store.importAudio(u, name: n, into: e.project.id)); close() } catch { e.problem = error.localizedDescription } }
}
