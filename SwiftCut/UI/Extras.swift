import SwiftUI

/// Four named steps, for tools where an exact number means little.
struct Steps: View {
    let values: [Double], now: Double, set: (Double) -> Void
    private let names = ["Off", "Light", "Medium", "Strong"]
    var body: some View {
        Strip(Array(values.indices), now: values.firstIndex(of: now), name: { (i: Int) -> String in names[i] }) { (i: Int) in set(values[i]) }
    }
}
extension LoopAnim {
    static let choices: [LoopAnim?] = [nil, .beat, .wiggle, .float, .shake, .spin]
    static func label(_ l: LoopAnim?) -> String { guard let l else { return "Still" }; return l.rawValue.capitalized }
}
extension VoiceFx {
    var name: String { rawValue.capitalized }
    var icon: String {
        switch self {
        case .none: return "nosign"
        case .deep: return "tortoise"
        case .high: return "hare"
        case .robot: return "cpu"
        case .phone: return "phone"
        case .megaphone: return "megaphone"
        case .hall: return "building.columns"
        case .echo: return "dot.radiowaves.left.and.right"
        }
    }
}

struct TrackPanel: View {
    @EnvironmentObject var e: Editor
    let target: CGRect
    @Binding var follow: Bool
    let close: () -> Void
    private var tracked: Bool { (e.text?.keys.count ?? 0) > 3 || (e.clip?.keys.count ?? 0) > 3 }
    var body: some View {
        VStack(spacing: 10) {
            Text(L("නිල් කොටුව follow කරන්න ඕන දේ උඩට ගන්න", "Move the blue box onto what it should follow")).font(.system(size: 13)).foregroundStyle(Theme.quiet)
            Toggle(L("දුර අනුව ප්‍රමාණයත් වෙනස් කරන්න", "Resize with it too"), isOn: $follow).font(.system(size: 14)).tint(Theme.accent)
            HStack(spacing: 8) {
                if tracked { Button("Remove") { e.setPoseFree(); close() }.buttonStyle(BigButton(fill: Theme.raised, ink: Theme.text)) }
                Button("Start tracking") { e.track(target, size: follow); close() }.buttonStyle(BigButton()).accessibilityIdentifier("startTracking")
            }
        }.padding(.horizontal, 18)
    }
}
extension Editor {
    /// Lets go of whatever it follows and stays where it is now.
    func setPoseFree() {
        guard let q = pose else { return }
        if clip != nil { liveClip { $0.keys = []; $0.pose = q } } else { liveText { $0.keys = []; $0.pose = q } }
        settle()
    }
}

struct StabPanel: View {
    @EnvironmentObject var e: Editor
    var body: some View {
        if let c = e.clip {
            VStack(spacing: 12) {
                Steps(values: [0, 0.25, 0.55, 1], now: c.stab?.strength ?? 0) { v in e.stabilize(v == 0 ? nil : v) }
                Text(L("හෙල්ලීම අඩු කරන්න වීඩියෝ එකේ දාර ටිකක් crop වෙනවා. Strong එකේ වැඩියෙන්.", "Smoothing crops the edges a little. Strong crops more.")).font(.system(size: 12)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center).padding(.horizontal, 24)
            }.padding(.top, 4)
        }
    }
}

struct VoicePanel: View {
    @EnvironmentObject var e: Editor
    private var now: SoundWork? { e.audio != nil ? e.audio?.sound : e.clip?.sound }
    private func cell(_ f: VoiceFx) -> some View {
        let n = now?.noise ?? 0, on = (now?.fx ?? VoiceFx.none) == f
        return Swatch(name: f.name, on: on, act: { e.voice(noise: n, fx: f) }, size: CGSize(width: 58, height: 48)) { ZStack { Theme.raised; Image(systemName: f.icon).font(.system(size: 18)) } }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Noise reduction").font(.system(size: 12)).foregroundStyle(Theme.quiet).padding(.leading, 18)
            Steps(values: [0, 0.4, 0.7, 1], now: now?.noise ?? 0) { v in e.voice(noise: v, fx: now?.fx ?? VoiceFx.none) }
            Text("Voice effect").font(.system(size: 12)).foregroundStyle(Theme.quiet).padding(.leading, 18).padding(.top, 2)
            ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 10) { ForEach(VoiceFx.allCases, id: \.self) { f in cell(f) } }.padding(.horizontal, 18) }.frame(height: 72)
        }
    }
}

