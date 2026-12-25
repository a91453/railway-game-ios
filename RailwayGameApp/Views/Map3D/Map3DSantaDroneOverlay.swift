import Foundation
import GameCore
import GamePresentation
import Observation
import SwiftUI
import UIKit

/// Decision 1954 (SANTA-DRONE): Santa's sleigh while the player flies it
/// over the 3D map (``SantaSleighDrone``): what is held of its controls,
/// and the flight itself, stepped once a frame by ``Map3DTrainFeed``. Only
/// what the controls show is observed, and only told when it changes; the
/// height, which changes all through a climb, apart from what the controls'
/// layout reads (decision 2016).
@MainActor
@Observable
final class Map3DSantaDroneControl {
    /// One of the four buttons held to steer.
    enum Pad: Hashable, Sendable {
        case left, right, up, down
    }

    private(set) var isFlying = false
    private(set) var view = SantaSleighDrone.View.chase
    private(set) var reading: SantaSleighDrone.Reading?
    /// Read by ``Map3DSantaDroneHeight`` alone.
    private(set) var heightMetres = 0

    @ObservationIgnored private var drone: SantaSleighDrone?
    @ObservationIgnored private var drawn: Map3DAircraft.Drawn?
    @ObservationIgnored private var heightShown = SantaSleighDrone.HeightShown(0)
    @ObservationIgnored private var held: Set<Pad> = []
    /// Pressed since the last step, so a tap that began and ended between
    /// two frames still steers for one.
    @ObservationIgnored private var tapped: Set<Pad> = []
    @ObservationIgnored private var steppedAt: Double?
    /// The game is paused, and the sleigh with it.
    @ObservationIgnored private var isWaiting = false
    /// The speed gone back to as the photo mode closes.
    @ObservationIgnored private var speedBeforePhoto: SantaSleighDrone.Speed?

    func fly(_ drone: SantaSleighDrone) {
        self.drone = drone
        drawn = nil
        heightShown = .init(drone.heightOverGround)
        heightMetres = heightShown.metres
        held = []
        tapped = []
        steppedAt = nil
        speedBeforePhoto = nil
        isFlying = true
        tell()
    }

    func end() {
        guard isFlying else { return }
        drone = nil
        drawn = nil
        held = []
        tapped = []
        isFlying = false
        reading = nil
    }

    // MARK: The controls

    func hold(_ pad: Pad, _ isHeld: Bool) {
        guard isHeld else {
            held.remove(pad)
            return
        }
        held.insert(pad)
        tapped.insert(pad)
    }

    /// One press by VoiceOver, which cannot hold.
    func press(_ pad: Pad) {
        switch pad {
        case .left: drone?.nudge(turn: -SantaSleighDrone.nudgeTurn)
        case .right: drone?.nudge(turn: SantaSleighDrone.nudgeTurn)
        case .up: drone?.nudge(climb: SantaSleighDrone.nudgeClimb)
        case .down: drone?.nudge(climb: -SantaSleighDrone.nudgeClimb)
        }
    }

    func choose(_ speed: SantaSleighDrone.Speed) {
        drone?.speedAsked = speed
        tell()
    }

    func choose(_ view: SantaSleighDrone.View) {
        drone?.view = view
        tell()
    }

    /// While the photo mode is open the sleigh waits in the air, then goes
    /// on as it was.
    func waitForPhoto(_ isOpen: Bool) {
        guard let drone else { return }
        if isOpen {
            speedBeforePhoto = drone.speedAsked
            held = []
            tapped = []
            choose(.hover)
        } else if let speedBeforePhoto {
            self.speedBeforePhoto = nil
            choose(speedBeforePhoto)
        }
    }

    // MARK: The flight

    /// Flies on to `now` and says where the sleigh is drawn in `scene`.
    /// Decision 2016: at the game's `speed` (``SantaSleighDrone/pace(at:)``);
    /// while it is paused the sleigh stays as it is, and goes on from there.
    func step(to now: Double, at speed: GameSpeed, in scene: Map3DScene, world: GameWorld, still: Bool) -> Map3DAircraft.Drawn? {
        guard var flown = drone else { return nil }
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let origin = (x: scene.originX / metre, z: scene.originY / metre)
        let pace = SantaSleighDrone.pace(at: speed)
        isWaiting = pace == 0
        guard !isWaiting else {
            // Not made up for as the game goes on, nor is a tap meanwhile.
            steppedAt = nil
            tapped = []
            drawn = flown.drawn(originX: origin.x, originZ: origin.z, still: still)
            return drawn
        }
        let pressed = held.union(tapped)
        let controls = SantaSleighDrone.Controls(turn: (pressed.contains(.right) ? 1 : 0) - (pressed.contains(.left) ? 1 : 0),
                                                 climb: (pressed.contains(.up) ? 1 : 0) - (pressed.contains(.down) ? 1 : 0))
        flown.step(elapsed: steppedAt.map { now - $0 } ?? 0, controls: controls, pace: pace,
                   map: (0...Double(world.bounds.width) / metre, 0...Double(world.bounds.height) / metre), still: still) { x, z in
            Double(scene.drawnGround.height(x: Float(x - origin.x), z: Float(z - origin.z), world: world))
        }
        // The first step only starts the clock: a tap waits for the next.
        if steppedAt != nil { tapped = [] }
        steppedAt = now
        drone = flown
        tell()
        heightShown.read(flown.heightOverGround, at: now)
        if heightMetres != heightShown.metres { heightMetres = heightShown.metres }
        drawn = flown.drawn(originX: origin.x, originZ: origin.z, still: still)
        return drawn
    }

