import Foundation
import ServerBackend
import SwiftCrossUI
import Testing

@MainActor
@Test func spacersGrowWithoutAddingTheirMeasuredLengthToTheGap() {
    let row = ServerView(HStack {
        Text("L")
        Spacer()
        Text("R")
    }).render()
    #expect(row.contains(#"class="stack row""#))
    #expect(row.contains("display:flex"))
    #expect(row.contains("gap:10px"))
    #expect(row.contains("flex:1"))

    let leading = ServerView(HStack(spacing: 46) {
        Spacer(minLength: 32)
        Text("R")
    }).render()
    #expect(leading.contains("min-width:32px"))
    #expect(leading.contains("gap:46px"))

    let column = ServerView(VStack(spacing: 0) {
        Text("Top")
        Spacer(minLength: 28)
        Text("Bottom")
    }.frame(height: 180.0)).render()
    #expect(column.contains("flex-direction:column"))
    #expect(column.contains("min-height:180px"))
    #expect(column.contains("min-height:28px"))
    #expect(column.contains("flex:1"))
    #expect(column.contains("gap:0px"))
}

@MainActor
@Test(arguments: [true, false])
func conditionalSpacerKeepsTheStackGap(isVisible: Bool) {
    let html = ServerView(HStack(spacing: 41) {
        Text("First")
        if isVisible { Spacer(minLength: 21) }
        Text("Last")
    }).render()
    #expect(html.contains("gap:41px"))
    #expect(html.contains(#"</span><div aria-hidden="true" style="flex:1;min-width:21px">"#) == isVisible)
}

@MainActor
@Test func stackSpacingIsPreservedInBothDirections() {
    let html = ServerView(VStack(spacing: 57) {
        Text("Title")
        HStack(spacing: 48) {
            ForEach(["one", "two"], id: \.self) { word in Text(word) }
        }
    }).render()
    #expect(html.contains(#"class="stack column""#))
    #expect(html.contains("gap:57px"))
    #expect(html.contains(#"class="stack row""#))
    #expect(html.contains("gap:48px"))
}

@MainActor
@Test func zStackOverlapsChildrenInSourceOrder() throws {
    let html = ServerView(ZStack {
        Text("under")
        Text("over")
    }).render()
    #expect(html.contains(#"class="stack overlay""#))
    #expect(html.contains("display:grid"))
    #expect(html.contains("place-items:center center"))
    #expect(html.split(separator: "grid-area:1 / 1").count == 3)
    let under = try #require(html.range(of: ">under</span>"))
    #expect(html[under.upperBound...].contains(">over</span>"))
}

@MainActor
@Test func zStackAlignsTheButtonAndPreservesItsAction() throws {
    var clicked = false
    let view = ServerView(ZStack(alignment: .bottomTrailing) {
        Text("under")
        Button("over") { clicked = true }
    })
    let html = view.render()
    #expect(html.contains("place-items:end end"))
    let start = try #require(html.range(of: "<button "))
    let button = html[start.upperBound...].prefix { $0 != ">" }
    #expect(button.contains("grid-area:1 / 1"))
    let attribute = try #require(html.range(of: "data-action=\""))
    let action = String(html[attribute.upperBound...].prefix { $0 != "\"" })
    #expect(view.click(action) != nil)
    #expect(clicked)
}
