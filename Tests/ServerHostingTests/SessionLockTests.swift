import Foundation
import ServerBackend
@testable import ServerHosting
import SwiftCrossUI
import Testing

private let first = UUID(uuidString: "A0000000-0000-4000-8000-000000000001")!
private let second = UUID(uuidString: "A0000000-0000-4000-8000-000000000002")!

@MainActor
@Test func sessionLocksUseIndependentBytesWithoutAllocatingStoragePerVisitor() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    let a = SessionLock(directory: directory, session: first)
    let b = SessionLock(directory: directory, session: second)
    #expect(a.file == b.file)
    #expect(a.offset != b.offset)
    for _ in 0..<100 {
        try SessionLock(directory: directory, session: UUID()).withLock(waiting: false) {}
    }
    let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])
    #expect(files.count <= 16)
    for file in files {
        #expect(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize == 0)
    }
}

#if os(macOS) || os(Linux)
// POSIX record locks can only contend with locks held by a different process.
@MainActor
private func withExternalLock(_ lock: SessionLock, perform: () async throws -> Void) async throws {
    let holder = Process()
    let ready = Pipe()
    let release = Pipe()
    holder.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    holder.arguments = ["-c", """
        import fcntl, signal, sys
        signal.alarm(10)
        with open(sys.argv[1], 'a+b') as file:
            fcntl.lockf(file, fcntl.LOCK_EX, 1, int(sys.argv[2]))
            print('locked', flush=True)
            sys.stdin.read(1)
        """, lock.file.path, String(lock.offset)]
    holder.standardOutput = ready
    holder.standardInput = release
    try holder.run()
    defer {
        release.fileHandleForWriting.closeFile()
        holder.waitUntilExit()
        #expect(holder.terminationStatus == 0)
    }
    try #require(!ready.fileHandleForReading.availableData.isEmpty)
    try await perform()
}

@MainActor
private func counter(in directory: URL) throws -> (any BrowserSessionHandling, String) {
    let session = try BrowserSession(directory: directory,
        eventPath: "/events", title: "Counter", maximumSessions: 2, initialState: { 0 }
    ) { count in
        Button("Count: \(count.wrappedValue)") { count.wrappedValue += 1 }
    }
    let page = try session.document(for: first)
    let attribute = try #require(page.range(of: "data-action=\""))
    return (session, String(page[attribute.upperBound...].prefix { $0 != "\"" }))
}

@MainActor
@Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/python3")))
func waitingForOneSessionLetsOtherSessionsUseTheMainActor() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let (session, action) = try counter(in: directory)
    func click(_ revision: Int) -> BrowserEvent {
        BrowserEvent(action: action, event: "click", value: "", revision: revision, dark: false)
    }
    for id in [first, second] {
        _ = try await session.send(click(0), session: id)
    }

    try await withExternalLock(SessionLock(directory: directory, session: first)) {
        let (started, signal) = AsyncStream<Void>.makeStream()
        let blocked = Task { @MainActor in
            signal.finish()
            return try await session.send(click(1), session: first)
        }
        for await _ in started {}
        defer { blocked.cancel() }
        guard case .fragment(let html) = try await session.send(click(1), session: second) else {
            Issue.record("The other session did not advance")
            return
        }
        #expect(html.contains("Count: 2"))
        #expect(try session.document(for: first).contains("Count: 1"))
        blocked.cancel()
        await #expect(throws: CancellationError.self) { try await blocked.value }
    }
    guard case .fragment(let html) = try await session.send(click(1), session: first) else {
        Issue.record("A cancelled wait should leave the original revision usable")
        return
    }
    #expect(html.contains("Count: 2"))
}

@MainActor
@Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/python3")))
func waitingForStorageDoesNotRepeatAnActionOrBlockReads() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    var actions = 0
    let session = try BrowserSession(directory: directory, eventPath: "/events", title: "Counter",
        initialState: { 0 }
    ) { count in
        Button("Count: \(count.wrappedValue)") {
            actions += 1
            count.wrappedValue += 1
        }
    }
    let page = try session.document(for: first)
    let attribute = try #require(page.range(of: "data-action=\""))
    let action = String(page[attribute.upperBound...].prefix { $0 != "\"" })
    let click = BrowserEvent(action: action, event: "click", value: "", revision: 0, dark: false)
    try await withExternalLock(SessionLock(storageIn: directory)) {
        let (started, signal) = AsyncStream<Void>.makeStream()
        let blocked = Task { @MainActor in
            signal.finish()
            return try await session.send(click, session: first)
        }
        for await _ in started {}
        defer { blocked.cancel() }
        #expect(actions == 0)
        let otherPage = try session.document(for: second)
        #expect(otherPage.contains("Count: 0"))
        blocked.cancel()
        await #expect(throws: CancellationError.self) { try await blocked.value }
    }
    _ = try await session.send(click, session: first)
    #expect(actions == 1)
}

@MainActor
@Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/python3")))
func probingAnotherBytePreservesTheWritersLock() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let writer = SessionLock(directory: directory, session: first)
    let other = SessionLock(directory: directory, session: second)
    try writer.withLock(waiting: false) {
        try other.withLock(waiting: false) {}
        let probe = Process()
        probe.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        probe.arguments = ["-c", """
            import fcntl, sys
            with open(sys.argv[1], 'a+b') as file:
                try:
                    fcntl.lockf(file, fcntl.LOCK_EX | fcntl.LOCK_NB, 1, int(sys.argv[2]))
                except BlockingIOError:
                    sys.exit(0)
                sys.exit(1)
            """, writer.file.path, String(writer.offset)]
        try probe.run()
        probe.waitUntilExit()
        #expect(probe.terminationStatus == 0)
    }
}

@MainActor
@Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/python3")))
func cleanupReservesTheSlotOfABusyExpiredSession() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let (session, action) = try counter(in: directory)
    let click = BrowserEvent(action: action, event: "click", value: "", revision: 0, dark: false)
    let file = directory.appendingPathComponent(first.uuidString).appendingPathExtension("json")
    _ = try await session.send(click, session: first)
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -90_000)],
        ofItemAtPath: file.path)
    let third = UUID()
    try await withExternalLock(SessionLock(directory: directory, session: first)) {
        _ = try await session.send(click, session: second)
        await #expect(throws: BrowserSessionError.capacityReached) {
            try await session.send(click, session: third)
        }
        #expect(FileManager.default.fileExists(atPath: file.path))
    }
    _ = try await session.send(click, session: third)
    #expect(!FileManager.default.fileExists(atPath: file.path))
}
#endif
