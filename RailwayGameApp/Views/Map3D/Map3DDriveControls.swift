import Foundation
import GameCore
import GamePresentation
import SwiftUI

/// Decision 403: at the top of the 3D map while it follows a train: the
/// line, the way it runs, the next stop (or the one it stands at), how far
/// it is and how late the train runs.
struct Map3DDriverStrip: View {
    let hud: Map3DDriverHUD
    let world: GameWorld

    var body: some View {
        let language = DisplayLanguage.app
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if let line = hud.line {
                        LineCodeBadge(code: LineBadge.codes(for: world.lines)[line] ?? "",
                                      color: Palette.lineColor(line, custom: world.line(id: line)?.color), size: .small)
                    }
                    if let route = hud.routeText ?? hud.lineName {
                        Text(verbatim: route)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }
                }
                if let name = hud.placeName {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        if let label = hud.placeLabel(in: language) {
                            Text(verbatim: label)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Text(verbatim: name)
                            .font(.headline.weight(.heavy))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                if let lateness = hud.lateness {
                    Text(verbatim: Map3DDriverHUD.latenessText(lateness, in: language))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(lateness > 0 ? Theme.warning : Theme.success)
                }
                if let distance = hud.distanceText {
                    Text(verbatim: distance)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                }
            }
            .monospacedDigit()
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: 420)
        .glassBackground(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("map3D.driver.strip")
        .hudFrameMark("map3D.driver.strip")
    }
}

/// Decision 403: the followed train's speed, the curve limit it keeps to
/// now (a red ring) and the next one ahead (an amber ring, with how far).
struct Map3DSpeedCard: View {
    let hud: Map3DDriverHUD

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: "\(hud.speed)")
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(Theme.textPrimary)
                Text(verbatim: "km/h")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Theme.textSecondary)
            }
            if let here = hud.limitHere {
                Map3DLimitSign(speed: here, ring: Theme.error, size: 34)
            }
            if let ahead = hud.limitAhead {
                VStack(spacing: 1) {
                    Map3DLimitSign(speed: ahead.speed, ring: Theme.warning, size: 26)
                    Text(verbatim: Map3DDriverHUD.distanceText(ahead.metres))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                }
            }
        }
        .monospacedDigit()
        .fixedSize()
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .glassBackground(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: hud.speedLabel(in: DisplayLanguage.app)))
        .accessibilityIdentifier("map3D.driver.speed")
        .hudFrameMark("map3D.driver.speed")
    }
}

/// A round speed sign: the limit on the panel's colour inside a ring.
private struct Map3DLimitSign: View {
    let speed: Int64
    let ring: Color
    let size: CGFloat

    var body: some View {
        Text(verbatim: "\(speed)")
            .font(.system(size: size * 0.36, weight: .heavy))
            .foregroundStyle(Theme.textPrimary)
            .minimumScaleFactor(0.6)
            .frame(width: size, height: size)
            .background(Theme.panel, in: Circle())
            .overlay(Circle().strokeBorder(ring, lineWidth: size * 0.12))
    }
}

/// Decision 1903: what ``Map3DSpeedCard`` shows, at the leading end of the
/// follow bar where the bar has room for it (``MapStageHUD/joinsSpeedToBar``):
/// the speed over the limits, in the room of the widest they get, so that a
/// limit coming or going moves nothing beside it.
struct Map3DSpeedGauge: View {
    let hud: Map3DDriverHUD

    var body: some View {
        ZStack {
            content(speed: 888, here: 888, ahead: .init(speed: 888, metres: 2_800))
                .hidden()
            content(speed: hud.speed, here: hud.limitHere, ahead: hud.limitAhead)
        }
        .monospacedDigit()
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: hud.speedLabel(in: DisplayLanguage.app)))
        .accessibilityIdentifier("map3D.driver.speed")
    }

    private func content(speed: Int64, here: Int64?, ahead: Map3DDriverHUD.LimitAhead?) -> some View {
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: "\(speed)")
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(Theme.textPrimary)
                Text(verbatim: "km/h")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Theme.textSecondary)
            }
            if here != nil || ahead != nil {
                HStack(spacing: 5) {
                    if let here {
                        Map3DLimitSign(speed: here, ring: Theme.error, size: 26)
                    }
                    if let ahead {
                        HStack(spacing: 3) {
                            Map3DLimitSign(speed: ahead.speed, ring: Theme.warning, size: 22)
                            Text(verbatim: Map3DDriverHUD.distanceText(ahead.metres))
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Theme.textPrimary)
                        }
                    }
                }
            }
        }
    }
}

