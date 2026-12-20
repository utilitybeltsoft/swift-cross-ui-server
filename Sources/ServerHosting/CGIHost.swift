import Foundation
import ServerBackend

/// Accepts one HTTP request from a CGI-capable web server.
public enum CGIHost {
    @MainActor
    public static func run<Session: BrowserSessionHandling>(
        cookieName: String,
        cookiePath: String,
        secureCookie: Bool = true,
        makeSession: ([String: String]) throws -> Session
    ) {
        let request = ProcessInfo.processInfo.environment
        do {
            let session = try makeSession(request)
            try serve(request, session: session, cookieName: cookieName,
                cookiePath: cookiePath, secureCookie: secureCookie)
        } catch BrowserSessionError.clientLimitReached {
            respond("429 Too Many Requests", retryAfter: 60, body: "Too many new sessions from this network. Try again later.")
        } catch BrowserSessionError.capacityReached {
            respond("503 Service Unavailable", body: "Session storage is full. Try again later.")
        } catch BrowserSessionError.snapshotTooLarge {
            respond("413 Payload Too Large", body: "This change is too large to save. Try a smaller change.")
        } catch BrowserSessionError.storageLimitReached {
            respond("507 Insufficient Storage", body: "Session storage is full. Try again later.")
        } catch {
            FileHandle.standardError.write(Data("SwiftCrossUI CGI error: \(error)\n".utf8))
            respond("500 Internal Server Error", body: "The application could not start.")
        }
    }

    @MainActor private static func serve(
        _ request: [String: String],
        session: any BrowserSessionHandling,
        cookieName: String,
        cookiePath: String,
        secureCookie: Bool
    ) throws {
        let cookiePrefix = cookieName + "="
        let value = request["HTTP_COOKIE"]?.split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.hasPrefix(cookiePrefix) }
            .map { String($0.dropFirst(cookiePrefix.count)) }

        switch request["REQUEST_METHOD"] {
            case "GET", "HEAD":
                let (id, signed) = session.cookieSigner.session(for: value, name: cookieName)
                let cookie = cookiePrefix + signed + "; Path=" + cookiePath
                    + (secureCookie ? "; Secure" : "") + "; HttpOnly; SameSite=Lax"
                let html = request["REQUEST_METHOD"] == "HEAD" ? "" : try session.document(for: id)
                respond("200 OK", cookie: cookie, body: html)
            case "POST":
                guard request["HTTP_X_SWIFTCROSSUI_EVENT"] == "1",
                    let id = session.cookieSigner.verifiedID(for: value, name: cookieName),
                    let length = request["CONTENT_LENGTH"].flatMap(Int.init),
                    (1...BrowserEvent.maximumBodyBytes).contains(length),
                    let event = try? JSONDecoder().decode(BrowserEvent.self,
                        from: FileHandle.standardInput.readData(ofLength: length)),
                    length <= event.bodyByteLimit,
                    event.event != BrowserEvent.passwordSubmit
                        || request["HTTPS"]?.lowercased() == "on" || request["HTTPS"] == "1"
                else {
                    respond("400 Bad Request", body: "Reload the page and try again.")
                    return
                }
                switch try session.forClient(at: request["REMOTE_ADDR"]).send(event, session: id) {
                    case .fragment(let html): respond("200 OK", body: html)
                    case .stale(let html): respond("409 Conflict", body: html)
                    case .invalid: respond("400 Bad Request", body: "This control event is unavailable.")
                }
            default:
                respond("405 Method Not Allowed", body: "Use GET, HEAD or POST.")
        }
    }

    private static func respond(_ status: String, cookie: String? = nil, retryAfter: Int? = nil, body: String) {
        var headers = ["Status: \(status)", "Content-Type: text/html; charset=utf-8", "Cache-Control: no-store"]
        if let cookie { headers.append("Set-Cookie: \(cookie)") }
        if let retryAfter { headers.append("Retry-After: \(retryAfter)") }
        print(headers.joined(separator: "\r\n") + "\r\n\r\n" + body, terminator: "")
    }
}
