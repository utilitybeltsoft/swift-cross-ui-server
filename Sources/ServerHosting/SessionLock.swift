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

    // POSIX locks belong to the process. Keep the whole critical section on
    // one actor without suspending or opening the same lock file again.
    @MainActor
    func withLock<Result>(waiting: Bool, _ action: () throws -> Result) throws -> Result {
        #if canImport(Darwin) || canImport(Musl) || canImport(Glibc)
        let descriptor = open(file.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(descriptor) }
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
        return try action()
        #else
        throw CocoaError(.featureUnsupported)
        #endif
    }
}
