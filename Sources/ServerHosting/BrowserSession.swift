import Foundation
import ServerBackend
import SwiftCrossUI

public enum BrowserResult: Sendable {
    case fragment(String)
    case stale(String)
    case invalid
}

public enum BrowserSessionError: Error {
    case capacityReached
    case clientLimitReached
}

/// A session store for CGI or a custom HTTP host. The host verifies the
/// session cookie before passing a visitor's ID to these methods.
@MainActor
public protocol BrowserSessionHandling: Sendable {
    /// Use the same private signing key across requests and server processes.
    var cookieSigner: SessionCookieSigner { get }

    /// Returns a handler scoped to the trusted peer address. The default
    /// returns `self` and applies no per-address limits.
    func forClient(at address: String?) -> Self
    func document(for id: UUID) throws -> String

    /// Handles a synchronous request, including events from `CGIHost`.
    func send(_ event: BrowserEvent, session id: UUID) throws -> BrowserResult

    /// Swift can use the synchronous implementation for both requirements.
    /// Provide this overload to suspend during waits instead of blocking
    /// other requests on the main actor.
    func send(_ event: BrowserEvent, session id: UUID) async throws -> BrowserResult
}

extension BrowserSessionHandling {
    public func forClient(at address: String?) -> Self { self }
}

/// Handles browser requests using a saved snapshot of the session's `Codable` state.
///
/// - Important: Each event runs on a temporary view. The response is rendered
///   from a fresh view, so changes to view-local `@State` are lost even before
///   the next request. Store persistent values in the session state and pass
///   bindings to child views with `@Binding`. Both debug and release builds
///   warn on standard error when an event updates an app view's local `@State`.
///
/// A file lock spans the read, action, and save across separate CGI processes.
@MainActor
public struct BrowserSession<State: Codable, Content: View>: BrowserSessionHandling {
    public let cookieSigner: SessionCookieSigner
    private let directory: URL
    private let maximumSessions: Int
    private let maximumSessionsPerClient: Int
    private let maximumNewSessionsPerMinute: Int
    private var clientAddress: String?
    private let eventPath: String
    private let title: String
    private let heading: String
    private let stylesheet: String?
    private let initialState: () -> State
    private let scope: (State) -> String
    private let content: (Binding<State>) -> Content
    private let lifetime: TimeInterval = 86_400

    var logWarning: (String) -> Void = { message in
        FileHandle.standardError.write(Data("BrowserSession warning: \(message)\n".utf8))
    }

    private struct Snapshot: Codable {
        var revision = 0
        var state: State
        var lastRequestID: UUID?

        // Only the immediately preceding save can acknowledge a lost reply.
        func acknowledges(_ event: BrowserEvent) -> Bool {
            revision > 0 && event.revision == revision - 1
                && lastRequestID != nil && event.requestID == lastRequestID
        }
    }

    /// Rebuilds a view from a saved value on each request. Bind changes that
    /// should survive the request to the state passed to the content closure.
    /// Missing, expired, or undecodable snapshots start from `initialState`.
    /// The next accepted event saves the new state.
    /// Use a private directory outside the web root. It holds the signing key
    /// and up to `maximumSessions` snapshots. Existing sessions stay writable at capacity.
    /// When the host supplies a client address, it can create up to 10 new
    /// sessions per minute and hold 10% of the slots (at least one) by default.
    public init(
        directory: URL,
        eventPath: String,
        title: String,
        heading: String? = nil,
        stylesheet: String? = nil,
        maximumSessions: Int = 1_000,
        maximumSessionsPerClient: Int? = nil,
        maximumNewSessionsPerMinute: Int = 10,
        initialState: @escaping () -> State,
        scope: @escaping (State) -> String = { _ in "" },
        content: @escaping (Binding<State>) -> Content
    ) throws {
        let perClient = maximumSessionsPerClient ?? max(1, maximumSessions / 10)
        guard maximumSessions > 0, perClient > 0, maximumNewSessionsPerMinute > 0 else {
            throw POSIXError(.EINVAL)
        }
        self.directory = directory
        self.maximumSessions = maximumSessions
        self.maximumSessionsPerClient = perClient
        self.maximumNewSessionsPerMinute = maximumNewSessionsPerMinute
        self.eventPath = eventPath
        self.title = title
        self.heading = heading ?? title
        self.stylesheet = stylesheet
        self.initialState = initialState
        self.scope = scope
        self.content = content
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        self.cookieSigner = try SessionCookieSigner(directory: directory)
    }

