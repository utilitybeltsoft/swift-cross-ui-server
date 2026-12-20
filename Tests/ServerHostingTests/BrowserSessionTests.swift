import Foundation
import ServerBackend
@testable import ServerHosting
import SwiftCrossUI
import Testing

private struct Counter: Codable {
    var count = 0
    var step = 1
}

private func firstAction(in page: String) throws -> String {
    let attribute = try #require(page.range(of: "data-action=\""))
    return String(page[attribute.upperBound...].prefix { $0 != "\"" })
}

@MainActor
@Test(arguments: [
    #"{"revision":3,"state":{"count":8}}"#, // Saved before step was added.
    #"{"revision":3,"state":"#, // Truncated JSON.
])
func recoversFromUndecodableSnapshots(_ saved: String) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let session = try BrowserSession(directory: directory, eventPath: "/events", title: "Counter",
        initialState: { Counter() }
    ) { counter in
        Button("Count: \(counter.wrappedValue.count)") {
            counter.wrappedValue.count += counter.wrappedValue.step
        }
    }
    let id = UUID()
    let file = directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    try Data(saved.utf8).write(to: file)

    let page = try session.document(for: id)
    #expect(page.contains("Count: 0"))
    #expect(page.contains(#"data-revision="0""#))
    let action = try firstAction(in: page)
    func click(revision: Int) throws -> BrowserResult {
        try session.send(BrowserEvent(action: action, event: "click", value: "", revision: revision,
            dark: false), session: id)
    }

    guard case .stale(let current) = try click(revision: 3) else {
        Issue.record("An event from the old page should receive the reset state.")
        return
    }
    #expect(current.contains("Count: 0"))
    #expect(current.contains(#"data-revision="0""#))
    #expect(try Data(contentsOf: file) == Data(saved.utf8))

    guard case .fragment = try click(revision: 0) else {
        Issue.record("An event from the reset page should succeed.")
        return
    }
    let reloaded = try session.document(for: id)
    #expect(reloaded.contains("Count: 1"))
    #expect(reloaded.contains(#"data-revision="1""#))
}

@MainActor
@Test func lostRepliesCanBeRecoveredWithoutRepeatingAnAction() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let id = UUID()
    let file = directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    var clicks = 0
    let session = try BrowserSession(directory: directory, eventPath: "/events", title: "Counter",
        initialState: { 0 }
    ) { count in
        Button("Count: \(count.wrappedValue)") {
            clicks += 1
            count.wrappedValue += 1
        }
    }
    let page = try session.document(for: id)
    #expect(page.contains("data-browser-resync"))
    let action = try firstAction(in: page)
    let requestID = UUID()
    let click = BrowserEvent(action: action, event: "click", value: "", revision: 0, dark: false,
        requestID: requestID)
    func resync(_ requestID: UUID?) throws -> BrowserResult {
        try session.send(BrowserEvent(action: "", event: BrowserEvent.resync, value: "", revision: 0,
            dark: false, requestID: requestID), session: id)
    }
    guard case .fragment(let before) = try resync(requestID) else {
        Issue.record("Expected the unsaved state.")
        return
    }
    #expect(before.contains("Count: 0"))
    #expect(!FileManager.default.fileExists(atPath: file.path))

    _ = try session.send(click, session: id)
    let saved = try Data(contentsOf: file)
    guard case .fragment(let retried) = try session.send(click, session: id),
        case .fragment(let recovered) = try resync(requestID),
        case .stale = try resync(UUID()),
        case .stale = try resync(nil) else {
        Issue.record("Only the committed request should be acknowledged.")
        return
    }
    #expect(retried == recovered)
    #expect(recovered.contains("Count: 1"))
    #expect(recovered.contains(#"data-revision="1""#))
    #expect(!recovered.contains(requestID.uuidString))
    #expect(try Data(contentsOf: file) == saved)
    #expect(clicks == 1)

    _ = try session.send(BrowserEvent(action: action, event: "click", value: "", revision: 1,
        dark: false, requestID: UUID()), session: id)
    guard case .stale(let latest) = try resync(requestID) else {
        Issue.record("A later change must invalidate the earlier acknowledgement.")
        return
    }
    #expect(latest.contains("Count: 2"))
    #expect(clicks == 2)
}

