import Foundation
import ServerBackend
import ServerHosting
import SwiftCrossUI
import Testing

private struct ThemedCounter: View {
    @Environment(\.colorScheme) private var scheme
    @Binding var count: Int

    var body: some View {
        VStack {
            Text(scheme == .dark ? "Night" : "Day")
                .foregroundColor(.adaptive(light: .black, dark: .white))
            Button("Count: \(count)") { count += 1 }
        }
    }
}

@MainActor
@Test func schemeRefreshRendersWithoutCreatingOrUpdatingASnapshot() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let session = try BrowserSession(directory: directory, eventPath: "/events", title: "Counter",
        maximumSessions: 1, initialState: { 0 }, scope: { "counter-\($0)" }
    ) { counter in
        ThemedCounter(count: counter)
    }
    let id = UUID()
    let file = directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    let page = try session.document(for: id)
    #expect(page.contains(#"data-browser-scheme="light""#))
    #expect(page.contains(">Day</span>"))
    let refresh = BrowserEvent(action: "", event: BrowserEvent.colorScheme, value: "", revision: 0, dark: true)
    guard case .fragment(let dark) = try session.send(refresh, session: id) else {
        Issue.record("Expected the first dark render.")
        return
    }
    #expect(dark.contains(#"data-browser-scheme="dark""#))
    #expect(dark.contains(#"data-browser-scope="counter-0""#))
    #expect(dark.contains(#"data-revision="0""#))
    #expect(dark.contains(">Night</span>"))
    #expect(dark.contains("color:rgba(255, 255, 255, 1.0)"))
    #expect(!FileManager.default.fileExists(atPath: file.path))

    let attribute = try #require(dark.range(of: "data-action=\""))
    let action = String(dark[attribute.upperBound...].prefix { $0 != "\"" })
    let click = BrowserEvent(action: action, event: "click", value: "", revision: 0, dark: true)
    guard case .fragment(let updated) = try session.send(click, session: id) else {
        Issue.record("A scheme refresh should leave the first action usable.")
        return
    }
    #expect(updated.contains("Count: 1"))
    #expect(updated.contains(#"data-revision="1""#))
    let saved = try Data(contentsOf: file)
    let modified = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970) - 300)
    try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: file.path)
    let light = BrowserEvent(action: "", event: BrowserEvent.colorScheme, value: "", revision: 1, dark: false)
    guard case .fragment(let current) = try session.send(light, session: id),
        case .stale(let stale) = try session.send(refresh, session: id),
        case .fragment = try session.send(refresh, session: UUID()) else {
        Issue.record("Refreshes should respect revisions and work at capacity.")
        return
    }
    #expect(current.contains(">Day</span>"))
    #expect(current.contains(#"data-browser-scope="counter-1""#))
    #expect(current.contains(#"data-revision="1""#))
    #expect(stale.contains(">Night</span>"))
    #expect(stale.contains("Count: 1"))
    #expect(try Data(contentsOf: file) == saved)
    #expect(try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == modified)
}
