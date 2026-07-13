import WorldsCore
import WorldsRenderer

/// Maps app presentation choices to the renderer's canonical core adapter.
enum MapFrameFactory {
    static func make(
        state: WorldState,
        view: BaseMapView,
        overlay: MapOverlay,
        selectedCellID: Int?
    ) throws -> MapFrame {
        if overlay == .regions {
            return try categoricalFrame(
                state: state,
                view: view,
                selectedCellID: selectedCellID,
                ownership: state.regions.reduce(into: [:]) { lookup, region in
                    for cellID in region.cellIDs { lookup[cellID] = region.id }
                }
            )
        }
        if overlay == .languages {
            return try categoricalFrame(
                state: state,
                view: view,
                selectedCellID: selectedCellID,
                ownership: state.languages.sorted(by: { $0.id < $1.id }).reduce(into: [:]) { lookup, language in
                    for cellID in language.cellIDs where lookup[cellID] == nil {
                        lookup[cellID] = language.id
                    }
                }
            )
        }

        return try WorldMapFrameBuilder.build(
            from: state,
            viewMode: coreView(view),
            overlay: coreOverlay(overlay),
            selectedCellID: selectedCellID
        )
    }

    private static func categoricalFrame(
        state: WorldState,
        view: BaseMapView,
        selectedCellID: Int?,
        ownership: [Int: String]
    ) throws -> MapFrame {
        let source = try WorldMapFrameBuilder.build(
            from: state,
            viewMode: coreView(view),
            overlay: .culture,
            selectedCellID: selectedCellID
        )
        var pixels = source.pixels
        for cell in state.cells where pixels.indices.contains(cell.id) {
            guard let owner = ownership[cell.id] else {
                pixels[cell.id].overlay = .clear
                pixels[cell.id].activity = .clear
                continue
            }
            let isBorder = state.neighboringCellIDs(of: cell.id, includingDiagonals: false)
                .contains { ownership[$0] != owner }
            var color = WorldMapFrameBuilder.deterministicEntityColor(for: owner)
            color.alpha = isBorder ? 225 : 145
            pixels[cell.id].overlay = color
            pixels[cell.id].activity = .clear
        }
        return try MapFrame(
            id: source.id,
            width: source.width,
            height: source.height,
            pixels: pixels
        )
    }

    private static func coreView(_ view: BaseMapView) -> WorldsCore.MapViewMode {
        switch view {
        case .biomes: .biomes
        case .elevation: .elevation
        case .coastlines: .coastlines
        }
    }

    private static func coreOverlay(_ overlay: MapOverlay) -> WorldsCore.MapOverlay {
        switch overlay {
        case .none: .none
        case .general, .territory, .coreRegions, .regions: .polityTerritory
        case .population: .population
        case .populationChange: .populationChange
        case .farmland, .arability: .fertility
        case .culture, .languages: .culture
        case .discoveries: .discoveries
        case .factionInfluence, .prominence, .contacts: .factionInfluence
        case .temperature: .temperature
        case .rainfall: .rainfall
        case .drainage: .drainage
        case .accessibility: .accessibility
        case .hilliness: .none
        case .migration: .migration
        }
    }
}
