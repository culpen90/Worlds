import Foundation

public enum MapProjection: String, Sendable, Hashable, Codable, CaseIterable {
    case flat
    case globe
}

/// Camera values shared by the SwiftUI view, AppKit input layer, and Metal shader.
public struct MapCameraState: Sendable, Hashable, Codable {
    public var projection: MapProjection
    public var centerU: Double
    public var centerV: Double
    public var zoom: Double
    public var globeYaw: Double
    public var globePitch: Double
    public var globeRotationRate: Double

    public init(
        projection: MapProjection = .flat,
        centerU: Double = 0.5,
        centerV: Double = 0.5,
        zoom: Double = 1,
        globeYaw: Double = 0,
        globePitch: Double = 0,
        globeRotationRate: Double = 0.06
    ) {
        self.projection = projection
        self.centerU = centerU
        self.centerV = centerV
        self.zoom = zoom
        self.globeYaw = globeYaw
        self.globePitch = globePitch
        self.globeRotationRate = globeRotationRate
        clampInPlace()
    }

    public static let flatOverview = MapCameraState(projection: .flat)
    public static let rotatingGlobe = MapCameraState(projection: .globe)

    public mutating func clampInPlace() {
        centerU = min(max(centerU, 0), 1)
        centerV = min(max(centerV, 0), 1)
        zoom = min(max(zoom, projection == .flat ? 1 : 0.65), 4)
        globePitch = min(max(globePitch, -1.35), 1.35)
        globeYaw = globeYaw.truncatingRemainder(dividingBy: Double.pi * 2)
        globeRotationRate = min(max(globeRotationRate, -1), 1)
    }

    public func clamped() -> MapCameraState {
        var copy = self
        copy.clampInPlace()
        return copy
    }
}
