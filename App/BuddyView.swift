import NovaKit
import SwiftUI

/// Nova's lil robot. He sits on the edge of the notch with his legs dangling, wearing
/// headphones and bobbing to a beat. Call him and he pulls the headphones down around his
/// neck and hops up to listen; his eyes and antenna lamp turn amber while the mic is open.
/// While he answers he strolls along a walkway under the notch, arms crossed, pointing at
/// the important words; when a job is done he gives you a thumbs up.
/// Poses live in NovaKit (`BuddyPose`); this view only springs between them.
/// See DESIGN.md → Components → The robot.
struct BuddyView: View {
    let state: FaceState
    let micLevel: Double?
    /// The reply on screen, so he can point at its important bits while talking.
    var reply: String? = nil
    /// The pill's width and his shoulder's; while talking he walks the whole width.
    var pillWidth: CGFloat = 0
    var shoulder: CGFloat = 0
    /// Whether the pill is open below the notch, so there's a walkway to walk on.
    var canWalk = false
    /// A slow job: he works on his laptop instead of just wobbling.
    var working = false
    /// You're playing a game or watching a movie: while idle he's on his sofa doing the same on a little TV.
    var leisure: Leisure? = nil
    /// Idle and quiet for a minute (HUDModel.calm): only breath and blinks, no groove.
    var calm = false
    /// Called with how many of the reply's important bits he has pointed at so far.
    var onPoint: (Int) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Whole-body motion
    @State private var hop: CGFloat = 0
    @State private var squash: CGFloat = 1
    @State private var tilt: Double = 0
    @State private var legSwing: Double = 0
    @State private var lean: Double = 0
    /// Antenna follow-through: it lags the head and boings after a landing.
    @State private var antennaSway: Double = 0
    /// Where he's walked to along the walkway (0 = his seat).
    /// Where he is, or where his current walk ends. While a walk is on, his real position comes
    /// from `walkPosition(at:)`, on the same clock as his legs, so they can never disagree.
    @State private var walkX: CGFloat = 0
    @State private var walkFrom: CGFloat = 0
    @State private var walkBegan: Date?
    @State private var walkLength = 0.0
    /// Walk cycle: when the current walk started, its cadence (cycles/s) and stride.
    @State private var gaitStart: Date?
    @State private var cadence = 1.0
    @State private var stride = 1.0
    // Arms: degrees from hanging straight down (positive swings the hand left).
    @State private var armL = Self.armRest
    @State private var armR = -Self.armRestR
    @State private var armsSwing = false
    @State private var thumbsUp = false
    /// A longer job: a little laptop held in front of him, typed on (0…1 tap).
    @State private var laptopOut = false
    @State private var typeTap: CGFloat = 0
    /// Panic at the laptop: a fast, tiny tremble, eyes darting, the antenna wiggling, and an
    /// "on it, on it!" puff beside his head. Separate offsets, so walking never cancels them.
    @State private var tremble: CGFloat = 0
    @State private var dart: CGFloat = 0
    @State private var panicAntenna: Double = 0
    @State private var puff = "on it"
    @State private var puffShown = false
    /// His game corner is out: TV, sofa and a controller in his hands; lifted onto the seat.
    @State private var couch = false
    /// A popped kernel in his hand, on its way from the bucket to his mouth.
    @State private var kernel = false
    /// Which corner is out: the game one (TV, controller) or the movie one (TV with depth, popcorn).
    @State private var showing: Leisure = .gaming
    @State private var couchLift: CGFloat = 0
    /// The thumbs up steps toward you: he grows from his head down, over the desktop.
    @State private var pop: CGFloat = 1
    /// Turned side-on: -1 faces left, 1 faces right, 0 faces you. Parts slide by their depth.
    @State private var yaw: Double = 0
    /// How far below his seat he stands (down on the walkway while talking).
    @State private var floor: CGFloat = 0
    // Head motion
    @State private var vibeTilt: Double = 0
    @State private var headDip: CGFloat = 0
    @State private var glance: CGFloat = 0
    @State private var blinking = false
    @State private var successArcs = true
    /// The state his eyes are drawn for. It changes while they're shut, so shapes never jump.
    @State private var eyeState: FaceState = .idle
    /// A slow breath, 0…1, in every state: his head rises a touch and his chest fills.
    @State private var breath: CGFloat = 0
    /// Which way he last walked; a turn gets a blink, as people do.
    @State private var heading = 0.0
    // Headphones: 0 = on his head, 1 = resting around his neck; `phonesLift` is the little
    // lift off his head (or neck) as he grabs them.
    @State private var phonesNeck: CGFloat = 0
    @State private var phonesLift: CGFloat = 0
    @State private var phonesOnNeck = false
    // A music note floating off the headphones
    @State private var notePhase: CGFloat = 0
    @State private var noteVisible = false
    /// The state he was last in, so waking up from sleep can be its own entrance.
    @State private var lastState: FaceState = .idle

    static let headSize = CGSize(width: 20, height: 15)
    /// How far the cups slide down to sit around his neck, just under his head.
    private static let neckDrop: CGFloat = 7
    private static let spring = Animation.spring(response: BuddyPose.springResponse, dampingFraction: BuddyPose.springDamping)
    private static let armRest = 10.0
    /// The right arm hangs a little closer: left and right never mirror.
    private static let armRestR = 7.0
    /// Crossed over his chest: each hand reaches the other side.
    private static let armCrossed = 70.0
    /// Hands in, down to the laptop's keys.
    private static let armHold = 22.0
    /// Side-on, the near arm holds the laptop out in front.
    private static let armCarry = 80.0

    private var pose: BuddyPose { .for(state) }
    /// The thumbs up grows up into the band, off the reply, only when he's beside the notch;
    /// under it (the camera cutout would hide his head) or on his seat, it grows down into the pill.
    private func popsUp(at position: CGFloat) -> Bool {
        guard floor > 0 else { return false }
        let x = pillWidth - shoulder / 2 + position // his centre, from the pill's left edge
        let reach: CGFloat = 18 // half his width at full pop
        return x + reach < shoulder || x - reach > pillWidth - shoulder
    }
    /// Amber means the mic is open (DESIGN.md). Only his eyes and antenna lamp use it.
    private var signal: Color { state.usesAccent ? Theme.amber : Theme.onHud }
    private var bob: CGFloat {
        guard pose.loop == .followMic, !reduceMotion else { return 0 }
        return CGFloat(BuddyPose.bob(forLevel: micLevel ?? 0))
    }
    private var antennaDroop: Double {
        switch state {
        case .failure: 40
        case .muted: 25
        default: 0
        }
    }

