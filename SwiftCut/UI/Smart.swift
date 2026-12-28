import AVFoundation
import SwiftUI

private struct Hint: View { let s: String; init(_ s: String) { self.s = s }; var body: some View { Text(s).font(.system(size: 12)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity) } }
private struct Tick: View {
    let name: String; @Binding var on: Bool
    var body: some View {
        Button { Haptic.select(); on.toggle() } label: {
            HStack(spacing: 6) { Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 15)).foregroundStyle(on ? Theme.accent : Theme.quiet); Text(name).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8) }.frame(maxWidth: .infinity, minHeight: 38).background(Theme.raised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }.buttonStyle(Press()).foregroundStyle(Theme.text).accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: one-tap edit
struct AutoPanel: View {
    @EnvironmentObject var e: Editor
    let close: () -> Void
    @AppStorage("autoVibe") private var vibe = AutoEdit.Vibe.punchy
    @AppStorage("autoCaptions") private var captions = true
    @AppStorage("autoMusic") private var music = true
    @AppStorage("autoEmoji") private var emoji = true
    @AppStorage("captionLanguage") private var lang = Captions.Language.si
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) { ForEach(AutoEdit.Vibe.allCases) { v in cell(v) } }
            HStack(spacing: 8) { Tick(name: "Captions", on: $captions); Tick(name: "Music", on: $music); Tick(name: "Emoji", on: $emoji) }
            Button("Edit it for me") { close(); e.autoEdit(.init(vibe: vibe, captions: captions, music: music, emoji: emoji, language: lang)) }.buttonStyle(BigButton()).accessibilityIdentifier("runAuto")
            Hint(L("කතාවක් තියෙනවා නම් නිශ්ශබ්ද තැන් කපනවා. නැත්නම් හොඳම තැන් music එකට කපනවා.", "If someone talks, the pauses go. If not, the best moments are cut to the music."))
        }.padding(.horizontal, 18).padding(.top, 4)
    }
    private func cell(_ v: AutoEdit.Vibe) -> some View {
        let on = v == vibe
        return Button { Haptic.select(); vibe = v } label: {
            VStack(spacing: 8) { Image(systemName: v.icon).font(.system(size: 19)).frame(height: 22); Text(v.name).font(.system(size: 12, weight: .medium)) }.frame(maxWidth: .infinity, minHeight: 72).foregroundStyle(on ? Theme.ink : Theme.text).background(on ? Color.white : Theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }.buttonStyle(Press())
    }
}

