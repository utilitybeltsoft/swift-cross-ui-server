import Foundation
@testable import ServerHosting
import Testing

@Test func onlyServerIssuedCookiesIdentifySessions() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let first = try SessionCookieSigner(directory: directory)
    let suppliedID = UUID()
    let issued = first.session(for: suppliedID.uuidString, name: "app")
    #expect(issued.id != suppliedID)

    let next = try SessionCookieSigner(directory: directory)
    #expect(next.verifiedID(for: issued.cookie, name: "app") == issued.id)
    #expect(next.session(for: issued.cookie, name: "app").cookie == issued.cookie)
    #expect(next.verifiedID(for: issued.cookie, name: "other") == nil)
    let other = try SessionCookieSigner(key: Data(repeating: 1, count: 32))
    #expect(other.verifiedID(for: issued.cookie, name: "app") == nil)

    let changedID = issued.cookie.replacingOccurrences(of: issued.id.uuidString, with: suppliedID.uuidString)
    let changedMAC = String(issued.cookie.dropLast()) + (issued.cookie.last == "A" ? "E" : "A")
    for value: String? in [nil, "", suppliedID.uuidString, changedID, changedMAC, issued.cookie + "."] {
        #expect(next.verifiedID(for: value, name: "app") == nil)
        #expect(next.session(for: value, name: "app").id != issued.id)
    }

    let key = directory.appendingPathComponent("session-cookie.key")
    let attributes = try FileManager.default.attributesOfItem(atPath: key.path)
    #expect(attributes[.posixPermissions] as? Int == 0o600)
    try Data("truncated".utf8).write(to: key)
    #expect(throws: CocoaError.self) { try SessionCookieSigner(directory: directory) }
    #expect(try Data(contentsOf: key) == Data("truncated".utf8))
}
