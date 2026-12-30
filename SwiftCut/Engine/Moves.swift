import CoreImage
import CoreImage.CIFilterBuiltins
import Metal
import Vision
import simd

/// The performance of one clip: works out where every plate is at a moment and has them drawn. Same numbers as Tools/motion/render.py.
enum Moves {
    // MARK: pace
    static func out(_ v: Double, _ k: Double = 5.5) -> Double { let x = min(1, max(0, v)); return (1 - exp(-k * x)) / (1 - exp(-k)) }
    static func gone(_ v: Double, _ k: Double = 5.5) -> Double { let x = min(1, max(0, v)); return (exp(k * x) - 1) / (exp(k) - 1) }
    static func back(_ v: Double) -> Double { let x = min(1, max(0, v)); return 1 - exp(-6.2 * x) * cos(7.6 * x) * (1 - x) }
    static func soft(_ v: Double) -> Double { let x = min(1, max(0, v)); return x * x * (3 - 2 * x) }
    static func dice(_ i: Int, _ s: Double) -> Double { let v = sin(Double(i) * 127.1 + s * 311.7) * 43758.5453; return v - v.rounded(.down) }

    // MARK: space
    /// x, y, z in canvas widths (y down, z away), turns in degrees.
    struct Spot { var x = 0.0, y = 0.0, z = 0.0, rx = 0.0, ry = 0.0, rz = 0.0, s = 1.0
        static func + (a: Spot, b: Spot) -> Spot { Spot(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z, rx: a.rx + b.rx, ry: a.ry + b.ry, rz: a.rz + b.rz, s: a.s * b.s) }
    }
    static let lens = 1.7
    static func turn(_ rx: Double, _ ry: Double, _ rz: Double) -> simd_double3x3 {
        let a = rx * .pi / 180, b = ry * .pi / 180, c = rz * .pi / 180
        let X = simd_double3x3(rows: [SIMD3(1, 0, 0), SIMD3(0, cos(a), -sin(a)), SIMD3(0, sin(a), cos(a))])
        let Y = simd_double3x3(rows: [SIMD3(cos(b), 0, sin(b)), SIMD3(0, 1, 0), SIMD3(-sin(b), 0, cos(b))])
        let Z = simd_double3x3(rows: [SIMD3(cos(c), -sin(c), 0), SIMD3(sin(c), cos(c), 0), SIMD3(0, 0, 1)])
        return Y * X * Z
    }
    static func matrix(_ p: Spot, camera: Spot? = nil) -> simd_double3x3 {
        let r = turn(p.rx, p.ry, p.rz)
        var m = simd_double3x3(columns: (r.columns.0 * p.s, r.columns.1 * p.s, SIMD3(p.x, p.y, p.z)))
        if let c = camera {
            m.columns.2 -= SIMD3(c.x, c.y, c.z); m = turn(c.rx, c.ry, c.rz) * m
            m = simd_double3x3(diagonal: SIMD3(c.s, c.s, 1)) * m
        }
        m = simd_double3x3(diagonal: SIMD3(lens, lens, 1)) * m; m.columns.2.z += lens; return m
    }
    private static func f(_ m: simd_double3x3) -> simd_float3x3 { simd_float3x3(columns: (SIMD3<Float>(m.columns.0), SIMD3<Float>(m.columns.1), SIMD3<Float>(m.columns.2))) }
    private static func shift(_ x: Double, _ y: Double) -> simd_double3x3 { simd_double3x3(columns: (SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(x, y, 1))) }