/// Decision 704: while the player drives by hand, what is read now and
/// then, at the top where the follow strip was (over the sky, not the
/// track): giving the handle back, the way, the stop driven to with how
/// far its stopping point is, and whether the run is on time; under it,
/// only when the brake is due, one line that says so.
///
/// Decision 1238 (`MAP3D-DRIVE-MENU-FPS-REBUILD`): per-frame driving figures,
/// alerts and haptics live in dedicated child views while the view `Menu` is
/// isolated in an `Equatable` leaf view so neither FPS updates nor live speed
/// / distance ticks recreate an open Liquid Glass menu.
struct Map3DDriveHeading: View {
    let session: GameSession
    /// Decision 704 (later): where the train is followed from, chosen
    /// here while the follow bar is away.
    @Binding var view: Map3DFollow.View
    let takePhoto: () -> Void

    var body: some View {
        let language = session.language
        let phase = session.manualDrivePhase ?? .waiting
        if phase != .over {
            let stationOffered = Map3DFollow.stationViewIsOffered(
                remainingMetres: session.followedTrain.flatMap { session.map3DWorld.map3DMetresToLookoutStop(of: $0.id) }
            )
            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 6) {
                    Button {
                        // Decision 1915: a trip challenge asks first.
                        session.leaveManualDrive()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.heavy))
                            .frame(width: 26, height: 26)
                            .background(Theme.chip, in: Circle())
                            .foregroundStyle(Theme.textPrimary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: ManualDrive.endText(in: language)))
                    .accessibilityIdentifier("map3D.drive.end")
                    if session.manualDriveChallenge?.isRunning == true {
                        ManualDriveChallengeFigures(session: session, language: language)
                    } else {
                        Map3DDriveFigures(session: session, language: language)
                    }
                    Map3DDriveViewMenu(
                        session: session,
                        language: language,
                        stationOffered: stationOffered,
                        offersChallenge: session.manualDriveChallenge == nil,
                        selectedView: view,
                        setView: { view = $0 },
                        takePhoto: takePhoto
                    )
                    .equatable()
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 4)
                .frame(minWidth: 260, maxWidth: 400)
                .glassBackground(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .hudFrameMark("map3D.drive.card")
                .background { Map3DDriveFeedback(session: session) }
                Map3DDriveAlerts(session: session, language: language)
                ManualDriveChallengeEntry(session: session, language: language)
            }
            .onAppear { session.setManualDriveProtection(true) }
            .onChange(of: session.manualDrivePhase) { _, nextPhase in
                if nextPhase != .over { session.setManualDriveProtection(true) }
            }
        }
    }
}

/// Decision 1238 (`MAP3D-DRIVE-MENU-FPS-REBUILD`): isolated `Equatable` leaf
/// view for the manual-drive top-bar `Menu`. Comparing only the value inputs
/// that affect menu items keeps an open Liquid Glass menu completely stable
/// across FPS ticks and per-metre driving updates.
private struct Map3DDriveViewMenu: View, Equatable {
    let session: GameSession
    let language: DisplayLanguage
    let stationOffered: Bool
    /// Decision 1915: whether a trip challenge can be begun.
    let offersChallenge: Bool
    let selectedView: Map3DFollow.View
    let setView: @MainActor (Map3DFollow.View) -> Void
    let takePhoto: () -> Void
    /// Decision 710: the stopping assist, the player's choice kept.
    @AppStorage(ManualDrive.StopAssist.key) private var assist = ManualDrive.StopAssist.isOnByDefault
    /// Decision 1142: the window view's side, kept between runs.
    @AppStorage(Map3DFollow.WindowSide.storageKey) private var windowSide: Map3DFollow.WindowSide = .left
    /// Decision 1186 (`TRAIN-SIM-3D-CAB`): whether to show the 3D cab interior or clean view.
    @AppStorage(Map3DCabViewMode.storageKey) private var showsCabInterior = Map3DCabViewMode.defaultShowsCabInterior
    /// Decision 1190 (`TRAIN-SIM-CAB-ANNOUNCER`): whether native TTS cabin announcements are active.
    @AppStorage(CabAnnouncerMode.storageKey) private var cabAnnouncerEnabled = CabAnnouncerMode.defaultEnabled

    nonisolated static func == (lhs: Map3DDriveViewMenu, rhs: Map3DDriveViewMenu) -> Bool {
        lhs.session === rhs.session
            && lhs.language == rhs.language
            && lhs.stationOffered == rhs.stationOffered
            && lhs.offersChallenge == rhs.offersChallenge
            && lhs.selectedView == rhs.selectedView
    }