// MARK: ask
@MainActor final class Dictation: ObservableObject {
    @Published private(set) var on = false
    @Published private(set) var working = false
    private var rec: AVAudioRecorder?
    func start(_ e: Editor) async {
        guard await AVAudioApplication.requestRecordPermission() else { e.problem = L("Microphone අවසරය නැහැ. iPhone Settings → SwiftCut වලින් දෙන්න.", "SwiftCut can't use the microphone. Allow it in iPhone Settings → SwiftCut."); return }
        do {
            e.pause(); let s = AVAudioSession.sharedInstance(); try s.setCategory(.playAndRecord, options: [.defaultToSpeaker]); try s.setActive(true)
            let r = try AVAudioRecorder(url: FileManager.default.temporaryDirectory.appendingPathComponent("ask.m4a"), settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1])
            guard r.record(forDuration: 20) else { throw CocoaError(.fileWriteUnknown) }; rec = r; on = true
        } catch { e.problem = error.localizedDescription }
    }
    func stop(_ e: Editor) async -> String? {
        guard let r = rec else { return nil }
        r.stop(); rec = nil; on = false; working = true; defer { working = false }; try? AVAudioSession.sharedInstance().setCategory(.playback)
        do {
            let x = Captions.polish(try await Listen.samples(r.url)); guard !Listen.speech(x).isEmpty else { throw Captions.Failure.noSpeech }
            return try await Speech.transcribe(Listen.wav(x[...]), language: .si, length: Double(x.count) / Listen.rate).map(\.text).joined(separator: " ")
        } catch { e.problem = error.localizedDescription; return nil }
    }
}
struct AskPanel: View {
    @EnvironmentObject var e: Editor
    @StateObject private var mic = Dictation()
    @FocusState private var typing: Bool
    @State private var text = ""
    @State private var done: [String] = []
    @State private var thinking = false
    static let ideas = ["ටිකක් වේගවත් කරන්න", "සින්දුවේ සද්දෙ අඩු කරන්න", "නිශ්ශබ්ද තැන් කපන්න", "කළු සුදු කරන්න", "මුල් තත්පර 2 කපන්න", "Captions දාන්න", "හෙල්ලෙන එක හදන්න", "\"සුබ උදෑසනක්\" කියලා ලියන්න", "YouTube size එකට හදන්න"]
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                TextField(L("මොනවද කරන්න ඕන?", "What should I do?"), text: $text).font(.system(size: 16)).focused($typing).submitLabel(.send).onSubmit { send(text) }.padding(.horizontal, 14).frame(height: 46).background(Theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous)).accessibilityIdentifier("ask")
                Button { if text.isEmpty { Task { if mic.on { if let s = await mic.stop(e) { text = s; send(s) } } else { await mic.start(e) } } } else { send(text) } } label: {
                    Group { if thinking || mic.working { ProgressView().tint(.white) } else { Image(systemName: text.isEmpty ? (mic.on ? "stop.fill" : "mic.fill") : "arrow.up").font(.system(size: 17, weight: .semibold)) } }
                        .foregroundStyle(.white).frame(width: 46, height: 46).background(mic.on ? Color.red : Theme.accent, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }.buttonStyle(Press()).disabled(thinking || mic.working).accessibilityLabel(text.isEmpty ? L("කතා කරන්න", "Speak") : L("කරන්න", "Do it")).accessibilityIdentifier("askSend")
            }.padding(.horizontal, 18)
            if !e.typing {
                if !done.isEmpty { ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 6) { ForEach(Array(done.enumerated()), id: \.offset) { _, s in Label(s, systemImage: "checkmark").font(.system(size: 12, weight: .medium)).padding(.horizontal, 11).frame(height: 30).background(Theme.accent.opacity(0.22), in: Capsule()) } }.padding(.horizontal, 18) } }
                ScrollView { Flow(spacing: 7) { ForEach(AskPanel.ideas, id: \.self) { s in Button { text = s; send(s) } label: { Text(s).font(.system(size: 13)).padding(.horizontal, 12).frame(height: 34).background(Theme.raised, in: Capsule()) }.buttonStyle(Press()).foregroundStyle(Theme.text) } }.padding(.horizontal, 18) }
            }
        }.onChange(of: typing) { _, v in e.typing = v; if v { e.pause() } }.onDisappear { e.typing = false; if mic.on { Task { _ = await mic.stop(e) } } }
    }
    private func send(_ s: String) {
        let s = s.trimmingCharacters(in: .whitespacesAndNewlines); guard !s.isEmpty, !thinking else { return }
        typing = false; thinking = true
        Task {
            defer { thinking = false }
            do {
                let c = try await Command.plan(s); guard !c.isEmpty else { e.note = L("ඒක තේරුණේ නැහැ. වෙන විදියකට කියලා බලන්න.", "I didn't get that. Try saying it another way."); return }
                await e.carry(c); done = c.map(\.label); text = ""
            } catch { e.problem = error.localizedDescription }
        }
    }
}
/// Lays things out like words in a paragraph.
struct Flow: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(proposal.width ?? 320, subviews).size }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { let p = place(b.width, subviews).points; for (i, s) in subviews.enumerated() { s.place(at: CGPoint(x: b.minX + p[i].x, y: b.minY + p[i].y), proposal: .unspecified) } }
    private func place(_ w: CGFloat, _ v: Subviews) -> (size: CGSize, points: [CGPoint]) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, out: [CGPoint] = []
        for s in v { let k = s.sizeThatFits(.unspecified); if x > 0, x + k.width > w { x = 0; y += row + spacing; row = 0 }; out.append(CGPoint(x: x, y: y)); x += k.width + spacing; row = max(row, k.height) }
        return (CGSize(width: w, height: y + row), out)
    }
}

// MARK: AI voice
struct SpeakPanel: View {
    @EnvironmentObject var e: Editor
    let close: () -> Void
    @FocusState private var typing: Bool
    @State private var text = ""
    @AppStorage("speaker") private var who = "Kore"
    @AppStorage("tone") private var tone = Cloud.Tone.natural
    @AppStorage("speakCaptions") private var captions = true
    @State private var settings = false
    var body: some View {
        VStack(spacing: 10) {
            TextField(L("කියවන්න ඕන දේ ලියන්න", "What should it say?"), text: $text, axis: .vertical).font(.system(size: 16)).lineLimit(1...2).focused($typing).padding(.horizontal, 14).padding(.vertical, 11).background(Theme.raised, in: RoundedRectangle(cornerRadius: 11, style: .continuous)).padding(.horizontal, 18).accessibilityIdentifier("speakText")
            if !e.typing {
                Strip(Cloud.speakers, now: Cloud.speakers.first { $0.id == who }, name: \.name) { who = $0.id }
                Strip(Cloud.Tone.allCases, now: tone, name: \.name) { tone = $0 }
                HStack(spacing: 8) {
                    Tick(name: "Captions", on: $captions).frame(width: 124)
                    if Cloud.canSpeak { Button("Create voice") { let s = text.trimmingCharacters(in: .whitespacesAndNewlines); guard !s.isEmpty else { typing = true; return }; close(); e.speak(String(s.prefix(1500)), as: who, tone, captions: captions) }.buttonStyle(BigButton()) }
                    else { Button("Add Gemini key") { settings = true }.buttonStyle(BigButton()).accessibilityIdentifier("needKey") }
                }.padding(.horizontal, 18)
                Hint(Cloud.canSpeak ? L("AI වලින් හදපු කටහඬක් කියලා post එකේ කියන්න.", "Say in your post that the voice is made by AI.") : L("AI voice වලට ඔයාගේම Gemini key එකක් ඕන. aistudio.google.com එකෙන් ගන්න පුළුවන්.", "AI voice needs your own Gemini key, from aistudio.google.com.")).padding(.horizontal, 18)
            }
        }.onChange(of: typing) { _, v in e.typing = v; if v { e.pause() } }.onDisappear { e.typing = false }
        .onAppear { if text.isEmpty, let t = e.text { text = t.text } }
        .sheet(isPresented: $settings) { NavigationStack { SettingsView() } }
    }
}

