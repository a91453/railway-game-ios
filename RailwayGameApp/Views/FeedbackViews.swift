import GameCore
import GamePresentation
import SwiftUI

/// Over the map where something was just put up (decision 117): a ring
/// that spreads and fades, and a check that pops in and goes. With Reduce
/// Motion on, the check only fades out. Only pulses that come while it is
/// shown: one from before (the map rebuilt by a turn of the device) is
/// not played again. Takes no touches.
struct BuildPulseMark: View {
    let pulse: BuildPulse?
    let camera: PlanCamera
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: BuildPulse?
    @State private var phase = 0.0

    var body: some View {
        ZStack {
            if let shown {
                let at = camera.screenPoint(of: shown.location)
                ZStack {
                    if !reduceMotion {
                        Circle()
                            .stroke(Theme.success, lineWidth: 3)
                            .frame(width: 24 + 72 * phase, height: 24 + 72 * phase)
                            .opacity(1 - phase)
                    }
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(Theme.onPrimary, Theme.success)
                        .scaleEffect(reduceMotion ? 1 : 0.6 + 0.4 * min(1, phase * 3))
                        .opacity(phase < 0.75 ? 1 : (1 - phase) * 4)
                        .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
                }
                .position(x: at.x, y: at.y)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: pulse) { _, pulse in
            guard let pulse else { return }
            shown = pulse
            phase = 0
            Task { @MainActor in
                // A frame at the start first, so the change animates.
                try? await Task.sleep(for: .milliseconds(16))
                // Decision 253: with Reduce Motion the check only fades,
                // in half the time.
                withAnimation(MotionRule.builtRing.running(reduceMotion: reduceMotion)?.animation) { phase = 1 }
            }
        }
    }
}

/// Shows what just came in (decision 117) under the cash in the status
/// pill, "+$ 1,234" in the success colour (decision 177: a day's loss,
/// "−$40k", in red), drifting down and fading; with
/// Reduce Motion on it stands still, then fades where it is
/// (``MotionRule/incomeFloat``). Only pulses that come while it
/// is shown. Takes no touches; VoiceOver hears the cash itself.
struct IncomeFloat: View {
    let pulse: IncomePulse?
    /// Decision 523, continued: 萬 and 億 in Chinese.
    let language: DisplayLanguage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: IncomePulse?
    @State private var rise = 0.0

    var body: some View {
        ZStack {
            if let shown {
                Text(verbatim: shown.text(in: language))
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(shown.isLoss ? Theme.error : Theme.success)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    // Decision 677: a label drifting from the status bar, not a
                    // control, so no glass; decision 2575: on the veil the
                    // glass has under its words, which read over any map.
                    .background(Theme.panel.opacity(MapSurfaceContrast.veilOpacity), in: Capsule())
                    .offset(y: reduceMotion ? 18 : 18 + 16 * rise)
                    .opacity(1 - rise)
                    .fixedSize()
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: pulse) { _, pulse in
            guard let pulse else { return }
            shown = pulse
            rise = 0
            Task { @MainActor in
                // A frame at the start first, so the change animates.
                try? await Task.sleep(for: .milliseconds(16))
                let rule = MotionRule.incomeFloat, running = rule.running(reduceMotion: reduceMotion)
                // Decision 2569: the shorter fade waits out the rest, so
                // the amount can be read as long as without Reduce Motion.
                let hold = rule.seconds - (running?.seconds ?? 0)
                if hold > 0 {
                    try? await Task.sleep(for: .seconds(hold))
                    guard shown == pulse else { return }
                }
                withAnimation(running?.animation) { rise = 1 }
            }
        }
    }
}

/// Decision 256: the fares a train took, floated over the station as
/// "+$12" in the warm yellow on navy, one a station (``FareFloatBoard``).
/// Each pops in, holds and goes up and out within 1.2 s; with Reduce Motion
/// it only fades. At 600× and faster only the followed train's and the
/// three stations nearest the middle of the map. Takes no touches;
/// VoiceOver hears the cash itself.
struct FareFloatMarks: View {
    let session: GameSession
    let camera: PlanCamera
    @State private var board = FareFloatBoard()

