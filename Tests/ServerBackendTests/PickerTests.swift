import Foundation
import ServerBackend
import SwiftCrossUI
import Testing

private let emptySelection = #"<option disabled="" hidden="" selected="" value="">No selection</option>"#

@MainActor
@Test func pickerCanSelectTheFirstOptionAndReturnToAnEmptySelection() throws {
    var selected: String?
    let binding = Binding(get: { selected }, set: { selected = $0 })
    let view = ServerView(Picker(of: ["Ocean", "Forest"], selection: binding))
    let initial = view.render()
    #expect(initial.contains(emptySelection))
    #expect(initial.contains(#"<option value="0">Ocean</option><option value="1">Forest</option>"#))
    #expect(selected == nil)

    let attribute = try #require(initial.range(of: "data-action=\""))
    let action = String(initial[attribute.upperBound...].prefix { $0 != "\"" })
    let first = try #require(view.send(action, event: "change", value: "0"))
    #expect(first.contains(#"<option selected="" value="0">Ocean</option>"#))
    #expect(!first.contains(emptySelection))
    #expect(selected == "Ocean")

    for invalid in ["", "-1", "2"] {
        #expect(!view.dispatch(action, event: "change", value: invalid))
    }
    #expect(selected == "Ocean")
    selected = nil
    #expect(view.render() == initial)
    let last = try #require(view.send(action, event: "change", value: "1"))
    #expect(last.contains(#"<option selected="" value="1">Forest</option>"#))
    #expect(!last.contains(emptySelection))
    #expect(selected == "Forest")
}

@MainActor
@Test(arguments: [[], ["Ocean"]])
func pickerWithNoMatchingOptionLeavesTheBindingAlone(options: [String]) {
    var selected: String? = "Forest"
    let binding = Binding(get: { selected }, set: { selected = $0 })
    let html = ServerView(Picker(of: options, selection: binding)).render()
    #expect(html.contains(emptySelection))
    #expect(!html.contains(#"selected="" value="0""#))
    #expect(selected == "Forest")
}
