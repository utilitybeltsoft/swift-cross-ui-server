import Foundation

public enum CounterPage {
    public static func script() throws -> String {
        guard let url = Bundle.module.url(forResource: "counter", withExtension: "js") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    public static func document(counter: String) -> String {
        """
        <!doctype html>
        <html lang="en">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <title>SwiftCrossUI server counter</title>
          <link rel="icon" href="data:,">
          <script src="./counter.js" defer></script>
          <style>
            body { max-width: 38rem; margin: 4rem auto; padding: 0 1.25rem; font: 1rem system-ui; }
            h1 { font-size: 1.5rem; }
            #counter > div { display: grid; justify-items: start; gap: 0.75rem; }
            button { font: inherit; padding: 0.5rem 1rem; }
          </style>
        </head>
        <body>
          <main>
            <h1>SwiftCrossUI server counter</h1>
            <div id="counter" aria-live="polite">\(counter)</div>
            <p id="counter-error" role="status"></p>
          </main>
        </body>
        </html>
        """
    }
}
