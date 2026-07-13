import Foundation

enum BaseEventHandlers {
    static func handle(_ event: ScheduledContentEvent, in state: inout WorldState) throws -> [String] {
        switch event.definitionID {
        case "gain_boat_making_discovery",
             "gain_keels_discovery",
             "gain_plant_cultivation_discovery",
             "gain_rudders_discovery",
             "gain_sailing_discovery",
             "gain_slash_and_burn_discovery",
             "gain_terraced_irrigation_discovery",
             "gain_tribalism_discovery":
            return try handleDiscoveryGain(event, in: &state)

        case "lose_boat_making_discovery",
             "lose_keels_discovery",
             "lose_plant_cultivation_discovery",
             "lose_rudders_discovery",
             "lose_sailing_discovery",
             "lose_slash_and_burn_discovery",
             "lose_terraced_irrigation_discovery",
             "lose_tribalism_discovery":
            return try handleDiscoveryLoss(event, in: &state)

        case "clan_collapse":
            guard let faction = factionTarget(event, in: state) else {
                throw ScriptedContentError.targetNotFound(event.target)
            }
            if faction.influence <= 0.05 || event.parameters["force"] == "true" {
                return [try request("clan_collapse", target: event.target, parameters: event.parameters, in: &state)]
            }
            return []

        case "clan_decide_form_new_tribe":
            guard factionTarget(event, in: state) != nil else {
                throw ScriptedContentError.targetNotFound(event.target)
            }
            let availability = GuidedFactionActionEngine.availability(
                of: .formNewTribe,
                for: event.target.id,
                in: state
            )
            guard availability.isAvailable || event.parameters["force"] == "true" else { return [] }
            return [try request(
                "clan_decide_form_new_tribe",
                target: event.target,
                parameters: event.parameters,
                in: &state
            )]

        case "clan_decide_performing_influence_demand":
            guard factionTarget(event, in: state) != nil else {
                throw ScriptedContentError.targetNotFound(event.target)
            }
            let availability = GuidedFactionActionEngine.availability(
                of: .performInfluenceDemand,
                for: event.target.id,
                in: state
            )
            guard availability.isAvailable || event.parameters["force"] == "true" else { return [] }
            return [try request(
                "clan_decide_performing_influence_demand",
                target: event.target,
                parameters: event.parameters,
                in: &state
            )]

        case "clan_decide_split":
            guard let group = groupTarget(event, in: state), let factionID = group.factionID else { return [] }
            var parameters = event.parameters
            parameters["groupID"] = group.id
            return [try request(
                "clan_decide_split",
                target: ContentTarget(kind: .faction, id: factionID),
                parameters: parameters,
                in: &state
            )]

        case "clan_migration":
            guard factionTarget(event, in: state) != nil else {
                throw ScriptedContentError.targetNotFound(event.target)
            }
            return [try request("clan_migration", target: event.target, parameters: event.parameters, in: &state)]

        case "expand_toward_region":
            let availability = GuidedFactionActionEngine.availability(
                of: .expandTowardRegion,
                for: event.target.id,
                in: state
            )
            guard availability.isAvailable else { return [] }
            var parameters = event.parameters
            parameters["cellID"] = String(availability.validCellIDs[0])
            return [try request(
                "tribe_decide_expand_toward_region",
                target: event.target,
                parameters: parameters,
                in: &state
            )]

        case "improve_relationship_with_neighbors_clan":
            let availability = GuidedFactionActionEngine.availability(
                of: .improveNeighborRelationship,
                for: event.target.id,
                in: state
            )
            guard availability.isAvailable else { return [] }
            var parameters = event.parameters
            parameters["contactFactionID"] = availability.validFactionIDs[0]
            return [try request(
                "improve_relationship_with_neighbors_clan",
                target: event.target,
                parameters: parameters,
                in: &state
            )]

        case "tribe_invites_clan_join":
            let availability = GuidedFactionActionEngine.availability(
                of: .inviteClanToJoin,
                for: event.target.id,
                in: state
            )
            guard availability.isAvailable else { return [] }
            var parameters = event.parameters
            parameters["contactFactionID"] = availability.validFactionIDs[0]
            return [try request(
                "tribe_invites_clan_join",
                target: event.target,
                parameters: parameters,
                in: &state
            )]

        default:
            throw ScriptedContentError.unknownEventDefinition(event.definitionID)
        }
    }

