import Foundation
import CoreGraphics

/// Everything a project holds. Plain values, so undo is a copy and the renderer can never see a half-made edit.
enum MediaKind: String, Codable { case video, photo }

struct Media: Codable, Equatable {
    var file: String
    var kind: MediaKind
    var duration: Double      // photos: 0
    var width: Double
    var height: Double
    var hasAudio: Bool
}

struct Pose: Codable, Equatable {
    var x = 0.0, y = 0.0          // offset from the centre, as a share of the canvas width / height; +y is down
    var scale = 1.0
    var rotation = 0.0            // degrees, clockwise
    var opacity = 1.0
    static func mix(_ a: Pose, _ b: Pose, _ f: Double) -> Pose {
        func m(_ p: Double, _ q: Double) -> Double { p + (q - p) * f }
        return Pose(x: m(a.x, b.x), y: m(a.y, b.y), scale: m(a.scale, b.scale), rotation: m(a.rotation, b.rotation), opacity: m(a.opacity, b.opacity))
    }
}

/// How the movement from one keyframe to the next is paced.
enum Ease: Int, Codable, CaseIterable { case smooth, linear, slowIn, slowOut, overshoot
    func at(_ x: Double) -> Double {
        switch self {
        case .smooth: return x * x * (3 - 2 * x)
        case .linear: return x
        case .slowIn: return x * x * x
        case .slowOut: return 1 - pow(1 - x, 3)
        case .overshoot: let c = 1.70158; return 1 + (c + 1) * pow(x - 1, 3) + c * pow(x - 1, 2)
        }
    }
}
struct Key: Codable, Equatable { var t: Double; var pose: Pose; var ease: Ease? }

/// Fields added after 1.0 are read as their starting value when an older project doesn't have them.
protocol Fallback { static var fallback: Self { get } }
extension Array: Fallback { static var fallback: [Element] { [] } }
@propertyWrapper struct Added<T: Codable & Equatable & Fallback>: Codable, Equatable {
    var wrappedValue: T
    init(wrappedValue: T) { self.wrappedValue = wrappedValue }
    init(from d: Decoder) throws { wrappedValue = try T(from: d) }
    func encode(to e: Encoder) throws { try wrappedValue.encode(to: e) }
}
extension KeyedDecodingContainer {
    func decode<T>(_ type: Added<T>.Type, forKey k: Key) throws -> Added<T> { try decodeIfPresent(type, forKey: k) ?? Added(wrappedValue: T.fallback) }
}

/// Eight colour ranges, each with its own hue, saturation and lightness; every value is -1...1.
struct HSL: Codable, Equatable { var h = 0.0, s = 0.0, l = 0.0
    static let hues: [Double] = [0, 30, 60, 120, 180, 220, 270, 315]
}
/// Tone curves: the height at 0, 25, 50, 75 and 100% for brightness, red, green and blue.
struct Grade: Codable, Equatable {
    static let flat = [0, 0.25, 0.5, 0.75, 1.0]
    var curves = Array(repeating: Grade.flat, count: 4)
    var hsl = Array(repeating: HSL(), count: 8)
    var lut: String?
    var lutAmount = 1.0
    var isFlat: Bool { lut == nil && curves.allSatisfy { $0 == Grade.flat } && hsl.allSatisfy { $0 == HSL() } }
}
enum MaskShape: String, Codable, CaseIterable { case none, line, mirror, circle, rect, heart, star }
enum VoiceFx: String, Codable, CaseIterable { case none, deep, high, robot, phone, megaphone, hall, echo }
/// A processed copy of a sound, and how it was made.
struct SoundWork: Codable, Equatable { var file: String; var noise = 0.0; var fx = VoiceFx.none }
struct Retouch: Codable, Equatable { var smooth = 0.5, light = 0.2, even = 0.3, eyes = 0.2 }
struct Stab: Codable, Equatable { var file: String; var strength = 0.5 }
enum LoopAnim: String, Codable, CaseIterable { case beat, wiggle, float, shake, spin }
enum Badge: String, Codable, CaseIterable { case pill, bubble, burst, ribbon, stamp }
enum Drawn: String, Codable, CaseIterable { case arrow, curve, circle, box, underline, line, highlight, cross, check, spark, heart, star, bolt }
struct Mask: Codable, Equatable {
    var shape = MaskShape.none
    var x = 0.0, y = 0.0, w = 0.6, h = 0.6      // shares of the picture
    var rotation = 0.0, feather = 0.05, round = 0.1
    var inverted = false
}
struct Pro: Codable, Equatable, Fallback {
    static let fallback = Pro()
    var grade = Grade()
    var mask = Mask()
    var fxAmount = 1.0
}
/// An effect over the whole picture for a stretch of time.
struct FxItem: Codable, Equatable, Identifiable {
    var id = UUID()
    var fx: Fx
    var start: Double
    var duration: Double
    var amount = 1.0
    var end: Double { start + duration }
}

