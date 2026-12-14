import Foundation
import GalleryDemo
import ServerBackend
import ServerHosting
import Vapor

@main
struct GalleryServer {
    static func main() async throws {
        let app = try await Application.make()
        do {
            app.http.server.configuration.hostname = "127.0.0.1"
            app.http.server.configuration.port = 8781
            try configure(app)
            try await app.execute()
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    @MainActor private static func configure(_ app: Application) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("swiftcrossui-gallery-\(UUID().uuidString)", isDirectory: true)
        let session = try GallerySession.open(directory: directory, eventPath: "./events")

        app.get { request async throws -> Response in
            let id = await sessionID(request) ?? UUID()
            let html = try await session.document(for: id)
            let response = htmlResponse(html)
            response.headers.add(name: .setCookie, value:
                "\(GallerySession.cookieName)=\(id.uuidString); Path=/; HttpOnly; SameSite=Lax")
            return response
        }

        app.on(.POST, "events", body: .collect(maxSize: "8kb")) { request async throws -> Response in
            guard request.headers.first(name: BrowserEvent.header) == "1", let id = await sessionID(request) else {
                throw Abort(.badRequest)
            }
            let event = try request.content.decode(BrowserEvent.self)
            switch try await session.send(event, session: id) {
                case .fragment(let html): return htmlResponse(html)
                case .stale(let html): return htmlResponse(html, status: .conflict)
                case .invalid: throw Abort(.badRequest)
            }
        }

        let script = try BrowserPage.script()
        app.get(PathComponent.constant(BrowserPage.scriptName)) { _ in
            Response(headers: ["Content-Type": "text/javascript; charset=utf-8"], body: .init(data: script))
        }

        for (name, suffix, type) in [
            ("gallery", "css", "text/css; charset=utf-8"),
            ("sample", "png", "image/png"),
        ] {
            let asset = try GalleryDocument.asset(name, extension: suffix)
            app.get(PathComponent.constant("\(name).\(suffix)")) { _ in
                Response(headers: ["Content-Type": type], body: .init(data: asset))
            }
        }
    }

    @MainActor private static func sessionID(_ request: Request) -> UUID? {
        request.cookies[GallerySession.cookieName].flatMap { UUID(uuidString: $0.string) }
    }

    private static func htmlResponse(_ html: String, status: HTTPStatus = .ok) -> Response {
        Response(status: status, headers: [
            "Content-Type": "text/html; charset=utf-8",
            "Cache-Control": "no-store",
        ], body: .init(string: html))
    }
}
