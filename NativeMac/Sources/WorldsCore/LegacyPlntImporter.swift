import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

public struct LegacyWorldSettings: Codable, Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let seed: Int64
    public let currentDate: Int64
    public let altitudeScale: Double
    public let seaLevelOffset: Double
    public let riverStrength: Double
    public let rainfallOffset: Double
    public let temperatureOffset: Double
}

public enum LegacyImportWarningCode: String, Codable, Sendable {
    case dimensionsAdjusted
    case approximateTerrainConversion
    case unsupportedScheduledEvents
    case unsupportedCultureDetails
    case unsupportedLanguagesAndRegions
    case incompleteEntityRelationships
    case missingEntityData
}

public struct LegacyImportWarning: Codable, Equatable, Sendable {
    public let code: LegacyImportWarningCode
    public let message: String

    public init(code: LegacyImportWarningCode, message: String) {
        self.code = code
        self.message = message
    }
}

public struct LegacyImportStatistics: Codable, Equatable, Sendable {
    public let terrainAlterations: Int
    public let populationGroups: Int
    public let factions: Int
    public let polities: Int
}

public struct LegacyImportResult: Codable, Equatable, Sendable {
    public let state: WorldState
    public let legacySettings: LegacyWorldSettings
    public let warnings: [LegacyImportWarning]
    public let statistics: LegacyImportStatistics
}

public enum LegacyPlntImportError: Error, Equatable, Sendable {
    case malformedXML(String)
    case missingWorldElement
    case generationFailed(String)
}

