import Foundation

public struct WorldSaveDocument: Codable, Equatable, Sendable {
    public static let currentFormatVersion = 1

    public let format: String
    public let formatVersion: Int
    public let state: WorldState

    public init(state: WorldState, formatVersion: Int = WorldSaveDocument.currentFormatVersion) {
        format = "com.worlds.native.save"
        self.formatVersion = formatVersion
        self.state = state
    }
}

public enum WorldSaveError: Error, Equatable, Sendable {
    case invalidFormat(String)
    case unsupportedFormatVersion(Int)
    case unsupportedWorldSchema(Int)
}

public enum WorldSaveCodec {
    public static func encode(_ state: WorldState, prettyPrinted: Bool = false) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = prettyPrinted ? [.prettyPrinted, .sortedKeys] : [.sortedKeys]
        return try encoder.encode(WorldSaveDocument(state: state))
    }

    public static func decode(_ data: Data) throws -> WorldState {
        let document = try JSONDecoder().decode(WorldSaveDocument.self, from: data)
        guard document.format == "com.worlds.native.save" else {
            throw WorldSaveError.invalidFormat(document.format)
        }
        guard document.formatVersion == WorldSaveDocument.currentFormatVersion else {
            throw WorldSaveError.unsupportedFormatVersion(document.formatVersion)
        }
        guard document.state.schemaVersion == WorldState.currentSchemaVersion else {
            throw WorldSaveError.unsupportedWorldSchema(document.state.schemaVersion)
        }
        return document.state
    }

    public static func write(_ state: WorldState, to url: URL, prettyPrinted: Bool = false) throws {
        let data = try encode(state, prettyPrinted: prettyPrinted)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
    }

    public static func read(from url: URL) throws -> WorldState {
        try decode(Data(contentsOf: url))
    }
}