    /// Decision 704 (later): the follow bar's views, horn and photo, one
    /// small button while the player drives, so the bar is not across the
    /// track ahead.
    var body: some View {
        Menu {
            // One row for the two, so the views fit under it on an iPhone
            // on its side.
            ControlGroup {
                Button {
                    session.soundHorn()
                } label: {
                    Label {
                        Text(verbatim: language.text("Horn", "鳴笛"))
                    } icon: {
                        Image(systemName: Map3DFollowBar.hornSymbol)
                    }
                }
                .accessibilityIdentifier("map3D.drive.horn")
                Button(action: takePhoto) {
                    Label {
                        Text(verbatim: language.text("Take Photo", "拍照"))
                    } icon: {
                        Image(systemName: "camera.fill")
                    }
                }
                .accessibilityIdentifier("map3D.drive.photo")
            }
            if offersChallenge {
                Button {
                    session.openManualDriveChallenges()
                } label: {
                    Label {
                        Text(verbatim: ManualDriveChallengeUIState.title(in: language))
                    } icon: {
                        Image(systemName: "flag.checkered")
                    }
                }
                .accessibilityIdentifier("map3D.drive.challenge")
            }
            // Decision 710: the stopping assist, on or off; above the views,
            // which a phone held sideways scrolls.
            Section {
                Toggle(isOn: $assist) {
                    Text(verbatim: ManualDrive.StopAssist.title(in: language))
                    Text(verbatim: ManualDrive.StopAssist.hint(in: language))
                }
                .accessibilityIdentifier("map3D.drive.assist")
            }
            ForEach(Map3DFollow.View.allCases, id: \.self) { option in
                Button {
                    UITestTrace.action("map3D.drive.view.\(option.rawValue) (was \(selectedView.rawValue))")
                    setView(option)
                } label: {
                    if selectedView == option {
                        Label {
                            Text(verbatim: option == .window ? windowSide.text(in: language) : option.text(in: language))
                        } icon: {
                            Image(systemName: "checkmark")
                        }
                    } else {
                        Text(verbatim: option.text(in: language))
                    }
                }
                .disabled(option == .station && !stationOffered && selectedView != option)
                .accessibilityIdentifier("map3D.drive.view.\(option.rawValue)")
                // Decision 1142: the other side's window, under the window view.
                if option == .window, selectedView == .window {
                    Button {
                        windowSide = windowSide.other
                    } label: {
                        Label {
                            Text(verbatim: windowSide.switchText(in: language))
                        } icon: {
                            Image(systemName: "arrow.left.arrow.right")
                        }
                    }
                    .accessibilityIdentifier("map3D.drive.view.windowSide")
                }
                // Decision 1186: show/hide 3D cab interior ("顯示駕駛台／純淨視野").
                if option == .cab, selectedView == .cab {
                    Toggle(isOn: $showsCabInterior) {
                        Label {
                            Text(verbatim: Map3DCabViewMode.toggleTitle(in: language))
                        } icon: {
                            Image(systemName: showsCabInterior ? "tram.fill" : "viewfinder")
                        }
                    }
                    .accessibilityIdentifier("map3D.drive.view.cabInterior")
                }
            }
            // Decision 1190: quick mute toggle for cabin announcements during manual driving.
            if CabAnnouncerMode.allows(view: selectedView) {
                Section {
                    Toggle(isOn: $cabAnnouncerEnabled) {
                        Label {
                            Text(verbatim: CabAnnouncerMode.toggleTitle(in: language))
                        } icon: {
                            Image(systemName: cabAnnouncerEnabled ? "megaphone.fill" : "speaker.slash.fill")
                        }
                    }
                    .accessibilityIdentifier("map3D.drive.view.cabAnnouncer")
                }
            }
        } label: {
            Image(systemName: "eye.fill")
                .font(.caption.weight(.heavy))
                .frame(width: 26, height: 26)
                .background(Theme.chip, in: Circle())
                .foregroundStyle(Theme.textPrimary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(verbatim: language.text("View", "視角")))
        .accessibilityHint(Text(verbatim: language.text("Chooses where to watch the train from; the horn and the photo are here too.",
                                                        "選從哪裡看列車；鳴笛與拍照也在這裡。")))
        .accessibilityIdentifier("map3D.drive.view")
        .onChange(of: assist) { _, on in session.setManualDriveAssist(on) }
    }
}

/// Isolated readout of the manual-drive line, destination, lateness and
/// remaining distance so per-frame updates never invalidate ``Map3DDriveViewMenu``.
private struct Map3DDriveFigures: View {
    let session: GameSession
    let language: DisplayLanguage
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let reading = session.manualDriveReading ?? .waiting
        let heading = session.manualDriveHeading
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                if let line = heading?.line {
                    LineCodeBadge(code: LineBadge.codes(for: session.map3DWorld.lines)[line] ?? "",
                                  color: Palette.lineColor(line, custom: session.map3DWorld.line(id: line)?.color), size: .small)
                }
                // Decision 1340: which stop of the shift, from the second on.
                if let number = DriveShiftSummary.stopNumberText(settled: session.driveShiftSummary?.legCount ?? 0, in: language) {
                    Text(verbatim: number)
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(Theme.onPrimary)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Theme.primary, in: Capsule())
                        .fixedSize()
                        .accessibilityIdentifier("map3D.drive.shiftStop")
                }
                if let route = heading?.route {
                    Text(verbatim: route)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if reading.phase == .driving {
                    Text(verbatim: reading.latenessText(in: language))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(reading.lateness > 0 ? Theme.warning : Theme.success)
                        .fixedSize()
                }
            }
            if reading.phase == .waiting {
                Text(verbatim: ManualDrive.waitingText(in: language))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(verbatim: heading?.stop == nil ? ManualDrive.stopLabel(in: language) : ManualDrive.nextLabel(in: language))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize()
                    if let stop = heading?.stop {
                        // Decision 1403: smaller, then (at the largest
                        // sizes) a second line, before the name is cut.
                        Text(verbatim: stop)
                            .font(.headline.weight(.heavy))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                            .minimumScaleFactor(0.75)
                    }
                    Spacer(minLength: 8)
                    if let distance = reading.distanceText(in: language) {
                        Text(verbatim: distance)
                            .font(.headline.weight(.heavy))
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize()
                    }
                }
            }
        }
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label(reading, heading: heading, language: language)))
        .accessibilityIdentifier("map3D.drive.figures")
        .hudFrameMark("map3D.drive.figures")
    }

    /// What VoiceOver reads for the figures: the way first, as the strip.
    private func label(_ reading: ManualDrive.Reading, heading: ManualDrive.Heading?, language: DisplayLanguage) -> String {
        let figures = reading.phase == .waiting ? ManualDrive.waitingText(in: language) : reading.label(in: language, stop: heading?.stop)
        let number = DriveShiftSummary.stopNumberText(settled: session.driveShiftSummary?.legCount ?? 0, in: language)
        return [number, heading?.route, figures].compactMap { $0 }.joined(separator: language.text(", ", "，"))
    }
}