    /// The follow camera's reading of the sleigh as last drawn.
    var pose: Map3DFollow.Pose? {
        guard let drone, let drawn else { return nil }
        return drone.pose(of: drawn)
    }

    var bells: SantaFlight.Sound? { isWaiting ? nil : drone?.bells }

    private func tell() {
        guard let drone else { return }
        if view != drone.view { view = drone.view }
        if reading != drone.reading { reading = drone.reading }
    }
}

/// Calls the sleigh up over the place looked at, among the 3D map's camera
/// buttons: there only while the winter event shows its decorations, and
/// without Reduce Motion.
struct Map3DSantaDroneButton: View {
    let language: DisplayLanguage
    let launch: () -> Void
    @AppStorage(WinterEvent.decorationsKey) private var festive = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if SantaSleighDrone.isOffered(at: Date(), festive: festive, still: reduceMotion) {
            Button(action: launch) {
                Image(systemName: "gift.fill")
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 44, height: 44)
                    .glassBackground(in: Circle(), interactive: true)
            }
            .accessibilityLabel(Text(verbatim: language.text("Take the Reins", "駕馭雪橇")))
            .accessibilityHint(Text(verbatim: language.text("Takes you flying over the city in Santa's sleigh.", "坐上聖誕老人的雪橇，自己飛過城市上空。")))
            .accessibilityIdentifier("map3D.santaDrone.launch")
        }
    }
}

/// The sleigh's controls at the foot of the 3D map, in the follow bar's
/// place: turning under the left thumb, up and down under the right, and
/// between them its speeds, its views, the photo mode and the way back. The
/// middle of the map stays clear.
struct Map3DSantaDroneOverlay: View {
    let control: Map3DSantaDroneControl
    let language: DisplayLanguage
    let openPhotoMode: () -> Void
    let end: () -> Void
    @Environment(\.alongTheme) private var theme

    var body: some View {
        if let reading = control.reading {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: 12) {
                    turnPad
                    Spacer(minLength: 0)
                    middle(reading) {
                        HStack(spacing: 8) {
                            height
                            speeds(reading)
                            divider
                            views(reading)
                            divider
                            actions
                        }
                    }
                    Spacer(minLength: 0)
                    climbPad
                }
                HStack(alignment: .bottom, spacing: 12) {
                    turnPad
                    Spacer(minLength: 0)
                    middle(reading) { rows(reading) }
                    Spacer(minLength: 0)
                    climbPad
                }
                VStack(spacing: 8) {
                    middle(reading) { rows(reading) }
                    HStack(alignment: .bottom) {
                        turnPad
                        Spacer(minLength: 0)
                        climbPad
                    }
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("map3D.santaDrone")
        }
    }

    // MARK: Under the thumbs

    private var turnPad: some View {
        HStack(spacing: 8) {
            Map3DSantaDronePad(pad: .left, symbol: "arrow.turn.up.left", name: language.text("Turn Left", "左轉"),
                               hint: language.text("Touch and hold: the sleigh leans into the turn.", "按住不放，雪橇會傾斜轉彎。"),
                               identifier: "map3D.santaDrone.left", control: control)
            Map3DSantaDronePad(pad: .right, symbol: "arrow.turn.up.right", name: language.text("Turn Right", "右轉"),
                               hint: language.text("Touch and hold: the sleigh leans into the turn.", "按住不放，雪橇會傾斜轉彎。"),
                               identifier: "map3D.santaDrone.right", control: control)
        }
    }

    private var climbPad: some View {
        VStack(spacing: 8) {
            Map3DSantaDronePad(pad: .up, symbol: "arrow.up", name: language.text("Up", "升高"),
                               hint: language.text("Touch and hold to fly higher.", "按住不放，飛得更高。"),
                               identifier: "map3D.santaDrone.up", control: control)
            Map3DSantaDronePad(pad: .down, symbol: "arrow.down", name: language.text("Lower", "降低"),
                               hint: language.text("Touch and hold to fly lower.", "按住不放，飛得更低。"),
                               identifier: "map3D.santaDrone.down", control: control)
        }
    }

