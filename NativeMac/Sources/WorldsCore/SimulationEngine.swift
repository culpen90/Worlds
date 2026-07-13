import Foundation

public struct SimulationReport: Codable, Equatable, Sendable {
    public let daysAdvanced: Int
    public let startingPopulation: Double
    public let endingPopulation: Double
    public let newEvents: [WorldEvent]
    public let pausedForDecision: Bool

    public init(
        daysAdvanced: Int,
        startingPopulation: Double,
        endingPopulation: Double,
        newEvents: [WorldEvent],
        pausedForDecision: Bool = false
    ) {
        self.daysAdvanced = daysAdvanced
        self.startingPopulation = startingPopulation
        self.endingPopulation = endingPopulation
        self.newEvents = newEvents
        self.pausedForDecision = pausedForDecision
    }
}

public enum SimulationEngine {
    @discardableResult
    public static func advance(_ state: inout WorldState, by days: Int) -> SimulationReport {
        let days = max(0, days)
        let startingPopulation = state.totalPopulation
        let startingEventCount = state.events.count
        var random = SeededRandom(seed: state.randomState)
        var advancedDays = 0

        for _ in 0 ..< days {
            if state.isPausedForDecision { break }
            state.currentDay += 1
            advancedDays += 1
            growPopulations(in: &state, random: &random)

            if state.currentDay % 30 == 0 {
                shiftCultures(in: &state, random: &random)
                LanguageRegionEngine.update(in: &state)
            }
            if state.currentDay % 90 == 0 {
                discover(in: &state, random: &random)
                formTribes(in: &state)
            }
            if state.currentDay % 120 == 0 {
                migrate(in: &state, random: &random)
            }
            if state.currentDay % 365 == 0 {
                recordAnnualGrowth(in: &state, startingPopulation: startingPopulation)
            }
            _ = ScriptedContentRuntime.processDueEvents(in: &state)
        }

        state.randomState = random.state
        return SimulationReport(
            daysAdvanced: advancedDays,
            startingPopulation: startingPopulation,
            endingPopulation: state.totalPopulation,
            newEvents: Array(state.events.dropFirst(startingEventCount)),
            pausedForDecision: state.isPausedForDecision
        )
    }

    @discardableResult
    public static func step(_ state: inout WorldState, speed: SimulationSpeed) -> SimulationReport {
        advance(&state, by: speed.daysPerStep)
    }

    private static func growPopulations(in state: inout WorldState, random: inout SeededRandom) {
        for index in state.populationGroups.indices {
            let cellID = state.populationGroups[index].cellID
            guard state.cells.indices.contains(cellID) else { continue }
            let capacity = state.carryingCapacity(at: cellID)
            let population = state.populationGroups[index].population
            let pressure = capacity > 0 ? population / capacity : 2
            let cell = state.cells[cellID]
            let climateStress = (abs(cell.temperature - 18) / 75).clamped(to: 0 ... 0.7)
            let reserveTarget = (cell.fertility + min(1, cell.rainfall / 1_800)) / 2
            state.populationGroups[index].foodReserve += (reserveTarget - state.populationGroups[index].foodReserve) * 0.015

            let environmentalRate = 0.00022 + cell.fertility * 0.00018 - climateStress * 0.00015
            let logisticRate = environmentalRate * (1 - pressure)
            let variability = random.nextDouble(in: -0.000035 ... 0.000035)
            let change = population * (logisticRate + variability)
            state.populationGroups[index].population = max(1, population + change)
            state.populationGroups[index].settledDays += 1
        }
    }