/// Isolated sub-view for the stopping bar, brake-due pill and ATS-P / slip
/// cautions under the manual-drive heading card.
private struct Map3DDriveAlerts: View {
    let session: GameSession
    let language: DisplayLanguage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let reading = session.manualDriveReading ?? .waiting
        let cautions = reading.cautions(in: language)
        let stopBar = reading.stopBar
        let stopAheadText = stopBar == nil ? reading.stopAheadText(in: language) : nil
        let doors = Map3DDriverHUD.DoorPrompt(session.manualDriveDoorSides, in: language)
        let hasAlerts = stopBar != nil || stopAheadText != nil || !cautions.isEmpty || doors != nil
        VStack(spacing: 6) {
            if let bar = stopBar {
                // Decision 710: over the last 200 m, the stopping bar
                // in the line's place.
                Map3DStopBar(bar: bar, assisting: reading.isAssisting, tooFastForAssist: reading.isTooFastForAssist, language: language)
                    .transition(.opacity)
            } else if let text = stopAheadText {
                stopAhead(text)
                    .transition(.opacity)
            }
            if let doors {
                Map3DDoorBadge(prompt: doors)
                    .transition(.opacity)
            }
            if !cautions.isEmpty {
                VStack(spacing: 4) {
                    ForEach(cautions, id: \.self) { caution in
                        cautionBadge(caution)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("map3D.drive.cautions")
                .transition(.opacity)
            }
        }
        .padding(.top, hasAlerts ? 6 : 0)
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: reading.stopAhead)
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: reading.stopBar == nil)
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: cautions)
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: doors)
    }

    /// "Stop ahead 160 m", while the brake is due.
    private func stopAhead(_ text: String) -> some View {
        Label {
            Text(verbatim: text)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
        }
        .font(.subheadline.weight(.heavy))
        .monospacedDigit()
        .foregroundStyle(Theme.onPrimary)
        .padding(.horizontal, 12)
        .frame(minHeight: 30)
        .background(Theme.warning, in: Capsule())
        .accessibilityHidden(true)
        .hudFrameMark("map3D.drive.stopAhead")
    }

    /// Decision 1234: ATS-P warning/intervention or wet-rail wheel slip badge.
    private func cautionBadge(_ caution: Map3DDriverHUD.Caution) -> some View {
        let colours = cautionColours(caution.kind)
        return Label {
            Text(verbatim: caution.text)
        } icon: {
            Image(systemName: caution.symbol)
        }
        .font(.caption.weight(.heavy))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .foregroundStyle(colours.ink)
        .padding(.horizontal, 10)
        .frame(minHeight: 26)
        .background(colours.fill, in: Capsule())
    }

    private func cautionColours(_ kind: Map3DDriverHUD.Caution.Kind) -> (ink: Color, fill: Color) {
        switch kind {
        case .approach: (Theme.onPrimary, Theme.warning)
        case .braking: (Theme.onError, Theme.error)
        case .spin, .slide: (Theme.onAccent, Theme.accent)
        }
    }
}

/// Decision 2503: which side the doors open on at the stop, with an arrow
/// towards it: under the driving card near a stop and while the train waits
/// at one, and on the result card.
private struct Map3DDoorBadge: View {
    let prompt: Map3DDriverHUD.DoorPrompt

