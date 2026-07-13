import Foundation

public struct WorldConfiguration: Codable, Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var seed: UInt64
    public var seaLevel: Double
    public var meanTemperature: Double
    public var rainfallScale: Double
    public var initialPopulation: Int

    public init(
        width: Int = 400,
        height: Int = 200,
        seed: UInt64,
        seaLevel: Double = 0,
        meanTemperature: Double = 14,
        rainfallScale: Double = 1,
        initialPopulation: Int = 1_200
    ) {
        self.width = width
        self.height = height
        self.seed = seed
        self.seaLevel = seaLevel
        self.meanTemperature = meanTemperature
        self.rainfallScale = rainfallScale
        self.initialPopulation = initialPopulation
    }
}

public struct GridPoint: Codable, Hashable, Sendable {
    public var x: Int
    public var y: Int

    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }
}

public enum BiomeKind: String, Codable, CaseIterable, Sendable {
    case iceShelf
    case iceSheet
    case ocean
    case river
    case tundra
    case taiga
    case grassland
    case forest
    case rainforest
    case savanna
    case desert
    case mountain
}

public struct WorldCell: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public let point: GridPoint
    public var altitude: Double
    public var temperature: Double
    public var rainfall: Double
    public var waterFlow: Double
    public var fertility: Double
    public var accessibility: Double
    public var biome: BiomeKind

    public init(
        id: Int,
        point: GridPoint,
        altitude: Double,
        temperature: Double,
        rainfall: Double,
        waterFlow: Double = 0,
        fertility: Double,
        accessibility: Double,
        biome: BiomeKind
    ) {
        self.id = id
        self.point = point
        self.altitude = altitude
        self.temperature = temperature
        self.rainfall = rainfall
        self.waterFlow = waterFlow
        self.fertility = fertility
        self.accessibility = accessibility
        self.biome = biome
    }

    public var isLand: Bool {
        biome != .ocean && biome != .iceShelf
    }
}

public struct CultureTraits: Codable, Equatable, Sendable {
    public var authority: Double
    public var cohesion: Double
    public var isolation: Double
    public var aggression: Double
    public var curiosity: Double
    public var mobility: Double

    public init(
        authority: Double,
        cohesion: Double,
        isolation: Double,
        aggression: Double,
        curiosity: Double,
        mobility: Double
    ) {
        self.authority = authority
        self.cohesion = cohesion
        self.isolation = isolation
        self.aggression = aggression
        self.curiosity = curiosity
        self.mobility = mobility
        clamp()
    }

    public mutating func clamp() {
        authority = authority.clamped(to: 0 ... 1)
        cohesion = cohesion.clamped(to: 0 ... 1)
        isolation = isolation.clamped(to: 0 ... 1)
        aggression = aggression.clamped(to: 0 ... 1)
        curiosity = curiosity.clamped(to: 0 ... 1)
        mobility = mobility.clamped(to: 0 ... 1)
    }
}

public struct Culture: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var traits: CultureTraits
    public var discoveries: Set<String>

    public init(id: String, name: String, traits: CultureTraits, discoveries: Set<String> = []) {
        self.id = id
        self.name = name
        self.traits = traits
        self.discoveries = discoveries
    }
}

public struct PopulationGroup: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var cellID: Int
    public var population: Double
    public var cultureID: String
    public var factionID: String?
    public var foodReserve: Double
    public var settledDays: Int

    public init(
        id: String,
        cellID: Int,
        population: Double,
        cultureID: String,
        factionID: String? = nil,
        foodReserve: Double = 0.5,
        settledDays: Int = 0
    ) {
        self.id = id
        self.cellID = cellID
        self.population = population
        self.cultureID = cultureID
        self.factionID = factionID
        self.foodReserve = foodReserve
        self.settledDays = settledDays
    }
}

public struct Faction: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var cultureID: String
    public var polityID: String?
    public var influence: Double
    public var relationships: [String: Double]

    public init(
        id: String,
        name: String,
        cultureID: String,
        polityID: String? = nil,
        influence: Double = 1,
        relationships: [String: Double] = [:]
    ) {
        self.id = id
        self.name = name
        self.cultureID = cultureID
        self.polityID = polityID
        self.influence = influence
        self.relationships = relationships
    }
}