// MARK: translate
struct TranslatePanel: View {
    @EnvironmentObject var e: Editor
    let close: () -> Void
    @AppStorage("translateTo") private var to = Captions.Language.en
    @AppStorage("translateBoth") private var both = true
    private var has: Bool { e.project.texts.contains(where: \.isCaption) }
    var body: some View {
        VStack(spacing: 12) {
            Strip(Captions.Language.allCases, now: to, name: \.name) { to = $0 }
            Strip([true, false], now: both, name: { $0 ? L("භාෂා දෙකම", "Both languages") : L("පරිවර්තනය විතරක්", "Translation only") }) { both = $0 }
            HStack(spacing: 8) {
                if e.project.texts.contains(where: { $0.under == true }) { Button("Remove") { e.edit { p in p.texts.removeAll { $0.under == true } } }.buttonStyle(BigButton(fill: Theme.raised, ink: Theme.text)) }
                Button("Translate") { let l = to, b = both; close(); Task { await e.translate(l, both: b) } }.buttonStyle(BigButton()).disabled(!has).opacity(has ? 1 : 0.4).accessibilityIdentifier("runTranslate")
            }.padding(.horizontal, 18)
            Hint(has ? L("යන්නේ captions වල text එක විතරයි.", "Only the caption text is sent.") : L("මුලින් captions හදන්න.", "Make captions first.")).padding(.horizontal, 18)
        }.padding(.top, 2)
    }
}

// MARK: retouch and remove
struct RetouchPanel: View {
    @EnvironmentObject var e: Editor
    private func slide(_ n: String, _ k: WritableKeyPath<Retouch, Double>, _ r: Retouch) -> some View { Slide(n, r[keyPath: k], 0...1, percent: true, rest: 0) { v in e.liveClip { var x = $0.retouch ?? Retouch(smooth: 0, light: 0, even: 0, eyes: 0); x[keyPath: k] = v; $0.retouch = x } } }
    var body: some View {
        if let c = e.clip {
            let r = c.retouch ?? Retouch(smooth: 0, light: 0, even: 0, eyes: 0)
            VStack(spacing: 0) {
                Strip([0, 1, 2], now: c.retouch == nil ? 0 : c.retouch == Retouch() ? 1 : c.retouch == RetouchPanel.full ? 2 : nil, name: { ["Off", "Natural", "Glow"][$0] }) { (i: Int) in e.liveClip { $0.retouch = i == 0 ? nil : i == 1 ? Retouch() : RetouchPanel.full }; e.settle() }.padding(.bottom, 4)
                Group { slide("Smooth", \.smooth, r); slide("Even tone", \.even, r); slide("Brighten", \.light, r); slide("Eyes", \.eyes, r) }.padding(.horizontal, 18)
            }
        }
    }
    static let full = Retouch(smooth: 0.85, light: 0.45, even: 0.6, eyes: 0.5)
}
struct ErasePanel: View {
    @EnvironmentObject var e: Editor
    let target: CGRect, close: () -> Void
    @AppStorage("eraseMoves") private var moves = false
    private var video: Bool { e.clip?.media.kind == .video }
    var body: some View {
        VStack(spacing: 10) {
            Hint(L("අයින් කරන්න ඕන දේ නිල් කොටුවෙන් සම්පූර්ණයෙන්ම වහන්න", "Cover the whole thing with the blue box"))
            if video { Toggle(L("ඒක වීඩියෝ එකේ එහෙ මෙහෙ යනවා", "It moves around in the video"), isOn: $moves).font(.system(size: 14)).tint(Theme.accent) }
            Button("Remove it") { let t = target, m = moves && video; close(); e.erase(t, moves: m) }.buttonStyle(BigButton()).accessibilityIdentifier("runErase")
        }.padding(.horizontal, 18)
    }
}

