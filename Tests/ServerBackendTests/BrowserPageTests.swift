import Foundation
import ServerBackend
import SwiftCrossUI
import Testing

@Test func customFragmentsOnlyRequestSchemeUpdatesWhenSupported() {
    #expect(!BrowserPage.fragment("Custom", revision: 0).contains("data-browser-scheme"))
    #expect(BrowserPage.fragment("Dark", revision: 0, dark: true).contains(#"data-browser-scheme="dark""#))
    #expect(BrowserPage.fragment("Light", revision: 1, dark: false).contains(#"data-browser-scheme="light""#))
}

@Test func browserPageBundlesAndLinksBaseStylesBeforeAppStyles() throws {
    let css = String(decoding: try BrowserPage.baseStylesheet(), as: UTF8.self)
    #expect(css.contains(".scroll"))
    #expect(css.contains(".selectable-list"))
    #expect(css.contains(".styled-field::placeholder"))
    #expect(!css.contains(".field-focused"))
    #expect(try !BrowserPage.script().isEmpty)

    func document(stylesheet: String? = nil) -> String {
        BrowserPage.document(title: "App", heading: "App", eventPath: "/events",
            stylesheet: stylesheet, fragment: "")
    }

    let base = #"<link rel="stylesheet" href="./base.css">"#
    #expect(document().contains(base))
    let customized = document(stylesheet: "./app.css?v=1&theme=dark")
    let baseLink = try #require(customized.range(of: base))
    #expect(customized[baseLink.upperBound...].contains(#"href="./app.css?v=1&amp;theme=dark""#))
}

@MainActor
@Test func navigationAndSectionsUseAppProvidedValues() {
    let html = ServerView(VStack {
        ScrollView(.horizontal) {
            Button("Home") {}.webButtonPressed(true)
        }
        .webScrollAppearance(.navigation(label: #"Menu & "links""#))
        ScrollView {
            Text("Welcome").webTextClass("message")
        }
        .webScrollAppearance(.section(key: "home & news"))
    }).render()

    #expect(html.contains(#"<nav aria-label="Menu &amp; &quot;links&quot;""#))
    #expect(html.contains(#"aria-pressed="true""#))
    #expect(html.contains(#"<section data-browser-key="home &amp; news""#))
    #expect(html.contains(#"class="message""#))
    #expect(!html.contains("Demo panes"))
}