    // MARK: movement
    static func swing(_ k: Move.Swing, _ a: Double, going: Bool) -> Spot {
        let s = going ? -1.0 : 1.0; var p = Spot()
        func to(_ v: Double) -> Double { exp(log(v) * a) }
        switch k {
        case .none: break
        case .left: p.x = 1.15 * a * s
        case .right: p.x = -1.15 * a * s
        case .up: p.y = 1.5 * a * s
        case .down: p.y = -1.5 * a * s
        case .zoom: p.s = to(going ? 3.2 : 0.38)
        case .pull: p.s = to(going ? 0.38 : 3.2)
        case .spin: p.rz = -100 * a * s; p.s = 1 + 0.9 * a
        case .unspin: p.rz = 100 * a * s; p.s = 1 + 0.9 * a
        case .twist: p.rz = -70 * a * s; p.s = to(going ? 3.4 : 0.4)
        case .diag: p.x = 0.9 * a * s; p.y = -1.1 * a * s; p.rz = -22 * a * s
        case .flip: p.ry = -88 * a * s; p.s = 1 + 0.25 * a
        case .tumble: p.rx = 80 * a * s; p.s = 1 + 0.3 * a
        case .pop: p.s = going ? 1 + 0.45 * a : 1 - 0.5 * a
        }
        return p
    }
    static func hold(_ k: Move.Hold, _ e: Double, _ t: Double, _ w: Double, seed: Int = 0) -> Spot {
        var p = Spot(); let n = Double(seed)
        switch k {
        case .none: p.s = 1.03
        case .push: p.s = 1.02 + 0.16 * e * w
        case .ease: p.s = 1.22 - 0.18 * soft(e) * w
        case .driftl: p.s = 1.16; p.x = (0.06 - 0.12 * e) * w
        case .driftr: p.s = 1.16; p.x = (-0.06 + 0.12 * e) * w
        case .rise: p.s = 1.16; p.y = (0.08 - 0.16 * e) * w
        case .orbit: p.s = 1.12; p.ry = (-13 + 26 * e) * w; p.rx = 5 * sin(e * .pi) * w
        case .tilt: p.s = 1.1 + 0.1 * e; p.rz = (-5 + 10 * e) * w; p.rx = (8 - 14 * e) * w
        case .hand: p.s = 1.1; p.x = 0.014 * sin(t * 2.3 + n) * w; p.y = 0.018 * sin(t * 1.7 + n * 2) * w; p.rz = 1.1 * sin(t * 1.3 + n) * w
        }
        return p
    }
    struct Glow { var light = 0.0, rgb = 0.0, glow = 0.0, dark = 0.0, mono = 0.0, bloom = 0.0, wash = 0.0, red = 0.0, amber = 0.0, cold = 0.0, level = 1.0, dust = 0.0; var flip = false }
    static func kicks(_ l: [Move.Hit], _ t: Double) -> (Spot, Glow) {
        var p = Spot(), g = Glow()
        for h in l {
            let d = t - h.t, w = h.power, n = max(0.01, h.length ?? 0.2)
            if h.kind == .bloom, d > -0.13, d < 1 {                 // swells into the beat and falls away after it
                let up = 1 + d / 0.13, e = d < 0 ? up * up : exp(-d * 8.5); g.bloom = max(g.bloom, e * w); p.s *= 1 + 0.05 * e * w
            }
            if h.kind == .fadein { g.level *= d < 0 ? 0 : soft(d / n) }
            if d < -0.0005 { continue }
            let on = d < n
            switch h.kind {
            case .bloom, .fadein: break
            case .strike: if on { g.wash = max(g.wash, w * (1 - d / n).squareRoot()) }
            case .flicker: if on { g.level *= 0.18 + 0.82 * dice(Int(d * 13), h.t) }
            case .fadeout: g.level *= 1 - soft(d / n)
            case .red: if on { g.red = max(g.red, w) }
            case .amber: if on { g.amber = max(g.amber, w) }
            case .cold: if on { g.cold = max(g.cold, w) }
            case .flip: if on { g.flip = true }
            case .dust: if on { g.dust = w }
            case .thud: if on { let e = exp(-d * 11) + (d > 0.2 ? 0.7 * exp(-abs(d - 0.24) * 14) : 0); p.s *= 1 + 0.07 * e * w; g.level *= 1 - 0.25 * (1 - min(1, e)) * w }
            case .pulse: p.s *= 1 + 0.13 * exp(-d * 8.5) * w
            case .shake: let q = exp(-d * 7) * w; p.x += 0.035 * q * sin(d * 88); p.y += 0.045 * q * cos(d * 71 + 1); p.rz += 2.6 * q * sin(d * 63 + 2); p.s *= 1 + 0.05 * q
            case .swingl, .swingr: let q = exp(-d * 5.5) * w; p.rz += (h.kind == .swingl ? 9 : -9) * q * cos(d * 13); p.s *= 1 + 0.12 * q
            case .kickl, .kickr: let q = exp(-d * 7) * w; p.ry += (h.kind == .kickl ? 24 : -24) * q; p.s *= 1 + 0.1 * q
            case .flash: g.light += 0.62 * exp(-d * 15) * w
            case .rgb: g.rgb += 0.035 * exp(-d * 9) * w
            case .glow: g.glow += 0.9 * exp(-d * 4.5) * w
            case .blink: if d < 0.21, Int(d * 24) % 2 == 0 { g.dark = max(g.dark, w) }
            case .mono: if on { g.mono = max(g.mono, w) }
            case .drop, .turn: break
            }
        }
        return (p, g)
    }

