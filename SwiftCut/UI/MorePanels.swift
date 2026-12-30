import SwiftUI

/// A small diamond that adds or removes a keyframe where the playhead is.
struct KeyMark: View {
    let on: Bool, label: String, act: () -> Void
    var body: some View { Button { Haptic.select(); act() } label: { Image(systemName: on ? "diamond.fill" : "diamond").font(.system(size: 15, weight: .medium)).foregroundStyle(on ? Theme.accent : Theme.text).frame(width: 44, height: 40) }.accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : []) }
}
/// Volume, which can also change along the way.
struct VolumePanel: View {
    @EnvironmentObject var e: Editor
    var body: some View { Inner(clock: e.clock) }
    private struct Inner: View {
        @EnvironmentObject var e: Editor
        @ObservedObject var clock: Clock
        var body: some View {
            VStack(spacing: 8) {
                HStack(spacing: 4) {
                    Slide("Level", e.volumeHere ?? 1, 0...2, percent: true, rest: 1) { e.setVolume($0) }
                    KeyMark(on: e.volumeKeyHere, label: L("Volume keyframe", "Volume keyframe")) { e.toggleVolumeKey() }
                }
                Text(e.volumeKeyed ? L("Playhead එක ගෙනියලා level එක වෙනස් කළාම අලුත් point එකක් හැදෙනවා", "Move the playhead and change the level to add another point") : L("◇ එකෙන් volume එක තැනින් තැන වෙනස් කරන්න පුළුවන්", "Use ◇ to change the volume along the way")).font(.system(size: 12)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center)
            }.padding(.horizontal, 18).padding(.top, 6)
        }
    }
}
struct LookStrength: View {
    @EnvironmentObject var e: Editor
    @ObservedObject var clock: Clock
    var body: some View { HStack(spacing: 4) { Slide("Intensity", e.lookHere, 0...1, percent: true) { e.setLook($0) }; KeyMark(on: e.lookKeyHere, label: L("Filter keyframe", "Filter keyframe")) { e.toggleLookKey() } } }
}

/// Which part of the picture is kept.
struct CropPanel: View {
    @EnvironmentObject var e: Editor
    private static let shapes: [(String, Double?)] = [("Free", nil), ("9:16", 9.0 / 16), ("4:5", 0.8), ("1:1", 1), ("16:9", 16.0 / 9)]
    var body: some View {
        if let c = e.clip {
            let k = c.crop?.safe ?? Crop()
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    ForEach(CropPanel.shapes, id: \.0) { n, r in Button { Haptic.select(); shape(r, c) } label: { Text(n).font(.system(size: 13, weight: .medium)).frame(maxWidth: .infinity, minHeight: 36).background(Theme.raised, in: RoundedRectangle(cornerRadius: 9, style: .continuous)) }.buttonStyle(Press()) }
                }
                Slide("Left", k.x, 0...0.9, percent: true, rest: 0) { v in change { let right = $0.x + $0.w; $0.x = min(v, right - 0.05); $0.w = right - $0.x } }
                Slide("Right", 1 - k.x - k.w, 0...0.9, percent: true, rest: 0) { v in change { $0.w = max(0.05, 1 - v - $0.x) } }
                Slide("Top", k.y, 0...0.9, percent: true, rest: 0) { v in change { let end = $0.y + $0.h; $0.y = min(v, end - 0.05); $0.h = end - $0.y } }
                Slide("Bottom", 1 - k.y - k.h, 0...0.9, percent: true, rest: 0) { v in change { $0.h = max(0.05, 1 - v - $0.y) } }
            }.padding(.horizontal, 18)
        }
    }
    private func change(_ f: @escaping (inout Crop) -> Void) { e.liveClip { var k = $0.crop?.safe ?? Crop(); f(&k); k = k.safe; $0.crop = k.isWhole ? nil : k } }
    /// The largest box of that shape in the middle of the picture.
    private func shape(_ r: Double?, _ c: Clip) {
        guard let r else { e.liveClip { $0.crop = nil }; e.settle(); return }
        var bare = c; bare.crop = nil; let s = bare.shown, now = Double(s.width) / max(1, Double(s.height))
        let k = now > r ? Crop(x: (1 - r / now) / 2, y: 0, w: r / now, h: 1) : Crop(x: 0, y: (1 - now / r) / 2, w: 1, h: now / r)
        e.liveClip { $0.crop = k.isWhole ? nil : k }; e.settle()
    }
}

