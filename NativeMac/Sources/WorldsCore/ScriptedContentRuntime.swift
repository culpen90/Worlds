import Foundation

public struct ContentProcessingReport: Codable, Equatable, Sendable {
    public let processedEventIDs: [String]
    public let generatedDecisionIDs: [String]
    public let warnings: [String]

    public init(processedEventIDs: [String], generatedDecisionIDs: [String], warnings: [String] = []) {
        self.processedEventIDs = processedEventIDs
        self.generatedDecisionIDs = generatedDecisionIDs
        self.warnings = warnings
    }
}

public enum ScriptedContentRuntime {
    public static let supportedDecisionIDs: Set<String> = [
        "clan_accepted_attempt_foster_relationship",
        "clan_accepted_join_tribe_offer",
        "clan_collapse",
        "clan_decide_form_new_tribe",
        "clan_decide_performing_influence_demand",
        "clan_decide_split",
        "clan_leaves_tribe_for_another",
        "clan_migration",
        "clan_rejected_attempt_foster_relationship",
        "clan_rejected_join_tribe_offer",
        "faction_accede_demand",
        "faction_decide_on_join_tribe_offer",
        "faction_decide_on_relationship_fostering_attempt",
        "faction_refuse_demand",
        "improve_relationship_with_neighbors_clan",
        "influence_demanded_from_clan",
        "tribe_decide_expand_toward_region",
        "tribe_invites_clan_join",
        "tribe_split_occurs"
    ]

    public static let supportedEventIDs: Set<String> = [
        "clan_collapse",
        "clan_decide_form_new_tribe",
        "clan_decide_performing_influence_demand",
        "clan_decide_split",
        "clan_migration",
        "expand_toward_region",
        "gain_boat_making_discovery",
        "gain_keels_discovery",
        "gain_plant_cultivation_discovery",
        "gain_rudders_discovery",
        "gain_sailing_discovery",
        "gain_slash_and_burn_discovery",
        "gain_terraced_irrigation_discovery",
        "gain_tribalism_discovery",
        "improve_relationship_with_neighbors_clan",
        "lose_boat_making_discovery",
        "lose_keels_discovery",
        "lose_plant_cultivation_discovery",
        "lose_rudders_discovery",
        "lose_sailing_discovery",
        "lose_slash_and_burn_discovery",
        "lose_terraced_irrigation_discovery",
        "lose_tribalism_discovery",
        "tribe_invites_clan_join"
    ]

    @discardableResult
    public static func schedule(
        eventID: String,
        target: ContentTarget,
        dueDay: Int64,
        parameters: [String: String] = [:],
        repeatIntervalDays: Int64? = nil,
        in state: inout WorldState
    ) throws -> ScheduledContentEvent {
        guard supportedEventIDs.contains(eventID) else {
            throw ScriptedContentError.unknownEventDefinition(eventID)
        }
        let event = ScheduledContentEvent(
            id: state.makeID("scheduled"),
            definitionID: eventID,
            target: target,
            dueDay: dueDay,
            parameters: parameters,
            repeatIntervalDays: repeatIntervalDays
        )
        state.scheduledContentEvents.append(event)
        state.scheduledContentEvents.sort { lhs, rhs in
            lhs.dueDay == rhs.dueDay ? lhs.id < rhs.id : lhs.dueDay < rhs.dueDay
        }
        return event
    }

    public static func scheduleSpawnContent(forGroupID groupID: String, in state: inout WorldState) {
        let target = ContentTarget(kind: .group, id: groupID)
        let gains = supportedEventIDs.filter { $0.hasPrefix("gain_") }.sorted()
        for (index, eventID) in gains.enumerated() {
            let jitter = deterministicOffset(eventID + groupID, seed: state.configuration.seed, upperBound: 120)
            _ = try? schedule(
                eventID: eventID,
                target: target,
                dueDay: state.currentDay + Int64(90 + index * 45 + jitter),
                in: &state
            )
        }
        _ = try? schedule(
            eventID: "clan_decide_split",
            target: target,
            dueDay: state.currentDay + 720,
            repeatIntervalDays: 3_650,
            in: &state
        )
    }

    public static func scheduleSpawnContent(forFactionID factionID: String, in state: inout WorldState) {
        let target = ContentTarget(kind: .faction, id: factionID)
        let ids = [
            "clan_decide_form_new_tribe",
            "clan_decide_performing_influence_demand",
            "expand_toward_region",
            "improve_relationship_with_neighbors_clan",
            "tribe_invites_clan_join"
        ]
        for (index, eventID) in ids.enumerated() {
            let jitter = deterministicOffset(eventID + factionID, seed: state.configuration.seed, upperBound: 240)
            _ = try? schedule(
                eventID: eventID,
                target: target,
                dueDay: state.currentDay + Int64(180 + index * 90 + jitter),
                repeatIntervalDays: 1_825,
                in: &state
            )
        }
    }