enum Keys {
    /// Eased value at `t`; `rest` is used when there are no keyframes.
    static func value(_ keys: [Key], rest: Pose, at t: Double) -> Pose {
        guard let first = keys.first, let last = keys.last else { return rest }
        if t <= first.t { return first.pose }
        if t >= last.t { return last.pose }
        for i in 1..<keys.count where t <= keys[i].t {
            let a = keys[i - 1], b = keys[i]
            let f = (t - a.t) / max(0.0001, b.t - a.t)
            return Pose.mix(a.pose, b.pose, (a.ease ?? .smooth).at(f))
        }
        return last.pose
    }
    static func set(_ keys: inout [Key], at t: Double, pose: Pose) {
        if let i = keys.firstIndex(where: { abs($0.t - t) < 0.05 }) { keys[i].pose = pose }
        else { keys.append(Key(t: t, pose: pose)); keys.sort { $0.t < $1.t } }
    }
}

struct Adjust: Codable, Equatable {   // all -1...1, 0 is untouched
    var brightness = 0.0, contrast = 0.0, saturation = 0.0, warmth = 0.0, highlights = 0.0, shadows = 0.0, sharpen = 0.0, vignette = 0.0
}

enum Look: String, Codable, CaseIterable { case none, vivid, warm, cool, film, teal, mono, noir, fade, sunset, dreamy, crisp, portrait, golden, moody, emerald, ocean, rose, vintage, chrome, midnight, pastel, bleach, cinnamon, silver, neon }
enum Fx: String, Codable, CaseIterable { case none, pulse, shake, rgb, glitch, vhs, flash, strobe, mirror, drift, blurIn, soul, zoomBlur, kaleido, pixel, halftone, edges, grain, leak, bars, spectrum, bulge, motion, dim }
enum Blend: String, Codable, CaseIterable { case normal, screen, multiply, overlay, softLight, add, darken, lighten, difference }
enum TransitionKind: String, Codable, CaseIterable { case none, dissolve, slide, slideUp, push, zoom, spin, wipe, circle, blur, flash, glitch, whip, pushUp, warp, pixel, split, blinds, ink, fadeBlack }
struct Transition: Codable, Equatable { var kind = TransitionKind.none; var duration = 0.5 }

struct Chroma: Codable, Equatable { var hue = 120.0; var tolerance = 0.35; var softness = 0.12 }

struct Clip: Codable, Equatable, Identifiable {
    var id = UUID()
    var media: Media
    var start = 0.0               // overlays only; main clips follow each other
    var sourceStart = 0.0
    var sourceDuration: Double    // photos: how long it shows
    var speed = 1.0
    var curve: [Double] = []      // speed multipliers spread evenly over the source; empty = constant
    var volume = 1.0
    var pose = Pose()
    var keys: [Key] = []
    var fill = false
    var flipped = false
    var quarterTurns = 0
    var look = Look.none
    var lookAmount = 1.0
    var adjust = Adjust()
    var fx = Fx.none
    var cutout = false
    var chroma: Chroma?
    var blend = Blend.normal
    var transition = Transition()
    @Added var pro = Pro()
    var sound: SoundWork?
    var stab: Stab?
    var retouch: Retouch?

    static let curvePieces = 24
    func multiplier(_ f: Double) -> Double {
        guard curve.count > 1 else { return curve.first ?? 1 }
        let p = min(max(f, 0), 1) * Double(curve.count - 1), i = min(Int(p), curve.count - 2)
        return curve[i] + (curve[i + 1] - curve[i]) * (p - Double(i))
    }
    /// Constant-speed pieces: how much source each one uses and how long it lasts on the timeline.
    var pieces: [(source: Double, length: Double)] {
        if media.kind == .photo { return [(sourceDuration, sourceDuration)] }
        if curve.isEmpty { return [(sourceDuration, sourceDuration / speed)] }
        let n = Clip.curvePieces, s = sourceDuration / Double(n)
        return (0..<n).map { i in (s, s / max(0.05, speed * multiplier((Double(i) + 0.5) / Double(n)))) }
    }
    var duration: Double { pieces.reduce(0) { $0 + $1.length } }
    func pose(at t: Double) -> Pose { Keys.value(keys, rest: pose, at: t) }

    /// Source seconds (from sourceStart) shown at `t` seconds into the clip.
    func sourceOffset(at t: Double) -> Double {
        var left = t, src = 0.0
        for p in pieces {
            if left <= p.length { return src + p.source * (left / max(0.0001, p.length)) }
            left -= p.length; src += p.source
        }
        return src
    }
    /// Cuts the clip at `t` seconds from its beginning.
    func split(at t: Double) -> (Clip, Clip)? {
        guard t > 0.08, t < duration - 0.08 else { return nil }
        let src = sourceOffset(at: t), f = src / sourceDuration
        var a = self, b = self
        a.sourceDuration = src; b.sourceDuration = sourceDuration - src; b.sourceStart += media.kind == .photo ? 0 : src
        b.id = UUID(); b.start = start + t
        if !curve.isEmpty {
            let n = 9
            a.curve = (0..<n).map { multiplier(f * Double($0) / Double(n - 1)) }
            b.curve = (0..<n).map { multiplier(f + (1 - f) * Double($0) / Double(n - 1)) }
        }
        if !keys.isEmpty {
            let mid = pose(at: t)
            a.keys = keys.filter { $0.t < t - 0.05 } + [Key(t: t, pose: mid)]
            b.keys = [Key(t: 0, pose: mid)] + keys.filter { $0.t > t + 0.05 }.map { Key(t: $0.t - t, pose: $0.pose) }
        }
        a.transition = Transition()
        return (a, b)
    }
}

