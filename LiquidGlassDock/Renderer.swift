import UIKit
import SwiftUI
import Metal
import MetalKit
import CoreMotion
import QuartzCore

struct GlassUniforms {
    var tint: SIMD4<Float> = SIMD4<Float>(0.82, 0.90, 1.0, 0.12)
    var viewport: SIMD2<Float> = .zero
    var dockCenter: SIMD2<Float> = .zero
    var dockHalf: SIMD2<Float> = SIMD2<Float>(1, 1)
    var light: SIMD2<Float> = SIMD2<Float>(0.15, -0.55)
    var touch: SIMD2<Float> = .zero
    var radius: Float = 46
    var edge: Float = 30
    var refraction: Float = 20
    var dispersion: Float = 0.20
    var maxLod: Float = 3.2
    var saturation: Float = 1.38
    var brightness: Float = 1.10
    var rimPower: Float = 3.0
    var time: Float = 0
    var scroll: Float = 0.12
    var touchStrength: Float = 0
    var touchRadius: Float = 90
    var enabled: Float = 1
}

final class DockRenderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    let queue: MTLCommandQueue
    private var scenePipeline: MTLRenderPipelineState?
    private var compositePipeline: MTLRenderPipelineState?
    private var sceneTexture: MTLTexture?
    private let motion = CMMotionManager()
    private var lastTime = CACurrentMediaTime()
    private var lightTarget = SIMD2<Float>(0.15, -0.55)

    let settings: RenderSettings
    var dockRect: CGRect = .zero
    var time: Float = 0
    var scroll: Float = 0.12
    var touching = false
    var touchPoint = CGPoint.zero
    var touchStrength: Float = 0

    init(settings: RenderSettings) {
        self.settings = settings
        let dev = MTLCreateSystemDefaultDevice()!
        self.device = dev
        self.queue = dev.makeCommandQueue()!
        super.init()
        buildPipelines()
        if motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 1.0 / 60.0
            motion.startDeviceMotionUpdates()
        }
    }

    private func buildPipelines() {
        do {
            let lib = try device.makeLibrary(source: DockRenderer.shaderSource, options: nil)
            let d1 = MTLRenderPipelineDescriptor()
            d1.vertexFunction = lib.makeFunction(name: "fullscreenVertex")
            d1.fragmentFunction = lib.makeFunction(name: "sceneFragment")
            d1.colorAttachments[0].pixelFormat = .bgra8Unorm
            scenePipeline = try device.makeRenderPipelineState(descriptor: d1)

            let d2 = MTLRenderPipelineDescriptor()
            d2.vertexFunction = lib.makeFunction(name: "fullscreenVertex")
            d2.fragmentFunction = lib.makeFunction(name: "compositeFragment")
            d2.colorAttachments[0].pixelFormat = .bgra8Unorm
            compositePipeline = try device.makeRenderPipelineState(descriptor: d2)
        } catch {
            NSLog("LiquidGlassDock pipeline error: \(error)")
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        sceneTexture = nil
    }

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let pass = view.currentRenderPassDescriptor,
              let scenePipeline = scenePipeline,
              let compositePipeline = compositePipeline,
              let cb = queue.makeCommandBuffer() else { return }

        let w = view.drawableSize.width
        let h = view.drawableSize.height
        guard w > 0, h > 0 else { return }

        let now = CACurrentMediaTime()
        let dt = Float(min(max(now - lastTime, 0), 0.05))
        lastTime = now
        time += dt

        if settings.autoScroll {
            scroll += dt * 0.05 * settings.scrollSpeed
        }
        touchStrength += ((touching ? 1.0 : 0.0) - touchStrength) * min(1.0, dt * 12.0)

        if let g = motion.deviceMotion?.gravity {
            lightTarget = SIMD2<Float>(Float(-g.x) * 1.2 + 0.12, Float(g.y) * 1.2 - 0.50)
        } else {
            lightTarget = SIMD2<Float>(0.15 + sinf(time * 0.7) * 0.3, -0.55)
        }

        let sx = Float(w / max(view.bounds.width, 1))
        let sy = Float(h / max(view.bounds.height, 1))
        let lp = lightTarget
        let ln = sqrtf(lp.x * lp.x + lp.y * lp.y) + 1e-5

        var u = GlassUniforms()
        u.viewport = SIMD2<Float>(Float(w), Float(h))
        u.dockCenter = SIMD2<Float>(Float(dockRect.midX) * sx, Float(dockRect.midY) * sy)
        u.dockHalf = SIMD2<Float>(Float(dockRect.width * 0.5) * sx, Float(dockRect.height * 0.5) * sy)
        u.radius = min(u.dockHalf.x, u.dockHalf.y)
        u.edge = max(settings.edge * sx, 1)
        u.refraction = settings.refraction * sx
        u.dispersion = settings.dispersion
        u.maxLod = settings.blur
        u.saturation = settings.saturation
        u.brightness = settings.brightness
        u.rimPower = 3.0
        u.time = time
        u.scroll = scroll
        u.light = SIMD2<Float>(lp.x / ln, lp.y / ln)
        u.touch = SIMD2<Float>(Float(touchPoint.x) * sx, Float(touchPoint.y) * sy)
        u.touchStrength = touchStrength
        u.touchRadius = 110 * sx
        u.tint = SIMD4<Float>(0.82, 0.90, 1.0, settings.tintStrength)
        let systemOn = settings.useSystemGlass && DockMetrics.systemGlassAvailable
        u.enabled = systemOn ? 0 : 1

        let iw = Int(w)
        let ih = Int(h)
        if sceneTexture == nil || sceneTexture!.width != iw || sceneTexture!.height != ih {
            let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                                                              width: iw,
                                                              height: ih,
                                                              mipmapped: true)
            td.usage = [.renderTarget, .shaderRead]
            td.storageMode = .private
            sceneTexture = device.makeTexture(descriptor: td)
        }
        guard let sceneTexture = sceneTexture else { return }

        let scenePass = MTLRenderPassDescriptor()
        scenePass.colorAttachments[0].texture = sceneTexture
        scenePass.colorAttachments[0].loadAction = .dontCare
        scenePass.colorAttachments[0].storeAction = .store

        if let enc = cb.makeRenderCommandEncoder(descriptor: scenePass) {
            enc.setRenderPipelineState(scenePipeline)
            enc.setFragmentBytes(&u, length: MemoryLayout<GlassUniforms>.stride, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }

        if let blit = cb.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: sceneTexture)
            blit.endEncoding()
        }

        if let enc = cb.makeRenderCommandEncoder(descriptor: pass) {
            enc.setRenderPipelineState(compositePipeline)
            enc.setFragmentTexture(sceneTexture, index: 0)
            enc.setFragmentBytes(&u, length: MemoryLayout<GlassUniforms>.stride, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }

        cb.present(drawable)
        cb.commit()
    }

    static let shaderSource = #"""