/// Best-effort bridge for XML files produced by the Unity `XmlSerializer` save path.
public enum LegacyPlntImporter {
    public static func `import`(data: Data) throws -> LegacyImportResult {
        let collector = LegacyXMLCollector()
        let parser = XMLParser(data: data)
        parser.delegate = collector
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        guard parser.parse() else {
            throw LegacyPlntImportError.malformedXML(
                parser.parserError?.localizedDescription ?? "The legacy XML could not be parsed."
            )
        }
        guard let settings = collector.settings else { throw LegacyPlntImportError.missingWorldElement }

        var warnings = [LegacyImportWarning]()
        let width = max(16, settings.width)
        let height = max(8, settings.height)
        if width != settings.width || height != settings.height {
            warnings.append(
                LegacyImportWarning(
                    code: .dimensionsAdjusted,
                    message: "Legacy dimensions \(settings.width)x\(settings.height) were raised to the native minimum \(width)x\(height)."
                )
            )
        }
        let configuration = WorldConfiguration(
            width: width,
            height: height,
            seed: UInt64(bitPattern: settings.seed),
            seaLevel: -settings.seaLevelOffset,
            meanTemperature: 13.7 + settings.temperatureOffset,
            rainfallScale: 1,
            initialPopulation: 0
        )
        var state: WorldState
        do {
            state = try WorldGenerator.generate(configuration: configuration)
        } catch {
            throw LegacyPlntImportError.generationFailed(String(describing: error))
        }
        state.currentDay = settings.currentDate

        for alteration in collector.alterations {
            guard let cellID = state.cellID(at: GridPoint(x: alteration.longitude, y: alteration.latitude)) else {
                continue
            }
            var cell = state.cells[cellID]
            if let baseAltitude = alteration.baseAltitude {
                cell.altitude = ((baseAltitude * 30_000) - 15_000) * settings.altitudeScale
                    - settings.seaLevelOffset
            }
            if let baseTemperature = alteration.baseTemperature {
                cell.temperature = baseTemperature * 80 - 63.7 + settings.temperatureOffset
                    + alteration.temperatureOffset
            }
            if let baseRainfall = alteration.baseRainfall {
                let minimum = max(0, -990 + settings.rainfallOffset)
                let maximum = 13_000 + settings.rainfallOffset
                cell.rainfall = (baseRainfall * (maximum - minimum) + minimum
                    + alteration.rainfallOffset).clamped(to: 0 ... maximum)
            }
            if let arability = alteration.arability { cell.fertility = arability.clamped(to: 0 ... 1) }
            if let accessibility = alteration.accessibility {
                cell.accessibility = accessibility.clamped(to: 0 ... 1)
            }
            cell.biome = WorldGenerator.classifyBiome(
                altitude: cell.altitude,
                seaLevel: configuration.seaLevel,
                temperature: cell.temperature,
                rainfall: cell.rainfall,
                waterFlow: cell.waterFlow
            )
            state.cells[cellID] = cell
        }
        if !collector.alterations.isEmpty {
            warnings.append(
                LegacyImportWarning(
                    code: .approximateTerrainConversion,
                    message: "CellAlt values were converted using legacy altitude, temperature, and rainfall ranges; layers and exact drainage buffers require regeneration."
                )
            )
        }

        let legacyCultureID = "legacy-culture"
        if !collector.groups.isEmpty || !collector.factions.isEmpty {
            state.cultures = [
                Culture(
                    id: legacyCultureID,
                    name: "Legacy Culture",
                    traits: CultureTraits(
                        authority: 0.5,
                        cohesion: 0.5,
                        isolation: 0.5,
                        aggression: 0.3,
                        curiosity: 0.5,
                        mobility: 0.5
                    )
                )
            ]
        }

        state.factions = collector.factions.map { record in
            Faction(
                id: record.id,
                name: record.name ?? "Legacy Clan \(record.id)",
                cultureID: legacyCultureID,
                polityID: record.polityID,
                influence: max(0, record.influence ?? 1)
            )
        }
        state.populationGroups = collector.groups.compactMap { record in
            guard let cellID = state.cellID(at: GridPoint(x: record.longitude, y: record.latitude)) else {
                return nil
            }
            let factionID = collector.factions.first(where: { $0.coreGroupID == record.id })?.id
            return PopulationGroup(
                id: record.id,
                cellID: cellID,
                population: max(1, record.population),
                cultureID: legacyCultureID,
                factionID: factionID
            )
        }
        state.polities = collector.polities.map { record in
            let factionIDs = Set(state.factions.filter { $0.polityID == record.id }.map(\.id))
            let dominantID = record.dominantFactionID ?? factionIDs.sorted().first ?? "legacy-faction-missing"
            let territory = Set(
                state.populationGroups
                    .filter { group in
                        group.factionID.map(factionIDs.contains) == true
                    }
                    .map(\.cellID)
            )
            return Polity(
                id: record.id,
                name: record.name ?? "Legacy Tribe \(record.id)",
                dominantFactionID: dominantID,
                factionIDs: factionIDs,
                territoryCellIDs: territory,
                foundedDay: 0
            )
        }

        warnings.append(
            LegacyImportWarning(
                code: .unsupportedScheduledEvents,
                message: "Pending Unity event generators and decision expression state were not imported."
            )
        )
        warnings.append(
            LegacyImportWarning(
                code: .unsupportedCultureDetails,
                message: "Legacy knowledge levels, activities, skills, discoveries, preferences, and agent histories were replaced by a neutral compatibility culture."
            )
        )
        warnings.append(
            LegacyImportWarning(
                code: .unsupportedLanguagesAndRegions,
                message: "Generated languages, region graphs, routes, and prominence clusters are not represented by the current native schema."
            )
        )
        if !state.factions.isEmpty || !state.polities.isEmpty {
            warnings.append(
                LegacyImportWarning(
                    code: .incompleteEntityRelationships,
                    message: "Faction relationships and polity territory were reconstructed only where core-group and polity identifiers were explicit."
                )
            )
        }
        if collector.groups.isEmpty && collector.factions.isEmpty && collector.polities.isEmpty {
            warnings.append(
                LegacyImportWarning(
                    code: .missingEntityData,
                    message: "No recognizable CellGroup, FactionInfo/Clan, or PolityInfo/Tribe elements were found."
                )
            )
        }

        return LegacyImportResult(
            state: state,
            legacySettings: settings,
            warnings: warnings,
            statistics: LegacyImportStatistics(
                terrainAlterations: collector.alterations.count,
                populationGroups: state.populationGroups.count,
                factions: state.factions.count,
                polities: state.polities.count
            )
        )
    }

    public static func `import`(from url: URL) throws -> LegacyImportResult {
        try `import`(data: Data(contentsOf: url))
    }
}

