import Foundation
import ServerBackend
import ServerHosting
import Testing

// An existing synchronous store can migrate by adding just the signer.
@MainActor
private struct SynchronousStore: BrowserSessionHandling {
    let cookieSigner: SessionCookieSigner

    func document(for id: UUID) throws -> String { id.uuidString }

    func send(_ event: BrowserEvent, session id: UUID) throws -> BrowserResult {
        .fragment(try document(for: id))
    }
}

@MainActor
@Test func synchronousStoreSupportsBothHostEntryPoints() async throws {
    let signer = try SessionCookieSigner(key: Data(repeating: 1, count: 32))
    let store: any BrowserSessionHandling = SynchronousStore(cookieSigner: signer)
    let issued = store.cookieSigner.session(for: nil, name: "app")
    let scoped = store.forClient(at: "192.0.2.1")
    let id = try #require(scoped.cookieSigner.verifiedID(for: issued.cookie, name: "app"))
    let event = BrowserEvent(action: "0", event: "click", value: "", revision: 0, dark: false)

    func synchronousRequest() throws -> BrowserResult {
        try scoped.send(event, session: id)
    }
    guard case .fragment(let sync) = try synchronousRequest(),
        case .fragment(let asyncHTML) = try await scoped.send(event, session: id)
    else {
        Issue.record("Both entry points should reach the synchronous store.")
        return
    }
    #expect(sync == issued.id.uuidString)
    #expect(asyncHTML == sync)
}
