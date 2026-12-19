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
}

@MainActor
public protocol BrowserSessionHandling: Sendable {
    var cookieSigner: SessionCookieSigner { get }
    func document(for id: UUID) throws -> String
    func send(_ event: BrowserEvent, session id: UUID) throws -> BrowserResult
    func send(_ event: BrowserEvent, session id: UUID) async throws -> BrowserResult
}

/// Handles browser requests using a saved snapshot of the session's `Codable` state.
///
/// - Important: Each event runs on a temporary view. The response is rendered
///   from a fresh view, so changes to view-local `@State` are lost even before
///   the next request. Store persistent values in the session state and pass
///   bindings to child views with `@Binding`. Debug builds warn on standard
///   error when an event updates local `@State`.
///
/// A file lock spans the read, action, and save across separate CGI processes.
@MainActor
public struct BrowserSession<State: Codable, Content: View>: BrowserSessionHandling {
    public let cookieSigner: SessionCookieSigner
    private let directory: URL
    private let maximumSessions: Int
    private let eventPath: String
    private let title: String
    private let heading: String
    private let stylesheet: String?
    private let initialState: () -> State
    private let scope: (State) -> String
    private let content: (Binding<State>) -> Content
    private let lifetime: TimeInterval = 86_400

    #if DEBUG
    var logWarning: (String) -> Void = { message in
        FileHandle.standardError.write(Data("BrowserSession warning: \(message)\n".utf8))
    }
    #endif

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
    public init(
        directory: URL,
        eventPath: String,
        title: String,
        heading: String? = nil,
        stylesheet: String? = nil,
        maximumSessions: Int = 1_000,
        initialState: @escaping () -> State,
        scope: @escaping (State) -> String = { _ in "" },
        content: @escaping (Binding<State>) -> Content
    ) throws {
        guard maximumSessions > 0 else { throw POSIXError(.EINVAL) }
        self.directory = directory
        self.maximumSessions = maximumSessions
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

    public func document(for id: UUID) throws -> String {
        cleanUpOccasionally()
        let snapshot = try read(stateFile(id)) ?? Snapshot(state: initialState())
        return BrowserPage.document(title: title, heading: heading,
            eventPath: eventPath, stylesheet: stylesheet, fragment: render(snapshot, dark: false))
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

        let result = try lock.withLock(waiting: waiting) { () -> BrowserResult? in
            guard let snapshot = try read(file) else { return nil }
            return try apply(event, to: snapshot, at: file)
        }
        if let result {
            cleanUpOccasionally()
            return result
        }

        // Release the session lock before admission, which may prune other sessions.
        return try SessionLock(directory: directory).withLock(waiting: waiting) {
            let count = try pruneAndCountSessions()
            let fresh = stateFile(id)
            return try lock.withLock(waiting: waiting) {
                // Another request may have created this session in the meantime.
                let existing = try read(fresh)
                guard existing != nil || count < maximumSessions else {
                    throw BrowserSessionError.capacityReached
                }
                return try apply(event, to: existing ?? Snapshot(state: initialState()), at: fresh)
            }
        }
    }

    private func apply(_ event: BrowserEvent, to snapshot: Snapshot, at file: URL) throws -> BrowserResult {
        guard snapshot.revision == event.revision else {
            let html = render(snapshot, dark: event.dark)
            return snapshot.acknowledges(event) ? .fragment(html) : .stale(html)
        }
        let state = RequestState(snapshot.state)
        let view = makeView(state, dark: event.dark)
        _ = view.render()
        guard dispatch(event, to: view) else { return .invalid }
        let next = Snapshot(revision: snapshot.revision + 1, state: state.value, lastRequestID: event.requestID)
        try JSONEncoder().encode(next).write(to: file, options: .atomic)
        return .fragment(render(next, dark: event.dark))
    }

    private func dispatch(_ event: BrowserEvent, to view: ServerView<Content>) -> Bool {
        #if DEBUG
        let observations = view.observeLocalStateChanges { [logWarning] property in
            logWarning("This event updated @State \(property). The response uses a fresh view. "
                + "Use the session binding to keep this change.")
        }
        defer { observations.forEach { $0.cancel() } }
        #endif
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
        _ = try? SessionLock(directory: directory).withLock(waiting: false) { try pruneAndCountSessions() }
    }

    private func pruneAndCountSessions() throws -> Int {
        let files = try FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey])
        var count = 0
        for file in files where file.pathExtension == "json" {
            guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
                try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
            else { continue }
            if try isCurrent(file) {
                count += 1
                continue
            }
            do {
                try SessionLock(directory: directory, session: id).withLock(waiting: false) {
                    // Recreate the URL so Foundation fetches a fresh modification date.
                    if try isCurrent(URL(fileURLWithPath: file.path)) {
                        count += 1
                    } else {
                        try FileManager.default.removeItem(at: file)
                    }
                }
            } catch is SessionLock.Busy {
                // An active writer may renew this snapshot. Keep its slot until the next sweep.
                count += 1
            }
        }
        return count
    }
}
