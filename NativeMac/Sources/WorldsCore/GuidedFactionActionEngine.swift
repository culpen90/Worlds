import Foundation

public enum GuidedFactionAction: String, Codable, CaseIterable, Identifiable, Sendable {
    case expandTowardRegion = "expand_toward_region"
    case performInfluenceDemand = "perform_influence_demand"
    case formNewTribe = "form_new_tribe"
    case improveNeighborRelationship = "improve_relationship_with_neighbors_clan"
    case inviteClanToJoin = "invite_clan_join"

    public var id: String { rawValue }
}

public struct GuidedActionSelection: Codable, Equatable, Sendable {
    public var cellID: Int?
    public var factionID: String?

    public init(cellID: Int? = nil, factionID: String? = nil) {
        self.cellID = cellID
        self.factionID = factionID
    }
}

public struct GuidedActionAvailability: Codable, Equatable, Sendable {
    public let action: GuidedFactionAction
    public let factionID: String
    public let isAvailable: Bool
    public let reasons: [String]
    public let validCellIDs: [Int]
    public let validFactionIDs: [String]

    public init(
        action: GuidedFactionAction,
        factionID: String,
        reasons: [String],
        validCellIDs: [Int] = [],
        validFactionIDs: [String] = []
    ) {
        self.action = action
        self.factionID = factionID
        isAvailable = reasons.isEmpty
        self.reasons = reasons
        self.validCellIDs = validCellIDs
        self.validFactionIDs = validFactionIDs
    }
}

public struct GuidedActionOutcome: Codable, Equatable, Sendable {
    public let action: GuidedFactionAction
    public let succeeded: Bool
    public let accepted: Bool
    public let summary: String
    public let eventID: String

    public init(
        action: GuidedFactionAction,
        succeeded: Bool,
        accepted: Bool,
        summary: String,
        eventID: String
    ) {
        self.action = action
        self.succeeded = succeeded
        self.accepted = accepted
        self.summary = summary
        self.eventID = eventID
    }
}

public enum GuidedActionError: Error, Equatable, Sendable {
    case unavailable([String])
    case invalidCellSelection(Int?)
    case invalidFactionSelection(String?)
    case inconsistentWorldState(String)
}

public enum GuidedFactionActionEngine {
    public static func availability(
        of action: GuidedFactionAction,
        for factionID: String,
        in state: WorldState
    ) -> GuidedActionAvailability {
        guard let faction = state.factions.first(where: { $0.id == factionID }) else {
            return GuidedActionAvailability(
                action: action,
                factionID: factionID,
                reasons: ["Faction \(factionID) does not exist."]
            )
        }
        guard let polityID = faction.polityID,
              let polity = state.polities.first(where: { $0.id == polityID })
        else {
            return GuidedActionAvailability(
                action: action,
                factionID: factionID,
                reasons: ["The faction does not belong to a polity."]
            )
        }

        var reasons = [String]()
        if polity.kind != .tribe {
            reasons.append("This action is currently available only to tribal polities.")
        }
        let isDominant = polity.dominantFactionID == factionID
        var cells = [Int]()
        var factions = [String]()

        switch action {
        case .expandTowardRegion:
            if !isDominant { reasons.append("Only the dominant clan can expand tribal territory.") }
            cells = expansionCandidates(for: polity, in: state)
            if cells.isEmpty { reasons.append("The tribe has no accessible neighboring land to expand into.") }

        case .performInfluenceDemand:
            if isDominant { reasons.append("The dominant clan cannot demand influence from itself.") }
            if polity.factionIDs.count < 2 { reasons.append("There is no dominant clan from which to demand influence.") }

        case .formNewTribe:
            if isDominant { reasons.append("The dominant clan must remain with its current tribe.") }
            let relationship = relationshipValue(factionID, polity.dominantFactionID, in: state)
            if relationship >= 0.4 {
                reasons.append("Relationship with the dominant clan must be below 0.4 (currently \(format(relationship))).")
            }
            let cohesion = culture(for: faction, in: state)?.traits.cohesion ?? 1
            if cohesion >= 0.5 {
                reasons.append("Cohesion must be below 0.5 (currently \(format(cohesion))).")
            }

        case .improveNeighborRelationship, .inviteClanToJoin:
            if !isDominant { reasons.append("Only the dominant clan can negotiate with neighboring tribes.") }
            factions = contactFactionIDs(for: polity, excluding: factionID, in: state)
            if factions.isEmpty { reasons.append("No neighboring clan is currently in contact with this tribe.") }
        }

        return GuidedActionAvailability(
            action: action,
            factionID: factionID,
            reasons: reasons,
            validCellIDs: cells,
            validFactionIDs: factions
        )
    }

