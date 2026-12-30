import CoreImage
import CoreVideo
import Metal
import simd

/// Draws pictures on plates in space, blurred by how far they travel while the shutter is open. The shader is compiled when it is first needed.
final class Stagehand: @unchecked Sendable {
    static let shared = Stagehand()

    struct Plate {
        var texture: MTLTexture?
        var half: SIMD2<Float>                    // half its size, in canvas widths
        var open: simd_float3x3, middle: simd_float3x3, close: simd_float3x3     // plate to canvas, at three moments
        var tile = true                           // mirrored on and on past its edges
        var rect = SIMD4<Float>(0, 0, 1, 1)       // the part of the texture that is shown
        var band = SIMD4<Float>(-9, 9, -9, 9)     // the part of the canvas it may touch
        var round: Float = 0, border: Float = 0, split: Float = 0, shade: Float = 1, alpha: Float = 1, soft: Float = 0
        var kind: Float = 0                       // 0 picture, 1 shadow, 2 the darkened corners, 3 a speck of light
        var most = 26
    }
    private struct U { var i0, im, i1: simd_float3x3; var a, b, rect, band, d: SIMD4<Float> }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct U { float3x3 i0, im, i1; float4 a, b, rect, band, d; };
    struct V { float4 p [[position]]; float2 c; };
    vertex V plateV(uint i [[vertex_id]], constant float4& box [[buffer(1)]], constant float& tall [[buffer(2)]]) {
        float2 q = float2(i & 1, i >> 1), c = mix(box.xy, box.zw, q); V o; o.c = c; o.p = float4(c.x * 2, -c.y * 2 / tall, 0, 1); return o;
    }
    static float2 on(float3x3 m, float2 c) { float3 q = m * float3(c, 1); return q.xy / q.z; }
    static float edge(float2 p, float2 h, float r) { float2 q = abs(p) - (h - r); return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r; }
    fragment float4 plateF(V v [[stage_in]], constant U& u [[buffer(0)]], texture2d<float> tex [[texture(0)]]) {
        constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);
        float2 c = v.c, h = u.a.xy;
        if (u.d.y > 1.5 && u.d.y < 2.5) { float r = length(float2(c.x * 1.25, c.y / u.d.w * 1.25)), k = clamp((r - 0.38) / 0.5, 0.0, 1.0); return float4(0, 0, 0, u.b.z * k * k); }
        float3 q = u.im * float3(c, 1); float2 um = on(u.im, c), u0 = on(u.i0, c), u1 = on(u.i1, c);
        float2 dx = dfdx(um), dy = dfdy(um); float px = max(1e-5, max(length(dx), length(dy)) * 0.75);
        if (q.z <= 0 || q.z > 20 || c.x < u.band.x || c.x >= u.band.y || c.y < u.band.z || c.y >= u.band.w) return float4(0);
        if (u.d.y > 0.5) { float d = edge(um, h, u.a.z), w = max(u.d.z, px), a = u.b.z * (1 - smoothstep(-w, w, d)); return u.d.y > 2.5 ? float4(a) : float4(0, 0, 0, a); }
        int n = int(u.b.w); float2 size = float2(tex.get_width(), tex.get_height()), per = u.rect.zw * size / (2 * h);
        float stride = max(max(length(dx * per), length(dy * per)), length((u1 - u0) * per) / float(max(n, 1)) * 0.6), l = max(0.0, log2(max(stride, 1e-4)));
        float4 sum = 0;
        for (int i = 0; i < n; i++) {
            float f = n > 1 ? (float(i) + 0.5) / float(n) : 0.5; float2 p = (1 - f) * (1 - 2 * f) * u0 + 4 * f * (1 - f) * um + f * (2 * f - 1) * u1;
            float4 k; float3 e = u.b.x > 0 ? float3(1 + u.b.x, 1, 1 - u.b.x) : float3(1); 
            for (int j = 0; j < 3; j++) {
                float2 t = p * e[j] / h * 0.5 + 0.5;
                if (u.d.x > 0.5) { t = fract(t * 0.5) * 2; t = 1 - abs(1 - t); }
                float4 g = tex.sample(s, u.rect.xy + clamp(t, 0.0, 1.0) * u.rect.zw, level(l));
                if (u.b.x <= 0) { k = g; break; }
                k[j] = g[j]; if (j == 1) k.a = g.a;
            }
            if (u.d.x < 0.5) {
                float d = edge(p, h, u.a.z);
                if (u.a.w > 0) { float in = clamp(0.5 - (d + u.a.w) / px, 0.0, 1.0); k = mix(float4(0.98, 0.973, 0.961, 1), k, in); }
                k *= clamp(0.5 - d / px, 0.0, 1.0);
            }
            sum += k;
        }
        sum /= float(n); return float4(sum.rgb * u.b.y, sum.a) * u.b.z;
    }
    """

    let device: MTLDevice?
    private let queue: MTLCommandQueue?
    private var pipe: MTLRenderPipelineState?
    private var cache: CVMetalTextureCache?
    private var pools: [String: CVPixelBufferPool] = [:]
    private var blank: MTLTexture?
    private let lock = NSLock()

    private init() {
        device = MTLCreateSystemDefaultDevice(); queue = device?.makeCommandQueue()
        guard let device else { return }
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
        do {
            let lib = try device.makeLibrary(source: Stagehand.source, options: nil), d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "plateV"); d.fragmentFunction = lib.makeFunction(name: "plateF")
            let c = d.colorAttachments[0]!; c.pixelFormat = .bgra8Unorm; c.isBlendingEnabled = true
            c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipe = try device.makeRenderPipelineState(descriptor: d)
        } catch { print("STAGE \(error)") }
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1, height: 1, mipmapped: false); blank = device.makeTexture(descriptor: t)
    }
    var isReady: Bool { pipe != nil }

    private func buffer(_ w: Int, _ h: Int) -> CVPixelBuffer? {
        let k = "\(w)x\(h)"
        if pools[k] == nil {
            if pools.count > 12 { pools.removeAll() }
            var p: CVPixelBufferPool?
            CVPixelBufferPoolCreate(nil, nil, [kCVPixelBufferPixelFormatTypeKey: Int(kCVPixelFormatType_32BGRA), kCVPixelBufferWidthKey: w, kCVPixelBufferHeightKey: h, kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()] as CFDictionary, &p)
            pools[k] = p
        }
        guard let p = pools[k] else { return nil }; var b: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, p, &b); return b
    }
    private func wrap(_ b: CVPixelBuffer) -> CVMetalTexture? {
        guard let cache else { return nil }; var t: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(nil, cache, b, nil, .bgra8Unorm, CVPixelBufferGetWidth(b), CVPixelBufferGetHeight(b), 0, &t); return t
    }

    /// A picture as a texture with smaller copies of itself, no longer than `longest` pixels.
    func texture(_ img: CIImage, longest: CGFloat) -> MTLTexture? {
        let e = img.extent; guard let device, let queue, !e.isInfinite, e.width > 0, e.height > 0 else { return nil }
        let k = min(1, longest / max(e.width, e.height)), w = max(1, Int((e.width * k).rounded())), h = max(1, Int((e.height * k).rounded()))
        lock.lock(); let made = buffer(w, h); lock.unlock()
        guard let b = made else { return nil }
        let small = img.transformed(by: CGAffineTransform(translationX: -e.minX, y: -e.minY)).transformed(by: CGAffineTransform(scaleX: CGFloat(w) / e.width, y: CGFloat(h) / e.height), highQualityDownsample: true)
        Compositor.context.render(small, to: b, bounds: CGRect(x: 0, y: 0, width: w, height: h), colorSpace: Stagehand.space)
        lock.lock(); defer { lock.unlock() }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: true); d.usage = .shaderRead; d.storageMode = .private
        guard let held = wrap(b), let from = CVMetalTextureGetTexture(held), let to = device.makeTexture(descriptor: d), let c = queue.makeCommandBuffer(), let l = c.makeBlitCommandEncoder() else { return nil }
        l.copy(from: from, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0), sourceSize: MTLSize(width: w, height: h, depth: 1), to: to, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        if to.mipmapLevelCount > 1 { l.generateMipmaps(for: to) }
        l.endEncoding(); c.commit(); withExtendedLifetime(held) { c.waitUntilCompleted() }; return to
    }
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    /// Everything on one canvas, furthest first, on black.
    func draw(_ plates: [Plate], size: CGSize) -> CIImage? {
        lock.lock(); defer { lock.unlock() }
        let w = Int(size.width), h = Int(size.height); var tall = Float(size.height / size.width)
        guard let pipe, let queue, w > 0, h > 0, let b = buffer(w, h), let held = wrap(b), let to = CVMetalTextureGetTexture(held), let c = queue.makeCommandBuffer() else { return nil }
        let d = MTLRenderPassDescriptor(); d.colorAttachments[0].texture = to; d.colorAttachments[0].loadAction = .clear; d.colorAttachments[0].storeAction = .store; d.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        guard let e = c.makeRenderCommandEncoder(descriptor: d) else { return nil }
        e.setRenderPipelineState(pipe); e.setVertexBytes(&tall, length: 4, index: 2)
        for p in plates {
            guard p.kind > 0 || p.texture != nil, var box = Stagehand.reach(p, tall) else { continue }
            let i0 = p.open.inverse, im = p.middle.inverse, i1 = p.close.inverse
            guard im.columns.0.x.isFinite, i0.columns.0.x.isFinite, i1.columns.0.x.isFinite else { continue }
            let n = p.kind > 0 ? 1 : Stagehand.samples(i0, i1, box, p.most)
            var u = U(i0: i0, im: im, i1: i1, a: [p.half.x, p.half.y, p.round, p.border], b: [p.split, p.shade, p.alpha, Float(n)], rect: p.rect, band: p.band, d: [p.tile ? 1 : 0, p.kind, p.soft, tall])
            e.setVertexBytes(&box, length: 16, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<U>.stride, index: 0); e.setFragmentTexture(p.texture ?? blank, index: 0)
            e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        e.endEncoding(); c.commit(); withExtendedLifetime(held) { c.waitUntilCompleted() }
        return CIImage(cvPixelBuffer: b, options: [.colorSpace: Stagehand.space])
    }
    /// The part of the canvas a plate can touch while the shutter is open; nil when it is out of sight.
    private static func reach(_ p: Plate, _ tall: Float) -> SIMD4<Float>? {
        let all = SIMD4<Float>(-0.5, -tall / 2, 0.5, tall / 2); if p.tile || p.kind == 2 { return all }
        let grow = 1 + p.split; var lo = SIMD2<Float>(9, 9), hi = -lo, behind = 0
        for m in [p.open, p.middle, p.close] { for sx in [Float(-1), 1] { for sy in [Float(-1), 1] {
            let q = m * SIMD3<Float>(sx * (p.half.x * grow + p.soft), sy * (p.half.y * grow + p.soft), 1)
            if q.z < 0.06 { behind += 1; continue }
            let c = SIMD2<Float>(q.x, q.y) / q.z; lo = simd_min(lo, c); hi = simd_max(hi, c)
        } } }
        if behind == 12 { return nil }; if behind > 0 { return all }
        lo = simd_max(lo - 0.004, SIMD2(all.x, all.y)); hi = simd_min(hi + 0.004, SIMD2(all.z, all.w)); return lo.x < hi.x && lo.y < hi.y ? SIMD4(lo.x, lo.y, hi.x, hi.y) : nil
    }
    private static func samples(_ a: simd_float3x3, _ b: simd_float3x3, _ box: SIMD4<Float>, _ most: Int) -> Int {
        func on(_ m: simd_float3x3, _ c: SIMD2<Float>) -> SIMD2<Float>? { let q = m * SIMD3(c.x, c.y, 1); return q.z > 0.02 ? SIMD2(q.x, q.y) / q.z : nil }
        var far: Float = 0
        for x in 0...3 { for y in 0...3 { let c = SIMD2(box.x + (box.z - box.x) * Float(x) / 3, box.y + (box.w - box.y) * Float(y) / 3); if let p = on(a, c), let q = on(b, c) { far = max(far, simd_reduce_max(simd_abs(p - q))) } } }
        return far < 0.0015 ? 1 : max(1, min(most, Int(8 + far * 60)))
    }
}
