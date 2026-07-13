import Foundation

public struct ModManifest: Codable, Equatable, Sendable {
    public let version: String
    public let loaderVersion: String

    enum CodingKeys: String, CodingKey {
        case version
        case loaderVersion = "loader_version"
    }

    public init(version: String, loaderVersion: String) {
        self.version = version
        self.loaderVersion = loaderVersion
    }
}

public struct ModBiomeDefinition: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let color: String
    public let type: String
    public let traits: [String]?
    public let minAltitude: Double?
    public let maxAltitude: Double?
    public let minTemperature: Double?
    public let maxTemperature: Double?
    public let minRainfall: Double?
    public let maxRainfall: Double?
    public let minFlowingWater: Double?
    public let maxFlowingWater: Double?
    public let survivability: Double?
    public let foragingCapacity: Double?
    public let accessibility: Double?
    public let arability: Double?
}

public struct ModDiscoveryDefinition: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let gainEffects: [String]
    public let lossEffects: [String]
}

public struct ModPreferenceDefinition: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
}

public struct ModExpressionProperty: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let value: String
}

public struct ModConditionDefinition: Codable, Equatable, Sendable {
    public let condition: String
    public let info: String
}

public struct ModActionCategoryDefinition: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let image: String
}

public struct ModActionDefinition: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let target: String
    public let category: String
    public let properties: [ModExpressionProperty]?
    public let accessConditions: [String]?
    public let executeConditions: [ModConditionDefinition]?
    public let effects: [String]
}

public struct ModDecisionParameter: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let type: String
    public let defaultValue: String?
}

public struct ModDescriptionSegment: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let text: String
    public let conditions: [String]?
}

public struct ModDecisionEffect: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let properties: [ModExpressionProperty]?
    public let text: String
    public let result: String
}

public struct ModDecisionOption: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let text: String
    public let conditions: [String]?
    public let weight: String?
    public let effects: [ModDecisionEffect]?
    public let allowedGuide: String?
}

public struct ModDecisionDefinition: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let target: String
    public let parameters: [ModDecisionParameter]?
    public let properties: [ModExpressionProperty]?
    public let description: [ModDescriptionSegment]
    public let options: [ModDecisionOption]
}

public struct ModEventDefinition: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let target: String
    public let assignOn: [String]
    public let properties: [ModExpressionProperty]?
    public let assignmentConditions: [String]
    public let triggerConditions: [String]?
    public let timeToTrigger: String
    public let effects: [String]
    public let repeatable: Bool?
}

public struct ModElementDefinition: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let adjectives: [String]?
    public let regionConstraints: [String]?
    public let phraseAssociations: [String]?
}

public struct ModRegionAttributeDefinition: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let adjectives: [String]?
    public let variants: [String]?
    public let regionConstraints: [String]?
    public let phraseAssociations: [String]?
    public let secondary: Bool?
}

public struct ModLocalizationCatalog: Codable, Equatable, Sendable {
    public let locale: String
    public let texts: [String: String]

    public init(locale: String, texts: [String: String]) {
        self.locale = locale
        self.texts = texts
    }

    public subscript(key: String) -> String? { texts[key] }
}

public struct BaseModCatalog: Equatable, Sendable {
    public let manifest: ModManifest
    public let biomes: [ModBiomeDefinition]
    public let discoveries: [ModDiscoveryDefinition]
    public let preferences: [ModPreferenceDefinition]
    public let actionCategories: [ModActionCategoryDefinition]
    public let actions: [ModActionDefinition]
    public let decisions: [ModDecisionDefinition]
    public let eventDefinitions: [ModEventDefinition]
    public let elements: [ModElementDefinition]
    public let regionAttributes: [ModRegionAttributeDefinition]
    public let localizations: [String: ModLocalizationCatalog]
    /// Every bundled JSON file keyed by its path relative to the Base mod directory.
    public let documents: [String: Data]

    public init(
        manifest: ModManifest,
        biomes: [ModBiomeDefinition],
        discoveries: [ModDiscoveryDefinition],
        preferences: [ModPreferenceDefinition],
        actionCategories: [ModActionCategoryDefinition] = [],
        actions: [ModActionDefinition] = [],
        decisions: [ModDecisionDefinition] = [],
        eventDefinitions: [ModEventDefinition] = [],
        elements: [ModElementDefinition] = [],
        regionAttributes: [ModRegionAttributeDefinition] = [],
        localizations: [String: ModLocalizationCatalog] = [:],
        documents: [String: Data]
    ) {
        self.manifest = manifest
        self.biomes = biomes
        self.discoveries = discoveries
        self.preferences = preferences
        self.actionCategories = actionCategories
        self.actions = actions
        self.decisions = decisions
        self.eventDefinitions = eventDefinitions
        self.elements = elements
        self.regionAttributes = regionAttributes
        self.localizations = localizations
        self.documents = documents
    }

