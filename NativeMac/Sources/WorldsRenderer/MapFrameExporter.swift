import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum MapFrameExporterError: Error, Sendable, LocalizedError {
    case invalidOutputSize(CGSize)
    case imageCreationFailed
    case destinationCreationFailed
    case encodingFailed

    public var errorDescription: String? {
        switch self {
        case let .invalidOutputSize(size):
            return "The projected map output size must contain positive, finite pixel dimensions (received \(size.width)x\(size.height))."
        case .imageCreationFailed:
            return "The map pixels could not be converted to an image."
        case .destinationCreationFailed:
            return "A PNG image destination could not be created."
        case .encodingFailed:
            return "The map image could not be encoded as PNG."
        }
    }
}

/// Native image export for raw map frames and camera-projected viewport images.
public enum MapFrameExporter {
    public static func cgImage(from frame: MapFrame) throws -> CGImage {
        try makeCGImage(
            bytes: frame.compositedBGRAPremultipliedBytes(),
            width: frame.width,
            height: frame.height
        )
    }

    /// Renders the current flat or globe camera view into a deterministic image.
    ///
    /// The output dimensions are rounded to the nearest whole pixel. Globe
    /// rotation is represented by the supplied `globeYaw`; callers exporting an
    /// auto-rotating live view should pass the view's effective camera state.
    public static func cgImage(
        from frame: MapFrame,
        camera: MapCameraState,
        outputSize: CGSize
    ) throws -> CGImage {
        let dimensions = try pixelDimensions(for: outputSize)
        let bytes = ProjectedMapRasterizer.render(
            frame: frame,
            camera: camera.clamped(),
            width: dimensions.width,
            height: dimensions.height
        )
        return try makeCGImage(
            bytes: bytes,
            width: dimensions.width,
            height: dimensions.height
        )
    }

    private static func makeCGImage(bytes: [UInt8], width: Int, height: Int) throws -> CGImage {
        let data = Data(bytes)

        guard
            let provider = CGDataProvider(data: data as CFData),
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
            let image = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGBitmapInfo.byteOrder32Little.union(
                    CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)
                ),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            )
        else {
            throw MapFrameExporterError.imageCreationFailed
        }

        return image
    }

    public static func pngData(from frame: MapFrame) throws -> Data {
        try pngData(from: cgImage(from: frame))
    }

    public static func pngData(
        from frame: MapFrame,
        camera: MapCameraState,
        outputSize: CGSize
    ) throws -> Data {
        try pngData(from: cgImage(from: frame, camera: camera, outputSize: outputSize))
    }

    private static func pngData(from image: CGImage) throws -> Data {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw MapFrameExporterError.destinationCreationFailed
        }

        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw MapFrameExporterError.encodingFailed
        }
        return output as Data
    }

    public static func writePNG(_ frame: MapFrame, to url: URL) throws {
        try pngData(from: frame).write(to: url, options: .atomic)
    }

    public static func writePNG(
        _ frame: MapFrame,
        camera: MapCameraState,
        outputSize: CGSize,
        to url: URL
    ) throws {
        try pngData(from: frame, camera: camera, outputSize: outputSize)
            .write(to: url, options: .atomic)
    }

    private static func pixelDimensions(for size: CGSize) throws -> (width: Int, height: Int) {
        guard size.width.isFinite,
              size.height.isFinite,
              size.width > 0,
              size.height > 0,
              size.width < CGFloat(Int.max),
              size.height < CGFloat(Int.max)
        else {
            throw MapFrameExporterError.invalidOutputSize(size)
        }

        let width = Int(size.width.rounded())
        let height = Int(size.height.rounded())
        let (pixelCount, pixelOverflow) = width.multipliedReportingOverflow(by: height)
        let (_, byteOverflow) = pixelCount.multipliedReportingOverflow(by: 4)
        guard width > 0, height > 0, !pixelOverflow, !byteOverflow else {
            throw MapFrameExporterError.invalidOutputSize(size)
        }
        return (width, height)
    }
}

public extension MapFrame {
    func cgImage() throws -> CGImage {
        try MapFrameExporter.cgImage(from: self)
    }

    func pngData() throws -> Data {
        try MapFrameExporter.pngData(from: self)
    }

    func cgImage(camera: MapCameraState, outputSize: CGSize) throws -> CGImage {
        try MapFrameExporter.cgImage(from: self, camera: camera, outputSize: outputSize)
    }

    func pngData(camera: MapCameraState, outputSize: CGSize) throws -> Data {
        try MapFrameExporter.pngData(from: self, camera: camera, outputSize: outputSize)
    }

    func writePNG(to url: URL) throws {
        try MapFrameExporter.writePNG(self, to: url)
    }

    func writePNG(camera: MapCameraState, outputSize: CGSize, to url: URL) throws {
        try MapFrameExporter.writePNG(self, camera: camera, outputSize: outputSize, to: url)
    }
}

extension RGBA {
    fileprivate func composited(over background: RGBA) -> RGBA {
        if alpha == 0 { return background }
        if alpha == 255 { return self }

        let sourceAlpha = Int(alpha)
        let destinationAlpha = Int(background.alpha)
        let inverseSourceAlpha = 255 - sourceAlpha
        let outputAlpha = sourceAlpha + ((destinationAlpha * inverseSourceAlpha + 127) / 255)
        guard outputAlpha > 0 else { return .clear }

        func channel(_ source: UInt8, _ destination: UInt8) -> UInt8 {
            let sourcePremultiplied = Int(source) * sourceAlpha
            let destinationPremultiplied = Int(destination) * destinationAlpha
            let outputPremultiplied = sourcePremultiplied
                + ((destinationPremultiplied * inverseSourceAlpha + 127) / 255)
            return UInt8(clamping: (outputPremultiplied + outputAlpha / 2) / outputAlpha)
        }

        return RGBA(
            red: channel(red, background.red),
            green: channel(green, background.green),
            blue: channel(blue, background.blue),
            alpha: UInt8(clamping: outputAlpha)
        )
    }
}

extension MapFrame {
    func texturePlanesBGRA() -> [[UInt8]] {
        var base: [UInt8] = []
        var overlay: [UInt8] = []
        var activity: [UInt8] = []
        var pointer: [UInt8] = []
        let byteCount = pixels.count * 4
        base.reserveCapacity(byteCount)
        overlay.reserveCapacity(byteCount)
        activity.reserveCapacity(byteCount)
        pointer.reserveCapacity(byteCount)

        @inline(__always)
        func append(_ color: RGBA, to bytes: inout [UInt8]) {
            bytes.append(color.blue)
            bytes.append(color.green)
            bytes.append(color.red)
            bytes.append(color.alpha)
        }

        for pixel in pixels {
            append(pixel.base, to: &base)
            append(pixel.overlay, to: &overlay)
            append(pixel.activity, to: &activity)
            append(pixel.pointer, to: &pointer)
        }
        return [base, overlay, activity, pointer]
    }

    fileprivate func compositedBGRAPremultipliedBytes() -> [UInt8] {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(pixels.count * 4)

        for pixel in pixels {
            let color = pixel.pointer.composited(
                over: pixel.activity.composited(
                    over: pixel.overlay.composited(over: pixel.base)
                )
            )
            let alpha = Int(color.alpha)
            bytes.append(UInt8(clamping: (Int(color.blue) * alpha + 127) / 255))
            bytes.append(UInt8(clamping: (Int(color.green) * alpha + 127) / 255))
            bytes.append(UInt8(clamping: (Int(color.red) * alpha + 127) / 255))
            bytes.append(color.alpha)
        }
        return bytes
    }
}
