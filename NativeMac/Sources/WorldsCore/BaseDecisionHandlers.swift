import Foundation

enum BaseDecisionHandlers {
    static func makeRequest(
        definitionID: String,
        target: ContentTarget,
        parameters: [String: String],
        in state: inout WorldState
    ) throws -> PendingDecisionRequest {
        let options: [PendingDecisionOption]
        let title: String
        let body: String
        let acknowledgementOnly: Bool

        switch definitionID {
        case "clan_accepted_attempt_foster_relationship":
            (title, body, options, acknowledgementOnly) = acknowledgement(
                "Relationship improved",
                "The neighboring clan accepted the diplomatic approach."
            )
        case "clan_accepted_join_tribe_offer":
            (title, body, options, acknowledgementOnly) = acknowledgement(
                "Clan joined tribe",
                "The invited clan accepted its place in the tribe."
            )
        case "clan_collapse":
            (title, body, options, acknowledgementOnly) = acknowledgement(
                "Clan collapse",
                "This clan has too little influence to maintain its integrity."
            )
        case "clan_decide_form_new_tribe":
            title = "Form a new tribe?"
            body = "Relations and cohesion are low enough for this clan to leave its current tribe."
            options = standardOptions(["make_attempt", "dont_split"])
            acknowledgementOnly = false
        case "clan_decide_performing_influence_demand":
            title = "Demand influence?"
            body = "The clan may demand a greater share of influence from the dominant clan."
            options = standardOptions(["make_demand", "dont_make_demand", "cant_make_demand"])
            acknowledgementOnly = false
        case "clan_decide_split":
            title = "A clan is splitting"
            body = "A distant group wants to form a new clan."
            options = standardOptions(["option_allow_split", "option_prevent_split", "option_cant_prevent_split"])
            acknowledgementOnly = false
        case "clan_leaves_tribe_for_another":
            (title, body, options, acknowledgementOnly) = acknowledgement(
                "Clan changes tribes",
                "A clan has left its former tribe to join another."
            )
        case "clan_migration":
            title = "Clan migration"
            body = "The clan's home group is weakening and may move."
            options = standardOptions(["randomly_move_core", "select_new_core", "persist"])
            acknowledgementOnly = false
        case "clan_rejected_attempt_foster_relationship":
            (title, body, options, acknowledgementOnly) = acknowledgement(
                "Diplomatic attempt rejected",
                "The neighboring clan rejected the relationship-building attempt."
            )
        case "clan_rejected_join_tribe_offer":
            (title, body, options, acknowledgementOnly) = acknowledgement(
                "Invitation rejected",
                "The invited clan chose to remain in its current tribe."
            )
        case "faction_accede_demand":
            (title, body, options, acknowledgementOnly) = acknowledgement(
                "Influence demand accepted",
                "The dominant clan yielded part of its influence."
            )
        case "faction_decide_on_join_tribe_offer":
            title = "Join another tribe?"
            body = "A neighboring tribe has invited this clan to join."
            options = standardOptions([
                "reject_offer_not_dominant", "reject_offer_dominant",
                "accept_offer_not_dominant", "accept_offer_dominant"
            ])
            acknowledgementOnly = false
        case "faction_decide_on_relationship_fostering_attempt":
            title = "Diplomatic approach"
            body = "A neighboring clan wants to improve relations."
            options = standardOptions(["reject_attempt", "foster_relationship"])
            acknowledgementOnly = false
        case "faction_refuse_demand":
            (title, body, options, acknowledgementOnly) = acknowledgement(
                "Influence demand refused",
                "The dominant clan refused to yield influence."
            )
        case "improve_relationship_with_neighbors_clan":
            title = "Improve relations?"
            body = "The clan can reach out to a neighboring clan."
            options = standardOptions(["make_attempt", "dont_make_attempt"])
            acknowledgementOnly = false
        case "influence_demanded_from_clan":
            title = "Influence demanded"
            body = "Another clan is demanding a larger share of tribal influence."
            options = standardOptions(["reject_demand", "accept_demand", "cant_reject_demand"])
            acknowledgementOnly = false
        case "tribe_decide_expand_toward_region":
            title = "Expand tribal territory?"
            body = "A neighboring region is available for expansion."
            options = standardOptions(["option_allow_expansion", "option_prevent_expansion"])
            acknowledgementOnly = false
        case "tribe_invites_clan_join":
            title = "Invite neighboring clan?"
            body = "The tribe may invite a neighboring clan to join."
            options = standardOptions(["invite", "dont_invite"])
            acknowledgementOnly = false
        case "tribe_split_occurs":
            (title, body, options, acknowledgementOnly) = acknowledgement(
                "Tribe split",
                "A clan has left and formed a separate tribe."
            )
        default:
            throw ScriptedContentError.unknownDecisionDefinition(definitionID)
        }

        return PendingDecisionRequest(
            id: state.makeID("decision"),
            definitionID: definitionID,
            target: target,
            createdDay: state.currentDay,
            title: title,
            body: body,
            options: options,
            parameters: parameters,
            pausesSimulation: true,
            allowsCancellation: !acknowledgementOnly
        )
    }

