import SwiftUI

// A card or slab you can hold: drag to tilt it in 3D, swipe across to flip it over.
// It springs back when you let go, sways gently on its own, has real thickness,
// a glare that moves with the angle, and a shadow on the floor.

// MARK: - Spring maths

enum TiltSpring {
    /// Stiffness and bounciness of the spring that pulls the card back
    static let omega: Double = 10
    static let zeta: Double = 0.5

    /// Value of a spring t seconds after release, starting at x0 moving at v0, settling on target
    static func value(from x0: Double, velocity v0: Double, to target: Double, t: Double) -> Double {
        if t <= 0 { return x0 }
        let a: Double = x0 - target
        let wd: Double = omega * sqrt(1 - zeta * zeta)
        let b: Double = (v0 + zeta * omega * a) / wd
        return target + exp(-zeta * omega * t) * (a * cos(wd * t) + b * sin(wd * t))
    }
}

/// Where the card is facing: yaw turns it left/right, pitch tips it forward/back (degrees)
struct TiltPose {
    var yaw: Double = 0
    var pitch: Double = 0
    var scale: Double = 1
}

// MARK: - The tilting view

struct TiltView<Front: View, Back: View>: View {
    let width: CGFloat
    /// width / height
    let aspect: CGFloat
    var thickness: CGFloat = 3
    var corner: CGFloat = 12
    var edge: Color = Color(hex: 0xd8d6cf)
    /// 0 = plain card, 1 = strong rainbow foil
    var holo: Double = 0
    /// Slabs: clear plastic with sharp reflections
    var glass: Bool = false
    var interactive: Bool = true
    var idle: Bool = true
    var shadow: Bool = true
    /// When set, the card swoops in from an angle at this moment
    var entrance: Date? = nil
    /// Used only by the screenshot step: tilts and flips by itself
    var demo: Bool = false
    /// Starts showing the back (for turning a slab over to see its grade)
    var startFlipped: Bool = false
    /// Change this number to flip the card from outside
    var flipSignal: Int = 0
    /// Told which side faces you after every flip (true = front)
    var onFace: ((Bool) -> Void)? = nil
    @ViewBuilder let front: () -> Front
    @ViewBuilder let back: () -> Back

    @State private var dragging = false
    @State private var liveYaw: Double = 0
    @State private var livePitch: Double = 0
    @State private var grabYaw: Double = 0
    @State private var grabPitch: Double = 0
    @State private var baseYaw: Double = 0
    @State private var releaseAt = Date.distantPast
    @State private var fromYaw: Double = 0
    @State private var fromPitch: Double = 0
    @State private var velYaw: Double = 0
    @State private var velPitch: Double = 0
    @State private var born = Date()
    @State private var motionOn = false

    private var height: CGFloat { width / aspect }

    var body: some View {
        TimelineView(.animation) { context in
            let pose: TiltPose = poseAt(context.date)
            TiltBody(pose: pose, width: width, height: height, thickness: thickness, corner: corner,
                     edge: edge, holo: holo, glass: glass, shadow: shadow, front: front, back: back)
        }
        .frame(width: width, height: height)
        .contentShape(Rectangle())
        .gesture(dragGesture, including: interactive ? .all : .subviews)
        .onTapGesture(count: 2) {
            if interactive { flip(by: 180) }
        }
        .onAppear {
            if interactive && !motionOn {
                motionOn = true
                MotionTilt.shared.start()
            }
            if startFlipped && baseYaw == 0 {
                baseYaw = 180
                fromYaw = 180
            }
        }
        .onChange(of: flipSignal) { _ in flip(by: 180) }
        .onDisappear {
            if motionOn {
                motionOn = false
                MotionTilt.shared.stop()
            }
        }
    }

    private var frontShowing: Bool { Int((baseYaw / 180).rounded()) % 2 == 0 }

    // MARK: Pose

