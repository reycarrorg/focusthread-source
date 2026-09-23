import XCTest
@testable import FocusCore

@MainActor
final class PersistenceTests: XCTestCase {
    private func temporaryLocation() throws -> (directory: URL, file: URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FocusCoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return (directory, directory.appendingPathComponent("FocusState.json"))
    }

    func testMissingStoreReturnsEmptyAndDefault() async throws {
        let location = try temporaryLocation()
        defer { try? FileManager.default.removeItem(at: location.directory) }
        let store = LocalFocusStore(fileURL: location.file)
        let result = try await store.loadWithRecovery()
        XCTAssertEqual(result.source, .empty)
        XCTAssertNil(result.state)

        let date = Date(timeIntervalSince1970: 123)
        let defaultState = try await store.loadOrDefault(now: date)
        XCTAssertEqual(defaultState.updatedAt, date)
    }

    func testSaveLoadRoundTripAndPrivatePermissions() async throws {
        let location = try temporaryLocation()
        defer { try? FileManager.default.removeItem(at: location.directory) }
        let date = Date(timeIntervalSince1970: 1_000)
        let item = PulseItem(kind: .stock, title: "Apple", symbol: "AAPL", value: "200", updatedAt: date)
        let queued = FocusQueueItem(text: "Next", createdAt: date)
        let state = FocusState(
            focusText: "Ship",
            detailText: "Today",
            focusStartedAt: date,
            displayMode: .ticker,
            pulse: PulseState(items: [item]),
            upNext: [queued],
            revision: 7,
            updatedAt: date
        )
        let store = LocalFocusStore(fileURL: location.file)

        try await store.save(state, savedAt: date)
        let loaded = try await store.loadWithRecovery()

        XCTAssertEqual(loaded.source, .primary)
        XCTAssertEqual(loaded.state, state)
        let attributes = try FileManager.default.attributesOfItem(atPath: location.file.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
    }

    func testSecondSaveCreatesVerifiedRecoveryBackup() async throws {
        let location = try temporaryLocation()
        defer { try? FileManager.default.removeItem(at: location.directory) }
        let date = Date(timeIntervalSince1970: 2_000)
        let first = FocusState(focusText: "First", revision: 1, updatedAt: date)
        let second = FocusState(focusText: "Second", revision: 2, updatedAt: date)
        let store = LocalFocusStore(fileURL: location.file)

        try await store.save(first, savedAt: date)
        try await store.save(second, savedAt: date)
        let backupURL = store.recoveryBackupURL
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))