/// Order from back to front, and exact steps.
struct ArrangePanel: View {
    @EnvironmentObject var e: Editor
    private func b(_ n: String, _ i: String, _ a: @escaping () -> Void) -> some View { Button(action: a) { VStack(spacing: 7) { Image(systemName: i).font(.system(size: 18)).frame(height: 22); Text(n).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8) }.frame(maxWidth: .infinity, minHeight: 62).background(Theme.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous)) }.buttonStyle(Press()) }
    private var layered: Bool { switch e.pick { case .overlay, .text, .effect: return true; default: return false } }
    var body: some View {
        VStack(spacing: 10) {
            if layered { HStack(spacing: 8) {
                b("To front", "square.3.layers.3d.top.filled") { e.layer(.front) }; b("Forward", "chevron.up") { e.layer(.forward) }; b("Backward", "chevron.down") { e.layer(.backward) }; b("To back", "square.3.layers.3d.bottom.filled") { e.layer(.back) }
            } }
            HStack(spacing: 8) { b("-10", "gobackward.10") { e.nudge(-10) }; b("-1 frame", "chevron.left") { e.nudge(-1) }; b("+1 frame", "chevron.right") { e.nudge(1) }; b("+10", "goforward.10") { e.nudge(10) } }
        }.padding(.horizontal, 18).padding(.top, 4)
    }
}

/// Hide or lock whole tracks.
struct TracksPanel: View {
    @EnvironmentObject var e: Editor
    private static let all: [(TrackKind, String, String)] = [(.text, "Text", "textformat"), (.effect, "Effects", "sparkles"), (.overlay, "Overlays", "square.on.square"), (.main, "Main video", "film"), (.audio, "Audio", "music.note")]
    var body: some View {
        VStack(spacing: 0) { ForEach(TracksPanel.all, id: \.0) { k, n, i in
            HStack(spacing: 12) {
                Image(systemName: i).font(.system(size: 15)).foregroundStyle(Theme.quiet).frame(width: 24); Text(n).font(.system(size: 15)); Spacer()
                Button { Haptic.select(); e.toggleHidden(k) } label: { Image(systemName: e.project.shows(k) ? "eye" : "eye.slash").foregroundStyle(e.project.shows(k) ? Theme.text : Theme.accent).frame(width: 46, height: 40) }.accessibilityLabel("\(n): " + (e.project.shows(k) ? L("සඟවන්න", "Hide") : L("පෙන්නන්න", "Show")))
                Button { Haptic.select(); e.toggleLocked(k) } label: { Image(systemName: e.project.locked(k) ? "lock.fill" : "lock.open").foregroundStyle(e.project.locked(k) ? Theme.accent : Theme.text).frame(width: 46, height: 40) }.accessibilityLabel("\(n): " + (e.project.locked(k) ? L("අගුල අරින්න", "Unlock") : L("අගුල දාන්න", "Lock")))
            }.frame(height: 40)
        } }.padding(.horizontal, 18)
    }
}

