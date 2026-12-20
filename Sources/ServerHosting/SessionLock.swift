import Crypto
import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Musl)
import Musl
#elseif canImport(Glibc)
import Glibc
#endif

struct SessionLock {
    struct Busy: Error {}

    let file: URL
    let offset: Int64

    init(storageIn directory: URL) {
        file = directory.appendingPathComponent("lock-storage")
        offset = 0
    }

    init(directory: URL, session: UUID? = nil) {
        guard let session else {
            file = directory.appendingPathComponent("lock-admission")
            offset = 0
            return
        }

        // Keep the original files so legacy whole-file locks still exclude us.
        // Different sessions lock individual bytes without growing the files.
        let name = session.uuidString
        file = directory.appendingPathComponent("lock-\(name.prefix(1))")
        let digest = SHA256.hash(data: Data(name.utf8))
        offset = digest.prefix(7).reduce(0) { ($0 << 8) | Int64($1) }
    }

    // Closing any descriptor for a file releases all this process's POSIX
    // locks on it. A quota sweep can probe an expired session in the same
    // file as the writer. Reuse its descriptor until the outer lock exits.
    @MainActor private static var held: [String: (descriptor: Int32, offsets: Set<Int64>)] = [:]

    @MainActor
    func withLock<Result>(waiting: Bool, _ action: () throws -> Result) throws -> Result {
        #if canImport(Darwin) || canImport(Musl) || canImport(Glibc)
        let path = file.path
        let outer = Self.held[path]
        guard outer?.offsets.contains(offset) != true else { throw Busy() }
        let descriptor = outer?.descriptor ?? open(path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { if outer == nil { close(descriptor) } }
        var region = flock()
        region.l_type = Int16(F_WRLCK)
        region.l_whence = Int16(SEEK_SET)
        region.l_start = off_t(offset)
        region.l_len = 1
        while fcntl(descriptor, waiting ? F_SETLKW : F_SETLK, &region) == -1 {
            let code = errno
            if code == EINTR { continue }
            if !waiting && (code == EACCES || code == EAGAIN) { throw Busy() }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        Self.held[path] = (descriptor, (outer?.offsets ?? []).union([offset]))
        defer {
            Self.held[path] = outer
            if outer != nil {
                region.l_type = Int16(F_UNLCK)
                _ = fcntl(descriptor, F_SETLK, &region)
            }
        }
        return try action()
        #else
        throw CocoaError(.featureUnsupported)
        #endif
    }
}
