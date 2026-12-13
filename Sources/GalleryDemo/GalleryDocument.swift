import Foundation

public enum GalleryDocument {
    public static func asset(_ name: String, extension suffix: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: suffix) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try Data(contentsOf: url)
    }

    public static func page(fragment: String) -> String {
        """
        <!doctype html>
        <html lang="en">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <meta name="color-scheme" content="light dark">
          <title>SwiftCrossUI Web Gallery</title>
          <link rel="icon" href="data:,">
          <link rel="stylesheet" href="./gallery.css">
          <script src="./gallery.js" defer></script>
        </head>
        <body>
          <main>
            <h1>SwiftCrossUI Web</h1>
            <noscript><p>Enable JavaScript to send control events to the Swift server.</p></noscript>
            <div id="gallery">\(fragment)</div>
            <p id="gallery-status" role="status"></p>
          </main>
        </body>
        </html>
        """
    }
}