    var body: some View {
        let middle = (x: camera.viewport.width / 2, y: camera.viewport.height / 2)
        let floats = board.shown(
            fast: FareFloatBoard.isFast(session.world.clock.speed), followed: session.followedTrainID
        ) { location in
            let at = camera.screenPoint(of: location)
            return (at.x - middle.x) * (at.x - middle.x) + (at.y - middle.y) * (at.y - middle.y)
        }
        // Decision 477: over the station, or beside it where that covers
        // another station's name or another fare.
        let points = floats.isEmpty ? [] : MapLabelPlacement.placeFares(
            floats.map { float in
                let at = camera.screenPoint(of: float.location)
                return (x: at.x, y: at.y, text: float.text(in: session.language))
            },
            stations: session.world.stations.compactMap { station in
                let at = camera.screenPoint(of: station.location)
                guard at.x > -80, at.x < camera.viewport.width + 80, at.y > -80, at.y < camera.viewport.height + 80 else { return nil }
                return MapLabelPlacement.Station(x: at.x, y: at.y, name: station.name)
            },
            radius: MapArt.stationRadius(camera)
        )
        let placed = Dictionary(uniqueKeysWithValues: zip(floats.map(\.id), points))
        ZStack(alignment: .topLeading) {
            ForEach(floats) { float in
                let at = placed[float.id] ?? camera.screenPoint(of: float.location)
                FareFloatLabel(text: float.text(in: session.language))
                    .position(x: at.x, y: at.y)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: session.farePulse) { _, pulse in
            guard let pulse else { return }
            board.add(pulse.fares, at: Self.now)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(FareFloatBoard.lifetime))
                board.expire(at: Self.now)
            }
        }
    }

    private static var now: Double {
        Date().timeIntervalSinceReferenceDate
    }
}

/// One "+$12": decision 253's `pop` in, a hold, `cardOut` up and out.
private struct FareFloatLabel: View {
    let text: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var gone = false

    var body: some View {
        Text(verbatim: text)
            .font(.caption.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Theme.onAccent, in: Capsule())
            .fixedSize()
            .scaleEffect(reduceMotion || shown ? 1 : 0.6)
            .offset(y: reduceMotion || !gone ? 0 : -12)
            .opacity(shown && !gone ? 1 : 0)
            .task {
                // A frame at the start first, so the change animates.
                try? await Task.sleep(for: .milliseconds(16))
                withAnimation(MotionRule.pop.running(reduceMotion: reduceMotion)?.animation) { shown = true }
                try? await Task.sleep(for: .seconds(MotionRule.pop.seconds + FareFloatBoard.hold))
                withAnimation(MotionRule.cardOut.running(reduceMotion: reduceMotion)?.animation) { gone = true }
            }
    }
}

/// Decision 276: a trip stamped "Train full" where it ended, in the error
/// colour with the map's three-person crowding glyph (art style: more
/// people, more crowded), one a station (``TripStampBoard``); since
/// decision 310 no stamp for seats to spare. Above the fares' "+$12", so
/// both read. Each pops in, holds and goes up and out within 2 s; with
/// Reduce Motion it only fades. At 600× and faster only the followed
/// train's and the three stations nearest the middle of the map. Takes no
/// touches; VoiceOver reads a line's fit in its card.
struct TripStampMarks: View {
    let session: GameSession
    let camera: PlanCamera
    @State private var board = TripStampBoard()

    var body: some View {
        let middle = (x: camera.viewport.width / 2, y: camera.viewport.height / 2)
        let stamps = board.shown(
            fast: FareFloatBoard.isFast(session.world.clock.speed), followed: session.followedTrainID
        ) { location in
            let at = camera.screenPoint(of: location)
            return (at.x - middle.x) * (at.x - middle.x) + (at.y - middle.y) * (at.y - middle.y)
        }
        ZStack(alignment: .topLeading) {
            ForEach(stamps) { stamp in
                let at = camera.screenPoint(of: stamp.location)
                TripStampLabel(kind: stamp.kind, language: session.language)
                    .position(x: at.x, y: at.y - 46)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: session.tripStampPulse) { _, pulse in
            guard let pulse else { return }
            board.add(pulse.stamps, at: Self.now)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(TripStampBoard.lifetime))
                board.expire(at: Self.now)
            }
        }
    }

