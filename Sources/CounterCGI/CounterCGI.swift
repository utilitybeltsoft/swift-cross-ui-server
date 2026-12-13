import CounterDemo
import Crypto
import Foundation
import ServerBackend

@main
struct CounterCGI {
    @MainActor
    static func main() {
        let request = ProcessInfo.processInfo.environment
        do {
            try serve(request)
        } catch {
            FileHandle.standardError.write(Data("Counter CGI error: \(error)\n".utf8))
            respond(status: "500 Internal Server Error", body: "The counter could not start.")
        }
    }

    @MainActor
    private static func serve(_ request: [String: String]) throws {
        guard let keyPath = request["COUNTER_KEY_FILE"] else {
            throw CocoaError(.fileNoSuchFile)
        }
        let key = SymmetricKey(data: try Data(contentsOf: URL(fileURLWithPath: keyPath)))
        let count = readCount(from: request["HTTP_COOKIE"] ?? "", key: key)
        let state = RequestCount(count ?? 0)
        let view = ServerView(
            CounterView(count: state.value, onIncrement: { state.value = $0 }),
            eventPath: "./counter.cgi"
        )
        let initialHTML = view.render()

        switch request["REQUEST_METHOD"] {
            case "GET", "HEAD":
                let html = request["REQUEST_METHOD"] == "HEAD" ? "" : CounterPage.document(counter: initialHTML)
                respond(cookie: signedCookie(state.value, key: key), body: html)
            case "POST":
                guard let count, let action = readAction(from: request),
                    let fragment = view.click(action), state.value > count
                else {
                    respond(status: "400 Bad Request", body: "Reload the counter and try again.")
                    return
                }
                let cookie = signedCookie(state.value, key: key)
                if request["HTTP_X_COUNTER_FRAGMENT"] == "1" {
                    respond(cookie: cookie, body: fragment)
                } else {
                    respond(status: "303 See Other", cookie: cookie, location: "./", body: "")
                }
            default:
                respond(status: "405 Method Not Allowed", body: "Use GET or POST.")
        }
    }

    private static func readAction(from request: [String: String]) -> String? {
        guard let length = request["CONTENT_LENGTH"].flatMap(Int.init), (1...1024).contains(length),
            let body = String(data: FileHandle.standardInput.readData(ofLength: length), encoding: .utf8),
            body.hasPrefix("action=")
        else {
            return nil
        }
        return body.dropFirst("action=".count).removingPercentEncoding
    }

    private static func readCount(from cookies: String, key: SymmetricKey) -> Int? {
        let name = "swiftcrossui-count="
        let cookie = cookies.split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.hasPrefix(name) }
        guard let payload = cookie?.dropFirst(name.count).split(separator: "."), payload.count == 2,
            let count = Int(payload[0]), count >= 0,
            let signature = Data(base64Encoded: String(payload[1])),
            HMAC<SHA256>.isValidAuthenticationCode(signature, authenticating: Data(payload[0].utf8), using: key)
        else {
            return nil
        }
        return count
    }

    private static func signedCookie(_ count: Int, key: SymmetricKey) -> String {
        let value = String(count)
        let signature = Data(HMAC<SHA256>.authenticationCode(for: Data(value.utf8), using: key))
        return "swiftcrossui-count=\(value).\(signature.base64EncodedString()); "
            + "Path=/apps/swiftcrossui/web-phoenix-demo/; Secure; HttpOnly; SameSite=Lax"
    }

    private static func respond(
        status: String = "200 OK",
        cookie: String? = nil,
        location: String? = nil,
        body: String
    ) {
        var headers = [
            "Status: \(status)",
            "Content-Type: text/html; charset=utf-8",
            "Cache-Control: no-store",
        ]
        if let cookie { headers.append("Set-Cookie: \(cookie)") }
        if let location { headers.append("Location: \(location)") }
        print(headers.joined(separator: "\r\n") + "\r\n\r\n" + body, terminator: "")
    }
}

@MainActor
private final class RequestCount {
    var value: Int

    init(_ value: Int) {
        self.value = value
    }
}
