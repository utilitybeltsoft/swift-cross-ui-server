import Foundation
@testable import ServerHosting
import Testing

@Test func freshHandlersShareTheCountAndOnlyRecheckTheLimitedClient() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let start = Date(timeIntervalSince1970: 1000)
    var live = Set<String>()
    var sweeps = 0
    var inspected: [UUID] = []
    func open(after seconds: TimeInterval = 0) throws -> SessionAdmissions {
        try SessionAdmissions(directory: directory, maximumSessions: 100, now: start.addingTimeInterval(seconds)) {
            sweeps += 1
            return live
        }
    }
    func create(_ id: UUID, client: Data?) throws {
        var records = try open()
        try records.admit(id, client: client, maximum: 1, perMinute: 1, now: start) {
            inspected.append($0)
            return live.contains($0.uuidString)
        }
        try records.save()
        live.insert(id.uuidString)
    }

    // Two distinct clients in the same bucket must have independent limits.
    let first = UUID()
    try create(first, client: Data([1, 1]))
    try create(UUID(), client: Data([1, 2]))
    try create(UUID(), client: nil)
    for index in 2...32 { try create(UUID(), client: Data([UInt8(index)])) }
    #expect(sweeps == 1)
    #expect(inspected.isEmpty)
    #expect(throws: BrowserSessionError.clientLimitReached) { try create(UUID(), client: Data([1, 1])) }
    #expect(inspected == [first])
    #expect(sweeps == 1)

    _ = try open(after: 301)
    #expect(sweeps == 2)
    _ = try open(after: 302)
    #expect(sweeps == 2)
}

@Test func upgradesTheOldLedgerAndRebuildsAfterLosingTheCount() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("session-admissions")
    let existing = UUID()
    let client = Data([9])
    let entry: [String: Any] = ["client": client.base64EncodedString(), "created": Date().timeIntervalSinceReferenceDate]
    try JSONSerialization.data(withJSONObject: [existing.uuidString: entry]).write(to: file)
    let anonymous = UUID()
    var live = Set([existing.uuidString, anonymous.uuidString])
    func admit(client: Data?, limit: Int) throws {
        let id = UUID()
        var records = try SessionAdmissions(directory: directory, maximumSessions: limit) { live }
        try records.admit(id, client: client, maximum: 1, perMinute: 1) {
            live.contains($0.uuidString)
        }
        try records.save()
        live.insert(id.uuidString)
    }
    #expect(throws: BrowserSessionError.clientLimitReached) { try admit(client: client, limit: 3) }
    try admit(client: nil, limit: 3)
    #expect(throws: BrowserSessionError.capacityReached) { try admit(client: nil, limit: 3) }
    try Data("truncated".utf8).write(to: file)
    #expect(throws: BrowserSessionError.capacityReached) { try admit(client: nil, limit: 3) }
    try FileManager.default.removeItem(at: file)
    #expect(throws: BrowserSessionError.clientLimitReached) { try admit(client: client, limit: 4) }
    live.remove(existing.uuidString)
    try admit(client: client, limit: 3)
}
