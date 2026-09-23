import Foundation

public struct FocusDocument: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 2

    public var schemaVersion: Int
    public var savedAt: Date
    public var state: FocusState

    public init(
        schemaVersion: Int = FocusDocument.currentSchemaVersion,
        savedAt: Date = Date(),
        state: FocusState
    ) {
        self.schemaVersion = schemaVersion
        self.savedAt = savedAt
        self.state = state
    }
}

public enum FocusPersistenceError: Error, Equatable, LocalizedError {
    case unsupportedSchema(found: Int, maximumSupported: Int)
    case invalidDocument
    case applicationSupportUnavailable
    case appGroupUnavailable(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedSchema(let found, let maximum):
            "This data uses schema \(found), but this version supports up to schema \(maximum)."
        case .invalidDocument:
            "The local Focus data is damaged or is not a Focus document."
        case .applicationSupportUnavailable:
            "The Application Support folder is unavailable."
        case .appGroupUnavailable(let identifier):
            "The App Group container is unavailable: \(identifier)."
        }
    }
}

public enum FocusLoadSource: String, Equatable, Sendable {
    case primary
    case recoveryBackup
    case empty
}

public struct FocusLoadResult: Equatable, Sendable {
    public var state: FocusState?
    public var source: FocusLoadSource

    public init(state: FocusState?, source: FocusLoadSource) {
        self.state = state
        self.source = source
    }
}