    // MARK: Between them

    private func middle(_ reading: SantaSleighDrone.Reading, @ViewBuilder bar: () -> some View) -> some View {
        VStack(spacing: 6) {
            if reading.isAtEdge {
                Text(verbatim: SantaSleighDrone.Reading.edgeText(in: language))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.colors.textPrimary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 240)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassBackground(in: Capsule())
                    .accessibilityIdentifier("map3D.santaDrone.edge")
            }
            bar()
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
                .background {
                    Color.clear.glassBackground(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
        }
    }

    private func rows(_ reading: SantaSleighDrone.Reading) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                height
                views(reading)
            }
            HStack(spacing: 8) {
                speeds(reading)
                divider
                actions
            }
        }
    }

    private var divider: some View {
        theme.colors.borderSubtle
            .frame(width: theme.dimens.hairlineWidth, height: 24)
            .accessibilityHidden(true)
    }

    private var height: some View {
        Map3DSantaDroneHeight(control: control, language: language)
    }

    /// Decision 2102: every speed's button, and below every view's, written
    /// out one by one: they are measured inside a `ViewThatFits` (CRASH101).
    private func speeds(_ reading: SantaSleighDrone.Reading) -> some View {
        HStack(spacing: 0) {
            speedChoice(.hover, chosen: reading.speedAsked)
            speedChoice(.slow, chosen: reading.speedAsked)
            speedChoice(.cruise, chosen: reading.speedAsked)
            speedChoice(.dash, chosen: reading.speedAsked)
            Text(verbatim: "km/h")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(theme.colors.textSecondary)
                .fixedSize()
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: language.text("Speed", "速度")))
    }

    private func speedChoice(_ speed: SantaSleighDrone.Speed, chosen: SantaSleighDrone.Speed) -> some View {
        Map3DSantaDroneChoice(title: speed == .hover ? nil : "\(speed.kilometresPerHour)", symbol: "pause.fill",
                              name: speed.text(in: language), hint: nil, isChosen: speed == chosen,
                              identifier: "map3D.santaDrone.speed.\(speed.rawValue)") { control.choose(speed) }
    }

    private func views(_ reading: SantaSleighDrone.Reading) -> some View {
        HStack(spacing: 0) {
            viewChoice(.chase, chosen: reading.view)
            viewChoice(.sleighSeat, chosen: reading.view)
            viewChoice(.side, chosen: reading.view)
        }
    }

    private func viewChoice(_ view: SantaSleighDrone.View, chosen: SantaSleighDrone.View) -> some View {
        Map3DSantaDroneChoice(title: view.text(in: language), symbol: "", name: view.text(in: language), hint: view.hint(in: language),
                              isChosen: view == chosen, identifier: "map3D.santaDrone.view.\(view.rawValue)") { control.choose(view) }
    }

    private var actions: some View {
        HStack(spacing: 0) {
            Button(action: openPhotoMode) {
                round("camera.fill")
                    .background(theme.colors.surfaceChip, in: Circle())
                    .foregroundStyle(theme.colors.textPrimary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: language.text("Photo Mode", "拍照模式")))
            .accessibilityHint(Text(verbatim: language.text("Waits in the air while you take pictures.", "拍照的時候，雪橇會停在空中等你。")))
            .accessibilityIdentifier("map3D.santaDrone.photo")
            Button(action: end) {
                round("xmark")
                    .background(Theme.error, in: Circle())
                    .foregroundStyle(Theme.onError)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: language.text("Back to the map", "回到地圖")))
            .accessibilityIdentifier("map3D.santaDrone.end")
        }
    }

    private func round(_ name: String) -> some View {
        Image(systemName: name)
            .font(.caption.weight(.heavy))
            .frame(width: 26, height: 26)
    }
}

/// How high the sleigh is: a view of its own, so that the controls round it
/// are not made and laid out again as it climbs (decision 2016).
private struct Map3DSantaDroneHeight: View {
    let control: Map3DSantaDroneControl
    let language: DisplayLanguage
    @Environment(\.alongTheme) private var theme

    /// As wide whatever it says, so the bar's layout, and a button held in
    /// it, does not change as the sleigh climbs.
    var body: some View {
        let shown = SantaSleighDrone.HeightShown.text(control.heightMetres, in: language)
        Text(verbatim: SantaSleighDrone.HeightShown.text(450, in: language))
            .hidden()
            .overlay(alignment: .leading) {
                Text(verbatim: shown)
                    .foregroundStyle(theme.colors.textPrimary)
            }
            .font(.footnote.weight(.semibold).monospacedDigit())
            .lineLimit(1)
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: shown))
            .accessibilityIdentifier("map3D.santaDrone.height")
    }
}