    static func resolve(
        _ request: PendingDecisionRequest,
        optionID: String,
        in state: inout WorldState
    ) throws -> DecisionResolution {
        var generated = [String]()
        let summary: String

        switch request.definitionID {
        case "clan_accepted_attempt_foster_relationship",
             "clan_accepted_join_tribe_offer",
             "clan_leaves_tribe_for_another",
             "clan_rejected_attempt_foster_relationship",
             "clan_rejected_join_tribe_offer",
             "faction_accede_demand",
             "faction_refuse_demand",
             "tribe_split_occurs":
            summary = request.body

        case "clan_collapse":
            try collapseFaction(request.target.id, in: &state)
            summary = "The weakened clan collapsed and its groups became unaffiliated."

        case "clan_decide_form_new_tribe":
            if optionID == "make_attempt" {
                let outcome = try GuidedFactionActionEngine.perform(.formNewTribe, for: request.target.id, in: &state)
                generated.append(try enqueueAcknowledgement(
                    "tribe_split_occurs", target: request.target, parameters: [:], in: &state
                ))
                summary = outcome.summary
            } else {
                summary = "The clan remained in its current tribe."
            }

        case "clan_decide_performing_influence_demand":
            if optionID == "make_demand" {
                guard let faction = faction(request.target.id, in: state),
                      let polityID = faction.polityID,
                      let polity = state.polities.first(where: { $0.id == polityID })
                else { throw ScriptedContentError.targetNotFound(request.target) }
                generated.append(try enqueueAcknowledgement(
                    "influence_demanded_from_clan",
                    target: ContentTarget(kind: .faction, id: polity.dominantFactionID),
                    parameters: ["demanderFactionID": request.target.id],
                    in: &state
                ))
                summary = "The influence demand was delivered to the dominant clan."
            } else {
                summary = "The clan chose not to demand influence."
            }

        case "clan_decide_split":
            if optionID == "option_prevent_split" {
                adjustCulture(of: request.target.id, cohesion: 0.1, authority: -0.05, in: &state)
                summary = "The clan prevented the split, increasing cohesion at an authority cost."
            } else {
                let newFactionID = try splitFaction(
                    request.target.id,
                    groupID: request.parameters["groupID"],
                    in: &state
                )
                ScriptedContentRuntime.scheduleSpawnContent(forFactionID: newFactionID, in: &state)
                summary = "A new clan split away from \(request.target.id)."
            }

        case "clan_migration":
            if optionID == "persist" {
                adjustCulture(of: request.target.id, cohesion: 0.08, authority: 0, in: &state)
                summary = "The clan stayed and strengthened its cohesion."
            } else {
                let cellID = try migrateFactionCore(
                    request.target.id,
                    selectedCellID: request.parameters["cellID"].flatMap(Int.init),
                    in: &state
                )
                summary = "The clan moved its home group to cell \(cellID)."
            }

        case "faction_decide_on_join_tribe_offer":
            guard let inviterID = request.parameters["inviterFactionID"] else {
                throw ScriptedContentError.invalidParameters("inviterFactionID is required")
            }
            if optionID.hasPrefix("accept_offer") {
                try moveFaction(request.target.id, toPolityOf: inviterID, in: &state)
                generated.append(try enqueueAcknowledgement(
                    "clan_accepted_join_tribe_offer", target: request.target, parameters: [:], in: &state
                ))
                summary = "The clan accepted the invitation and joined the neighboring tribe."
            } else {
                generated.append(try enqueueAcknowledgement(
                    "clan_rejected_join_tribe_offer", target: request.target, parameters: [:], in: &state
                ))
                summary = "The clan rejected the invitation."
            }

        case "faction_decide_on_relationship_fostering_attempt":
            guard let initiatorID = request.parameters["initiatorFactionID"] else {
                throw ScriptedContentError.invalidParameters("initiatorFactionID is required")
            }
            if optionID == "foster_relationship" {
                changeRelationship(0.15, between: initiatorID, and: request.target.id, in: &state)
                generated.append(try enqueueAcknowledgement(
                    "clan_accepted_attempt_foster_relationship", target: request.target, parameters: [:], in: &state
                ))
                summary = "The clans improved their relationship."
            } else {
                changeRelationship(-0.04, between: initiatorID, and: request.target.id, in: &state)
                generated.append(try enqueueAcknowledgement(
                    "clan_rejected_attempt_foster_relationship", target: request.target, parameters: [:], in: &state
                ))
                summary = "The diplomatic approach was rejected."
            }

        case "improve_relationship_with_neighbors_clan":
            if optionID == "make_attempt" {
                guard let contactID = request.parameters["contactFactionID"] else {
                    throw ScriptedContentError.invalidParameters("contactFactionID is required")
                }
                generated.append(try enqueueAcknowledgement(
                    "faction_decide_on_relationship_fostering_attempt",
                    target: ContentTarget(kind: .faction, id: contactID),
                    parameters: ["initiatorFactionID": request.target.id],
                    in: &state
                ))
                summary = "A diplomatic approach was sent to the neighboring clan."
            } else {
                summary = "The clan chose not to pursue closer relations."
            }

        case "influence_demanded_from_clan":
            guard let demanderID = request.parameters["demanderFactionID"] else {
                throw ScriptedContentError.invalidParameters("demanderFactionID is required")
            }
            if optionID == "accept_demand" || optionID == "cant_reject_demand" {
                transferInfluence(from: request.target.id, to: demanderID, in: &state)
                generated.append(try enqueueAcknowledgement(
                    "faction_accede_demand",
                    target: ContentTarget(kind: .faction, id: demanderID),
                    parameters: [:],
                    in: &state
                ))
                summary = "The dominant clan yielded influence."
            } else {
                changeRelationship(-0.1, between: demanderID, and: request.target.id, in: &state)
                generated.append(try enqueueAcknowledgement(
                    "faction_refuse_demand",
                    target: ContentTarget(kind: .faction, id: demanderID),
                    parameters: [:],
                    in: &state
                ))
                summary = "The influence demand was refused."
            }

        case "tribe_decide_expand_toward_region":
            if optionID == "option_allow_expansion" {
                guard let cellID = request.parameters["cellID"].flatMap(Int.init) else {
                    throw ScriptedContentError.invalidParameters("cellID is required")
                }
                try expandPolity(of: request.target.id, into: cellID, in: &state)
                summary = "The tribe expanded into cell \(cellID)."
            } else {
                summary = "The tribe declined to expand."
            }

        case "tribe_invites_clan_join":
            if optionID == "invite" {
                guard let contactID = request.parameters["contactFactionID"] else {
                    throw ScriptedContentError.invalidParameters("contactFactionID is required")
                }
                generated.append(try enqueueAcknowledgement(
                    "faction_decide_on_join_tribe_offer",
                    target: ContentTarget(kind: .faction, id: contactID),
                    parameters: ["inviterFactionID": request.target.id],
                    in: &state
                ))
                summary = "The invitation was sent to the neighboring clan."
            } else {
                summary = "The tribe chose not to send an invitation."
            }

        default:
            throw ScriptedContentError.unknownDecisionDefinition(request.definitionID)
        }

        return DecisionResolution(
            decisionID: request.id,
            definitionID: request.definitionID,
            optionID: optionID,
            summary: summary,
            generatedDecisionIDs: generated
        )
    }