    @discardableResult
    public static func perform(
        _ action: GuidedFactionAction,
        for factionID: String,
        selection: GuidedActionSelection = GuidedActionSelection(),
        in state: inout WorldState
    ) throws -> GuidedActionOutcome {
        let availability = availability(of: action, for: factionID, in: state)
        guard availability.isAvailable else { throw GuidedActionError.unavailable(availability.reasons) }
        guard let factionIndex = state.factions.firstIndex(where: { $0.id == factionID }),
              let polityID = state.factions[factionIndex].polityID,
              let polityIndex = state.polities.firstIndex(where: { $0.id == polityID })
        else {
            throw GuidedActionError.inconsistentWorldState("The guided faction's polity is missing.")
        }

        let accepted: Bool
        let summary: String
        var eventCellID: Int?
        var random = SeededRandom(seed: state.randomState)

        switch action {
        case .expandTowardRegion:
            let cellID = selection.cellID ?? bestExpansionCell(availability.validCellIDs, in: state)
            guard let cellID, availability.validCellIDs.contains(cellID) else {
                throw GuidedActionError.invalidCellSelection(selection.cellID)
            }
            state.polities[polityIndex].territoryCellIDs.insert(cellID)
            accepted = true
            eventCellID = cellID
            summary = "\(state.polities[polityIndex].name) expanded into cell \(cellID)."

        case .performInfluenceDemand:
            let dominantID = state.polities[polityIndex].dominantFactionID
            guard let dominantIndex = state.factions.firstIndex(where: { $0.id == dominantID }) else {
                throw GuidedActionError.inconsistentWorldState("The dominant faction is missing.")
            }
            let relationship = relationshipValue(factionID, dominantID, in: state)
            let aggression = culture(for: state.factions[factionIndex], in: state)?.traits.aggression ?? 0.5
            let influenceShare = state.factions[factionIndex].influence
                / max(0.001, state.factions[factionIndex].influence + state.factions[dominantIndex].influence)
            let chance = (0.18 + influenceShare * 0.52 + aggression * 0.18 + relationship * 0.12)
                .clamped(to: 0.08 ... 0.92)
            accepted = random.nextUnitDouble() < chance
            if accepted {
                let transfer = min(state.factions[dominantIndex].influence * 0.18, 0.2)
                state.factions[dominantIndex].influence -= transfer
                state.factions[factionIndex].influence += transfer
                if state.factions[factionIndex].influence > state.factions[dominantIndex].influence {
                    state.polities[polityIndex].dominantFactionID = factionID
                }
                setRelationship(relationship + 0.03, between: factionID, and: dominantID, in: &state)
                summary = "\(state.factions[dominantIndex].name) yielded influence to \(state.factions[factionIndex].name)."
            } else {
                setRelationship(relationship - 0.1, between: factionID, and: dominantID, in: &state)
                summary = "\(state.factions[dominantIndex].name) rejected \(state.factions[factionIndex].name)'s influence demand."
            }

        case .formNewTribe:
            let oldPolityID = state.polities[polityIndex].id
            let newPolityID = state.makeID("polity")
            var territory = Set(state.populationGroups.filter { $0.factionID == factionID }.map(\.cellID))
            if territory.isEmpty, let fallback = state.polities[polityIndex].territoryCellIDs.sorted().first {
                territory.insert(fallback)
            }
            state.polities[polityIndex].factionIDs.remove(factionID)
            state.polities[polityIndex].territoryCellIDs.subtract(territory)
            state.factions[factionIndex].polityID = newPolityID
            state.polities.append(
                Polity(
                    id: newPolityID,
                    name: "\(state.factions[factionIndex].name) Tribe",
                    dominantFactionID: factionID,
                    factionIDs: [factionID],
                    territoryCellIDs: territory,
                    foundedDay: state.currentDay
                )
            )
            accepted = true
            eventCellID = territory.sorted().first
            summary = "\(state.factions[factionIndex].name) left \(oldPolityID) and formed a new tribe."

        case .improveNeighborRelationship:
            let targetID = selection.factionID ?? availability.validFactionIDs.sorted().first
            guard let targetID, availability.validFactionIDs.contains(targetID),
                  let target = state.factions.first(where: { $0.id == targetID })
            else {
                throw GuidedActionError.invalidFactionSelection(selection.factionID)
            }
            let relationship = relationshipValue(factionID, targetID, in: state)
            let targetCulture = culture(for: target, in: state)
            let chance = (0.62 + relationship * 0.25
                - (targetCulture?.traits.isolation ?? 0.5) * 0.2
                - (targetCulture?.traits.aggression ?? 0.5) * 0.08).clamped(to: 0.15 ... 0.9)
            accepted = random.nextUnitDouble() < chance
            let delta = accepted ? 0.16 : -0.035
            setRelationship(relationship + delta, between: factionID, and: targetID, in: &state)
            summary = accepted
                ? "\(target.name) welcomed an effort to improve relations."
                : "\(target.name) rejected an effort to improve relations."

        case .inviteClanToJoin:
            let targetID = selection.factionID ?? availability.validFactionIDs.sorted().first
            guard let targetID, availability.validFactionIDs.contains(targetID),
                  let targetIndex = state.factions.firstIndex(where: { $0.id == targetID }),
                  let sourcePolityID = state.factions[targetIndex].polityID,
                  let sourcePolityIndex = state.polities.firstIndex(where: { $0.id == sourcePolityID })
            else {
                throw GuidedActionError.invalidFactionSelection(selection.factionID)
            }
            let relationship = relationshipValue(factionID, targetID, in: state)
            let targetCulture = culture(for: state.factions[targetIndex], in: state)
            let targetName = state.factions[targetIndex].name
            let receivingPolityName = state.polities[polityIndex].name
            let chance = (0.34 + relationship * 0.42
                + (targetCulture?.traits.cohesion ?? 0.5) * 0.08
                - (targetCulture?.traits.isolation ?? 0.5) * 0.24).clamped(to: 0.08 ... 0.86)
            accepted = random.nextUnitDouble() < chance
            if accepted {
                state.polities[sourcePolityIndex].factionIDs.remove(targetID)
                state.polities[polityIndex].factionIDs.insert(targetID)
                state.factions[targetIndex].polityID = polityID
                let transferredCells = Set(state.populationGroups.filter { $0.factionID == targetID }.map(\.cellID))
                state.polities[sourcePolityIndex].territoryCellIDs.subtract(transferredCells)
                state.polities[polityIndex].territoryCellIDs.formUnion(transferredCells)
                if state.polities[sourcePolityIndex].dominantFactionID == targetID {
                    state.polities[sourcePolityIndex].dominantFactionID =
                        state.polities[sourcePolityIndex].factionIDs.sorted().first ?? ""
                }
                if state.polities[sourcePolityIndex].factionIDs.isEmpty {
                    state.polities.remove(at: sourcePolityIndex)
                }
                summary = "\(targetName) accepted the invitation to join \(receivingPolityName)."
            } else {
                setRelationship(relationship - 0.08, between: factionID, and: targetID, in: &state)
                summary = "\(targetName) declined the invitation to join \(receivingPolityName)."
            }
        }

        state.randomState = random.state
        let eventID = state.makeID("event")
        let event = WorldEvent(
            id: eventID,
            day: state.currentDay,
            kind: .guidedAction,
            subjectID: factionID,
            cellID: eventCellID,
            summary: summary
        )
        state.events.append(event)
        state.messages.append(
            WorldMessage(
                id: state.makeID("message"),
                day: state.currentDay,
                severity: accepted ? .notable : .information,
                title: actionTitle(action),
                body: summary,
                relatedEventID: eventID
            )
        )
        return GuidedActionOutcome(
            action: action,
            succeeded: true,
            accepted: accepted,
            summary: summary,
            eventID: eventID
        )
    }