private final class LegacyXMLCollector: NSObject, XMLParserDelegate {
    var settings: LegacyWorldSettings?
    var alterations = [LegacyCellAlteration]()
    var groups = [LegacyGroupRecord]()
    var factions = [LegacyFactionRecord]()
    var polities = [LegacyPolityRecord]()

    private var factionInfoID: String?
    private var polityInfoID: String?

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        switch elementName {
        case "World":
            settings = LegacyWorldSettings(
                width: int(attributeDict, "Width") ?? 400,
                height: int(attributeDict, "Height") ?? 200,
                seed: int64(attributeDict, "Seed") ?? 0,
                currentDate: int64(attributeDict, "CurrentDate") ?? 0,
                altitudeScale: double(attributeDict, "AltitudeScale") ?? 0.75,
                seaLevelOffset: double(attributeDict, "SeaLevelOffset") ?? 0,
                riverStrength: double(attributeDict, "RiverStrength") ?? 0.5,
                rainfallOffset: double(attributeDict, "RainfallOffset") ?? 0,
                temperatureOffset: double(attributeDict, "TemperatureOffset") ?? 0
            )
        case "CellAlt", "TerrainCellAlteration":
            alterations.append(
                LegacyCellAlteration(
                    longitude: int(attributeDict, "Lon") ?? 0,
                    latitude: int(attributeDict, "Lat") ?? 0,
                    baseAltitude: double(attributeDict, "BA"),
                    baseTemperature: double(attributeDict, "BT"),
                    baseRainfall: double(attributeDict, "BR"),
                    temperatureOffset: double(attributeDict, "BTO") ?? 0,
                    rainfallOffset: double(attributeDict, "BRO") ?? 0,
                    arability: double(attributeDict, "Ar"),
                    accessibility: double(attributeDict, "Acc")
                )
            )
        case "CellGroup":
            groups.append(
                LegacyGroupRecord(
                    id: attributeDict["Id"] ?? "legacy-group-\(groups.count + 1)",
                    longitude: int(attributeDict, "Lo") ?? 0,
                    latitude: int(attributeDict, "La") ?? 0,
                    population: double(attributeDict, "EP") ?? 1
                )
            )
        case "FactionInfo":
            factionInfoID = attributeDict["Id"] ?? "legacy-faction-\(factions.count + 1)"
        case "Clan", "Faction":
            guard let factionInfoID else { break }
            factions.append(
                LegacyFactionRecord(
                    id: factionInfoID,
                    name: attributeDict["Name"],
                    polityID: attributeDict["PId"],
                    coreGroupID: attributeDict["CGId"],
                    influence: double(attributeDict, "Inf")
                )
            )
        case "PolityInfo":
            polityInfoID = attributeDict["Id"] ?? "legacy-polity-\(polities.count + 1)"
        case "Tribe", "Polity":
            guard let polityInfoID else { break }
            polities.append(
                LegacyPolityRecord(
                    id: polityInfoID,
                    name: attributeDict["Name"],
                    dominantFactionID: attributeDict["DFId"]
                )
            )
        default:
            break
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if elementName == "FactionInfo" { factionInfoID = nil }
        if elementName == "PolityInfo" { polityInfoID = nil }
    }

    private func int(_ values: [String: String], _ key: String) -> Int? {
        values[key].flatMap(Int.init)
    }

    private func int64(_ values: [String: String], _ key: String) -> Int64? {
        values[key].flatMap(Int64.init)
    }

    private func double(_ values: [String: String], _ key: String) -> Double? {
        values[key].flatMap(Double.init)
    }
}

private struct LegacyCellAlteration {
    let longitude: Int
    let latitude: Int
    let baseAltitude: Double?
    let baseTemperature: Double?
    let baseRainfall: Double?
    let temperatureOffset: Double
    let rainfallOffset: Double
    let arability: Double?
    let accessibility: Double?
}

private struct LegacyGroupRecord {
    let id: String
    let longitude: Int
    let latitude: Int
    let population: Double
}

private struct LegacyFactionRecord {
    let id: String
    let name: String?
    let polityID: String?
    let coreGroupID: String?
    let influence: Double?
}

private struct LegacyPolityRecord {
    let id: String
    let name: String?
    let dominantFactionID: String?
}
