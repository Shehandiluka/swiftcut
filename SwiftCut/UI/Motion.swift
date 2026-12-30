import AVFoundation
import CoreImage
import SwiftUI

/// Moving previews, drawn by the same engine that makes the video, so what you see in a list is what you get.
actor MotionMaker {
    static let shared = MotionMaker()
    /// For the one preview that fills the screen, so it never waits behind a list.
    static let front = MotionMaker()
    private var made: [String: [UIImage]] = [:], order: [String] = [], bytes = 0
    func frames(_ key: String, count: Int, size: CGSize, draw: @Sendable (Int) -> CIImage?) -> [UIImage] {
        if let m = made[key] { return m }
        var out: [UIImage] = []
        for i in 0..<count {
            if Task.isCancelled { return [] }
            if let c = draw(i), let g = Compositor.context.createCGImage(c, from: CGRect(origin: .zero, size: size), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) { out.append(UIImage(cgImage: g)) }
        }
        made[key] = out; order.append(key); bytes += out.count * Int(size.width * size.height) * 4
        while bytes > 110_000_000, order.count > 1 { let k = order.removeFirst(); bytes -= (made[k]?.count ?? 0) * Int((made[k]?.first?.size.width ?? 0) * (made[k]?.first?.size.height ?? 0)) * 4; made[k] = nil }
        return out
    }
}
enum Samples {
    static let names = ["dawn", "sea", "city", "hills", "night", "dunes"]
    static func url(_ i: Int) -> URL? { Bundle.main.url(forResource: names[((i % names.count) + names.count) % names.count], withExtension: "jpg") }
    static func image(_ i: Int, _ size: CGSize) -> CIImage? { url(i).flatMap(Scene.photo).map { Scene.put($0, Pose(), size, fill: true).cropped(to: CGRect(origin: .zero, size: size)) } }
}

struct Loop10: View {
    let key: String, count: Int, size: CGSize
    var fps = 10.0
    var maker = MotionMaker.shared
    let draw: @Sendable (Int) -> CIImage?
    @State private var frames: [UIImage] = []
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        ZStack {
            Theme.raised
            if frames.count > 1, !still {
                TimelineView(.periodic(from: .now, by: 1 / fps)) { t in Image(uiImage: frames[Int(t.date.timeIntervalSinceReferenceDate * fps) % frames.count]).resizable().scaledToFill() }
            } else if let f = frames.first { Image(uiImage: f).resizable().scaledToFill() }
        }.task(id: key) {
            // A still for every tile first, then the movement, one tile at a time.
            if count > 1 { let one = await maker.frames(key + "#", count: 1, size: size) { _ in draw(count / 3) }; if Task.isCancelled { return }; if frames.isEmpty { frames = one } }
            let all = await maker.frames(key, count: count, size: size, draw: draw)
            if !all.isEmpty { frames = all }
        }
    }
}

/// The picture used in effect and transition lists: a frame of the user's own clip, or a sample until there is one.
struct PreviewSource: Equatable { var id = "sample"; var image: CIImage?
    func fitted(_ s: CGSize) -> CIImage? { image.map { Scene.put($0, Pose(), s, fill: true).cropped(to: CGRect(origin: .zero, size: s)) } ?? Samples.image(0, s) } }
