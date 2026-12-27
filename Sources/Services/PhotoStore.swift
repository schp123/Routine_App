import SwiftUI
import UIKit

/// Fotos liegen nur im geschützten App-Ordner auf dem iPhone.
enum PhotoStore {
    private static let cache = NSCache<NSString, UIImage>()

    private static var folder: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Fotos", isDirectory: true)
        if !FileManager.default.fileExists(atPath: base.path) {
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        }
        return base
    }

    static func save(_ image: UIImage) throws -> String {
        let small = image.scaled(maxSide: 1800)
        guard let data = small.jpegData(compressionQuality: 0.88) else { throw AppError("Das Foto konnte nicht gespeichert werden.") }
        let name = UUID().uuidString + ".jpg"
        try data.write(to: folder.appendingPathComponent(name), options: [.atomic, .completeFileProtection])
        cache.setObject(small, forKey: name as NSString)
        return name
    }

    static func load(_ name: String?) -> UIImage? {
        guard let name, !name.isEmpty else { return nil }
        if let hit = cache.object(forKey: name as NSString) { return hit }
        guard let img = UIImage(contentsOfFile: folder.appendingPathComponent(name).path) else { return nil }
        cache.setObject(img, forKey: name as NSString)
        return img
    }

    static func delete(_ name: String?) {
        guard let name, !name.isEmpty else { return }
        cache.removeObject(forKey: name as NSString)
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
    }
}

struct AppError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}

extension UIImage {
    /// Verkleinert und richtet das Bild auf. Beim Neuzeichnen fallen auch Orts- und Kameradaten weg.
    func scaled(maxSide: CGFloat) -> UIImage {
        let f = min(1, maxSide / max(size.width, size.height, 1))
        let target = CGSize(width: (size.width * f).rounded(), height: (size.height * f).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }

    func dataURL(maxSide: CGFloat) -> String? {
        scaled(maxSide: maxSide).jpegData(compressionQuality: 0.82).map { "data:image/jpeg;base64," + $0.base64EncodedString() }
    }
}

/// Foto füllend in festem Rahmen, mit ruhigem Platzhalter.
struct PhotoBox: View {
    let file: String?
    var placeholder: String = ""
    var body: some View {
        T.photo
            .overlay {
                if let img = PhotoStore.load(file) {
                    Image(uiImage: img).resizable().scaledToFill()
                } else if !placeholder.isEmpty {
                    Text(placeholder).font(T.font(14)).foregroundStyle(Color(hex: "#55554F")).multilineTextAlignment(.center).padding(12)
                }
            }
            .rounded(T.inner)
            .contentShape(Rectangle())
    }
}