    var body: some View {
        // The walk cycle is sampled every frame while he walks, so it can stop cleanly anywhere.
        TimelineView(.animation(paused: gaitStart == nil)) { context in
            figure(gaitStart.map { Gait.at(phase: context.date.timeIntervalSince($0) * cadence, stride: stride) } ?? .rest,
                   x: walkPosition(at: context.date))
        }
        .background(alignment: .bottom) { gameCorner }
        .task(id: "\(state)-\(working)-\(String(describing: state == .idle ? leisure : nil))-\(state == .idle && calm)") { await animate() }
        .task(id: state) { await idleLife() }
        .task(id: working && state == .thinking) { await panic() }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { breath = 1 }
        }
        .accessibilityElement()
        .accessibilityLabel("Nova")
        .accessibilityValue(String(describing: state))
    }

    // MARK: - Parts

    private func figure(_ gait: Gait, x: CGFloat) -> some View {
        VStack(spacing: -1) {
            headGroup
            torso(gait)
        }
        .overlay(alignment: .bottom) { legs(gait.leg).offset(y: 5) }
        .rotationEffect(.degrees(lean + gait.roll), anchor: .bottom)
        .scaleEffect(x: 2 - squash, y: squash, anchor: .bottom)
        .scaleEffect(pop, anchor: popsUp(at: x) ? .bottom : .top)
        .offset(x: x + tremble, y: floor - (hop + bob + couchLift) + gait.dip)
        .animation(Self.spring, value: bob)
        .opacity(pose.opacity)
    }

    private var headGroup: some View {
        VStack(spacing: -1) {
            antenna
            head
        }
        .overlay(alignment: .bottom) { headphones }
        .overlay(alignment: .bottomLeading) { musicNote }
        .overlay { puffText }
        .overlay(alignment: .trailing) { zzz }
        .offset(y: headDip - 0.7 * breath)
        .rotationEffect(.degrees(tilt + vibeTilt), anchor: .bottom)
    }

    private var antenna: some View {
        VStack(spacing: -1) {
            Circle()
                .fill(signal)
                .frame(width: 3.5, height: 3.5)
                .animation(nil, value: state) // color switches, never fades
            Rectangle()
                .fill(Theme.onHudMuted)
                .frame(width: 1.5, height: 3)
        }
        .rotationEffect(.degrees(antennaSway + panicAntenna), anchor: .bottom)
        .rotationEffect(.degrees(antennaDroop), anchor: .bottom)
        .animation(.spring(response: 0.6, dampingFraction: 0.5), value: antennaDroop)
    }

    private var head: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Theme.onHud)
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.hud, lineWidth: 0.7)) // keeps the head apart from his torso when they overlap
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Theme.hud)
                .frame(width: 15 - 2 * abs(yaw), height: 8)
                .offset(x: 2 * yaw)
            HStack(spacing: 5 - 2 * abs(yaw)) {
                RobotEye(shape: leftShape, state: eyeState, size: pose.eyeSize, color: signal)
                RobotEye(shape: rightShape, state: eyeState, size: pose.eyeSize, color: signal)
            }
            .scaleEffect(x: 1, y: blinking ? 0.2 : 1)
            .offset(x: glance + pose.gaze + 3 * yaw + dart)
        }
        .frame(width: Self.headSize.width, height: Self.headSize.height)
    }

    /// Torso with an arm at each shoulder, drawn in front so crossed arms show.
    /// Brisk walking swings each arm against the opposite leg.
    private func torso(_ gait: Gait) -> some View {
        let swing = armsSwing ? gait.leg * 0.8 : 0
        return RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(Theme.onHud)
            .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Theme.hud, lineWidth: 0.5))
            .frame(width: 12, height: 6)
            .scaleEffect(y: 1 + 0.08 * breath, anchor: .bottom)
            .overlay(alignment: .top) {
                ZStack(alignment: .top) {
                    sideLaptop
                    // Typing: the hands tap opposite each other. Side-on, the shoulders come
                    // together and the far arm goes behind him.
                    arm(armL - swing + Double(typeTap) * 6, kernel: kernel)
                        .offset(x: -5 * (1 - abs(yaw)) + 2 * min(0, yaw))
                        .opacity((1 - max(0, yaw)) * (couch && showing == .gaming ? 0 : 1))
                    arm(armR + swing + Double(typeTap) * 6, thumb: thumbsUp)
                        .offset(x: 5 * (1 - abs(yaw)) + 2 * max(0, yaw))
                        .opacity((1 - max(0, -yaw)) * (couch && showing == .gaming ? 0 : 1))
                    laptop
                    controller
                    popcorn.offset(x: -3.5, y: -0.5)
                        .scaleEffect(couch && showing == .watching ? 1 : 0.5, anchor: .bottom)
                        .opacity(couch && showing == .watching ? 1 : 0)
                }
            }
    }

    /// A 2×7 capsule hinged at the shoulder; with `thumb`, a fist and a thumb at the hand.
    /// Cream like his body so it reads on black; a hairline of Hud keeps it apart from his torso.
    private func arm(_ angle: Double, thumb: Bool = false, kernel: Bool = false) -> some View {
        Capsule()
            .fill(Theme.onHud)
            .overlay(Capsule().strokeBorder(Theme.hud, lineWidth: 0.5))
            .frame(width: 2, height: 7)
            .overlay(alignment: .bottom) {
                if kernel {
                    Circle().fill(Theme.onHud).overlay(Circle().strokeBorder(Theme.hud, lineWidth: 0.4))
                        .frame(width: 3, height: 3).offset(y: 1.5)
                }
                if thumb {
                    // Success green (the same as the ✓ chips) and big enough to read at a glance.
                    ZStack(alignment: .bottom) {
                        Circle().frame(width: 5, height: 5)
                        Capsule().frame(width: 2.2, height: 4.5).offset(y: 3.6) // past the fist: up, once the arm is raised
                            .rotationEffect(.degrees(-30), anchor: UnitPoint(x: 0.5, y: 0.44)) // turned about the fist so it points straight up with the arm at -150°
                    }
                    .foregroundStyle(Theme.success)
                    .offset(y: 2)
                }
            }
            .rotationEffect(.degrees(angle), anchor: .top)
    }

    /// Seen from behind the lid: dark with a cream rim and a cream dot (like his gamepad), so it
    /// stands out on his cream body; the base's edge under it.
    private var laptop: some View {
        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 1.8, style: .continuous)
                .fill(Theme.hud)
                .overlay(RoundedRectangle(cornerRadius: 1.8, style: .continuous).strokeBorder(Theme.onHud, lineWidth: 1))
                .frame(width: 15, height: 9)
                .overlay { Circle().fill(Theme.onHud).frame(width: 2.2, height: 2.2) }
            Capsule().fill(Theme.onHud).frame(width: 18, height: 1.8)
        }
        .scaleEffect(laptopOut ? 1 : 0.7, anchor: .bottom)
        .opacity(laptopOut ? 1 - abs(yaw) : 0)
        .offset(y: laptopOut ? 3 : 6)
    }

    /// A little gamepad held in both hands: dark with a cream rim, so it stands out on his cream
    /// body and on the black band; a cream d-pad and two buttons. A bit bigger than his hands.
    private var controller: some View {
        let pad = ZStack {
            Capsule().frame(width: 12, height: 4.4)
            HStack(spacing: 3.4) { Circle().frame(width: 5, height: 5); Circle().frame(width: 5, height: 5) }
                .offset(y: 1.2)
        }
        return ZStack {
            pad.foregroundStyle(Theme.onHud).scaleEffect(1.18) // the rim
            pad.foregroundStyle(Theme.hud)
            HStack(spacing: 4.6) {
                ZStack { Rectangle().frame(width: 2.6, height: 0.8); Rectangle().frame(width: 0.8, height: 2.6) }
                HStack(spacing: 0.8) { Circle().frame(width: 1.2, height: 1.2); Circle().frame(width: 1.2, height: 1.2) }
            }
            .foregroundStyle(Theme.onHud)
        }
        .rotationEffect(.degrees(-lean)) // level in his hands however far back he lies
        .offset(y: 5 - 0.5 * typeTap)
        .scaleEffect(couch && showing == .gaming ? 1 : 0.5)
        .opacity(couch && showing == .gaming ? 1 : 0)
    }

    /// His corner beside the notch: a TV on a stand to his left, the sofa under him (and, for a
    /// movie, a bucket of popcorn on the seat). On-hud muted so he reads in front of it; it grows
    /// up from the band's edge.
    private var gameCorner: some View {
        ZStack(alignment: .bottom) {
            tvSet.offset(x: -28)
            sofa.offset(x: 4)
        }
        .frame(width: 84, height: 30, alignment: .bottom)
        .scaleEffect(couch ? 1 : 0.6, anchor: .bottom)
        .opacity(couch ? 1 : 0)
    }

    /// His TV (the game or the film), seen a little from the side, so it has depth: the screen is a trapezoid (its far edge
    /// is shorter), the cabinet's side shows darker on the left, on a neck and a base seen from above.
    /// The film on it is clipped to the screen; the timeline sleeps when the corner is away.
    private var tvSet: some View {
        ZStack(alignment: .topLeading) {
            TVSide().fill(Theme.onHudMuted)
            TVFace().fill(Theme.hud)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !couch)) { context in
                if showing == .gaming {
                    TVGame(time: context.date.timeIntervalSinceReferenceDate).frame(width: 17, height: 14).offset(x: 4, y: 0.5)
                } else {
                    TVMovie(time: context.date.timeIntervalSinceReferenceDate)
                }
            }
            .clipShape(TVFace())
            TVFace().stroke(Theme.onHud, lineWidth: 1.1)
            Rectangle().fill(Theme.onHudMuted).frame(width: 3, height: 2.4).offset(x: 11, y: 14)
            Ellipse().fill(Theme.onHudMuted).frame(width: 13, height: 2.8).offset(x: 6, y: 15.7)
        }
        .frame(width: 25, height: 18.5, alignment: .topLeading)
    }

    /// A bucket of popcorn on the seat: a cream tub with dark stripes (no red: the palette is
    /// cream, black, amber and green) and popped corn heaped on top.
    private var popcorn: some View {
        ZStack(alignment: .bottom) {
            ZStack {
                ForEach(Array([(-2.3, 0.0, 3.2), (0.4, -1.2, 3.4), (2.6, 0.2, 3.0), (-0.4, 0.6, 3.0)].enumerated()), id: \.offset) { _, c in
                    Circle().fill(Theme.onHud).overlay(Circle().strokeBorder(Theme.hud, lineWidth: 0.4))
                        .frame(width: c.2, height: c.2).offset(x: c.0, y: c.1)
                }
            }
            .offset(y: -5.2)
            BucketShape().fill(Theme.onHud)
                .overlay(HStack(spacing: 1.1) { ForEach(0..<3, id: \.self) { _ in Rectangle().fill(Theme.hud).frame(width: 0.9) } }
                    .clipShape(BucketShape()))
                .frame(width: 8, height: 5.5)
        }
        .frame(width: 8, height: 10, alignment: .bottom)
    }

    private var sofa: some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 2, style: .continuous).frame(width: 34, height: 5) // seat
            RoundedRectangle(cornerRadius: 2, style: .continuous).frame(width: 5, height: 8) // arm at his feet
            RoundedRectangle(cornerRadius: 2.5, style: .continuous).frame(width: 6, height: 12).offset(x: 28) // arm he leans on
        }
        .foregroundStyle(Theme.onHudMuted)
        .frame(width: 34, height: 12, alignment: .bottomLeading)
    }

    /// Side-on: the base resting on his hand, the lid open at the far end, facing him.
    private var sideLaptop: some View {
        let dir = yaw < 0 ? -1.0 : 1.0
        // Three-quarter view, chunky enough to read as a laptop (thin lines read as dashes):
        // a base on his hand and the lid open at the far end, its back to us with the dot on it.
        // Held out past his outline; the hand is under its near half.
        return ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 1.2, style: .continuous).fill(Theme.onHud)
                .overlay(RoundedRectangle(cornerRadius: 1.2, style: .continuous).strokeBorder(Theme.hud, lineWidth: 0.5))
                .frame(width: 13, height: 3)
                .offset(x: dir * 10, y: 1.8)
            RoundedRectangle(cornerRadius: 1.2, style: .continuous).fill(Theme.hud)
                .overlay(RoundedRectangle(cornerRadius: 1.2, style: .continuous).strokeBorder(Theme.onHud, lineWidth: 0.8))
                .overlay { Circle().fill(Theme.onHud).frame(width: 1.5, height: 1.5) }
                .frame(width: 5.5, height: 9)
                .rotationEffect(.degrees(dir * 14), anchor: .bottom)
                .offset(x: dir * 14.5, y: -6.6)
        }
        .opacity(laptopOut ? abs(yaw) : 0)
    }

    private func legs(_ walking: Double) -> some View {
        HStack(spacing: 5 - 3 * abs(yaw)) {
            leg.rotationEffect(.degrees(legSwing + walking), anchor: .top)
            leg.rotationEffect(.degrees(-legSwing - walking), anchor: .top)
        }
    }

    private var leg: some View {
        Capsule().fill(Theme.onHud)
            .overlay(Capsule().strokeBorder(Theme.hud, lineWidth: 0.4)) // so they read over a light wallpaper
            .frame(width: 2.5, height: 5)
    }

    /// Band over the head and a cup on each side. Sliding down to his neck, the band squeezes
    /// and slips out of sight behind his head, and the cups come together and splay out at his collar.
    private var headphones: some View {
        let p = phonesNeck
        return ZStack(alignment: .top) {
            HeadphoneBand()
                .stroke(Theme.onHudMuted, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                .frame(width: Self.headSize.width + 4, height: 7)
                .scaleEffect(x: 1 - 0.3 * p, y: 1 - 0.6 * p, anchor: .bottom)
                .offset(y: -3)
                .opacity(Double(max(0, 1 - 1.5 * p)))
            HStack(spacing: Self.headSize.width - 2 - 6 * p - 22 * abs(yaw)) { // side-on the two cups merge into one
                cup.rotationEffect(.degrees(Double(22 * p)), anchor: .top)
                cup.rotationEffect(.degrees(Double(-22 * p)), anchor: .top)
            }
            .offset(x: -6 * yaw) // side-on that one sits at the back of his head, off the visor
            .offset(y: 4)
        }
        .frame(width: Self.headSize.width + 8, height: Self.headSize.height, alignment: .top)
        .offset(y: Self.neckDrop * p + phonesLift)
    }

    private var cup: some View {
        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
            .fill(Theme.onHudMuted)
            .frame(width: 4, height: 8)
    }

    /// "on it" / "on it!" beside his head, on the side he's walking away from (above him would be
    /// the camera cutout). Cream, small, never amber (amber is the open mic). Opacity only.
    private var puffText: some View {
        Text(puff)
            .font(Recursive.font(size: 9, weight: 700, casual: 1, mono: 0))
            .foregroundStyle(Theme.onHudMuted)
            .fixedSize()
            .offset(x: (yaw < 0 ? 1 : -1) * 26, y: -1)
            .opacity(puffShown ? 1 : 0)
            .allowsHitTesting(false)
    }

    /// Asleep (muted): three little z's drift off beside his head, one after another. Reduce Motion: they hold still.
    private var zzz: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: state != .muted || reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ZStack(alignment: .bottomLeading) {
                ForEach(0..<3, id: \.self) { k in
                    let c = reduceMotion ? 0.5 : (t / 1.8 + Double(k) / 3).truncatingRemainder(dividingBy: 1)
                    Text("z")
                        .font(Recursive.font(size: 4 + 1.5 * CGFloat(k), weight: 700, casual: 1, mono: 0))
                        .foregroundStyle(Theme.onHudMuted)
                        // Sideways, away from the notch: above him is the screen's edge, so they never rise far.
                        .offset(x: 4 * CGFloat(k) + 4 * c, y: -2 * CGFloat(k) - 3 * c)
                        .opacity(sin(.pi * c))
                }
            }
            .fixedSize()
        }
        .offset(x: 14, y: 0)
        .opacity(state == .muted ? 1 : 0)
        .allowsHitTesting(false)
    }

    private var musicNote: some View {
        MusicNote()
            .fill(Theme.onHudMuted)
            .frame(width: 4, height: 6)
            .offset(x: -6 - 8 * notePhase, y: -6 - 5 * notePhase)
            .opacity(noteVisible ? Double(1 - notePhase) : 0)
    }

    private var leftShape: EyeShape { Self.eyes(eyeState, arcs: successArcs).left }
    private var rightShape: EyeShape { Self.eyes(eyeState, arcs: successArcs).right }

    private static func eyes(_ state: FaceState, arcs: Bool) -> (left: EyeShape, right: EyeShape) {
        if state == .success, !arcs { return (.dot, .dot) }
        return state.eyes == .wink ? (.dot, .dash) : (state.eyes, state.eyes)
    }

    // MARK: - Motion

    @MainActor
    private func animate() async {
        let pose = self.pose
        let entrance = BuddyPose.arrival(from: lastState, to: state)
        // Calming down mid-groove eases him to rest instead of snapping.
        let calming = calm && state == .idle && lastState == .idle && !reduceMotion
        lastState = state
        var snap = Transaction()
        snap.disablesAnimations = true
        let wasOnCouch = couch
        freezeWalk() // a walk the old state left in flight stops where he is; the next one starts from there
        // Snap out of the previous state's loop so nothing leaks into this one.
        withTransaction(calming ? Transaction(animation: .easeInOut(duration: 0.6)) : snap) {
            hop = 0
            glance = 0
            vibeTilt = 0
            headDip = 0
            legSwing = 0
            kernel = false
            gaitStart = nil // no walk survives a new state: legs together
            armsSwing = false
            if !wasOnCouch { lean = 0 } // off the sofa he sits up, below
            antennaSway = 0
            successArcs = true
            noteVisible = false
            typeTap = 0
            tremble = 0
            dart = 0
            panicAntenna = 0
            puffShown = false
        }
        withAnimation(Self.spring) {
            armL = Self.armRest
            armR = -Self.armRestR
            thumbsUp = false
            armsSwing = false
            laptopOut = false
            pop = 1
            yaw = 0
            couch = false
            couchLift = 0
            lean = 0
        }
        // Off the walkway when he's done talking: walk home and hop up rather than teleport.
        // Success celebrates first, right where he is, then walks home (see the end).
        let onWalkway = (state == .thinking || state == .speaking || state == .success) && canWalk
        if !onWalkway, walkX != 0 || floor != 0 {
            if reduceMotion {
                withTransaction(snap) { walkX = 0; floor = 0 }
                walkBegan = nil
            } else {
                guard await walk(to: 0, speed: Talk.briskSpeed, brisk: true), await jump(toFloor: 0) else { return }
            }
        }

        if reduceMotion {
            withTransaction(snap) {
                squash = pose.squash
                tilt = pose.tilt
                phonesOnNeck = pose.headphones == .aroundNeck
                phonesNeck = phonesOnNeck ? 1 : 0
            }
            withTransaction(snap) { eyeState = state }
            if leisure == .studying, state == .idle {
                withTransaction(snap) { laptopOut = true; headDip = 1.2; armL = -Self.armHold; armR = Self.armHold }
            } else if let leisure, state == .idle {
                withTransaction(snap) {
                    showing = leisure
                    couch = true
                    couchLift = 5
                    if leisure == .gaming {
                        lean = 55; tilt = -38; armL = -Self.armHold; armR = Self.armHold
                    } else {
                        tilt = -6; glance = -1.8; armL = -20 // seated, eyes on the TV, hand in the bucket
                    }
                }
            }
            if state == .success, await pause(1.2) { withTransaction(snap) { successArcs = false } }
            return
        }

        let settle: Animation = pose.entrance == .slump ? .spring(response: 0.8, dampingFraction: 0.75) : Self.spring
        withAnimation(settle) {
            squash = pose.squash
            tilt = pose.tilt
        }

        // Headphones off when you call him, back on when he's done.
        let wantNeck = pose.headphones == .aroundNeck
        if wantNeck != phonesOnNeck {
            phonesOnNeck = wantNeck
            // He reaches up and grabs the cups, lifts them a touch, then glides them to his neck
            // (or back over his head) and lets go. Hands and headphones move on the same curve.
            withAnimation(.easeOut(duration: 0.14)) { armL = 160; armR = -160 }
            guard await pause(0.12) else { return }
            withAnimation(.easeOut(duration: 0.12)) { phonesLift = -3; armL = 166; armR = -166 }
            guard await pause(0.1) else { return }
            withAnimation(.spring(duration: 0.5, bounce: 0.2)) {
                phonesNeck = wantNeck ? 1 : 0
                phonesLift = 0
                armL = Self.armRest
                armR = -Self.armRestR
            }
            guard await pause(0.22) else { return }
        }

        if case let .hop(height, count) = entrance {
            for _ in 0..<count {
                guard await hopOnce(CGFloat(height), rest: pose.squash) else { return }
            }
        }

        switch pose.loop {
        case .vibe:
            if let leisure, state == .idle {
                switch leisure { case .gaming: await game(); case .watching: await movie(); case .studying: await study() }
            } else if !calm {
                await vibe()
            }
        case .wobble:
            // Slow jobs (music, a screenshot to an AI…) get the laptop; chat and quick ones a wobble.
            withTransaction(snap) { tilt = -6; glance = -1.5; antennaSway = 9 }
            withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) {
                tilt = 6
                glance = 1.5
            }
            // The antenna trails the head a beat behind, swinging the other way.
            withAnimation(.easeInOut(duration: 0.7).delay(0.12).repeatForever(autoreverses: true)) {
                antennaSway = -9
            }
            // A slow job gets the laptop, but only once it has taken a moment: a quick one ends
            // before it's out, so he doesn't pull it out, hop down and rush back up.
            var waited = 0.0
            while !Task.isCancelled {
                if working, waited >= 0.7 {
                    await work()
                    break
                }
                waited += 0.7
                withAnimation(.spring(response: 0.2, dampingFraction: 0.5)) { hop = 2 }
                guard await pause(0.12) else { return }
                withAnimation(Self.spring) { hop = 0 }
                guard await pause(0.58) else { return }
            }
        case .talk:
            await talk()
        case .followMic, .none:
            break
        }

        if state == .success {
            // Job done: a thumbs up, held a moment.
            // It steps toward you so you notice it, then settles back.
            withAnimation(.spring(response: 0.4, dampingFraction: 0.68)) { armR = -150; thumbsUp = true; pop = 1.7 }
            guard await pause(0.8) else { return }
            withAnimation(Self.spring) { armR = -Self.armRestR; pop = 1 }
            guard await pause(0.25) else { return }
            thumbsUp = false
            await morphEyes { successArcs = false }
            if walkX != 0 || floor != 0 {
                // A calm stroll home, not a dash: the success hold leaves time for it.
                guard await walk(to: 0, speed: 75, brisk: false) else { return }
                _ = await jump(toFloor: 0)
            }
        }
    }

    /// A longer job: he pulls out a little laptop, eyes down on it, and types. With a walkway
    /// he paces it slowly, typing as he goes; without one he types sitting on his seat.
    @MainActor
    private func work() async {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) {
            tilt = 0
            glance = 0
            antennaSway = 0
            headDip = 1.2
            laptopOut = true
            armL = -Self.armHold
            armR = Self.armHold
        }
        guard await pause(0.35) else { return }
        withAnimation(.easeInOut(duration: 0.11).repeatForever(autoreverses: true)) { typeTap = 1 }
        guard canWalk else { return }
        if floor == 0 { guard await jump(toFloor: CGFloat(Talk.walkway) - 5) else { return } }
        let ends = [0.55, 0.9].map { CGFloat(Talk.standX(at: $0, pillWidth: Double(pillWidth), shoulder: Double(shoulder))) }
        var i = 0
        while !Task.isCancelled {
            let target = ends[i % 2]
            let dir: Double = target > walkX ? 1 : -1
            // Side-on toward where he's going, the laptop held out in front, eyes on the screen.
            withAnimation(.easeInOut(duration: 0.35)) {
                yaw = dir
                armR = dir > 0 ? -Self.armCarry : Self.armHold
                armL = dir > 0 ? -Self.armHold : Self.armCarry
            }
            guard await pause(0.35),
                  await walk(to: target, speed: 22, brisk: false),
                  await pause(0.7) else { return }
            i += 1
        }
    }

    /// You're coding or studying, so he works too, on his seat, never still for long: in the zone
    /// (typing with a head bob, swaying, legs kicking, the odd note off his headphones), a big Enter
    /// (wind up, slam, antenna boing), stuck on a bug (leans in close, eyes dart, scratches his head,
    /// "hmm"), then "aha!" with a hop, and now and then a stretch. Silent: you're working.
    @MainActor
    private func study() async {
        let type = Animation.easeInOut(duration: 0.1).repeatForever(autoreverses: true)
        func typing(_ on: Bool) {
            if on { withAnimation(type) { typeTap = 1 } } else { withAnimation(.easeOut(duration: 0.1)) { typeTap = 0 } }
        }
        func say(_ text: String) {
            puff = text
            withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) { puffShown = true }
        }
        func hush() { withAnimation(.easeOut(duration: 0.25)) { puffShown = false } }
        func home() {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                armL = -Self.armHold; armR = Self.armHold; headDip = 1.2; tilt = 0; glance = 0; dart = 0
                lean = 0; vibeTilt = 0; squash = 1; antennaSway = 0; legSwing = 0
            }
        }

        // Laptop out with a little hop, like he means it.
        withAnimation(.spring(response: 0.22, dampingFraction: 0.6)) { hop = 3; squash = 0.94 }
        guard await pause(0.14) else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { hop = 0; squash = 1; laptopOut = true }
        home()
        guard await pause(0.4) else { return }

        var round = 0
        while !Task.isCancelled {
            // 1. In the zone: types and grooves along, swaying side to side, legs kicking.
            typing(true)
            for beat in 0..<(8 + round % 3 * 2) {
                let side: Double = beat % 2 == 0 ? 1 : -1
                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                    vibeTilt = 5 * side; headDip = 1.6; legSwing = 10 * side
                }
                withAnimation(.spring(response: 0.4, dampingFraction: 0.4).delay(0.08)) { antennaSway = -8 * side }
                guard await pause(0.18) else { return }
                withAnimation(.easeOut(duration: 0.2)) { headDip = 1.0 }
                if beat == 3, round % 2 == 0 {
                    var snap = Transaction(); snap.disablesAnimations = true
                    withTransaction(snap) { notePhase = 0; noteVisible = true }
                    withAnimation(.linear(duration: 1.4)) { notePhase = 1 }
                }
                guard await pause(0.2) else { return }
            }
            // 2. Enter: wind up, slam, squash, antenna boing.
            typing(false)
            withAnimation(.easeOut(duration: 0.22)) { armR = -70; vibeTilt = -6; headDip = 0.4; legSwing = 0 }
            guard await pause(0.26) else { return }
            withAnimation(.spring(response: 0.14, dampingFraction: 0.5)) { armR = Self.armHold + 6; squash = 0.9; headDip = 2; vibeTilt = 0 }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.25)) { antennaSway = 16 }
            guard await pause(0.16) else { return }
            withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { squash = 1.04; antennaSway = 0 }
            guard await pause(0.45) else { return }

            if round % 2 == 1 {
                // 3. A bug: leans in close, eyes darting along the screen.
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { headDip = 2.4; squash = 0.95; vibeTilt = 0 }
                for d in [-1.6, 1.6, -1.2, 1.4] as [CGFloat] {
                    withAnimation(.easeOut(duration: 0.12)) { dart = d }
                    guard await pause(0.26) else { return }
                }
                // ...then sits back and scratches his head, "hmm".
                say("hmm")
                withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { dart = 0; headDip = 0; squash = 1; tilt = 10; glance = 1.6; armL = 150 }
                guard await pause(0.35) else { return }
                for t in [138.0, 154, 138, 152] {
                    withAnimation(.easeInOut(duration: 0.13)) { armL = t; antennaSway = t > 145 ? -5 : 3 }
                    guard await pause(0.15) else { return }
                }
                guard await pause(0.5) else { return }
                // "aha!": a hop, antenna springs, straight back to it.
                hush()
                guard await pause(0.15) else { return }
                say("aha!")
                withAnimation(.spring(response: 0.2, dampingFraction: 0.55)) { hop = 5; squash = 1.1; tilt = 0; glance = 0; armL = -Self.armHold }
                withAnimation(.spring(response: 0.35, dampingFraction: 0.2)) { antennaSway = 18 }
                guard await pause(0.18) else { return }
                withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { hop = 0; squash = 0.94 }
                guard await pause(0.14) else { return }
                home()
                guard await pause(0.6) else { return }
                hush()
            } else if round % 4 == 2 {
                // 4. A stretch: arms up and out, then shakes it off.
                withAnimation(.spring(response: 0.5, dampingFraction: 0.75)) { armL = 125; armR = -125; squash = 1.08; headDip = 0; tilt = -8 } // a V, clear of his face
                guard await pause(1.0) else { return }
                for side in [1.0, -1.0, 1.0] {
                    withAnimation(.easeInOut(duration: 0.14)) { vibeTilt = 6 * side; antennaSway = -9 * side }
                    guard await pause(0.15) else { return }
                }
                home()
                guard await pause(0.4) else { return }
            } else {
                // 5. Reading it back: eyes sweep two lines, a nod at each.
                withAnimation(.easeOut(duration: 0.2)) { squash = 1; headDip = 1.4 }
                for _ in 0..<2 {
                    withAnimation(.easeInOut(duration: 0.55)) { glance = 1.6 }
                    guard await pause(0.55) else { return }
                    withAnimation(.spring(response: 0.2, dampingFraction: 0.6)) { glance = -1.6; headDip = 2 }
                    guard await pause(0.2) else { return }
                    withAnimation(.easeOut(duration: 0.2)) { headDip = 1.4 }
                }
                home()
                guard await pause(0.3) else { return }
            }
            round += 1
        }
    }

    /// You're playing, so he plays too: hops onto his sofa, lies back with his controller,
    /// thumbs mashing, swaying with the game; now and then he sits up for a tense bit and
    /// bounces when he wins it.
    @MainActor
    private func game() async {
        let back = 55.0
        showing = .gaming // the corner may still be the movie one
        withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { couch = true }
        guard await hopOnce(4, rest: 1) else { return }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.75)) {
            couchLift = 5
            lean = back
            tilt = -38 // head up, watching the TV
            glance = -1.8
            armL = -Self.armHold
            armR = Self.armHold
            legSwing = 8
        }
        guard await pause(0.5) else { return }
        withAnimation(.easeInOut(duration: 0.09).repeatForever(autoreverses: true)) { typeTap = 1 }
        var n = 0
        while !Task.isCancelled {
            // Leaning into the turns, the antenna trailing a beat behind.
            let side: Double = n % 2 == 0 ? 1 : -1
            withAnimation(.easeInOut(duration: 0.8)) { lean = back + 4 * side; vibeTilt = -4 * side }
            withAnimation(.easeInOut(duration: 0.8).delay(0.12)) { antennaSway = 6 * side }
            guard await pause(0.8) else { return }
            n += 1
            guard n % 6 == 0 else { continue }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { lean = back - 30; tilt = -12; headDip = 1 }
            guard await pause(1.4) else { return }
            withAnimation(.spring(response: 0.2, dampingFraction: 0.55)) { hop = 3; squash = 1.08 }
            guard await pause(0.16) else { return }
            withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { hop = 0; squash = 1 }
            withAnimation(.spring(response: 0.3, dampingFraction: 0.25)) { antennaSway = 14 }
            guard await pause(0.3) else { return }
            withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) { lean = back; tilt = -38; headDip = 0; antennaSway = 0 }
        }
    }

    /// You're watching, so he watches too: hops onto his sofa, eyes on the TV, and eats
    /// popcorn: reach into the bucket, hand to his mouth, chew, back to watching. His left arm
    /// (the one by the bucket) does all of it. Now and then he laughs. No sound at
    /// all: it would play over your movie.
    @MainActor
    private func movie() async {
        showing = .watching
        withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { couch = true }
        guard await hopOnce(4, rest: 1) else { return }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.75)) {
            couchLift = 5
            tilt = -6 // head toward the screen
            glance = -1.8
            armL = -8
        }
        guard await pause(0.7) else { return }
        var n = 0
        while !Task.isCancelled {
            withAnimation(.easeInOut(duration: 0.3)) { armL = -22 } // hand down into the bucket (it's in front of the arm)
            guard await pause(0.35) else { return }
            for dig in [-14.0, -23.0] { // rummaging for a piece
                withAnimation(.easeInOut(duration: 0.14)) { armL = dig }
                guard await pause(0.16) else { return }
            }
            kernel = true // got one
            withAnimation(.easeInOut(duration: 0.45)) { armL = 148; headDip = 0.6 } // up to his mouth
            guard await pause(0.5) else { return }
            kernel = false // popped in
            for _ in 0..<3 { // chew: each half 100ms or more, so it doesn't flicker
                withAnimation(.easeInOut(duration: 0.11)) { headDip = 1.4; antennaSway = 4 }
                guard await pause(0.12) else { return }
                withAnimation(.easeInOut(duration: 0.11)) { headDip = 0.4; antennaSway = -3 }
                guard await pause(0.12) else { return }
            }
            withAnimation(.easeInOut(duration: 0.45)) { armL = -8; headDip = 0; antennaSway = 0 } // back to resting in the bucket
            guard await pause(0.5 + 1.1 + Double(n % 3) * 0.5) else { return }
            if n % 4 == 3 { // something funny on screen
                withAnimation(.spring(response: 0.2, dampingFraction: 0.55)) { hop = 2; squash = 1.06 }
                guard await pause(0.16) else { return }
                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { hop = 0; squash = 1 }
                guard await pause(0.5) else { return }
            }
            n += 1
        }
    }

    /// The 8-beat groove from NovaKit (`Groove`): nods, a shoulder shimmy, a little jump,
    /// legs kicking along, the antenna trailing the head, a note now and then, the odd blink.
    @MainActor
    private func vibe() async {
        let beat = BuddyPose.beat
        var count = 0
        while !Task.isCancelled {
            let step = Groove.step(beat: count)
            withAnimation(.spring(response: beat * 0.7, dampingFraction: 0.6)) {
                vibeTilt = step.tilt
                headDip = step.dip
                legSwing = step.kick
                lean = step.lean
                squash = step.pump
            }
            withAnimation(.spring(response: beat * 0.9, dampingFraction: 0.35)) {
                antennaSway = step.tilt * Groove.antennaLag
            }
            if step.hop > 0 {
                withAnimation(.spring(response: 0.2, dampingFraction: 0.7)) { hop = step.hop }
            }
            guard await pause(beat * 0.35) else { return }
            withAnimation(.easeOut(duration: beat * 0.6)) {
                headDip = 0
                squash = 1
            }
            if step.hop > 0 {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.8)) { hop = 0 }
            }
            guard await pause(beat * 0.65) else { return }

            if step.note {
                var snap = Transaction()
                snap.disablesAnimations = true
                withTransaction(snap) { notePhase = 0; noteVisible = true }
                withAnimation(.linear(duration: beat * 3)) { notePhase = 1 }
            }
            count += 1
        }
    }

    /// Talking: he strolls left to right along the walkway at about reading pace with his arms
    /// crossed, as if he's saying the sentence. At each important bit he stops, uncrosses an arm,
    /// points down at it and it lights up. At the end of the line he hops back up onto his seat.
    @MainActor
    private func talk() async {
        guard let reply, canWalk, Talk.walks(reply) else { return }
        let plan = Talk.plan(reply: reply, pillWidth: Double(pillWidth), shoulder: Double(shoulder))
        if floor == 0 { guard await jump(toFloor: CGFloat(Talk.walkway) - 5) else { return } }
        guard await walk(to: CGFloat(plan.start), speed: Talk.briskSpeed, brisk: true) else { return }

        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { armL = -Self.armCrossed; armR = Self.armCrossed }
        guard await pause(0.3) else { return }
        for (i, stop) in plan.stops.enumerated() {
            guard await walk(to: CGFloat(stop), speed: plan.strollSpeed, brisk: false) else { return }
            guard await point(at: i) else { return }
        }
        guard await walk(to: 0, speed: plan.strollSpeed, brisk: false) else { return }
        withAnimation(Self.spring) { armL = Self.armRest; armR = -Self.armRestR }
        _ = await jump(toFloor: 0)
    }

    /// Uncross the left arm and point down at the word with a small stomp; it lights up.
    @MainActor
    private func point(at index: Int) async -> Bool {
        withAnimation(.spring(response: 0.22, dampingFraction: 0.55)) {
            armL = 45
            lean = -4
            glance = -1.5
            headDip = 1.2
            squash = 0.9
        }
        onPoint(index + 1)
        guard await pause(0.1) else { return false }
        withAnimation(Self.spring) { squash = 1 }
        guard await pause(Talk.pointTime - 0.4) else { return false }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
            armL = -Self.armCrossed
            lean = 0
            glance = 0
            headDip = 0
        }
        return await pause(0.3)
    }

    /// Down onto the walkway or back up to his seat: crouch, spring up, land with a squash.
    @MainActor
    private func jump(toFloor target: CGFloat) async -> Bool {
        withAnimation(.easeOut(duration: 0.08)) { squash = 0.85 }
        guard await pause(0.08) else { return false }
        withAnimation(.spring(response: 0.16, dampingFraction: 0.8)) { hop = 4; squash = 1.1; legSwing = 15 }
        guard await pause(0.12) else { return false }
        withAnimation(.spring(response: 0.26, dampingFraction: 0.75)) { floor = target; hop = 0; squash = 1; legSwing = 0 }
        guard await pause(0.2) else { return false }
        withAnimation(.easeOut(duration: 0.06)) { squash = 0.86 }
        withAnimation(.spring(response: 0.12, dampingFraction: 0.9)) { antennaSway = 16 }
        guard await pause(0.06) else { return false }
        withAnimation(Self.spring) { squash = 1 }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.25)) { antennaSway = 0 }
        return await pause(0.15)
    }

    /// Walk to `x` at `speed` points per second. The legs, dip and roll come from `Gait`, sampled
    /// every frame; the step rate is rounded so the walk ends with his legs together.
    /// A stroll is slow, small steps with the arms as they are; a brisk walk swings the arms.
    @MainActor
    private func walk(to x: CGFloat, speed: Double, brisk: Bool) async -> Bool {
        let from = walkPosition(at: .now) // where he really is, even if a walk was cut short
        let distance = Double(x - from)
        guard abs(distance) > 1 else {
            freezeWalk()
            walkX = x
            return true
        }
        let seconds = abs(distance) / speed
        let dir = distance > 0 ? 1.0 : -1.0
        if dir != heading {
            heading = dir
            Task { await blink() }
        }
        // Steps scale with speed (about 16pt a step), so a fast walk scurries instead of sliding.
        cadence = Gait.cadence(for: seconds, base: max(1, speed / 32))
        stride = brisk ? 1 : 0.6
        armsSwing = brisk
        withAnimation(.easeInOut(duration: 0.2)) {
            lean = dir * (brisk ? 5 : 2)
            glance = dir * 1.2
        }
        // His position and his legs both read this one start time (linear on purpose: an eased
        // body would slow down while the legs kept going, and he'd walk on the spot at the end).
        let started = Date.now
        walkFrom = from
        walkX = x
        walkLength = seconds
        walkBegan = started
        gaitStart = started
        let arrived = await pause(seconds)
        // Only the walk that's still current ends it: a cancelled one finishing late must not
        // touch the next one. Cut short, he stops exactly where he is.
        if walkBegan == started { freezeWalk() }
        if arrived { walkX = x }
        armsSwing = false
        withAnimation(Self.spring) { lean = 0; glance = 0 }
        return arrived
    }

    /// His position now: along the current walk, or standing at `walkX`.
    private func walkPosition(at date: Date) -> CGFloat {
        guard let began = walkBegan, walkLength > 0 else { return walkX }
        let progress = min(1, max(0, date.timeIntervalSince(began) / walkLength))
        return walkFrom + (walkX - walkFrom) * CGFloat(progress)
    }

    /// Stops any walk on the spot: legs together, standing where he is.
    private func freezeWalk() {
        guard walkBegan != nil else { gaitStart = nil; return }
        walkX = walkPosition(at: .now)
        walkBegan = nil
        gaitStart = nil
    }

    /// Squash, jump, stretch, land, squash, settle.
    @MainActor
    private func hopOnce(_ height: CGFloat, rest: Double) async -> Bool {
        let arms = (armL, armR)
        withAnimation(.easeOut(duration: 0.08)) { squash = 0.8 }
        guard await pause(0.08) else { return false }
        withAnimation(.spring(response: 0.22, dampingFraction: 0.7)) {
            hop = height
            squash = 1.15
            legSwing = 20
        }
        // The arms trail the body: they fling out a beat after takeoff, unevenly.
        withAnimation(.easeOut(duration: 0.18).delay(0.05)) { armL = arms.0 + 22; armR = arms.1 - 15 }
        guard await pause(0.16) else { return false }
        withAnimation(.spring(response: 0.2, dampingFraction: 0.85)) {
            hop = 0
            squash = 1
            legSwing = 0
        }
        guard await pause(0.13) else { return false }
        withAnimation(.easeOut(duration: 0.06)) { squash = 0.84 }
        // The antenna keeps going after he lands, then boings back.
        withAnimation(.spring(response: 0.12, dampingFraction: 0.9)) { antennaSway = 16 }
        guard await pause(0.06) else { return false }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.25)) { antennaSway = 0 }
        withAnimation(Self.spring) { squash = rest }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7).delay(0.04)) { armL = arms.0; armR = arms.1 }
        return await pause(0.1)
    }

    /// Close in 110ms, hold, reopen slower (190ms). Shorter reads as a flicker at his size.
    @MainActor
    private func blink() async {
        withAnimation(.easeIn(duration: 0.11)) { blinking = true }
        guard await pause(0.15) else { return }
        withAnimation(.easeOut(duration: 0.19)) { blinking = false }
    }

    /// Eyes never jump between shapes: they close, change while shut, and reopen.
    @MainActor
    private func morphEyes(_ change: () -> Void) async {
        withAnimation(.easeIn(duration: 0.09)) { blinking = true }
        guard await pause(0.1) else { return }
        var snap = Transaction()
        snap.disablesAnimations = true
        withTransaction(snap) { change() }
        withAnimation(.easeOut(duration: 0.16)) { blinking = false }
    }

    /// Moving holds: in every state his eyes change shape through a blink, then he blinks
    /// every 3–4s (now and then twice), so he's never a frozen drawing.
    @MainActor
    private func idleLife() async {
        let next = state
        if reduceMotion {
            eyeState = next
            blinking = false
            return
        }
        if Self.eyes(next, arcs: true) != Self.eyes(eyeState, arcs: true) {
            await morphEyes { eyeState = next }
        } else {
            eyeState = next
            withAnimation(.easeOut(duration: 0.16)) { blinking = false }
        }
        var n = 0
        while await pause(3 + Double(n % 3) * 0.5) {
            await blink()
            if n % 4 == 3, await pause(0.25) { await blink() }
            n += 1
        }
    }

    /// On his laptop he panics a little, three times, then quietly keeps typing (a long job
    /// shouldn't be a long panic): "on it, on it!" while he trembles, his eyes dart and his
    /// antenna wiggles. Starts once the laptop is out. Reduce Motion: only the words.
    @MainActor
    private func panic() async {
        guard working, state == .thinking else { return }
        var waited = 0
        while !laptopOut, waited < 30 {
            guard await pause(0.1) else { return }
            waited += 1
        }
        guard laptopOut, await pause(0.6) else { return }
        for _ in 0..<3 {
            puff = "on it"
            withAnimation(.easeOut(duration: 0.12)) { puffShown = true }
            SoundPlayer.shared.play(.onIt) // "on-it, on-it" (the text follows its two pairs)
            if !reduceMotion {
                // Smooth and fast, under a point wide: a tremble, not a teleport.
                withAnimation(.easeInOut(duration: 0.05).repeatForever(autoreverses: true)) { tremble = 0.6 }
                withAnimation(.easeInOut(duration: 0.09).repeatForever(autoreverses: true)) { panicAntenna = 14 }
            }
            for (i, glance) in ([-1.8, 1.8, -1.2, 1.8] as [CGFloat]).enumerated() {
                if !reduceMotion { withAnimation(.easeOut(duration: 0.1)) { dart = glance } }
                guard await pause(0.17) else { return }
                if i == 0 { puff = "on it!" } // the sound's second pair
            }
            guard await pause(0.34) else { return }
            withAnimation(.easeOut(duration: 0.25)) { puffShown = false }
            withAnimation(.easeOut(duration: 0.15)) { tremble = 0; dart = 0; panicAntenna = 0 }
            guard await pause(1.6) else { return }
        }
    }

    /// Sleeps; false once the state has moved on.
    private func pause(_ seconds: Double) async -> Bool {
        try? await Task.sleep(for: .seconds(seconds))
        return !Task.isCancelled
    }
}

