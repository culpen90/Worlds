import CoreGraphics
import Foundation

/// A deterministic CPU implementation of `MetalShaderSource.map` used for
/// camera-aware export. Rendering uses linear-light sampling and compositing,
/// matching the renderer's sRGB Metal textures and render target.
enum ProjectedMapRasterizer {
    private enum Layer {
        case base
        case overlay
        case activity
        case pointer
    }

    private struct LinearRGBA {
        var red: Double
        var green: Double
        var blue: Double
        var alpha: Double

        static let clear = LinearRGBA(red: 0, green: 0, blue: 0, alpha: 0)

        func mixed(with other: LinearRGBA, amount: Double) -> LinearRGBA {
            LinearRGBA(
                red: mix(red, other.red, amount),
                green: mix(green, other.green, amount),
                blue: mix(blue, other.blue, amount),
                alpha: mix(alpha, other.alpha, amount)
            )
        }

        func composited(over destination: LinearRGBA) -> LinearRGBA {
            let outputAlpha = alpha + destination.alpha * (1 - alpha)
            guard outputAlpha >= 0.0001 else { return .clear }
            return LinearRGBA(
                red: (red * alpha + destination.red * destination.alpha * (1 - alpha)) / outputAlpha,
                green: (green * alpha + destination.green * destination.alpha * (1 - alpha)) / outputAlpha,
                blue: (blue * alpha + destination.blue * destination.alpha * (1 - alpha)) / outputAlpha,
                alpha: outputAlpha
            )
        }
    }

    private static let sRGBToLinear: [Double] = (0...255).map { byte in
        let value = Double(byte) / 255
        return value <= 0.04045
            ? value / 12.92
            : pow((value + 0.055) / 1.055, 2.4)
    }

    static func render(
        frame: MapFrame,
        camera: MapCameraState,
        width: Int,
        height: Int
    ) -> [UInt8] {
        let outputSize = CGSize(width: width, height: height)
        let mapSize = CGSize(width: frame.width, height: frame.height)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(width * height * 4)

        for row in 0..<height {
            let viewV = (Double(row) + 0.5) / Double(height)
            for column in 0..<width {
                let viewU = (Double(column) + 0.5) / Double(width)
                let viewUV = CGPoint(x: viewU, y: viewV)
                let background = spaceBackground(viewUV: viewUV, viewportSize: outputSize)

                let color: LinearRGBA
                switch camera.projection {
                case .flat:
                    if let coordinate = MapProjectionMath.flatCoordinate(
                        atViewUV: viewUV,
                        viewSize: outputSize,
                        mapSize: mapSize,
                        camera: camera
                    ) {
                        color = sampleMap(frame, at: coordinate)
                    } else {
                        color = background
                    }

                case .globe:
                    if let sample = MapProjectionMath.globeSample(
                        atViewUV: viewUV,
                        viewSize: outputSize,
                        camera: camera
                    ) {
                        color = shadeGlobe(
                            surface: sampleMap(frame, at: sample.coordinate),
                            background: background,
                            sample: sample,
                            camera: camera,
                            viewportSize: outputSize
                        )
                    } else {
                        color = background
                    }
                }

                appendPremultipliedBGRA(color, to: &bytes)
            }
        }
        return bytes
    }

    private static func sampleMap(
        _ frame: MapFrame,
        at coordinate: NormalizedMapCoordinate
    ) -> LinearRGBA {
        var color = sample(frame, layer: .base, u: coordinate.u, v: coordinate.v)
        color = sample(frame, layer: .overlay, u: coordinate.u, v: coordinate.v)
            .composited(over: color)
        color = sample(frame, layer: .activity, u: coordinate.u, v: coordinate.v)
            .composited(over: color)
        color = sample(frame, layer: .pointer, u: coordinate.u, v: coordinate.v)
            .composited(over: color)
        return color
    }

    private static func sample(
        _ frame: MapFrame,
        layer: Layer,
        u: Double,
        v: Double
    ) -> LinearRGBA {
        // Normalized Metal sampling places texel centers at (index + 0.5) / size.
        let textureX = u * Double(frame.width) - 0.5
        let textureY = v * Double(frame.height) - 0.5
        let floorX = floor(textureX)
        let floorY = floor(textureY)
        let xAmount = textureX - floorX
        let yAmount = textureY - floorY

        let rawX0 = Int(floorX)
        let rawY0 = Int(floorY)
        let x0 = min(max(rawX0, 0), frame.width - 1)
        let y0 = min(max(rawY0, 0), frame.height - 1)
        let x1 = min(max(rawX0 + 1, 0), frame.width - 1)
        let y1 = min(max(rawY0 + 1, 0), frame.height - 1)

        let top = linearColor(frame[x0, y0], layer: layer)
            .mixed(with: linearColor(frame[x1, y0], layer: layer), amount: xAmount)
        let bottom = linearColor(frame[x0, y1], layer: layer)
            .mixed(with: linearColor(frame[x1, y1], layer: layer), amount: xAmount)
        return top.mixed(with: bottom, amount: yAmount)
    }

    private static func linearColor(_ pixel: MapPixel, layer: Layer) -> LinearRGBA {
        let color: RGBA
        switch layer {
        case .base: color = pixel.base
        case .overlay: color = pixel.overlay
        case .activity: color = pixel.activity
        case .pointer: color = pixel.pointer
        }
        return LinearRGBA(
            red: sRGBToLinear[Int(color.red)],
            green: sRGBToLinear[Int(color.green)],
            blue: sRGBToLinear[Int(color.blue)],
            alpha: Double(color.alpha) / 255
        )
    }

