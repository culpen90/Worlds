import Foundation
import WorldsCore

public enum WorldMapFrameBuilderError: Error, Sendable, Equatable, LocalizedError {
    case invalidDimensions(width: Int, height: Int)
    case cellCountMismatch(expected: Int, actual: Int)
    case invalidCellID(Int)
    case duplicateCellID(Int)

    public var errorDescription: String? {
        switch self {
        case let .invalidDimensions(width, height):
            return "The world has invalid dimensions: \(width)x\(height)."
        case let .cellCountMismatch(expected, actual):
            return "The world requires \(expected) cells but contains \(actual)."
        case let .invalidCellID(id):
            return "World cell ID \(id) is outside the configured grid."
        case let .duplicateCellID(id):
            return "World cell ID \(id) occurs more than once."
        }
    }
}

/// Converts an immutable `WorldsCore.WorldState` snapshot into renderer layers.
///
/// The builder intentionally contains no mutable renderer state. Calling it with
/// identical world state and options always produces identical pixel colors.
/// Population change uses the simulator's deterministic expected local growth
/// term, while migration combines current migration pressure with recent events.
public enum WorldMapFrameBuilder {
    public static func build(
        from state: WorldState,
        viewMode: WorldsCore.MapViewMode,
        overlay: WorldsCore.MapOverlay = .none,
        selectedCellID: Int? = nil,
        hoveredCellID: Int? = nil
    ) throws -> MapFrame {
        let context = try BuildContext(state: state)
        let selectedNeighbors = selectedCellID.map {
            Set(context.cardinalNeighborIDs(of: $0))
        } ?? []
        let hoveredNeighbors = hoveredCellID.map {
            Set(context.cardinalNeighborIDs(of: $0))
        } ?? []

        var pixels: [MapPixel] = []
        pixels.reserveCapacity(context.cells.count)
        for cell in context.cells {
            var base = baseColor(for: cell, mode: viewMode, context: context)
            if overlay != .none {
                base = subdued(base)
            }
            let layers = overlayColors(for: cell, overlay: overlay, context: context)
            let pointer = pointerColor(
                for: cell.id,
                selectedCellID: selectedCellID,
                hoveredCellID: hoveredCellID,
                selectedNeighbors: selectedNeighbors,
                hoveredNeighbors: hoveredNeighbors
            )
            pixels.append(
                MapPixel(
                    base: base,
                    overlay: layers.overlay,
                    activity: layers.activity,
                    pointer: pointer
                )
            )
        }

        return try MapFrame(
            width: context.width,
            height: context.height,
            pixels: pixels
        )
    }

    /// A stable, high-contrast color suitable for polity, culture, and faction IDs.
    public static func deterministicEntityColor(for identifier: String) -> RGBA {
        let hash = stableHash(identifier)
        let hue = Double(hash % 360) / 360
        let saturation = 0.58 + Double((hash >> 12) % 17) / 100
        let lightness = 0.48 + Double((hash >> 24) % 13) / 100
        return hsl(hue: hue, saturation: saturation, lightness: lightness)
    }
}

private extension WorldMapFrameBuilder {
    struct OverlayLayers {
        var overlay: RGBA = .clear
        var activity: RGBA = .clear
    }

    struct BuildContext {
        let state: WorldState
        let width: Int
        let height: Int
        let cells: [WorldCell]
        let populationByCell: [Double]
        let populationChangeByCell: [Double]
        let migrationOutByCell: [Double]
        let migrationInByCell: [Double]
        let recentMigrationByCell: [Double]
        let recentDiscoveryByCell: [Double]
        let dominantCultureByCell: [String?]
        let dominantFactionByCell: [String?]
        let polityByCell: [String?]
        let culturesByID: [String: Culture]
        let factionsByID: [String: Faction]
        let maxPopulation: Double
        let maxAbsolutePopulationChange: Double
        let maxMigration: Double
        let maxWaterFlow: Double
        let maxDiscoveryCount: Int

