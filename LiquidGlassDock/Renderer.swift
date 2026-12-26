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
            guard let lib = device.makeDefaultLibrary() else {
                NSLog("LiquidGlassDock: default Metal library missing")
                return
            }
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