// MARK: stickers
enum Stickers {
    struct Say: Identifiable { let text: String, style: TextStyle; var id: String { text } }
    private static func s(_ t: String, _ b: Badge?, _ back: String, _ ink: String, _ font: String = "SCHeavy", _ loop: LoopAnim? = nil, _ f: (inout TextStyle) -> Void = { _ in }) -> Say {
        var x = TextStyle(); x.font = font; x.size = 92; x.color = ink; x.background = back; x.shadow = false; x.anim = .pop; x.extra.badge = b; x.extra.loop = loop; f(&x); return Say(text: t, style: x)
    }
    static let sinhala: [Say] = [
        s("එළකිරි!", .burst, "FFD84D", "15161A", "SCHeavy", .wiggle), s("අම්මෝ!", .bubble, "FFFFFF", "15161A", "SCRound", .beat), s("සුපිරි", .ribbon, "FF2E88", "FFFFFF"),
        s("නියමයි", .pill, "46E58B", "0C2A18", "SCRound"), s("සිරාවටම", .stamp, "FF4B3E", "FF4B3E", "SCPoster"), s("අනේ මන්දා", .bubble, "3D7BFF", "FFFFFF", "SCRound", .float),
        s("බලන්නකෝ", .pill, "15161A", "FFFFFF", "SCSans"), s("අලුත්ම!", .burst, "FF4B3E", "FFFFFF", "SCHeavy", .beat), s("වට්ටම්", .ribbon, "FFD84D", "15161A", "SCPoster", .wiggle),
        s("නොමිලේ", .stamp, "46E58B", "46E58B", "SCPoster"), s("ආදරෙයි", nil, "", "FFFFFF", "SCClassic", .beat) { $0.extra.second = "FF2E88"; $0.extra.glow = 0.9; $0.size = 120 }, s("හිනා නෑවා", .bubble, "FFD84D", "15161A", "SCRound", .shake),
        s("සුබ පැතුම්", nil, "", "FFF1B8", "SCClassic") { $0.extra.second = "D9962E"; $0.size = 118; $0.strokeWidth = 0.12 }, s("Follow කරන්න", .pill, "FF2E88", "FFFFFF", "SCSans", .beat), s("Share කරන්න", .pill, "3D7BFF", "FFFFFF", "SCSans", .float),
        s("Link එක bio එකේ", .pill, "FFFFFF", "15161A", "SCSans"), s("ඊළඟ කොටස එනවා", .ribbon, "15161A", "FFFFFF", "SCRound"), s("ඇත්තද?", .bubble, "FFFFFF", "FF4B3E", "SCHeavy", .wiggle)
    ]
    static let emoji: [(String, [String])] = [
        ("Faces", "😀😂🤣😊😍🥰😘😎🤩🥳😏😢😭😤😡🤯😱🥺🤔🙄😴🤫🤭😇🤪😜🫣🫡🤗🥲".map(String.init)),
        ("Hands", "👍👎👏🙏💪👌✌️🤞🤙👋👇👆👉👈🫶🤝🙌✍️".map(String.init)),
        ("Love", "❤️🧡💛💚💙💜🤍🖤💖💘💝💔💕💋🌹💐".map(String.init)),
        ("Party", "🎉🎊🎂🎁🎈✨🌟⭐️🔥💯🏆🥇🎵🎶🎤🕺💃🎆🪔🏮".map(String.init)),
        ("Life", "🌴🌊🏖️⛰️🌄🌧️☀️🌙🐘🦚🐅🥥🍛🍚🍍🥭☕️🛺🚌✈️🏍️📍📸📱💰🛒🏠".map(String.init))
    ]
    static func emojiStyle(_ l: LoopAnim?) -> TextStyle { var x = TextStyle(); x.size = 190; x.shadow = false; x.anim = .pop; x.extra.loop = l; return x }
    static func shape(_ d: Drawn) -> TextStyle { var x = TextStyle(); x.size = 74; x.extra.drawn = d; x.color = [.highlight, .star, .bolt].contains(d) ? "FFD84D" : [.heart, .cross].contains(d) ? "FF4B3E" : d == .check ? "46E58B" : "FFFFFF"; return x }
}