#include <metal_stdlib>
using namespace metal;

struct GlassUniforms {
    float4 tint;
    float2 viewport;
    float2 dockCenter;
    float2 dockHalf;
    float2 light;
    float2 touch;
    float radius;
    float edge;
    float refraction;
    float dispersion;
    float maxLod;
    float saturation;
    float brightness;
    float rimPower;
    float time;
    float scroll;
    float touchStrength;
    float touchRadius;
    float enabled;
};

struct VOut {
    float4 pos [[position]];
    float2 uv;
};

vertex VOut fullscreenVertex(uint vid [[vertex_id]]) {
    float2 pos[4] = { float2(-1.0, -1.0), float2(1.0, -1.0), float2(-1.0, 1.0), float2(1.0, 1.0) };
    float2 uv[4] = { float2(0.0, 1.0), float2(1.0, 1.0), float2(0.0, 0.0), float2(1.0, 0.0) };
    VOut o;
    o.pos = float4(pos[vid], 0.0, 1.0);
    o.uv = uv[vid];
    return o;
}

float sdRoundBox(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float3 palette(float t) {
    return 0.5 + 0.5 * cos(6.28318 * (t + float3(0.0, 0.33, 0.67)));
}

fragment float4 sceneFragment(VOut in [[stage_in]],
                              constant GlassUniforms &u [[buffer(0)]]) {
    float2 uv = in.uv;
    float aspect = u.viewport.x / max(u.viewport.y, 1.0);
    float2 p = float2(uv.x * aspect, uv.y);
    float t = u.time * 0.10;

    float n1 = 0.5 + 0.5 * sin(p.x * 3.1 + t * 1.4 + sin(p.y * 4.0 - t));
    float n2 = 0.5 + 0.5 * cos(p.y * 4.3 - t * 1.2 + sin(p.x * 2.6 + t * 0.8));
    float n3 = 0.5 + 0.5 * sin((p.x + p.y) * 5.0 + t * 0.7);

    float3 bg = mix(float3(0.05, 0.08, 0.32), float3(0.62, 0.12, 0.52), n1);
    bg = mix(bg, float3(0.04, 0.45, 0.62), n2 * 0.55);
    bg += float3(1.0, 0.55, 0.15) * pow(n3, 5.0) * 0.45;
    float2 q = uv - 0.5;
    bg *= 1.0 - 0.55 * dot(q, q);

    float2 g = float2(p.x, p.y + u.scroll);
    float cell = 0.132;
    float2 cellId = floor(g / cell);
    float2 f = fract(g / cell) - 0.5;
    float2 local = f * cell;
    float hs = 0.046;
    float dTile = sdRoundBox(local, float2(hs, hs), 0.021);
    float tile = 1.0 - smoothstep(-0.0015, 0.0015, dTile);

    float rnd = hash21(cellId);
    float3 tc = mix(palette(rnd), float3(1.0), 0.12) * 0.95;

    float2 lf = local / hs;
    float kind = floor(rnd * 16.0);
    float gl = 0.0;
    if (kind < 4.0) {
        gl = 1.0 - smoothstep(0.0, 0.10, abs(length(lf) - 0.45));
    } else if (kind < 8.0) {
        float box = max(abs(lf.x), abs(lf.y));
        gl = 1.0 - smoothstep(0.0, 0.08, abs(box - 0.42));
    } else if (kind < 12.0) {
        float dx = min(abs(lf.x - lf.y), abs(lf.x + lf.y));
        gl = 1.0 - smoothstep(0.0, 0.08, dx - 0.08);
    } else {
        float plus = max(1.0 - smoothstep(0.0, 0.08, abs(lf.x) - 0.12),
                         1.0 - smoothstep(0.0, 0.08, abs(lf.y) - 0.12));
        gl = plus * (1.0 - smoothstep(0.42, 0.52, max(abs(lf.x), abs(lf.y))));
    }
    gl = saturate(gl);
    tc = mix(tc, float3(1.0), gl * 0.9);

    float2 lab = float2(local.x, local.y - 0.064);
    float label = (1.0 - smoothstep(0.0, 0.004, abs(lab.y) - 0.005)) *
                  (1.0 - smoothstep(0.0, 0.006, abs(lab.x) - 0.030));

    float3 col = bg;
    col = mix(col, tc, tile);
    col = mix(col, float3(1.0), label * 0.5 * (1.0 - tile));
    return float4(col, 1.0);
}

fragment float4 compositeFragment(VOut in [[stage_in]],
                                  texture2d<float> scene [[texture(0)]],
                                  constant GlassUniforms &u [[buffer(0)]]) {
    constexpr sampler smp(address::clamp_to_edge, filter::linear, mip_filter::linear);

    float2 uv = in.uv;
    float3 base = scene.sample(smp, uv, level(0.0)).rgb;
    if (u.enabled < 0.5) {
        return float4(base, 1.0);
    }

    float2 fragPx = uv * u.viewport;
    float2 p = fragPx - u.dockCenter;
    float d = sdRoundBox(p, u.dockHalf, u.radius);

    float shadow = exp(-max(d, 0.0) / max(u.radius * 0.22, 1.0)) * step(0.0, d) * 0.45;
    base *= 1.0 - shadow;

    float mask = 1.0 - smoothstep(-1.0, 1.0, d);
    if (mask <= 0.0) {
        return float4(base, 1.0);
    }

    float edgeT = saturate(1.0 - (-d) / max(u.edge, 1.0));
    float e = 1.0;
    float2 n2 = float2(
        sdRoundBox(p + float2(e, 0.0), u.dockHalf, u.radius) - sdRoundBox(p - float2(e, 0.0), u.dockHalf, u.radius),
        sdRoundBox(p + float2(0.0, e), u.dockHalf, u.radius) - sdRoundBox(p - float2(0.0, e), u.dockHalf, u.radius)
    );
    n2 = normalize(n2 + float2(1e-5, 1e-5));

    float td = length(p - (u.touch - u.dockCenter)) / max(u.touchRadius, 1.0);
    float touchMask = pow(saturate(1.0 - td), 2.0) * u.touchStrength;
    float2 offPx = n2 * (u.refraction * (pow(edgeT, 2.2) + touchMask * 0.8));
    float2 off = offPx / max(u.viewport, float2(1.0, 1.0));

    float3 gcol;
    gcol.r = scene.sample(smp, uv + off * (1.0 + u.dispersion), level(0.0)).r;
    gcol.g = scene.sample(smp, uv + off, level(0.0)).g;
    gcol.b = scene.sample(smp, uv + off * (1.0 - u.dispersion), level(0.0)).b;

    float lod = mix(u.maxLod, 1.2, edgeT);
    float3 blurred = scene.sample(smp, uv + off, level(lod)).rgb;
    gcol = mix(gcol, blurred, 0.88);

    float luma = dot(gcol, float3(0.2126, 0.7152, 0.0722));
    gcol = mix(float3(luma, luma, luma), gcol, u.saturation) * u.brightness;
    gcol = mix(gcol, u.tint.rgb, u.tint.a * (0.35 + 0.65 * luma));

    float2 L = normalize(u.light + float2(1e-5, 1e-5));
    float rim = pow(edgeT, u.rimPower);
    float spec = pow(saturate(dot(n2, L)), 6.0) * rim;
    float line = smoothstep(0.0, 1.5, -d) * (1.0 - smoothstep(1.5, 3.5, -d));
    gcol += float3(1.0, 1.0, 1.0) * (spec * 1.5 + line * 0.06);
    gcol += float3(0.55, 0.75, 1.0) * touchMask * 0.12;

    float3 inside = mix(base, gcol, 0.88 + 0.12 * edgeT);
    return float4(mix(base, inside, mask), 1.0);
}
"""#
}

final class DockMTKView: MTKView {
    weak var renderer: DockRenderer?
    var safeBottom: CGFloat = 0
    private var lastTouch: CGPoint?

    override func layoutSubviews() {
        super.layoutSubviews()
        renderer?.dockRect = DockMetrics.rect(in: bounds,
                                              safeBottom: max(safeBottom, safeAreaInsets.bottom))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        lastTouch = t.location(in: self)
        handle(t, phase: .began)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        handle(t, phase: .moved)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        handle(t, phase: .ended)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        handle(t, phase: .cancelled)
    }

    private func handle(_ t: UITouch, phase: UITouch.Phase) {
        guard let r = renderer else { return }
        let pt = t.location(in: self)
        let inDock = r.dockRect.insetBy(dx: -12, dy: -12).contains(pt)
        switch phase {
        case .began:
            r.touchPoint = pt
            r.touching = inDock
        case .moved:
            if let last = lastTouch {
                let dy = Float((pt.y - last.y) / max(bounds.height, 1))
                r.scroll += -dy
            }
            r.touchPoint = pt
            r.touching = inDock
        default:
            r.touching = false
        }
        lastTouch = pt
    }
}

struct DockMetalView: UIViewRepresentable {
    let settings: RenderSettings
    var safeBottom: CGFloat

    final class Coordinator {
        let renderer: DockRenderer
        init(settings: RenderSettings) {
            renderer = DockRenderer(settings: settings)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(settings: settings)
    }

    func makeUIView(context: Context) -> DockMTKView {
        let view = DockMTKView(frame: .zero, device: context.coordinator.renderer.device)
        view.renderer = context.coordinator.renderer
        view.delegate = context.coordinator.renderer
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 60
        view.isPaused = false
        view.enableSetNeedsDisplay = false
        view.isOpaque = true
        view.backgroundColor = .black
        view.safeBottom = safeBottom
        return view
    }

    func updateUIView(_ uiView: DockMTKView, context: Context) {
        uiView.safeBottom = safeBottom
        uiView.setNeedsLayout()
    }
}