    var body: some View {
        HStack(spacing: 5) {
            if let symbol = prompt.leadingSymbol { Image(systemName: symbol) }
            Text(verbatim: prompt.text)
            if let symbol = prompt.trailingSymbol { Image(systemName: symbol) }
        }
        .font(.caption.weight(.heavy))
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .foregroundStyle(Theme.onPrimary)
        .padding(.horizontal, 10)
        .frame(minHeight: 26)
        .background(Theme.primary, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: prompt.text))
        .accessibilityIdentifier("map3D.drive.doorSide")
        .hudFrameMark("map3D.drive.doorSide")
    }
}

/// Isolated invisible view carrying manual-drive haptic feedback triggers so
/// per-frame ``ManualDrive/Reading`` updates stay off ``Map3DDriveHeading``.
private struct Map3DDriveFeedback: View {
    let session: GameSession

    var body: some View {
        let reading = session.manualDriveReading ?? .waiting
        Color.clear
            // Decision 710: coming onto the target is felt, and running
            // past it; the stop itself is the result's (decision 686).
            .sensoryFeedback(trigger: reading.stopBar?.state) { old, new in
                switch ManualDrive.StopBar.feel(from: old, to: new) {
                case .onTarget: .impact(weight: .light)
                case .past: .warning
                case nil: nil
                }
            }
            // The stopping assist taking the brake is felt once, softly:
            // the handle is no longer the player's alone.
            .sensoryFeedback(.impact(flexibility: .soft), trigger: reading.isAssisting) { was, now in !was && now }
            // Decision 1234: wheelspin/wheelslide start and ATS-P intervention start.
            .sensoryFeedback(.impact(weight: .medium), trigger: reading.slip) { old, new in old == nil && new != nil }
            .sensoryFeedback(.warning, trigger: reading.protection?.isBraking ?? false) { old, new in !old && new }
    }
}

/// Decision 686: while the player drives the followed train by hand, the
/// handle; at the stop, the run's marks. Decision 704: nothing over the
/// track ahead: the handle is one lever at the trailing edge with the
/// speed (the largest figure) and its limit beside it, where the thumb
/// and the eye already are; the rest is ``Map3DDriveHeading``, at the top.
struct Map3DDrivePanel: View {
    let session: GameSession
    /// Decision 710: where the player follows the train from, which the
    /// result card's button goes back to.
    let view: Map3DFollow.View
    /// Whether the stopped train is being looked at from beside.
    let looksAtStop: Bool
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The drag on now: where it began and the notch the handle stood on
    /// then (review L19, P3-15: a cancelled drag's is not carried on).
    @State private var dragStart: ManualDrive.Lever.Drag?
    /// Decision 1964: which way the handle goes for power (the settings).
    @AppStorage(ManualDrive.LeverDirectionMode.key) private var directionMode: ManualDrive.LeverDirectionMode = .regional

    var body: some View {
        let language = session.language
        let reading = session.manualDriveReading ?? .waiting
        HStack(alignment: .bottom, spacing: 9) {
            Spacer(minLength: 0)
            if reading.result != nil, session.manualDriveChallenge?.card != nil {
                ManualDriveChallengeArrival(session: session)
                Spacer(minLength: 0)
            } else if let result = reading.result {
                // Decision 1340: its own view, so the shift's checks are
                // not made again with every frame of the handle.
                Map3DDriveResultCard(session: session, text: result.text(in: language, settled: session.manualDriveSettlement),
                                     view: view, looksAtStop: looksAtStop)
                Spacer(minLength: 0)
            } else {
                lever(reading, language: language)
            }
        }
        .sensoryFeedback(trigger: reading.notch) { old, new in
            switch ManualDrive.Lever.detent(from: old, to: new) {
            case .heavy: .impact(weight: .heavy)
            case .step: .selection
            case nil: nil
            }
        }
        .sensoryFeedback(trigger: reading.result) { _, result in
            result.map { $0.outcome == .stopped ? SensoryFeedback.success : SensoryFeedback.error }
        }
    }

    /// The handle's colours at `notch`: power the primary, braking the
    /// warning (the emergency brake the error), neutral plain.
    private func colours(_ notch: ManualDrive.Notch) -> (fill: Color, ink: Color) {
        notch.isEmergency ? (Theme.error, Theme.onError)
            : notch.step > 0 ? (Theme.primary, Theme.onPrimary)
            : notch.step < 0 ? (Theme.warning, Theme.onPrimary) : (Theme.chip, Theme.textPrimary)
    }

