import Foundation

public struct WorldLanguage: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var parentLanguageID: String?
    public var speakerGroupIDs: Set<String>
    public var cellIDs: Set<Int>
    public var vocabulary: [String: String]
    public let formedDay: Int64

    public init(
        id: String,
        name: String,
        parentLanguageID: String? = nil,
        speakerGroupIDs: Set<String> = [],
        cellIDs: Set<Int> = [],
        vocabulary: [String: String] = [:],
        formedDay: Int64
    ) {
        self.id = id
        self.name = name
        self.parentLanguageID = parentLanguageID
        self.speakerGroupIDs = speakerGroupIDs
        self.cellIDs = cellIDs
        self.vocabulary = vocabulary
        self.formedDay = formedDay
    }
}

public struct WorldRegion: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var cellIDs: Set<Int>
    public var dominantBiome: BiomeKind
    public var languageIDs: Set<String>
    public var population: Double
    public let formedDay: Int64

    public init(
        id: String,
        name: String,
        cellIDs: Set<Int>,
        dominantBiome: BiomeKind,
        languageIDs: Set<String> = [],
        population: Double = 0,
        formedDay: Int64
    ) {
        self.id = id
        self.name = name
        self.cellIDs = cellIDs
        self.dominantBiome = dominantBiome
        self.languageIDs = languageIDs
        self.population = population
        self.formedDay = formedDay
    }
}

public enum LanguageRegionEngine {
    public static func bootstrap(in state: inout WorldState) {
        if state.regions.isEmpty { formRegions(in: &state) }
        updateLanguages(in: &state)
        refreshRegionStatistics(in: &state)
    }

    public static func update(in state: inout WorldState) {
        if state.regions.isEmpty { formRegions(in: &state) }
        updateLanguages(in: &state)
        refreshRegionStatistics(in: &state)
    }

    public static func rebuildRegions(in state: inout WorldState) {
        state.regions.removeAll(keepingCapacity: true)
        formRegions(in: &state)
        updateLanguages(in: &state)
        refreshRegionStatistics(in: &state)
    }

    private static func formRegions(in state: inout WorldState) {
        let columns = min(8, max(2, state.configuration.width / 20))
        let rows = min(4, max(2, state.configuration.height / 20))
        let cellWidth = max(1, Int(ceil(Double(state.configuration.width) / Double(columns))))
        let cellHeight = max(1, Int(ceil(Double(state.configuration.height) / Double(rows))))
        var buckets = [Int: [Int]]()
        for cell in state.cells where cell.isLand {
            let column = min(columns - 1, cell.point.x / cellWidth)
            let row = min(rows - 1, cell.point.y / cellHeight)
            buckets[row * columns + column, default: []].append(cell.id)
        }

        for key in buckets.keys.sorted() {
            guard let ids = buckets[key], !ids.isEmpty else { continue }
            let biome = dominantBiome(for: ids, in: state)
            let prefix = regionPrefix(index: key)
            state.regions.append(
                WorldRegion(
                    id: "region-\(key + 1)",
                    name: "\(prefix) \(biome.rawValue.capitalized)",
                    cellIDs: Set(ids),
                    dominantBiome: biome,
                    formedDay: state.currentDay
                )
            )
        }
    }

    private static func updateLanguages(in state: inout WorldState) {
        for culture in state.cultures {
            let groups = state.populationGroups.filter { $0.cultureID == culture.id }
            guard !groups.isEmpty else { continue }
            if let index = state.languages.firstIndex(where: { $0.id == "language-\(culture.id)" }) {
                state.languages[index].speakerGroupIDs = Set(groups.map(\.id))
                state.languages[index].cellIDs.formUnion(groups.map(\.cellID))
            } else {
                let vocabulary = [
                    "people": deterministicWord(seed: state.configuration.seed, key: culture.id + "people"),
                    "land": deterministicWord(seed: state.configuration.seed, key: culture.id + "land"),
                    "water": deterministicWord(seed: state.configuration.seed, key: culture.id + "water")
                ]
                state.languages.append(
                    WorldLanguage(
                        id: "language-\(culture.id)",
                        name: "\(culture.name) Speech",
                        speakerGroupIDs: Set(groups.map(\.id)),
                        cellIDs: Set(groups.map(\.cellID)),
                        vocabulary: vocabulary,
                        formedDay: state.currentDay
                    )
                )
            }
        }
        state.languages.sort { $0.id < $1.id }
    }

    private static func refreshRegionStatistics(in state: inout WorldState) {
        for index in state.regions.indices {
            let cells = state.regions[index].cellIDs
            state.regions[index].population = state.populationGroups
                .filter { cells.contains($0.cellID) }
                .reduce(0) { $0 + $1.population }
            state.regions[index].languageIDs = Set(
                state.languages.filter { !$0.cellIDs.isDisjoint(with: cells) }.map(\.id)
            )
        }
    }

    private static func dominantBiome(for cellIDs: [Int], in state: WorldState) -> BiomeKind {
        var counts = [BiomeKind: Int]()
        for id in cellIDs { counts[state.cells[id].biome, default: 0] += 1 }
        return counts.max { lhs, rhs in
            lhs.value == rhs.value ? lhs.key.rawValue > rhs.key.rawValue : lhs.value < rhs.value
        }?.key ?? .grassland
    }

    private static func regionPrefix(index: Int) -> String {
        let names = ["Amber", "Boreal", "Cedar", "Dawn", "Elder", "Frost", "Golden", "High", "Ivory", "Jade"]
        return names[index % names.count]
    }

    private static func deterministicWord(seed: UInt64, key: String) -> String {
        var hash = seed ^ 0x4C41_4E47_5541_4745
        for byte in key.utf8 { hash = SeededRandom.mix(hash ^ UInt64(byte)) }
        let consonants = ["m", "n", "t", "k", "r", "s", "l", "v"]
        let vowels = ["a", "e", "i", "o", "u"]
        return consonants[Int(hash % UInt64(consonants.count))]
            + vowels[Int((hash >> 8) % UInt64(vowels.count))]
            + consonants[Int((hash >> 16) % UInt64(consonants.count))]
            + vowels[Int((hash >> 24) % UInt64(vowels.count))]
    }
}
