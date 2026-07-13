import AppKit
import MetalKit
import SwiftUI

/// A native SwiftUI map surface backed by an AppKit `MTKView`.
public struct WorldMapView: NSViewRepresentable {
    public typealias NSViewType = WorldMapMetalView

    public var mapFrame: MapFrame?
    @Binding public var camera: MapCameraState
    public var onSelect: ((NormalizedMapCoordinate) -> Void)?
    public var onHover: ((NormalizedMapCoordinate?) -> Void)?

    public init(
        mapFrame: MapFrame?,
        camera: Binding<MapCameraState>,
        onSelect: ((NormalizedMapCoordinate) -> Void)? = nil,
        onHover: ((NormalizedMapCoordinate?) -> Void)? = nil
    ) {
        self.mapFrame = mapFrame
        self._camera = camera
        self.onSelect = onSelect
        self.onHover = onHover
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(camera: $camera, onSelect: onSelect, onHover: onHover)
    }

    public func makeNSView(context: Context) -> WorldMapMetalView {
        let view = WorldMapMetalView()
        wire(view, to: context.coordinator)
        view.update(mapFrame: mapFrame, camera: camera)
        return view
    }

    public func updateNSView(_ nsView: WorldMapMetalView, context: Context) {
        context.coordinator.camera = $camera
        context.coordinator.onSelect = onSelect
        context.coordinator.onHover = onHover
        wire(nsView, to: context.coordinator)
        nsView.update(mapFrame: mapFrame, camera: camera)
    }

    public static func dismantleNSView(_ nsView: WorldMapMetalView, coordinator: Coordinator) {
        nsView.onCameraChange = nil
        nsView.onSelect = nil
        nsView.onHover = nil
        nsView.delegate = nil
    }

    private func wire(_ view: WorldMapMetalView, to coordinator: Coordinator) {
        view.onCameraChange = { [weak coordinator] camera in
            coordinator?.camera.wrappedValue = camera
        }
        view.onSelect = { [weak coordinator] coordinate in
            coordinator?.onSelect?(coordinate)
        }
        view.onHover = { [weak coordinator] coordinate in
            coordinator?.onHover?(coordinate)
        }
    }

    public final class Coordinator {
        fileprivate var camera: Binding<MapCameraState>
        fileprivate var onSelect: ((NormalizedMapCoordinate) -> Void)?
        fileprivate var onHover: ((NormalizedMapCoordinate?) -> Void)?

        fileprivate init(
            camera: Binding<MapCameraState>,
            onSelect: ((NormalizedMapCoordinate) -> Void)?,
            onHover: ((NormalizedMapCoordinate?) -> Void)?
        ) {
            self.camera = camera
            self.onSelect = onSelect
            self.onHover = onHover
        }
    }
}

/// The AppKit surface is public for applications that do not use SwiftUI.
public final class WorldMapMetalView: MTKView {
    public var onCameraChange: ((MapCameraState) -> Void)?
    public var onSelect: ((NormalizedMapCoordinate) -> Void)?
    public var onHover: ((NormalizedMapCoordinate?) -> Void)?

    private var mapRenderer: MetalMapRenderer?
    private var mapSize = CGSize(width: 2, height: 1)
    private var cameraState = MapCameraState.flatOverview
    private var dragOrigin: CGPoint?
    private var dragCamera: MapCameraState?
    private var hasDragged = false
    private var trackingAreaReference: NSTrackingArea?

    public convenience init() {
        self.init(frame: .zero, device: MTLCreateSystemDefaultDevice())
    }

    public override init(frame frameRect: NSRect, device: MTLDevice?) {
        super.init(frame: frameRect, device: device)
        configureRenderer()
    }

    public required init(coder: NSCoder) {
        super.init(coder: coder)
        if device == nil {
            device = MTLCreateSystemDefaultDevice()
        }
        configureRenderer()
    }

    public override var acceptsFirstResponder: Bool { true }

    public func update(mapFrame: MapFrame?, camera: MapCameraState) {
        if let mapFrame {
            mapSize = CGSize(width: mapFrame.width, height: mapFrame.height)
        }
        cameraState = camera.clamped()
        mapRenderer?.setFrame(mapFrame)
        mapRenderer?.setCamera(cameraState)
        needsDisplay = true
    }

    public func currentCamera() -> MapCameraState {
        mapRenderer?.effectiveCamera() ?? cameraState
    }

    public override func layout() {
        super.layout()
        updateDrawableSize()
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateDrawableSize()
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateDrawableSize()
    }

