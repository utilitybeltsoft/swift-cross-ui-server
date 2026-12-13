import Foundation
import CounterDemo
import ServerBackend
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
        let script = try BrowserPage.script()

        app.get { request async -> Response in
            let page = await sessions.page(for: sessionID(in: request))
            let response = htmlResponse(CounterPage.document(eventPath: "./events", fragment: page.fragment))
            response.headers.add(
                name: .setCookie,
                value: "counter-session=\(page.id.uuidString); Path=/; HttpOnly; SameSite=Lax"
            )
            return response
        }

        app.get(PathComponent.constant(BrowserPage.scriptName)) { _ in
            var headers = HTTPHeaders()
            headers.add(name: .contentType, value: "text/javascript; charset=utf-8")
            return Response(headers: headers, body: .init(data: script))
        }

        app.on(.POST, "events", body: .collect(maxSize: "8kb")) { request async throws -> Response in
            guard let id = sessionID(in: request) else {
                throw Abort(.notFound, reason: "This counter session is no longer available.")
            }
            if request.headers.first(name: BrowserEvent.header) == "1" {
                let event = try request.content.decode(BrowserEvent.self)
                guard let result = await sessions.send(event, session: id) else {
                    throw Abort(.badRequest)
                }
                return htmlResponse(result.fragment, status: result.stale ? .conflict : .ok)
            }
            let event = try request.content.decode(Click.self)
            guard await sessions.click(event.action, session: id) else { throw Abort(.badRequest) }
            return request.redirect(to: "/")
        }
    }

    private struct Click: Content {
        let action: String
    }

    private static func sessionID(in request: Request) -> UUID? {
        request.cookies["counter-session"].flatMap { UUID(uuidString: $0.string) }
    }

    private static func htmlResponse(_ html: String, status: HTTPStatus = .ok) -> Response {
        var headers = HTTPHeaders()
        headers.add(name: .contentType, value: "text/html; charset=utf-8")
        headers.add(name: .cacheControl, value: "no-store")
        return Response(status: status, headers: headers, body: .init(string: html))
    }
}
