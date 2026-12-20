import Foundation

/// Shared by CGI processes under the admission lock. Each live snapshot has at
/// most one entry, regardless of how many cookies or requests a client sends.
struct SessionAdmissions {
    private struct Entry: Codable {
        let client: Data
        let created: Date
    }

    private let file: URL
    private var entries: [String: Entry]

    init(directory: URL, live: Set<String>) throws {
        file = directory.appendingPathComponent("session-admissions")
        do {
            let data = try Data(contentsOf: file)
            entries = try JSONDecoder().decode([String: Entry].self, from: data)
                .filter { live.contains($0.key) }
        } catch CocoaError.fileReadNoSuchFile {
            entries = [:]
        } catch is DecodingError {
            entries = [:]
        }
    }

    mutating func admit(_ id: UUID, client: Data, maximum: Int, perMinute: Int, now: Date = Date()) throws {
        var total = 0
        var recent = 0
        for entry in entries.values where entry.client == client {
            total += 1
            if now.timeIntervalSince(entry.created) < 60 { recent += 1 }
        }
        guard total < maximum, recent < perMinute else { throw BrowserSessionError.clientLimitReached }
        entries[id.uuidString] = Entry(client: client, created: now)
    }

    func save() throws {
        try JSONEncoder().encode(entries).write(to: file, options: .atomic)
    }
}
