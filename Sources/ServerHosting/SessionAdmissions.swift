import Foundation

/// Shared under lock-admission. The count includes anonymous and pre-upgrade
/// snapshots. A normal admission reads only the count and one client bucket.
struct SessionAdmissions {
    private static let sweepInterval: TimeInterval = 5 * 60

    private struct Inventory: Codable {
        // An upper bound until the next sweep. A targeted removal or an
        // interrupted write can leave a reservation without a snapshot.
        var count: Int
        let checked: Date
    }

    private struct Entry: Codable {
        let client: Data
        let created: Date
    }
    private typealias Entries = [String: Entry]

    private let file: URL
    private var inventory: Inventory
    private var bucket: URL?
    private var entries: Entries = [:]

    init(directory: URL, maximumSessions: Int? = nil, replacingExpired: Bool = false,
        now: Date = Date(), sweep: () throws -> Set<String>
    ) throws {
        file = directory.appendingPathComponent("session-admissions")
        if !replacingExpired, let saved = try Self.read(Inventory.self, from: file),
            saved.count >= 0, saved.count < (maximumSessions ?? Int.max),
            (0..<Self.sweepInterval).contains(now.timeIntervalSince(saved.checked)) {
            inventory = saved
            return
        }

        let live = try sweep()
        // Before the inventory was introduced this file held all client records.
        let legacy = try Self.read(Entries.self, from: file) ?? [:]
        try Self.compact(directory: directory, legacy: legacy, live: live)
        inventory = Inventory(count: live.count, checked: now)
        try save()
        if let maximumSessions, live.count >= maximumSessions { throw BrowserSessionError.capacityReached }
    }

    mutating func admit(_ id: UUID, client: Data?, maximum: Int, perMinute: Int,
        now: Date = Date(), keep: (UUID) throws -> Bool
    ) throws {
        if let client {
            let url = file.appendingPathExtension(String(Self.bucketIndex(client)))
            bucket = url
            entries = try Self.read(Entries.self, from: url) ?? [:]
            let owned = entries.filter { $0.value.client == client }
            var total = owned.count
            var recent = owned.values.count { now.timeIntervalSince($0.created) < 60 }
            if total >= maximum || recent >= perMinute {
                // Recheck only this client's files before refusing admission.
                for (name, entry) in owned {
                    if total < maximum && recent < perMinute { break }
                    if total < maximum && now.timeIntervalSince(entry.created) >= 60 { continue }
                    guard let existing = UUID(uuidString: name), try !keep(existing) else { continue }
                    entries[name] = nil
                    total -= 1
                    if now.timeIntervalSince(entry.created) < 60 { recent -= 1 }
                }
                guard total < maximum, recent < perMinute else { throw BrowserSessionError.clientLimitReached }
            }
            entries[id.uuidString] = Entry(client: client, created: now)
        }
        inventory.count += 1
    }

    func save() throws {
        // Reserve first. A crash can only overcount, and a full count always
        // triggers a fresh sweep before denying the next request.
        try JSONEncoder().encode(inventory).write(to: file, options: .atomic)
        if let bucket { try JSONEncoder().encode(entries).write(to: bucket, options: .atomic) }
    }

    private static func bucketIndex(_ client: Data) -> UInt8 { client.first ?? 0 }

    private static func compact(directory: URL, legacy: Entries, live: Set<String>) throws {
        let groups = Dictionary(grouping: legacy, by: { bucketIndex($0.value.client) })
        let base = directory.appendingPathComponent("session-admissions")
        for index in UInt8.min...UInt8.max {
            let url = base.appendingPathExtension(String(index))
            guard groups[index] != nil || FileManager.default.fileExists(atPath: url.path) else { continue }
            let saved = try read(Entries.self, from: url)
            var records = saved ?? [:]
            for (id, entry) in groups[index] ?? [] { records[id] = entry }
            let current = records.filter { live.contains($0.key) }
            if current.isEmpty {
                if saved != nil { try FileManager.default.removeItem(at: url) }
            } else if groups[index] != nil || current.count != records.count {
                try JSONEncoder().encode(current).write(to: url, options: .atomic)
            }
        }
    }

    private static func read<T: Decodable>(_ type: T.Type, from file: URL) throws -> T? {
        do {
            return try JSONDecoder().decode(type, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch is DecodingError {
            return nil
        }
    }
}