/// One eye on the visor: a dot, a happy arc, or a dash.
private struct RobotEye: View {
    let shape: EyeShape
    let state: FaceState
    let size: Double
    let color: Color

    var body: some View {
        Group {
            switch shape {
            case .dot:
                Circle().fill(color).frame(width: size, height: size)
            case .arc:
                HappyArc()
                    .stroke(color, style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                    .frame(width: 4, height: 2)
            case .dash:
                Capsule().fill(color).frame(width: 4, height: state == .muted ? 0.8 : 1.2)
            case .wink:
                EmptyView() // BuddyView splits a wink into a dot and a dash.
            }
        }
        .animation(nil, value: state) // color switches, never fades
        .frame(width: 4, height: 4)
        .animation(.easeOut(duration: 0.12), value: size)
    }
}

/// A closed, happy eye: a small upward arc (◠).
private struct HappyArc: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY),
            control: CGPoint(x: rect.midX, y: rect.minY - rect.height)
        )
        return path
    }
}

/// The headphone band: an arch over the head.
private struct HeadphoneBand: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY),
            control: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.6)
        )
        return path
    }
}

/// A single eighth note (♪): a round head and a stem with a flag.
private struct MusicNote: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let head = CGRect(x: rect.minX, y: rect.maxY - rect.width * 0.6, width: rect.width * 0.65, height: rect.width * 0.6)
        path.addEllipse(in: head)
        let stemX = head.maxX - 0.6
        path.addRect(CGRect(x: stemX, y: rect.minY, width: 0.8, height: rect.height - head.height / 2))
        path.addRect(CGRect(x: stemX, y: rect.minY, width: rect.width - (stemX - rect.minX), height: 0.9))
        return path
    }
}