    private static func expansionCandidates(for polity: Polity, in state: WorldState) -> [Int] {
        let claimedByOthers = Set(
            state.polities
                .filter { $0.id != polity.id }
                .flatMap(\.territoryCellIDs)
        )
        return Set(polity.territoryCellIDs.flatMap { state.neighboringCellIDs(of: $0) })
            .subtracting(polity.territoryCellIDs)
            .subtracting(claimedByOthers)
            .filter { state.cells.indices.contains($0) && state.cells[$0].isLand }
            .sorted()
    }

    private static func bestExpansionCell(_ candidates: [Int], in state: WorldState) -> Int? {
        candidates.max { lhs, rhs in
            let lhsScore = state.cells[lhs].fertility * 0.7 + state.cells[lhs].accessibility * 0.3
            let rhsScore = state.cells[rhs].fertility * 0.7 + state.cells[rhs].accessibility * 0.3
            return lhsScore == rhsScore ? lhs > rhs : lhsScore < rhsScore
        }
    }

    private static func contactFactionIDs(
        for polity: Polity,
        excluding factionID: String,
        in state: WorldState
    ) -> [String] {
        var contactedPolityIDs = Set<String>()
        var polityAtCell = [Int: String]()
        for candidate in state.polities {
            for cellID in candidate.territoryCellIDs { polityAtCell[cellID] = candidate.id }
        }
        for cellID in polity.territoryCellIDs {
            for neighbor in state.neighboringCellIDs(of: cellID) {
                if let otherID = polityAtCell[neighbor], otherID != polity.id {
                    contactedPolityIDs.insert(otherID)
                }
            }
        }
        if let faction = state.factions.first(where: { $0.id == factionID }) {
            for relatedID in faction.relationships.keys {
                if let relatedPolity = state.factions.first(where: { $0.id == relatedID })?.polityID,
                   relatedPolity != polity.id
                {
                    contactedPolityIDs.insert(relatedPolity)
                }
            }
        }
        return state.factions
            .filter { candidate in
                candidate.id != factionID
                    && candidate.polityID.map(contactedPolityIDs.contains) == true
            }
            .map(\.id)
            .sorted()
    }