    // MARK: the score
    static func cue(_ s: [String: [[Double]]], _ ch: String, _ t: Double) -> Double {
        guard let l = s[ch], let first = l.first, let last = l.last else { return Move.rest[ch] ?? 0 }
        if t <= first[0] { return first[1] }; if t >= last[0] { return last[1] }
        var lo = 0, hi = l.count - 1; while hi - lo > 1 { let m = (lo + hi) / 2; if l[m][0] <= t { lo = m } else { hi = m } }
        let a = l[lo], b = l[hi], f = (t - a[0]) / max(1e-5, b[0] - a[0]); let e: Double
        switch Int(b[2]) { case 1: e = out(f, 5); case 2: e = gone(f, 5); case 3: e = 0; case 4: e = soft(f); default: e = f }
        return a[1] + (b[1] - a[1]) * e
    }
    static func scored(_ s: [String: [[Double]]]?, _ t: Double) -> Spot {
        guard let s else { return Spot() }; let j = cue(s, "j", t)
        func n(_ q: Double, _ o: Double) -> Double { sin(t * q + o) + 0.6 * sin(t * q * 1.73 + o * 2.1) }
        return Spot(x: cue(s, "x", t) + 0.011 * j * n(61, 1), y: cue(s, "y", t) + 0.013 * j * n(53, 2), rz: cue(s, "r", t) + 0.7 * j * n(47, 3), s: cue(s, "s", t) * (1 + 0.012 * abs(j)))
    }
    /// Mirror, blur, exposure, contrast, colour, tint and haze, in that order.
    private static func grade(_ i: CIImage, _ s: [String: [[Double]]], _ t: Double, _ size: CGSize) -> CIImage {
        var img = i; let c = CGRect(origin: .zero, size: size); func v(_ k: String) -> Double { cue(s, k, t) }
        let m = min(1, v("m")); if m > 0.01 { let o = img.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: size.width, ty: 0)); img = m > 0.99 ? o : ImageWork.fade(o, m).composited(over: img).cropped(to: c) }
        let b = v("b"); if b > 0.01 {
            let f = CIFilter.motionBlur(); f.inputImage = img.clampedToExtent(); f.radius = Float(size.height * 0.034 * b); f.angle = .pi / 2
            img = (f.outputImage ?? img).applyingGaussianBlur(sigma: Double(size.width) * 0.011 * b).cropped(to: c)
        }
        let sat = v("c"); if abs(sat - 1) > 0.01 { img = ImageWork.controls(img, Float(sat), 1) }
        let g = v("g"), k = v("k"), gain = g * k, lift = 0.32 - 0.32 * k; if abs(gain - 1) > 0.005 || abs(lift) > 0.003 { img = clamp(ImageWork.matrix(img, r: (gain, gain, gain), bias: (lift, lift, lift))) }
        let tr = v("tr"), tg = v("tg"), tb = v("tb"), d = min(1, v("d")), top = max(0.01, tr, tg, tb)
        let plain = abs(tr - 1) + abs(tg - 1) + abs(tb - 1) > 0.01 ? clamp(ImageWork.matrix(img, r: (tr, tg, tb), bias: (0, 0, 0))) : img
        if d > 0.01 {
            // Dark to colour to nearly white, by how light the picture is there.
            let u = [tr / top, tg / top, tb / top], grey = clamp(ImageWork.matrix(ImageWork.controls(img, 0, 1), r: (1.7, 1.7, 1.7), bias: (-0.34, -0.34, -0.34))), p = CIFilter.colorPolynomial(); p.inputImage = grey
            // u·(0.13(1−v) + 1.5v(1−v)) + (0.22u + 0.74)v²
            func q(_ u: Double) -> CIVector { CIVector(x: 0.13 * u, y: 1.37 * u, z: 0.74 - 1.28 * u, w: 0) }
            p.redCoefficients = q(u[0]); p.greenCoefficients = q(u[1]); p.blueCoefficients = q(u[2]); p.alphaCoefficients = CIVector(x: 0, y: 1, z: 0, w: 0)
            let two = clamp(p.outputImage ?? grey); img = d > 0.99 ? two : ImageWork.fade(two, d).composited(over: plain).cropped(to: c)
        } else { img = plain }
        let w = min(1, v("w")); if w > 0.003 { let q = (0.588 + 0.412 * w) * w; img = ImageWork.matrix(img, r: (1 - w, 1 - w, 1 - w), bias: (q, q, q)) }
        return img.cropped(to: c)
    }
    private static func clamp(_ i: CIImage) -> CIImage { let f = CIFilter.colorClamp(); f.inputImage = i; return f.outputImage ?? i }

    // MARK: one clip at one moment
    struct Still { var id: String; var big: MTLTexture; var wide: Double; var tall: Double; var focus: CGPoint
        var ratio: Double { wide / max(1, tall) } }
    /// `me` is the picture itself; `others` are the project's other photos in order, starting after this one; `before` is what was on screen last.
    static func draw(_ m: Move, me: Still, small: Still, others: [Still], before: Still?, soft backs: (Still) -> MTLTexture?, layers: () -> (front: MTLTexture, back: MTLTexture)?, at t: Double, length L: Double, index: Int, pose: Pose = Pose(), size: CGSize, best: Bool) -> CIImage? {
        let A = Double(size.height / size.width), w = m.power, kick = kicks(m.hits, t), g = kick.1
        let shutter = 0.8 / 30.0, moments = [t - shutter / 2, t, t + shutter / 2], most = best ? 26 : 14
        let Te = min(0.42, L * 0.62), Tl = min(0.24, L * 0.36), leaving = m.leave != .none && t > L - Tl
        var plates: [Stagehand.Plate] = []
        func part(_ x: Double) -> Double { min(1, max(0, x / L)) }
        func body(_ x: Double, stay: Bool = true) -> Spot {
            var p = stay ? hold(m.hold, part(x), x, w, seed: index) : Spot()
            if m.enter != .none { p = p + swing(m.enter, 1 - (m.enter == .pop ? back(x / Te) : out(x / Te)), going: false) }
            if m.leave != .none { p = p + swing(m.leave, gone((x - (L - Tl)) / Tl), going: true) }
            return p + scored(m.score, x) + kicks(m.hits, x).0 + Spot(x: pose.x, y: pose.y * A, rz: pose.rotation, s: pose.scale)
        }
        func plate(_ tex: MTLTexture?, _ hx: Double, _ hy: Double, _ at: (Double) -> simd_double3x3) -> Stagehand.Plate {
            var p = Stagehand.Plate(texture: tex, half: SIMD2(Float(hx), Float(hy)), open: f(at(moments[0])), middle: f(at(moments[1])), close: f(at(moments[2]))); p.most = most; return p
        }
        /// Fills the canvas, slid so that the face (or whatever matters) isn't cut off.
        func full(_ s: Still, tex: MTLTexture? = nil, _ at: @escaping (Double) -> simd_double3x3) -> Stagehand.Plate {
            let r = s.ratio, hx = 0.5 * max(1, A * r), hy = 0.5 * max(A, 1 / r)
            let dx = min(hx - 0.5, max(0.5 - hx, (0.5 - s.focus.x) * 2 * hx)), dy = min(hy - A / 2, max(A / 2 - hy, (0.5 - s.focus.y) * 2 * hy))
            var p = plate(tex ?? s.big, hx, hy) { at($0) * shift(dx, dy) }; p.split = Float(g.rgb); return p
        }
        /// A plate of a given shape showing the best part of a picture.
        func cover(_ s: Still, _ hx: Double, _ hy: Double, _ at: (Double) -> simd_double3x3) -> Stagehand.Plate {
            let want = hx / hy, r = s.ratio; var p = plate(s.big, hx, hy, at); p.tile = false
            if r > want { let k = want / r, x = min(1 - k, max(0, s.focus.x - k / 2)); p.rect = SIMD4(Float(x), 0, Float(k), 1) }
            else { let k = r / want, y = min(1 - k, max(0, s.focus.y - k / 2)); p.rect = SIMD4(0, Float(y), 1, Float(k)) }
            return p
        }
        func fit(_ s: Still, _ bw: Double, _ bh: Double) -> (Double, Double) { let k = min(bw, bh * s.ratio); return (k / 2, k / 2 / s.ratio) }
        func backdrop(_ k: Double, _ dim: Double, of s: Still? = nil) {
            let q = s ?? small; var p = full(q, tex: backs(q)) { x in matrix(Spot(ry: -hold(.orbit, part(x), x, 0.5).ry, s: k * (1 + 0.05 * x / L))) }
            p.split = 0; p.shade = Float(dim); plates.append(p)
        }
        func goodbye() { plates.append(full(me) { matrix(body($0)) }) }
        let ring = others.isEmpty ? [small] : [small] + others
        func other(_ k: Int) -> Still { ring[k % ring.count] }
        let drops = m.hits.filter { $0.kind == .drop }.map(\.t), turns = m.hits.filter { $0.kind == .turn }.map(\.t)

        switch m.stage {
        case .full: plates.append(full(me) { matrix(body($0)) })
        case .card:
            backdrop(1.25, 0.62); let h = fit(me, 0.84, A * 0.74)
            func at(_ x: Double) -> Spot { let e = part(x); return body(x, stay: false) + Spot(rx: 7 * sin(e * 3) * w, ry: (-20 + 40 * e) * w, rz: (-2.5 + 5 * e) * w, s: 0.96 + 0.08 * e) }
            var s = plate(nil, h.0, h.1) { matrix(at($0) + Spot(x: 0.035, y: 0.05, z: 0.06)) }; s.kind = 1; s.tile = false; s.soft = 0.05; s.alpha = 0.55; s.round = 0.02; plates.append(s)
            var p = plate(me.big, h.0, h.1) { matrix(at($0)) }; p.tile = false; p.round = 0.02; p.border = 0.018; p.split = Float(g.rgb); plates.append(p)
        case .depth:
            guard let two = layers() else { plates.append(full(me) { x in matrix(body(x) + Spot(ry: (-9 + 18 * part(x)) * w, s: 1.05 + 0.1 * part(x))) }); break }
            plates.append(full(me, tex: two.back) { x in matrix(body(x) + Spot(x: -0.15 * (part(x) - 0.5) * w, s: 1.02 + 0.03 * part(x))) })
            plates.append(full(me, tex: two.front) { x in matrix(body(x) + Spot(x: 0.15 * (part(x) - 0.5) * w, y: 0.03 * part(x), rz: (-1.5 + 3 * part(x)) * w, s: 1.03 + 0.27 * part(x) * w)) })
        case .cube:
            backdrop(1.3, 0.4); let T = min(0.62, L * 0.7), d = 0.5, way = m.enter == .right ? -1.0 : 1.0
            func face(_ x: Double, _ off: Double) -> (Spot, Double) {
                let q = out(x / T, 4.2), an = (-90 * (1 - q) + off) * way * .pi / 180, near = -0.28 * sin(q * .pi), s = hold(m.hold, part(x), x, w).s
                return (Spot(x: sin(-an) * d, z: d - cos(an) * d - near * 1.4, ry: -an * 180 / .pi), (q > 0.999 ? s : 1 + (s - 1) * q) * kicks(m.hits, x).0.s)
            }
            let sides = [(90.0, before ?? small), (0.0, me)].map { off, s in (face(t, off).0, off, s) }.sorted { $0.0.z > $1.0.z }
            for (spot, off, s) in sides {
                let seen = cos(spot.ry * .pi / 180); if seen < 0.02 { continue }
                var p = cover(s, 0.5, A / 2) { x in let q = face(x, off); return simd_double3x3(diagonal: SIMD3(q.1, q.1, 1)) * matrix(q.0) }
                p.shade = Float(0.35 + 0.65 * pow(seen, 0.7)); p.split = Float(g.rgb); plates.append(p)
            }
            if leaving { goodbye() }
        case .ring:
            backdrop(1.3, 0.5); let n = 7, far = 1.12, beats = turns.isEmpty ? [0] : turns
            func angle(_ k: Int, _ x: Double) -> Double {
                let gone = beats.reduce(0.0) { $0 + (x >= $1 ? back((x - $1) / 0.5) : 0) } + 0.12 * (part(x) - 0.5); return (Double(k) - gone + Double(beats.count)) * 2 * .pi / Double(n)
            }
            for k in (0..<n).sorted(by: { cos(angle($0, t)) < cos(angle($1, t)) }) {
                let deep = 1 - cos(angle(k, t)); if deep > 1.55 { continue }
                var p = cover(other(k), 0.35, 0.35 / 0.76) { x in
                    let an = angle(k, x), e = body(x, stay: false)
                    return matrix(Spot(x: sin(an) * far, y: 0.03 * sin(x * 2 + Double(k)), z: far * (1 - cos(an)) + 0.12, ry: -an * 180 / .pi * 0.9, s: 1.12), camera: Spot(x: -e.x, y: -e.y, rx: -5 + 2 * sin(x), rz: e.rz, s: e.s))
                }
                p.round = 0.025; p.border = 0.012; p.shade = Float(max(0.15, 1 - 0.5 * deep)); plates.append(p)
            }
        case .wall:
            let cw = 0.46, ch = 0.62, gap = 0.035
            func camera(_ x: Double) -> Spot {
                let e = x / L, q = soft(e / 0.8), d = gone((e - 0.72) / 0.28, 4), o = out(e / 0.35, 4), s = exp(log(2.05 * (1 - o) + 0.62 * o) * (1 - d) + log(2.35) * d)
                return Spot(x: (-0.75 + 1.5 * q) * (1 - d) * o, y: (0.7 - 1.3 * q) * (1 - d) * o, rx: (-24 * o + 10 * q) * (1 - d), ry: (22 - 40 * q) * o * (1 - d), rz: (-14 + 24 * q) * o * (1 - d), s: s * kicks(m.hits, x).0.s)
            }
            for r in 0..<7 { for c in 0..<7 {
                let mid = c == 3 && r == 3, s = mid ? me : other(ring.count > 1 ? 1 + (c * 3 + r * 5) % (ring.count - 1) : 0)
                var p = cover(s, cw / 2, ch / 2) { matrix(Spot(x: Double(c - 3) * (cw + gap), y: Double(r - 3) * (ch + gap)), camera: camera($0)) }
                p.round = 0.02; p.split = Float(g.rgb); p.most = min(most, 12); plates.append(p)
            } }
        case .tunnel:
            backdrop(1.6, 0.34); let n = m.count ?? 9
            func deep(_ k: Int, _ x: Double) -> Double { let e = min(1, max(0, x / (L * 0.86))); return Double(k + 1) * 0.95 - (soft(e) * 0.55 + e * 0.45) * Double(n) * 0.95 }
            for k in (0..<n).reversed() {
                let z = deep(k, t), last = k == n - 1; if z < 0.12 - lens, !last { continue }
                let an = Double(k) * 2.4 + 0.6, fog = Float(min(1, max(0, 1.25 - z / 6.5)))
                if last {
                    var p = cover(me, 0.5, A / 2) { x in let q = max(0, deep(k, x)); return matrix(Spot(z: q, rz: 6 * q) + kicks(m.hits, x).0) }; p.shade = fog; p.split = Float(g.rgb); plates.append(p)
                } else {
                    let s = other(1 + k), h = fit(s, 0.8, 0.9)
                    var p = plate(s.big, h.0, h.1) { x in matrix(Spot(x: 0.52 * cos(an), y: 0.78 * sin(an), z: max(0.1 - lens, deep(k, x)), rx: 20 * sin(an), ry: -26 * cos(an), rz: 9 * sin(Double(k) * 3.1))) }
                    p.tile = false; p.round = 0.02; p.border = 0.012; p.shade = fog; plates.append(p)
                }
            }
            if leaving { goodbye() }
        case .pile:
            backdrop(1.3, 0.6); let hs = drops.isEmpty ? [0] : drops, e = body(t, stay: false)
            let since = t - (hs.last { $0 <= t } ?? 0) - 0.13, thud = since > 0 ? exp(-since * 9) : 0
            let camera = Spot(x: -e.x, y: -e.y, rx: -10, rz: -4 + 8 * t / L + e.rz, s: (0.95 + 0.12 * t / L) * (1 + 0.05 * thud) * e.s)
            for (k, start) in hs.enumerated() where t >= start {
                let s = other(k), h = fit(s, 0.72, 0.9), turn = (dice(k, 1) - 0.5) * 26, dx = (dice(k, 2) - 0.5) * 0.3, dy = (dice(k, 3) - 0.5) * 0.62
                func at(_ x: Double) -> Spot { let q = min(1, max(0, (x - start) / 0.15)); return Spot(x: dx * q, y: dy * q + (1 - q) * 0.2, z: -1.15 * (1 - pow(q, 1.6)), rx: (1 - q) * 30, rz: turn + (1 - q) * (k % 2 == 0 ? -28 : 28)) }
                let lift = 1 - min(1, (t - start) / 0.15)
                var u = plate(nil, h.0 + 0.026, h.1 + 0.026) { shift(0.02 + 0.12 * lift, 0.03 + 0.2 * lift) * matrix(at($0), camera: camera) }; u.kind = 1; u.tile = false; u.soft = Float(0.03 + 0.1 * lift); u.alpha = Float(0.55 - 0.3 * lift); u.round = 0.01; plates.append(u)
                var p = plate(s.big, h.0 + 0.026, h.1 + 0.026) { matrix(at($0), camera: camera) }; p.tile = false; p.round = 0.008; p.border = 0.03; plates.append(p)
            }
        case .slats:
            var b = full(before ?? small) { _ in matrix(Spot(s: 1.18)) }; b.shade = Float(1 - 0.6 * soft(t / 0.4)); b.split = 0; plates.append(b)
            let n = 5
            for k in 0..<n {
                let lag = Double(m.enter == .right ? n - 1 - k : k) * 0.055; if t < lag { continue }; let done = t >= Double(n - 1) * 0.055 + 0.5
                func at(_ x: Double) -> Spot {
                    let q = out((x - lag) / 0.5, 6), stay = hold(m.hold, part(x), x, w, seed: index) + kicks(m.hits, x).0, going = m.leave == .none ? Spot() : swing(m.leave, gone((x - (L - Tl)) / Tl), going: true)
                    return stay + going + Spot(y: (1 - q) * (k % 2 == 0 ? -2.1 : 2.1))
                }
                var p = full(me) { matrix(at($0)) }; if !done { p.band = SIMD4(Float(Double(k) / Double(n) - 0.5), Float(Double(k + 1) / Double(n) - 0.5), -9, 9) }
                plates.append(p); if done { break }
            }
        case .trio:
            backdrop(1.3, 0.45, of: before); let hs = drops.isEmpty ? [0, L / 4, L / 2] : drops, n = hs.count, tall = A / Double(n), gap = 0.012
            func away(_ x: Double) -> simd_double3x3 { m.leave == .none ? matrix(Spot()) : matrix(swing(m.leave, gone((x - (L - Tl)) / Tl), going: true)) }
            for (k, start) in hs.enumerated() where t >= start {
                let y = -A / 2 + tall * (Double(k) + 0.5), side = k % 2 == 0 ? -1.0 : 1.0, lit = exp(-(t - start) * 10) * 0.7
                var p = cover(other(k), 0.5, tall / 2) { x in
                    let q = out((x - start) / 0.4, 6), s = 1.06 + 0.12 * (x - start) / L; return away(x) * shift(0, y) * simd_double3x3(diagonal: SIMD3(1 / lens, 1 / lens, 1 / lens)) * matrix(Spot(x: (1 - q) * 1.3 * side, s: s * (1 + 0.6 * (1 - q))))
                }
                p.tile = true; p.shade = Float(1 + lit); if !leaving { p.band = SIMD4(-9, 9, Float(y - tall / 2 + gap / 2), Float(y + tall / 2 - gap / 2)) } else { p.tile = false }
                plates.append(p)
            }
        }
        if g.dust > 0 {
            for i in 0..<18 {
                let q0 = t * 0.09 * (1 + dice(i, 5)) + dice(i, 1), q = q0 - q0.rounded(.down), x = dice(i, 2) + 0.12 * sin(t * 0.7 + Double(i)) - 0.5, y = (0.6 - 1.2 * q) * A, r = 0.0011 + 0.0022 * dice(i, 3)
                let a = g.dust * (0.35 + 0.65 * abs(sin(t * 1.6 + Double(i) * 2))) * min(1, q * 6, (1 - q) * 6)
                var p = plate(nil, r, r * 1.6) { _ in matrix(Spot(x: x, y: y)) }; p.kind = 3; p.tile = false; p.round = Float(r); p.soft = Float(r * 1.6); p.alpha = Float(a * 0.9); plates.append(p)
            }
        }
        var corners = Stagehand.Plate(texture: nil, half: SIMD2(1, 1), open: matrix_identity_float3x3, middle: matrix_identity_float3x3, close: matrix_identity_float3x3); corners.kind = 2; corners.alpha = 0.38; plates.append(corners)
        guard let img = Stagehand.shared.draw(plates, size: size) else { return nil }
        return light(m.score.map { grade(img, $0, t, size) } ?? img, g, size)
    }
    /// What the beat does to the light.
    private static func light(_ i: CIImage, _ g: Glow, _ size: CGSize) -> CIImage {
        var img = i; let c = CGRect(origin: .zero, size: size)
        if g.glow > 0.01 { let b = CIFilter.bloom(); b.inputImage = img.clampedToExtent(); b.radius = Float(size.width * 0.03); b.intensity = Float(min(1, g.glow)); img = (b.outputImage ?? img).cropped(to: c) }
        if g.flip { img = img.transformed(by: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: size.width, ty: 0)) }
        if g.bloom > 0.01 {
            let e = min(1.3, g.bloom), m = CIFilter.motionBlur(); m.inputImage = img.clampedToExtent(); m.radius = Float(size.height * 0.03 * e); m.angle = .pi / 2
            let soft = (m.outputImage ?? img).applyingGaussianBlur(sigma: Double(size.width) * 0.011 * e).cropped(to: c), k = 1 + 0.45 * e; img = ImageWork.matrix(soft, r: (k, k, k), bias: (0, 0, 0))
        }
        if g.mono > 0 { img = ImageWork.controls(img, 0, 1.3) }
        if g.red > 0 {
            let f = CIFilter.falseColor(); f.inputImage = ImageWork.matrix(ImageWork.controls(img, 0, 1), r: (3.2, 3.2, 3.2), bias: (-0.96, -0.96, -0.96)).applyingFilter("CIColorClamp"); f.color0 = CIColor(red: 0.2, green: 0, blue: 0.03); f.color1 = CIColor(red: 1, green: 0.72, blue: 0.7)
            if let o = f.outputImage { img = ImageWork.fade(o, min(1, g.red)).composited(over: img).cropped(to: c) }
        }
        func tint(_ k: Double, _ r: Double, _ gr: Double, _ b: Double) { if k > 0 { img = ImageWork.matrix(img, r: (1 + (r - 1) * k, 1 + (gr - 1) * k, 1 + (b - 1) * k), bias: (0, 0, 0)) } }
        tint(min(1, g.amber), 1.18, 0.62, 0.2); tint(min(1, g.cold), 0.5, 0.8, 1.3)
        if g.wash > 0 { let q = 0.62 * min(1, g.wash), b = 0.745 * q; img = ImageWork.matrix(img, r: (1 - q, 1 - q, 1 - q), bias: (b, b, b)) }
        if g.level < 1 { let q = max(0, g.level); img = ImageWork.matrix(img, r: (q, q, q), bias: (0, 0, 0)) }
        if g.light > 0.004 { let l = min(1.2, g.light), k = 1 + 0.8 * l, b = 0.47 * l * l; img = ImageWork.matrix(img, r: (k, k, k), bias: (b, b, b)) }
        if g.dark > 0 { let k = 1 - 0.94 * min(1, g.dark); img = ImageWork.matrix(img, r: (k, k, k), bias: (0, 0, 0)) }
        return img.cropped(to: c)
    }
}

