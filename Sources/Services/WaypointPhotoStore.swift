import Foundation
import UIKit

enum WaypointPhotoStore {
    private static var photosDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("WaypointPhotos", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func saveImageData(_ data: Data) -> String? {
        guard let image = UIImage(data: data),
              let compressed = image.jpegData(compressionQuality: 0.78) else {
            return nil
        }
        let name = "\(UUID().uuidString).jpg"
        let url = photosDirectory.appendingPathComponent(name)
        do {
            try compressed.write(to: url, options: .atomic)
            return name
        } catch {
            return nil
        }
    }

    static func loadImage(named fileName: String) -> UIImage? {
        let url = photosDirectory.appendingPathComponent(fileName)
        return UIImage(contentsOfFile: url.path)
    }

    static func deleteImage(named fileName: String) {
        let url = photosDirectory.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: url)
    }
}