// MARK: editing by words
struct WordEditor: View {
    @EnvironmentObject var e: Editor
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Set<Int> = []
    @State private var from: Int?
    @AppStorage("captionLanguage") private var lang = Captions.Language.si
    var body: some View {
        let t = Transcript(e.project), junk = t.filler.union(t.repeats)
        VStack(spacing: 0) {
            HStack {
                Text("Edit by words").font(.system(size: 18, weight: .semibold)); Spacer()
                Button { e.undo(); chosen = [] } label: { Image(systemName: "arrow.uturn.backward").frame(width: 40, height: 44) }.disabled(!e.canUndo).opacity(e.canUndo ? 1 : 0.3).accessibilityLabel("Undo")
                Button(L("හරි", "Done")) { dismiss() }.font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent).frame(height: 44).padding(.leading, 6).accessibilityIdentifier("wordsDone")
            }.padding(.horizontal, 18).padding(.top, 10)
            if t.items.isEmpty {
                Spacer()
                VStack(spacing: 14) {
                    Text(L("මුලින් කතාව text වලට හරවන්න ඕන. ඊට පස්සේ වචනයක් මැකුවම වීඩියෝ එකෙනුත් කැපෙනවා.", "First the speech has to become text. After that, deleting a word cuts it from the video.")).font(.system(size: 14)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center)
                    Button("Transcribe") { let l = lang; dismiss(); Task { await e.quickCaptions(l) } }.buttonStyle(BigButton())
                }.padding(.horizontal, 32); Spacer()
            } else {
                HStack(spacing: 8) {
                    clean(L("අනවශ්‍ය වචන", "Filler words"), junk); clean(L("නිහඬ තැන්", "Pauses"), t.pauses); Spacer()
                }.padding(.horizontal, 18).padding(.bottom, 8)
                ScrollView { Flow(spacing: 5) { ForEach(t.items) { w in word(w, junk.contains(w.id)) } }.padding(.horizontal, 18).padding(.bottom, 90) }
            }
        }
        .overlay(alignment: .bottom) { if !chosen.isEmpty {
            HStack(spacing: 10) {
                Text(L("\(chosen.count)ක් තේරුවා", "\(chosen.count) selected")).font(.system(size: 14)); Spacer()
                Button(L("අතහරින්න", "Clear")) { chosen = []; from = nil }.font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.quiet).frame(height: 40)
                Button { let c = chosen; chosen = []; from = nil; e.cutWords(c) } label: { Label("Cut", systemImage: "scissors").font(.system(size: 15, weight: .semibold)).padding(.horizontal, 18).frame(height: 40).background(Color.red, in: RoundedRectangle(cornerRadius: 10, style: .continuous)) }.buttonStyle(Press()).accessibilityIdentifier("cutWords")
            }.padding(.horizontal, 18).padding(.vertical, 12).background(Theme.raised).transition(.move(edge: .bottom))
        } }
        .background(Theme.surface.ignoresSafeArea()).foregroundStyle(Theme.text).animation(.easeOut(duration: 0.18), value: chosen.isEmpty)
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible).presentationBackgroundInteraction(.enabled(upThrough: .medium))
    }
    private func clean(_ n: String, _ ids: Set<Int>) -> some View {
        Button { Haptic.select(); chosen = ids } label: { Text("\(n) \(ids.count)").font(.system(size: 13, weight: .medium)).padding(.horizontal, 13).frame(height: 34).background(Theme.raised, in: Capsule()) }.buttonStyle(Press()).disabled(ids.isEmpty).opacity(ids.isEmpty ? 0.4 : 1)
    }
    /// A tap chooses a word and moves the picture there; a second tap further on chooses everything between.
    private func word(_ w: Transcript.Item, _ junk: Bool) -> some View {
        let on = chosen.contains(w.id)
        return Button {
            Haptic.select(); e.pause(); e.seek(w.start + 0.02)
            if on { chosen.remove(w.id); from = nil } else if let f = from, f != w.id, abs(f - w.id) < 400 { chosen.formUnion(min(f, w.id)...max(f, w.id)); from = nil } else { chosen.insert(w.id); from = w.id }
        } label: {
            Text(w.text).font(.system(size: w.pause ? 11 : 17, weight: w.pause ? .medium : .regular)).foregroundStyle(on ? .white : w.pause ? Theme.quiet : Theme.text).strikethrough(on).underline(junk && !on, color: .orange)
                .padding(.horizontal, w.pause ? 8 : 5).frame(height: 34).background(on ? Color.red.opacity(0.75) : w.pause ? Theme.raised : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}