struct StickerPanel: View {
    @EnvironmentObject var e: Editor
    @State private var tab = "Sinhala"
    @State private var loop: LoopAnim? = .beat
    private var tabs: [String] { ["Sinhala", "Shapes"] + Stickers.emoji.map { $0.0 } }
    private var faces: [String] { Stickers.emoji.first { $0.0 == tab }?.1 ?? [] }
    var body: some View {
        VStack(spacing: 8) {
            Tabs(tabs, now: tab, name: { (s: String) -> String in s }) { (s: String) in tab = s }
            if tab == "Sinhala" { grid(104) { ForEach(Stickers.sinhala) { s in card(s.text, s.style, 62, 6) } } }
            else if tab == "Shapes" { grid(72) { ForEach(Drawn.allCases, id: \.self) { d in card(d.rawValue, Stickers.shape(d), 46, 12) } } }
            else {
                Strip(LoopAnim.choices, now: .some(loop), name: LoopAnim.label) { (l: LoopAnim?) in loop = l }
                grid(50) { ForEach(faces, id: \.self) { x in face(x) } }
            }
        }
    }
    private func card(_ t: String, _ st: TextStyle, _ h: CGFloat, _ pad: CGFloat) -> some View {
        Button { Haptic.snap(); e.addSticker(t, st) } label: {
            Still(item: TextItem(text: t, start: 0, duration: 3, style: st)).frame(height: h).padding(pad).frame(maxWidth: .infinity)
                .background(Theme.raised.opacity(0.6), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }.buttonStyle(Press()).accessibilityLabel(t)
    }
    private func face(_ x: String) -> some View {
        Button { Haptic.snap(); e.addSticker(x, Stickers.emojiStyle(loop)) } label: { Text(x).font(.system(size: 34)).frame(width: 50, height: 50) }.buttonStyle(Press())
    }
    private func grid<V: View>(_ w: CGFloat, @ViewBuilder _ v: () -> V) -> some View { ScrollView { LazyVGrid(columns: [GridItem(.adaptive(minimum: w), spacing: 8)], spacing: 8) { v() }.padding(.horizontal, 18).padding(.bottom, 14) } }
}
/// A finished drawing of a sticker.
private struct Still: View {
    let item: TextItem
    @State private var img: UIImage?
    var body: some View {
        Color.clear.overlay { if let img { Image(uiImage: img).resizable().scaledToFit() } }.task(id: item.text) {
            let i = item
            img = await Task.detached { () -> UIImage? in
                if let d = i.style.extra.drawn { return TextDrawing.drawn(d, i.style, t: 2, width: 540).flatMap { Compositor.context.createCGImage($0, from: $0.extent) }.map { UIImage(cgImage: $0) } }
                return TextDrawing.draw(i, active: nil, shown: 999, width: 540).map { UIImage(cgImage: $0) }
            }.value
        }
    }
}

// MARK: every caption in one list
struct CaptionList: View {
    @EnvironmentObject var e: Editor
    @Environment(\.dismiss) private var dismiss
    @State private var draft: [UUID: String] = [:]
    @State private var offer: (String, String, Int)?
    @State private var find = ""
    @State private var with = ""
    @State private var finding = false
    @FocusState private var on: UUID?
    private var list: [TextItem] { e.project.texts.filter { $0.isCaption && $0.under != true }.sorted { $0.start < $1.start } }
    var body: some View {
        VStack(spacing: 0) {
            head
            if finding { finder }
            ScrollViewReader { r in
                ScrollView { LazyVStack(spacing: 0) { ForEach(list) { t in row(t) } }.padding(.bottom, 40) }
                    .onAppear { if let t = e.text { r.scrollTo(t.id, anchor: .center) } }
            }
            if let o = offer { bar(o.0, o.1, o.2) }
        }
        .background(Theme.surface.ignoresSafeArea()).foregroundStyle(Theme.text)
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible).presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .onChange(of: on) { old, _ in commit(old) }
    }
    private var head: some View {
        HStack(spacing: 4) {
            Text("Captions").font(.system(size: 18, weight: .semibold))
            Text("\(list.count)").font(.system(size: 14).monospacedDigit()).foregroundStyle(Theme.quiet).padding(.leading, 4)
            Spacer()
            Button { withAnimation { finding.toggle() } } label: { Image(systemName: "magnifyingglass").frame(width: 40, height: 44) }.accessibilityLabel(L("හොයලා මාරු කරන්න", "Find and replace"))
            Menu { ForEach([-0.5, -0.2, -0.1, 0.1, 0.2, 0.5], id: \.self) { d in Button(shiftName(d)) { e.shiftCaptions(d) } } } label: { Image(systemName: "clock.arrow.2.circlepath").frame(width: 40, height: 44) }.accessibilityLabel(L("වෙලාව හදන්න", "Shift timing"))
            Button(L("හරි", "Done")) { commit(on); dismiss() }.font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent).frame(height: 44).padding(.leading, 6).accessibilityIdentifier("captionsDone")
        }.padding(.horizontal, 18).padding(.top, 10)
    }
    private func shiftName(_ d: Double) -> String {
        let n = String(format: "%.1f", abs(d))
        return d < 0 ? L("තත්පර \(n)ක් කලින්", "\(n)s earlier") : L("තත්පර \(n)ක් පස්සේ", "\(n)s later")
    }
    private var finder: some View {
        let a = Fixes.bare(find), b = Fixes.bare(with), n = a.isEmpty ? 0 : e.count(a)
        return HStack(spacing: 8) {
            field(L("වැරදි වචනය", "Wrong word"), $find)
            Image(systemName: "arrow.right").font(.system(size: 12)).foregroundStyle(Theme.quiet)
            field(L("හරි වචනය", "Right word"), $with)
            Button("\(n)") { e.replaceAll(a, b); Fixes.learn(a, b); find = ""; with = "" }.font(.system(size: 14, weight: .semibold).monospacedDigit()).frame(width: 44, height: 40)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 9, style: .continuous)).disabled(n == 0 || b.isEmpty).accessibilityLabel(L("ඔක්කොම මාරු කරන්න", "Replace all"))
        }.padding(.horizontal, 18).padding(.vertical, 8)
    }
    private func row(_ t: TextItem) -> some View {
        let words = Binding<String>(get: { draft[t.id] ?? t.text }, set: { draft[t.id] = $0 })
        return HStack(alignment: .top, spacing: 12) {
            Button { e.pick = .text(t.id); e.seek(t.start + 0.05) } label: { Text(timecode(t.start, frames: true)).font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(Theme.quiet).frame(width: 50, alignment: .leading).padding(.vertical, 13) }
            TextField("", text: words, axis: .vertical).font(.system(size: 16)).focused($on, equals: t.id).padding(.vertical, 11)
            Menu {
                Button { commit(on); e.joinCaption(t.id) } label: { Label(L("ඊළඟ එකට එකතු කරන්න", "Join with next"), systemImage: "arrow.down.to.line") }.disabled(t.id == list.last?.id)
                Button(role: .destructive) { e.edit { p in p.texts.removeAll { x in x.id == t.id } } } label: { Label("Delete", systemImage: "trash") }
            } label: { Image(systemName: "ellipsis").foregroundStyle(Theme.quiet).frame(width: 36, height: 44) }
        }
        .padding(.leading, 18).padding(.trailing, 8).background(on == t.id ? Theme.raised : Color.clear)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1).padding(.leading, 80) }.id(t.id)
    }
    private func bar(_ a: String, _ b: String, _ n: Int) -> some View {
        HStack {
            Text(L("\"\(a)\" → \"\(b)\" තව තැන් \(n)ක", "“\(a)” → “\(b)” in \(n) more")).font(.system(size: 13)).lineLimit(2)
            Spacer()
            Button(L("ඔක්කොම හදන්න", "Fix all")) { e.replaceAll(a, b); draft = [:]; withAnimation { offer = nil } }.font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent)
            Button { withAnimation { offer = nil } } label: { Image(systemName: "xmark").font(.system(size: 12)).foregroundStyle(Theme.quiet).frame(width: 32, height: 32) }
        }.padding(.horizontal, 18).padding(.vertical, 8).background(Theme.raised)
    }
    private func field(_ p: String, _ b: Binding<String>) -> some View { TextField(p, text: b).font(.system(size: 14)).padding(.horizontal, 11).frame(height: 40).background(Theme.raised, in: RoundedRectangle(cornerRadius: 9, style: .continuous)) }
    private func commit(_ id: UUID?) {
        guard let id, let s = draft.removeValue(forKey: id)?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        if s.isEmpty { e.edit { p in p.texts.removeAll { x in x.id == id } }; return }
        if let c = e.rewrite(id, s) { let n = e.count(c.0); withAnimation { offer = n > 0 ? (c.0, c.1, n) : nil } }
    }
}
