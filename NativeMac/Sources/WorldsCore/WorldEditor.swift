import Foundation

public struct BrushStroke: Codable, Equatable, Sendable {
    public var tool: EditorTool
    public var center: GridPoint
    public var radius: Double
    public var strength: Double

    public init(tool: EditorTool, center: GridPoint, radius: Double, strength: Double) {
        self.tool = tool
        self.center = center
        self.radius = radius
        self.strength = strength
    }
}

public struct CellChange: Codable, Equatable, Sendable {
    public let cellID: Int
    public let before: WorldCell
    public let after: WorldCell

    public init(cellID: Int, before: WorldCell, after: WorldCell) {
        self.cellID = cellID
        self.before = before
        self.after = after
    }
}

public struct EditorChangeRecord: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let day: Int64
    public let stroke: BrushStroke
    public let changes: [CellChange]
    public let seaLevelBefore: Double?
    public let seaLevelAfter: Double?

    public init(
        id: String,
        day: Int64,
        stroke: BrushStroke,
        changes: [CellChange],
        seaLevelBefore: Double? = nil,
        seaLevelAfter: Double? = nil
    ) {
        self.id = id
        self.day = day
        self.stroke = stroke
        self.changes = changes
        self.seaLevelBefore = seaLevelBefore
        self.seaLevelAfter = seaLevelAfter
    }

    public func apply(to state: inout WorldState) {
        if let seaLevelAfter { state.configuration.seaLevel = seaLevelAfter }
        for change in changes where state.cells.indices.contains(change.cellID) {
            state.cells[change.cellID] = change.after
        }
        LanguageRegionEngine.rebuildRegions(in: &state)
    }

    public func revert(on state: inout WorldState) {
        if let seaLevelBefore { state.configuration.seaLevel = seaLevelBefore }
        for change in changes where state.cells.indices.contains(change.cellID) {
            state.cells[change.cellID] = change.before
        }
        LanguageRegionEngine.rebuildRegions(in: &state)
    }
}

public enum WorldEditor {
    @discardableResult
    public static func apply(_ stroke: BrushStroke, to state: inout WorldState) -> EditorChangeRecord {
        let radius = max(0.5, stroke.radius)
        let centerX = ((stroke.center.x % state.configuration.width) + state.configuration.width)
            % state.configuration.width
        let originalCells = state.cells

        for id in state.cells.indices {
            let original = state.cells[id]
            let rawDX = abs(original.point.x - centerX)
            let dx = min(rawDX, state.configuration.width - rawDX)
            let dy = abs(original.point.y - stroke.center.y)
            let distance = hypot(Double(dx), Double(dy))
            guard distance <= radius else { continue }

            let normalized = 1 - distance / radius
            let falloff = normalized * normalized * (3 - 2 * normalized)
            let delta = stroke.strength * falloff
            var edited = original
            switch stroke.tool {
            case .seaLevel:
                continue
            case .altitude:
                edited.altitude = (edited.altitude + delta).clamped(to: -15_000 ... 15_000)
            case .temperature:
                edited.temperature = (edited.temperature + delta).clamped(to: -80 ... 65)
            case .rainfall:
                edited.rainfall = (edited.rainfall + delta).clamped(to: 0 ... 8_000)
            case .fertility:
                edited.fertility = (edited.fertility + delta).clamped(to: 0 ... 1)
            case .accessibility:
                edited.accessibility = (edited.accessibility + delta).clamped(to: 0 ... 1)
            }

            if stroke.tool == .altitude || stroke.tool == .temperature || stroke.tool == .rainfall {
                edited.biome = WorldGenerator.classifyBiome(
                    altitude: edited.altitude,
                    seaLevel: state.configuration.seaLevel,
                    temperature: edited.temperature,
                    rainfall: edited.rainfall,
                    waterFlow: edited.waterFlow
                )
                let qualities = WorldGenerator.landQualities(
                    altitude: edited.altitude,
                    seaLevel: state.configuration.seaLevel,
                    temperature: edited.temperature,
                    rainfall: edited.rainfall,
                    biome: edited.biome
                )
                edited.fertility = qualities.fertility
                edited.accessibility = qualities.accessibility
            }

            guard edited != original else { continue }
            state.cells[id] = edited
        }

        if stroke.tool == .altitude || stroke.tool == .temperature || stroke.tool == .rainfall {
            WorldGenerator.recomputeDerivedTerrain(in: &state)
        }
        let changes = state.cells.indices.compactMap { id -> CellChange? in
            guard originalCells[id] != state.cells[id] else { return nil }
            return CellChange(cellID: id, before: originalCells[id], after: state.cells[id])
        }

        let recordID = state.makeID("edit")
        let record = EditorChangeRecord(id: recordID, day: state.currentDay, stroke: stroke, changes: changes)
        if !changes.isEmpty {
            let eventID = state.makeID("event")
            state.events.append(
                WorldEvent(
                    id: eventID,
                    day: state.currentDay,
                    kind: .editorChange,
                    cellID: state.cellID(at: stroke.center),
                    summary: "Applied \(stroke.tool.rawValue) changes to \(changes.count) cells."
                )
            )
        }
        return record
    }

    /// Changes the global coastline threshold while retaining absolute terrain elevations.
    @discardableResult
    public static func setSeaLevel(_ newLevel: Double, in state: inout WorldState) -> EditorChangeRecord {
        let oldLevel = state.configuration.seaLevel
        let newLevel = newLevel.clamped(to: -15_000 ... 15_000)
        let originalCells = state.cells
        state.configuration.seaLevel = newLevel
        WorldGenerator.recomputeDerivedTerrain(in: &state)
        let changes = state.cells.indices.compactMap { id -> CellChange? in
            guard originalCells[id] != state.cells[id] else { return nil }
            return CellChange(cellID: id, before: originalCells[id], after: state.cells[id])
        }
        let stroke = BrushStroke(
            tool: .seaLevel,
            center: GridPoint(x: 0, y: 0),
            radius: 0.5,
            strength: newLevel - oldLevel
        )
        let record = EditorChangeRecord(
            id: state.makeID("edit"),
            day: state.currentDay,
            stroke: stroke,
            changes: changes,
            seaLevelBefore: oldLevel,
            seaLevelAfter: newLevel
        )
        let eventID = state.makeID("event")
        state.events.append(
            WorldEvent(
                id: eventID,
                day: state.currentDay,
                kind: .editorChange,
                summary: "Changed global sea level from \(oldLevel) to \(newLevel)."
            )
        )
        return record
    }
}
