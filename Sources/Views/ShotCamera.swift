import SwiftUI
import SwiftData
import AVFoundation
import PhotosUI

/// Kamera mit Umriss und Hinweisen, damit Vergleichsfotos gleich aufgenommen werden.
final class CameraModel: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate, AVCaptureMetadataOutputObjectsDelegate {
    @Published var hint = ""
    @Published var ready = false
    @Published var denied = false
    @Published var shot: UIImage?

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "de.egler.routine.camera")
    private let photo = AVCapturePhotoOutput()
    private let meta = AVCaptureMetadataOutput()
    private var device: AVCaptureDevice?
    private var face = true
    private var lastFace = Date.distantPast

    func start(face: Bool) {
        AVCaptureDevice.requestAccess(for: .video) { ok in
            guard ok else { DispatchQueue.main.async { self.denied = true }; return }
            self.queue.async { self.configure(face: face) }
        }
    }

    func stop() { queue.async { if self.session.isRunning { self.session.stopRunning() } } }

    private func configure(face: Bool) {
        self.face = face
        session.beginConfiguration()
        session.inputs.forEach { session.removeInput($0) }
        session.sessionPreset = .photo
        // Gesicht: Frontkamera. Spiegel: Rückkamera, das Display zeigt dann den Spiegel.
        guard let dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: face ? .front : .back),
              let input = try? AVCaptureDeviceInput(device: dev), session.canAddInput(input) else {
            session.commitConfiguration()
            DispatchQueue.main.async { self.denied = true }
            return
        }
        session.addInput(input)
        device = dev
        if session.canAddOutput(photo) { session.addOutput(photo) }
        if session.canAddOutput(meta) { session.addOutput(meta); meta.setMetadataObjectsDelegate(self, queue: .main) }
        if meta.availableMetadataObjectTypes.contains(.face) { meta.metadataObjectTypes = [.face] }
        if let c = photo.connection(with: .video), c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
        session.commitConfiguration()
        session.startRunning()
        DispatchQueue.main.async {
            self.ready = true
            self.hint = face ? "Gesicht in den Umriss bringen" : "Ganzen Körper in den Umriss bringen"
        }
    }

    func capture() {
        queue.async {
            guard self.session.isRunning, self.photo.connection(with: .video) != nil else { return }
            let s = AVCapturePhotoSettings()
            s.flashMode = .off
            self.photo.capturePhoto(with: s, delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard let d = photo.fileDataRepresentation(), let img = UIImage(data: d) else {
            DispatchQueue.main.async { self.hint = "Das Foto hat nicht geklappt. Bitte noch einmal." }
            return
        }
        let upright = img.scaled(maxSide: 2400)
        DispatchQueue.main.async { self.shot = upright }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard face else { return }
        // Im Hochformat entspricht die Breite der Sensorkoordinaten der Höhe des Gesichts.
        guard let f = objects.first(where: { $0.type == .face }) else {
            if Date().timeIntervalSince(lastFace) > 1 { update("Gesicht in den Umriss bringen") }
            return
        }
        lastFace = Date()
        if let d = device, d.iso > d.activeFormat.maxISO * 0.45 { update("Zu dunkel. Geh näher ans Fenster."); return }
        let size = f.bounds.width
        if size < 0.32 { update("Etwas näher") }
        else if size > 0.62 { update("Etwas weiter weg") }
        else { update("Passt. Ruhig halten.") }
    }

    private func update(_ s: String) { if hint != s { hint = s } }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    final class V: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
    func makeUIView(context: Context) -> V {
        let v = V()
        v.preview.session = session
        v.preview.videoGravity = .resizeAspectFill
        return v
    }
    func updateUIView(_ v: V, context: Context) {}
}

struct ShotCamera: View {
    let target: CameraTarget
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Shot.date, order: .reverse) private var shots: [Shot]
    @StateObject private var cam = CameraModel()
    @State private var face = true
    @State private var ghost = false
    @State private var countdown = 0
    @State private var pick: PhotosPickerItem?
    @State private var error: String?

    private var previous: UIImage? { PhotoStore.load(shots.first { $0.kindRaw == (face ? ShotKind.face : .mirror).rawValue }?.file) }

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Text(face ? "Gesichtsfoto" : "Spiegelfoto").font(T.font(20, .medium))
                Spacer()
                Button("Schließen") { dismiss() }.font(T.font(14)).underline().frame(minHeight: 44)
            }
            .padding(.horizontal, 20)
            stage.padding(.horizontal, 20)
            Text(error ?? (cam.shot == nil ? cam.hint : "Scharf und gut beleuchtet?"))
                .font(T.font(15)).multilineTextAlignment(.center).frame(minHeight: 42).padding(.horizontal, 20)
            if let img = cam.shot { confirm(img) } else { controls }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: "#1B1B1A").ignoresSafeArea())
        .foregroundStyle(.white).tint(.white)
        .onAppear { face = target.isFace; cam.start(face: face) }
        .onDisappear { cam.stop() }
        .onChange(of: pick) { _, p in
            guard let p else { return }
            Task {
                if let d = try? await p.loadTransferable(type: Data.self), let img = UIImage(data: d) { cam.shot = img }
                pick = nil
            }
        }
    }

    private var stage: some View {
        Color(hex: "#333331")
            .aspectRatio(3 / 4, contentMode: .fit)
            .overlay {
                if let img = cam.shot {
                    Image(uiImage: img).resizable().scaledToFill()
                } else if cam.denied {
                    Text("Kein Zugriff auf die Kamera. Erlaube ihn in den iPhone-Einstellungen unter „Routine“ oder wähle ein Foto aus der Mediathek.")
                        .font(T.font(15)).multilineTextAlignment(.center).padding(24)
                } else {
                    CameraPreview(session: cam.session)
                    if ghost, let p = previous {
                        // Die Vorschau der Frontkamera ist gespiegelt, das gespeicherte Foto nicht.
                        Image(uiImage: p).resizable().scaledToFill().scaleEffect(x: face ? -1 : 1).opacity(0.35).allowsHitTesting(false)
                    }
                    Outline(face: face).stroke(.white, style: StrokeStyle(lineWidth: 2, dash: [6, 7])).allowsHitTesting(false)
                }
                if countdown > 0 { Text("\(countdown)").font(T.font(96, .medium)).shadow(radius: 8) }
            }
            .clipped()
    }

    private var controls: some View {
        VStack(spacing: 18) {
            HStack {
                PhotosPicker(selection: $pick, matching: .images) { Text("Mediathek").font(T.font(14)).frame(width: 96, height: 44) }
                Spacer()
                Button(action: release) {
                    Circle().fill(.white).padding(5).overlay(Circle().stroke(.white, lineWidth: 2)).frame(width: 74, height: 74)
                }
                .accessibilityLabel("Auslösen").disabled(!cam.ready || countdown > 0)
                Spacer()
                Button(ghost ? "Umriss" : "Letztes Foto") { ghost.toggle() }
                    .font(T.font(14)).frame(width: 96, height: 44).disabled(previous == nil).opacity(previous == nil ? 0.4 : 1)
            }
            .padding(.horizontal, 20)
            HStack(spacing: 0) {
                mode("Gesicht", true); mode("Spiegel", false)
            }
            .frame(width: 240).overlay(Rectangle().stroke(Color(hex: "#8A8A85"), lineWidth: 1))
        }
    }

    private func mode(_ title: String, _ f: Bool) -> some View {
        Button {
            guard face != f else { return }
            face = f
            cam.start(face: f)
        } label: {
            Text(title).font(T.font(14)).frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(face == f ? T.ink : .white).background(face == f ? Color.white : .clear)
        }
        .accessibilityAddTraits(face == f ? .isSelected : [])
    }

    private func confirm(_ img: UIImage) -> some View {
        VStack(spacing: 10) {
            Button("Speichern") { save(img) }
                .font(T.font(16, .medium)).foregroundStyle(T.ink).frame(maxWidth: .infinity, minHeight: 52).background(.white)
            Button("Neu aufnehmen") { cam.shot = nil }.font(T.font(15)).frame(minHeight: 44)
        }
        .padding(.horizontal, 20)
    }

    /// Drei Sekunden Vorlauf, damit das Tippen das Bild nicht verwackelt.
    private func release() {
        Task {
            for n in stride(from: 3, to: 0, by: -1) {
                countdown = n
                try? await Task.sleep(for: .seconds(1))
            }
            countdown = 0
            cam.capture()
        }
    }

    private func save(_ img: UIImage) {
        do {
            let file = try PhotoStore.save(img)
            ctx.insert(Shot(date: .now, kind: face ? .face : .mirror, file: file))
            try ctx.save()
            RoutineLogic.completeFirst(face ? .facePhoto : .mirrorPhoto, day: .now, in: ctx)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

struct Outline: Shape {
    let face: Bool
    func path(in r: CGRect) -> Path {
        var p = Path()
        if face {
            let h = r.height * 0.66, w = h * 0.7
            p.addEllipse(in: CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h))
        } else {
            let h = r.height
            p.addEllipse(in: CGRect(x: r.midX - h * 0.055, y: r.minY + h * 0.05, width: h * 0.11, height: h * 0.14))
            p.addRoundedRect(in: CGRect(x: r.midX - h * 0.14, y: r.minY + h * 0.21, width: h * 0.28, height: h * 0.72), cornerSize: CGSize(width: h * 0.08, height: h * 0.08))
        }
        return p
    }
}