    public static func loadBundled() throws -> BaseModCatalog {
        guard let root = Bundle.module.url(forResource: "Base", withExtension: nil) else {
            throw BaseModCatalogError.resourceDirectoryMissing
        }
        return try load(from: root)
    }

    public static func load(from root: URL) throws -> BaseModCatalog {
        let fileManager = FileManager.default
        guard let enumerator = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            throw BaseModCatalogError.resourceDirectoryMissing
        }

        let urls = enumerator.compactMap { $0 as? URL }
            .filter { $0.pathExtension.lowercased() == "json" }
            .sorted { $0.path < $1.path }
        var documents = [String: Data]()
        for url in urls {
            let relative = String(url.path.dropFirst(root.path.count + 1))
            documents[relative] = try Data(contentsOf: url)
        }

        let decoder = JSONDecoder()
        guard let manifestData = documents["version.json"] else {
            throw BaseModCatalogError.missingDocument("version.json")
        }
        guard let biomeData = documents["Biomes/biomes.json"] else {
            throw BaseModCatalogError.missingDocument("Biomes/biomes.json")
        }
        guard let discoveryData = documents["Discoveries/discoveries.json"] else {
            throw BaseModCatalogError.missingDocument("Discoveries/discoveries.json")
        }
        guard let preferenceData = documents["Preferences/preferences.json"] else {
            throw BaseModCatalogError.missingDocument("Preferences/preferences.json")
        }

        let manifest = try decoder.decode(ModManifest.self, from: manifestData)
        let biomeFile = try decoder.decode(BiomeFile.self, from: biomeData)
        let discoveryFile = try decoder.decode(DiscoveryFile.self, from: discoveryData)
        let preferenceFile = try decoder.decode(PreferenceFile.self, from: preferenceData)
        let actionCategories = try decode(
            ActionCategoryFile.self,
            path: "Actions/Categories/categories.json",
            documents: documents,
            decoder: decoder
        ).actionCategories
        let actions = try decode(
            ActionFile.self,
            path: "Actions/actions.json",
            documents: documents,
            decoder: decoder
        ).actions
        let decisions = try documents.keys
            .filter { $0.hasPrefix("Decisions/") && $0.hasSuffix(".json") }
            .sorted()
            .flatMap { path in
                try decoder.decode(DecisionFile.self, from: documents[path]!).decisions
            }
        let eventDefinitions = try documents.keys
            .filter { $0.hasPrefix("Events/") && $0.hasSuffix(".json") }
            .sorted()
            .flatMap { path in
                try decoder.decode(EventFile.self, from: documents[path]!).events
            }
        let elements = try decode(
            ElementFile.self,
            path: "Elements/elements.json",
            documents: documents,
            decoder: decoder
        ).elements
        let regionAttributes = try decode(
            RegionAttributeFile.self,
            path: "RegionAttributes/region_attributes.json",
            documents: documents,
            decoder: decoder
        ).regionAttributes
        var localizations = [String: ModLocalizationCatalog]()
        for path in documents.keys.filter({ $0.hasPrefix("Localization/") }).sorted() {
            let components = path.split(separator: "/")
            guard components.count >= 3 else { continue }
            let locale = String(components[1])
            let texts = try decoder.decode([String: String].self, from: documents[path]!)
            localizations[locale] = ModLocalizationCatalog(locale: locale, texts: texts)
        }
        return BaseModCatalog(
            manifest: manifest,
            biomes: biomeFile.biomes,
            discoveries: discoveryFile.discoveries,
            preferences: preferenceFile.preferences,
            actionCategories: actionCategories,
            actions: actions,
            decisions: decisions,
            eventDefinitions: eventDefinitions,
            elements: elements,
            regionAttributes: regionAttributes,
            localizations: localizations,
            documents: documents
        )
    }

    private static func decode<T: Decodable>(
        _ type: T.Type,
        path: String,
        documents: [String: Data],
        decoder: JSONDecoder
    ) throws -> T {
        guard let data = documents[path] else { throw BaseModCatalogError.missingDocument(path) }
        return try decoder.decode(type, from: data)
    }
}

public enum BaseModCatalogError: Error, Equatable, Sendable {
    case resourceDirectoryMissing
    case missingDocument(String)
}

private struct BiomeFile: Codable {
    let biomes: [ModBiomeDefinition]
}

private struct DiscoveryFile: Codable {
    let discoveries: [ModDiscoveryDefinition]
}

private struct PreferenceFile: Codable {
    let preferences: [ModPreferenceDefinition]
}

private struct ActionCategoryFile: Codable {
    let actionCategories: [ModActionCategoryDefinition]
}

private struct ActionFile: Codable {
    let actions: [ModActionDefinition]
}

private struct DecisionFile: Codable {
    let decisions: [ModDecisionDefinition]
}

private struct EventFile: Codable {
    let events: [ModEventDefinition]
}

private struct ElementFile: Codable {
    let elements: [ModElementDefinition]
}

private struct RegionAttributeFile: Codable {
    let regionAttributes: [ModRegionAttributeDefinition]
}