    private static var now: Double {
        Date().timeIntervalSinceReferenceDate
    }
}

/// One stamp: decision 253's `pop` in, a hold, `cardOut` up and out, as
/// the fares. A flat panel with a heavy border in the stamp's colour,
/// set a little askew like a rubber stamp; no shadow (art style).
private struct TripStampLabel: View {
    let kind: TripStampKind
    let language: DisplayLanguage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var gone = false

    var body: some View {
        let colour = Theme.error
        HStack(spacing: 4) {
            MapGlyph.full.image
                .resizable()
                .frame(width: 14, height: 14)
            Text(verbatim: kind.title(in: language))
                .font(.caption.weight(.heavy))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .inkStamp(colour)
        .rotationEffect(.degrees(-6))
        .fixedSize()
        .scaleEffect(reduceMotion || shown ? 1 : 0.6)
        .offset(y: reduceMotion || !gone ? 0 : -12)
        .opacity(shown && !gone ? 1 : 0)
        .task {
            // A frame at the start first, so the change animates.
            try? await Task.sleep(for: .milliseconds(16))
            withAnimation(MotionRule.pop.running(reduceMotion: reduceMotion)?.animation) { shown = true }
            try? await Task.sleep(for: .seconds(MotionRule.pop.seconds + TripStampBoard.hold))
            withAnimation(MotionRule.cardOut.running(reduceMotion: reduceMotion)?.animation) { gone = true }
        }
    }
}

/// Decision 353: the station stamps the last midnight collected, landed
/// over their stations as the passport prints them (``StationStampMark``),
/// above where a trip's stamp shows, at most four at once. Each pops in,
/// holds for a station's name and goes up and out within 3 s; with Reduce
/// Motion it only fades. Rare (one a real station, ever), so at every
/// speed and with the quick strip's Fares off; the status line and the
/// news say it too. Takes no touches; VoiceOver hears the status line.
struct StationStampMarks: View {
    let session: GameSession
    let camera: PlanCamera
    @State private var shown: StationStampPulse?

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let shown {
                ForEach(shown.marks) { mark in
                    let at = camera.screenPoint(of: mark.location)
                    StationStampLanding(stamp: mark.stamp, language: session.language)
                        .position(x: at.x, y: at.y - 96)
                }
                .id(shown.serial)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: session.stationStampPulse) { _, pulse in
            guard let pulse else { return }
            shown = pulse
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(StationStampPulse.lifetime))
                if shown?.serial == pulse.serial { shown = nil }
            }
        }
    }
}

/// One station stamp landing: decision 253's `pop` in, a hold, `cardOut`
/// up and out, as a trip's stamp.
private struct StationStampLanding: View {
    let stamp: StationStamp
    let language: DisplayLanguage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var gone = false

    var body: some View {
        StationStampMark(stamp: stamp, language: language, side: 72)
            .rotationEffect(.degrees(-6))
            .fixedSize()
            .scaleEffect(reduceMotion || shown ? 1 : 0.6)
            .offset(y: reduceMotion || !gone ? 0 : -12)
            .opacity(shown && !gone ? 1 : 0)
            .task {
                // A frame at the start first, so the change animates.
                try? await Task.sleep(for: .milliseconds(16))
                withAnimation(MotionRule.pop.running(reduceMotion: reduceMotion)?.animation) { shown = true }
                try? await Task.sleep(for: .seconds(MotionRule.pop.seconds + StationStampPulse.hold))
                withAnimation(MotionRule.cardOut.running(reduceMotion: reduceMotion)?.animation) { gone = true }
            }
    }
}

