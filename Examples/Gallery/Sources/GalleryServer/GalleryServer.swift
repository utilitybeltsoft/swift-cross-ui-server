import Foundation
import GalleryDemo
import ServerBackend
import ServerHosting
import Vapor

@main
struct GalleryServer {
    static func main() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("swiftcrossui-gallery-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }

        let app = try await Application.make()
        do {
            app.http.server.configuration.hostname = "127.0.0.1"
            app.http.server.configuration.port = 8781
            try configure(app, directory: directory)
            try await app.execute()
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    @MainActor private static func configure(_ app: Application, directory: URL) throws {
        let session = try GallerySession.open(directory: directory, eventPath: "./events")
        let signer = session.cookieSigner
        let cookieName = GallerySession.cookieName

        app.get { request async throws -> Response in
            let (id, signed) = signer.session(for: request.cookies[cookieName]?.string, name: cookieName)
            let html = try await session.document(for: id)
            let response = htmlResponse(html)
            response.headers.add(name: .setCookie, value:
                "\(cookieName)=\(signed); Path=/; HttpOnly; SameSite=Lax")
            return response
        }

        // Vapor rejects streams at the collection limit and skips collection for buffered bodies.
        let streamLimit = ByteCount(value: BrowserEvent.maximumBodyBytes + 1)
        app.on(.POST, "events", body: .collect(maxSize: streamLimit)) { request async throws -> Response in
            let bytes = request.body.data?.readableBytes ?? 0
            guard bytes <= BrowserEvent.maximumBodyBytes else {
                throw Abort(.payloadTooLarge)
            }
            guard request.headers.first(name: BrowserEvent.header) == "1",
                let id = signer.verifiedID(for: request.cookies[cookieName]?.string, name: cookieName)
            else {
                throw Abort(.badRequest)
            }
            let event = try request.content.decode(BrowserEvent.self)
            guard bytes <= event.bodyByteLimit else { throw Abort(.payloadTooLarge) }
            // This local HTTP demo accepts character counts only.
            guard event.event != BrowserEvent.passwordSubmit else { throw Abort(.badRequest) }
            do {
                switch try await session.forClient(at: request.remoteAddress?.ipAddress).send(event, session: id) {
                    case .fragment(let html): return htmlResponse(html)
                    case .stale(let html): return htmlResponse(html, status: .conflict)
                    case .invalid: throw Abort(.badRequest)
                }
            } catch BrowserSessionError.clientLimitReached {
                let response = htmlResponse("Too many new sessions from this network. Try again later.",
                    status: .tooManyRequests)
                response.headers.replaceOrAdd(name: .retryAfter, value: "60")
                return response
            } catch BrowserSessionError.capacityReached {
                return htmlResponse("Session storage is full. Try again later.", status: .serviceUnavailable)
            } catch BrowserSessionError.snapshotTooLarge {
                return htmlResponse("This change is too large to save. Try a smaller change.", status: .payloadTooLarge)
            } catch BrowserSessionError.storageLimitReached {
                return htmlResponse("Session storage is full. Try again later.", status: .insufficientStorage)
            }
        }

        for (name, asset, type) in [
            (BrowserPage.scriptName, try BrowserPage.script(), "text/javascript; charset=utf-8"),
            (BrowserPage.baseStylesheetName, try BrowserPage.baseStylesheet(), "text/css; charset=utf-8"),
            ("gallery.css", try GalleryDocument.asset("gallery", extension: "css"), "text/css; charset=utf-8"),
            ("sample.png", try GalleryDocument.asset("sample", extension: "png"), "image/png"),
        ] {
            app.get(PathComponent.constant(name)) { _ in
                Response(headers: ["Content-Type": type], body: .init(data: asset))
            }
        }
    }

    private static func htmlResponse(_ html: String, status: HTTPStatus = .ok) -> Response {
        Response(status: status, headers: [
            "Content-Type": "text/html; charset=utf-8",
            "Cache-Control": "no-store",
        ], body: .init(string: html))
    }
}