    private func poseAt(_ date: Date) -> TiltPose {
        var pose = TiltPose()
        if dragging {
            pose.yaw = liveYaw
            pose.pitch = livePitch
        } else {
            let t: Double = date.timeIntervalSince(releaseAt)
            pose.yaw = TiltSpring.value(from: fromYaw, velocity: velYaw, to: baseYaw, t: t)
            pose.pitch = TiltSpring.value(from: fromPitch, velocity: velPitch, to: 0, t: t)
            if idle {
                // a slow gentle sway once it has settled
                let settle: Double = fxSmooth((t - 0.5) / 1.2)
                let life: Double = date.timeIntervalSince(born)
                pose.yaw += settle * (6 * sin(life * 0.85) + 1.5 * sin(life * 2.1))
                pose.pitch += settle * (3.5 * sin(life * 0.65 + 1.3))
            }
        }
        if !dragging && interactive {
            // tilt to shine: lean with the phone
            pose.yaw += MotionTilt.shared.yaw
            pose.pitch += MotionTilt.shared.pitch
        }
        if demo {
            let life: Double = date.timeIntervalSince(born)
            let reach: Double = fxSmooth((life - 1) / 1.5)
            pose.yaw += reach * 26 * sin(life * 1.1)
            pose.pitch += reach * 14 * sin(life * 0.8 + 0.6)
            pose.yaw += 180 * fxSmooth((life - 6.5) / 0.9) - 180 * fxSmooth((life - 10) / 0.9)
        }
        if let entrance {
            let e: Double = date.timeIntervalSince(entrance)
            pose.yaw += TiltSpring.value(from: -38, velocity: 0, to: 0, t: max(e, 0))
            pose.pitch += TiltSpring.value(from: 14, velocity: 0, to: 0, t: max(e, 0))
            pose.scale = TiltSpring.value(from: 0.82, velocity: 0, to: 1, t: max(e, 0))
        }
        return pose
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                if !dragging {
                    let now: TiltPose = poseAt(Date())
                    grabYaw = now.yaw
                    grabPitch = now.pitch
                    dragging = true
                }
                liveYaw = grabYaw + Double(value.translation.width) * 0.42
                let rawPitch: Double = grabPitch - Double(value.translation.height) * 0.3
                livePitch = TiltView.soften(rawPitch, limit: 32)
            }
            .onEnded { value in
                let flingX: Double = Double(value.predictedEndTranslation.width - value.translation.width)
                let flingY: Double = Double(value.predictedEndTranslation.height - value.translation.height)
                let vYaw: Double = min(max(flingX * 0.42 * 4, -1100), 1100)
                let vPitch: Double = min(max(-flingY * 0.3 * 4, -500), 500)
                // flip when dragged or flung past side-on, but only one flip per swipe
                let projected: Double = liveYaw + vYaw * 0.12
                var turns: Double = ((projected - baseYaw) / 180).rounded()
                turns = min(max(turns, -1), 1)
                let target: Double = baseYaw + 180 * turns
                if turns != 0 {
                    Haptics.impact(.soft)
                }
                fromYaw = liveYaw
                fromPitch = livePitch
                velYaw = vYaw
                velPitch = vPitch
                baseYaw = target
                if turns != 0 { onFace?(frontShowing) }
                releaseAt = Date()
                dragging = false
            }
    }

    private func flip(by amount: Double) {
        let now: TiltPose = poseAt(Date())
        fromYaw = now.yaw
        fromPitch = now.pitch
        velYaw = 0
        velPitch = 0
        baseYaw += amount
        onFace?(frontShowing)
        releaseAt = Date()
        Haptics.impact(.soft)
    }

    /// Lets the pitch go past the limit only a little, like stretching a rubber band
    static func soften(_ value: Double, limit: Double) -> Double {
        if abs(value) <= limit { return value }
        let over: Double = abs(value) - limit
        let extra: Double = limit * 0.35 * (1 - exp(-over / (limit * 0.6)))
        return value > 0 ? limit + extra : -(limit + extra)
    }
}

/// Draws one frame of the tilted card
private struct TiltBody<Front: View, Back: View>: View {
    let pose: TiltPose
    let width: CGFloat
    let height: CGFloat
    let thickness: CGFloat
    let corner: CGFloat
    let edge: Color
    let holo: Double
    let glass: Bool
    let shadow: Bool
    let front: () -> Front
    let back: () -> Back

    /// SwiftUI's turn direction for a positive yaw; the thickness shows on the side coming towards you
    static var sideSign: Double { -1 }

