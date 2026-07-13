import Foundation

/// An engine-neutral, eight-bit color used by map frames and adapters.
public struct RGBA: Sendable, Hashable, Codable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8
    public var alpha: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8 = 255) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public static let clear = RGBA(red: 0, green: 0, blue: 0, alpha: 0)
    public static let black = RGBA(red: 0, green: 0, blue: 0)
    public static let white = RGBA(red: 255, green: 255, blue: 255)
}

/// The four compositing layers for one equirectangular map pixel.
///
/// Pixels are stored row-major, from the north-west corner to the south-east
/// corner. Overlay, activity, and pointer are composited over base in that order.
public struct MapPixel: Sendable, Hashable, Codable {
    public var base: RGBA
    public var overlay: RGBA
    public var activity: RGBA
    public var pointer: RGBA

    public init(
        base: RGBA,
        overlay: RGBA = .clear,
        activity: RGBA = .clear,
        pointer: RGBA = .clear
    ) {
        self.base = base
        self.overlay = overlay
        self.activity = activity
        self.pointer = pointer
    }

    public static let empty = MapPixel(base: .clear)
}

public enum MapFrameError: Error, Sendable, Equatable, LocalizedError {
    case invalidDimensions(width: Int, height: Int)
    case invalidPixelCount(expected: Int, actual: Int)

    public var errorDescription: String? {
        switch self {
        case let .invalidDimensions(width, height):
            return "Map dimensions must be positive (received \(width)x\(height))."
        case let .invalidPixelCount(expected, actual):
            return "Map frame expected \(expected) pixels but received \(actual)."
        }
    }
}

/// A renderer-ready snapshot of a world map with no dependency on WorldsCore.
public struct MapFrame: Identifiable, Sendable {
    public let id: UUID
    public let width: Int
    public let height: Int
    public let pixels: [MapPixel]

    public init(
        id: UUID = UUID(),
        width: Int,
        height: Int,
        pixels: [MapPixel]
    ) throws {
        guard width > 0, height > 0 else {
            throw MapFrameError.invalidDimensions(width: width, height: height)
        }

        let (expectedCount, overflow) = width.multipliedReportingOverflow(by: height)
        guard !overflow, expectedCount == pixels.count else {
            throw MapFrameError.invalidPixelCount(
                expected: overflow ? Int.max : expectedCount,
                actual: pixels.count
            )
        }

        self.id = id
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    /// Convenience adapter for a core model that can provide a pixel per cell.
    public init(
        id: UUID = UUID(),
        width: Int,
        height: Int,
        pixelAt: (_ column: Int, _ row: Int) -> MapPixel
    ) throws {
        guard width > 0, height > 0 else {
            throw MapFrameError.invalidDimensions(width: width, height: height)
        }

        let (pixelCount, overflow) = width.multipliedReportingOverflow(by: height)
        guard !overflow else {
            throw MapFrameError.invalidPixelCount(expected: Int.max, actual: 0)
        }

        var pixels: [MapPixel] = []
        pixels.reserveCapacity(pixelCount)
        for row in 0..<height {
            for column in 0..<width {
                pixels.append(pixelAt(column, row))
            }
        }
        try self.init(id: id, width: width, height: height, pixels: pixels)
    }

    public subscript(column: Int, row: Int) -> MapPixel {
        pixels[(row * width) + column]
    }

    /// Adapts a row-major collection such as WorldsCore terrain cells.
    public static func adapting<Cells: RandomAccessCollection>(
        id: UUID = UUID(),
        width: Int,
        height: Int,
        cells: Cells,
        pixel: (Cells.Element) -> MapPixel
    ) throws -> MapFrame {
        let mapped = cells.map(pixel)
        return try MapFrame(id: id, width: width, height: height, pixels: mapped)
    }
}

/// A normalized equirectangular coordinate. `u` runs west-to-east and `v`
/// runs north-to-south, both in the closed range `0...1`.
public struct NormalizedMapCoordinate: Sendable, Hashable, Codable {
    public var u: Double
    public var v: Double

    public init(u: Double, v: Double) {
        self.u = min(max(u, 0), 1)
        self.v = min(max(v, 0), 1)
    }
}
