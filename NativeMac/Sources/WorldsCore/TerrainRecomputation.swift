import Foundation

public struct TerrainRecomputationReport: Codable, Equatable, Sendable {
    public let changedCellCount: Int
    public let riverCellCount: Int
    public let landCellCount: Int
    public let regionCount: Int

    public init(changedCellCount: Int, riverCellCount: Int, landCellCount: Int, regionCount: Int) {
        self.changedCellCount = changedCellCount
        self.riverCellCount = riverCellCount
        self.landCellCount = landCellCount
        self.regionCount = regionCount
    }
}

public extension WorldGenerator {
    /// Deterministically rebuilds every terrain property that depends on altitude or climate.
    @discardableResult
    static func recomputeDerivedTerrain(in state: inout WorldState) -> TerrainRecomputationReport {
        let before = state.cells
        routeDrainage(cells: &state.cells, configuration: state.configuration)
        LanguageRegionEngine.rebuildRegions(in: &state)
        return TerrainRecomputationReport(
            changedCellCount: state.cells.indices.reduce(0) { $0 + (state.cells[$1] == before[$1] ? 0 : 1) },
            riverCellCount: state.cells.filter { $0.biome == .river }.count,
            landCellCount: state.cells.filter(\.isLand).count,
            regionCount: state.regions.count
        )
    }
}
