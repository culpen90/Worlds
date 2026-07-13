import CoreGraphics
import Foundation
import ImageIO
import WorldsCore

enum HeightmapImportError: LocalizedError {
    case unreadableImage
    case invalidDimensions
    case renderingFailed

    var errorDescription: String? {
        switch self {
        case .unreadableImage:
            "The selected heightmap could not be decoded."
        case .invalidDimensions:
            "Heightmaps must be at least 400 by 200 pixels."
        case .renderingFailed:
            "The selected heightmap could not be sampled."
        }
    }
}

enum HeightmapImporter {
    /// Decodes a player-selected image into the framework-neutral core model.
    /// Legacy Worlds heightmaps are normalized to a 400×200, top-left-origin grid.
    static func load(_ url: URL) throws -> Heightmap {
        guard
            let imageSource = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(imageSource, 0, nil)
        else {
            throw HeightmapImportError.unreadableImage
        }

        guard image.width >= 400, image.height >= 200 else {
            throw HeightmapImportError.invalidDimensions
        }

        let width = 400
        let height = 200
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw HeightmapImportError.renderingFailed
        }

        context.interpolationQuality = .high
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        var samples = [Double]()
        samples.reserveCapacity(width * height)
        for index in 0..<(width * height) {
            let byteIndex = index * 4
            let red = Double(pixels[byteIndex]) / 255
            let green = Double(pixels[byteIndex + 1]) / 255
            let blue = Double(pixels[byteIndex + 2]) / 255
            samples.append(red * 0.299 + green * 0.587 + blue * 0.114)
        }

        return try Heightmap(width: width, height: height, samples: samples, origin: .topLeft)
    }
}