        init(state: WorldState) throws {
            let width = state.configuration.width
            let height = state.configuration.height
            guard width > 0, height > 0 else {
                throw WorldMapFrameBuilderError.invalidDimensions(width: width, height: height)
            }
            let (expectedCount, overflow) = width.multipliedReportingOverflow(by: height)
            guard !overflow, state.cells.count == expectedCount else {
                throw WorldMapFrameBuilderError.cellCountMismatch(
                    expected: overflow ? Int.max : expectedCount,
                    actual: state.cells.count
                )
            }

            var orderedCells = Array<WorldCell?>(repeating: nil, count: expectedCount)
            for cell in state.cells {
                guard orderedCells.indices.contains(cell.id) else {
                    throw WorldMapFrameBuilderError.invalidCellID(cell.id)
                }
                guard orderedCells[cell.id] == nil else {
                    throw WorldMapFrameBuilderError.duplicateCellID(cell.id)
                }
                orderedCells[cell.id] = cell
            }
            guard orderedCells.allSatisfy({ $0 != nil }) else {
                throw WorldMapFrameBuilderError.cellCountMismatch(
                    expected: expectedCount,
                    actual: orderedCells.compactMap { $0 }.count
                )
            }

            self.state = state
            self.width = width
            self.height = height
            self.cells = orderedCells.compactMap { $0 }
            self.culturesByID = Dictionary(
                state.cultures.map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            self.factionsByID = Dictionary(
                state.factions.map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )

            var population = Array(repeating: 0.0, count: expectedCount)
            var populationChange = Array(repeating: 0.0, count: expectedCount)
            var migrationOut = Array(repeating: 0.0, count: expectedCount)
            var migrationIn = Array(repeating: 0.0, count: expectedCount)
            var recentMigration = Array(repeating: 0.0, count: expectedCount)
            var recentDiscovery = Array(repeating: 0.0, count: expectedCount)
            var cultureWeights: [Int: [String: Double]] = [:]
            var factionWeights: [Int: [String: Double]] = [:]
            let groupsByID = Dictionary(
                state.populationGroups.map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )

            for group in state.populationGroups where population.indices.contains(group.cellID) {
                population[group.cellID] += group.population
                cultureWeights[group.cellID, default: [:]][group.cultureID, default: 0] += group.population

                if let factionID = group.factionID {
                    let influence = self.factionsByID[factionID]?.influence ?? 1
                    factionWeights[group.cellID, default: [:]][factionID, default: 0]
                        += group.population * max(0.05, influence)
                }

                let cell = self.cells[group.cellID]
                let capacity = state.carryingCapacity(at: group.cellID)
                let pressure = capacity > 0 ? group.population / capacity : 2
                let climateStress = clamp(abs(cell.temperature - 18) / 75, 0, 0.7)
                let environmentalRate = 0.00022 + cell.fertility * 0.00018 - climateStress * 0.00015
                populationChange[group.cellID] += group.population * environmentalRate * (1 - pressure)

                let mobility = self.culturesByID[group.cultureID]?.traits.mobility ?? 0.5
                let migrationFraction = (0.012 + max(0, pressure - 0.65) * 0.18) * (0.5 + mobility)
                migrationOut[group.cellID] += max(0, group.population * migrationFraction)
            }

            let rawMigrationMaximum = migrationOut.max() ?? 0
            for event in state.events where event.kind == .migration {
                let age = max(0, state.currentDay - event.day)
                guard age <= 720 else { continue }
                let recency = exp(-Double(age) / 240)
                if let destination = event.cellID, migrationIn.indices.contains(destination) {
                    migrationIn[destination] += max(1, rawMigrationMaximum) * recency
                    recentMigration[destination] = max(recentMigration[destination], recency)
                }
                if
                    let groupID = event.subjectID,
                    let source = groupsByID[groupID],
                    migrationOut.indices.contains(source.cellID)
                {
                    migrationOut[source.cellID] += max(1, rawMigrationMaximum) * recency
                }
            }

            for event in state.events where event.kind == .discovery {
                let age = max(0, state.currentDay - event.day)
                guard age <= 720, let cellID = event.cellID, recentDiscovery.indices.contains(cellID) else {
                    continue
                }
                recentDiscovery[cellID] = max(recentDiscovery[cellID], exp(-Double(age) / 300))
            }

            var dominantCulture = Array<String?>(repeating: nil, count: expectedCount)
            var dominantFaction = Array<String?>(repeating: nil, count: expectedCount)
            for cellID in 0..<expectedCount {
                dominantCulture[cellID] = Self.dominantIdentifier(in: cultureWeights[cellID] ?? [:])
                dominantFaction[cellID] = Self.dominantIdentifier(in: factionWeights[cellID] ?? [:])
            }

            var polityOwner = Array<String?>(repeating: nil, count: expectedCount)
            for polity in state.polities.sorted(by: { $0.id < $1.id }) {
                for cellID in polity.territoryCellIDs.sorted() where polityOwner.indices.contains(cellID) {
                    if polityOwner[cellID] == nil {
                        polityOwner[cellID] = polity.id
                    }
                    if dominantFaction[cellID] == nil {
                        dominantFaction[cellID] = polity.dominantFactionID
                    }
                }
            }

            self.populationByCell = population
            self.populationChangeByCell = populationChange
            self.migrationOutByCell = migrationOut
            self.migrationInByCell = migrationIn
            self.recentMigrationByCell = recentMigration
            self.recentDiscoveryByCell = recentDiscovery
            self.dominantCultureByCell = dominantCulture
            self.dominantFactionByCell = dominantFaction
            self.polityByCell = polityOwner
            self.maxPopulation = max(1, population.max() ?? 0)
            self.maxAbsolutePopulationChange = max(0.000_001, populationChange.map(abs).max() ?? 0)
            self.maxMigration = max(1, zip(migrationOut, migrationIn).map(+).max() ?? 0)
            self.maxWaterFlow = max(0.000_001, self.cells.map(\.waterFlow).max() ?? 0)
            self.maxDiscoveryCount = max(1, state.cultures.map(\.discoveries.count).max() ?? 0)
        }

        func cardinalNeighborIDs(of cellID: Int) -> [Int] {
            guard cells.indices.contains(cellID) else { return [] }
            let x = cellID % width
            let y = cellID / width
            var result = [
                y * width + ((x - 1 + width) % width),
                y * width + ((x + 1) % width)
            ]
            if y > 0 { result.append((y - 1) * width + x) }
            if y + 1 < height { result.append((y + 1) * width + x) }
            return result
        }

        func isBorder(cellID: Int, ownership: [String?]) -> Bool {
            guard ownership.indices.contains(cellID), let owner = ownership[cellID] else { return false }
            return cardinalNeighborIDs(of: cellID).contains { ownership[$0] != owner }
        }

        private static func dominantIdentifier(in weights: [String: Double]) -> String? {
            weights.max { lhs, rhs in
                lhs.value == rhs.value ? lhs.key > rhs.key : lhs.value < rhs.value
            }?.key
        }
    }

