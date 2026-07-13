import Foundation

public enum WorldGenerationError: Error, Equatable, Sendable {
    case invalidDimensions
    case invalidRainfallScale
    case noHabitableLand
}

public enum WorldGenerator {
    public static func generate(configuration: WorldConfiguration) throws -> WorldState {
        try generate(configuration: configuration, sourceHeightmap: nil)
    }

    public static func generate(configuration: WorldConfiguration, heightmap: Heightmap) throws -> WorldState {
        try generate(configuration: configuration, sourceHeightmap: heightmap)
    }

    private static func generate(
        configuration: WorldConfiguration,
        sourceHeightmap: Heightmap?
    ) throws -> WorldState {
        guard configuration.width >= 16, configuration.height >= 8 else {
            throw WorldGenerationError.invalidDimensions
        }
        guard configuration.rainfallScale > 0 else {
            throw WorldGenerationError.invalidRainfallScale
        }

        let count = configuration.width * configuration.height
        let terrainNoise = SeededNoise(seed: configuration.seed ^ 0x5445_5252_4149_4E)
        let detailNoise = SeededNoise(seed: configuration.seed ^ 0x4445_5441_494C)
        let moistureNoise = SeededNoise(seed: configuration.seed ^ 0x5241_494E)
        var cells = [WorldCell]()
        cells.reserveCapacity(count)

        for y in 0 ..< configuration.height {
            let latitude = (Double(y) / Double(configuration.height - 1) - 0.5) * Double.pi
            let cosLatitude = cos(latitude)
            let equatorial = cos(latitude)

            for x in 0 ..< configuration.width {
                let longitude = Double(x) / Double(configuration.width) * Double.pi * 2
                let sphereX = cosLatitude * cos(longitude)
                let sphereY = sin(latitude)
                let sphereZ = cosLatitude * sin(longitude)

                let continents = terrainNoise.fractal(
                    x: sphereX * 1.35 + 19,
                    y: sphereY * 1.35 - 7,
                    z: sphereZ * 1.35 + 31,
                    octaves: 5
                )
                let detail = detailNoise.fractal(
                    x: sphereX * 5.2 - 13,
                    y: sphereY * 5.2 + 23,
                    z: sphereZ * 5.2 - 3,
                    octaves: 4
                )
                let plateRidge = 1 - min(1, abs(detail - 0.5) * 5)
                let altitude: Double
                if let sourceHeightmap {
                    let u = Double(x) / Double(max(1, configuration.width - 1))
                    let v = Double(y) / Double(max(1, configuration.height - 1))
                    altitude = configuration.seaLevel
                        + sourceHeightmap.resampledValue(u: u, v: v) * 30_000 - 15_000
                } else {
                    altitude = configuration.seaLevel
                        + (continents - 0.485) * 24_000
                        + (detail - 0.5) * 3_800
                        + max(0, continents - 0.57) * plateRidge * 7_000
                }

                let temperature = configuration.meanTemperature
                    + 15
                    - abs(sphereY) * 43
                    - max(0, altitude) * 0.0062
                let moisture = moistureNoise.fractal(
                    x: sphereX * 3.4 + 61,
                    y: sphereY * 3.4 - 17,
                    z: sphereZ * 3.4 + 9,
                    octaves: 4
                )
                let rainfall = max(
                    0,
                    configuration.rainfallScale
                        * (150 + moisture * 2_400 + max(0, equatorial) * 700 - max(0, altitude) * 0.035)
                )
                let biome = classifyBiome(
                    altitude: altitude,
                    seaLevel: configuration.seaLevel,
                    temperature: temperature,
                    rainfall: rainfall,
                    waterFlow: 0
                )
                let qualities = landQualities(
                    altitude: altitude,
                    seaLevel: configuration.seaLevel,
                    temperature: temperature,
                    rainfall: rainfall,
                    biome: biome
                )
                let id = y * configuration.width + x
                cells.append(
                    WorldCell(
                        id: id,
                        point: GridPoint(x: x, y: y),
                        altitude: altitude,
                        temperature: temperature,
                        rainfall: rainfall,
                        fertility: qualities.fertility,
                        accessibility: qualities.accessibility,
                        biome: biome
                    )
                )
            }
        }

        routeDrainage(cells: &cells, configuration: configuration)

        var random = SeededRandom(seed: configuration.seed ^ 0x5349_4D55_4C41_5445)
        _ = random.next()
        var state = WorldState(
            configuration: configuration,
            cells: cells,
            randomState: random.state
        )
        let generatedEvent = WorldEvent(
            id: state.makeID("event"),
            day: 0,
            kind: .worldGenerated,
            summary: "Generated a \(configuration.width) by \(configuration.height) world."
        )
        state.events.append(generatedEvent)

        if configuration.initialPopulation > 0 {
            try placeInitialPopulation(in: &state, population: configuration.initialPopulation)
        }
        LanguageRegionEngine.bootstrap(in: &state)
        return state
    }

