import ServerBackend
import SwiftCrossUI
import Testing

private struct TestCounter: View {
    @State private var count = 0

    var body: some View {
        VStack {
            Text("Count: \(count)")
            Text("<tag> & text")
            Button("Increment") { count += 1 }
        }
    }
}

@MainActor
@Test func rendersCurrentStateWhenTheButtonActionReturns() throws {
    let view = ServerView(TestCounter())
    let initial = view.render()
    #expect(initial.contains("<span>Count: 0</span>"))
    #expect(initial.contains("<span>&lt;tag&gt; &amp; text</span>"))
    #expect(initial.contains("<button type=\"submit\">"))
    #expect(initial.contains("<span>Increment</span>"))
    let value = try #require(initial.split(separator: "name=\"action\" value=\"").last)
    let action = String(try #require(value.split(separator: "\"").first))
    for count in 1...12 {
        let html = try #require(view.click(action))
        #expect(html.contains("<span>Count: \(count)</span>"))
    }
    #expect(view.click("0.999") == nil)
}
