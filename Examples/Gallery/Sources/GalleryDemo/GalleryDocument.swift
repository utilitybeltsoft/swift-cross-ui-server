import Foundation

public enum GalleryDocument {
    public static func asset(_ name: String, extension suffix: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: suffix) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try Data(contentsOf: url)
    }
}