    private static func shadeGlobe(
        surface: LinearRGBA,
        background: LinearRGBA,
        sample: MapProjectionMath.GlobeSample,
        camera: MapCameraState,
        viewportSize: CGSize
    ) -> LinearRGBA {
        let normal = sample.cameraNormal
        let lightDirection = normalized(SIMD3<Double>(-0.38, 0.55, 0.74))
        let normalLightDot = dot(normal, lightDirection)
        let diffuse = max(normalLightDot, 0)
        let halfLambert = 0.28 + 0.72 * diffuse
        let rim = pow(1 - max(normal.z, 0), 2.4)
        let reflected = -lightDirection + normal * (2 * normalLightDot)
        let specular = pow(max(reflected.z, 0), 42)

        var litRed = surface.red * halfLambert + specular * 0.11
        var litGreen = surface.green * halfLambert + specular * 0.11
        var litBlue = surface.blue * halfLambert + specular * 0.11
        let rimAmount = rim * 0.34
        litRed = mix(litRed, 0.20, rimAmount)
        litGreen = mix(litGreen, 0.48, rimAmount)
        litBlue = mix(litBlue, 0.95, rimAmount)

        let sphereRadius = max(0.72 * camera.zoom, 0.001)
        let xStep = 2 * (viewportSize.width / viewportSize.height)
            / (viewportSize.width * sphereRadius)
        let yStep = 2 / (viewportSize.height * sphereRadius)
        let radiusFwidth = abs(2 * sample.spherePoint.x * xStep)
            + abs(2 * sample.spherePoint.y * yStep)
        let edgeWidth = max(radiusFwidth * 1.5, 0.001)
        let globeAlpha = 1 - smoothstep(
            1 - edgeWidth,
            1 + edgeWidth,
            sample.radiusSquared
        )
        let atmosphereOuter = 1 - smoothstep(0.93, 1.025, sample.radiusSquared)
        let atmosphereInner = 1 - smoothstep(0.82, 0.98, sample.radiusSquared)
        let atmosphere = max(atmosphereOuter - atmosphereInner, 0)

        return LinearRGBA(
            red: mix(background.red, litRed, globeAlpha) + 0.12 * atmosphere * 0.28,
            green: mix(background.green, litGreen, globeAlpha) + 0.34 * atmosphere * 0.28,
            blue: mix(background.blue, litBlue, globeAlpha) + 0.85 * atmosphere * 0.28,
            alpha: 1
        )
    }

    /// Matches the shader at time zero so repeated exports are byte-stable.
    private static func spaceBackground(viewUV: CGPoint, viewportSize: CGSize) -> LinearRGBA {
        let centeredX = viewUV.x - 0.5
        let centeredY = viewUV.y - 0.5
        let distance = hypot(centeredX, centeredY)
        let vignette = 1 - smoothstep(0.15, 0.8, distance)

        var red = mix(0.004, 0.018, vignette)
        var green = mix(0.007, 0.028, vignette)
        var blue = mix(0.016, 0.055, vignette)

        let starCell = SIMD2<Double>(
            floor(viewUV.x * viewportSize.width / 2),
            floor(viewUV.y * viewportSize.height / 2)
        )
        if starNoise(starCell) >= 0.9975 {
            let offsetNoise = starNoise(starCell + SIMD2(repeating: 17))
            let twinkle = 0.65 + 0.35 * sin(offsetNoise * 2 * Double.pi)
            red += twinkle * 0.55
            green += twinkle * 0.68
            blue += twinkle
        }
        return LinearRGBA(red: red, green: green, blue: blue, alpha: 1)
    }

    private static func starNoise(_ input: SIMD2<Double>) -> Double {
        var value = SIMD2(
            fract(input.x * 123.34),
            fract(input.y * 456.21)
        )
        let amount = value.x * (value.x + 45.32) + value.y * (value.y + 45.32)
        value += SIMD2(repeating: amount)
        return fract(value.x * value.y)
    }

    private static func appendPremultipliedBGRA(_ color: LinearRGBA, to bytes: inout [UInt8]) {
        let alpha = min(max(color.alpha, 0), 1)

        func byte(_ linear: Double) -> UInt8 {
            let value = linearToSRGB(min(max(linear, 0), 1)) * alpha
            return UInt8(clamping: Int((value * 255).rounded()))
        }

        bytes.append(byte(color.blue))
        bytes.append(byte(color.green))
        bytes.append(byte(color.red))
        bytes.append(UInt8(clamping: Int((alpha * 255).rounded())))
    }

    private static func linearToSRGB(_ value: Double) -> Double {
        value <= 0.0031308
            ? value * 12.92
            : 1.055 * pow(value, 1 / 2.4) - 0.055
    }

    private static func normalized(_ value: SIMD3<Double>) -> SIMD3<Double> {
        let length = sqrt(dot(value, value))
        return length > 0 ? value / length : value
    }

    private static func dot(_ lhs: SIMD3<Double>, _ rhs: SIMD3<Double>) -> Double {
        lhs.x * rhs.x + lhs.y * rhs.y + lhs.z * rhs.z
    }

    private static func smoothstep(_ edge0: Double, _ edge1: Double, _ value: Double) -> Double {
        let amount = min(max((value - edge0) / (edge1 - edge0), 0), 1)
        return amount * amount * (3 - 2 * amount)
    }

    private static func mix(_ start: Double, _ end: Double, _ amount: Double) -> Double {
        start + (end - start) * amount
    }

    private static func fract(_ value: Double) -> Double {
        value - floor(value)
    }
}