    public static func placeInitialPopulation(
        in state: inout WorldState,
        population: Int,
        preferredPoint: GridPoint? = nil
    ) throws {
        let preferredID = preferredPoint.flatMap { state.cellID(at: $0) }
        let selectedID: Int?
        if let preferredID, state.cells[preferredID].isLand {
            selectedID = preferredID
        } else {
            selectedID = state.cells.lazy
                .filter(\.isLand)
                .max { lhs, rhs in
                    habitability(lhs) == habitability(rhs)
                        ? lhs.id > rhs.id
                        : habitability(lhs) < habitability(rhs)
                }?.id
        }
        guard let cellID = selectedID else { throw WorldGenerationError.noHabitableLand }

        var random = SeededRandom(seed: state.randomState)
        let cultureID = state.makeID("culture")
        let groupID = state.makeID("group")
        let cell = state.cells[cellID]
        let roots = ["Aru", "Bela", "Cora", "Danu", "Eren", "Keta", "Mora", "Sula"]
        let cultureName = roots[random.nextInt(upperBound: roots.count)] + "an"
        let traits = CultureTraits(
            authority: random.nextDouble(in: 0.25 ... 0.65),
            cohesion: random.nextDouble(in: 0.45 ... 0.85),
            isolation: random.nextDouble(in: 0.15 ... 0.55),
            aggression: random.nextDouble(in: 0.1 ... 0.45),
            curiosity: random.nextDouble(in: 0.4 ... 0.8),
            mobility: random.nextDouble(in: 0.3 ... 0.7)
        )
        state.cultures.append(Culture(id: cultureID, name: cultureName, traits: traits))
        state.populationGroups.append(
            PopulationGroup(
                id: groupID,
                cellID: cellID,
                population: Double(max(1, population)),
                cultureID: cultureID,
                foodReserve: min(1, 0.35 + cell.fertility * 0.6)
            )
        )
        state.randomState = random.state

        let event = WorldEvent(
            id: state.makeID("event"),
            day: state.currentDay,
            kind: .populationFounded,
            subjectID: groupID,
            cellID: cellID,
            summary: "The \(cultureName) people settled at \(cell.point.x), \(cell.point.y)."
        )
        state.events.append(event)
        state.messages.append(
            WorldMessage(
                id: state.makeID("message"),
                day: state.currentDay,
                severity: .notable,
                title: "A people emerge",
                body: event.summary,
                relatedEventID: event.id
            )
        )
        ScriptedContentRuntime.scheduleSpawnContent(forGroupID: groupID, in: &state)
        LanguageRegionEngine.bootstrap(in: &state)
    }

