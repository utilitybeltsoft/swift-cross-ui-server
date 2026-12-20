import Foundation
import GalleryDemo
import ServerHosting

@main
struct GalleryCGI {
    @MainActor static func main() {
        let script = ProcessInfo.processInfo.environment["SCRIPT_NAME"]
        CGIHost.run(cookieName: GallerySession.cookieName, cookiePath: cookiePath(for: script)) {
            environment in
            guard let directory = environment["GALLERY_SESSION_DIRECTORY"] else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try GallerySession.open(directory: URL(fileURLWithPath: directory), eventPath: "./gallery.cgi")
        }
    }

    // Scope the session to the directory that serves this copy of the gallery.
    private static func cookiePath(for script: String?) -> String {
        guard let script, script.hasPrefix("/"), let slash = script.lastIndex(of: "/") else { return "/" }
        let path = script[...slash]
        // Only printable ASCII other than ';' can appear in a cookie path.
        guard path.utf8.allSatisfy({ (0x20...0x7E).contains($0) && $0 != 0x3B }) else { return "/" }
        return String(path)
    }
}
