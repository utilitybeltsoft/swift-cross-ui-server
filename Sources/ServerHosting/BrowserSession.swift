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

@MainActor
public protocol BrowserSessionHandling: Sendable {
    func document(for id: UUID) throws -> String
    func send(_ event: BrowserEvent, session id: UUID) throws -> BrowserResult
}

/// Both HTTP entry points run one event against a snapshot. The shared host
/// starts separate CGI processes, so the file lock spans read, action and save.
@MainActor
public struct BrowserSession<State: Codable, Content: View>: BrowserSessionHandling {
    private let directory: URL
    private let eventPath: String
    private let title: String
    private let heading: String
    private let stylesheet: String?
    private let initialState: () -> State
    private let scope: (State) -> String
    private let content: (Binding<State>) -> Content
    private let lifetime: TimeInterval = 86_400

    private struct Snapshot: Codable {
        var revision = 0
        var state: State
    }

    /// Rebuilds a view from a saved value on each request. Bind changes that
    /// should survive the request to the state passed to the content closure.
    /// Missing, expired, or undecodable snapshots start from `initialState`.
    /// The next accepted event saves the new state.
    public init(
        directory: URL,
        eventPath: String,
        title: String,
        heading: String? = nil,
        stylesheet: String? = nil,
        initialState: @escaping () -> State,
        scope: @escaping (State) -> String = { _ in "" },
        content: @escaping (Binding<State>) -> Content
    ) throws {
        self.directory = directory
        self.eventPath = eventPath
        self.title = title
        self.heading = heading ?? title
        self.stylesheet = stylesheet
        self.initialState = initialState
        self.scope = scope
        self.content = content
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
    }

    public func document(for id: UUID) throws -> String {
        if Int.random(in: 0..<64) == 0 { try? removeExpiredSessions() }
        let file = stateFile(id)
        let snapshot = try read(file)
        return BrowserPage.document(title: title, heading: heading,
            eventPath: eventPath, stylesheet: stylesheet, fragment: render(snapshot, dark: false))
    }

    public func send(_ event: BrowserEvent, session id: UUID) throws -> BrowserResult {
        let file = stateFile(id)
        return try withLock(for: file) {
            var snapshot = try read(file)
            guard snapshot.revision == event.revision else {
                return .stale(render(snapshot, dark: event.dark))
            }
            let state = RequestState(snapshot.state)
            let view = makeView(state, dark: event.dark)
            _ = view.render()
            guard view.dispatch(event.action, event: event.event, value: event.value) else { return .invalid }
            snapshot.state = state.value
            snapshot.revision += 1
            try JSONEncoder().encode(snapshot).write(to: file, options: .atomic)
            return .fragment(render(snapshot, dark: event.dark))
        }
    }

    private func render(_ snapshot: Snapshot, dark: Bool) -> String {
        let view = makeView(RequestState(snapshot.state), dark: dark)
        return BrowserPage.fragment(view.render(), revision: snapshot.revision, scope: scope(snapshot.state))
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

    private func read(_ file: URL) throws -> Snapshot {
        guard try isCurrent(file) else { return Snapshot(state: initialState()) }
        do {
            return try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile, is DecodingError {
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

    private func removeExpiredSessions() throws {
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        for file in files where file.pathExtension == "json" {
            guard try !isCurrent(file) else { continue }
            try withLock(for: file) {
                // Recreate the URL so Foundation fetches a fresh modification date.
                if try !isCurrent(URL(fileURLWithPath: file.path)) {
                    try? FileManager.default.removeItem(at: file)
                }
            }
        }
    }

    private func withLock<Result>(for file: URL, _ action: () throws -> Result) throws -> Result {
        #if canImport(Darwin) || canImport(Musl) || canImport(Glibc)
        // Sessions with the same first hexadecimal digit share one of 16 lock
        // files. The lock files stay put while snapshots are replaced atomically.
        let bucket = String(file.lastPathComponent.prefix(1))
        let lockPath = directory.appendingPathComponent("lock-\(bucket)").path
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
