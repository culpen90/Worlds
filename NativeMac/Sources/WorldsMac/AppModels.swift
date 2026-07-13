import Foundation
import SwiftUI

enum AppScreen: Equatable {
    case start
    case game
}

enum SheetDestination: Identifiable, Equatable {
    case newWorld
    case settings
    case credits
    case guidedActionTarget(GuidedActionSelectionPresentation)
    case decision(DecisionPresentation)

    var id: String {
        switch self {
        case .newWorld: "new-world"
        case .settings: "settings"
        case .credits: "credits"
        case .guidedActionTarget: "guided-action-target"
        case .decision: "decision"
        }
    }
}

enum GameMode: String, CaseIterable, Identifiable, Codable {
    case simulator = "Simulator"
    case editor = "Map Editor"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .simulator: "clock.arrow.circlepath"
        case .editor: "paintbrush.pointed"
        }
    }
}

enum GameSpeed: Int, CaseIterable, Identifiable, Codable {
    case day = 0
    case week
    case month
    case year
    case decade
    case century
    case millennium
    case unlimited

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .day: "1 Day / sec"
        case .week: "7 Days / sec"
        case .month: "30 Days / sec"
        case .year: "1 Year / sec"
        case .decade: "10 Years / sec"
        case .century: "100 Years / sec"
        case .millennium: "1,000 Years / sec"
        case .unlimited: "Unlimited"
        }
    }

    var compactTitle: String {
        switch self {
        case .day: "1d"
        case .week: "7d"
        case .month: "30d"
        case .year: "1y"
        case .decade: "10y"
        case .century: "100y"
        case .millennium: "1ky"
        case .unlimited: "Max"
        }
    }

    var daysPerSecond: Int {
        switch self {
        case .day: 1
        case .week: 7
        case .month: 30
        case .year: 365
        case .decade: 3_650
        case .century: 36_500
        case .millennium: 365_000
        case .unlimited: 2_000_000
        }
    }
}

enum MapPresentation: String, CaseIterable, Identifiable, Codable {
    case flat = "Flat Map"
    case globe = "Globe"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .flat: "map"
        case .globe: "globe.americas"
        }
    }
}

enum BaseMapView: String, CaseIterable, Identifiable, Codable {
    case biomes = "Biomes"
    case elevation = "Elevation"
    case coastlines = "Coastlines"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .biomes: "leaf"
        case .elevation: "mountain.2"
        case .coastlines: "water.waves"
        }
    }
}

enum MapOverlay: String, CaseIterable, Identifiable, Codable {
    case none = "None"
    case general = "General"
    case population = "Population Density"
    case populationChange = "Population Change"
    case farmland = "Farmland"
    case culture = "Cultures"
    case discoveries = "Discoveries"
    case territory = "Polity Territories"
    case factionInfluence = "Faction Influence"
    case prominence = "Polity Prominence"
    case contacts = "Polity Contacts"
    case coreRegions = "Core Regions"
    case temperature = "Temperature"
    case rainfall = "Rainfall"
    case drainage = "Drainage Basins"
    case arability = "Arability"
    case accessibility = "Accessibility"
    case hilliness = "Hilliness"
    case regions = "Regions"
    case languages = "Languages"
    case migration = "Migration"

    var id: Self { self }

    var group: OverlayGroup {
        switch self {
        case .none, .general: .general
        case .population, .populationChange, .farmland, .migration: .population
        case .culture, .discoveries, .languages: .population
        case .territory, .factionInfluence, .prominence, .contacts, .coreRegions: .polities
        case .temperature, .rainfall, .drainage, .arability, .accessibility, .hilliness, .regions: .world
        }
    }

    var symbol: String {
        switch self {
        case .none: "circle.slash"
        case .general: "sparkles"
        case .population: "person.3"
        case .populationChange: "chart.line.uptrend.xyaxis"
        case .farmland: "laurel.leading"
        case .culture: "person.2.wave.2"
        case .discoveries: "lightbulb"
        case .territory: "flag.2.crossed"
        case .factionInfluence: "chart.pie.fill"
        case .prominence: "chart.bar.fill"
        case .contacts: "point.3.connected.trianglepath.dotted"
        case .coreRegions: "scope"
        case .temperature: "thermometer.medium"
        case .rainfall: "cloud.rain"
        case .drainage: "arrow.triangle.branch"
        case .arability: "leaf.fill"
        case .accessibility: "figure.roll"
        case .hilliness: "mountain.2.fill"
        case .regions: "square.3.layers.3d"
        case .languages: "character.bubble"
        case .migration: "arrow.triangle.swap"
        }
    }
}

