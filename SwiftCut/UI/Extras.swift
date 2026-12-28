import SwiftUI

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
                Strip([0.0, 0.25, 0.55, 1.0], now: c.stab?.strength ?? 0, name: { $0 == 0 ? "Off" : $0 < 0.3 ? "Light" : $0 < 0.6 ? "Medium" : "Strong" }) { v in e.stabilize(v == 0 ? nil : v) }
                Text(L("හෙල්ලීම අඩු කරන්න වීඩියෝ එකේ දාර ටිකක් crop වෙනවා. Strong එකේ වැඩියෙන්.", "Smoothing crops the edges a little. Strong crops more.")).font(.system(size: 12)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center).padding(.horizontal, 24)
            }.padding(.top, 4)
        }
    }
}

struct VoicePanel: View {
    @EnvironmentObject var e: Editor
    private var now: SoundWork? { e.audio != nil ? e.audio?.sound : e.clip?.sound }
    private func icon(_ f: VoiceFx) -> String { switch f { case .none: return "nosign"; case .deep: return "tortoise"; case .high: return "hare"; case .robot: return "cpu"; case .phone: return "phone"; case .megaphone: return "megaphone"; case .hall: return "building.columns"; case .echo: return "dot.radiowaves.left.and.right" } }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Noise reduction").font(.system(size: 12)).foregroundStyle(Theme.quiet).padding(.leading, 18)
            Strip([0.0, 0.4, 0.7, 1.0], now: now?.noise ?? 0, name: { $0 == 0 ? "Off" : $0 < 0.5 ? "Light" : $0 < 0.8 ? "Medium" : "Strong" }) { v in e.voice(noise: v, fx: now?.fx ?? .none) }
            Text("Voice effect").font(.system(size: 12)).foregroundStyle(Theme.quiet).padding(.leading, 18).padding(.top, 2)
            ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 10) { ForEach(VoiceFx.allCases, id: \.self) { f in
                Swatch(name: f == .none ? "None" : f.rawValue.prefix(1).uppercased() + f.rawValue.dropFirst(), on: (now?.fx ?? .none) == f, act: { e.voice(noise: now?.noise ?? 0, fx: f) }, size: CGSize(width: 58, height: 48)) { ZStack { Theme.raised; Image(systemName: icon(f)).font(.system(size: 18)) } }
            } }.padding(.horizontal, 18) }.frame(height: 72)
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
    var body: some View {
        VStack(spacing: 8) {
            Tabs(["Sinhala", "Shapes"] + Stickers.emoji.map(\.0), now: tab, name: { $0 }) { tab = $0 }
            if tab == "Sinhala" {
                grid(104) { ForEach(Stickers.sinhala) { s in
                    Button { Haptic.snap(); e.addSticker(s.text, s.style) } label: { Still(item: TextItem(text: s.text, start: 0, duration: 3, style: s.style)).frame(height: 62).padding(6).frame(maxWidth: .infinity).background(Theme.raised.opacity(0.6), in: RoundedRectangle(cornerRadius: 11, style: .continuous)) }.buttonStyle(Press()).accessibilityLabel(s.text)
                } }
            } else if tab == "Shapes" {
                grid(72) { ForEach(Drawn.allCases, id: \.self) { d in
                    Button { Haptic.snap(); e.addSticker(d.rawValue, Stickers.shape(d)) } label: { Still(item: TextItem(text: d.rawValue, start: 0, duration: 3, style: Stickers.shape(d))).frame(width: 46, height: 46).padding(12).frame(maxWidth: .infinity).background(Theme.raised.opacity(0.6), in: RoundedRectangle(cornerRadius: 11, style: .continuous)) }.buttonStyle(Press()).accessibilityLabel(d.rawValue)
                } }
            } else {
                Strip([nil] + LoopAnim.allCases.map(Optional.some), now: .some(loop), name: { $0.map { $0.rawValue.prefix(1).uppercased() + $0.rawValue.dropFirst() } ?? "Still" }) { loop = $0 }
                grid(50) { ForEach(Stickers.emoji.first { $0.0 == tab }?.1 ?? [], id: \.self) { x in Button { Haptic.snap(); e.addSticker(x, Stickers.emojiStyle(loop)) } label: { Text(x).font(.system(size: 34)).frame(width: 50, height: 50) }.buttonStyle(Press()) } }
            }
        }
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
    private var list: [TextItem] { e.project.texts.filter(\.isCaption).sorted { $0.start < $1.start } }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text("Captions").font(.system(size: 18, weight: .semibold)); Text("\(list.count)").font(.system(size: 14).monospacedDigit()).foregroundStyle(Theme.quiet).padding(.leading, 4)
                Spacer()
                Button { withAnimation { finding.toggle() } } label: { Image(systemName: "magnifyingglass").frame(width: 40, height: 44) }.accessibilityLabel(L("හොයලා මාරු කරන්න", "Find and replace"))
                Menu { ForEach([-0.5, -0.2, -0.1, 0.1, 0.2, 0.5], id: \.self) { d in Button(d < 0 ? L("තත්පර \(String(format: "%.1f", -d))ක් කලින්", "\(String(format: "%.1f", -d))s earlier") : L("තත්පර \(String(format: "%.1f", d))ක් පස්සේ", "\(String(format: "%.1f", d))s later")) { e.shiftCaptions(d) } } } label: { Image(systemName: "clock.arrow.2.circlepath").frame(width: 40, height: 44) }.accessibilityLabel(L("වෙලාව හදන්න", "Shift timing"))
                Button(L("හරි", "Done")) { commit(on); dismiss() }.font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent).frame(height: 44).padding(.leading, 6).accessibilityIdentifier("captionsDone")
            }.padding(.horizontal, 18).padding(.top, 10)
            if finding {
                HStack(spacing: 8) {
                    field(L("වැරදි වචනය", "Wrong word"), $find); Image(systemName: "arrow.right").font(.system(size: 12)).foregroundStyle(Theme.quiet); field(L("හරි වචනය", "Right word"), $with)
                    Button("\(e.count(Fixes.bare(find)))") { let a = Fixes.bare(find), b = Fixes.bare(with); e.replaceAll(a, b); Fixes.learn(a, b); find = ""; with = "" }.font(.system(size: 14, weight: .semibold).monospacedDigit()).frame(width: 44, height: 40).background(Theme.accent, in: RoundedRectangle(cornerRadius: 9, style: .continuous)).disabled(find.isEmpty || with.isEmpty || e.count(Fixes.bare(find)) == 0).accessibilityLabel(L("ඔක්කොම මාරු කරන්න", "Replace all"))
                }.padding(.horizontal, 18).padding(.vertical, 8)
            }
            ScrollViewReader { r in
                ScrollView { LazyVStack(spacing: 0) { ForEach(list) { t in
                    HStack(alignment: .top, spacing: 12) {
                        Button { e.pick = .text(t.id); e.seek(t.start + 0.05) } label: { Text(timecode(t.start, frames: true)).font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(Theme.quiet).frame(width: 50, alignment: .leading).padding(.vertical, 13) }
                        TextField("", text: Binding(get: { draft[t.id] ?? t.text }, set: { draft[t.id] = $0 }), axis: .vertical).font(.system(size: 16)).focused($on, equals: t.id).padding(.vertical, 11)
                        Menu {
                            Button { commit(on); e.joinCaption(t.id) } label: { Label(L("ඊළඟ එකට එකතු කරන්න", "Join with next"), systemImage: "arrow.down.to.line") }.disabled(t.id == list.last?.id)
                            Button(role: .destructive) { e.edit { $0.texts.removeAll { $0.id == t.id } } } label: { Label("Delete", systemImage: "trash") }
                        } label: { Image(systemName: "ellipsis").foregroundStyle(Theme.quiet).frame(width: 36, height: 44) }
                    }.padding(.leading, 18).padding(.trailing, 8).background(on == t.id ? Theme.raised : .clear).overlay(alignment: .bottom) { Theme.line.frame(height: 1).padding(.leading, 80) }.id(t.id)
                } }.padding(.bottom, 40) }
                .onAppear { if let t = e.text { r.scrollTo(t.id, anchor: .center) } }
            }
            if let o = offer {
                HStack { Text(L("\"\(o.0)\" → \"\(o.1)\" තව තැන් \(o.2)ක", "“\(o.0)” → “\(o.1)” in \(o.2) more")).font(.system(size: 13)).lineLimit(2); Spacer(); Button(L("ඔක්කොම හදන්න", "Fix all")) { e.replaceAll(o.0, o.1); draft = [:]; withAnimation { offer = nil } }.font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent); Button { withAnimation { offer = nil } } label: { Image(systemName: "xmark").font(.system(size: 12)).foregroundStyle(Theme.quiet).frame(width: 32, height: 32) } }.padding(.horizontal, 18).padding(.vertical, 8).background(Theme.raised)
            }
        }.background(Theme.surface.ignoresSafeArea()).foregroundStyle(Theme.text).presentationDetents([.medium, .large]).presentationDragIndicator(.visible).presentationBackgroundInteraction(.enabled(upThrough: .medium))
            .onChange(of: on) { old, _ in commit(old) }
    }
    private func field(_ p: String, _ b: Binding<String>) -> some View { TextField(p, text: b).font(.system(size: 14)).padding(.horizontal, 11).frame(height: 40).background(Theme.raised, in: RoundedRectangle(cornerRadius: 9, style: .continuous)) }
    private func commit(_ id: UUID?) {
        guard let id, let s = draft.removeValue(forKey: id)?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        if s.isEmpty { e.edit { $0.texts.removeAll { $0.id == id } }; return }
        if let c = e.rewrite(id, s) { let n = e.count(c.0); withAnimation { offer = n > 0 ? (c.0, c.1, n) : nil } }
    }
}