/// The look every stamp shares (decisions 276 and 348): the ink's colour
/// on a flat panel inside a heavy border of the same ink; no shadow (art
/// style). The trip stamps on the map and the passport's station stamps
/// both wear it.
struct InkStampFrame: ViewModifier {
    let ink: Color
    var cornerRadius: CGFloat = 6
    var lineWidth: CGFloat = 2

    func body(content: Content) -> some View {
        content
            .foregroundStyle(ink)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(ink, lineWidth: lineWidth))
    }
}

extension View {
    /// Dresses the view as a stamp in `ink` (``InkStampFrame``).
    func inkStamp(_ ink: Color, cornerRadius: CGFloat = 6, lineWidth: CGFloat = 2) -> some View {
        modifier(InkStampFrame(ink: ink, cornerRadius: cornerRadius, lineWidth: lineWidth))
    }
}

/// Decision 256: a goal met, checked off in the middle of the map: a
/// check and the goal's title that pop in, bump once (`confirm`) and go
/// after a few seconds. With Reduce Motion it only fades. VoiceOver hears
/// it. Takes no touches.
struct GoalMetCheck: View {
    let pulse: GoalPulse?
    let language: DisplayLanguage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: GoalPulse?

    var body: some View {
        // Read here: the animator's closure runs off the main actor.
        let reduceMotion = self.reduceMotion
        ZStack {
            if let shown {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(Theme.onPrimary, Theme.success)
                    Text(verbatim: shown.text(in: language))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(2)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Theme.panel, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.success, lineWidth: 2))
                .phaseAnimator([false, true], trigger: shown.serial) { chip, isBumped in
                    chip.scaleEffect(isBumped && !reduceMotion ? 1.04 : 1)
                } animation: { _ in MotionRule.confirm.animation }
                .padding(.horizontal, 24)
                .transition(.pop(reduceMotion: reduceMotion))
                .id(shown.serial)
                .accessibilityIdentifier("feedback.goalMet")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .onChange(of: pulse) { _, pulse in
            guard let pulse else { return }
            shown = pulse
            AccessibilityNotification.Announcement(pulse.text(in: language)).post()
        }
        .task(id: shown?.serial) {
            guard let serial = shown?.serial else { return }
            try? await Task.sleep(for: .seconds(GoalPulse.shownSeconds))
            guard !Task.isCancelled, shown?.serial == serial else { return }
            shown = nil
        }
    }
}

/// Decision 256: the towns that grew a step at midnight, each a warm
/// yellow ring with a navy edge that spreads and fades over its station
/// (`builtRing`); with Reduce Motion the ring only fades where it is.
/// Silent: towns grow too often for a sound. Takes no touches.
/// Decision 1239: only the towns in view get a ring, and no more than
/// ``MapRenderGuard/markLimit`` of them (a large company's towns grow by
/// the dozen each midnight, most of them off the screen).
struct TownGrowthRings: View {
    let pulse: TownGrowthPulse?
    let camera: PlanCamera
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: TownGrowthPulse?
    @State private var phase = 0.0