@MainActor
@Test(arguments: [true, false])
func passwordIsAvailableDuringSubmitAndClearedBeforeSaving(withButton: Bool) throws {
    struct Login: Codable {
        var password = ""
        var accepted = false
        var submissions = 0
    }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let secret = "  example-π🔒<&>  "
    let id = UUID()
    let session = try BrowserSession(directory: directory, eventPath: "/events", title: "Sign in",
        initialState: { Login() }
    ) { login in
        VStack {
            let submit = {
                login.wrappedValue.accepted = login.wrappedValue.password == secret
                login.wrappedValue.submissions += 1
            }
            if withButton {
                SecureField("Password", text: login.password).webSubmitButton("Sign in", action: submit)
            } else {
                SecureField("Password", text: login.password).onSubmit(perform: submit)
            }
            Text(login.wrappedValue.accepted ? "Accepted" : "Pending")
        }
    }
    let page = try session.document(for: id)
    #expect(page.contains(#"data-events="password-submit""#))
    #expect(!page.contains(" value="))
    let action = try firstAction(in: page)
    func send(_ event: String, _ value: String) throws -> BrowserResult {
        try session.send(BrowserEvent(action: action, event: event, value: value, revision: 0,
            dark: false), session: id)
    }
    for event in ["input", "submit"] {
        guard case .invalid = try send(event, secret) else {
            Issue.record("A password field accepted an ordinary text event.")
            return
        }
    }
    guard case .invalid = try send(BrowserEvent.passwordSubmit, String(repeating: "é", count: 513)) else {
        Issue.record("An oversized password reached the handler.")
        return
    }
    guard case .fragment(let html) = try send(BrowserEvent.passwordSubmit, secret) else {
        Issue.record("The password was not submitted.")
        return
    }
    #expect(html.contains("Accepted"))
    #expect(!html.contains("example-"))
    #expect(!html.contains(" value="))
    guard case .stale = try send(BrowserEvent.passwordSubmit, secret) else {
        Issue.record("A stale submission ran twice.")
        return
    }
    let file = directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    struct Saved: Decodable { var state: Login }
    let saved = try JSONDecoder().decode(Saved.self, from: Data(contentsOf: file)).state
    #expect(saved.accepted)
    #expect(saved.submissions == 1)
    #expect(saved.password.isEmpty)
}

@MainActor
@Test func limitsSnapshotsAndReclaimsExpiredCapacityOnPost() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    var actions = 0
    let session = try BrowserSession(directory: directory, eventPath: "/events", title: "Counter",
        maximumSessions: 1, initialState: { 0 }
    ) { count in
        Button("Count: \(count.wrappedValue)") {
            actions += 1
            count.wrappedValue += 1
        }
    }
    let first = UUID()
    let second = UUID()
    let action = try firstAction(in: session.document(for: first))
    func click(_ id: UUID, revision: Int = 0) throws -> BrowserResult {
        try session.send(BrowserEvent(action: action, event: "click", value: "", revision: revision,
            dark: false), session: id)
    }
    func file(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    }

    _ = try click(first)
    #expect(throws: BrowserSessionError.capacityReached) { try click(second) }
    #expect(!FileManager.default.fileExists(atPath: file(second).path))
    #expect(actions == 1)
    _ = try click(first, revision: 1)
    #expect(try session.document(for: first).contains("Count: 2"))

    let unrelated = directory.appendingPathComponent("settings.json")
    try Data("{}".utf8).write(to: unrelated)
    for url in [file(first), unrelated] {
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -90_000)],
            ofItemAtPath: url.path)
    }
    _ = try click(second)
    #expect(actions == 3)
    #expect(!FileManager.default.fileExists(atPath: file(first).path))
    #expect(FileManager.default.fileExists(atPath: unrelated.path))
    #expect(try session.document(for: second).contains("Count: 1"))
}

