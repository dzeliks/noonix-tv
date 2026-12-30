#if os(iOS)
import PhotosUI
import SwiftUI

/// a profile's picture from the phone's own photos (android: the "+"): the system's picker, which needs no
/// permission. it lands in the avatars folder as a square of 512, named picture-… like android's
@MainActor
final class PhotoPick: NSObject, PHPickerViewControllerDelegate {
    private static var now: PhotoPick?
    private let dir: String
    private let done: (String?) -> Void

    private init(dir: String, done: @escaping (String?) -> Void) { self.dir = dir; self.done = done }

    /// done(the file's path; nil: none picked, "": it couldn't be read)
    static func open(into dir: String, done: @escaping (String?) -> Void) {
        guard var top = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap(\.windows)
            .first(where: \.isKeyWindow)?.rootViewController else { return }
        while let p = top.presentedViewController { top = p }
        var c = PHPickerConfiguration()
        c.filter = .images
        c.selectionLimit = 1
        c.preferredAssetRepresentationMode = .compatible
        let v = PHPickerViewController(configuration: c)
        let me = PhotoPick(dir: dir, done: done)
        now = me
        v.delegate = me
        v.overrideUserInterfaceStyle = .dark
        top.present(v, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        Self.now = nil
        guard let p = results.first?.itemProvider, p.canLoadObject(ofClass: UIImage.self) else { done(results.isEmpty ? nil : ""); return }
        let dir = dir, done = done
        _ = p.loadObject(ofClass: UIImage.self) { img, _ in
            let path = (img as? UIImage).flatMap { Self.save($0, dir) } ?? ""
            DispatchQueue.main.async { done(path) }
        }
    }

    /// the middle square, upright as the photo is seen
    private nonisolated static func save(_ img: UIImage, _ dir: String) -> String? {
        let side: CGFloat = 512, k = side / max(1, min(img.size.width, img.size.height))
        let w = img.size.width * k, h = img.size.height * k
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        let out = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: f).image { _ in
            img.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
        }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let path = dir + "/picture-\(Int(Date().timeIntervalSince1970 * 1000)).jpg"
        guard let d = out.jpegData(compressionQuality: 0.88), (try? d.write(to: URL(fileURLWithPath: path))) != nil else { return nil }
        return path
    }
}
#endif