    private static func handleDiscoveryGain(
        _ event: ScheduledContentEvent,
        in state: inout WorldState
    ) throws -> [String] {
        guard let group = groupTarget(event, in: state),
              let cultureIndex = state.cultures.firstIndex(where: { $0.id == group.cultureID })
        else {
            throw ScriptedContentError.targetNotFound(event.target)
        }
        let discovery = event.definitionID
            .replacingOccurrences(of: "gain_", with: "")
            .replacingOccurrences(of: "_discovery", with: "")
        guard shouldGain(discovery, group: group, cultureIndex: cultureIndex, state: state)
                || event.parameters["force"] == "true"
        else {
            _ = try? ScriptedContentRuntime.schedule(
                eventID: event.definitionID,
                target: event.target,
                dueDay: state.currentDay + 365,
                parameters: event.parameters,
                in: &state
            )
            return []
        }
        guard state.cultures[cultureIndex].discoveries.insert(discovery).inserted else { return [] }
        emit(
            title: "Discovery",
            summary: "The \(state.cultures[cultureIndex].name) people gained \(readable(discovery)).",
            subjectID: group.id,
            cellID: group.cellID,
            in: &state
        )
        _ = try? ScriptedContentRuntime.schedule(
            eventID: "lose_\(discovery)_discovery",
            target: event.target,
            dueDay: state.currentDay + 3_650,
            in: &state
        )
        return []
    }

    private static func handleDiscoveryLoss(
        _ event: ScheduledContentEvent,
        in state: inout WorldState
    ) throws -> [String] {
        guard let group = groupTarget(event, in: state),
              let cultureIndex = state.cultures.firstIndex(where: { $0.id == group.cultureID })
        else {
            throw ScriptedContentError.targetNotFound(event.target)
        }
        let discovery = event.definitionID
            .replacingOccurrences(of: "lose_", with: "")
            .replacingOccurrences(of: "_discovery", with: "")
        guard state.cultures[cultureIndex].discoveries.contains(discovery) else { return [] }
        let population = state.populationGroups
            .filter { $0.cultureID == group.cultureID }
            .reduce(0) { $0 + $1.population }
        let shouldLose = event.parameters["force"] == "true" || population < 80
        guard shouldLose else { return [] }
        state.cultures[cultureIndex].discoveries.remove(discovery)
        emit(
            title: "Knowledge lost",
            summary: "The \(state.cultures[cultureIndex].name) people lost \(readable(discovery)).",
            subjectID: group.id,
            cellID: group.cellID,
            in: &state
        )
        return []
    }

    private static func shouldGain(
        _ discovery: String,
        group: PopulationGroup,
        cultureIndex: Int,
        state: WorldState
    ) -> Bool {
        let culture = state.cultures[cultureIndex]
        guard !culture.discoveries.contains(discovery), state.cells.indices.contains(group.cellID) else { return false }
        let cell = state.cells[group.cellID]
        let coastal = state.neighboringCellIDs(of: group.cellID).contains { !state.cells[$0].isLand }
        switch discovery {
        case "tribalism": return group.population >= 450
        case "plant_cultivation": return cell.fertility >= 0.45 && culture.traits.curiosity >= 0.4
        case "slash_and_burn": return [.forest, .rainforest, .taiga].contains(cell.biome)
        case "terraced_irrigation": return cell.altitude > 800 && cell.fertility > 0.3
        case "boat_making": return coastal && [.forest, .rainforest, .taiga].contains(cell.biome)
        case "rudders": return culture.discoveries.contains("boat_making")
        case "sailing": return culture.discoveries.contains("rudders") && coastal
        case "keels": return culture.discoveries.contains("sailing")
        default: return false
        }
    }

    private static func request(
        _ definitionID: String,
        target: ContentTarget,
        parameters: [String: String],
        in state: inout WorldState
    ) throws -> String {
        try ScriptedContentRuntime.requestDecision(
            definitionID: definitionID,
            target: target,
            parameters: parameters,
            in: &state
        ).id
    }

    private static func groupTarget(_ event: ScheduledContentEvent, in state: WorldState) -> PopulationGroup? {
        guard event.target.kind == .group else { return nil }
        return state.populationGroups.first { $0.id == event.target.id }
    }

    private static func factionTarget(_ event: ScheduledContentEvent, in state: WorldState) -> Faction? {
        guard event.target.kind == .faction else { return nil }
        return state.factions.first { $0.id == event.target.id }
    }

    private static func emit(
        title: String,
        summary: String,
        subjectID: String,
        cellID: Int?,
        in state: inout WorldState
    ) {
        let eventID = state.makeID("event")
        state.events.append(
            WorldEvent(
                id: eventID,
                day: state.currentDay,
                kind: .scriptedEvent,
                subjectID: subjectID,
                cellID: cellID,
                summary: summary
            )
        )
        state.messages.append(
            WorldMessage(
                id: state.makeID("message"),
                day: state.currentDay,
                severity: .notable,
                title: title,
                body: summary,
                relatedEventID: eventID
            )
        )
    }

    private static func readable(_ id: String) -> String {
        id.replacingOccurrences(of: "_", with: " ")
    }
}
