import SwiftUI
import PhotosUI
import UIKit

/// Zwei Knöpfe: Kamera und Mediathek.
struct PhotoSource: View {
    var cameraTitle = "Fotografieren"
    let onImage: (UIImage) -> Void
    @State private var camera = false
    @State private var pick: PhotosPickerItem?

    var body: some View {
        HStack(spacing: 8) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button(cameraTitle) { camera = true }.buttonStyle(OutlineButton())
            }
            PhotosPicker(selection: $pick, matching: .images) { Text("Aus Mediathek") }.buttonStyle(OutlineButton())
        }
        .fullScreenCover(isPresented: $camera) { SystemCamera(onImage: onImage).ignoresSafeArea() }
        .onChange(of: pick) { _, p in
            guard let p else { return }
            Task {
                if let d = try? await p.loadTransferable(type: Data.self), let img = UIImage(data: d) { onImage(img) }
                pick = nil
            }
        }
    }
}

struct SystemCamera: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: SystemCamera
        init(_ p: SystemCamera) { parent = p }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { parent.onImage(img) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