public struct Polity: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case tribe
        case confederation
    }

    public let id: String
    public var name: String
    public var kind: Kind
    public var dominantFactionID: String
    public var factionIDs: Set<String>
    public var territoryCellIDs: Set<Int>
    public var foundedDay: Int64

    public init(
        id: String,
        name: String,
        kind: Kind = .tribe,
        dominantFactionID: String,
        factionIDs: Set<String>,
        territoryCellIDs: Set<Int>,
        foundedDay: Int64
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.dominantFactionID = dominantFactionID
        self.factionIDs = factionIDs
        self.territoryCellIDs = territoryCellIDs
        self.foundedDay = foundedDay
    }
}

public enum WorldEventKind: String, Codable, CaseIterable, Sendable {
    case worldGenerated
    case populationFounded
    case populationGrowth
    case migration
    case culturalShift
    case discovery
    case tribeFormed
    case guidedAction
    case scriptedEvent
    case decisionRequested
    case decisionResolved
    case editorChange
}

public struct WorldEvent: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let day: Int64
    public let kind: WorldEventKind
    public let subjectID: String?
    public let cellID: Int?
    public let summary: String

    public init(
        id: String,
        day: Int64,
        kind: WorldEventKind,
        subjectID: String? = nil,
        cellID: Int? = nil,
        summary: String
    ) {
        self.id = id
        self.day = day
        self.kind = kind
        self.subjectID = subjectID
        self.cellID = cellID
        self.summary = summary
    }
}

public struct WorldMessage: Codable, Equatable, Identifiable, Sendable {
    public enum Severity: String, Codable, Sendable {
        case information
        case notable
        case warning
    }

    public let id: String
    public let day: Int64
    public let severity: Severity
    public let title: String
    public let body: String
    public let relatedEventID: String?

    public init(
        id: String,
        day: Int64,
        severity: Severity,
        title: String,
        body: String,
        relatedEventID: String? = nil
    ) {
        self.id = id
        self.day = day
        self.severity = severity
        self.title = title
        self.body = body
        self.relatedEventID = relatedEventID
    }
}

public enum MapViewMode: String, Codable, CaseIterable, Sendable {
    case elevation
    case biomes
    case coastlines
}

public enum MapOverlay: String, Codable, CaseIterable, Sendable {
    case none
    case population
    case populationChange
    case migration
    case culture
    case discoveries
    case polityTerritory
    case factionInfluence
    case temperature
    case rainfall
    case drainage
    case fertility
    case accessibility
}

public enum SimulationSpeed: String, Codable, CaseIterable, Sendable {
    case paused
    case oneDay
    case oneWeek
    case oneMonth
    case oneYear
    case tenYears
    case hundredYears
    case thousandYears
    case unlimited

    public static var activeLevels: [SimulationSpeed] { allCases.filter { $0 != .paused } }

    public var maximumDaysPerSecond: Int64 {
        switch self {
        case .paused: 0
        case .oneDay: 1
        case .oneWeek: 7
        case .oneMonth: 30
        case .oneYear: 365
        case .tenYears: 3_650
        case .hundredYears: 36_500
        case .thousandYears: 365_000
        case .unlimited: Int64(Int32.max) / 10
        }
    }

    /// A bounded work quantum; unlimited mode repeatedly consumes this quantum while frame budget remains.
    public var daysPerStep: Int {
        self == .unlimited ? 365_000 : Int(maximumDaysPerSecond)
    }
}

public enum EditorTool: String, Codable, CaseIterable, Sendable {
    case seaLevel
    case altitude
    case temperature
    case rainfall
    case fertility
    case accessibility
}