    private static func shiftCultures(in state: inout WorldState, random: inout SeededRandom) {
        for index in state.cultures.indices {
            var traits = state.cultures[index].traits
            let population = state.populationGroups
                .filter { $0.cultureID == state.cultures[index].id }
                .reduce(0) { $0 + $1.population }
            let scale = min(1, log10(max(10, population)) / 5)
            traits.cohesion += random.nextDouble(in: -0.015 ... 0.015) * (1 - traits.isolation * 0.3)
            traits.curiosity += random.nextDouble(in: -0.01 ... 0.014) * scale
            traits.mobility += random.nextDouble(in: -0.012 ... 0.012)
            traits.authority += (traits.cohesion - 0.5) * 0.004 + random.nextDouble(in: -0.006 ... 0.006)
            traits.aggression += random.nextDouble(in: -0.008 ... 0.008)
            traits.isolation += random.nextDouble(in: -0.008 ... 0.008) - traits.mobility * 0.001
            traits.clamp()
            state.cultures[index].traits = traits
        }

        if !state.cultures.isEmpty {
            let event = WorldEvent(
                id: state.makeID("event"),
                day: state.currentDay,
                kind: .culturalShift,
                summary: "Cultural values continued to evolve across the world."
            )
            state.events.append(event)
        }
    }

    private static func discover(in state: inout WorldState, random: inout SeededRandom) {
        for cultureIndex in state.cultures.indices {
            let cultureID = state.cultures[cultureIndex].id
            let groups = state.populationGroups.filter { $0.cultureID == cultureID }
            let population = groups.reduce(0) { $0 + $1.population }
            guard population >= 300 else { continue }

            var candidates = [String]()
            if !state.cultures[cultureIndex].discoveries.contains("tribalism"), population >= 500 {
                candidates.append("tribalism")
            }
            let hasFertileLand = groups.contains { state.cells[$0.cellID].fertility > 0.5 }
            if hasFertileLand,
               !state.cultures[cultureIndex].discoveries.contains("plant_cultivation"),
               state.cultures[cultureIndex].traits.curiosity > 0.42
            {
                candidates.append("plant_cultivation")
            }
            let hasCoastalGroup = groups.contains { group in
                state.neighboringCellIDs(of: group.cellID).contains { !state.cells[$0].isLand }
            }
            if hasCoastalGroup,
               !state.cultures[cultureIndex].discoveries.contains("boat_making"),
               state.cultures[cultureIndex].traits.curiosity > 0.48
            {
                candidates.append("boat_making")
            }
            guard !candidates.isEmpty else { continue }

            let discovery = candidates[random.nextInt(upperBound: candidates.count)]
            state.cultures[cultureIndex].discoveries.insert(discovery)
            let readableName = discovery.replacingOccurrences(of: "_", with: " ")
            let event = WorldEvent(
                id: state.makeID("event"),
                day: state.currentDay,
                kind: .discovery,
                subjectID: cultureID,
                cellID: groups.first?.cellID,
                summary: "The \(state.cultures[cultureIndex].name) people discovered \(readableName)."
            )
            state.events.append(event)
            state.messages.append(
                WorldMessage(
                    id: state.makeID("message"),
                    day: state.currentDay,
                    severity: .notable,
                    title: "New discovery",
                    body: event.summary,
                    relatedEventID: event.id
                )
            )
        }
    }

    private static func formTribes(in state: inout WorldState) {
        let eligibleGroupIDs = state.populationGroups.compactMap { group -> String? in
            guard group.factionID == nil, group.population >= 350 else { return nil }
            let culture = state.cultures.first { $0.id == group.cultureID }
            return culture?.discoveries.contains("tribalism") == true ? group.id : nil
        }

        for groupID in eligibleGroupIDs {
            guard let groupIndex = state.populationGroups.firstIndex(where: { $0.id == groupID }) else { continue }
            let group = state.populationGroups[groupIndex]
            guard let culture = state.cultures.first(where: { $0.id == group.cultureID }) else { continue }
            let factionID = state.makeID("faction")
            let polityID = state.makeID("polity")
            let factionName = "\(culture.name) Hearth"
            let polityName = "\(culture.name) Tribe"
            state.factions.append(
                Faction(
                    id: factionID,
                    name: factionName,
                    cultureID: culture.id,
                    polityID: polityID
                )
            )
            state.polities.append(
                Polity(
                    id: polityID,
                    name: polityName,
                    dominantFactionID: factionID,
                    factionIDs: [factionID],
                    territoryCellIDs: [group.cellID],
                    foundedDay: state.currentDay
                )
            )
            state.populationGroups[groupIndex].factionID = factionID

            let event = WorldEvent(
                id: state.makeID("event"),
                day: state.currentDay,
                kind: .tribeFormed,
                subjectID: polityID,
                cellID: group.cellID,
                summary: "The \(polityName) formed under the \(factionName)."
            )
            state.events.append(event)
            state.messages.append(
                WorldMessage(
                    id: state.makeID("message"),
                    day: state.currentDay,
                    severity: .notable,
                    title: "A tribe forms",
                    body: event.summary,
                    relatedEventID: event.id
                )
            )
            ScriptedContentRuntime.scheduleSpawnContent(forFactionID: factionID, in: &state)
        }
    }