    var body: some View {
        let yawRad: Double = pose.yaw * Double.pi / 180
        let pitchRad: Double = pose.pitch * Double.pi / 180
        let facing: Double = cos(yawRad)
        let showFront: Bool = facing >= 0
        let sideX: Double = TiltBody.sideSign * sin(yawRad) * Double(thickness)
        let sideY: Double = sin(pitchRad) * Double(thickness)
        let edgeOn: Double = 1 - abs(facing)
        ZStack {
            if shadow {
                floorShadow(yawRad: yawRad)
            }
            ZStack {
                // the card's thickness: copies of the edge colour stacked behind the face
                ForEach(0..<6, id: \.self) { k in
                    let f: Double = Double(6 - k) / 6
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(edge)
                        .brightness(-0.18 * f)
                        .offset(x: sideX * f, y: sideY * f)
                }
                face(showFront: showFront)
            }
            .frame(width: width, height: height)
            .rotation3DEffect(.degrees(pose.pitch), axis: (x: 1, y: 0, z: 0), perspective: 0.55)
            .rotation3DEffect(.degrees(pose.yaw), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
            // the thin edge you see when it is turned side-on
            RoundedRectangle(cornerRadius: thickness / 2)
                .fill(LinearGradient(colors: [edge, edge.opacity(0.7), edge],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: max(thickness, 2), height: height * CGFloat(cos(pitchRad)))
                .opacity(edgeOn > 0.93 ? 1 : 0)
        }
        .scaleEffect(pose.scale)
    }

    @ViewBuilder
    private func face(showFront: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        ZStack {
            if showFront {
                front().environment(\.tiltPose, pose)
            } else {
                back().scaleEffect(x: -1, y: 1)
            }
            TiltLight(pose: pose, holo: showFront ? holo : 0, glass: glass)
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay(shape.stroke(Color.white.opacity(glass ? 0.55 : 0.16), lineWidth: glass ? 1.4 : 0.8))
    }

    private func floorShadow(yawRad: Double) -> some View {
        let turned: Double = abs(sin(yawRad))
        let w: CGFloat = width * CGFloat(0.92 - 0.3 * turned)
        let shiftX: CGFloat = CGFloat(sin(yawRad) * 18)
        let shiftY: CGFloat = height / 2 + 34 + CGFloat(pose.pitch * 0.5)
        return ZStack {
            Ellipse()
                .fill(Color.black.opacity(0.55))
                .frame(width: w, height: 26)
                .blur(radius: 14)
            Ellipse()
                .fill(Color.black.opacity(0.5))
                .frame(width: w * 0.7, height: 10)
                .blur(radius: 5)
        }
        .offset(x: shiftX, y: shiftY)
    }
}

/// Light on the surface: a soft glare that slides with the angle, rainbow foil, and glossy plastic
private struct TiltLight: View {
    let pose: TiltPose
    let holo: Double
    let glass: Bool

    var body: some View {
        let turned: Double = pose.yaw - 180 * (pose.yaw / 180).rounded()
        let raw: Double = 0.5 - turned / 70 + pose.pitch / 90
        let u: CGFloat = CGFloat(min(max(raw, 0), 1))
        let v: CGFloat = CGFloat(min(max(0.5 + pose.pitch / 60, 0), 1))
        ZStack {
            // broad soft glare
            LinearGradient(stops: [
                Gradient.Stop(color: Color.white.opacity(0), location: max(0, u - 0.45)),
                Gradient.Stop(color: Color.white.opacity(glass ? 0.22 : 0.16), location: u),
                Gradient.Stop(color: Color.white.opacity(0), location: min(1, u + 0.45)),
            ], startPoint: UnitPoint(x: 0, y: 0.15), endPoint: UnitPoint(x: 1, y: 0.85))
            .blendMode(.plusLighter)

            // light from above: the top gets brighter as the card tips back
            LinearGradient(colors: [Color.white.opacity(max(0, -pose.pitch) / 220), Color.clear],
                           startPoint: .top, endPoint: .center)
                .blendMode(.plusLighter)

            if holo > 0 {
                TiltFoil(pose: pose, strength: holo, centre: UnitPoint(x: u, y: v))
            }
            if glass {
                TiltGloss(u: u)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Rainbow foil that shifts colour as the card moves
private struct TiltFoil: View {
    let pose: TiltPose
    let strength: Double
    let centre: UnitPoint

    var body: some View {
        let hue: Double = pose.yaw * 5 + pose.pitch * 4
        ZStack {
            AngularGradient(colors: [
                Color(hex: 0xff5e9c), Color(hex: 0xffd55e), Color(hex: 0x6dff9a),
                Color(hex: 0x5ec8ff), Color(hex: 0xa66bff), Color(hex: 0xff5e9c),
            ], center: centre)
            .hueRotation(.degrees(hue))
            .opacity(0.3 * strength)
            .blendMode(.colorDodge)
            // diagonal foil lines that sparkle in a band
            LinearGradient(stops: [
                Gradient.Stop(color: Color.clear, location: 0),
                Gradient.Stop(color: Color.white.opacity(0.22 * strength), location: 0.5),
                Gradient.Stop(color: Color.clear, location: 1),
            ], startPoint: UnitPoint(x: centre.x - 0.35, y: 0), endPoint: UnitPoint(x: centre.x + 0.35, y: 1))
            .mask(FoilLines())
            .blendMode(.plusLighter)
        }
    }
}

/// Fine diagonal lines used as a mask for the foil sparkle
private struct FoilLines: View {
    var body: some View {
        Canvas { ctx, size in
            let w: Double = Double(size.width)
            let h: Double = Double(size.height)
            var x: Double = -h
            var k = 0
            while x < w {
                var line = Path()
                line.move(to: CGPoint(x: x, y: h))
                line.addLine(to: CGPoint(x: x + h * 0.6, y: 0))
                ctx.stroke(line, with: .color(Color.white.opacity(0.4 + 0.6 * ripUnit(k, 501))), lineWidth: 1.2)
                x += 5 + 4 * ripUnit(k, 502)
                k += 1
            }
        }
    }
}

/// Sharp reflections on clear plastic
private struct TiltGloss: View {
    let u: CGFloat

    var body: some View {
        GeometryReader { geo in
            let w: CGFloat = geo.size.width
            let h: CGFloat = geo.size.height
            ZStack {
                Rectangle()
                    .fill(LinearGradient(colors: [Color.white.opacity(0), Color.white.opacity(0.32), Color.white.opacity(0)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: w * 0.16, height: h * 1.6)
                    .rotationEffect(.degrees(24))
                    .offset(x: (u - 0.5) * w * 2.2)
                Rectangle()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: w * 0.04, height: h * 1.6)
                    .rotationEffect(.degrees(24))
                    .offset(x: (u - 0.5) * w * 2.2 + w * 0.16)
            }
            .frame(width: w, height: h)
            .blendMode(.plusLighter)
        }
    }
}

// MARK: - Pack pulls as 3D objects

/// How much rainbow foil a card gets: more for valuable cards
func foilAmount(price: Double) -> Double {
    if price >= 50 { return 0.85 }
    if price >= 15 { return 0.6 }
    if price >= 4 { return 0.35 }
    return 0.12
}

/// A pack pull you can tilt and flip: a raw card, or a graded slab
struct PullTilt: View {
    let pull: PackPull
    var width: CGFloat = 260
    var interactive: Bool = true
    var idle: Bool = true
    var shadow: Bool = true
    var entrance: Date? = nil
    var demo: Bool = false

    var body: some View {
        if pull.grade == nil {
            TiltView(width: width, aspect: 63.0 / 88.0, thickness: max(2, width * 0.009),
                     corner: width * 0.045, edge: Color(hex: 0xdedbd2), holo: 0,
                     glass: false, interactive: interactive, idle: idle, shadow: shadow, entrance: entrance, demo: demo) {
                RemoteImage(urls: pull.largeImages)
                    .frame(width: width, height: width / (63.0 / 88.0))
                    .overlay(HoloOverlay(spec: HoloSpec(pull: pull)))
            } back: {
                CardBack()
                    .frame(width: width, height: width / (63.0 / 88.0))
            }
        } else {
            TiltView(width: width, aspect: SlabCase.aspect, thickness: width * 0.04,
                     corner: width * 0.045, edge: Color(hex: 0xaeb6bf), holo: 0,
                     glass: true, interactive: interactive, idle: idle, shadow: shadow, entrance: entrance, demo: demo) {
                SlabCase(pull: pull)
                    .frame(width: width, height: width / SlabCase.aspect)
            } back: {
                SlabCaseBack(pull: pull)
                    .frame(width: width, height: width / SlabCase.aspect)
            }
        }
    }
}

// MARK: - The slab case (front and back)

/// A made-up cert number that stays the same for each pull
func certNumber(for id: UUID) -> String {
    let hex = String(id.uuidString.replacingOccurrences(of: "-", with: "").prefix(10))
    let value: UInt64 = UInt64(hex, radix: 16) ?? 0
    return String(100_000_000 + value % 899_999_999)
}

/// What a slab's label shows, for a pack pull or a tycoon card
struct SlabFacts {
    let name: String
    let setLine: String
    let note: String
    let number: String
    let grade: Int
    let cert: String
    let small: [URL]
    let large: [URL]
    var holo: HoloSpec? = nil

    init(pull: PackPull) {
        name = pull.name
        setLine = "\(String(pull.year)) POKEMON \(pull.set.uppercased())"
        note = pull.tier
        number = pull.number
        grade = pull.grade ?? 0
        cert = certNumber(for: pull.id)
        small = pull.smallImages
        large = pull.largeImages
        holo = HoloSpec(pull: pull)
    }

    init(name: String, setLine: String, note: String, number: String, grade: Int, cert: String,
         small: [URL], large: [URL], holo: HoloSpec? = nil) {
        self.holo = holo
        self.name = name
        self.setLine = setLine
        self.note = note
        self.number = number
        self.grade = grade
        self.cert = cert
        self.small = small
        self.large = large
    }
}

/// A graded slab: clear plastic case, a grading label at the top, the card in a window
struct SlabCase: View {
    let facts: SlabFacts

    init(pull: PackPull) { facts = SlabFacts(pull: pull) }
    init(facts: SlabFacts) { self.facts = facts }

    static let aspect: CGFloat = 0.6

    var body: some View {
        GeometryReader { geo in
            let w: CGFloat = geo.size.width
            let h: CGFloat = geo.size.height
            ZStack(alignment: .top) {
                SlabShell(w: w, h: h)
                VStack(spacing: w * 0.035) {
                    SlabLabel(facts: facts, w: w)
                        .frame(height: h * 0.15)
                    SlabWindow(w: w) {
                        RemoteImage(urls: w < 160 ? facts.small : facts.large)
                            .aspectRatio(63.0 / 88.0, contentMode: .fit)
                            .overlay {
                                if let holo = facts.holo, w >= 160 { HoloOverlay(spec: holo) }
                            }
                    }
                }
                .padding(.horizontal, w * 0.06)
                .padding(.top, w * 0.06)
                .padding(.bottom, w * 0.07)
            }
        }
        .aspectRatio(SlabCase.aspect, contentMode: .fit)
    }
}

/// The back of the slab: the label's back with a code and cert number, and the card's back
struct SlabCaseBack: View {
    let pull: PackPull

    var body: some View {
        PlainSlabBack(cert: certNumber(for: pull.id))
    }
}

/// A slab's back for any cert number
struct PlainSlabBack: View {
    let cert: String

    var body: some View {
        GeometryReader { geo in
            let w: CGFloat = geo.size.width
            let h: CGFloat = geo.size.height
            ZStack(alignment: .top) {
                SlabShell(w: w, h: h)
                VStack(spacing: w * 0.035) {
                    SlabLabelBack(cert: cert, w: w)
                        .frame(height: h * 0.15)
                    SlabWindow(w: w) { CardBack() }
                }
                .padding(.horizontal, w * 0.06)
                .padding(.top, w * 0.06)
                .padding(.bottom, w * 0.07)
            }
        }
        .aspectRatio(SlabCase.aspect, contentMode: .fit)
    }
}

/// The clear plastic case
struct SlabShell: View {
    let w: CGFloat
    let h: CGFloat

    var body: some View {
        let outer = RoundedRectangle(cornerRadius: w * 0.045, style: .continuous)
        ZStack {
            outer.fill(LinearGradient(colors: [
                Color(hex: 0xe6eaee), Color(hex: 0xaab2bb), Color(hex: 0xd5dbe1), Color(hex: 0x8e979f),
            ], startPoint: .topLeading, endPoint: .bottomTrailing))
            // the raised rim, a little darker inside
            RoundedRectangle(cornerRadius: w * 0.03, style: .continuous)
                .stroke(Color.white.opacity(0.55), lineWidth: max(1, w * 0.006))
                .padding(w * 0.022)
            RoundedRectangle(cornerRadius: w * 0.03, style: .continuous)
                .stroke(Color.black.opacity(0.18), lineWidth: max(1, w * 0.01))
                .padding(w * 0.03)
            // a groove between the label and the card window
            Rectangle()
                .fill(Color.black.opacity(0.12))
                .frame(height: max(1, w * 0.008))
                .padding(.horizontal, w * 0.05)
                .offset(y: -h / 2 + w * 0.06 + h * 0.15 + w * 0.017)
            outer.stroke(Color.white.opacity(0.7), lineWidth: max(1, w * 0.008))
        }
    }
}

/// The dark recess the card sits in
struct SlabWindow<Content: View>: View {
    let w: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: w * 0.025, style: .continuous)
                .fill(Color(hex: 0x16181b))
            content()
                .padding(w * 0.035)
            RoundedRectangle(cornerRadius: w * 0.025, style: .continuous)
                .stroke(LinearGradient(colors: [Color.black.opacity(0.6), Color.white.opacity(0.35)],
                                       startPoint: .top, endPoint: .bottom), lineWidth: max(1, w * 0.008))
        }
    }
}

/// The grading label: white with a red frame, details on the left, the grade on the right
struct SlabLabel: View {
    let facts: SlabFacts
    let w: CGFloat

    private var setLine: String { facts.setLine }

    var body: some View {
        let red = Color(hex: 0xd3202a)
        ZStack {
            RoundedRectangle(cornerRadius: w * 0.012).fill(Color.white)
            RoundedRectangle(cornerRadius: w * 0.012).stroke(red, lineWidth: max(1, w * 0.016))
            if w >= 150 {
                HStack(alignment: .top, spacing: w * 0.02) {
                    VStack(alignment: .leading, spacing: w * 0.004) {
                        Text(setLine)
                        Text(facts.name.uppercased()).fontWeight(.bold)
                        Text(facts.note.uppercased())
                        Spacer(minLength: 0)
                        SlabBarcode(seed: facts.cert, w: w)
                            .frame(width: w * 0.36, height: w * 0.035)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: w * 0.004) {
                        Text(facts.number.isEmpty ? " " : "#\(facts.number)")
                        Text(facts.grade > 0 ? gradeName(facts.grade) : "GRADING")
                        Text(facts.grade > 0 ? "\(facts.grade)" : "?")
                            .font(.system(size: w * 0.075, weight: .heavy))
                        Text(facts.cert)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                }
                .font(.system(size: w * 0.036, weight: .medium))
                .foregroundColor(Color(hex: 0x141414))
                .padding(.horizontal, w * 0.035)
                .padding(.vertical, w * 0.022)
                SlabMark(w: w)
                    .offset(x: w * 0.06, y: w * 0.06)
            } else {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Capsule().fill(Color.black.opacity(0.7)).frame(width: w * 0.42, height: max(1.5, w * 0.03))
                        Capsule().fill(Color.black.opacity(0.4)).frame(width: w * 0.3, height: max(1.5, w * 0.03))
                    }
                    Spacer()
                    Text(facts.grade > 0 ? "\(facts.grade)" : "?")
                        .font(.system(size: w * 0.09, weight: .heavy))
                        .foregroundColor(Color.black)
                }
                .padding(.horizontal, w * 0.04)
            }
        }
    }
}

/// Our own small emblem on the label (not a real grading company's logo)
private struct SlabMark: View {
    let w: CGFloat

    var body: some View {
        HStack(spacing: w * 0.008) {
            Spark().fill(Color(hex: 0xd3202a)).frame(width: w * 0.034, height: w * 0.034)
            Text("SR").font(.system(size: w * 0.03, weight: .heavy)).foregroundColor(Color(hex: 0x1d3f9a))
        }
    }
}

/// The back of the label: our wordmark, a barcode, a square code and the cert number
struct SlabLabelBack: View {
    let cert: String
    let w: CGFloat

    var body: some View {
        let red = Color(hex: 0xd3202a)
        ZStack {
            RoundedRectangle(cornerRadius: w * 0.012).fill(Color.white)
            RoundedRectangle(cornerRadius: w * 0.012).stroke(red, lineWidth: max(1, w * 0.016))
            HStack(spacing: w * 0.03) {
                VStack(alignment: .leading, spacing: w * 0.01) {
                    HStack(spacing: w * 0.012) {
                        Spark().fill(red).frame(width: w * 0.05, height: w * 0.05)
                        Text("SLAB ROLLER").font(.system(size: w * 0.05, weight: .heavy))
                            .foregroundColor(Color(hex: 0x1d3f9a))
                    }
                    SlabBarcode(seed: cert, w: w)
                        .frame(height: w * 0.05)
                    Text(cert).font(.system(size: w * 0.032, weight: .medium)).foregroundColor(Color.black)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                Spacer(minLength: 0)
                SlabCode(seed: cert)
                    .frame(width: w * 0.16, height: w * 0.16)
            }
            .padding(.horizontal, w * 0.04)
        }
    }
}

/// Barcode stripes made from the cert number
struct SlabBarcode: View {
    let seed: String
    let w: CGFloat

    var body: some View {
        Canvas { ctx, size in
            let base: Int = Int(seed.suffix(6)) ?? 7
            var x: Double = 0
            var k = 0
            while x < Double(size.width) {
                let bar: Double = 0.7 + 2.2 * ripUnit(base + k, 601)
                ctx.fill(Path(CGRect(x: x, y: 0, width: bar, height: Double(size.height))), with: .color(Color.black))
                x += bar + 0.8 + 1.8 * ripUnit(base + k, 602)
                k += 1
            }
        }
    }
}

/// A square dot code (like a QR code) made from the cert number
struct SlabCode: View {
    let seed: String

    var body: some View {
        Canvas { ctx, size in
            let cells = 15
            let cell: Double = Double(size.width) / Double(cells)
            let base: Int = Int(seed.suffix(6)) ?? 3
            for r in 0..<cells {
                for c in 0..<cells {
                    let corner: Bool = (r < 4 && c < 4) || (r < 4 && c > cells - 5) || (r > cells - 5 && c < 4)
                    var on: Bool = ripUnit(base + r * cells + c, 603) > 0.52
                    if corner {
                        let rr: Int = r < 4 ? r : r - (cells - 4)
                        let cc: Int = c < 4 ? c : c - (cells - 4)
                        on = rr == 0 || rr == 3 || cc == 0 || cc == 3 || (rr == 1 || rr == 2) && (cc == 1 || cc == 2)
                    }
                    if on {
                        ctx.fill(Path(CGRect(x: Double(c) * cell, y: Double(r) * cell, width: cell, height: cell)),
                                 with: .color(Color.black))
                    }
                }
            }
        }
    }
}

// MARK: - Screen that shows one pull, like holding it in your hand

/// The background of the viewing screen: a soft spotlight over a dark floor
struct ViewerBackdrop: View {
    var tint: Color = Color.white

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x2a2d32), Color(hex: 0x1a1c1f), Color(hex: 0x0d0e10)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [tint.opacity(0.16), Color.clear], center: UnitPoint(x: 0.5, y: 0.3),
                           startRadius: 0, endRadius: 420)
            // the floor: a slightly lighter band where the card's shadow falls
            LinearGradient(stops: [
                Gradient.Stop(color: Color.clear, location: 0.5),
                Gradient.Stop(color: Color.white.opacity(0.045), location: 0.62),
                Gradient.Stop(color: Color.clear, location: 0.8),
            ], startPoint: .top, endPoint: .bottom)
            FXBokeh(color: Color(hex: 0xcfd8e6), count: 26, seed: 300, strength: 0.35)
        }
        .ignoresSafeArea()
    }
}

/// The green-and-dark split button: Sell on the left (slanted edge), Keep on the right
struct SplitActionBar: View {
    let sold: Bool
    let sellTitle: String
    var keepTitle: String = "Keep"
    let onSell: () -> Void
    let onKeep: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onSell) {
                Label(sold ? "Sold" : sellTitle, systemImage: sold ? "checkmark" : "banknote")
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(SlantEdge().fill(Color(hex: 0x17804a)))
            }
            .disabled(sold)
            Button(action: onKeep) {
                Text(sold ? "Done" : keepTitle)
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 54)
            }
        }
        .foregroundColor(Color.white)
        .background(Color(hex: 0x15171a))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.1), lineWidth: 1))
    }
}

