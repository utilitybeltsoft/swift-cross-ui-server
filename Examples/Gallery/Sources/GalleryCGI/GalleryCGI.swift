import Foundation
import GalleryDemo
import ServerHosting

@main
struct GalleryCGI {
    @MainActor static func main() {
        CGIHost.run(cookieName: GallerySession.cookieName, cookiePath: "/apps/swiftcrossui/web-phoenix-demo/") {
            environment in
            guard let directory = environment["GALLERY_SESSION_DIRECTORY"] else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try GallerySession.open(directory: URL(fileURLWithPath: directory), eventPath: "./gallery.cgi")
        }
    }
}
