import Metal
import MetalKit
import QuartzCore

final class MetalMapRenderer: NSObject, MTKViewDelegate {
    private struct MapUniforms {
        var viewportSize: SIMD2<Float>
        var textureSize: SIMD2<Float>
        var center: SIMD2<Float>
        var zoom: Float
        var projection: UInt32
        var yaw: Float
        var pitch: Float
        var time: Float
        var padding: Float = 0
    }

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let lock = NSLock()
    private var textures: [MTLTexture] = []
    private var textureSize = SIMD2<Float>(1, 1)
    private var currentFrameID: UUID?
    private var camera = MapCameraState.flatOverview
    private var cameraEpoch = CACurrentMediaTime()
    private let startTime = CACurrentMediaTime()

    init(device: MTLDevice, colorPixelFormat: MTLPixelFormat) throws {
        self.device = device
        guard let commandQueue = device.makeCommandQueue() else {
            throw RendererInitializationError.commandQueueUnavailable
        }
        self.commandQueue = commandQueue

        let library = try device.makeLibrary(source: MetalShaderSource.map, options: nil)
        guard
            let vertexFunction = library.makeFunction(name: "mapFullscreenVertex"),
            let fragmentFunction = library.makeFunction(name: "mapFragment")
        else {
            throw RendererInitializationError.shaderFunctionUnavailable
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "World Map Pipeline"
        descriptor.vertexFunction = vertexFunction
        descriptor.fragmentFunction = fragmentFunction
        descriptor.colorAttachments[0].pixelFormat = colorPixelFormat
        self.pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        super.init()
    }

    func setFrame(_ frame: MapFrame?) {
        lock.lock()
        defer { lock.unlock() }

        guard let frame else {
            textures = []
            textureSize = SIMD2<Float>(1, 1)
            currentFrameID = nil
            return
        }
        guard currentFrameID != frame.id else { return }

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm_srgb,
            width: frame.width,
            height: frame.height,
            mipmapped: false
        )
        descriptor.storageMode = device.hasUnifiedMemory ? .shared : .managed
        descriptor.usage = [.shaderRead]

        let planes = frame.texturePlanesBGRA()
        var uploadedTextures: [MTLTexture] = []
        uploadedTextures.reserveCapacity(planes.count)

        for (index, plane) in planes.enumerated() {
            guard let texture = device.makeTexture(descriptor: descriptor) else {
                return
            }
            texture.label = "Map Layer \(index)"
            plane.withUnsafeBytes { bytes in
                guard let address = bytes.baseAddress else { return }
                texture.replace(
                    region: MTLRegionMake2D(0, 0, frame.width, frame.height),
                    mipmapLevel: 0,
                    withBytes: address,
                    bytesPerRow: frame.width * 4
                )
            }
            uploadedTextures.append(texture)
        }

        textures = uploadedTextures
        textureSize = SIMD2(Float(frame.width), Float(frame.height))
        currentFrameID = frame.id
    }

    func setCamera(_ newCamera: MapCameraState) {
        let clamped = newCamera.clamped()
        lock.lock()
        defer { lock.unlock() }
        guard clamped != camera else { return }
        camera = clamped
        cameraEpoch = CACurrentMediaTime()
    }

    func effectiveCamera(at time: CFTimeInterval = CACurrentMediaTime()) -> MapCameraState {
        lock.lock()
        defer { lock.unlock() }
        return effectiveCameraLocked(at: time)
    }

    private func effectiveCameraLocked(at time: CFTimeInterval) -> MapCameraState {
        var result = camera
        if result.projection == .globe, result.globeRotationRate != 0 {
            result.globeYaw += (time - cameraEpoch) * result.globeRotationRate
            result.globeYaw = result.globeYaw.truncatingRemainder(dividingBy: Double.pi * 2)
        }
        return result
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard
            let drawable = view.currentDrawable,
            let passDescriptor = view.currentRenderPassDescriptor,
            let commandBuffer = commandQueue.makeCommandBuffer(),
            let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: passDescriptor)
        else {
            return
        }

        let now = CACurrentMediaTime()
        lock.lock()
        let drawTextures = textures
        let drawTextureSize = textureSize
        let drawCamera = effectiveCameraLocked(at: now)
        lock.unlock()

        guard drawTextures.count == 4 else {
            encoder.endEncoding()
            commandBuffer.present(drawable)
            commandBuffer.commit()
            return
        }

        var uniforms = MapUniforms(
            viewportSize: SIMD2(Float(view.drawableSize.width), Float(view.drawableSize.height)),
            textureSize: drawTextureSize,
            center: SIMD2(Float(drawCamera.centerU), Float(drawCamera.centerV)),
            zoom: Float(drawCamera.zoom),
            projection: drawCamera.projection == .flat ? 0 : 1,
            yaw: Float(drawCamera.globeYaw),
            pitch: Float(drawCamera.globePitch),
            time: Float(now - startTime)
        )

        encoder.label = "World Map Render Encoder"
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<MapUniforms>.stride, index: 0)
        for (index, texture) in drawTextures.enumerated() {
            encoder.setFragmentTexture(texture, index: index)
        }
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}

enum RendererInitializationError: Error, LocalizedError {
    case metalUnavailable
    case commandQueueUnavailable
    case shaderFunctionUnavailable

    var errorDescription: String? {
        switch self {
        case .metalUnavailable:
            return "Metal is unavailable on this Mac."
        case .commandQueueUnavailable:
            return "Metal could not create a command queue."
        case .shaderFunctionUnavailable:
            return "The map shader entry points could not be compiled."
        }
    }
}
