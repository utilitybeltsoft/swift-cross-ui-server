import Foundation
import CounterDemo
import ServerBackend

@MainActor
final class CounterSessions {
    private var sessions: [UUID: ServerView<CounterView>] = [:]

    func page(for existingID: UUID?) -> (id: UUID, fragment: String) {
        if let existingID, let session = sessions[existingID] {
            return (existingID, session.render())
        }

        let id = UUID()
        let session = ServerView(CounterView())
        sessions[id] = session
        return (id, session.render())
    }

    func click(_ action: String, session id: UUID) -> String? {
        sessions[id]?.click(action)
    }
}