enum TextAnim: String, Codable, CaseIterable { case none, fade, pop, rise, typewriter, bounce, slide, zoomOut, spin, wave, flicker }
struct TextExtra: Codable, Equatable, Fallback { static let fallback = TextExtra(); var second = ""; var glow = 0.0; var tracking = 0.0; var leading = 0.0; var out: TextAnim?; var loop: LoopAnim?; var badge: Badge?; var drawn: Drawn? }
enum WordStyle: String, Codable, CaseIterable { case none, colour, box, grow, oneByOne }

struct TextStyle: Codable, Equatable {
    var font = "SCSans"
    var size = 74.0               // in 1080ths of the canvas width
    var color = "FFFFFF"
    var stroke = "000000"
    var strokeWidth = 0.0         // 0...1
    var background = ""           // empty = none
    var shadow = true
    var align = 1                 // 0 left, 1 centre, 2 right
    var spoken = "FFC53D"         // colour of the word being said
    var words = WordStyle.none
    var anim = TextAnim.none
    @Added var extra = TextExtra()
}

struct Word: Codable, Equatable { var text: String; var t: Double; var d: Double }   // times from the start of the text

struct TextItem: Codable, Equatable, Identifiable {
    var id = UUID()
    var text: String
    var start: Double
    var duration: Double
    var style = TextStyle()
    var pose = Pose()
    var keys: [Key] = []
    var words: [Word] = []
    var isCaption = false
    var sticker: Bool?
    var under: Bool?              // the second language, shown below a caption
    func pose(at t: Double) -> Pose { Keys.value(keys, rest: pose, at: t) }
    var end: Double { start + duration }
}

struct AudioItem: Codable, Equatable, Identifiable {
    var id = UUID()
    var file: String
    var name: String
    var total: Double
    var start = 0.0
    var sourceStart = 0.0
    var duration: Double
    var volume = 1.0
    var fadeIn = 0.0
    var fadeOut = 0.0
    var beats: [Double] = []      // in source seconds
    var sound: SoundWork?
    var auto: Bool?               // put there by One-tap edit
    var end: Double { start + duration }
}

enum Aspect: String, Codable, CaseIterable {
    case tall = "9:16", feed = "4:5", square = "1:1", wide = "16:9"
    var size: CGSize {
        switch self {
        case .tall: return CGSize(width: 1080, height: 1920)
        case .feed: return CGSize(width: 1080, height: 1350)
        case .square: return CGSize(width: 1080, height: 1080)
        case .wide: return CGSize(width: 1920, height: 1080)
        }
    }
}

struct Project: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var modified = Date()
    var aspect = Aspect.tall
    var background = "000000"     // "blur" = blurred copy of the clip
    var clips: [Clip] = []
    var overlays: [Clip] = []
    var texts: [TextItem] = []
    var audios: [AudioItem] = []
    @Added var effects: [FxItem] = []
    var duck: Double?             // how far music drops while someone speaks, 0...1

    struct Placed { var clip: Clip; var start: Double; var into: Transition?; var out: Transition?; var end: Double { start + clip.duration } }

    /// Main clips with their start times. A transition overlaps its two clips and never takes more than 45% of either.
    var layout: [Placed] {
        var out: [Placed] = [], at = 0.0, into: Transition?
        for (i, c) in clips.enumerated() {
            var tr: Transition?
            if i + 1 < clips.count, c.transition.kind != .none {
                let d = min(c.transition.duration, c.duration * 0.45, clips[i + 1].duration * 0.45)
                tr = Transition(kind: c.transition.kind, duration: d)
            }
            out.append(Placed(clip: c, start: at, into: into, out: tr))
            at += c.duration - (tr?.duration ?? 0)
            into = tr
        }
        return out
    }
    var mainEnd: Double { layout.last?.end ?? 0 }
    var duration: Double {
        let o = overlays.map { $0.start + $0.duration }.max() ?? 0
        let t = texts.map(\.end).max() ?? 0
        // Music longer than the picture doesn't make the video longer; with no picture at all it does.
        let v = max(mainEnd, o, t)
        return v > 0 ? v : (audios.map(\.end).max() ?? 0)
    }
    var isEmpty: Bool { clips.isEmpty && overlays.isEmpty && texts.isEmpty && audios.isEmpty }

    /// Puts items that overlap in time on different rows.
    static func lanes<T>(_ items: [T], start: (T) -> Double, end: (T) -> Double) -> [[T]] {
        var rows: [[T]] = []
        for it in items.sorted(by: { start($0) < start($1) }) {
            if let r = rows.firstIndex(where: { end($0.last!) <= start(it) + 0.001 }) { rows[r].append(it) } else { rows.append([it]) }
        }
        return rows
    }
}