/// What is known about a picture before it performs: textures, the point to keep in view, the person cut out of it.
final class Props: @unchecked Sendable {
    static let shared = Props()
    private final class Box { let clip: Clip, still: Moves.Still; init(_ c: Clip, _ s: Moves.Still) { clip = c; still = s } }
    private final class Pair { let front: MTLTexture, back: MTLTexture; init(_ f: MTLTexture, _ b: MTLTexture) { front = f; back = b } }
    private final class Point { let p: CGPoint; init(_ p: CGPoint) { self.p = p } }
    private final class Sheet { let t: MTLTexture; init(_ t: MTLTexture) { self.t = t } }
    private let stills = NSCache<NSString, Box>(), softs = NSCache<NSString, Sheet>(), pairs = NSCache<NSString, AnyObject>(), spots = NSCache<NSString, Point>()
    private init() { stills.totalCostLimit = 170_000_000; softs.countLimit = 60; pairs.countLimit = 4; spots.countLimit = 400 }

    /// Sizes go up in steps of about 1.4, so that one copy serves everything near it.
    private static func step(_ l: CGFloat) -> (Int, CGFloat) { let n = Int((log2(max(64, l) / 64) * 2).rounded(.up)); return (n, 64 * pow(2, CGFloat(n) / 2)) }
    /// Only what changes the picture itself; where and how long it plays doesn't.
    private static func essence(_ c: Clip) -> Clip { var x = c; x.move = nil; x.start = 0; x.sourceStart = 0; x.sourceDuration = 1; x.volume = 1; x.transition = Transition(); x.id = Props.none; x.fx = .none; x.fill = true; x.pose = Pose(); x.keys = []; x.volumeKeys = nil; return x }
    private static let none = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
    /// A photo as it will be shown. `make` draws it when it isn't at hand or has been edited since.
    func still(_ c: Clip, _ url: URL, longest want: CGFloat, make: () -> CIImage?) -> Moves.Still? {
        let (step, longest) = Props.step(want), key = "\(url.path)-\(step)" as NSString, e = Props.essence(c)
        if let b = stills.object(forKey: key), b.clip == e { return b.still }
        guard let img = make(), let t = Stagehand.shared.texture(img, longest: longest) else { return nil }
        let s = Moves.Still(id: "\(url.path)-\(step)-\(e.look.rawValue)", big: t, wide: Double(img.extent.width), tall: Double(img.extent.height), focus: focus(img, key: "\(url.path)-\(c.quarterTurns)-\(c.flipped)-\(c.crop?.x ?? 0)-\(c.crop?.y ?? 0)-\(c.crop?.w ?? 1)"))
        stills.setObject(Box(e, s), forKey: key, cost: t.width * t.height * 16 / 3); softs.removeObject(forKey: s.id as NSString); pairs.removeObject(forKey: key); return s
    }
    /// A small, very soft copy, for behind things.
    func blurred(_ s: Moves.Still) -> MTLTexture? {
        if let t = softs.object(forKey: s.id as NSString) { return t.t }
        guard let i = CIImage(mtlTexture: s.big, options: [.colorSpace: Stagehand.space]) else { return nil }
        let up = i.transformed(by: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: i.extent.height)), k = 128 / max(up.extent.width, up.extent.height)
        let small = up.transformed(by: CGAffineTransform(scaleX: k, y: k), highQualityDownsample: true), e = small.extent
        let mean = Props.brightness(small), lift = min(2.2, max(0.75, 0.41 / max(0.05, mean)))
        let b = ImageWork.matrix(small.clampedToExtent().applyingGaussianBlur(sigma: Double(e.width) / 28).cropped(to: e), r: (lift, lift, lift), bias: (0, 0, 0))
        guard let t = Stagehand.shared.texture(b, longest: 128) else { return nil }
        softs.setObject(Sheet(t), forKey: s.id as NSString); return t
    }
    private static func brightness(_ i: CIImage) -> Double {
        let f = CIFilter.areaAverage(); f.inputImage = i; f.extent = i.extent; var px = [UInt8](repeating: 128, count: 4)
        if let o = f.outputImage { Compositor.context.render(o, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: Stagehand.space) }
        return Double(Int(px[0]) + Int(px[1]) + Int(px[2])) / 765
    }
    /// Where to look: the faces, or else what stands out. In shares of the picture, from its top left.
    func focus(_ img: CIImage, key: String) -> CGPoint {
        if let s = spots.object(forKey: key as NSString) { return s.p }
        let k = min(1, 640 / max(img.extent.width, img.extent.height)), small = img.transformed(by: CGAffineTransform(scaleX: k, y: k))
        let faces = VNDetectFaceRectanglesRequest(), seen = VNGenerateAttentionBasedSaliencyImageRequest(); var p = CGPoint(x: 0.5, y: 0.5)
        try? VNImageRequestHandler(ciImage: small).perform([faces])
        var box = (faces.results ?? []).filter { $0.confidence > 0.4 }.map(\.boundingBox).reduce(CGRect.null) { $0.union($1) }
        if box.isNull { try? VNImageRequestHandler(ciImage: small).perform([seen]); box = (seen.results?.first?.salientObjects ?? []).map(\.boundingBox).max { $0.width * $0.height < $1.width * $1.height } ?? .null }
        if !box.isNull { p = CGPoint(x: box.midX, y: 1 - box.midY) }
        spots.setObject(Point(p), forKey: key as NSString); return p
    }
    /// The person (or thing) in front and the place behind, filled in where they stood. Nil when nothing stands out.
    func layers(_ c: Clip, _ url: URL, longest want: CGFloat, make: () -> CIImage?) -> (front: MTLTexture, back: MTLTexture)? {
        let (step, longest) = Props.step(want), key = "\(url.path)-\(step)" as NSString
        if let p = pairs.object(forKey: key) { return (p as? Pair).map { ($0.front, $0.back) } }
        guard let whole = make() else { return nil }
        let k = min(1, longest / max(whole.extent.width, whole.extent.height)), img = whole.transformed(by: CGAffineTransform(translationX: -whole.extent.minX, y: -whole.extent.minY)).transformed(by: CGAffineTransform(scaleX: k, y: k), highQualityDownsample: true), e = img.extent.integral
        func no() -> (front: MTLTexture, back: MTLTexture)? { pairs.setObject(NSNull(), forKey: key); return nil }
        guard let rough = Props.mask(img) else { return no() }
        let mask = ImageWork.matrix(rough, r: (1.6, 1.6, 1.6), bias: (-0.3, -0.3, -0.3)).applyingFilter("CIColorClamp").cropped(to: e)
        let share = Props.share(mask); guard share > 0.03, share < 0.8 else { return no() }
        let cut = CIFilter.blendWithRedMask(); cut.inputImage = img; cut.maskImage = mask; cut.backgroundImage = CIImage.empty()
        let grown = mask.clampedToExtent().applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: max(2, e.width * 0.014)]).cropped(to: e)
        let hole = CIFilter.blendWithRedMask(); hole.inputImage = CIImage.empty(); hole.maskImage = grown; hole.backgroundImage = img
        guard let front = cut.outputImage?.cropped(to: e), let open = hole.outputImage?.cropped(to: e) else { return no() }
        // The hole is filled from its edges inwards with softer and softer copies of what is around it.
        var back = open
        for s in [0.008, 0.025, 0.07] { back = back.composited(over: open.applyingGaussianBlur(sigma: Double(e.width) * s).cropped(to: e)) }
        let last = open.applyingGaussianBlur(sigma: Double(e.width) * 0.2).cropped(to: e).unpremultiplyingAlpha().settingAlphaOne(in: e)
        back = back.composited(over: last).cropped(to: e)
        guard let a = Stagehand.shared.texture(front, longest: longest), let b = Stagehand.shared.texture(back, longest: longest) else { return no() }
        pairs.setObject(Pair(a, b), forKey: key); return (a, b)
    }
    /// How much of it is white, 0...1. A mask only has a red channel.
    private static func share(_ i: CIImage) -> Double {
        let f = CIFilter.areaAverage(); f.inputImage = i; f.extent = i.extent; var px = [UInt8](repeating: 0, count: 4)
        if let o = f.outputImage { Compositor.context.render(o, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: Stagehand.space) }
        return Double(px[0]) / 255
    }
    private static func mask(_ img: CIImage) -> CIImage? {
        let e = img.extent, h = VNImageRequestHandler(ciImage: img); var b: CVPixelBuffer?
        let things = VNGenerateForegroundInstanceMaskRequest()
        if (try? h.perform([things])) != nil, let r = things.results?.first { b = try? r.generateScaledMaskForImage(forInstances: r.allInstances, from: h) }
        // The person finder answers with noise when there is no one, so it is only asked about pictures with people in them.
        let people = VNDetectHumanRectanglesRequest(), faces = VNDetectFaceRectanglesRequest()
        if b == nil { try? h.perform([people, faces]) }
        if b == nil, people.results?.isEmpty == false || faces.results?.isEmpty == false { let p = VNGeneratePersonSegmentationRequest(); p.qualityLevel = .accurate; p.outputPixelFormat = kCVPixelFormatType_OneComponent8; try? h.perform([p]); b = p.results?.first?.pixelBuffer }
        guard let b else { return nil }; let m = CIImage(cvPixelBuffer: b)
        return m.transformed(by: CGAffineTransform(scaleX: e.width / m.extent.width, y: e.height / m.extent.height)).cropped(to: e)
    }
}