    /// Scope a request to the host's trusted peer address. Existing sessions
    /// can still be used when their owners move to a different network.
    public func forClient(at address: String?) -> Self {
        var copy = self
        copy.clientAddress = address
        return copy
    }

    public func document(for id: UUID) throws -> String {
        cleanUpOccasionally()
        let snapshot = try read(stateFile(id)) ?? Snapshot(state: initialState())
        // The first GET doesn't tell us which scheme the browser will use.
        // The two views can differ in structure and action paths as well as color.
        let light = makeView(RequestState(snapshot.state), dark: false).render()
        let dark = makeView(RequestState(snapshot.state), dark: true).render()
        let shared = light.utf8.elementsEqual(dark.utf8)
        let pageScope = scope(snapshot.state)
        func fragment(_ html: String, dark: Bool?) -> String {
            BrowserPage.fragment(html, revision: snapshot.revision, scope: pageScope,
                dark: dark, supportsResync: true)
        }
        return BrowserPage.document(title: title, heading: heading, eventPath: eventPath, stylesheet: stylesheet,
            fragment: fragment(light, dark: shared ? nil : false),
            darkFragment: shared ? nil : fragment(dark, dark: true))
    }

    /// For single-request hosts such as CGI. Waits synchronously for file locks.
    public func send(_ event: BrowserEvent, session id: UUID) throws -> BrowserResult {
        try send(event, session: id, waiting: true)
    }

    /// Suspends between lock attempts so other requests can use the main actor.
    public func send(_ event: BrowserEvent, session id: UUID) async throws -> BrowserResult {
        var delay = 5
        while true {
            try Task.checkCancellation()
            do {
                return try send(event, session: id, waiting: false)
            } catch is SessionLock.Busy {
                // All descriptors have closed and no action has been dispatched.
                try await Task.sleep(for: .milliseconds(delay))
                delay = min(delay * 2, 100)
            }
        }
    }

    private func send(_ event: BrowserEvent, session id: UUID, waiting: Bool) throws -> BrowserResult {
        let file = stateFile(id)
        let lock = SessionLock(directory: directory, session: id)
        // Recovery and scheme changes only read an atomic snapshot, even at capacity.
        if event.event == BrowserEvent.colorScheme || event.event == BrowserEvent.resync {
            guard event.action.isEmpty, event.value.isEmpty else { return .invalid }
            // After a timeout, the previous CGI process may still be saving.
            let recovering = event.event == BrowserEvent.resync
            let saved = if recovering {
                try lock.withLock(waiting: waiting) { try read(file) }
            } else {
                try read(file)
            }
            let snapshot = saved ?? Snapshot(state: initialState())
            let html = render(snapshot, dark: event.dark)
            let acknowledged = recovering && snapshot.acknowledges(event)
            return snapshot.revision == event.revision || acknowledged ? .fragment(html) : .stale(html)
        }

        func updateExisting() throws -> BrowserResult? {
            try lock.withLock(waiting: waiting) {
                let fresh = stateFile(id)
                guard let snapshot = try read(fresh) else { return nil }
                return try apply(event, to: snapshot, at: fresh)
            }
        }
        if let result = try updateExisting() {
            cleanUpOccasionally()
            return result
        }

        // Only a first save needs admission. Never sweep while holding a session
        // lock: closing another descriptor for the same file releases POSIX locks.
        return try SessionLock(directory: directory).withLock(waiting: waiting) {
            let exists = FileManager.default.fileExists(atPath: file.path)
            if exists, let result = try updateExisting() { return result }
            var records = try SessionAdmissions(directory: directory, maximumSessions: maximumSessions,
                replacingExpired: exists, sweep: pruneSessions)
            let client = clientAddress.flatMap { $0.isEmpty ? nil : cookieSigner.admissionTag(for: $0) }
            try records.admit(id, client: client, maximum: maximumSessionsPerClient,
                perMinute: maximumNewSessionsPerMinute) { try keepSession($0, file: stateFile($0)) }
            return try lock.withLock(waiting: waiting) {
                try apply(event, to: Snapshot(state: initialState()), at: stateFile(id), admissions: records)
            }
        }
    }