@MainActor
@Test func signedCookieChurnLeavesRoomForOtherAddresses() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    var actions = 0
    func open() throws -> any BrowserSessionHandling {
        try BrowserSession(directory: directory, eventPath: "/events", title: "Counter",
            maximumSessions: 50, initialState: { 0 }
        ) { count in
            Button("Count: \(count.wrappedValue)") {
                actions += 1
                count.wrappedValue += 1
            }
        }
    }
    let session = try open()
    let ids = (0..<80).map { _ in session.cookieSigner.session(for: nil, name: "app").id }
    let action = try firstAction(in: session.document(for: ids[0]))
    let click = BrowserEvent(action: action, event: "click", value: "", revision: 0, dark: false)
    let address = "192.0.2.1"
    for id in ids.prefix(5) {
        _ = try session.forClient(at: address).send(click, session: id)
    }
    // CGI creates a fresh handler on each request.
    let reopened = try open().forClient(at: address)
    for id in ids.dropFirst(5) {
        #expect(throws: BrowserSessionError.clientLimitReached) { try reopened.send(click, session: id) }
    }
    #expect(actions == 5)
    let other = session.forClient(at: "192.0.2.2")
    _ = try other.send(click, session: ids[5])
    let update = BrowserEvent(action: action, event: "click", value: "", revision: 1, dark: false)
    _ = try reopened.send(update, session: ids[0])
    _ = try reopened.send(update, session: ids[5])
    #expect(actions == 8)
    #expect(try session.document(for: ids[0]).contains("Count: 2"))
    #expect(try session.document(for: ids[5]).contains("Count: 2"))
    let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
    #expect(files.filter { $0.hasSuffix(".json") }.count == 6)
    for name in files where name.hasPrefix("session-admissions") {
        #expect(try !String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8).contains(address))
    }
}

@MainActor
@Test func onlyNewSuccessfulSavesUseClientCapacity() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let session = try BrowserSession(directory: directory, eventPath: "/events", title: "Counter",
        maximumSessionsPerClient: 2, maximumNewSessionsPerMinute: 1, initialState: { 0 }
    ) { count in
        Button("Count: \(count.wrappedValue)") { count.wrappedValue += 1 }
    }.forClient(at: "192.0.2.1")
    let id = UUID()
    let action = try firstAction(in: session.document(for: id))
    let click = BrowserEvent(action: action, event: "click", value: "", revision: 0, dark: false, requestID: UUID())
    let invalid = BrowserEvent(action: "bad", event: "click", value: "", revision: 0, dark: false)
    let stale = BrowserEvent(action: action, event: "click", value: "", revision: 1, dark: false)
    let resync = BrowserEvent(action: "", event: BrowserEvent.resync, value: "", revision: 0, dark: false)
    guard case .invalid = try session.send(invalid, session: UUID()),
        case .stale = try session.send(stale, session: UUID()),
        case .fragment = try session.send(click, session: id),
        case .fragment = try session.send(click, session: id),
        case .fragment = try session.send(resync, session: UUID()) else {
        Issue.record("Expected normal event and recovery handling.")
        return
    }
    #expect(try session.document(for: id).contains("Count: 1"))
    #expect(throws: BrowserSessionError.clientLimitReached) { try session.send(click, session: UUID()) }

    let file = directory.appendingPathComponent(id.uuidString + ".json")
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -90_000)],
        ofItemAtPath: file.path)
    _ = try session.send(click, session: UUID())
    #expect(!FileManager.default.fileExists(atPath: file.path))
    let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
    for name in files where name.hasPrefix("session-admissions") {
        #expect(try !String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8).contains(id.uuidString))
    }
}

@Test func clientAdmissionUsesARollingMinute() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let client = Data([1])
    let start = Date(timeIntervalSince1970: 59)
    func admit(after seconds: TimeInterval) throws {
        let now = start.addingTimeInterval(seconds)
        var records = try SessionAdmissions(directory: directory, now: now) { [] }
        try records.admit(UUID(), client: client, maximum: 2,
            perMinute: 1, now: now, keep: { _ in true })
        try records.save()
    }
    try admit(after: 0)
    #expect(throws: BrowserSessionError.clientLimitReached) { try admit(after: 59) }
    try admit(after: 60)
    #expect(throws: BrowserSessionError.clientLimitReached) { try admit(after: 120) }
}