    static func baseColor(
        for cell: WorldCell,
        mode: WorldsCore.MapViewMode,
        context: BuildContext
    ) -> RGBA {
        switch mode {
        case .elevation:
            return elevationColor(for: cell, seaLevel: context.state.configuration.seaLevel)
        case .biomes:
            return biomeColor(cell.biome)
        case .coastlines:
            let isCoastal = context.cardinalNeighborIDs(of: cell.id).contains {
                context.cells[$0].isLand != cell.isLand
            }
            if cell.isLand {
                return isCoastal
                    ? RGBA(red: 222, green: 202, blue: 142)
                    : RGBA(red: 92, green: 108, blue: 85)
            }
            return isCoastal
                ? RGBA(red: 44, green: 143, blue: 177)
                : RGBA(red: 12, green: 39, blue: 68)
        }
    }

    static func overlayColors(
        for cell: WorldCell,
        overlay: WorldsCore.MapOverlay,
        context: BuildContext
    ) -> OverlayLayers {
        switch overlay {
        case .none:
            return OverlayLayers()

        case .population:
            let population = context.populationByCell[cell.id]
            guard population > 0 else { return OverlayLayers() }
            let amount = log1p(population) / log1p(context.maxPopulation)
            return OverlayLayers(
                overlay: gradient(
                    amount,
                    stops: [
                        (0, RGBA(red: 46, green: 205, blue: 171)),
                        (0.52, RGBA(red: 245, green: 198, blue: 70)),
                        (1, RGBA(red: 244, green: 76, blue: 104))
                    ],
                    alpha: UInt8(clamping: Int(75 + amount * 180))
                )
            )

        case .populationChange:
            let change = context.populationChangeByCell[cell.id]
            guard abs(change) > 0.000_000_1 else { return OverlayLayers() }
            let amount = min(1, abs(change) / context.maxAbsolutePopulationChange)
            let color = change >= 0
                ? mix(RGBA(red: 58, green: 111, blue: 77), RGBA(red: 98, green: 246, blue: 129), amount)
                : mix(RGBA(red: 117, green: 62, blue: 88), RGBA(red: 255, green: 78, blue: 90), amount)
            return OverlayLayers(
                overlay: color.withAlpha(UInt8(clamping: Int(85 + amount * 165)))
            )

        case .migration:
            let outbound = context.migrationOutByCell[cell.id]
            let inbound = context.migrationInByCell[cell.id]
            let total = outbound + inbound
            guard total > 0 else { return OverlayLayers() }
            let amount = min(1, total / context.maxMigration)
            let inboundShare = inbound / total
            let color = mix(
                RGBA(red: 255, green: 137, blue: 66),
                RGBA(red: 67, green: 221, blue: 239),
                inboundShare
            )
            let recent = context.recentMigrationByCell[cell.id]
            return OverlayLayers(
                overlay: color.withAlpha(UInt8(clamping: Int(65 + amount * 165))),
                activity: recent > 0
                    ? RGBA(red: 182, green: 255, blue: 255, alpha: UInt8(clamping: Int(90 + recent * 165)))
                    : .clear
            )

        case .culture:
            guard let cultureID = context.dominantCultureByCell[cell.id] else { return OverlayLayers() }
            var color = deterministicEntityColor(for: cultureID)
            if context.isBorder(cellID: cell.id, ownership: context.dominantCultureByCell) {
                color = mix(color, .white, 0.48)
            }
            return OverlayLayers(overlay: color.withAlpha(205))

        case .discoveries:
            guard
                let cultureID = context.dominantCultureByCell[cell.id],
                let culture = context.culturesByID[cultureID]
            else {
                return OverlayLayers()
            }
            let amount = Double(culture.discoveries.count) / Double(context.maxDiscoveryCount)
            let cultureColor = deterministicEntityColor(for: cultureID)
            let discoveryColor = mix(cultureColor, RGBA(red: 255, green: 216, blue: 87), amount * 0.72)
            let recent = context.recentDiscoveryByCell[cell.id]
            return OverlayLayers(
                overlay: discoveryColor.withAlpha(UInt8(clamping: Int(85 + amount * 145))),
                activity: recent > 0
                    ? RGBA(red: 255, green: 244, blue: 157, alpha: UInt8(clamping: Int(100 + recent * 155)))
                    : .clear
            )

        case .polityTerritory:
            guard let polityID = context.polityByCell[cell.id] else { return OverlayLayers() }
            var color = deterministicEntityColor(for: polityID)
            let border = context.isBorder(cellID: cell.id, ownership: context.polityByCell)
            if border { color = mix(color, .white, 0.55) }
            return OverlayLayers(overlay: color.withAlpha(border ? 240 : 172))

        case .factionInfluence:
            guard let factionID = context.dominantFactionByCell[cell.id] else { return OverlayLayers() }
            let influence = max(0, context.factionsByID[factionID]?.influence ?? 1)
            let intensity = 1 - exp(-influence)
            var color = deterministicEntityColor(for: factionID)
            let border = context.isBorder(cellID: cell.id, ownership: context.dominantFactionByCell)
            if border { color = mix(color, .white, 0.46) }
            return OverlayLayers(
                overlay: color.withAlpha(UInt8(clamping: Int((border ? 175 : 105) + intensity * 70)))
            )

        case .temperature:
            let amount = normalized(cell.temperature, lower: -40, upper: 45)
            return OverlayLayers(
                overlay: gradient(
                    amount,
                    stops: [
                        (0, RGBA(red: 42, green: 46, blue: 136)),
                        (0.25, RGBA(red: 63, green: 176, blue: 224)),
                        (0.52, RGBA(red: 93, green: 201, blue: 113)),
                        (0.75, RGBA(red: 249, green: 210, blue: 75)),
                        (1, RGBA(red: 223, green: 59, blue: 52))
                    ],
                    alpha: 224
                )
            )

        case .rainfall:
            let amount = normalized(cell.rainfall, lower: 0, upper: 3_500)
            return OverlayLayers(
                overlay: gradient(
                    amount,
                    stops: [
                        (0, RGBA(red: 184, green: 128, blue: 70)),
                        (0.35, RGBA(red: 189, green: 190, blue: 94)),
                        (0.65, RGBA(red: 53, green: 165, blue: 116)),
                        (1, RGBA(red: 45, green: 105, blue: 214))
                    ],
                    alpha: 220
                )
            )

        case .drainage:
            let amount = log1p(max(0, cell.waterFlow)) / log1p(context.maxWaterFlow)
            guard amount > 0.015 else { return OverlayLayers() }
            return OverlayLayers(
                overlay: mix(
                    RGBA(red: 52, green: 97, blue: 144),
                    RGBA(red: 91, green: 226, blue: 255),
                    amount
                ).withAlpha(UInt8(clamping: Int(45 + amount * 205)))
            )

        case .fertility:
            let amount = clamp(cell.fertility, 0, 1)
            return OverlayLayers(
                overlay: gradient(
                    amount,
                    stops: [
                        (0, RGBA(red: 101, green: 66, blue: 61)),
                        (0.5, RGBA(red: 208, green: 185, blue: 83)),
                        (1, RGBA(red: 65, green: 190, blue: 92))
                    ],
                    alpha: 218
                )
            )

        case .accessibility:
            let amount = clamp(cell.accessibility, 0, 1)
            return OverlayLayers(
                overlay: gradient(
                    amount,
                    stops: [
                        (0, RGBA(red: 87, green: 48, blue: 113)),
                        (0.5, RGBA(red: 70, green: 138, blue: 176)),
                        (1, RGBA(red: 134, green: 236, blue: 202))
                    ],
                    alpha: 218
                )
            )
        }
    }

