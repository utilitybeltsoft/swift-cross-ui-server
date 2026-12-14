import Foundation
import ServerHosting

public enum GallerySession {
    public static let cookieName = "swiftcrossui-gallery"

    @MainActor
    public static func open(directory: URL, eventPath: String) throws -> BrowserSession<GalleryState, GalleryPage> {
        try BrowserSession(
            directory: directory,
            eventPath: eventPath,
            title: "SwiftCrossUI Web Phoenix Approach",
            stylesheet: "./gallery.css",
            initialState: { GalleryState() },
            scope: \.currentPane
        ) { state in
            GalleryPage(state: state)
        }
    }
}
