import Foundation
import ServerBackend
#if canImport(Darwin)
import Darwin
#elseif canImport(Musl)
import Musl
#else
import Glibc
#endif

public struct GalleryEvent: Decodable, Sendable {
    public let action: String
    public let event: String
    public let value: String
    public let revision: Int
    public let dark: Bool

    public init(action: String, event: String, value: String, revision: Int, dark: Bool) {
        self.action = action
        self.event = event
        self.value = value
        self.revision = revision
        self.dark = dark
    }
}

public enum GalleryResult: Sendable {
    case fragment(String)
    case stale(String)
    case invalid
}

/// Both HTTP entry points run one event against a snapshot. The shared host
/// starts separate CGI processes, so the file lock spans read, action and save.
@MainActor
public struct GallerySession {
    public static let cookieName = "swiftcrossui-gallery"
    private let directory: URL
    private let eventPath: String
    private static let lifetime: TimeInterval = 86_400

    private struct Snapshot: Codable {
        var revision = 0
        var state: GalleryState

        @MainActor init() { state = GalleryState() }
    }

    public init(directory: URL, eventPath: String) throws {
        self.directory = directory
        self.eventPath = eventPath
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
    }

    public func document(for id: UUID) throws -> String {
        if Int.random(in: 0..<64) == 0 { try? removeExpiredSessions() }
        let file = stateFile(id)
        let snapshot = try read(file)
        return GalleryDocument.page(fragment: render(snapshot, dark: false))
    }

    public func send(_ event: GalleryEvent, session id: UUID) throws -> GalleryResult {
        let file = stateFile(id)
        return try withLock(for: file) {
            var snapshot = try read(file)
            guard snapshot.revision == event.revision else {
                return .stale(render(snapshot, dark: event.dark))
            }
            let model = GalleryModel(snapshot.state)
            let view = ServerView(GalleryPage(model: model), eventPath: eventPath, dark: event.dark)
            _ = view.render()
            guard view.dispatch(event.action, event: event.event, value: event.value) else { return .invalid }
            snapshot.state = model.state
            snapshot.revision += 1
            try JSONEncoder().encode(snapshot).write(to: file, options: .atomic)
            return .fragment(render(snapshot, dark: event.dark))
        }
    }

    private func render(_ snapshot: Snapshot, dark: Bool) -> String {
        let model = GalleryModel(snapshot.state)
        let view = ServerView(GalleryPage(model: model), eventPath: eventPath, dark: dark)
        return """
            <div data-revision="\(snapshot.revision)">\(view.render())</div>
            """
    }

    private func stateFile(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    }

    private func read(_ file: URL) throws -> Snapshot {
        guard try isCurrent(file) else { return Snapshot() }
        do {
            return try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            return Snapshot()
        }
    }

    private func isCurrent(_ file: URL) throws -> Bool {
        do {
            let modified = try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            return modified.map { Date().timeIntervalSince($0) < Self.lifetime } ?? false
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
    }
}