/// The song's beats: listen, correct, and lay the pictures on them.
struct BeatPanel: View {
    @EnvironmentObject var e: Editor
    let close: () -> Void
    @State private var map: BeatMap?
    @State private var mode = BeatSync.Mode.auto
    @State private var joins = TransitionKind.none
    var body: some View {
        Group {
            if let m = map {
                VStack(spacing: 10) {
                    BeatFix(map: Binding(get: { m }, set: { map = $0; keep($0) }))
                    Strip(BeatSync.Mode.allCases.filter { $0 != .custom || e.audio?.beats.isEmpty == false }, now: mode, name: \.name) { mode = $0 }
                    Strip([.none, .dissolve, .zoom, .whip, .flash, .warp, .blur], now: joins, name: { $0 == .none ? "Cut" : $0.name }) { joins = $0 }
                    HStack(spacing: 8) {
                        Button(L("මෙතන beat එකක් +/−", "Beat here +/−")) { e.toggleBeatHere(); mode = .custom }.buttonStyle(BigButton(fill: Theme.raised, ink: Theme.text)).accessibilityIdentifier("beatHere")
                        Button("Sync clips") { go(m) }.buttonStyle(BigButton()).accessibilityIdentifier("runSync")
                    }.padding(.horizontal, 18)
                }
            } else { VStack(spacing: 14) { ProgressView().tint(.white); Text(L("සින්දුව අහනවා…", "Listening to the song…")).font(.system(size: 14)).foregroundStyle(Theme.quiet) }.padding(.top, 40) }
        }.task(id: e.audio?.id) { if map == nil, let m = await e.beatMap() { map = m; if e.audio?.bpm == nil { keep(m) } } }
    }
    private func keep(_ m: BeatMap) { e.liveAudio { BeatSync.mark(&$0, m) }; e.settle() }
    /// "Custom" uses the beats as they now stand on the timeline, with the ones added or taken away by hand.
    private func go(_ m: BeatMap) {
        var x = m; if mode == .custom, let b = e.audio?.beats { x.beats = b.map { .init(t: $0, strength: 1, downbeat: false) } }
        let t: Transition? = joins == .none ? Transition() : Transition(kind: joins, duration: 0.35)
        close(); e.sync(x, mode, custom: Set(x.beats.indices), transition: t)
    }
}
/// Pace and phase, put right by ear.
struct BeatFix: View {
    @Binding var map: BeatMap
    @State private var taps: [Date] = []
    private func b(_ n: String, _ a: @escaping () -> Void) -> some View { Button { Haptic.select(); a() } label: { Text(n).font(.system(size: 13, weight: .semibold)).padding(.horizontal, 12).frame(height: 34).background(Theme.raised, in: Capsule()) }.buttonStyle(Press()) }
    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(map.tempo.bpm > 0 ? "\(Int(map.tempo.bpm.rounded())) BPM" : "– BPM").font(.system(size: 17, weight: .semibold).monospacedDigit())
                Text(map.isSure ? L("පැහැදිලි beat එකක්", "Clear beat") : L("අනුමානයක් විතරයි, අහලා බලන්න", "A guess. Please check it")).font(.system(size: 11)).foregroundStyle(map.isSure ? Theme.quiet : Color.orange).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            b("÷2") { map = BeatSync.halved(map) }.accessibilityLabel(L("වේගය බාගයක්", "Half speed")); b("×2") { map = BeatSync.doubled(map) }.accessibilityLabel(L("වේගය දෙගුණයක්", "Double speed"))
            b("◂") { map = BeatSync.shifted(map, by: -0.02) }.accessibilityLabel(L("Beats මුලට", "Beats earlier")); b("▸") { map = BeatSync.shifted(map, by: 0.02) }.accessibilityLabel(L("Beats පහුවට", "Beats later"))
            b("Tap") { tap() }.accessibilityHint(L("සින්දුවේ beat එකට තට්ටු කරන්න", "Tap along with the song"))
        }.padding(.horizontal, 18)
    }
    private func tap() {
        let n = Date(); if let l = taps.last, n.timeIntervalSince(l) > 2.5 { taps = [] }; taps.append(n)
        guard let first = taps.first, let bpm = BeatSync.tapped(taps.map { $0.timeIntervalSince(first) }) else { return }
        let one = map.beats.first(where: \.downbeat)?.t ?? map.beats.first?.t ?? 0; map = BeatSync.with(map, times: BeatSync.grid(bpm: bpm, through: one, duration: map.source.duration), bpm: bpm)
    }
}

