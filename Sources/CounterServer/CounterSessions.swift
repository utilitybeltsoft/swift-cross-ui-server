import CounterDemo
import Foundation
import ServerBackend

@MainActor
final class CounterSessions {
    @MainActor
    private struct Session {
        let view = ServerView(CounterExample())
        var revision = 0

        func fragment() -> String {
            BrowserPage.fragment(view.render(), revision: revision)
        }
    }

    private var sessions: [UUID: Session] = [:]

    func page(for existingID: UUID?) -> (id: UUID, fragment: String) {
        if let existingID, let session = sessions[existingID] {
            return (existingID, session.fragment())
        }

        let id = UUID()
        let session = Session()
        sessions[id] = session
        return (id, session.fragment())
    }

    func send(_ event: BrowserEvent, session id: UUID) -> (fragment: String, stale: Bool)? {
        guard var session = sessions[id] else { return nil }
        guard session.revision == event.revision else { return (session.fragment(), true) }
        guard session.view.dispatch(event.action, event: event.event, value: event.value) else { return nil }
        session.revision += 1
        sessions[id] = session
        return (session.fragment(), false)
    }

    func click(_ action: String, session id: UUID) -> Bool {
        guard let session = sessions[id] else { return false }
        let event = BrowserEvent(action: action, event: "click", value: "", revision: session.revision, dark: false)
        return send(event, session: id) != nil
    }
}