    static func pointerColor(
        for cellID: Int,
        selectedCellID: Int?,
        hoveredCellID: Int?,
        selectedNeighbors: Set<Int>,
        hoveredNeighbors: Set<Int>
    ) -> RGBA {
        if cellID == selectedCellID {
            return RGBA(red: 255, green: 214, blue: 75, alpha: 238)
        }
        if selectedNeighbors.contains(cellID) {
            return RGBA(red: 255, green: 210, blue: 70, alpha: 92)
        }
        if cellID == hoveredCellID {
            return RGBA(red: 235, green: 251, blue: 255, alpha: 172)
        }
        if hoveredNeighbors.contains(cellID) {
            return RGBA(red: 218, green: 244, blue: 255, alpha: 48)
        }
        return .clear
    }

    static func elevationColor(for cell: WorldCell, seaLevel: Double) -> RGBA {
        let relativeAltitude = cell.altitude - seaLevel
        if relativeAltitude <= 0 {
            let depth = normalized(relativeAltitude, lower: -12_000, upper: 0)
            return gradient(
                depth,
                stops: [
                    (0, RGBA(red: 6, green: 18, blue: 54)),
                    (0.55, RGBA(red: 13, green: 64, blue: 111)),
                    (1, RGBA(red: 38, green: 132, blue: 168))
                ]
            )
        }

        let height = normalized(relativeAltitude, lower: 0, upper: 8_500)
        return gradient(
            height,
            stops: [
                (0, RGBA(red: 69, green: 128, blue: 73)),
                (0.24, RGBA(red: 137, green: 154, blue: 84)),
                (0.52, RGBA(red: 163, green: 130, blue: 88)),
                (0.78, RGBA(red: 115, green: 105, blue: 101)),
                (1, RGBA(red: 238, green: 241, blue: 239))
            ]
        )
    }

