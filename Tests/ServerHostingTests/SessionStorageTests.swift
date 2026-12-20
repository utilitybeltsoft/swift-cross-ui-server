import Foundation
import ServerBackend
import ServerHosting
import SwiftCrossUI
import Testing

@MainActor
private struct Editor {
    private let store: any BrowserSessionHandling
    private let action: String

    init(_ directory: URL, maximumSnapshotBytes: Int = 1_024, maximumStorageBytes: Int = 4_096) throws {
        let session = try BrowserSession(directory: directory, eventPath: "/events", title: "Notes",
            maximumNewSessionsPerMinute: 1, maximumSnapshotBytes: maximumSnapshotBytes,
            maximumStorageBytes: maximumStorageBytes, initialState: { "" }
        ) { text in TextField("Note", text: text) }
        let page = try session.document(for: UUID())
        let attribute = try #require(page.range(of: "data-action=\""))
        action = String(page[attribute.upperBound...].prefix { $0 != "\"" })
        store = session
    }

    func save(_ text: String, to id: UUID, revision: Int = 0, address: String? = nil) throws {
        let event = BrowserEvent(action: action, event: "input", value: text, revision: revision,
            dark: false, requestID: UUID())
        guard case .fragment = try store.forClient(at: address).send(event, session: id) else {
            Issue.record("The edit did not produce a saved revision.")
            return
        }
    }
}

@MainActor
@Test func snapshotQuotaIncludesEncodedStateAndRequestMetadata() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let first = UUID()
    let file = directory.appendingPathComponent(first.uuidString + ".json")
    let text = "Résumé \"🔒\""
    try Editor(directory).save(text, to: first)
    let original = try Data(contentsOf: file)
    let editor = try Editor(directory, maximumSnapshotBytes: original.count)

    let rejected = UUID()
    let rejectedFile = directory.appendingPathComponent(rejected.uuidString + ".json")
    let client = "192.0.2.1"
    #expect(throws: BrowserSessionError.snapshotTooLarge) {
        try editor.save(text + "x", to: rejected, address: client)
    }
    #expect(!FileManager.default.fileExists(atPath: rejectedFile.path))
    // A rejected save must leave the client's one admission per minute available.
    try editor.save(text, to: UUID(), address: client)

    #expect(throws: BrowserSessionError.snapshotTooLarge) {
        try editor.save(text + "x", to: first, revision: 1)
    }
    #expect(try Data(contentsOf: file) == original)
    try editor.save("Shorter", to: first, revision: 1)
}

@MainActor
@Test func directoryQuotaChargesOnlyTheChangeInSnapshotBytesAcrossRequests() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let first = UUID()
    let second = UUID()
    let file = directory.appendingPathComponent(first.uuidString + ".json")
    let text = "abc"
    try Editor(directory).save(text, to: first)
    let original = try Data(contentsOf: file)
    let quota = 2 * original.count
    let editor = try Editor(directory, maximumStorageBytes: quota)
    try editor.save(text, to: second, address: "192.0.2.2")

    // A fresh CGI process sees both the anonymous and address-scoped saves.
    let reopened = try Editor(directory, maximumStorageBytes: quota)
    #expect(throws: BrowserSessionError.storageLimitReached) {
        try reopened.save("abcd", to: first, revision: 1)
    }
    #expect(try Data(contentsOf: file) == original)
    try reopened.save("xyz", to: first, revision: 1)
    try reopened.save("xy", to: first, revision: 2)
    try editor.save("abcd", to: second, revision: 1)
    let other = directory.appendingPathComponent(second.uuidString + ".json")
    let combined = try Data(contentsOf: file).count + Data(contentsOf: other).count
    #expect(combined == quota)
}

@MainActor
@Test func directoryQuotaCountsLegacySnapshotsAndReclaimsExpiredBytes() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let old = directory.appendingPathComponent(UUID().uuidString + ".json")
    let unrelated = directory.appendingPathComponent("settings.json")
    let legacy: [String: Any] = ["revision": 1, "state": String(repeating: "x", count: 128)]
    let bytes = try JSONSerialization.data(withJSONObject: legacy)
    try bytes.write(to: old)
    try bytes.write(to: unrelated)
    let editor = try Editor(directory, maximumStorageBytes: bytes.count)
    let visitor = UUID()
    let newFile = directory.appendingPathComponent(visitor.uuidString + ".json")
    #expect(throws: BrowserSessionError.storageLimitReached) { try editor.save("New", to: visitor) }
    #expect(!FileManager.default.fileExists(atPath: newFile.path))
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -90_000)],
        ofItemAtPath: old.path)
    try editor.save("New", to: visitor)
    #expect(!FileManager.default.fileExists(atPath: old.path))
    #expect(try Data(contentsOf: unrelated) == bytes)
}

@MainActor
@Test func brokenUsageEstimateCannotBypassTheDirectoryLimit() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let id = UUID()
    try Editor(directory).save("abc", to: id)
    let file = directory.appendingPathComponent(id.uuidString + ".json")
    let original = try Data(contentsOf: file)
    let usage = directory.appendingPathComponent("session-storage")
    try Data(#"{"bytes":1"#.utf8).write(to: usage)
    let editor = try Editor(directory, maximumStorageBytes: original.count)
    #expect(throws: BrowserSessionError.storageLimitReached) { try editor.save("abc", to: UUID()) }
    #expect(try Data(contentsOf: file) == original)
    // A lowered budget still lets a visitor reduce the existing snapshot.
    try Editor(directory, maximumStorageBytes: 1).save("x", to: id, revision: 1)
    #expect(try Data(contentsOf: file).count < original.count)
}

@MainActor
@Test func storageLimitsMustBePositive() {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    for invalid in [0, -1] {
        #expect(throws: POSIXError.self) { try Editor(directory, maximumSnapshotBytes: invalid) }
        #expect(throws: POSIXError.self) { try Editor(directory, maximumStorageBytes: invalid) }
    }
}