/// A button steered with while it is held.
private struct Map3DSantaDronePad: View {
    let pad: Map3DSantaDroneControl.Pad
    let symbol: String
    let name: String
    let hint: String
    let identifier: String
    let control: Map3DSantaDroneControl
    /// Only how it looks: the sleigh is told first (``Map3DHoldSurface``).
    @State private var isHeld = false
    @Environment(\.alongTheme) private var theme

    var body: some View {
        Image(systemName: symbol)
            .font(.title3.weight(.bold))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .foregroundStyle(isHeld ? theme.colors.onAccentTeal : theme.colors.textPrimary)
            .frame(width: 56, height: 56)
            .background { if isHeld { Circle().fill(theme.colors.accentTeal) } }
            .glassBackground(in: Circle())
            .overlay {
                Map3DHoldSurface { held in
                    control.hold(pad, held)
                    isHeld = held
                }
            }
            // Laid out another way as the phone turns, or the flight ended.
            .onDisappear { control.hold(pad, false) }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(Text(verbatim: name))
            .accessibilityHint(Text(verbatim: hint))
            .accessibilityAction { control.press(pad) }
            .accessibilityIdentifier(identifier)
    }
}

/// Decision 2016: tells a round button's holding as the touch itself comes
/// and goes, in the same turn of the run loop. A SwiftUI gesture's state
/// reached the sleigh by `onChange`, after the views were updated.
private struct Map3DHoldSurface: UIViewRepresentable {
    let hold: @MainActor (Bool) -> Void

    func makeUIView(context: Context) -> Surface {
        let surface = Surface()
        surface.hold = hold
        return surface
    }

    func updateUIView(_ surface: Surface, context: Context) {
        surface.hold = hold
    }

    final class Surface: UIView {
        var hold: (@MainActor (Bool) -> Void)?
        /// The touches holding it; one slid far off holds it again as it
        /// comes back.
        private var touches: Set<UITouch> = []
        private var isHeld = false

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isMultipleTouchEnabled = true
            // The button round it speaks for it.
            isAccessibilityElement = false
            accessibilityElementsHidden = true
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            hypot(point.x - bounds.midX, point.y - bounds.midY) <= bounds.width / 2
        }

        override func touchesBegan(_ began: Set<UITouch>, with event: UIEvent?) {
            touches.formUnion(began)
            tell()
        }

        override func touchesMoved(_ moved: Set<UITouch>, with event: UIEvent?) {
            tell()
        }

        override func touchesEnded(_ ended: Set<UITouch>, with event: UIEvent?) {
            touches.subtract(ended)
            tell()
        }

        override func touchesCancelled(_ cancelled: Set<UITouch>, with event: UIEvent?) {
            touches.subtract(cancelled)
            tell()
        }

        private func tell() {
            let size = Double(bounds.width)
            let held = touches.contains { touch in
                let at = touch.location(in: self)
                return SantaSleighDrone.holds(atX: Double(at.x), y: Double(at.y), size: size)
            }
            guard held != isHeld else { return }
            isHeld = held
            hold?(held)
        }
    }
}

/// One of the speeds or views, the chosen one filled, as the follow bars'.
private struct Map3DSantaDroneChoice: View {
    /// `nil` for `symbol` in its place.
    let title: String?
    let symbol: String
    let name: String
    let hint: String?
    let isChosen: Bool
    let identifier: String
    let choose: @MainActor () -> Void
    @Environment(\.alongTheme) private var theme

    var body: some View {
        Button(action: choose) {
            label
                .font(.caption.weight(.bold).monospacedDigit())
                .fixedSize()
                .padding(.horizontal, 8)
                .frame(minHeight: 26)
                .background(isChosen ? theme.colors.accentTeal : theme.colors.surfaceChip, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .foregroundStyle(isChosen ? theme.colors.onAccentTeal : theme.colors.textPrimary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityHint(Text(verbatim: hint ?? ""))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder private var label: some View {
        if let title {
            Text(verbatim: title)
        } else {
            Image(systemName: symbol)
        }
    }
}

/// What the 3D map does as an aircraft, or the sleigh, is let go: the
/// sleigh's flight ends, and a camera left high up comes down to the map.
struct Map3DSkyFollowWatch: ViewModifier {
    let session: GameSession
    let santaDrone: Map3DSantaDroneControl
    let photoModeOpen: Bool
    let letGo: () -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: session.followedAircraftID) { followed, now in
                if now != SantaSleighDrone.flight { santaDrone.end() }
                // Not to the flight window (decision 771), nor to another
                // vehicle.
                guard followed != nil, now == nil, !session.isFollowingVehicle, session.airFlightWindow == nil else { return }
                letGo()
            }
            .onChange(of: photoModeOpen) { _, isOpen in santaDrone.waitForPhoto(isOpen) }
            .onDisappear { santaDrone.end() }
    }
}