struct FxPreview: View {
    let fx: Fx, source: PreviewSource
    private let s = CGSize(width: 132, height: 132)
    var body: some View { Loop10(key: "fx-\(fx.rawValue)-\(source.id)", count: fx == .none ? 1 : 18, size: s, fps: 12) { i in source.fitted(s).map { ImageWork.fx($0, fx, t: Double(i) / 12, length: 1.5) } } }
}
struct TransitionPreview: View {
    let kind: TransitionKind, source: PreviewSource
    private let s = CGSize(width: 132, height: 132)
    var body: some View {
        Loop10(key: "tr-\(kind.rawValue)-\(source.id)", count: kind == .none ? 1 : 16, size: s, fps: 12) { i in
            guard let a = source.fitted(s), let b = Samples.image(1, s) else { return nil }
            let p = min(1, max(0, (Double(i) - 3) / 10)), c = CGRect(origin: .zero, size: s)
            if kind == .none || p == 0 { return a }
            let x = Scene.transition(a, kind, p, entering: false, c), y = Scene.transition(b, kind, p, entering: true, c)
            return (kind == .split ? x.composited(over: y) : y.composited(over: x)).composited(over: CIImage(color: .black)).cropped(to: c)
        }
    }
}
struct TextPreview: View {
    let style: TextStyle, text: String, id: String
    private let s = CGSize(width: 208, height: 116)
    var body: some View {
        Loop10(key: "tx-\(id)-\(text)-\(style)", count: 20, size: s) { i in
            var st = style; st.size = min(st.size, 104) * 2.15; if st.words == .oneByOne { st.size *= 1.3 }
            let parts = text.split(separator: " ").map(String.init), each = 2.0 / Double(max(1, parts.count))
            let item = TextItem(text: text, start: 0, duration: 2, style: st, words: st.words == .none ? [] : parts.enumerated().map { Word(text: $1, t: Double($0) * each, d: each) })
            let t = Double(i) / 10, base = CIImage(color: CIColor(red: 0.17, green: 0.18, blue: 0.21)).cropped(to: CGRect(origin: .zero, size: s))
            guard let img = TextDrawing.image(item, at: t, canvas: s) else { return base }
            let p = TextDrawing.animated(Pose(scale: min(1, 190.0 / max(1.0, Double(img.extent.width)))), st.anim, out: st.extra.out, t: t, length: 2)
            return Scene.put(TextDrawing.moving(img, st, t: t), p, s, fill: false, natural: true).composited(over: base)
        }
    }
}
/// Plays a template's first seconds with sample pictures.
struct TemplateMotion: View {
    let t: Template
    var large = false
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View { if let u = MotionTemplates.film(t), !calm { LoopFilm(url: u, sound: large) } else { drawn } }
    @ViewBuilder private var drawn: some View {
        let full = t.aspect.size, w: CGFloat = large ? 270 : 162, s = CGSize(width: w, height: (w * full.height / full.width).rounded())
        Loop10(key: "tp-\(t.id)-\(large)", count: min(large ? 80 : 50, max(8, Int(t.length * 10))), size: s, maker: large ? .front : .shared) { i in TemplateMotion.scene(t).render(at: Double(i) / 10 + 0.02, size: s) { _ in nil } }
    }
    nonisolated static func scene(_ t: Template) -> Scene {
        var p = Project(name: ""); p.clips = t.slots.map { x in var c = Template.empty(x); c.fx = x.fx; c.look = x.look; c.fill = true; c.move = x.move ?? x.clip?.move; return c }
        let first = BuiltIn.all.firstIndex { $0.name == t.name }.map { $0 * 5 + $0 / 6 } ?? 0
        let layers = p.layout.enumerated().map { i, x in Scene.Layer(clip: x.clip, start: x.start, length: x.clip.duration, track: nil, orient: .identity, photo: Samples.url(first + i), into: x.into, out: x.out) }
        return Scene(main: layers, overlays: [], texts: t.texts, background: "000000", best: false)
    }
}

/// A short film that plays over and over. With sound only where one film fills the screen, and a tap turns that off.
struct LoopFilm: View {
    let url: URL
    var sound = false
    @State private var quiet = false
    var body: some View {
        LoopLayer(url: url, muted: !sound || quiet).background(Theme.raised)
            .overlay(alignment: .bottomTrailing) { if sound { Button { quiet.toggle() } label: { Image(systemName: quiet ? "speaker.slash.fill" : "speaker.wave.2.fill").font(.system(size: 14)).foregroundStyle(.white).frame(width: 36, height: 36).background(.black.opacity(0.45), in: Circle()).frame(width: 52, height: 52) }.accessibilityLabel(quiet ? L("සද්දය දාන්න", "Turn sound on") : L("සද්දය නවත්තන්න", "Turn sound off")) } }
    }
}
struct LoopLayer: UIViewRepresentable {
    let url: URL, muted: Bool
    final class V: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        private let player = AVQueuePlayer(); private var loop: AVPlayerLooper?; private var now: URL?
        func show(_ u: URL, muted: Bool) {
            if !muted, player.isMuted || now == nil { try? AVAudioSession.sharedInstance().setCategory(.playback) }
            player.isMuted = muted
            if now != u {
                now = u; loop = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: u)); let l = layer as! AVPlayerLayer; l.player = player; l.videoGravity = .resizeAspectFill
                player.play()
            }
        }
        override func willMove(toWindow w: UIWindow?) { super.willMove(toWindow: w); if w == nil { player.pause() } else { player.play() } }
    }
    func makeUIView(context: Context) -> V { V() }
    func updateUIView(_ v: V, context: Context) { v.show(url, muted: muted) }
}
