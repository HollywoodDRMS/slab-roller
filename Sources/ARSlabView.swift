import SwiftUI
import RealityKit
import ARKit

/// "See it on your table": a 3D slab of your card, placed on a real table with the camera.
/// Tap a table to put it down, drag to move it, pinch to resize, twist with two fingers to turn it.
/// Phones without AR (and the test iPhone) get a 3D slab that slowly turns instead.
struct ARSlabView: View {
    let name: String
    let setLine: String
    let price: Double
    let grade: Int?
    let images: [URL]
    @Environment(\.dismiss) private var dismiss
    @State private var picture: UIImage?
    @State private var label: UIImage?
    @State private var placed = false
    @State private var failed = false

    static var arAvailable: Bool { ARWorldTrackingConfiguration.isSupported }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let picture, let label {
                SlabARContainer(card: picture, label: label, placed: $placed)
                    .ignoresSafeArea()
            } else if failed {
                Text("Couldn't load this card's picture.").foregroundStyle(Theme.soft)
            } else {
                ProgressView("Building your slab…").tint(.white).foregroundStyle(.white)
            }
            VStack {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .bold))
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(Color.black.opacity(0.55)))
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                Spacer()
                Text(hint)
                    .font(.system(size: 15, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .background(Capsule().fill(Color.black.opacity(0.6)))
                    .padding(.bottom, 30)
                    .padding(.horizontal, 20)
            }
            .foregroundStyle(.white)
        }
        .statusBarHidden()
        .task { await build() }
    }

    private var hint: String {
        if !ARSlabView.arAvailable { return "3D view: drag to turn your slab" }
        return placed ? "Drag to move · pinch to resize · twist to turn" : "Point at a table, then tap it to place your slab"
    }

    private func build() async {
        var img: UIImage?
        for url in images {
            if url.isFileURL {
                img = UIImage(contentsOfFile: url.path)
            } else if let (data, response) = try? await URLSession.shared.data(from: url),
                      (response as? HTTPURLResponse)?.statusCode == 200 {
                img = UIImage(data: data)
            }
            if img != nil { break }
        }
        guard let img else { failed = true; return }
        picture = img
        let renderer = ImageRenderer(content: SlabLabelArt(name: name, setLine: setLine, grade: grade, price: price))
        renderer.scale = 3
        label = renderer.uiImage
        if label == nil { failed = true }
    }
}

/// The slab's label, drawn flat (it becomes a texture on the 3D slab)
private struct SlabLabelArt: View {
    let name: String
    let setLine: String
    let grade: Int?
    let price: Double

    var body: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 11, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.5)
                Text(setLine).font(.system(size: 8, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.5)
                Text(money(price)).font(.system(size: 8, weight: .bold)).foregroundStyle(Color(hex: 0x1f8a4c))
            }
            Spacer(minLength: 2)
            VStack(spacing: 0) {
                Text(grade.map { gradeWord($0) } ?? "RAW").font(.system(size: 6, weight: .heavy)).lineLimit(1)
                Text(grade.map(String.init) ?? "–").font(.system(size: 20, weight: .black))
            }
            .frame(width: 44)
        }
        .foregroundStyle(Color.black)
        .padding(.horizontal, 8)
        .frame(width: 240, height: 56)
        .background(Color.white)
        .overlay(Rectangle().stroke(Color(hex: 0xd42b2b), lineWidth: 4))
    }
}

