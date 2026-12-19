import Foundation
import ServerBackend
import SwiftCrossUI
#if canImport(Darwin)
import Darwin
#elseif canImport(Musl)
import Musl
#elseif canImport(Glibc)
import Glibc
#endif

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

    public func send(_ event: BrowserEvent, session id: UUID) throws -> BrowserResult {
        let file = stateFile(id)
        // Recovery and scheme changes only read an atomic snapshot, even at capacity.
        if event.event == BrowserEvent.colorScheme || event.event == BrowserEvent.resync {
            guard event.action.isEmpty, event.value.isEmpty else { return .invalid }
            // After a timeout, the previous CGI process may still be saving.
            let recovering = event.event == BrowserEvent.resync
            let saved = if recovering {
                try withLock(for: file) { try read(file) }
            } else {
                try read(file)
            }
            let snapshot = saved ?? Snapshot(state: initialState())
            let html = render(snapshot, dark: event.dark)
            let acknowledged = recovering && snapshot.acknowledges(event)
            return snapshot.revision == event.revision || acknowledged ? .fragment(html) : .stale(html)
        }

        // Existing sessions only need their own bucket lock.
        let result = try withLock(for: file) { () -> BrowserResult? in
            guard let snapshot = try read(file) else { return nil }
            return try apply(event, to: snapshot, at: file)
        }
        if let result {
            cleanUpOccasionally()
            return result
        }

        // Serialize admission through the first atomic save. Always release the
        // bucket before taking this lock, since cleanup locks individual buckets.
        return try withLock(named: "admission") {
            let count = try pruneAndCountSessions()
            let fresh = stateFile(id)
            return try withLock(for: fresh) {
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
        return ServerView(content(binding), eventPath: eventPath, dark: dark)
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
        _ = try? withLock(named: "admission") { try pruneAndCountSessions() }
    }

    private func pruneAndCountSessions() throws -> Int {
        let files = try FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey])
        var count = 0
        for file in files where file.pathExtension == "json" {
            guard UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil,
                try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
            else { continue }
            if try isCurrent(file) {
                count += 1
                continue
            }
            try withLock(for: file) {
                // Recreate the URL so Foundation fetches a fresh modification date.
                if try isCurrent(URL(fileURLWithPath: file.path)) {
                    count += 1
                } else {
                    try FileManager.default.removeItem(at: file)
                }
            }
        }
        return count
    }

    private func withLock<Result>(for file: URL, _ action: () throws -> Result) throws -> Result {
        // Sessions with the same first hexadecimal digit share one of 16 lock
        // files. The lock files stay put while snapshots are replaced atomically.
        try withLock(named: String(file.lastPathComponent.prefix(1)), action)
    }

    private func withLock<Result>(named name: String, _ action: () throws -> Result) throws -> Result {
        #if canImport(Darwin) || canImport(Musl) || canImport(Glibc)
        let lockPath = directory.appendingPathComponent("lock-\(name)").path
        let descriptor = open(lockPath, O_CREAT | O_RDWR, 0o600)
        guard descriptor >= 0 else { throw POSIXError(.EIO) }
        defer { close(descriptor) }
        while lockf(descriptor, F_LOCK, 0) != 0 {
            guard errno == EINTR else { throw POSIXError(.EIO) }
        }
        return try action()
        #else
        throw CocoaError(.featureUnsupported)
        #endif
    }
}