    /// The speed, the largest figure on the screen, over its unit and the
    /// way's limit when it has one.
    private func speed(_ reading: ManualDrive.Reading, language: DisplayLanguage) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(verbatim: "\(reading.speed)")
                .font(.largeTitle.weight(.heavy))
                .foregroundStyle(reading.isOverspeed ? Theme.error : Theme.textPrimary)
            Text(verbatim: "km/h")
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 6)
            if let limit = reading.limit {
                Text(verbatim: "\(limit)")
                    .font(.footnote.weight(.heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .minimumScaleFactor(0.6)
                    .frame(width: 44, height: 44)
                    .background(Theme.panel, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.error, lineWidth: 5))
            }
        }
        .monospacedDigit()
        .frame(minWidth: 64, alignment: .trailing)
        .accessibilityElement(children: .ignore)
        // Decision 1944: the limit's sign and the red of going over it too.
        .accessibilityLabel(Text(verbatim: ManualDrive.Reading.speedTitle(in: language)))
        .accessibilityValue(Text(verbatim: reading.speedValue(in: language)))
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityIdentifier("map3D.drive.speed")
    }

    /// Decision 704: the handle as one lever on its glass at the trailing
    /// edge: the speed, then the notch it stands on in large beside the
    /// track, the emergency brake at the track's brake end (decision 1964:
    /// over the notch when that is the top). Dragging along the track moves the
    /// handle a notch at a time from where it stood (``ManualDrive/Lever``)
    /// and letting go leaves it there; a tap above or below the handle
    /// moves it one notch, as the two buttons of decision 686 did (and
    /// they are still the two buttons VoiceOver and Switch Control find).
    private func lever(_ reading: ManualDrive.Reading, language: DisplayLanguage) -> some View {
        let waits = reading.phase != .driving
        let pitch: CGFloat = verticalSizeClass == .compact ? 12 : 18
        let direction = directionMode.resolved(for: session.mapRegion)
        return HStack(alignment: .center, spacing: 8) {
            speed(reading, language: language)
            VStack(spacing: 8) {
                switch direction {
                case .pullForPower:
                    emergencyKey(reading, waits: waits, language: language)
                    Spacer(minLength: 0)
                    notchMark(reading, language: language)
                case .pushForPower:
                    notchMark(reading, language: language)
                    Spacer(minLength: 0)
                    emergencyKey(reading, waits: waits, language: language)
                }
            }
            track(reading, direction: direction, pitch: pitch, waits: waits, language: language)
        }
        .fixedSize()
        // As tall as its track, which does not grow with the text.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(8)
        .padding(.leading, 6)
        .glassBackground(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .opacity(waits ? 0.6 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityHint(Text(verbatim: ManualDrive.leverHint(direction: direction, in: language)))
        .hudFrameMark("map3D.drive.handle")
    }

    /// The notch the handle stands on, in large.
    private func notchMark(_ reading: ManualDrive.Reading, language: DisplayLanguage) -> some View {
        let ink = colours(reading.notch)
        return Text(verbatim: reading.notch.mark)
            .font(.title2.weight(.heavy))
            .foregroundStyle(ink.ink)
            .frame(minWidth: 52, minHeight: 44)
            .background(ink.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityLabel(Text(verbatim: reading.notch.label(in: language)))
            .accessibilityIdentifier("map3D.drive.notch")
    }

    /// The emergency brake's own key.
    private func emergencyKey(_ reading: ManualDrive.Reading, waits: Bool, language: DisplayLanguage) -> some View {
        Button {
            session.setManualDriveNotch(.emergency)
        } label: {
            Text(verbatim: ManualDrive.Notch.emergency.mark)
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(Theme.onError)
                .frame(minWidth: 52, minHeight: 44)
                .background(Theme.error, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(waits || reading.notch.isEmergency)
        .accessibilityLabel(Text(verbatim: ManualDrive.emergencyText(in: language)))
        .accessibilityIdentifier("map3D.drive.emergency")
    }

    /// The lever's track: a tick a notch between full power and the last
    /// brake notch (the emergency brake one notch further, where the
    /// handle turns red), the handle on the one it stands on. Decision
    /// 1964: full power is at the bottom or at the top, by `direction`.
    private func track(_ reading: ManualDrive.Reading, direction: ManualDrive.LeverDirection, pitch: CGFloat, waits: Bool,
                       language: DisplayLanguage) -> some View {
        let notches = ManualDrive.Lever.ticks(direction: direction)
        let height = pitch * CGFloat(notches.count)
        let steps = CGFloat(ManualDrive.Notch.all.count - 1)
        let centre = pitch / 2 + CGFloat(ManualDrive.Lever.tick(of: reading.notch, direction: direction)) * pitch
        // Review L19 (P2-2): the two halves meet at the handle's middle,
        // wherever it stands, so a tap on either side of it is always
        // towards that side's end. (Kept 44 points from each
        // end, the split left the handle behind at the ends: a tap just
        // above it on B7 was the brake's, and went into the emergency
        // brake.)
        let split = min(max(centre, 0), height)
        return ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Theme.chip)
            VStack(spacing: 0) {
                ForEach(notches, id: \.self) { notch in
                    tick(notch)
                        .frame(height: pitch)
                }
            }
            .accessibilityHidden(true)
            VStack(spacing: 0) {
                switch direction {
                case .pullForPower:
                    brakeHalf(reading, waits: waits, language: language)
                        .frame(height: split)
                    powerHalf(reading, waits: waits, language: language)
                        .frame(height: height - split)
                case .pushForPower:
                    powerHalf(reading, waits: waits, language: language)
                        .frame(height: split)
                    brakeHalf(reading, waits: waits, language: language)
                        .frame(height: height - split)
                }
            }
            Capsule()
                .fill(reading.notch.isEmergency ? Theme.error : Theme.textPrimary)
                .frame(width: 36, height: max(pitch + 6, 18))
                .overlay {
                    HStack(spacing: 4) {
                        ForEach(0..<3, id: \.self) { _ in
                            Capsule()
                                .fill(Theme.panel)
                                .frame(width: 2, height: 8)
                        }
                    }
                }
                // Over the ticks, clear of their marks.
                .offset(x: 12, y: centre - max(pitch + 6, 18) / 2)
                .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: reading.notch)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .frame(width: 64, height: height)
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 6)
                .onChanged { drag in
                    guard !waits else { return }
                    let start = ManualDrive.Lever.Drag.began(atX: Double(drag.startLocation.x), y: Double(drag.startLocation.y),
                                                             on: reading.notch, held: dragStart)
                    if dragStart != start { dragStart = start }
                    let notch = ManualDrive.Lever.notch(from: start.notch, dragged: Double(drag.translation.height / (pitch * steps)),
                                                        direction: direction)
                    if notch != reading.notch { session.setManualDriveNotch(notch) }
                }
                .onEnded { _ in dragStart = nil }
        )
        .hudFrameMark("map3D.drive.track")
    }

    /// One notch's tick: its mark at the ends, neutral and the middle of
    /// the brake; a short line at the others.
    private func tick(_ notch: ManualDrive.Notch) -> some View {
        let named = notch == .fullPower || notch == .neutral || notch == .fullBrake || notch.step == -4
        let colour = notch.step > 0 ? Theme.primary : notch.step < 0 ? Theme.warning : Theme.textPrimary
        return HStack(spacing: 3) {
            Text(verbatim: named ? notch.mark : "")
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 18, alignment: .trailing)
            Capsule()
                .fill(colour)
                .frame(width: notch == .neutral ? 20 : (named ? 16 : 9), height: notch == .neutral ? 4 : 2)
            Spacer(minLength: 0)
        }
        .padding(.leading, 4)
    }

    /// The track on the handle's power side.
    private func powerHalf(_ reading: ManualDrive.Reading, waits: Bool, language: DisplayLanguage) -> some View {
        half(ManualDrive.powerText(in: language), identifier: "map3D.drive.power", towardsPower: true)
            .disabled(waits || reading.notch == .fullPower)
    }

    /// The track on its brake side. A tap never goes into the emergency
    /// brake: that is its own key, or a drag past the last notch.
    private func brakeHalf(_ reading: ManualDrive.Reading, waits: Bool, language: DisplayLanguage) -> some View {
        half(ManualDrive.brakeText(in: language), identifier: "map3D.drive.brake", towardsPower: false)
            .disabled(waits || reading.notch == .fullBrake || reading.notch == .emergency)
    }

    /// The track above the handle, or below it: a step towards power or
    /// the brake at each tap.
    private func half(_ title: String, identifier: String, towardsPower: Bool) -> some View {
        Button {
            session.moveManualDriveNotch(towardsPower: towardsPower)
        } label: {
            Color.clear
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityIdentifier(identifier)
    }

}