/// A versioned JSON store with coordinated, atomic writes and a last-known-good backup.
/// This lets a host app, widget, and App Intents extension safely share one file.
public actor LocalFocusStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public nonisolated var recoveryBackupURL: URL {
        fileURL.deletingPathExtension().appendingPathExtension("backup.json")
    }

    public static func defaultFileURL(
        applicationIdentifier: String,
        fileManager: FileManager = .default
    ) throws -> URL {
        guard let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw FocusPersistenceError.applicationSupportUnavailable
        }
        let safeIdentifier = applicationIdentifier.split(separator: "/").joined(separator: "-")
        return support
            .appendingPathComponent(safeIdentifier, isDirectory: true)
            .appendingPathComponent("FocusState.json", isDirectory: false)
    }

    public static func appGroupFileURL(
        containerIdentifier: String,
        fileName: String = "FocusState.json",
        fileManager: FileManager = .default
    ) throws -> URL {
        guard let container = fileManager.containerURL(
            forSecurityApplicationGroupIdentifier: containerIdentifier
        ) else {
            throw FocusPersistenceError.appGroupUnavailable(containerIdentifier)
        }
        return container
            .appendingPathComponent("Library/Application Support/Focus", isDirectory: true)
            .appendingPathComponent(fileName, isDirectory: false)
    }

    public func load() throws -> FocusState? {
        try loadWithRecovery().state
    }

    public func loadWithRecovery() throws -> FocusLoadResult {
        try Self.coordinatedRead(primaryURL: fileURL, backupURL: recoveryBackupURL)
    }

    public func loadOrDefault(now: Date = Date()) throws -> FocusState {
        try load() ?? FocusState(updatedAt: now)
    }

    public func save(_ state: FocusState, savedAt: Date = Date()) throws {
        var normalized = state
        normalized.normalize()
        let data = try Self.makeData(for: normalized, savedAt: savedAt)
        try Self.coordinatedWrite(data, primaryURL: fileURL, backupURL: recoveryBackupURL)
    }

    /// Replaces the primary document and removes the recovery copy. Use only
    /// after an explicit privacy deletion or sanitization request, where
    /// retaining the previous state would violate the user's expectation.
    public func replacePurgingRecovery(_ state: FocusState, savedAt: Date = Date()) throws {
        var normalized = state
        normalized.normalize()
        let data = try Self.makeData(for: normalized, savedAt: savedAt)
        try Self.coordinatedReplacePurgingRecovery(
            data,
            primaryURL: fileURL,
            backupURL: recoveryBackupURL
        )
    }

    /// Coordinates the full read/reduce/write transaction to avoid extension lost updates.
    public func update(
        action: FocusAction,
        at date: Date = Date()
    ) throws -> (state: FocusState, reduction: FocusReduction) {
        try Self.coordinatedUpdate(
            action: action,
            at: date,
            primaryURL: fileURL,
            backupURL: recoveryBackupURL
        )
    }

    /// Runs a coordinated reducer transaction while intentionally discarding
    /// the prior recovery snapshot. This is the mutation path for confirmed
    /// privacy-clearing actions.
    public func updatePurgingRecovery(
        action: FocusAction,
        at date: Date = Date()
    ) throws -> (state: FocusState, reduction: FocusReduction) {
        try Self.coordinatedUpdate(
            action: action,
            at: date,
            primaryURL: fileURL,
            backupURL: recoveryBackupURL,
            purgeRecovery: true
        )
    }

    /// Replaces a document only if no other process has changed it since the
    /// caller's snapshot. The accepted replacement receives a newer revision.
    public func replaceIfRevisionMatches(
        _ replacement: FocusState,
        expectedRevision: UInt64,
        at date: Date = Date()
    ) throws -> (state: FocusState, didReplace: Bool) {
        try Self.coordinatedConditionalReplace(
            replacement,
            expectedRevision: expectedRevision,
            at: date,
            primaryURL: fileURL,
            backupURL: recoveryBackupURL
        )
    }

    public func exportData(savedAt: Date = Date()) throws -> Data? {
        guard let state = try load() else { return nil }
        return try Self.makeData(for: state, savedAt: savedAt)
    }

    public static func decode(_ data: Data) throws -> FocusState {
        let decoder = makeDecoder()
        let header: SchemaHeader
        do {
            header = try decoder.decode(SchemaHeader.self, from: data)
        } catch {
            throw FocusPersistenceError.invalidDocument
        }

        guard header.schemaVersion <= FocusDocument.currentSchemaVersion else {
            throw FocusPersistenceError.unsupportedSchema(
                found: header.schemaVersion,
                maximumSupported: FocusDocument.currentSchemaVersion
            )
        }

        do {
            switch header.schemaVersion {
            case 1:
                let legacy = try decoder.decode(LegacyFocusDocumentV1.self, from: data)
                var state = FocusState(
                    focusText: legacy.focusText,
                    detailText: legacy.detailText,
                    displayMode: legacy.displayMode ?? .focus,
                    timer: legacy.timer ?? FocusTimer(),
                    pulse: PulseState(items: legacy.pulseItems ?? []),
                    preferences: legacy.preferences ?? FocusPreferences(),
                    updatedAt: legacy.savedAt
                )
                state.normalize()
                return state
            case FocusDocument.currentSchemaVersion:
                var state = try decoder.decode(FocusDocument.self, from: data).state
                state.normalize()
                return state
            default:
                throw FocusPersistenceError.invalidDocument
            }
        } catch let error as FocusPersistenceError {
            throw error
        } catch {
            throw FocusPersistenceError.invalidDocument
        }
    }

    private static func makeData(for state: FocusState, savedAt: Date) throws -> Data {
        try makeEncoder().encode(FocusDocument(savedAt: savedAt, state: state))
    }

    private static func coordinatedRead(primaryURL: URL, backupURL: URL) throws -> FocusLoadResult {
        guard FileManager.default.fileExists(atPath: primaryURL.path) else {
            if FileManager.default.fileExists(atPath: backupURL.path) {
                return FocusLoadResult(
                    state: try decode(coordinatedData(at: backupURL)),
                    source: .recoveryBackup
                )
            }
            return FocusLoadResult(state: nil, source: .empty)
        }
        do {
            return FocusLoadResult(
                state: try decode(coordinatedData(at: primaryURL)),
                source: .primary
            )
        } catch let error as FocusPersistenceError {
            if case .unsupportedSchema = error { throw error }
            guard FileManager.default.fileExists(atPath: backupURL.path) else { throw error }
            return FocusLoadResult(
                state: try decode(coordinatedData(at: backupURL)),
                source: .recoveryBackup
            )
        } catch {
            guard FileManager.default.fileExists(atPath: backupURL.path) else { throw error }
            return FocusLoadResult(
                state: try decode(coordinatedData(at: backupURL)),
                source: .recoveryBackup
            )
        }
    }

    private static func coordinatedData(at url: URL) throws -> Data {
        var coordinatorError: NSError?
        var operationResult: Result<Data, Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(
            readingItemAt: url,
            options: .withoutChanges,
            error: &coordinatorError
        ) { coordinatedURL in
            operationResult = Result { try Data(contentsOf: coordinatedURL, options: .mappedIfSafe) }
        }
        if let coordinatorError { throw coordinatorError }
        guard let operationResult else { throw FocusPersistenceError.invalidDocument }
        return try operationResult.get()
    }

    private static func coordinatedWrite(_ data: Data, primaryURL: URL, backupURL: URL) throws {
        try ensureDirectory(for: primaryURL)
        var coordinatorError: NSError?
        var operationError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(
            writingItemAt: primaryURL,
            options: .forReplacing,
            error: &coordinatorError
        ) { coordinatedURL in
            do {
                try writeInsideCoordination(data, primaryURL: coordinatedURL, backupURL: backupURL)
            } catch {
                operationError = error
            }
        }
        if let coordinatorError { throw coordinatorError }
        if let operationError { throw operationError }
    }

    private static func coordinatedUpdate(
        action: FocusAction,
        at date: Date,
        primaryURL: URL,
        backupURL: URL,
        purgeRecovery: Bool = false
    ) throws -> (state: FocusState, reduction: FocusReduction) {
        try ensureDirectory(for: primaryURL)
        var coordinatorError: NSError?
        var operationResult: Result<(FocusState, FocusReduction), Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(
            writingItemAt: primaryURL,
            options: .forReplacing,
            error: &coordinatorError
        ) { coordinatedURL in
            operationResult = Result {
                let existing: FocusState
                if FileManager.default.fileExists(atPath: coordinatedURL.path) {
                    existing = try decode(Data(contentsOf: coordinatedURL))
                } else {
                    existing = FocusState(updatedAt: date)
                }
                var state = existing
                let reduction = FocusReducer.reduce(&state, action: action, at: date)
                if reduction.didChange {
                    let data = try makeData(for: state, savedAt: date)
                    if purgeRecovery {
                        try writePurgingRecoveryInsideCoordination(
                            data,
                            primaryURL: coordinatedURL,
                            backupURL: backupURL
                        )
                    } else {
                        try writeInsideCoordination(data, primaryURL: coordinatedURL, backupURL: backupURL)
                    }
                } else if purgeRecovery,
                          FileManager.default.fileExists(atPath: backupURL.path) {
                    // Privacy-clearing actions also remove an older sensitive
                    // recovery copy when the primary is already sanitized.
                    try FileManager.default.removeItem(at: backupURL)
                }
                return (state, reduction)
            }
        }
        if let coordinatorError { throw coordinatorError }
        guard let operationResult else { throw FocusPersistenceError.invalidDocument }
        return try operationResult.get()
    }

    private static func coordinatedReplacePurgingRecovery(
        _ data: Data,
        primaryURL: URL,
        backupURL: URL
    ) throws {
        try ensureDirectory(for: primaryURL)
        var coordinatorError: NSError?
        var operationError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(
            writingItemAt: primaryURL,
            options: .forReplacing,
            error: &coordinatorError
        ) { coordinatedURL in
            do {
                try writePurgingRecoveryInsideCoordination(
                    data,
                    primaryURL: coordinatedURL,
                    backupURL: backupURL
                )
            } catch {
                operationError = error
            }
        }
        if let coordinatorError { throw coordinatorError }
        if let operationError { throw operationError }
    }

    private static func coordinatedConditionalReplace(
        _ replacement: FocusState,
        expectedRevision: UInt64,
        at date: Date,
        primaryURL: URL,
        backupURL: URL
    ) throws -> (state: FocusState, didReplace: Bool) {
        try ensureDirectory(for: primaryURL)
        var coordinatorError: NSError?
        var operationResult: Result<(FocusState, Bool), Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(
            writingItemAt: primaryURL,
            options: .forReplacing,
            error: &coordinatorError
        ) { coordinatedURL in
            operationResult = Result {
                let existing: FocusState
                if FileManager.default.fileExists(atPath: coordinatedURL.path) {
                    existing = try decode(Data(contentsOf: coordinatedURL))
                } else {
                    existing = FocusState(updatedAt: date)
                }
                guard existing.revision == expectedRevision else {
                    return (existing, false)
                }
                var next = replacement
                next.revision = existing.revision &+ 1
                next.updatedAt = date
                next.normalize()
                let data = try makeData(for: next, savedAt: date)
                try writeInsideCoordination(data, primaryURL: coordinatedURL, backupURL: backupURL)
                return (next, true)
            }
        }
        if let coordinatorError { throw coordinatorError }
        guard let operationResult else { throw FocusPersistenceError.invalidDocument }
        return try operationResult.get()
    }

    private static func writePurgingRecoveryInsideCoordination(
        _ data: Data,
        primaryURL: URL,
        backupURL: URL
    ) throws {
        try data.write(to: primaryURL, options: .atomic)
        try? FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: primaryURL.path
        )
        if FileManager.default.fileExists(atPath: backupURL.path) {
            try FileManager.default.removeItem(at: backupURL)
        }
    }

    private static func writeInsideCoordination(_ data: Data, primaryURL: URL, backupURL: URL) throws {
        if FileManager.default.fileExists(atPath: primaryURL.path) {
            let existing = try Data(contentsOf: primaryURL)
            if (try? decode(existing)) != nil {
                try existing.write(to: backupURL, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backupURL.path)
            }
        }
        try data.write(to: primaryURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: primaryURL.path)
    }

    private static func ensureDirectory(for fileURL: URL) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }
}

private struct SchemaHeader: Decodable {
    let schemaVersion: Int
}

private struct LegacyFocusDocumentV1: Codable {
    var schemaVersion: Int
    var savedAt: Date
    var focusText: String
    var detailText: String?
    var displayMode: FocusDisplayMode?
    var timer: FocusTimer?
    var pulseItems: [PulseItem]?
    var preferences: FocusPreferences?
}