    private static func culture(for faction: Faction, in state: WorldState) -> Culture? {
        state.cultures.first { $0.id == faction.cultureID }
    }

    private static func relationshipValue(_ lhs: String, _ rhs: String, in state: WorldState) -> Double {
        let left = state.factions.first(where: { $0.id == lhs })?.relationships[rhs]
        let right = state.factions.first(where: { $0.id == rhs })?.relationships[lhs]
        if let left, let right { return (left + right) / 2 }
        return left ?? right ?? 0.5
    }

    private static func setRelationship(
        _ value: Double,
        between lhs: String,
        and rhs: String,
        in state: inout WorldState
    ) {
        let value = value.clamped(to: 0 ... 1)
        if let index = state.factions.firstIndex(where: { $0.id == lhs }) {
            state.factions[index].relationships[rhs] = value
        }
        if let index = state.factions.firstIndex(where: { $0.id == rhs }) {
            state.factions[index].relationships[lhs] = value
        }
    }

    private static func actionTitle(_ action: GuidedFactionAction) -> String {
        switch action {
        case .expandTowardRegion: "Territory expanded"
        case .performInfluenceDemand: "Influence demand"
        case .formNewTribe: "New tribe"
        case .improveNeighborRelationship: "Diplomatic outreach"
        case .inviteClanToJoin: "Clan invitation"
        }
    }

    private static func format(_ value: Double) -> String {
        String(format: "%.2f", value)
    }
}