    var body: some View {
        ZStack {
            if let shown {
                let places = shown.locations.map { camera.screenPoint(of: $0) }
                let window = ScreenFrame(x: 0, y: 0, width: camera.viewport.width, height: camera.viewport.height)
                // 51: half the ring at its widest, and its edge.
                ForEach(MapRenderGuard.shownMarks(places, in: window, reach: 51), id: \.self) { index in
                    let at = places[index]
                    let size = reduceMotion ? 64 : 24 + 72 * phase
                    ZStack {
                        Circle().stroke(Theme.onAccent, lineWidth: 6)
                        Circle().stroke(Theme.accent, lineWidth: 3)
                    }
                    .frame(width: size, height: size)
                    .opacity(1 - phase)
                    .position(x: at.x, y: at.y)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: pulse) { _, pulse in
            guard let pulse else { return }
            shown = pulse
            phase = 0
            Task { @MainActor in
                // A frame at the start first, so the change animates.
                try? await Task.sleep(for: .milliseconds(16))
                withAnimation(MotionRule.builtRing.running(reduceMotion: reduceMotion)?.animation) { phase = 1 }
            }
        }
    }
}

/// The places a lesson's first steps look for and lay track to
/// (``GameSession/tutorialPlaceMarks``): a dashed ring as far as a station
/// there would reach, and its number in a filled badge at the middle, so
/// the towns stand out from the map's other blocks (AI tester round 1,
/// 2026-11-23). Still, never looping (motion skill §3); at least 44 points
/// across when zoomed far out, so a ring stays visible. Takes no touches.
/// Decision 1239: a ring larger than the view is drawn as its arcs in
/// view (``MapRingArcs``), its number where it was.
struct TutorialPlaceMarks: View {
    let marks: [TutorialPlaceMark]
    let camera: PlanCamera

    var body: some View {
        let window = ScreenFrame(x: 0, y: 0, width: camera.viewport.width, height: camera.viewport.height)
        ZStack {
            ForEach(marks, id: \.number) { mark in
                let at = camera.screenPoint(of: mark.location)
                let size = max(44, 2 * Double(mark.radius) * camera.pointsPerUnit)
                let whole = MapRenderGuard.drawsRingWhole(diameter: size, in: window)
                if !whole {
                    MapRingArcs(
                        center: at, radius: size / 2, fill: Theme.accent.opacity(0.12), edge: Theme.accent,
                        style: StrokeStyle(lineWidth: 3, dash: [8, 6])
                    )
                }
                ZStack {
                    if whole {
                        Circle()
                            .fill(Theme.accent.opacity(0.12))
                        Circle()
                            .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
                    }
                    Text(verbatim: "\(mark.number)")
                        .font(.headline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.onAccent)
                        .frame(minWidth: 30, minHeight: 30)
                        .background(Theme.accent, in: Circle())
                        .overlay(Circle().stroke(Theme.onAccent, lineWidth: 2))
                }
                .frame(width: whole ? size : 44, height: whole ? size : 44)
                .position(x: at.x, y: at.y)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Decision 1239: a ring over the map that is larger than the view (a
/// station's reach is 6,400 points across at the closest zoom), drawn in a
/// canvas as large as the map's view: its fill, and of its edge only the
/// arcs in view (``MapRenderGuard/ringRuns(center:radius:in:margin:period:)``),
/// with the dashes where the whole ring's would be. As a circle view it
/// was as large as the ring, whatever the screen showed of it. A ring the
/// view can hold whole (``MapRenderGuard/drawsRingWhole(diameter:in:)``)
/// stays the circle view it was. Takes the size it is offered, the map's;
/// `center` is in that. Takes no touches.
struct MapRingArcs: View {
    let center: ScreenPoint
    let radius: Double
    let fill: Color
    let edge: Color
    let style: StrokeStyle
    /// How far inside the ring its edge's middle runs: half the edge's
    /// width for a ring whose edge was drawn inside it.
    var edgeInset = 0.0

    var body: some View {
        let center = center, radius = radius, fill = fill, edge = edge, style = style, edgeInset = edgeInset
        return Canvas { context, size in
            let view = CGRect(origin: .zero, size: size)
            context.clip(to: Path(view))
            let disc = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: disc), with: .color(fill))
            let window = ScreenFrame(x: 0, y: 0, width: size.width, height: size.height)
            let arcs = MapRenderGuard.ringRuns(
                center: center, radius: radius - edgeInset, in: window, margin: 12,
                period: MapRenderGuard.dashPeriod(style.dash.map { Double($0) })
            )
            guard let arcs else {
                context.stroke(Path(ellipseIn: disc.insetBy(dx: edgeInset, dy: edgeInset)), with: .color(edge), style: style)
                return
            }
            for arc in arcs {
                var path = Path()
                path.move(to: CGPoint(x: arc.points[0].x, y: arc.points[0].y))
                for point in arc.points.dropFirst() { path.addLine(to: CGPoint(x: point.x, y: point.y)) }
                var cut = style
                cut.dashPhase = arc.phase
                context.stroke(path, with: .color(edge), style: cut)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