/// Decision 686's result card at a stop; decision 1340 (the app's side of
/// decision 1313): while the shift can go on, the button to drive to the
/// next stop and the shift so far; once a shift of more than one stop
/// ends, its report (``DriveShiftSummary/report(in:)``) with driving again
/// and going back. Decision 1348: stacks figures over actions on narrow
/// phones or at large type sizes (no `ForEach`, CRASH101), keeping a
/// vertical scroll fallback where height is tight.
private struct Map3DDriveResultCard: View {
    let session: GameSession
    let text: ManualDrive.ResultText
    let view: Map3DFollow.View
    let looksAtStop: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let language = session.language
        let shift = session.driveShiftSummary
        let canContinue = session.canContinueManualDrive
        let report = !canContinue && (shift?.legCount ?? 0) > 1 ? shift?.report(in: language) : nil
        let progress = (shift?.legCount ?? 0) > 1 ? shift?.progressText(in: language) : nil
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 14) {
                scrollableFigures(report: report, progress: progress, language: language)
                    .frame(minWidth: 220, alignment: .leading)
                VStack(spacing: 6) {
                    resultActions(canContinue: canContinue, hasReport: report != nil, language: language)
                }
                .fixedSize()
            }
            VStack(alignment: .leading, spacing: 10) {
                scrollableFigures(report: report, progress: progress, language: language)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        resultActions(canContinue: canContinue, hasReport: report != nil, language: language)
                    }
                    VStack(spacing: 6) {
                        resultActions(canContinue: canContinue, hasReport: report != nil, language: language)
                    }
                }
            }
        }
        .monospacedDigit()
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: 520)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .glassBackground(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("map3D.drive.result")
        .hudFrameMark("map3D.drive.result")
    }

    private func scrollableFigures(report: DriveShiftSummary.ReportText?, progress: String?,
                                   language: DisplayLanguage) -> some View {
        let doors = Map3DDriverHUD.DoorPrompt(session.manualDriveDoorSides, in: language)
        return ViewThatFits(in: .vertical) {
            Map3DDriveResultFigures(text: text, report: report, progress: progress, doors: doors, language: language)
            ScrollView(.vertical) {
                Map3DDriveResultFigures(text: text, report: report, progress: progress, doors: doors, language: language)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// Static action buttons written out (no `ForEach`): measured inside a
    /// `ViewThatFits` (CRASH101).
    @ViewBuilder
    private func resultActions(canContinue: Bool, hasReport: Bool, language: DisplayLanguage) -> some View {
        if canContinue {
            actionButton(language.text("Next Stop", "續駛下一站"), symbol: "forward.end.fill", primary: true,
                         identifier: "map3D.drive.continue") {
                _ = session.continueManualDrive()
            }
            .accessibilityHint(Text(verbatim: language.text("Drives on to the next stop with the same settings.",
                                                            "用同樣的設定繼續開往下一站。")))
        } else if hasReport, session.canManualDrive {
            // Decision 1340: a new shift from the train's next
            // departure, with the assist as the player keeps it.
            actionButton(language.text("Drive Again", "重新駕駛"), symbol: "arrow.counterclockwise", primary: false,
                         identifier: "map3D.drive.again") {
                let assist = UserDefaults.standard.object(forKey: ManualDrive.StopAssist.key) as? Bool
                    ?? ManualDrive.StopAssist.isOnByDefault
                session.endManualDrive()
                session.startManualDrive(assist: assist)
            }
            .accessibilityHint(Text(verbatim: language.text("Starts a new shift from this train's next departure.",
                                                            "從這班車的下一次發車開始新的一班。")))
        }
        actionButton(backText(language: language), symbol: nil, primary: !canContinue, identifier: "map3D.drive.done") {
            session.endManualDrive()
        }
    }

    private func backText(language: DisplayLanguage) -> String {
        let looking = looksAtStop && ManualDrive.StopLook.turns(for: session.manualDriveReading?.result, reduceMotion: reduceMotion)
        return ManualDrive.StopLook.backText(chosen: view, looking: looking, in: language)
    }

    private func actionButton(_ title: String, symbol: String?, primary: Bool, identifier: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol) }
                Text(verbatim: title)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.8)
            }
            .font(.subheadline.weight(.bold))
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(primary ? Theme.primary : Theme.chip, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .foregroundStyle(primary ? Theme.onPrimary : Theme.textPrimary)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

/// The result card's words: the stop's grade and lines, the shift so far
/// under them; or, once a shift ends, its report with the last stop's
/// title over it. Written out (no `ForEach`): it is measured in a
/// `ViewThatFits` (CRASH101).
private struct Map3DDriveResultFigures: View {
    let text: ManualDrive.ResultText
    let report: DriveShiftSummary.ReportText?
    let progress: String?
    let doors: Map3DDriverHUD.DoorPrompt?
    let language: DisplayLanguage

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            if let report {
                if let grade = report.grade {
                    gradeBlock(grade, caption: nil)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: report.title)
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    line(report.summary, bold: true)
                    if let grades = report.grades { line(grades, bold: false) }
                    if let stopping = report.stopping { line(stopping, bold: false) }
                    if let timing = report.timing { line(timing, bold: false) }
                    Text(verbatim: text.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let doors {
                        Map3DDoorBadge(prompt: doors)
                            .padding(.top, 2)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("map3D.drive.shiftReport")
            } else {
                if let grade = text.grade, let total = text.total {
                    gradeBlock(grade, caption: ManualDrive.marksText(total, in: language))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: text.title)
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !text.lines.isEmpty {
                        Text(verbatim: text.lines.joined(separator: "\n"))
                            .font(.subheadline)
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let progress {
                        Text(verbatim: progress)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("map3D.drive.shiftProgress")
                    }
                    if let doors {
                        Map3DDoorBadge(prompt: doors)
                            .padding(.top, 2)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func gradeBlock(_ grade: String, caption: String?) -> some View {
        VStack(spacing: 0) {
            Text(verbatim: grade)
                .font(.largeTitle.weight(.heavy))
                .foregroundStyle(Theme.textPrimary)
            if let caption {
                Text(verbatim: caption)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    private func line(_ text: String, bold: Bool) -> some View {
        Text(verbatim: text)
            .font(bold ? .subheadline.weight(.bold) : .subheadline)
            .foregroundStyle(Theme.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Decision 403: a line under the strip near a stop ("Next stop Taoyuan,
/// 640 m") and for a moment after it stands there ("On time").
struct Map3DDriverPrompt: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Theme.textPrimary)
            .monospacedDigit()
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .glassBackground(in: Capsule())
            .accessibilityIdentifier("map3D.driver.prompt")
    }
}
