import Foundation

public enum HeightmapOrigin: String, Codable, Sendable {
    case topLeft
    case bottomLeft
}

public enum HeightmapError: Error, Equatable, Sendable {
    case invalidDimensions
    case invalidSampleCount(expected: Int, actual: Int)
    case nonFiniteSample(index: Int)
}

/// Engine- and image-framework-independent normalized height samples in row-major order.
public struct Heightmap: Codable, Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let origin: HeightmapOrigin
    public let samples: [Double]

    public init(
        width: Int,
        height: Int,
        samples: [Double],
        origin: HeightmapOrigin = .topLeft
    ) throws {
        guard width > 0, height > 0 else { throw HeightmapError.invalidDimensions }
        guard samples.count == width * height else {
            throw HeightmapError.invalidSampleCount(expected: width * height, actual: samples.count)
        }
        if let invalid = samples.firstIndex(where: { !$0.isFinite }) {
            throw HeightmapError.nonFiniteSample(index: invalid)
        }
        self.width = width
        self.height = height
        self.origin = origin
        self.samples = samples.map { $0.clamped(to: 0 ... 1) }
    }

    public func sample(x: Int, y: Int) -> Double {
        let clampedX = min(max(0, x), width - 1)
        let clampedY = min(max(0, y), height - 1)
        return samples[clampedY * width + clampedX]
    }

    public func resampledValue(u: Double, v: Double) -> Double {
        let normalizedU = u.clamped(to: 0 ... 1)
        let inputV = origin == .topLeft ? v : 1 - v
        let normalizedV = inputV.clamped(to: 0 ... 1)
        let sourceX = normalizedU * Double(max(0, width - 1))
        let sourceY = normalizedV * Double(max(0, height - 1))
        let x0 = Int(floor(sourceX))
        let y0 = Int(floor(sourceY))
        let x1 = min(width - 1, x0 + 1)
        let y1 = min(height - 1, y0 + 1)
        let tx = sourceX - Double(x0)
        let ty = sourceY - Double(y0)
        let top = sample(x: x0, y: y0) + (sample(x: x1, y: y0) - sample(x: x0, y: y0)) * tx
        let bottom = sample(x: x0, y: y1) + (sample(x: x1, y: y1) - sample(x: x0, y: y1)) * tx
        return top + (bottom - top) * ty
    }
}