public struct WorldState: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var configuration: WorldConfiguration
    public var currentDay: Int64
    public var cells: [WorldCell]
    public var populationGroups: [PopulationGroup]
    public var cultures: [Culture]
    public var factions: [Faction]
    public var polities: [Polity]
    public var events: [WorldEvent]
    public var messages: [WorldMessage]
    public var scheduledContentEvents: [ScheduledContentEvent]
    public var pendingDecisions: [PendingDecisionRequest]
    public var languages: [WorldLanguage]
    public var regions: [WorldRegion]
    public var randomState: UInt64
    public var nextEntitySequence: UInt64

    public init(
        schemaVersion: Int = WorldState.currentSchemaVersion,
        configuration: WorldConfiguration,
        currentDay: Int64 = 0,
        cells: [WorldCell],
        populationGroups: [PopulationGroup] = [],
        cultures: [Culture] = [],
        factions: [Faction] = [],
        polities: [Polity] = [],
        events: [WorldEvent] = [],
        messages: [WorldMessage] = [],
        scheduledContentEvents: [ScheduledContentEvent] = [],
        pendingDecisions: [PendingDecisionRequest] = [],
        languages: [WorldLanguage] = [],
        regions: [WorldRegion] = [],
        randomState: UInt64,
        nextEntitySequence: UInt64 = 1
    ) {
        self.schemaVersion = schemaVersion
        self.configuration = configuration
        self.currentDay = currentDay
        self.cells = cells
        self.populationGroups = populationGroups
        self.cultures = cultures
        self.factions = factions
        self.polities = polities
        self.events = events
        self.messages = messages
        self.scheduledContentEvents = scheduledContentEvents
        self.pendingDecisions = pendingDecisions
        self.languages = languages
        self.regions = regions
        self.randomState = randomState
        self.nextEntitySequence = nextEntitySequence
    }

    public func cellID(at point: GridPoint) -> Int? {
        guard point.y >= 0, point.y < configuration.height else { return nil }
        let wrappedX = ((point.x % configuration.width) + configuration.width) % configuration.width
        return point.y * configuration.width + wrappedX
    }

    public func cell(at point: GridPoint) -> WorldCell? {
        guard let id = cellID(at: point), cells.indices.contains(id) else { return nil }
        return cells[id]
    }

    public var totalPopulation: Double {
        populationGroups.reduce(0) { $0 + $1.population }
    }

    mutating func makeID(_ prefix: String) -> String {
        defer { nextEntitySequence &+= 1 }
        return "\(prefix)-\(nextEntitySequence)"
    }

    public var isPausedForDecision: Bool {
        pendingDecisions.contains(where: \.pausesSimulation)
    }
}

extension WorldState {
    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case configuration
        case currentDay
        case cells
        case populationGroups
        case cultures
        case factions
        case polities
        case events
        case messages
        case scheduledContentEvents
        case pendingDecisions
        case languages
        case regions
        case randomState
        case nextEntitySequence
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            schemaVersion: try values.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1,
            configuration: try values.decode(WorldConfiguration.self, forKey: .configuration),
            currentDay: try values.decodeIfPresent(Int64.self, forKey: .currentDay) ?? 0,
            cells: try values.decode([WorldCell].self, forKey: .cells),
            populationGroups: try values.decodeIfPresent([PopulationGroup].self, forKey: .populationGroups) ?? [],
            cultures: try values.decodeIfPresent([Culture].self, forKey: .cultures) ?? [],
            factions: try values.decodeIfPresent([Faction].self, forKey: .factions) ?? [],
            polities: try values.decodeIfPresent([Polity].self, forKey: .polities) ?? [],
            events: try values.decodeIfPresent([WorldEvent].self, forKey: .events) ?? [],
            messages: try values.decodeIfPresent([WorldMessage].self, forKey: .messages) ?? [],
            scheduledContentEvents: try values.decodeIfPresent(
                [ScheduledContentEvent].self,
                forKey: .scheduledContentEvents
            ) ?? [],
            pendingDecisions: try values.decodeIfPresent(
                [PendingDecisionRequest].self,
                forKey: .pendingDecisions
            ) ?? [],
            languages: try values.decodeIfPresent([WorldLanguage].self, forKey: .languages) ?? [],
            regions: try values.decodeIfPresent([WorldRegion].self, forKey: .regions) ?? [],
            randomState: try values.decode(UInt64.self, forKey: .randomState),
            nextEntitySequence: try values.decodeIfPresent(UInt64.self, forKey: .nextEntitySequence) ?? 1
        )
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(schemaVersion, forKey: .schemaVersion)
        try values.encode(configuration, forKey: .configuration)
        try values.encode(currentDay, forKey: .currentDay)
        try values.encode(cells, forKey: .cells)
        try values.encode(populationGroups, forKey: .populationGroups)
        try values.encode(cultures, forKey: .cultures)
        try values.encode(factions, forKey: .factions)
        try values.encode(polities, forKey: .polities)
        try values.encode(events, forKey: .events)
        try values.encode(messages, forKey: .messages)
        try values.encode(scheduledContentEvents, forKey: .scheduledContentEvents)
        try values.encode(pendingDecisions, forKey: .pendingDecisions)
        try values.encode(languages, forKey: .languages)
        try values.encode(regions, forKey: .regions)
        try values.encode(randomState, forKey: .randomState)
        try values.encode(nextEntitySequence, forKey: .nextEntitySequence)
    }
}

extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
