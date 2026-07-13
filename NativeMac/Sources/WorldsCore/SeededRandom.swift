import Foundation

/// SplitMix64 provides a compact, reproducible generator whose full state can be saved.
public struct SeededRandom: RandomNumberGenerator, Codable, Equatable, Sendable {
    public private(set) var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        return Self.mix(state)
    }

    public mutating func nextUnitDouble() -> Double {
        Double(next() >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }

    public mutating func nextDouble(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + nextUnitDouble() * (range.upperBound - range.lowerBound)
    }

    public mutating func nextInt(upperBound: Int) -> Int {
        precondition(upperBound > 0)
        return Int(next() % UInt64(upperBound))
    }

    static func mix(_ input: UInt64) -> UInt64 {
        var value = input
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

/// Smooth seeded value noise used by terrain generation without relying on engine APIs.
public struct SeededNoise: Sendable {
    public let seed: UInt64

    public init(seed: UInt64) {
        self.seed = seed
    }

    public func sample(x: Double, y: Double, z: Double) -> Double {
        let x0 = Int64(floor(x))
        let y0 = Int64(floor(y))
        let z0 = Int64(floor(z))
        let tx = fade(x - Double(x0))
        let ty = fade(y - Double(y0))
        let tz = fade(z - Double(z0))

        let c000 = lattice(x0, y0, z0)
        let c100 = lattice(x0 + 1, y0, z0)
        let c010 = lattice(x0, y0 + 1, z0)
        let c110 = lattice(x0 + 1, y0 + 1, z0)
        let c001 = lattice(x0, y0, z0 + 1)
        let c101 = lattice(x0 + 1, y0, z0 + 1)
        let c011 = lattice(x0, y0 + 1, z0 + 1)
        let c111 = lattice(x0 + 1, y0 + 1, z0 + 1)

        let x00 = lerp(c000, c100, tx)
        let x10 = lerp(c010, c110, tx)
        let x01 = lerp(c001, c101, tx)
        let x11 = lerp(c011, c111, tx)
        return lerp(lerp(x00, x10, ty), lerp(x01, x11, ty), tz)
    }

    public func fractal(x: Double, y: Double, z: Double, octaves: Int = 5) -> Double {
        var frequency = 1.0
        var amplitude = 1.0
        var total = 0.0
        var weight = 0.0

        for _ in 0 ..< max(1, octaves) {
            total += sample(x: x * frequency, y: y * frequency, z: z * frequency) * amplitude
            weight += amplitude
            frequency *= 2.03
            amplitude *= 0.5
        }

        return total / weight
    }

    private func lattice(_ x: Int64, _ y: Int64, _ z: Int64) -> Double {
        var value = seed ^ UInt64(bitPattern: x) &* 0xD6E8_FEB8_6659_FD93
        value ^= UInt64(bitPattern: y) &* 0xA5A3_56E4_7F91_6C65
        value ^= UInt64(bitPattern: z) &* 0x9E37_79B9_7F4A_7C15
        let bits = SeededRandom.mix(value) >> 11
        return Double(bits) * (1.0 / 9_007_199_254_740_991.0)
    }

    private func fade(_ value: Double) -> Double {
        value * value * value * (value * (value * 6 - 15) + 10)
    }

    private func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }
}
