import Crypto
import Foundation

/// Issues authenticated browser session IDs. Keep the key private and stable
/// across all processes that serve the same application.
public struct SessionCookieSigner: Sendable {
    private let key: SymmetricKey

    /// Use 32 random bytes from a server-side secret store.
    public init(key: Data) throws {
        guard key.count == 32 else { throw CocoaError(.fileReadCorruptFile) }
        self.key = SymmetricKey(data: key)
    }

    init(directory: URL) throws {
        let file = directory.appendingPathComponent("session-cookie.key")
        do {
            try self.init(key: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            try Self.createKey(at: file)
            try self.init(key: Data(contentsOf: file))
        }
    }

    private static func createKey(at file: URL) throws {
        let manager = FileManager.default
        let temporary = file.appendingPathExtension(UUID().uuidString)
        let bytes = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        guard manager.createFile(atPath: temporary.path, contents: bytes,
            attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        defer { try? manager.removeItem(at: temporary) }
        do {
            // Publish a complete key without replacing another CGI process's key.
            try manager.linkItem(at: temporary, to: file)
        } catch {
            // Another CGI process may have published its key first.
            guard manager.fileExists(atPath: file.path) else { throw error }
        }
    }

    /// Reuse a verified ID on page load, or issue a new one for an unknown visitor.
    public func session(for value: String?, name: String) -> (id: UUID, cookie: String) {
        if let value, let id = verifiedID(for: value, name: name) { return (id, value) }
        let id = UUID()
        let mac = HMAC<SHA256>.authenticationCode(for: message(id, name), using: key)
        return (id, "\(id.uuidString).\(base64URL(Data(mac)))")
    }

    /// Events must present the value issued on a previous page load.
    public func verifiedID(for value: String?, name: String) -> UUID? {
        // 36 ASCII UUID characters, a dot and 43 unpadded base64url characters.
        guard let value, value.utf8.count == 80 else { return nil }
        let parts = value.split(separator: ".", maxSplits: 1)
        guard parts.count == 2, let id = UUID(uuidString: String(parts[0])),
            parts[0] == id.uuidString else { return nil }
        let encoded = String(parts[1]).replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/") + "="
        guard let mac = Data(base64Encoded: encoded), base64URL(mac) == parts[1],
            HMAC<SHA256>.isValidAuthenticationCode(mac, authenticating: message(id, name), using: key)
        else { return nil }
        return id
    }

    private func message(_ id: UUID, _ name: String) -> Data {
        Data("\(name)=\(id.uuidString)".utf8)
    }

    // Use a separate message domain from signed cookies. Never persist the address.
    func admissionTag(for address: String) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: Data("session-admission\0\(address)".utf8), using: key))
    }

    private func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