    @discardableResult
    public static func processDueEvents(in state: inout WorldState) -> ContentProcessingReport {
        guard !state.isPausedForDecision else {
            return ContentProcessingReport(processedEventIDs: [], generatedDecisionIDs: [])
        }
        let due = state.scheduledContentEvents
            .filter { $0.dueDay <= state.currentDay }
            .sorted { lhs, rhs in lhs.dueDay == rhs.dueDay ? lhs.id < rhs.id : lhs.dueDay < rhs.dueDay }
        var processed = [String]()
        var generated = [String]()
        var warnings = [String]()

        for event in due {
            state.scheduledContentEvents.removeAll { $0.id == event.id }
            do {
                let decisionIDs = try BaseEventHandlers.handle(event, in: &state)
                processed.append(event.id)
                generated.append(contentsOf: decisionIDs)
                if let interval = event.repeatIntervalDays, interval > 0 {
                    try schedule(
                        eventID: event.definitionID,
                        target: event.target,
                        dueDay: state.currentDay + interval,
                        parameters: event.parameters,
                        repeatIntervalDays: interval,
                        in: &state
                    )
                }
            } catch {
                warnings.append("\(event.definitionID): \(error)")
            }
            if state.isPausedForDecision { break }
        }
        return ContentProcessingReport(
            processedEventIDs: processed,
            generatedDecisionIDs: generated,
            warnings: warnings
        )
    }

    @discardableResult
    public static func requestDecision(
        definitionID: String,
        target: ContentTarget,
        parameters: [String: String] = [:],
        in state: inout WorldState
    ) throws -> PendingDecisionRequest {
        guard supportedDecisionIDs.contains(definitionID) else {
            throw ScriptedContentError.unknownDecisionDefinition(definitionID)
        }
        let request = try BaseDecisionHandlers.makeRequest(
            definitionID: definitionID,
            target: target,
            parameters: parameters,
            in: &state
        )
        state.pendingDecisions.append(request)
        let eventID = state.makeID("event")
        state.events.append(
            WorldEvent(
                id: eventID,
                day: state.currentDay,
                kind: .decisionRequested,
                subjectID: target.id,
                summary: request.title
            )
        )
        state.messages.append(
            WorldMessage(
                id: state.makeID("message"),
                day: state.currentDay,
                severity: .notable,
                title: request.title,
                body: request.body,
                relatedEventID: eventID
            )
        )
        return request
    }

    @discardableResult
    public static func resolve(
        decisionID: String,
        optionID: String,
        in state: inout WorldState
    ) throws -> DecisionResolution {
        guard let index = state.pendingDecisions.firstIndex(where: { $0.id == decisionID }) else {
            throw ScriptedContentError.decisionNotFound(decisionID)
        }
        let request = state.pendingDecisions[index]
        guard let option = request.options.first(where: { $0.id == optionID }) else {
            throw ScriptedContentError.optionNotFound(optionID)
        }
        guard option.isAvailable else {
            throw ScriptedContentError.optionUnavailable(option.unavailabilityReasons)
        }
        state.pendingDecisions.remove(at: index)
        let resolution = try BaseDecisionHandlers.resolve(request, optionID: optionID, in: &state)
        let eventID = state.makeID("event")
        state.events.append(
            WorldEvent(
                id: eventID,
                day: state.currentDay,
                kind: .decisionResolved,
                subjectID: request.target.id,
                summary: resolution.summary
            )
        )
        state.messages.append(
            WorldMessage(
                id: state.makeID("message"),
                day: state.currentDay,
                severity: .information,
                title: "Decision resolved",
                body: resolution.summary,
                relatedEventID: eventID
            )
        )
        return resolution
    }

    @discardableResult
    public static func resolveAutomatically(
        decisionID: String,
        in state: inout WorldState
    ) throws -> DecisionResolution {
        guard let request = state.pendingDecisions.first(where: { $0.id == decisionID }) else {
            throw ScriptedContentError.decisionNotFound(decisionID)
        }
        let available = request.options.filter(\.isAvailable)
        guard !available.isEmpty else { throw ScriptedContentError.optionUnavailable(["No option is available."]) }
        var random = SeededRandom(seed: state.randomState)
        let option = available[random.nextInt(upperBound: available.count)]
        state.randomState = random.state
        return try resolve(decisionID: decisionID, optionID: option.id, in: &state)
    }

    public static func cancel(decisionID: String, in state: inout WorldState) throws {
        guard let index = state.pendingDecisions.firstIndex(where: { $0.id == decisionID }) else {
            throw ScriptedContentError.decisionNotFound(decisionID)
        }
        guard state.pendingDecisions[index].allowsCancellation else {
            throw ScriptedContentError.cancellationNotAllowed(decisionID)
        }
        state.pendingDecisions.remove(at: index)
    }

    static func deterministicOffset(_ key: String, seed: UInt64, upperBound: Int) -> Int {
        var value = seed
        for byte in key.utf8 { value = SeededRandom.mix(value ^ UInt64(byte)) }
        return upperBound > 0 ? Int(value % UInt64(upperBound)) : 0
    }
}
