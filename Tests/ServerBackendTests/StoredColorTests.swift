import Foundation
import ServerBackend
import SwiftCrossUI
import Testing

@MainActor
@Test(arguments: [false, true])
func savedButtonAppearanceFollowsTheRenderingScheme(dark: Bool) throws {
    let fill = Color.adaptive(light: .white, dark: .black).opacity(0.5)
    let appearance = WebButtonAppearance(fill: fill, border: .clear)
    let saved = try JSONEncoder().encode(appearance)
    let restored = try JSONDecoder().decode(WebButtonAppearance.self, from: saved)
    let button = Button("Preview") {}.webButtonAppearance(restored)
    let html = ServerView(button, dark: dark).render()
    let channels = dark ? "0, 0, 0" : "255, 255, 255"
    #expect(html.contains("background-color:rgba(\(channels), 0.5)"))
}

@MainActor
@Test func assignedSystemColorMatchesDirectRenderingAfterSaving() throws {
    let system = Color.system(.blue).opacity(0.75)
    var stored = StoredColor(color: .black)
    stored.wrappedValue = system
    let saved = try JSONEncoder().encode(stored)
    let restored = try JSONDecoder().decode(StoredColor.self, from: saved)
    for dark in [false, true] {
        let direct = ServerView(Text("Label").foregroundColor(system), dark: dark)
        let loaded = ServerView(Text("Label").foregroundColor(restored.wrappedValue), dark: dark)
        #expect(loaded.render() == direct.render())
    }
}

@MainActor
@Test func legacyFixedColorsStayCompactAfterReplacingAnAdaptiveColor() throws {
    let legacy = Data(#"{"rgba":{"red":0.25,"green":0.5,"blue":0.75,"opacity":0.5}}"#.utf8)
    let rgba = Color.Resolved(red: 0.25, green: 0.5, blue: 0.75, opacity: 0.5)
    var stored = try JSONDecoder().decode(StoredColor.self, from: legacy)
    #expect(stored.wrappedValue == Color(rgba))
    stored.wrappedValue = .adaptive(light: .white, dark: .black)
    stored.wrappedValue = Color(rgba)
    #expect(stored.wrappedValue == Color(rgba))
    let saved = try JSONEncoder().encode(stored)
    #expect(try JSONDecoder().decode([String: Color.Resolved].self, from: saved) == ["rgba": rgba])
}