/// How the chosen picture performs, or a whole performance for every clip at once.
struct MotionPanel: View {
    @ObservedObject var e: Editor
    private enum Part: String, CaseIterable { case scene = "Scene", enter = "In", leave = "Out", hold = "Between", beat = "On the beat" }
    @State private var part = Part.scene
    private var m: Move { e.clip?.move ?? Move() }
    var body: some View {
        VStack(spacing: 10) {
            Strip(Part.allCases, now: part, name: \.rawValue) { part = $0 }
            switch part {
            case .scene: Strip<Move.Stage?>([nil] + Move.Stage.allCases.map { Optional($0) }, now: .some(e.clip?.move?.stage), name: { $0?.name ?? "None" }) { v in e.liveClip { c in if let v { var x = c.move ?? Move(); x.stage = v; c.move = x } else { c.move = nil } }; e.settle() }
            case .enter: Strip(Move.Swing.allCases, now: m.enter, name: \.name) { v in set { $0.enter = v } }
            case .leave: Strip(Move.Swing.allCases, now: m.leave, name: \.name) { v in set { $0.leave = v } }
            case .hold: Strip(Move.Hold.allCases, now: m.hold, name: \.name) { v in set { $0.hold = v } }
            case .beat: Strip([Move.Kick.pulse, .shake, .swingl, .swingr, .kickl, .kickr, .flash, .rgb, .glow, .bloom, .strike, .thud, .flip, .red, .amber, .cold, .blink, .mono], now: nil, name: label) { k in toggle(k) }
            }
            HStack(spacing: 10) {
                Button(L("ඔක්කොම clips නටවන්න", "Make every clip dance")) { Haptic.snap(); e.edit { p in p.clips = Move.choreograph(p.clips) } }.buttonStyle(BigButton())
                if e.project.clips.contains(where: { $0.move != nil }) { Button(L("අයින් කරන්න", "Remove all")) { e.edit { p in for i in p.clips.indices { p.clips[i].move = nil } } }.buttonStyle(BigButton(fill: Theme.raised, ink: Theme.text)) }
            }.padding(.horizontal, 18)
        }
    }
    private func label(_ k: Move.Kick) -> String { let on = m.hits.contains { $0.kind == k }; return (on ? "✓ " : "") + k.name }
    private func set(_ f: @escaping (inout Move) -> Void) { e.liveClip { c in var x = c.move ?? Move(); f(&x); c.move = x; c.transition = Transition() }; e.settle() }
    /// On every beat of the music that falls inside the clip, or in its middle when there is no music.
    private func toggle(_ k: Move.Kick) {
        guard let c = e.clip, let at = e.project.layout.first(where: { $0.clip.id == c.id }) else { return }
        var times: [Double] = []
        if let a = e.project.audios.first(where: { !$0.isVoice && !$0.beats.isEmpty }) {
            let shift: Double = a.start - a.sourceStart - at.start, end: Double = c.duration - 0.12
            for b in a.beats { let t = b + shift; if t > -0.03, t < end { times.append(max(0, t)) } }
        }
        if times.isEmpty { times = [c.duration / 2] }
        let new = times.prefix(12).map { Move.Hit(t: $0, kind: k) }
        set { m in if m.hits.contains(where: { $0.kind == k }) { m.hits.removeAll { $0.kind == k } } else { m.hits.append(contentsOf: new) } }
    }
}
extension Move.Stage { var name: String { switch self { case .full: return "Full screen"; case .card: return "3D print"; case .depth: return "3D photo"; case .cube: return "Cube"; case .ring: return "Carousel"; case .wall: return "Photo wall"; case .tunnel: return "Tunnel"; case .pile: return "Photo pile"; case .slats: return "Strips"; case .trio: return "Three parts" } } }
extension Move.Swing { var name: String { switch self { case .none: return "Cut"; case .left: return "Left"; case .right: return "Right"; case .up: return "Up"; case .down: return "Down"; case .zoom: return "Zoom in"; case .pull: return "Zoom out"; case .spin: return "Spin"; case .unspin: return "Spin back"; case .twist: return "Zoom spin"; case .diag: return "Diagonal"; case .flip: return "3D flip"; case .tumble: return "3D tumble"; case .pop: return "Pop" } } }
extension Move.Hold { var name: String { switch self { case .none: return "Still"; case .push: return "Push in"; case .ease: return "Pull back"; case .driftl: return "Drift left"; case .driftr: return "Drift right"; case .rise: return "Rise"; case .orbit: return "3D orbit"; case .tilt: return "Tilt"; case .hand: return "Handheld" } } }
extension Move.Kick { var name: String { switch self { case .pulse: return "Zoom hit"; case .shake: return "Shake"; case .swingl: return "Swing left"; case .swingr: return "Swing right"; case .kickl: return "3D left"; case .kickr: return "3D right"; case .flash: return "Flash"; case .rgb: return "Colour split"; case .glow: return "Glow"; case .blink: return "Strobe"; case .mono: return "Black & white"; case .drop: return "Drop"; case .turn: return "Turn"; case .bloom: return "Blur hit"; case .strike: return "Lightning"; case .flicker: return "Flicker"; case .fadein: return "Fade in"; case .fadeout: return "Fade out"; case .red: return "Red"; case .amber: return "Amber"; case .cold: return "Cold"; case .flip: return "Mirror"; case .dust: return "Dust"; case .thud: return "Heartbeat" } } }
