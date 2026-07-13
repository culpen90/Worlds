import CoreGraphics
import Foundation

/// CPU-side projection helpers shared by input handling and image export.
///
/// `viewUV` uses the same top-left origin as the Metal fragment shader: `(0, 0)`
/// is the top-left of the viewport and `(1, 1)` is the bottom-right.
enum MapProjectionMath {
    struct GlobeSample {
        var coordinate: NormalizedMapCoordinate
        var cameraNormal: SIMD3<Double>
        var spherePoint: SIMD2<Double>
        var radiusSquared: Double
    }

    static func fittedMapSize(viewSize: CGSize, mapSize: CGSize) -> CGSize {
        guard viewSize.width > 0, viewSize.height > 0, mapSize.width > 0, mapSize.height > 0 else {
            return CGSize(width: 1, height: 1)
        }
        let viewAspect = viewSize.width / viewSize.height
        let mapAspect = mapSize.width / mapSize.height
        if viewAspect > mapAspect {
            return CGSize(width: mapAspect / viewAspect, height: 1)
        }
        return CGSize(width: 1, height: viewAspect / mapAspect)
    }

    static func clampFlatCamera(_ camera: inout MapCameraState, viewSize: CGSize, mapSize: CGSize) {
        let fitted = fittedMapSize(viewSize: viewSize, mapSize: mapSize)
        let horizontalSpan = 1 / max(fitted.width * camera.zoom, 0.0001)
        let verticalSpan = 1 / max(fitted.height * camera.zoom, 0.0001)

        if horizontalSpan >= 1 {
            camera.centerU = 0.5
        } else {
            camera.centerU = min(max(camera.centerU, horizontalSpan / 2), 1 - horizontalSpan / 2)
        }
        if verticalSpan >= 1 {
            camera.centerV = 0.5
        } else {
            camera.centerV = min(max(camera.centerV, verticalSpan / 2), 1 - verticalSpan / 2)
        }
        camera.clampInPlace()
    }

    /// Converts an AppKit point (bottom-left origin) into a map coordinate.
    static func coordinate(
        at point: CGPoint,
        viewSize: CGSize,
        mapSize: CGSize,
        camera: MapCameraState
    ) -> NormalizedMapCoordinate? {
        guard viewSize.width > 0, viewSize.height > 0 else { return nil }
        return coordinate(
            atViewUV: CGPoint(
                x: point.x / viewSize.width,
                y: 1 - point.y / viewSize.height
            ),
            viewSize: viewSize,
            mapSize: mapSize,
            camera: camera
        )
    }

    /// Converts a normalized, top-left-origin viewport point into a map coordinate.
    static func coordinate(
        atViewUV viewUV: CGPoint,
        viewSize: CGSize,
        mapSize: CGSize,
        camera: MapCameraState
    ) -> NormalizedMapCoordinate? {
        switch camera.projection {
        case .flat:
            return flatCoordinate(
                atViewUV: viewUV,
                viewSize: viewSize,
                mapSize: mapSize,
                camera: camera
            )
        case .globe:
            guard let sample = globeSample(atViewUV: viewUV, viewSize: viewSize, camera: camera),
                  sample.radiusSquared <= 1
            else {
                return nil
            }
            return sample.coordinate
        }
    }

    static func flatCoordinate(
        atViewUV viewUV: CGPoint,
        viewSize: CGSize,
        mapSize: CGSize,
        camera: MapCameraState
    ) -> NormalizedMapCoordinate? {
        let fitted = fittedMapSize(viewSize: viewSize, mapSize: mapSize)
        let u = camera.centerU + (viewUV.x - 0.5) / (fitted.width * camera.zoom)
        let v = camera.centerV + (viewUV.y - 0.5) / (fitted.height * camera.zoom)
        guard (0...1).contains(u), (0...1).contains(v) else { return nil }
        return NormalizedMapCoordinate(u: u, v: v)
    }

    /// Returns the globe surface mapping used by the Metal shader.
    ///
    /// The shader evaluates a narrow band outside the unit sphere for edge
    /// antialiasing, so this function intentionally returns samples through
    /// `radiusSquared == 1.025`. Hit-testing applies the stricter unit-sphere
    /// bound in `coordinate(atViewUV:...)`.
    static func globeSample(
        atViewUV viewUV: CGPoint,
        viewSize: CGSize,
        camera: MapCameraState
    ) -> GlobeSample? {
        guard viewSize.width > 0, viewSize.height > 0 else { return nil }
        let aspect = viewSize.width / viewSize.height
        let sphereRadius = 0.72 * camera.zoom
        let x = ((viewUV.x - 0.5) * 2 * aspect) / max(sphereRadius, 0.001)
        let y = ((viewUV.y - 0.5) * 2) / max(sphereRadius, 0.001)
        let radiusSquared = (x * x) + (y * y)
        guard radiusSquared <= 1.025 else { return nil }

        let z = sqrt(max(0, 1 - radiusSquared))
        var cameraNormal = SIMD3<Double>(x, -y, z)
        let length = sqrt(
            cameraNormal.x * cameraNormal.x
                + cameraNormal.y * cameraNormal.y
                + cameraNormal.z * cameraNormal.z
        )
        if length > 0 {
            cameraNormal /= length
        }

        var worldNormal = rotateX(cameraNormal, by: camera.globePitch)
        worldNormal = rotateY(worldNormal, by: camera.globeYaw)

        var u = atan2(worldNormal.x, worldNormal.z) / (2 * Double.pi) + 0.5
        u -= floor(u)
        let v = acos(min(max(worldNormal.y, -1), 1)) / Double.pi
        return GlobeSample(
            coordinate: NormalizedMapCoordinate(u: u, v: v),
            cameraNormal: cameraNormal,
            spherePoint: SIMD2(x, y),
            radiusSquared: radiusSquared
        )
    }

    private static func rotateX(_ value: SIMD3<Double>, by angle: Double) -> SIMD3<Double> {
        let sine = sin(angle)
        let cosine = cos(angle)
        return SIMD3(
            value.x,
            value.y * cosine - value.z * sine,
            value.y * sine + value.z * cosine
        )
    }

    private static func rotateY(_ value: SIMD3<Double>, by angle: Double) -> SIMD3<Double> {
        let sine = sin(angle)
        let cosine = cos(angle)
        return SIMD3(
            value.x * cosine + value.z * sine,
            value.y,
            -value.x * sine + value.z * cosine
        )
    }
}