    private static func acknowledgement(
        _ title: String,
        _ body: String
    ) -> (String, String, [PendingDecisionOption], Bool) {
        (title, body, [PendingDecisionOption(id: "acknowledge", title: "Acknowledge")], true)
    }

    private static func standardOptions(_ ids: [String]) -> [PendingDecisionOption] {
        ids.map {
            PendingDecisionOption(
                id: $0,
                title: $0.replacingOccurrences(of: "_", with: " ").capitalized
            )
        }
    }

    private static func enqueueAcknowledgement(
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

    private static func faction(_ id: String, in state: WorldState) -> Faction? {
        state.factions.first { $0.id == id }
    }

    private static func collapseFaction(_ factionID: String, in state: inout WorldState) throws {
        guard let factionIndex = state.factions.firstIndex(where: { $0.id == factionID }) else {
            throw ScriptedContentError.targetNotFound(ContentTarget(kind: .faction, id: factionID))
        }
        let polityID = state.factions[factionIndex].polityID
        state.factions.remove(at: factionIndex)
        for index in state.populationGroups.indices where state.populationGroups[index].factionID == factionID {
            state.populationGroups[index].factionID = nil
        }
        guard let polityID, let polityIndex = state.polities.firstIndex(where: { $0.id == polityID }) else { return }
        state.polities[polityIndex].factionIDs.remove(factionID)
        if state.polities[polityIndex].factionIDs.isEmpty {
            state.polities.remove(at: polityIndex)
        } else if state.polities[polityIndex].dominantFactionID == factionID {
            state.polities[polityIndex].dominantFactionID = state.polities[polityIndex].factionIDs.sorted().first!
        }
    }

    private static func splitFaction(
        _ factionID: String,
        groupID: String?,
        in state: inout WorldState
    ) throws -> String {
        guard let factionIndex = state.factions.firstIndex(where: { $0.id == factionID }),
              let polityID = state.factions[factionIndex].polityID,
              let polityIndex = state.polities.firstIndex(where: { $0.id == polityID })
        else { throw ScriptedContentError.targetNotFound(ContentTarget(kind: .faction, id: factionID)) }
        let candidates = state.populationGroups.indices.filter { state.populationGroups[$0].factionID == factionID }
        guard let groupIndex = groupID.flatMap({ id in candidates.first { state.populationGroups[$0].id == id } })
                ?? candidates.sorted(by: { state.populationGroups[$0].id < state.populationGroups[$1].id }).first
        else { throw ScriptedContentError.invalidParameters("The clan has no group to split.") }
        let newID = state.makeID("faction")
        let transferred = state.factions[factionIndex].influence * 0.2
        state.factions[factionIndex].influence -= transferred
        state.factions.append(
            Faction(
                id: newID,
                name: "New \(state.factions[factionIndex].name)",
                cultureID: state.factions[factionIndex].cultureID,
                polityID: polityID,
                influence: transferred,
                relationships: [factionID: 0.35]
            )
        )
        state.factions[factionIndex].relationships[newID] = 0.35
        state.populationGroups[groupIndex].factionID = newID
        state.polities[polityIndex].factionIDs.insert(newID)
        return newID
    }

    private static func migrateFactionCore(
        _ factionID: String,
        selectedCellID: Int?,
        in state: inout WorldState
    ) throws -> Int {
        let groups = state.populationGroups.indices.filter { state.populationGroups[$0].factionID == factionID }
        guard let groupIndex = groups.first else {
            throw ScriptedContentError.invalidParameters("The clan has no group to migrate.")
        }
        let sourceID = state.populationGroups[groupIndex].cellID
        let candidates = state.neighboringCellIDs(of: sourceID).filter { state.cells[$0].isLand }
        guard let destination = selectedCellID.flatMap({ candidates.contains($0) ? $0 : nil })
                ?? candidates.max(by: { state.carryingCapacity(at: $0) < state.carryingCapacity(at: $1) })
        else { throw ScriptedContentError.invalidParameters("No migration destination is available.") }
        state.populationGroups[groupIndex].cellID = destination
        return destination
    }

    private static func moveFaction(_ factionID: String, toPolityOf inviterID: String, in state: inout WorldState) throws {
        guard let factionIndex = state.factions.firstIndex(where: { $0.id == factionID }),
              let oldPolityID = state.factions[factionIndex].polityID,
              let inviter = faction(inviterID, in: state),
              let newPolityID = inviter.polityID,
              oldPolityID != newPolityID
        else { throw ScriptedContentError.invalidParameters("Faction movement requires two different polities.") }
        guard let oldIndex = state.polities.firstIndex(where: { $0.id == oldPolityID }),
              let newIndex = state.polities.firstIndex(where: { $0.id == newPolityID })
        else { throw ScriptedContentError.invalidParameters("A source or destination polity is missing.") }
        let cells = Set(state.populationGroups.filter { $0.factionID == factionID }.map(\.cellID))
        state.polities[oldIndex].factionIDs.remove(factionID)
        state.polities[oldIndex].territoryCellIDs.subtract(cells)
        state.polities[newIndex].factionIDs.insert(factionID)
        state.polities[newIndex].territoryCellIDs.formUnion(cells)
        state.factions[factionIndex].polityID = newPolityID
        if state.polities[oldIndex].dominantFactionID == factionID {
            state.polities[oldIndex].dominantFactionID = state.polities[oldIndex].factionIDs.sorted().first ?? ""
        }
        if state.polities[oldIndex].factionIDs.isEmpty { state.polities.remove(at: oldIndex) }
    }

    private static func transferInfluence(from sourceID: String, to targetID: String, in state: inout WorldState) {
        guard let source = state.factions.firstIndex(where: { $0.id == sourceID }),
              let target = state.factions.firstIndex(where: { $0.id == targetID }) else { return }
        let amount = min(0.2, state.factions[source].influence * 0.2)
        state.factions[source].influence -= amount
        state.factions[target].influence += amount
        changeRelationship(0.03, between: sourceID, and: targetID, in: &state)
    }

    private static func changeRelationship(
        _ delta: Double,
        between lhs: String,
        and rhs: String,
        in state: inout WorldState
    ) {
        let current = state.factions.first(where: { $0.id == lhs })?.relationships[rhs]
            ?? state.factions.first(where: { $0.id == rhs })?.relationships[lhs]
            ?? 0.5
        let value = (current + delta).clamped(to: 0 ... 1)
        if let index = state.factions.firstIndex(where: { $0.id == lhs }) {
            state.factions[index].relationships[rhs] = value
        }
        if let index = state.factions.firstIndex(where: { $0.id == rhs }) {
            state.factions[index].relationships[lhs] = value
        }
    }

    private static func adjustCulture(
        of factionID: String,
        cohesion: Double,
        authority: Double,
        in state: inout WorldState
    ) {
        guard let cultureID = faction(factionID, in: state)?.cultureID,
              let index = state.cultures.firstIndex(where: { $0.id == cultureID }) else { return }
        state.cultures[index].traits.cohesion += cohesion
        state.cultures[index].traits.authority += authority
        state.cultures[index].traits.clamp()
    }

    private static func expandPolity(of factionID: String, into cellID: Int, in state: inout WorldState) throws {
        guard state.cells.indices.contains(cellID), state.cells[cellID].isLand,
              let polityID = faction(factionID, in: state)?.polityID,
              let index = state.polities.firstIndex(where: { $0.id == polityID })
        else { throw ScriptedContentError.invalidParameters("The expansion target is invalid.") }
        state.polities[index].territoryCellIDs.insert(cellID)
    }
}