    static func biomeColor(_ biome: BiomeKind) -> RGBA {
        switch biome {
        case .iceShelf: return RGBA(red: 202, green: 230, blue: 238)
        case .iceSheet: return RGBA(red: 229, green: 239, blue: 239)
        case .ocean: return RGBA(red: 19, green: 81, blue: 130)
        case .river: return RGBA(red: 42, green: 151, blue: 199)
        case .tundra: return RGBA(red: 146, green: 158, blue: 128)
        case .taiga: return RGBA(red: 59, green: 105, blue: 82)
        case .grassland: return RGBA(red: 145, green: 174, blue: 79)
        case .forest: return RGBA(red: 46, green: 117, blue: 68)
        case .rainforest: return RGBA(red: 26, green: 124, blue: 79)
        case .savanna: return RGBA(red: 191, green: 166, blue: 76)
        case .desert: return RGBA(red: 216, green: 190, blue: 120)
        case .mountain: return RGBA(red: 121, green: 113, blue: 105)
        }
    }

    static func subdued(_ color: RGBA) -> RGBA {
        let luminance = 0.2126 * Double(color.red)
            + 0.7152 * Double(color.green)
            + 0.0722 * Double(color.blue)
        let gray = RGBA(
            red: UInt8(clamping: Int(luminance * 0.68)),
            green: UInt8(clamping: Int(luminance * 0.72)),
            blue: UInt8(clamping: Int(luminance * 0.78)),
            alpha: color.alpha
        )
        return mix(color, gray, 0.58)
    }