/// The RealityKit view: AR on real phones, a turning 3D view otherwise
private struct SlabARContainer: UIViewRepresentable {
    let card: UIImage
    let label: UIImage
    @Binding var placed: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> ARView {
        let ar = ARSlabView.arAvailable
        let view = ARView(frame: .zero, cameraMode: ar ? .ar : .nonAR, automaticallyConfigureSession: false)
        let slab = Coordinator.makeSlab(card: card, label: label)
        context.coordinator.slab = slab
        context.coordinator.view = view
        if ar {
            let config = ARWorldTrackingConfiguration()
            config.planeDetection = [.horizontal]
            config.environmentTexturing = .automatic
            view.session.run(config)
            let coaching = ARCoachingOverlayView()
            coaching.session = view.session
            coaching.goal = .horizontalPlane
            coaching.activatesAutomatically = true
            coaching.frame = view.bounds
            coaching.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(coaching)
            view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:))))
        } else {
            // no AR: show the slab in front of a dark backdrop and let it turn
            view.environment.background = .color(UIColor(red: 0.05, green: 0.08, blue: 0.07, alpha: 1))
            let anchor = AnchorEntity(world: .zero)
            slab.position = [0, -0.06, 0]
            anchor.addChild(slab)
            let light = DirectionalLight()
            light.light.intensity = 3000
            light.look(at: .zero, from: [0.3, 0.4, 0.5], relativeTo: nil)
            anchor.addChild(light)
            let camera = PerspectiveCamera()
            camera.look(at: [0, 0.01, 0], from: [0, 0.03, 0.32], relativeTo: nil)
            anchor.addChild(camera)
            view.scene.addAnchor(anchor)
            context.coordinator.startTurning()
            view.addGestureRecognizer(UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:))))
        }
        return view
    }

    func updateUIView(_ view: ARView, context: Context) {}

    static func dismantleUIView(_ view: ARView, coordinator: Coordinator) {
        coordinator.timer?.invalidate()
        view.session.pause()
    }

    final class Coordinator: NSObject {
        let parent: SlabARContainer
        var slab: ModelEntity?
        weak var view: ARView?
        var timer: Timer?
        var turn: Float = 0
        var anchor: AnchorEntity?

        init(_ parent: SlabARContainer) { self.parent = parent }

        /// A graded-card slab, about life size: clear plastic case, the card inside, a label on top, on a little stand
        static func makeSlab(card: UIImage, label: UIImage) -> ModelEntity {
            // real slabs are about 8.3 x 13.7 cm; the card is 6.3 x 8.8 cm
            let root = ModelEntity()
            var glass = PhysicallyBasedMaterial()
            glass.baseColor = .init(tint: UIColor(white: 1, alpha: 1))
            glass.roughness = 0.05
            glass.metallic = 0.0
            glass.blending = .transparent(opacity: .init(floatLiteral: 0.22))
            let caseBox = ModelEntity(mesh: .generateBox(width: 0.083, height: 0.137, depth: 0.007, cornerRadius: 0.004),
                                      materials: [glass])
            root.addChild(caseBox)

            if let cg = card.cgImage, let tex = try? TextureResource.generate(from: cg, options: .init(semantic: .color)) {
                var m = UnlitMaterial()
                m.color = .init(tint: .white, texture: .init(tex))
                let front = ModelEntity(mesh: .generatePlane(width: 0.063, height: 0.088), materials: [m])
                front.position = [0, -0.017, 0.0012]
                root.addChild(front)
                // the back of the card: plain dark blue
                let back = ModelEntity(mesh: .generatePlane(width: 0.063, height: 0.088),
                                       materials: [SimpleMaterial(color: UIColor(red: 0.15, green: 0.3, blue: 0.7, alpha: 1), isMetallic: false)])
                back.position = [0, -0.017, -0.0012]
                back.orientation = simd_quatf(angle: .pi, axis: [0, 1, 0])
                root.addChild(back)
            }
            if let cg = label.cgImage, let tex = try? TextureResource.generate(from: cg, options: .init(semantic: .color)) {
                var m = UnlitMaterial()
                m.color = .init(tint: .white, texture: .init(tex))
                let tag = ModelEntity(mesh: .generatePlane(width: 0.072, height: 0.0168), materials: [m])
                tag.position = [0, 0.052, 0.0013]
                root.addChild(tag)
            }
            // a small clear stand so it stands up on the table
            let stand = ModelEntity(mesh: .generateBox(width: 0.07, height: 0.006, depth: 0.035, cornerRadius: 0.002),
                                    materials: [glass])
            stand.position = [0, -0.0715, 0]
            root.addChild(stand)
            // stand it up: the bottom of the stand sits on the table
            root.position = [0, 0.0745, 0]
            let holder = ModelEntity()
            holder.addChild(root)
            holder.generateCollisionShapes(recursive: true)
            return holder
        }

        @objc func tap(_ g: UITapGestureRecognizer) {
            guard let view, let slab else { return }
            let point = g.location(in: view)
            guard let hit = view.raycast(from: point, allowing: .estimatedPlane, alignment: .horizontal).first else { return }
            if let anchor {
                anchor.setTransformMatrix(hit.worldTransform, relativeTo: nil)
                return
            }
            let a = AnchorEntity(world: hit.worldTransform)
            // face the camera
            if let cam = view.session.currentFrame?.camera.transform {
                let toCam = SIMD3<Float>(cam.columns.3.x - hit.worldTransform.columns.3.x, 0,
                                         cam.columns.3.z - hit.worldTransform.columns.3.z)
                let angle = atan2(toCam.x, toCam.z)
                slab.orientation = simd_quatf(angle: angle, axis: [0, 1, 0])
            }
            a.addChild(slab)
            view.scene.addAnchor(a)
            view.installGestures([.translation, .rotation, .scale], for: slab)
            anchor = a
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            DispatchQueue.main.async { self.parent.placed = true }
        }

        func startTurning() {
            timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                guard let self, let slab = self.slab else { return }
                self.turn += 0.012
                slab.orientation = simd_quatf(angle: sin(self.turn) * 0.7, axis: [0, 1, 0])
            }
        }

        @objc func pan(_ g: UIPanGestureRecognizer) {
            guard let slab else { return }
            timer?.invalidate()
            timer = nil
            let dx = Float(g.translation(in: g.view).x) / 120
            turn += dx
            slab.orientation = simd_quatf(angle: turn, axis: [0, 1, 0])
            g.setTranslation(.zero, in: g.view)
        }
    }
}
