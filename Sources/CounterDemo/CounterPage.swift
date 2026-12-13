import ServerBackend

public enum CounterPage {
    public static func document(eventPath: String, fragment: String) -> String {
        BrowserPage.document(title: "SwiftCrossUI server counter", heading: "SwiftCrossUI server counter",
            eventPath: eventPath, fragment: fragment)
    }
}