    static func stableHash(_ value: String) -> UInt64 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return hash
    }

    static func hsl(hue: Double, saturation: Double, lightness: Double) -> RGBA {
        let chroma = (1 - abs(2 * lightness - 1)) * saturation
        let sector = (hue * 6).truncatingRemainder(dividingBy: 6)
        let x = chroma * (1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1))
        let components: (Double, Double, Double)
        switch sector {
        case 0..<1: components = (chroma, x, 0)
        case 1..<2: components = (x, chroma, 0)
        case 2..<3: components = (0, chroma, x)
        case 3..<4: components = (0, x, chroma)
        case 4..<5: components = (x, 0, chroma)
        default: components = (chroma, 0, x)
        }
        let offset = lightness - chroma / 2
        return RGBA(
            red: UInt8(clamping: Int((components.0 + offset) * 255)),
            green: UInt8(clamping: Int((components.1 + offset) * 255)),
            blue: UInt8(clamping: Int((components.2 + offset) * 255))
        )
    }

    static func gradient(_ value: Double, stops: [(Double, RGBA)], alpha: UInt8 = 255) -> RGBA {
        guard let first = stops.first else { return .clear }
        let amount = clamp(value, 0, 1)
        if amount <= first.0 { return first.1.withAlpha(alpha) }
        for index in 1..<stops.count {
            let lower = stops[index - 1]
            let upper = stops[index]
            if amount <= upper.0 {
                let span = max(0.000_001, upper.0 - lower.0)
                return mix(lower.1, upper.1, (amount - lower.0) / span).withAlpha(alpha)
            }
        }
        return (stops.last?.1 ?? first.1).withAlpha(alpha)
    }

    static func mix(_ lhs: RGBA, _ rhs: RGBA, _ amount: Double) -> RGBA {
        let t = clamp(amount, 0, 1)
        func channel(_ left: UInt8, _ right: UInt8) -> UInt8 {
            UInt8(clamping: Int((Double(left) + (Double(right) - Double(left)) * t).rounded()))
        }
        return RGBA(
            red: channel(lhs.red, rhs.red),
            green: channel(lhs.green, rhs.green),
            blue: channel(lhs.blue, rhs.blue),
            alpha: channel(lhs.alpha, rhs.alpha)
        )
    }

    static func normalized(_ value: Double, lower: Double, upper: Double) -> Double {
        clamp((value - lower) / max(0.000_001, upper - lower), 0, 1)
    }

    static func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
        min(max(value, lower), upper)
    }
}

private extension RGBA {
    func withAlpha(_ alpha: UInt8) -> RGBA {
        RGBA(red: red, green: green, blue: blue, alpha: alpha)
    }
}
