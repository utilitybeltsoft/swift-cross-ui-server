import Foundation
import GalleryDemo
import ServerBackend

@main
struct GalleryCGI {
    @MainActor static func main() {
        do {
            try serve(ProcessInfo.processInfo.environment)
        } catch {
            FileHandle.standardError.write(Data("Gallery CGI error: \(error)\n".utf8))
            respond("500 Internal Server Error", body: "The gallery could not start.")
        }
    }

    @MainActor private static func serve(_ request: [String: String]) throws {
        guard let directory = request["GALLERY_SESSION_DIRECTORY"] else {
            throw CocoaError(.fileNoSuchFile)
        }
        let session = try GallerySession(directory: URL(fileURLWithPath: directory), eventPath: "./gallery.cgi")
        let cookieName = GallerySession.cookieName + "="
        let cookieID = request["HTTP_COOKIE"]?.split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.hasPrefix(cookieName) }
            .flatMap { UUID(uuidString: String($0.dropFirst(cookieName.count))) }

        switch request["REQUEST_METHOD"] {
            case "GET", "HEAD":
                let id = cookieID ?? UUID()
                let cookie = cookieName + id.uuidString
                    + "; Path=/apps/swiftcrossui/web-phoenix-demo/; Secure; HttpOnly; SameSite=Lax"
                let html = request["REQUEST_METHOD"] == "HEAD" ? "" : try session.document(for: id)
                respond("200 OK", cookie: cookie, body: html)
            case "POST":
                guard request["HTTP_X_SWIFTCROSSUI_EVENT"] == "1", let id = cookieID,
                    let length = request["CONTENT_LENGTH"].flatMap(Int.init), (1...8192).contains(length),
                    let event = try? JSONDecoder().decode(BrowserEvent.self,
                        from: FileHandle.standardInput.readData(ofLength: length))
                else {
                    respond("400 Bad Request", body: "Reload the gallery and try again.")
                    return
                }
                switch try session.send(event, session: id) {
                    case .fragment(let html): respond("200 OK", body: html)
                    case .stale(let html): respond("409 Conflict", body: html)
                    case .invalid: respond("400 Bad Request", body: "This control event is unavailable.")
                }
            default:
                respond("405 Method Not Allowed", body: "Use GET, HEAD or POST.")
        }
    }

    private static func respond(_ status: String, cookie: String? = nil, body: String) {
        var headers = ["Status: \(status)", "Content-Type: text/html; charset=utf-8", "Cache-Control: no-store"]
        if let cookie { headers.append("Set-Cookie: \(cookie)") }
        print(headers.joined(separator: "\r\n") + "\r\n\r\n" + body, terminator: "")
    }
}