enum OverlayGroup: String, CaseIterable, Identifiable {
    case general = "General"
    case population = "Population"
    case polities = "Polities"
    case world = "World"

    var id: Self { self }
}

enum EditorTool: String, CaseIterable, Identifiable {
    case altitude = "Altitude"
    case seaLevel = "Sea Level"
    case temperature = "Temperature"
    case rainfall = "Rainfall"
    case altitudeBrush = "Altitude Brush"
    case temperatureBrush = "Temperature Brush"
    case rainfallBrush = "Rainfall Brush"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .altitude: "mountain.2"
        case .seaLevel: "water.waves"
        case .temperature: "thermometer.medium"
        case .rainfall: "cloud.rain"
        case .altitudeBrush: "paintbrush.pointed"
        case .temperatureBrush: "paintbrush"
        case .rainfallBrush: "paintpalette"
        }
    }
}

struct NewWorldConfiguration: Equatable {
    var seed: Int
    var heightmapURL: URL?
    var mode: GameMode = .simulator
    var initialPopulation: Int = 1_000
    var placePopulationManually = false
    var startingSpeed: GameSpeed = .year
}

struct PolitySummary: Identifiable, Equatable, Codable {
    let id: String
    var name: String
    var kind: String
    var population: Int
    var color: Color

    init(id: String, name: String, kind: String, population: Int, color: Color) {
        self.id = id
        self.name = name
        self.kind = kind
        self.population = population
        self.color = color
    }

    enum CodingKeys: String, CodingKey {
        case id, name, kind, population
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        kind = try container.decode(String.self, forKey: .kind)
        population = try container.decode(Int.self, forKey: .population)
        color = .accentColor
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(kind, forKey: .kind)
        try container.encode(population, forKey: .population)
    }
}

struct InspectorSnapshot: Equatable {
    var coordinate: String
    var biome: String
    var region: String
    var regionPopulation: String
    var language: String
    var vocabulary: String
    var elevation: String
    var temperature: String
    var rainfall: String
    var population: String
    var polity: PolitySummary?

    static let empty = InspectorSnapshot(
        coordinate: "Move across the map to inspect a location",
        biome: "—",
        region: "—",
        regionPopulation: "—",
        language: "—",
        vocabulary: "—",
        elevation: "—",
        temperature: "—",
        rainfall: "—",
        population: "—",
        polity: nil
    )
}

struct WorldEventItem: Identifiable, Equatable {
    let id: String
    var title: String
    var message: String
    var symbol: String
    var date: String
    var isImportant: Bool
}

struct ToastItem: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var message: String
    var symbol: String
}

struct GuidedActionItem: Identifiable, Equatable {
    var id: String
    var title: String
    var isAvailable: Bool
    var unavailableReason: String?
}

enum GuidedTargetKind: String, Equatable {
    case cell = "Region"
    case faction = "Faction"
}

struct GuidedTargetItem: Identifiable, Equatable {
    var id: String
    var title: String
    var subtitle: String
    var detail: String
    var symbol: String
}

struct GuidedActionSelectionPresentation: Identifiable, Equatable {
    var id: String { actionID }
    var actionID: String
    var actionTitle: String
    var targetKind: GuidedTargetKind
    var targets: [GuidedTargetItem]
}

struct DecisionEffectPresentation: Identifiable, Equatable {
    var id: String
    var summary: String
}

struct DecisionOptionPresentation: Identifiable, Equatable {
    var id: String
    var title: String
    var effects: [DecisionEffectPresentation]
    var isAvailable: Bool
    var unavailableReason: String?
}

struct DecisionPresentation: Identifiable, Equatable {
    var id: String
    var title: String
    var description: String
    var options: [DecisionOptionPresentation]
    var allowsCancellation: Bool
}

struct AppAlert: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var message: String
}

struct AppSettings: Codable, Equatable {
    enum AutosaveMode: String, CaseIterable, Identifiable, Codable {
        case off = "Off"
        case realTime = "Real Time"
        case gameTime = "Game Time"
        case either = "Either"

        var id: Self { self }
    }

    var autosaveMode: AutosaveMode = .either
    var autosaveMinutes = 10.0
    var autosaveYears = 1_000_000.0
    var showAnimatedOverlays = true
    var showTooltips = true
    var invertHorizontalPan = false
    var invertVerticalPan = false
    var panSensitivity = 1.0
    var reduceMapMotion = false
}
