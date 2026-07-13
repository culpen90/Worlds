import Foundation

public extension WorldState {
    func neighboringCellIDs(of cellID: Int, includingDiagonals: Bool = true) -> [Int] {
        guard cells.indices.contains(cellID) else { return [] }
        let point = cells[cellID].point
        let offsets = includingDiagonals
            ? [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)]
            : [(0, -1), (-1, 0), (1, 0), (0, 1)]

        return offsets.compactMap { dx, dy in
            self.cellID(at: GridPoint(x: point.x + dx, y: point.y + dy))
        }
    }

    func carryingCapacity(at cellID: Int) -> Double {
        guard cells.indices.contains(cellID) else { return 0 }
        let cell = cells[cellID]
        guard cell.isLand else { return 0 }

        let climateComfort = (1 - abs(cell.temperature - 18) / 55).clamped(to: 0.1 ... 1)
        let waterAccess = (cell.rainfall / 2_500 + log1p(cell.waterFlow) / 8).clamped(to: 0.1 ... 1.5)
        return max(80, 2_000 + 24_000 * cell.fertility * climateComfort * waterAccess)
    }
}