    private static func migrate(in state: inout WorldState, random: inout SeededRandom) {
        let sourceIDs = state.populationGroups.map(\.id)
        for sourceID in sourceIDs {
            guard let sourceIndex = state.populationGroups.firstIndex(where: { $0.id == sourceID }) else { continue }
            let source = state.populationGroups[sourceIndex]
            guard let culture = state.cultures.first(where: { $0.id == source.cultureID }) else { continue }
            let capacity = state.carryingCapacity(at: source.cellID)
            let pressure = source.population / max(1, capacity)
            let migrationFraction = (0.012 + max(0, pressure - 0.65) * 0.18) * (0.5 + culture.traits.mobility)
            let migrants = floor(source.population * migrationFraction)
            guard migrants >= 20, source.population - migrants >= 40 else { continue }

            let occupiedByCell = Dictionary(grouping: state.populationGroups, by: \.cellID)
            let destinations = state.neighboringCellIDs(of: source.cellID).filter { state.cells[$0].isLand }
            guard let destination = destinations.max(by: { lhs, rhs in
                destinationScore(lhs, occupiedByCell: occupiedByCell, state: state)
                    < destinationScore(rhs, occupiedByCell: occupiedByCell, state: state)
            }) else { continue }

            let sourceFactionID = source.factionID
            state.populationGroups[sourceIndex].population -= migrants
            if let targetIndex = state.populationGroups.firstIndex(where: {
                $0.cellID == destination && $0.cultureID == source.cultureID && $0.factionID == sourceFactionID
            }) {
                state.populationGroups[targetIndex].population += migrants
            } else {
                state.populationGroups.append(
                    PopulationGroup(
                        id: state.makeID("group"),
                        cellID: destination,
                        population: migrants,
                        cultureID: source.cultureID,
                        factionID: sourceFactionID,
                        foodReserve: state.cells[destination].fertility
                    )
                )
            }

            if let factionID = sourceFactionID,
               let faction = state.factions.first(where: { $0.id == factionID }),
               let polityID = faction.polityID,
               let polityIndex = state.polities.firstIndex(where: { $0.id == polityID })
            {
                state.polities[polityIndex].territoryCellIDs.insert(destination)
            }

            _ = random.next()
            let event = WorldEvent(
                id: state.makeID("event"),
                day: state.currentDay,
                kind: .migration,
                subjectID: source.id,
                cellID: destination,
                summary: "\(Int(migrants)) \(culture.name) people migrated to a neighboring region."
            )
            state.events.append(event)
        }
    }

    private static func destinationScore(
        _ cellID: Int,
        occupiedByCell: [Int: [PopulationGroup]],
        state: WorldState
    ) -> Double {
        let population = occupiedByCell[cellID, default: []].reduce(0) { $0 + $1.population }
        return state.carryingCapacity(at: cellID) - population * 1.4 + state.cells[cellID].accessibility * 500
    }

    private static func recordAnnualGrowth(in state: inout WorldState, startingPopulation: Double) {
        let change = state.totalPopulation - startingPopulation
        let direction = change >= 0 ? "grew" : "declined"
        state.events.append(
            WorldEvent(
                id: state.makeID("event"),
                day: state.currentDay,
                kind: .populationGrowth,
                summary: "The world's population \(direction) by \(Int(abs(change))) people."
            )
        )
    }
}