        try Data("damaged".utf8).write(to: location.file)
        let recovered = try await store.loadWithRecovery()
        XCTAssertEqual(recovered.source, .recoveryBackup)
        XCTAssertEqual(recovered.state?.focusText, "First")
    }

    func testPrivacyReplacementPurgesRecoveryBackup() async throws {
        let location = try temporaryLocation()
        defer { try? FileManager.default.removeItem(at: location.directory) }
        let store = LocalFocusStore(fileURL: location.file)
        let date = Date(timeIntervalSince1970: 42_000)
        try await store.save(FocusState(focusText: "Secret", history: [
            FocusHistoryEntry(text: "Older secret", startedAt: .distantPast, completedAt: date)
        ], updatedAt: date), savedAt: date)
        try await store.save(FocusState(focusText: "Still secret", updatedAt: date), savedAt: date)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.recoveryBackupURL.path))

        let sanitized = FocusState(focusText: "Still secret", history: [], updatedAt: date)
        try await store.replacePurgingRecovery(sanitized, savedAt: date)

        XCTAssertFalse(FileManager.default.fileExists(atPath: store.recoveryBackupURL.path))
        let loaded = try await store.load()
        XCTAssertEqual(loaded, sanitized)
    }

    func testPrivacyUpdateClearsHistoryAndPurgesRecoveryBackup() async throws {
        let location = try temporaryLocation()
        defer { try? FileManager.default.removeItem(at: location.directory) }
        let store = LocalFocusStore(fileURL: location.file)
        let history = [FocusHistoryEntry(text: "Sensitive", startedAt: .distantPast, completedAt: .now)]
        try await store.save(FocusState(focusText: "Keep", history: history))
        try await store.save(FocusState(focusText: "Keep", history: history))

        let result = try await store.updatePurgingRecovery(action: .clearHistory)

        XCTAssertTrue(result.state.history.isEmpty)
        XCTAssertEqual(result.state.focusText, "Keep")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.recoveryBackupURL.path))
    }

    func testNoOpPrivacyUpdateStillPurgesSensitiveRecoveryBackup() async throws {
        let location = try temporaryLocation()
        defer { try? FileManager.default.removeItem(at: location.directory) }
        let store = LocalFocusStore(fileURL: location.file)
        let sensitiveHistory = [
            FocusHistoryEntry(text: "Sensitive", startedAt: .distantPast, completedAt: .now)
        ]
        try await store.save(FocusState(focusText: "Keep", history: sensitiveHistory))
        try await store.save(FocusState(focusText: "Keep", history: []))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.recoveryBackupURL.path))

        let result = try await store.updatePurgingRecovery(action: .clearHistory)

        XCTAssertFalse(result.reduction.didChange)
        XCTAssertTrue(result.state.history.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.recoveryBackupURL.path))
    }

    func testConditionalReplacementAdvancesRevisionAndRejectsStaleUndo() async throws {
        let location = try temporaryLocation()
        defer { try? FileManager.default.removeItem(at: location.directory) }
        let store = LocalFocusStore(fileURL: location.file)
        let current = FocusState(focusText: "Current", revision: 4)
        try await store.save(current)

        let accepted = try await store.replaceIfRevisionMatches(
            FocusState(focusText: "Previous"),
            expectedRevision: 4
        )
        XCTAssertTrue(accepted.didReplace)
        XCTAssertEqual(accepted.state.focusText, "Previous")
        XCTAssertEqual(accepted.state.revision, 5)

        let rejected = try await store.replaceIfRevisionMatches(
            FocusState(focusText: "Too old"),
            expectedRevision: 4
        )
        XCTAssertFalse(rejected.didReplace)
        XCTAssertEqual(rejected.state.focusText, "Previous")
        XCTAssertEqual(rejected.state.revision, 5)
    }

    func testCoordinatedUpdateLoadsReducesAndSaves() async throws {
        let location = try temporaryLocation()
        defer { try? FileManager.default.removeItem(at: location.directory) }
        let date = Date(timeIntervalSince1970: 3_000)
        let store = LocalFocusStore(fileURL: location.file)

        let result = try await store.update(action: .setFocus(text: "Atomic"), at: date)
        XCTAssertTrue(result.reduction.didChange)
        XCTAssertEqual(result.state.focusText, "Atomic")
        let loaded = try await store.load()
        XCTAssertEqual(loaded?.focusText, "Atomic")
    }

    func testVersionOneDocumentMigrates() throws {
        let data = Data("""
        {
          "schemaVersion": 1,
          "savedAt": 1000000,
          "focusText": "Legacy",
          "detailText": "Kept",
          "displayMode": "focus"
        }
        """.utf8)
        let state = try LocalFocusStore.decode(data)
        XCTAssertEqual(state.focusText, "Legacy")
        XCTAssertEqual(state.detailText, "Kept")
        XCTAssertEqual(state.updatedAt, Date(timeIntervalSince1970: 1_000))
        XCTAssertTrue(state.upNext.isEmpty)
    }

    func testFutureSchemaIsRejectedWithoutFallback() async throws {
        let location = try temporaryLocation()
        defer { try? FileManager.default.removeItem(at: location.directory) }
        try Data("{\"schemaVersion\":999}".utf8).write(to: location.file)
        let store = LocalFocusStore(fileURL: location.file)

        do {
            _ = try await store.load()
            XCTFail("Expected unsupported schema")
        } catch let error as FocusPersistenceError {
            XCTAssertEqual(error, .unsupportedSchema(found: 999, maximumSupported: FocusDocument.currentSchemaVersion))
        }
    }

    func testInvalidDocumentIsRejected() throws {
        XCTAssertThrowsError(try LocalFocusStore.decode(Data("not json".utf8))) { error in
            XCTAssertEqual(error as? FocusPersistenceError, .invalidDocument)
        }
    }

    func testExportUsesCurrentSchema() async throws {
        let location = try temporaryLocation()
        defer { try? FileManager.default.removeItem(at: location.directory) }
        let date = Date(timeIntervalSince1970: 4_000)
        let store = LocalFocusStore(fileURL: location.file)
        try await store.save(FocusState(focusText: "Export", updatedAt: date), savedAt: date)
        let exported = try await store.exportData(savedAt: date)
        let data = try XCTUnwrap(exported)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["schemaVersion"] as? Int, FocusDocument.currentSchemaVersion)
    }
}