    private func apply(_ event: BrowserEvent, to snapshot: Snapshot, at file: URL,
        admissions: SessionAdmissions? = nil
    ) throws -> BrowserResult {
        guard snapshot.revision == event.revision else {
            let html = render(snapshot, dark: event.dark)
            return snapshot.acknowledges(event) ? .fragment(html) : .stale(html)
        }
        let state = RequestState(snapshot.state)
        let view = makeView(state, dark: event.dark)
        _ = view.render()
        guard dispatch(event, to: view) else { return .invalid }
        let next = Snapshot(revision: snapshot.revision + 1, state: state.value, lastRequestID: event.requestID)
        let encoded = try JSONEncoder().encode(next)
        // Reserve capacity only for an accepted event, before publishing its snapshot.
        try admissions?.save()
        try encoded.write(to: file, options: .atomic)
        return .fragment(render(next, dark: event.dark))
    }

    private func dispatch(_ event: BrowserEvent, to view: ServerView<Content>) -> Bool {
        let observations = view.observeLocalStateChanges { [logWarning] property in
            logWarning("This event updated @State \(property). The response uses a fresh view. "
                + "Use the session binding to keep this change.")
        }
        defer { observations.forEach { $0.cancel() } }
        return view.dispatch(event.action, event: event.event, value: event.value)
    }

    private func render(_ snapshot: Snapshot, dark: Bool) -> String {
        let view = makeView(RequestState(snapshot.state), dark: dark)
        return BrowserPage.fragment(view.render(), revision: snapshot.revision, scope: scope(snapshot.state),
            dark: dark, supportsResync: true)
    }

    private func makeView(_ state: RequestState, dark: Bool) -> ServerView<Content> {
        let binding = Binding(get: { state.value }, set: { state.value = $0 })
        return ServerView(content(binding), dark: dark)
    }

    private final class RequestState {
        var value: State

        init(_ value: State) { self.value = value }
    }

    private func stateFile(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    }

    private func read(_ file: URL) throws -> Snapshot? {
        guard try isCurrent(file) else { return nil }
        do {
            return try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch is DecodingError {
            return Snapshot(state: initialState())
        }
    }

    private func isCurrent(_ file: URL) throws -> Bool {
        do {
            let modified = try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            return modified.map { Date().timeIntervalSince($0) < lifetime } ?? false
        } catch CocoaError.fileReadNoSuchFile {
            return false
        }
    }

    private func cleanUpOccasionally() {
        guard Int.random(in: 0..<64) == 0 else { return }
        _ = try? SessionLock(directory: directory).withLock(waiting: false) {
            try SessionAdmissions(directory: directory, sweep: pruneSessions)
        }
    }

    private func keepSession(_ id: UUID, file: URL) throws -> Bool {
        if try isCurrent(file) { return true }
        do {
            return try SessionLock(directory: directory, session: id).withLock(waiting: false) {
                // Fetch a fresh modification date in case a writer renewed the snapshot.
                let fresh = URL(fileURLWithPath: file.path)
                if try isCurrent(fresh) { return true }
                guard try fresh.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { return false }
                try FileManager.default.removeItem(at: fresh)
                return false
            }
        } catch is SessionLock.Busy {
            return true
        } catch CocoaError.fileReadNoSuchFile {
            // A previous admission may have reserved a slot without writing its snapshot.
            return false
        }
    }

    private func pruneSessions() throws -> Set<String> {
        let files = try FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey])
        var live = Set<String>()
        for file in files where file.pathExtension == "json" {
            guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
                try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
            else { continue }
            if try keepSession(id, file: file) { live.insert(id.uuidString) }
        }
        return live
    }
}