private struct SlantEdge: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - 16, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// Full-screen view of one pack pull: hold it, tilt it, flip it, sell it
struct PullViewer: View {
    let pull: PackPull
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var sold = false
    @State private var opened = Date()
    @State private var showFacts = false
    @State private var showAR = UserDefaults.standard.bool(forKey: "autoAR")

    private var cardWidth: CGFloat { min(UIScreen.main.bounds.width * 0.56, 260) }
    private var title: String {
        pull.name + (pull.grade.map { " · \(gradeWord($0)) \($0)" } ?? "")
    }

    var body: some View {
        ZStack {
            ViewerBackdrop()
            VStack(spacing: 0) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(Color.white)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Color.white.opacity(0.08)))
                    }
                    .accessibilityLabel("Back")
                    Spacer()
                    HStack(spacing: 8) {
                        Button { showFacts = true } label: {
                            Image(systemName: "info")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(Color.white)
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(Color.white.opacity(0.08)))
                        }
                        .accessibilityLabel("Fun facts")
                        Button { showAR = true } label: {
                            Image(systemName: "arkit")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(Color.white)
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(Color.white.opacity(0.08)))
                        }
                        .accessibilityLabel("See it on your table")
                        ShareCardButton(info: ShareInfo(name: pull.name,
                                                        setLine: "\(String(pull.year)) \(pull.set)",
                                                        price: pull.price, grade: pull.grade, images: pull.largeImages))
                        if !sold, store.pulls.contains(where: { $0.id == pull.id }) {
                            GiftButton(item: TradeItem(pull: pull), onSent: { dismiss() })
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                Spacer(minLength: 8)
                PullTilt(pull: pull, width: cardWidth, entrance: opened,
                         demo: UserDefaults.standard.integer(forKey: "autoTilt") > 0)
                Spacer(minLength: 30)
                Text(money(pull.price))
                    .font(.system(size: 38, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(Color.white)
                Text(title)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(Color.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.top, 2)
                Text("\(String(pull.year)) \(pull.set)\(pull.number.isEmpty ? "" : " #" + pull.number) · from \(pull.tier)")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.soft)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
                    .padding(.horizontal, 24)
                PriceChart(productID: PriceHistory.productID(from: pull.cardID))
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                Spacer(minLength: 10)
                SplitActionBar(sold: sold, sellTitle: "Sell \(money(store.sellValue(pull)))",
                               onSell: { sellNow() }, onKeep: { dismiss() })
                    .padding(.horizontal, 16)
                Text("Drag to tilt · swipe across or double-tap to flip")
                    .font(.system(size: 12))
                    .foregroundColor(Color.white.opacity(0.4))
                    .padding(.top, 10)
                    .padding(.bottom, 8)
            }
        }
        .fullScreenCover(isPresented: $showAR) {
            ARSlabView(name: pull.name, setLine: "\(String(pull.year)) \(pull.set)", price: pull.price,
                       grade: pull.grade, images: pull.largeImages)
        }
        .sheet(isPresented: $showFacts) {
            CardFactsView(cardID: pull.cardID, name: pull.name + (pull.grade.map { " · \(gradeWord($0)) \($0)" } ?? ""),
                          set: pull.set, year: pull.year, price: pull.price, images: pull.largeImages)
        }
        .onAppear { autoFactsIfAsked() }
    }

    private func autoFactsIfAsked() {
        guard UserDefaults.standard.bool(forKey: "autoFacts") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { showFacts = true }
    }

    private func sellNow() {
        SFX.play(.coin)
        guard !sold else { return }
        store.sell(pull)
        sold = true
        Haptics.notify(.success)
    }
}
