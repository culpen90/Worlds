import Foundation

public enum ContentTargetKind: String, Codable, Sendable {
    case world
    case group
    case faction
    case polity
    case cell
}

public struct ContentTarget: Codable, Equatable, Hashable, Sendable {
    public let kind: ContentTargetKind
    public let id: String

    public init(kind: ContentTargetKind, id: String) {
        self.kind = kind
        self.id = id
    }
}

public struct ScheduledContentEvent: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let definitionID: String
    public let target: ContentTarget
    public var dueDay: Int64
    public let parameters: [String: String]
    public let repeatIntervalDays: Int64?

    public init(
        id: String,
        definitionID: String,
        target: ContentTarget,
        dueDay: Int64,
        parameters: [String: String] = [:],
        repeatIntervalDays: Int64? = nil
    ) {
        self.id = id
        self.definitionID = definitionID
        self.target = target
        self.dueDay = dueDay
        self.parameters = parameters
        self.repeatIntervalDays = repeatIntervalDays
    }
}

public struct PendingDecisionOption: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let isAvailable: Bool
    public let unavailabilityReasons: [String]

    public init(
        id: String,
        title: String,
        isAvailable: Bool = true,
        unavailabilityReasons: [String] = []
    ) {
        self.id = id
        self.title = title
        self.isAvailable = isAvailable
        self.unavailabilityReasons = unavailabilityReasons
    }
}

public struct PendingDecisionRequest: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let definitionID: String
    public let target: ContentTarget
    public let createdDay: Int64
    public let title: String
    public let body: String
    public let options: [PendingDecisionOption]
    public let parameters: [String: String]
    public let pausesSimulation: Bool
    public let allowsCancellation: Bool

    public init(
        id: String,
        definitionID: String,
        target: ContentTarget,
        createdDay: Int64,
        title: String,
        body: String,
        options: [PendingDecisionOption],
        parameters: [String: String] = [:],
        pausesSimulation: Bool = true,
        allowsCancellation: Bool = true
    ) {
        self.id = id
        self.definitionID = definitionID
        self.target = target
        self.createdDay = createdDay
        self.title = title
        self.body = body
        self.options = options
        self.parameters = parameters
        self.pausesSimulation = pausesSimulation
        self.allowsCancellation = allowsCancellation
    }
}

public struct DecisionResolution: Codable, Equatable, Sendable {
    public let decisionID: String
    public let definitionID: String
    public let optionID: String
    public let summary: String
    public let generatedDecisionIDs: [String]

    public init(
        decisionID: String,
        definitionID: String,
        optionID: String,
        summary: String,
        generatedDecisionIDs: [String] = []
    ) {
        self.decisionID = decisionID
        self.definitionID = definitionID
        self.optionID = optionID
        self.summary = summary
        self.generatedDecisionIDs = generatedDecisionIDs
    }
}

public enum ScriptedContentError: Error, Equatable, Sendable {
    case unknownEventDefinition(String)
    case unknownDecisionDefinition(String)
    case decisionNotFound(String)
    case optionNotFound(String)
    case optionUnavailable([String])
    case cancellationNotAllowed(String)
    case targetNotFound(ContentTarget)
    case invalidParameters(String)
}
