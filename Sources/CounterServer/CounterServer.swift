import Foundation
import CounterDemo
import Vapor

@main
struct CounterServer {
    static func main() async throws {
        let app = try await Application.make()
        do {
            app.http.server.configuration.hostname = "127.0.0.1"
            app.http.server.configuration.port = 8780
            try configure(app)
            try await app.execute()
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    @MainActor
    private static func configure(_ app: Application) throws {
        let sessions = CounterSessions()
        let script = try CounterPage.script()

        app.get { request async -> Response in
            let page = await sessions.page(for: sessionID(in: request))
            let response = htmlResponse(CounterPage.document(counter: page.fragment))
            response.headers.add(
                name: .setCookie,
                value: "counter-session=\(page.id.uuidString); Path=/; HttpOnly; SameSite=Lax"
            )
            return response
        }

        app.get("counter.js") { _ in
            var headers = HTTPHeaders()
            headers.add(name: .contentType, value: "text/javascript; charset=utf-8")
            return Response(headers: headers, body: .init(string: script))
        }

        app.post("events") { request async throws -> Response in
            let event = try request.content.decode(Click.self)
            guard let id = sessionID(in: request),
                let fragment = await sessions.click(event.action, session: id)
            else {
                throw Abort(.notFound, reason: "This counter action is no longer available.")
            }
            if request.headers.first(name: "X-Counter-Fragment") == "1" {
                return htmlResponse(fragment)
            }
            return request.redirect(to: "/")
        }
    }

    private struct Click: Content {
        let action: String
    }

    private static func sessionID(in request: Request) -> UUID? {
        request.cookies["counter-session"].flatMap { UUID(uuidString: $0.string) }
    }

    private static func htmlResponse(_ html: String) -> Response {
        var headers = HTTPHeaders()
        headers.add(name: .contentType, value: "text/html; charset=utf-8")
        headers.add(name: .cacheControl, value: "no-store")
        return Response(headers: headers, body: .init(string: html))
    }
}
