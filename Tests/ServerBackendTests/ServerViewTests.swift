import Foundation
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
    #expect(initial.contains(">Count: 0</span>"))
    #expect(initial.contains(">&lt;tag&gt; &amp; text</span>"))
    #expect(initial.contains(#"type="button""#))
    #expect(!initial.contains("<form"))
    #expect(!initial.contains(#"type="hidden""#))
    #expect(initial.contains(">Increment</span>"))
    let attribute = try #require(initial.range(of: "data-action=\""))
    let action = String(initial[attribute.upperBound...].prefix { $0 != "\"" })
    for count in 1...12 {
        let html = try #require(view.click(action))
        #expect(html.contains(">Count: \(count)</span>"))
    }
    #expect(view.click("0.999") == nil)
}

@MainActor
@Test func disabledButtonHasNoActionAndCannotSubmit() {
    let html = ServerView(Button("Disabled") {}.disabled(true)).render()
    #expect(html.contains(#"type="button""#))
    #expect(html.contains(#"disabled="""#))
    #expect(!html.contains("data-action"))
}