@MainActor
@Test func expiredAndMissingSnapshotsReleaseTheirClientSlots() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try BrowserSession(directory: directory, eventPath: "/events", title: "Counter",
        maximumSessions: 10, maximumSessionsPerClient: 1, initialState: { 0 }
    ) { count in
        Button("Count: \(count.wrappedValue)") { count.wrappedValue += 1 }
    }
    let first = store.forClient(at: "192.0.2.1")
    let second = store.forClient(at: "192.0.2.2")
    let id = UUID()
    let file = directory.appendingPathComponent(id.uuidString + ".json")
    let action = try firstAction(in: store.document(for: id))
    let click = BrowserEvent(action: action, event: "click", value: "", revision: 0, dark: false)
    _ = try first.send(click, session: id)
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -90_000)],
        ofItemAtPath: file.path)
    // A returning cookie can start a new session at a different address.
    _ = try second.send(click, session: id)
    _ = try first.send(click, session: UUID())
    #expect(throws: BrowserSessionError.clientLimitReached) { try second.send(click, session: UUID()) }

    // Model a reservation whose snapshot write never completed.
    try FileManager.default.removeItem(at: file)
    _ = try second.send(click, session: UUID())
    #expect(throws: BrowserSessionError.clientLimitReached) { try second.send(click, session: UUID()) }
}

@MainActor
@Test func propagatesSnapshotReadErrors() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let session = try BrowserSession(directory: directory, eventPath: "/events", title: "Counter",
        initialState: { Counter() }
    ) { _ in Text("Counter") }
    let id = UUID()
    let file = directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)

    #expect(throws: CocoaError.self) { try session.document(for: id) }
}

private struct CounterButton: View {
    @State private var local = 0
    let saved: Binding<Int>
    let useLocalState: Bool

    var body: some View {
        Button("Count: \(useLocalState ? local : saved.wrappedValue)") {
            if useLocalState {
                // Multiple writes to the same property should produce one warning.
                local += 1
                local += 1
            } else {
                saved.wrappedValue += 1
            }
        }
    }
}

@MainActor
@Test(arguments: [true, false])
func onlySessionBindingsSurviveAnEvent(useLocalState: Bool) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    var session = try BrowserSession(directory: directory, eventPath: "/events", title: "Counter",
        initialState: { 0 }
    ) { saved in
        VStack { CounterButton(saved: saved, useLocalState: useLocalState) }
    }
    var warnings: [String] = []
    session.logWarning = { warnings.append($0) }
    let id = UUID()
    let action = try firstAction(in: session.document(for: id))
    for revision in 0..<3 {
        let event = BrowserEvent(action: action, event: "click", value: "", revision: revision, dark: false)
        guard case .fragment(let html) = try session.send(event, session: id) else {
            Issue.record("Expected a counter update.")
            return
        }
        #expect(html.contains("Count: \(useLocalState ? 0 : revision + 1)"))
    }
    #expect(warnings.count == (useLocalState ? 3 : 0))
    #expect(warnings.allSatisfy { $0.contains("@State CounterButton.local") && $0.contains("session binding") })
}

@MainActor
@Test func frameworkStateInOnChangeDoesNotWarn() throws {
    final class Model: SwiftCrossUI.ObservableObject, Equatable {
        let didChange = SwiftCrossUI.Publisher()
        static func == (lhs: Model, rhs: Model) -> Bool { lhs === rhs }
    }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = Model()
    var session = try BrowserSession(directory: directory, eventPath: "/events", title: "Observe",
        initialState: { 0 }
    ) { count in
        Button("Count: \(count.wrappedValue)") {
            // onChange's internal @State forwards the model's notification.
            model.didChange.send()
            count.wrappedValue += 1
        }.onChange(of: model) {}
    }
    var warnings: [String] = []
    session.logWarning = { warnings.append($0) }
    let id = UUID()
    let action = try firstAction(in: session.document(for: id))
    let event = BrowserEvent(action: action, event: "click", value: "", revision: 0, dark: false)
    _ = try session.send(event, session: id)
    #expect(try session.document(for: id).contains("Count: 1"))
    #expect(warnings.isEmpty)
}