    public override func updateTrackingAreas() {
        if let trackingAreaReference {
            removeTrackingArea(trackingAreaReference)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.activeInKeyWindow, .inVisibleRect, .mouseMoved, .mouseEnteredAndExited],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaReference = area
        super.updateTrackingAreas()
    }

    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        dragOrigin = convert(event.locationInWindow, from: nil)
        dragCamera = currentCamera()
        hasDragged = false
    }

    public override func mouseDragged(with event: NSEvent) {
        guard let dragOrigin, let dragCamera else { return }
        let point = convert(event.locationInWindow, from: nil)
        let delta = CGPoint(x: point.x - dragOrigin.x, y: point.y - dragOrigin.y)
        if hypot(delta.x, delta.y) >= 3 {
            hasDragged = true
        }

        var camera = dragCamera
        switch camera.projection {
        case .flat:
            let fitted = MapProjectionMath.fittedMapSize(viewSize: bounds.size, mapSize: mapSize)
            camera.centerU -= delta.x / max(bounds.width * fitted.width * camera.zoom, 1)
            camera.centerV += delta.y / max(bounds.height * fitted.height * camera.zoom, 1)
            MapProjectionMath.clampFlatCamera(&camera, viewSize: bounds.size, mapSize: mapSize)
        case .globe:
            camera.globeYaw -= delta.x / max(bounds.width, 1) * Double.pi * 2
            camera.globePitch -= delta.y / max(bounds.height, 1) * Double.pi
            camera.clampInPlace()
        }
        applyUserCamera(camera)
    }

    public override func mouseUp(with event: NSEvent) {
        defer {
            dragOrigin = nil
            dragCamera = nil
            hasDragged = false
        }
        guard !hasDragged else { return }
        let point = convert(event.locationInWindow, from: nil)
        if let coordinate = normalizedCoordinate(at: point) {
            onSelect?(coordinate)
        }
    }

    public override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        onHover?(normalizedCoordinate(at: point))
    }

    public override func mouseExited(with event: NSEvent) {
        onHover?(nil)
    }

    public override func scrollWheel(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        zoom(by: exp(event.scrollingDeltaY * 0.018), around: point)
    }

    public override func magnify(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        zoom(by: max(0.1, 1 + event.magnification), around: point)
    }

    public override func rotate(with event: NSEvent) {
        var camera = currentCamera()
        guard camera.projection == .globe else { return }
        camera.globeYaw -= Double(event.rotation) * .pi / 180
        camera.clampInPlace()
        applyUserCamera(camera)
    }

    public func normalizedCoordinate(at point: CGPoint) -> NormalizedMapCoordinate? {
        MapProjectionMath.coordinate(
            at: point,
            viewSize: bounds.size,
            mapSize: mapSize,
            camera: currentCamera()
        )
    }

    private func configureRenderer() {
        colorPixelFormat = .bgra8Unorm_srgb
        clearColor = MTLClearColor(red: 0.004, green: 0.007, blue: 0.016, alpha: 1)
        framebufferOnly = true
        autoResizeDrawable = false
        preferredFramesPerSecond = 60
        enableSetNeedsDisplay = false
        isPaused = false

        guard let device else {
            installFailureLabel(RendererInitializationError.metalUnavailable.localizedDescription)
            return
        }

        do {
            let renderer = try MetalMapRenderer(device: device, colorPixelFormat: colorPixelFormat)
            mapRenderer = renderer
            delegate = renderer
        } catch {
            installFailureLabel(error.localizedDescription)
        }
        updateDrawableSize()
    }

    private func updateDrawableSize() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1
        drawableSize = CGSize(
            width: max(1, bounds.width * scale),
            height: max(1, bounds.height * scale)
        )
    }

    private func zoom(by factor: Double, around point: CGPoint) {
        var camera = currentCamera()
        let coordinateBefore = MapProjectionMath.coordinate(
            at: point,
            viewSize: bounds.size,
            mapSize: mapSize,
            camera: camera
        )
        camera.zoom *= factor
        camera.clampInPlace()

        if camera.projection == .flat, let coordinateBefore {
            let coordinateAfter = MapProjectionMath.coordinate(
                at: point,
                viewSize: bounds.size,
                mapSize: mapSize,
                camera: camera
            )
            if let coordinateAfter {
                camera.centerU += coordinateBefore.u - coordinateAfter.u
                camera.centerV += coordinateBefore.v - coordinateAfter.v
            }
            MapProjectionMath.clampFlatCamera(&camera, viewSize: bounds.size, mapSize: mapSize)
        }
        applyUserCamera(camera)
    }

    private func applyUserCamera(_ camera: MapCameraState) {
        cameraState = camera.clamped()
        mapRenderer?.setCamera(cameraState)
        onCameraChange?(cameraState)
        needsDisplay = true
    }

    private func installFailureLabel(_ message: String) {
        let label = NSTextField(labelWithString: message)
        label.textColor = .secondaryLabelColor
        label.alignment = .center
        label.maximumNumberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 24),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24)
        ])
    }
}