/// The game on his TV: a little runner hopping a block that scrolls past, on a loop.
private struct TVGame: View {
    let time: Double

    var body: some View {
        Canvas { context, size in
            let p = time.truncatingRemainder(dividingBy: 1.6) / 1.6
            let ground = size.height - 2
            context.fill(Path(CGRect(x: 0, y: ground, width: size.width, height: 0.6)), with: .color(Theme.onHudMuted))
            let blockX = size.width + 1 - (size.width + 4) * p
            context.fill(Path(CGRect(x: blockX, y: ground - 2.4, width: 1.8, height: 2.4)), with: .color(Theme.onHudMuted))
            // He jumps as the block reaches him (x 3), a smooth arc, never a snap.
            let jump = p > 0.5 && p < 0.82 ? sin(.pi * (p - 0.5) / 0.32) * 3.8 : 0
            context.fill(Path(roundedRect: CGRect(x: 3, y: ground - 2 - jump, width: 2, height: 2), cornerRadius: 0.6), with: .color(Theme.onHud))
        }
    }
}

/// The TV's screen seen from a little to the side: the far (right) edge is shorter than the near one.
private struct TVFace: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 4, y: 0.5)); p.addLine(to: CGPoint(x: 21, y: 1.8))
        p.addLine(to: CGPoint(x: 21, y: 13.2)); p.addLine(to: CGPoint(x: 4, y: 14.5))
        p.closeSubpath()
        return p
    }
}

