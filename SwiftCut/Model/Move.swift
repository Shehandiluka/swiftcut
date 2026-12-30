import Foundation

/// How a picture performs: where it is shown, how it comes in and leaves, what it does in between and what the beats do to it.
/// Tools/motion/render.py is the reference for all of it; Engine/Moves.swift draws the same on the phone.
struct Move: Codable, Equatable {
    enum Stage: String, Codable, CaseIterable { case full, card, depth, cube, ring, wall, tunnel, pile, slats, trio }
    enum Swing: String, Codable, CaseIterable { case none, left, right, up, down, zoom, pull, spin, unspin, twist, diag, flip, tumble, pop }
    enum Hold: String, Codable, CaseIterable { case none, push, ease, driftl, driftr, rise, orbit, tilt, hand }
    enum Kick: String, Codable, CaseIterable { case pulse, shake, swingl, swingr, kickl, kickr, flash, rgb, glow, blink, mono, drop, turn, bloom, strike, flicker, fadein, fadeout, red, amber, cold, flip, dust, thud }
    /// Something that happens `t` seconds after the clip begins.
    struct Hit: Codable, Equatable { var t: Double; var kind: Kick; var power = 1.0; var length: Double? }
    var stage = Stage.full
    var enter = Swing.none
    var leave = Swing.none
    var hold = Hold.push
    var hits: [Hit] = []
    var power = 1.0
    var count: Int?
    /// Camera and light written out like a score: a channel's name, and its cues as [seconds, value, how it is reached].
    /// s x y r j move the picture; g k c tr tg tb w b m d are exposure, contrast, colour, tint, haze, blur, mirror and two-tone.
    var score: [String: [[Double]]]?

    /// The same dance in another length of time.
    func scaled(_ k: Double) -> Move { var m = self; for i in m.hits.indices { m.hits[i].t *= k; m.hits[i].length = m.hits[i].length.map { $0 * k } }; m.score = score?.mapValues { $0.map { q in q.isEmpty ? q : [q[0] * k] + q.dropFirst() } }; return m }
    static let rest: [String: Double] = ["s": 1, "x": 0, "y": 0, "r": 0, "j": 0, "g": 1, "k": 1, "c": 1, "tr": 1, "tg": 1, "tb": 1, "w": 0, "b": 0, "m": 0, "d": 0]
    var isSane: Bool { hits.count <= 64 && power.isFinite && (0...3).contains(power) && (count ?? 1) > 0 && (count ?? 1) <= 24 && (score ?? [:]).allSatisfy { c in Move.rest[c.key] != nil && c.value.count <= 400 && c.value.allSatisfy { $0.count == 3 && $0.allSatisfy { v in v.isFinite && abs(v) < 7200 } } } && hits.allSatisfy { $0.t.isFinite && (0...7200).contains($0.t) && $0.power.isFinite && (0...3).contains($0.power) && ($0.length ?? 1).isFinite && (0...7200).contains($0.length ?? 1) } }
    /// What a template must be able to do, for `Template.features`.
    var needs: [String] { ["stage." + stage.rawValue] + [enter, leave].map { "swing." + $0.rawValue } + ["hold." + hold.rawValue] + hits.map { "kick." + $0.kind.rawValue } }
    static let known: [String] = Stage.allCases.map { "stage." + $0.rawValue } + Swing.allCases.map { "swing." + $0.rawValue } + Hold.allCases.map { "hold." + $0.rawValue } + Kick.allCases.map { "kick." + $0.rawValue }
}

extension Move {
    /// A dance for a whole project, made from its cuts: calm where pictures stay long, wild where they are short, never the same twice in a row.
    static func choreograph(_ clips: [Clip], strength: Double = 1) -> [Clip] {
        let ways: [Swing] = [.zoom, .left, .spin, .up, .twist, .right, .diag, .unspin, .down, .pull], holds: [Hold] = [.push, .orbit, .tilt, .push, .rise], kicks: [Kick] = [.swingl, .pulse, .kickl, .swingr, .kickr]
        var out = clips; let n = clips.count, usual = clips.map(\.duration).sorted()[safe: n / 2] ?? 1
        for i in clips.indices {
            let long = clips[i].duration, calm = long > usual * 1.6
            var m = Move(); m.power = strength
            m.enter = i == 0 ? .none : ways[(i - 1) % ways.count]; m.leave = i == n - 1 ? .none : ways[i % ways.count]
            m.stage = calm && i % 3 == 1 && long > 1.4 ? .card : .full; m.hold = calm ? .ease : holds[i % holds.count]
            if long > 0.3, i > 0 { m.hits.append(Hit(t: 0, kind: i % 4 == 0 ? .flash : .pulse, power: i % 4 == 0 ? 0.6 : 0.8)) }
            if long > 0.8 { m.hits.append(Hit(t: long / 2, kind: kicks[i % kicks.count], power: 0.8)); if i % 2 == 0 { m.hits.append(Hit(t: long / 2, kind: .rgb)) } }
            out[i].move = m; out[i].transition = Transition(); if out[i].fx == .drift || out[i].fx == .pulse || out[i].fx == .shake { out[i].fx = .none }
        }
        return out
    }
}
extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }
