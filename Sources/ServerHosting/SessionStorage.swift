import Foundation

/// The byte budget covers the encoded UUID.json files in one session directory.
/// The storage lock serializes publication across CGI processes, independently
/// of the lock used to admit new sessions.
struct SessionStorage {
    private struct Usage: Codable {
        let bytes: Int
    }

    let lock: SessionLock
    private let usageFile: URL
    private let maximumSnapshotBytes: Int
    private let maximumStorageBytes: Int

    init(directory: URL, maximumSnapshotBytes: Int, maximumStorageBytes: Int) {
        lock = SessionLock(storageIn: directory)
        usageFile = directory.appendingPathComponent("session-storage")
        self.maximumSnapshotBytes = maximumSnapshotBytes
        self.maximumStorageBytes = maximumStorageBytes
    }

    // The caller holds both the target session lock and the storage lock.
    func save(_ data: Data, to file: URL, admissions: SessionAdmissions?,
        measure: () throws -> Int
    ) throws {
        guard data.count <= maximumSnapshotBytes else { throw BrowserSessionError.snapshotTooLarge }
        let previous: Int
        if admissions != nil {
            // A first save has no previous snapshot to credit.
            previous = 0
        } else {
            guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size >= 0
            else { throw POSIXError(.EIO) }
            previous = size
        }

        let growth = data.count - previous
        if growth > 0 {
            guard data.count <= maximumStorageBytes else { throw BrowserSessionError.storageLimitReached }
            let available = maximumStorageBytes - growth
            let used: Int
            if let reserved = try reservedBytes(), reserved >= previous, reserved <= available {
                used = reserved
            } else {
                // Account for older installations and reclaim expired or
                // abandoned reservations before refusing a growing snapshot.
                used = try measure()
                guard used >= previous, used <= available else { throw BrowserSessionError.storageLimitReached }
            }
            // Reserve before publishing. A crash can overcount but cannot
            // make these bytes available to a second writer.
            try record(used + growth)
        }
        try admissions?.save()
        try data.write(to: file, options: .atomic)
        if growth < 0, let used = try? reservedBytes(), used >= previous {
            // The snapshot has committed. A failed credit is conservative and
            // is recovered by the next measurement under pressure.
            try? record(used + growth)
        }
    }

    private func record(_ bytes: Int) throws {
        try JSONEncoder().encode(Usage(bytes: bytes)).write(to: usageFile, options: .atomic)
    }

    private func reservedBytes() throws -> Int? {
        do {
            return try JSONDecoder().decode(Usage.self, from: Data(contentsOf: usageFile)).bytes
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch is DecodingError {
            return nil
        }
    }
}