/// The cabinet's side, going back and away from the screen's near edge: shorter, so it recedes.
private struct TVSide: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 4, y: 0.5)); p.addLine(to: CGPoint(x: 0, y: 2.3))
        p.addLine(to: CGPoint(x: 0, y: 12.7)); p.addLine(to: CGPoint(x: 4, y: 14.5))
        p.closeSubpath()
        return p
    }
}

/// A film on the TV: letterboxed, a sun crossing the sky over two hills drifting at different
/// speeds. Smooth and slow, on a loop.
private struct TVMovie: View {
    let time: Double

    var body: some View {
        Canvas { context, _ in
            let screen = CGRect(x: 4, y: 0.5, width: 17, height: 14)
            let film = screen.insetBy(dx: 0, dy: 2.4) // the black bars are the dark screen showing
            context.clip(to: Path(film))
            let p = (time / 9).truncatingRemainder(dividingBy: 1)
            let sun = CGPoint(x: screen.minX - 2 + (screen.width + 4) * p, y: film.maxY - 2 - sin(.pi * p) * (film.height - 4))
            context.fill(Path(ellipseIn: CGRect(x: sun.x - 1.7, y: sun.y - 1.7, width: 3.4, height: 3.4)), with: .color(Theme.onHud))
            for (speed, amplitude, level, color) in [(0.6, 1.1, 0.6, Theme.onHudMuted), (1.4, 1.5, 0.82, Theme.onHud.opacity(0.75))] {
                var hill = Path()
                hill.move(to: CGPoint(x: screen.minX, y: film.maxY))
                for x in stride(from: 0.0, through: screen.width, by: 1) {
                    hill.addLine(to: CGPoint(x: screen.minX + x, y: film.minY + film.height * level + amplitude * sin(x * 0.55 + time * speed)))
                }
                hill.addLine(to: CGPoint(x: screen.maxX, y: film.maxY))
                hill.closeSubpath()
                context.fill(hill, with: .color(color))
            }
        }
    }
}

/// The popcorn tub: wider at the top.
private struct BucketShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - 1, y: rect.maxY)); p.addLine(to: CGPoint(x: rect.minX + 1, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