    static func routeDrainage(cells: inout [WorldCell], configuration: WorldConfiguration) {
        var flow = cells.map { max(0.01, $0.rainfall / 1_000) }
        var downstream = Array<Int?>(repeating: nil, count: cells.count)

        for cell in cells where cell.altitude > configuration.seaLevel {
            let neighbors = neighborIDs(of: cell.id, configuration: configuration)
            downstream[cell.id] = neighbors.min { lhs, rhs in
                cells[lhs].altitude == cells[rhs].altitude
                    ? lhs < rhs
                    : cells[lhs].altitude < cells[rhs].altitude
            }.flatMap { cells[$0].altitude < cell.altitude ? $0 : nil }
        }

        for id in cells.indices.sorted(by: { cells[$0].altitude > cells[$1].altitude }) {
            if let target = downstream[id] {
                flow[target] += flow[id]
            }
        }

        for id in cells.indices {
            cells[id].waterFlow = flow[id]
            cells[id].biome = classifyBiome(
                altitude: cells[id].altitude,
                seaLevel: configuration.seaLevel,
                temperature: cells[id].temperature,
                rainfall: cells[id].rainfall,
                waterFlow: flow[id]
            )
            let qualities = landQualities(
                altitude: cells[id].altitude,
                seaLevel: configuration.seaLevel,
                temperature: cells[id].temperature,
                rainfall: cells[id].rainfall,
                biome: cells[id].biome
            )
            cells[id].fertility = min(1, qualities.fertility + min(0.2, log1p(flow[id]) / 30))
            cells[id].accessibility = qualities.accessibility
        }
    }

    private static func neighborIDs(of id: Int, configuration: WorldConfiguration) -> [Int] {
        let x = id % configuration.width
        let y = id / configuration.width
        var result = [Int]()
        for dy in -1 ... 1 where y + dy >= 0 && y + dy < configuration.height {
            for dx in -1 ... 1 where dx != 0 || dy != 0 {
                let nx = (x + dx + configuration.width) % configuration.width
                result.append((y + dy) * configuration.width + nx)
            }
        }
        return result
    }

    private static func habitability(_ cell: WorldCell) -> Double {
        let climate = (1 - abs(cell.temperature - 18) / 45).clamped(to: 0 ... 1)
        return cell.fertility * 0.55 + cell.accessibility * 0.15 + climate * 0.2
            + min(0.1, log1p(cell.waterFlow) / 40)
    }

    static func classifyBiome(
        altitude: Double,
        seaLevel: Double,
        temperature: Double,
        rainfall: Double,
        waterFlow: Double
    ) -> BiomeKind {
        if altitude <= seaLevel {
            return temperature < -9 ? .iceShelf : .ocean
        }
        if altitude - seaLevel > 5_000 { return .mountain }
        if waterFlow > 18 && temperature > -15 { return .river }
        if temperature < -12 { return .iceSheet }
        if temperature < -3 { return rainfall > 900 ? .taiga : .tundra }
        if rainfall < 350 { return .desert }
        if temperature > 23 {
            if rainfall > 2_000 { return .rainforest }
            if rainfall > 700 { return .savanna }
            return .desert
        }
        if rainfall > 1_700 { return .forest }
        return .grassland
    }

    static func landQualities(
        altitude: Double,
        seaLevel: Double,
        temperature: Double,
        rainfall: Double,
        biome: BiomeKind
    ) -> (fertility: Double, accessibility: Double) {
        guard altitude > seaLevel else { return (0, 0) }
        let temperatureFit = (1 - abs(temperature - 18) / 42).clamped(to: 0 ... 1)
        let rainfallFit = (1 - abs(rainfall - 1_100) / 2_000).clamped(to: 0 ... 1)
        let baseFertility: Double
        let baseAccessibility: Double
        switch biome {
        case .river: (baseFertility, baseAccessibility) = (0.92, 0.65)
        case .grassland: (baseFertility, baseAccessibility) = (0.72, 0.95)
        case .forest: (baseFertility, baseAccessibility) = (0.64, 0.6)
        case .rainforest: (baseFertility, baseAccessibility) = (0.58, 0.35)
        case .savanna: (baseFertility, baseAccessibility) = (0.52, 0.85)
        case .taiga: (baseFertility, baseAccessibility) = (0.32, 0.5)
        case .tundra: (baseFertility, baseAccessibility) = (0.16, 0.65)
        case .desert: (baseFertility, baseAccessibility) = (0.08, 0.8)
        case .mountain: (baseFertility, baseAccessibility) = (0.06, 0.2)
        case .iceSheet, .iceShelf, .ocean: (baseFertility, baseAccessibility) = (0, 0)
        }
        return (
            baseFertility * (0.45 + temperatureFit * 0.3 + rainfallFit * 0.25),
            baseAccessibility
        )
    }
}
