import Foundation
import GameCore
import GamePresentation
import SwiftUI
import UIKit

/// Decision 1260: the hairline round a 3D follow bar's glass, in
/// ``AlongTheme``'s `borderSubtle`, as the 2D map's follow bar has it.
private struct Map3DFollowBarHairline: View {
    @Environment(\.alongTheme) private var theme

    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(theme.colors.borderSubtle, lineWidth: theme.dimens.hairlineWidth)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Decision 2584: a sightseeing train's welcome, over its follow bar for a
/// few seconds after it leaves its first station.
struct Map3DTourGreeting: View {
    let greeting: TourTrainGreeting
    let session: GameSession

    var body: some View {
        Text(verbatim: greeting.text(in: session.language))
            .font(.subheadline)
            .foregroundStyle(Theme.textPrimary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassBackground(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .allowsHitTesting(false)
            .accessibilityIdentifier("map3D.tourGreeting")
            .task(id: greeting) {
                try? await Task.sleep(for: .seconds(TourTrainAnnouncements.captionSeconds))
                if !Task.isCancelled { session.clearTourTrainGreeting() }
            }
    }
}

/// Decision 1903: the card all five follow bars stand in, so their corners
/// and margins are the same.
private struct Map3DFollowBarCard: ViewModifier {
    let identifier: String
    let language: DisplayLanguage

    func body(content: Content) -> some View {
        content
            // Decision 337: a long name gives way on a narrow phone, the
            // buttons never.
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.vertical, 2)
            // Behind, not round it: the camera's menu then opens from its
            // button (decision 643).
            .background {
                Color.clear.glassBackground(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .overlay { Map3DFollowBarHairline() }
            .accessibilityElement(children: .contain)
            .hudFrameMark(identifier)
            .accessibilityHint(Text(verbatim: language.text("Pinch to move closer or farther.", "兩指縮放，拉近或拉遠。")))
    }
}

/// Decision 1903: the follow bar's camera. A tap takes the photo; held, it
/// also offers the photo mode, whose own button is put away while a train is
/// followed. Equatable, so that an open menu is not made again each time the
/// train moves (decision 1238).
private struct Map3DFollowPhotoButton: View, Equatable {
    let language: DisplayLanguage
    let takePhoto: () -> Void
    let openPhotoMode: () -> Void
    @Environment(\.alongTheme) private var theme

    nonisolated static func == (lhs: Map3DFollowPhotoButton, rhs: Map3DFollowPhotoButton) -> Bool {
        lhs.language == rhs.language
    }

    var body: some View {
        Menu {
            Button(action: takePhoto) {
                Label {
                    Text(verbatim: language.text("Take Photo", "拍照"))
                } icon: {
                    Image(systemName: "camera.fill")
                }
            }
            Button(action: openPhotoMode) {
                Label {
                    Text(verbatim: language.text("Photo Mode", "拍照模式"))
                } icon: {
                    Image(systemName: "camera.viewfinder")
                }
            }
            .accessibilityIdentifier("map3D.follow.photoMode")
        } label: {
            Image(systemName: "camera.fill")
                .font(.caption.weight(.heavy))
                .frame(width: 26, height: 26)
                .background(theme.colors.surfaceChip, in: Circle())
                .foregroundStyle(theme.colors.textPrimary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        } primaryAction: {
            takePhoto()
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: language.text("Take Photo", "拍照")))
        .accessibilityHint(Text(verbatim: language.text("Saves the 3D view as a picture to share. Hold for Photo Mode.", "把現在的 3D 畫面存成照片，可以分享。按住可開啟拍照模式。")))
        .accessibilityIdentifier("map3D.follow.photo")
    }
}

/// Decision 1903: a choice's look. Not the plain style, which fades a
/// button that cannot be chosen until its words are lost in the glass.
private struct Map3DFollowChoiceStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// One of ``Map3DFollowBar``'s places to follow the train from. Decision
/// 1260: the chosen one in ``AlongTheme``'s `accentTeal`, the colour of
/// what is chosen.
private struct Map3DFollowChoice: View {
    let option: Map3DFollow.View
    @Binding var selection: Map3DFollow.View
    let language: DisplayLanguage
    /// Decision 578: why it cannot be chosen now, if it cannot.
    var unavailable: String?
    /// Decision 585 PR-4 (FERRYFOLLOW): a boat's names (駕駛台, 船艙窗).
    var ferry = false
    /// Decision 702 (FOLLOW-AIR): an aircraft's names (機艙窗).
    var aircraft = false
    /// Decision 831: Santa's sleigh's hints.
    var santa = false
    /// Decision 1142 (FOLLOW-WINDOW-SIDE): a train's window side; tapping
    /// the chosen window button again turns to the other side.
    var windowSide: Binding<Map3DFollow.WindowSide>?
    /// Decision 2258: the seat picked in the train, whose window is then the
    /// one shown and turned: to the seat across the aisle.
    var seat: SeatSide?
    /// Decision 1944: a train's bar, whose Cab button tapped in the cab goes
    /// back out of it (decision 1890), and says so.
    var leavesCab = false
    @Environment(\.alongTheme) private var theme

    struct SeatSide: Sendable {
        let side: Map3DFollow.WindowSide
        let turn: @MainActor @Sendable () -> Void
    }

    /// The seat this button shows and turns, when it is the chosen window
    /// view of a train.
    private var shownSeat: SeatSide? {
        option == .window && selection == .window ? seat : nil
    }

    /// The window side this button shows and turns, when it is the chosen
    /// window view of a train.
    private var side: Binding<Map3DFollow.WindowSide>? {
        option == .window && selection == .window ? windowSide : nil
    }

    var body: some View {
        let blocked = unavailable != nil && selection != option
        let shownSide = shownSeat?.side ?? side?.wrappedValue
        Button {
            // Decision 578 (FOLLOWVIEW-2): a screenshot run once kept 後方
            // after its tap on 車窗; the UI test trace says whether the
            // action ran, if it happens again.
            UITestTrace.action("map3D.follow.\(option.rawValue) (was \(selection.rawValue))")
            if let shownSeat {
                shownSeat.turn()
            } else if let side {
                side.wrappedValue = side.wrappedValue.other
            } else {
                selection = option
            }
        } label: {
            Text(verbatim: shownSide.map { $0.text(in: language) }
                 ?? (aircraft ? option.aircraftText(in: language) : ferry ? option.ferryText(in: language) : option.text(in: language)))
                .font(.caption.weight(.bold))
                .fixedSize()
                .padding(.horizontal, 8)
                .frame(minHeight: 26)
                .background(selection == option ? theme.colors.accentTeal : theme.colors.surfaceChip, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .foregroundStyle(selection == option ? theme.colors.onAccentTeal : blocked ? theme.colors.textSecondary : theme.colors.textPrimary)
                // Decision 1903: one that cannot be chosen now is told by a
                // dashed edge, its words as clear as the rest (WCAG AA on
                // the chip, 6.4:1 light and 8.8:1 dark), not by fading.
                .overlay {
                    if blocked {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(theme.colors.textSecondary, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                    }
                }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(Map3DFollowChoiceStyle())
        .disabled(blocked)
        .accessibilityHint(Text(verbatim: unavailable ?? shownSide.map { $0.hint(in: language) } ?? (santa ? SantaFlight.hint(option, in: language) : aircraft ? option.aircraftHint(in: language)
                                                          : ferry ? option.ferryHint(in: language)
                                                          : leavesCab ? option.followBarHint(selection: selection, in: language)
                                                          : option.hint(in: language))))
        .accessibilityAddTraits(selection == option ? .isSelected : [])
        .accessibilityIdentifier("map3D.follow.\(option.rawValue)")
    }
}

/// Decision 1966: takes the cab view down to the rails and back up; on, in
/// the colour of what is chosen.
private struct Map3DLowCabButton: View {
    @Binding var isOn: Bool
    let language: DisplayLanguage
    @Environment(\.alongTheme) private var theme

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Text(verbatim: Map3DFollow.lowCabText(in: language))
                .font(.caption.weight(.bold))
                .fixedSize()
                .padding(.horizontal, 8)
                .frame(minHeight: 26)
                .background(isOn ? theme.colors.accentTeal : theme.colors.surfaceChip, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .foregroundStyle(isOn ? theme.colors.onAccentTeal : theme.colors.textPrimary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(Map3DFollowChoiceStyle())
        .accessibilityLabel(Text(verbatim: Map3DFollow.lowCabLabel(in: language)))
        .accessibilityHint(Text(verbatim: Map3DFollow.lowCabHint(in: language)))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("map3D.follow.lowCab")
    }
}

/// Decision 2581: what the follow bar says over itself, for a few seconds.
private struct Map3DTunnelNotice: View {
    let text: String

    var body: some View {
        Label {
            Text(verbatim: text)
        } icon: {
            Image(systemName: "lightbulb.slash.fill")
        }
        .font(.subheadline.bold())
        .foregroundStyle(Theme.textPrimary)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassBackground(in: Capsule())
        .allowsHitTesting(false)
        .accessibilityIdentifier("map3D.follow.tunnelNotice")
    }
}

/// Decision 333: at the foot of the 3D map while the camera follows a
/// train (``GameSession/followedTrain``): the train's line badge and name,
/// the places to follow it from (Mini Tokyo 3D's back and top back; the
/// cab, decision 337; beside it and from the station, decision 403 (續)),
/// and the stop, as the 2D map's follow bar has it (`取消跟隨`).
struct Map3DFollowBar: View {
    let train: Train
    let session: GameSession
    @Binding var view: Map3DFollow.View
    /// Decision 2258: the window seat picked, and its sheet.
    let seats: Map3DWindowSeats
    /// Decision 403 (續二): takes a photo of the 3D map.
    let takePhoto: () -> Void
    /// Decision 1903: the photo mode, whose own button is put away.
    let openPhotoMode: () -> Void
    /// Decision 1903: the train's speed and limits, shown at the bar's
    /// leading end; `nil` where they stand over the bar instead.
    var gauge: Map3DDriverHUD?
    /// Decision 1142: the window view's side, kept between runs.
    @AppStorage(Map3DFollow.WindowSide.storageKey) private var windowSide: Map3DFollow.WindowSide = .left
    /// Decision 1186 (`TRAIN-SIM-3D-CAB`): whether to show the 3D cab interior or clean view.
    @AppStorage(Map3DCabViewMode.storageKey) private var showsCabInterior = Map3DCabViewMode.defaultShowsCabInterior
    /// Decision 1966: whether the cab view is the low one, kept.
    @AppStorage(Map3DFollow.lowCabKey) private var lowCab = false
    /// Decision 1190 (`TRAIN-SIM-CAB-ANNOUNCER`): quick mute toggle for in-train announcements.
    @AppStorage(CabAnnouncerMode.storageKey) private var cabAnnouncerEnabled = CabAnnouncerMode.defaultEnabled
    @Environment(\.alongTheme) private var theme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    /// Decision 1944: the bar's width, for ``Map3DFollowBarLayout``.
    @State private var barWidth: CGFloat = 0
    /// Decision 2581: says it once as the Blue Train goes into a tunnel by
    /// day; the count of times said, `nil` while it says nothing.
    @State private var tunnelWatch = Map3DBlueTrainTunnel.Watch()
    @State private var tunnelNotice: Int?
    @State private var tunnelNotices = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let dimmed = session.isBlueTrainDimmed(train)
        VStack(spacing: 6) {
            if let tunnelNotice {
                Map3DTunnelNotice(text: Map3DBlueTrainTunnel.notice(in: session.language))
                    .transition(.pop(reduceMotion: reduceMotion))
                    .task(id: tunnelNotice) {
                        try? await Task.sleep(for: .seconds(4))
                        if !Task.isCancelled { self.tunnelNotice = nil }
                    }
            }
            bar
        }
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: tunnelNotice)
        .onChange(of: TunnelReading(train: train.id, isDimmed: dimmed), initial: true) { _, reading in
            guard tunnelWatch.update(train: reading.train, isDimmed: reading.isDimmed) else { return }
            tunnelNotices += 1
            tunnelNotice = tunnelNotices
            AccessibilityNotification.Announcement(Map3DBlueTrainTunnel.notice(in: session.language)).post()
        }
    }

    private struct TunnelReading: Equatable {
        let train: TrainID
        let isDimmed: Bool
    }

    private var bar: some View {
        Group {
            if Map3DFollowBarLayout.buttonsTakeOwnRow(compactWidth: horizontalSizeClass == .compact,
                                                      compactHeight: verticalSizeClass == .compact, barWidth: Double(barWidth)) {
                narrow
            } else {
                wide
            }
        }
        .modifier(Map3DFollowBarCard(identifier: "map3D.followBar", language: session.language))
        .onGeometryChange(for: CGFloat.self) {
            CGFloat(MapStageHUD.quantizedLength(Double($0.size.width)))
        } action: { barWidth = $0 }
    }

    /// Decision 1944: in a narrow upright window the name has its row to
    /// itself but for the stop, the buttons the next, the views the last;
    /// what a row does not hold wraps, rather than runs past the bar.
    private var narrow: some View {
        HStack(spacing: Self.spacing) {
            speed
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Self.spacing) {
                    title
                    Spacer(minLength: 0)
                    stop
                }
                ChipFlow(spacing: Self.spacing) { actions }
                ChipFlow(spacing: Self.spacing) { choices }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var wide: some View {
        // Decision 403 (續): five views; where they do not fit beside the
        // name in one row, they take a row of their own under it.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Self.spacing) {
                speed
                title
                choices
                actions
                stop
            }
            HStack(spacing: Self.spacing) {
                speed
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: Self.spacing) {
                        title
                        Spacer(minLength: 0)
                        actions
                        stop
                    }
                    HStack(spacing: Self.spacing) { choices }
                }
            }
            // With the speed in it, no wider than it needs: the picture
            // goes on at both its sides.
            .frame(maxWidth: gauge == nil ? .infinity : 600)
        }
    }

    /// Between the bar's parts; each button has room of its own round it.
    private static let spacing: CGFloat = 6

    /// Decision 1903: the speed and the limits, and a line after them.
    @ViewBuilder private var speed: some View {
        if let gauge {
            Map3DSpeedGauge(hud: gauge)
            theme.colors.borderSubtle
                .frame(width: 1)
                .padding(.vertical, 8)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var title: some View {
        if let line = session.map3DWorld.followBarInfo(of: train.id, in: session.language)?.line {
            LineCodeBadge(code: LineBadge.codes(for: session.map3DWorld.lines)[line] ?? "",
                          color: Palette.lineColor(line, custom: session.map3DWorld.line(id: line)?.color, among: session.map3DWorld.lines), size: .small)
        }
        Text(verbatim: train.name)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(theme.colors.textPrimary)
            .monospacedDigit()
            .lineLimit(1)
    }

    private var choices: some View {
        let selection = $view
        let side = $windowSide
        let language = session.language
        // Decision 578: the station view waits while the next stop is too far.
        let stationOffered = Map3DFollow.stationViewIsOffered(remainingMetres: session.map3DWorld.map3DMetresToLookoutStop(of: train.id))
        let tooFar = Map3DFollow.stationTooFarText(in: language)
        // Decision 2258: the side of the seat picked, as the train runs.
        let seat = seatSide
        // A sendable closure, not main-actor code (CRASHSWEEP): the bar's
        // two layouts stand in a ViewThatFits, which SwiftUI's asynchronous
        // renderer may measure, and build, off the main thread (CRASH101).
        return ForEach(Map3DFollow.View.allCases, id: \.self) { @Sendable option in
            Map3DFollowChoice(option: option, selection: selection, language: language,
                              unavailable: option == .station && !stationOffered ? tooFar : nil, windowSide: side,
                              seat: seat, leavesCab: true)
        }
    }

    /// Decision 403 (續二): the horn (the train's own, by its kind) and the
    /// photo, round buttons beside the stop.
    @ViewBuilder private var actions: some View {
        // Decision 686: takes the handle of a train on a timetable.
        if session.manualDrivePhase == nil, session.canManualDrive {
            Button {
                UITestTrace.action("map3D.drive.start")
                // Decision 710: with the stopping assist unless the player
                // turned it off.
                session.startManualDrive(assist: UserDefaults.standard.object(forKey: ManualDrive.StopAssist.key) as? Bool
                    ?? ManualDrive.StopAssist.isOnByDefault)
                // The screenshot review's look at a run's result.
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-screenshot-drive-result") { session.finishManualDriveForScreenshot() }
                if ProcessInfo.processInfo.arguments.contains("-screenshot-drive-result-assisted") { session.finishManualDriveForScreenshot(assisted: true) }
                if ProcessInfo.processInfo.arguments.contains("-screenshot-drive-near") { session.nearStopForScreenshot() }
                // Decision 710: standing short of the mark, on it, past it.
                if let metres = ["short": 12, "target": 0.2, "past": -3][UserDefaults.standard.string(forKey: "screenshot-drive-stand") ?? ""] {
                    session.nearStopForScreenshot(standing: metres)
                }
                // Decision 710: 40 m short, the stopping assist holding the brake.
                if ProcessInfo.processInfo.arguments.contains("-screenshot-drive-assist") { session.nearStopForScreenshot(assisting: 40) }
                #endif
            } label: {
                Text(verbatim: ManualDrive.startText(in: session.language))
                    .font(.caption.weight(.bold))
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .frame(minHeight: 26)
                    .background(theme.colors.accentTeal, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .foregroundStyle(theme.colors.onAccentTeal)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text(verbatim: ManualDrive.startHint(in: session.language)))
            .accessibilityIdentifier("map3D.drive.start")
        }
        if view == .cab {
            Button {
                showsCabInterior.toggle()
            } label: {
                roundIcon(showsCabInterior ? "tram.fill" : "viewfinder")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: Map3DCabViewMode.toggleTitle(in: session.language)))
            .accessibilityValue(Text(verbatim: Map3DCabViewMode.modeLabel(showsCab: showsCabInterior, in: session.language)))
            .accessibilityHint(Text(verbatim: Map3DCabViewMode.statusText(showsCab: showsCabInterior, in: session.language)))
            .accessibilityIdentifier("map3D.follow.cabInterior")
            Map3DLowCabButton(isOn: $lowCab, language: session.language)
        }
        if view == .window, consist != nil {
            Button {
                seats.isChoosing = true
            } label: {
                roundIcon("chair.fill")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: Map3DWindowSeatPicker.title(in: session.language)))
            .accessibilityHint(Text(verbatim: Map3DWindowSeatPicker.buttonHint(in: session.language)))
            .accessibilityIdentifier("map3D.follow.seat")
        }
        if CabAnnouncerMode.allows(view: view) {
            Button {
                cabAnnouncerEnabled.toggle()
            } label: {
                roundIcon(cabAnnouncerEnabled ? "megaphone.fill" : "speaker.slash.fill")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: CabAnnouncerMode.toggleTitle(in: session.language)))
            .accessibilityValue(Text(verbatim: CabAnnouncerMode.statusText(enabled: cabAnnouncerEnabled, in: session.language)))
            .accessibilityHint(Text(verbatim: CabAnnouncerMode.hint(enabled: cabAnnouncerEnabled, in: session.language)))
            .accessibilityIdentifier("map3D.follow.cabAnnouncer")
        }
        Button {
            session.soundHorn()
        } label: {
            roundIcon(Self.hornSymbol)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: session.language.text("Horn", "鳴笛")))
        .accessibilityHint(Text(verbatim: session.language.text("Sounds the train's horn.", "讓列車鳴笛。")))
        .accessibilityIdentifier("map3D.follow.horn")
        Map3DFollowPhotoButton(language: session.language, takePhoto: takePhoto, openPhotoMode: openPhotoMode)
            .equatable()
    }

    /// Decision 2258: the train's seats; `nil` for one that carries goods.
    private var consist: Map3DWindowSeatConsist? { Map3DWindowSeatConsist(train: train, in: session.map3DWorld) }

    private var seatSide: Map3DFollowChoice.SeatSide? {
        guard let choice = seats.choice, let seat = seats.seat(in: train.id), let consist else { return nil }
        let seats = seats
        return .init(side: consist.place(of: seat).side == .left ? .left : .right) { seats.choice = choice.opposite }
    }

    /// The horn's symbol: SF Symbols 5's horn, or a speaker where a system
    /// has none.
    static let hornSymbol = UIImage(systemName: "horn.blast.fill") != nil ? "horn.blast.fill" : "speaker.wave.3.fill"

    private func roundIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.caption.weight(.heavy))
            .frame(width: 26, height: 26)
            .background(theme.colors.surfaceChip, in: Circle())
            .foregroundStyle(theme.colors.textPrimary)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }

    private var stop: some View {
        Button {
            session.stopFollowingTrain()
        } label: {
            Image(systemName: "xmark")
                .font(.caption.weight(.heavy))
                .frame(width: 26, height: 26)
                .background(Theme.error, in: Circle())
                .foregroundStyle(Theme.onError)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: session.language.text("Stop following", "取消跟隨")))
        .accessibilityIdentifier("map3D.follow.stop")
    }
}

/// Decision 400 (FOLLOWBUS): the bar over the 3D map while the camera
/// follows a bus: the route's name, where the bus is going and the stop it
/// comes to next, the places to follow it from (not the station view: a
/// bus has no platform), the photo and the stop.
struct Map3DBusFollowBar: View {
    let facts: BusFollowFacts
    let session: GameSession
    @Binding var view: Map3DFollow.View
    let takePhoto: () -> Void
    @Environment(\.alongTheme) private var theme

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 9) {
                title
                choices
                actions
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 9) {
                    title
                    Spacer(minLength: 0)
                    actions
                }
                HStack(spacing: 9) { choices }
            }
        }
        .modifier(Map3DFollowBarCard(identifier: "map3D.busFollowBar", language: session.language))
    }

    private var title: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(facts.color.map { Palette.color($0) } ?? Palette.train)
                .frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: facts.routeName + " · " + facts.directionText)
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(theme.colors.textPrimary)
                    .lineLimit(1)
                Text(verbatim: facts.stopText)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(theme.colors.textSecondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var choices: some View {
        let selection = $view
        let language = session.language
        return ForEach(Map3DFollow.View.allCases.filter { $0 != .station }, id: \.self) { @Sendable option in
            Map3DFollowChoice(option: option, selection: selection, language: language)
        }
    }

    @ViewBuilder private var actions: some View {
        Button(action: takePhoto) {
            round("camera.fill")
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: session.language.text("Take Photo", "拍照")))
        .accessibilityHint(Text(verbatim: session.language.text("Saves the 3D view as a picture to share.", "把現在的 3D 畫面存成照片，可以分享。")))
        .accessibilityIdentifier("map3D.follow.photo")
        Button {
            session.stopFollowingBus()
        } label: {
            round("xmark").foregroundStyle(Theme.onError).background(Theme.error, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: session.language.text("Stop following", "取消跟隨")))
        .accessibilityIdentifier("map3D.follow.stop")
    }

    private func round(_ name: String) -> some View {
        Image(systemName: name)
            .font(.caption.weight(.heavy))
            .frame(width: 26, height: 26)
            .background(theme.colors.surfaceChip, in: Circle())
            .foregroundStyle(theme.colors.textPrimary)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// Decision 583 (CABLEFOLLOW): the bar while the 3D map follows a cable
/// car cabin, as the bus's: the cable car, the way it goes, the next
/// station, and its three views (window, above, beside).
struct Map3DCabinFollowBar: View {
    let facts: CabinFollowFacts
    let session: GameSession
    @Binding var view: Map3DFollow.View
    let takePhoto: () -> Void
    @Environment(\.alongTheme) private var theme

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 9) {
                title
                choices
                actions
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 9) {
                    title
                    Spacer(minLength: 0)
                    actions
                }
                HStack(spacing: 9) { choices }
            }
        }
        .modifier(Map3DFollowBarCard(identifier: "map3D.cabinFollowBar", language: session.language))
    }

    private var title: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(Palette.cableway)
                .frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: ([facts.name, facts.kind].compactMap { $0 } + [facts.directionText]).joined(separator: " · "))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(theme.colors.textPrimary)
                    .lineLimit(1)
                Text(verbatim: facts.stopText)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(theme.colors.textSecondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var choices: some View {
        let shown = $view
        let selection = Binding(get: { Map3DFollow.cabinView(shown.wrappedValue) }, set: { shown.wrappedValue = $0 })
        let language = session.language
        return ForEach(Map3DFollow.cabinViews, id: \.self) { @Sendable option in
            Map3DFollowChoice(option: option, selection: selection, language: language)
        }
    }

    @ViewBuilder private var actions: some View {
        Button(action: takePhoto) {
            round("camera.fill")
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: session.language.text("Take Photo", "拍照")))
        .accessibilityHint(Text(verbatim: session.language.text("Saves the 3D view as a picture to share.", "把現在的 3D 畫面存成照片，可以分享。")))
        .accessibilityIdentifier("map3D.follow.photo")
        Button {
            session.stopFollowingTrain()
        } label: {
            round("xmark").foregroundStyle(Theme.onError).background(Theme.error, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: session.language.text("Stop following", "取消跟隨")))
        .accessibilityIdentifier("map3D.follow.stop")
    }

    private func round(_ name: String) -> some View {
        Image(systemName: name)
            .font(.caption.weight(.heavy))
            .frame(width: 26, height: 26)
            .background(theme.colors.surfaceChip, in: Circle())
            .foregroundStyle(theme.colors.textPrimary)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// Decision 585 PR-4 (FERRYFOLLOW): the bar while the 3D map follows a
/// ferry boat, as the cabin's: the route, the pier it sails to, when it
/// comes in or leaves, and its four views (bridge, window, above, beside).
struct Map3DFerryFollowBar: View {
    let facts: FerryFollowFacts
    let session: GameSession
    @Binding var view: Map3DFollow.View
    let takePhoto: () -> Void
    @Environment(\.alongTheme) private var theme

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 9) {
                title
                choices
                actions
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 9) {
                    title
                    Spacer(minLength: 0)
                    actions
                }
                HStack(spacing: 9) { choices }
            }
        }
        .modifier(Map3DFollowBarCard(identifier: "map3D.ferryFollowBar", language: session.language))
    }

    private var title: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(Palette.ferry)
                .frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: [facts.name, facts.directionText].joined(separator: " · "))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(theme.colors.textPrimary)
                    .lineLimit(1)
                Text(verbatim: facts.stopText)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(theme.colors.textSecondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var choices: some View {
        let shown = $view
        let selection = Binding(get: { Map3DFollow.ferryView(shown.wrappedValue) }, set: { shown.wrappedValue = $0 })
        let language = session.language
        return ForEach(Map3DFollow.ferryViews, id: \.self) { @Sendable option in
            Map3DFollowChoice(option: option, selection: selection, language: language, ferry: true)
        }
    }

    @ViewBuilder private var actions: some View {
        Button(action: takePhoto) {
            round("camera.fill")
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: session.language.text("Take Photo", "拍照")))
        .accessibilityHint(Text(verbatim: session.language.text("Saves the 3D view as a picture to share.", "把現在的 3D 畫面存成照片，可以分享。")))
        .accessibilityIdentifier("map3D.follow.photo")
        Button {
            session.stopFollowingTrain()
        } label: {
            round("xmark").foregroundStyle(Theme.onError).background(Theme.error, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: session.language.text("Stop following", "取消跟隨")))
        .accessibilityIdentifier("map3D.follow.stop")
    }

    private func round(_ name: String) -> some View {
        Image(systemName: name)
            .font(.caption.weight(.heavy))
            .frame(width: 26, height: 26)
            .background(theme.colors.surfaceChip, in: Circle())
            .foregroundStyle(theme.colors.textPrimary)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// Decision 771 (AIR-A4): the flight window, over the whole 3D map: the
/// sky (by night after dark), a few clouds, the aircraft, and a card with
/// the route, how far along it is and when it lands, and the way back to
/// the map.
struct Map3DFlightWindow: View {
    let window: AirFlightWindow
    let session: GameSession
    let back: () -> Void

    var body: some View {
        let language = session.language
        ZStack {
            LinearGradient(colors: window.night ? [Theme.flightSkyNightTop, Theme.flightSkyNightHorizon] : [Theme.flightSkyDayTop, Theme.flightSkyDayHorizon],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            let night = window.night
            GeometryReader { @Sendable size in
                Map3DFlightClouds(size: size.size, night: night)
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Image(systemName: "airplane")
                    .font(.system(size: 72, weight: .regular))
                    .foregroundStyle(Theme.flightCloud)
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 6)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                card(language)
                    .frame(maxWidth: 520)
            }
            .padding(CGFloat(HUDMargins.edge))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("map3D.flightWindow")
    }

    private func card(_ language: DisplayLanguage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: window.title)
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                Spacer(minLength: 8)
                Button(action: back) {
                    Text(verbatim: language.text("Back to the map", "回到地圖"))
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(Theme.chip, in: Capsule())
                        .foregroundStyle(Theme.textPrimary)
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text(verbatim: language.text("Closes the flight and shows the airport it left on the 3D map.", "關掉航班畫面，回到 3D 地圖上它起飛的機場。")))
                .accessibilityIdentifier("map3D.flightWindow.close")
            }
            HStack(spacing: 8) {
                Text(verbatim: window.fromText)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                ProgressView(value: window.progress)
                    .tint(Theme.primary)
                    .accessibilityLabel(Text(verbatim: language.text("Flight", "航程")))
                    .accessibilityValue(Text(verbatim: window.remainingText))
                Text(verbatim: window.toText)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Text(verbatim: [window.remainingText, window.arrivalText].joined(separator: " · "))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.textPrimary)
            if let note = window.noteText {
                Text(verbatim: note)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(14)
        .glassBackground(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

}

/// Decision 771: the flight window's clouds below and ahead, fixed:
/// nothing moves by itself (motion §3).
private struct Map3DFlightClouds: View {
    let size: CGSize
    let night: Bool

    var body: some View {
        ZStack {
            ForEach(Self.clouds.indices, id: \.self) { index in
                let cloud = Self.clouds[index]
                Ellipse()
                    .fill(Theme.flightCloud.opacity(night ? 0.18 : cloud.opacity))
                    .frame(width: size.width * cloud.width, height: size.width * cloud.width * 0.22)
                    .blur(radius: 6)
                    .position(x: size.width * cloud.x, y: size.height * cloud.y)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    /// Where each cloud is (shares of the screen), how wide, how thick.
    private static let clouds: [(x: CGFloat, y: CGFloat, width: CGFloat, opacity: Double)] = [
        (0.18, 0.72, 0.42, 0.75), (0.7, 0.8, 0.55, 0.8), (0.45, 0.9, 0.7, 0.85), (0.85, 0.62, 0.3, 0.6), (0.1, 0.55, 0.22, 0.5),
    ]
}

/// Decision 702 (FOLLOW-AIR): the bar while the 3D map follows an
/// aircraft, as the ferry boat's: its type, the airport it lands at or
/// leaves, what it is doing, and its three views (behind, beside, window).
struct Map3DAircraftFollowBar: View {
    let facts: AircraftFollowFacts
    let session: GameSession
    @Binding var view: Map3DFollow.View
    let takePhoto: () -> Void
    /// Decision 1954: hands Santa's sleigh over to the player; `nil` when
    /// what is followed cannot be flown.
    var takeReins: (() -> Void)? = nil
    var onStop: (() -> Void)? = nil
    @Environment(\.alongTheme) private var theme

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 9) {
                title
                choices
                reins
                actions
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 9) {
                    title
                    Spacer(minLength: 0)
                    actions
                }
                HStack(spacing: 9) {
                    choices
                    reins
                }
            }
        }
        .modifier(Map3DFollowBarCard(identifier: "map3D.aircraftFollowBar", language: session.language))
    }

    @ViewBuilder private var reins: some View {
        if santa, let takeReins {
            Button(action: takeReins) {
                Text(verbatim: session.language.text("Take the Reins", "駕馭雪橇"))
                    .font(.caption.weight(.bold))
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .frame(minHeight: 28)
                    .background(theme.colors.accentTeal, in: Capsule())
                    .foregroundStyle(theme.colors.onAccentTeal)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text(verbatim: session.language.text("You fly the sleigh on from where it is.", "從現在的位置接手，自己駕駛。")))
            .accessibilityIdentifier("map3D.follow.takeReins")
        }
    }

    private var title: some View {
        HStack(spacing: 7) {
            Image(systemName: santa ? "gift.fill" : "airplane")
                .font(.footnote.weight(.bold))
                .foregroundStyle(theme.colors.textSecondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: [facts.name, facts.directionText].joined(separator: " · "))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(theme.colors.textPrimary)
                    .lineLimit(1)
                Text(verbatim: facts.stopText)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(theme.colors.textSecondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Decision 831: Santa's sleigh, followed from behind or beside.
    private var santa: Bool { facts.state.flight.santa != nil }

    private var choices: some View {
        let shown = $view
        let santa = santa
        let selection = Binding(get: { santa ? SantaFlight.view(shown.wrappedValue) : Map3DFollow.aircraftView(shown.wrappedValue) },
                                set: { shown.wrappedValue = $0 })
        let language = session.language
        return ForEach(santa ? SantaFlight.views : Map3DFollow.aircraftViews, id: \.self) { @Sendable option in
            Map3DFollowChoice(option: option, selection: selection, language: language, aircraft: !santa, santa: santa)
        }
    }

    @ViewBuilder private var actions: some View {
        Button(action: takePhoto) {
            round("camera.fill")
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: session.language.text("Take Photo", "拍照")))
        .accessibilityHint(Text(verbatim: session.language.text("Saves the 3D view as a picture to share.", "把現在的 3D 畫面存成照片，可以分享。")))
        .accessibilityIdentifier("map3D.follow.photo")
        Button {
            onStop?()
            session.stopFollowingTrain()
        } label: {
            round("xmark").foregroundStyle(Theme.onError).background(Theme.error, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: session.language.text("Stop following", "取消跟隨")))
        .accessibilityIdentifier("map3D.follow.stop")
    }

    private func round(_ name: String) -> some View {
        Image(systemName: name)
            .font(.caption.weight(.heavy))
            .frame(width: 26, height: 26)
            .background(theme.colors.surfaceChip, in: Circle())
            .foregroundStyle(theme.colors.textPrimary)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

// MARK: - Airport TV Spotter & Flight Card (AIRPORT-TV-SPOTTER)

extension AirLivery {
    /// SwiftUI colour for this original livery swatch.
    var swiftUIColor: Color {
        Color(
            red: Double((hexRGB >> 16) & 0xFF) / 255,
            green: Double((hexRGB >> 8) & 0xFF) / 255,
            blue: Double(hexRGB & 0xFF) / 255
        )
    }
}

/// Top-leading 3D map toolbar button toggling Airport TV Spotter mode.
struct Map3DSpotterTVButton: View {
    let isActive: Bool
    let language: DisplayLanguage
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Image(systemName: isActive ? "play.tv.fill" : "play.tv")
                .font(.headline)
                .foregroundStyle(isActive ? Theme.primary : Theme.textPrimary)
                .frame(width: 44, height: 44)
                .glassBackground(in: Circle(), interactive: true)
        }
        .accessibilityLabel(Text(verbatim: AirSpotterTV.title(in: language)))
        .accessibilityValue(Text(verbatim: isActive ? language.text("On", "開啟") : language.text("Off", "關閉")))
        .accessibilityHint(Text(verbatim: language.text(
            "Automatically rotates the camera across landing, taking-off and taxiing flights.",
            "自動輪播追蹤機場正在起降與滑行的航班。"
        )))
        .accessibilityIdentifier("map3D.spotterTV.toggle")
    }
}

/// Decision 1944: the flight card's and the waiting pill's close button:
/// drawn as before, touched over 44 by 44, the 6 points more on each side in
/// the card's margins and the space before its next row.
private enum Map3DFlightCardClose {
    static let style = TouchTargetButtonStyle(size: CGSize(width: 32, height: 32), reach: 6)
}

/// Compact flight card shown both when tapping an aircraft on the 3D map
/// (with a one-tap Follow action) and in the corner during Airport TV Spotter
/// mode (with Next Flight and Stop TV actions).
struct Map3DAircraftFlightCardView: View {
    let card: AircraftFlightCard
    let isSpotterTV: Bool
    let language: DisplayLanguage
    var onFollow: (() -> Void)? = nil
    var onNextFlight: (() -> Void)? = nil
    let onDismiss: () -> Void

    private var accentColor: Color {
        card.livery?.swiftUIColor ?? Theme.primary
    }

    /// ``accentColor`` for words on a tint of it: a pale livery's did not
    /// read (decision 2572).
    private var accentInk: Color {
        card.livery.map { Theme.onTint(of: $0.hexRGB) } ?? Theme.primaryOnTint
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 6) {
                if isSpotterTV {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Theme.error)
                            .frame(width: 6, height: 6)
                        Text(verbatim: AirSpotterTV.title(in: language))
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Theme.textPrimary)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Theme.chip, in: Capsule())
                }
                Text(verbatim: card.shortPhaseText)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(accentInk)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(accentColor.opacity(0.16), in: Capsule())
                if card.isNewSighting {
                    Text(verbatim: language.text("NEW", "新目擊"))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Theme.accent, in: Capsule())
                }
                Spacer(minLength: 4)
                Button(action: onDismiss) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(minWidth: 32, minHeight: 32)
                }
                .buttonStyle(Map3DFlightCardClose.style)
                .accessibilityLabel(Text(verbatim: isSpotterTV
                    ? language.text("Stop Spotter TV", "關閉賞機 TV")
                    : language.text("Dismiss flight card", "收起航班卡")))
                .accessibilityIdentifier(isSpotterTV ? "map3D.spotterTV.stop" : "map3D.aircraftCard.dismiss")
            }

            HStack(spacing: 8) {
                Image(systemName: card.state.flight.santa != nil ? "gift.fill" : "airplane")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accentInk)
                    .frame(width: 28, height: 28)
                    .background(accentColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: card.aircraftName)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if let livery = card.livery, let liveryName = card.liveryName {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(livery.swiftUIColor)
                                .frame(width: 9, height: 9)
                                .overlay(Circle().strokeBorder(Theme.panelBorder, lineWidth: 0.75))
                            Text(verbatim: liveryName)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(1)
                            Text(verbatim: "· \(card.spottedCount)/\(card.totalLiveries)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "\(card.airportName) · \(card.movementText)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(verbatim: card.phaseText)
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }

            if let onFollow, !isSpotterTV {
                Button(action: onFollow) {
                    Label {
                        Text(verbatim: AirSpotterTV.followButtonTitle(in: language))
                    } icon: {
                        Image(systemName: "video.fill")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.onPrimary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Theme.primary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("map3D.aircraftCard.follow")
            } else if isSpotterTV, let onNextFlight {
                Button(action: onNextFlight) {
                    Label {
                        Text(verbatim: AirSpotterTV.nextButtonTitle(in: language))
                    } icon: {
                        Image(systemName: "forward.end.fill")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Theme.chip, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("map3D.spotterTV.next")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: 276, alignment: .leading)
        .glassBackground(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(accentColor.opacity(0.32), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(isSpotterTV ? "map3D.spotterTV.card" : "map3D.aircraftCard")
    }
}

/// Compact corner status pill while Spotter TV is on and waiting for the next
/// landing, takeoff or taxiing aircraft.
struct Map3DSpotterTVWaitingPill: View {
    let language: DisplayLanguage
    let onStop: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Theme.error)
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: AirSpotterTV.title(in: language))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                Text(verbatim: AirSpotterTV.waitingText(in: language))
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Button(action: onStop) {
                Image(systemName: "xmark.circle.fill")
                    .font(.body)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(minWidth: 32, minHeight: 32)
            }
            .buttonStyle(Map3DFlightCardClose.style)
            .accessibilityLabel(Text(verbatim: language.text("Stop Spotter TV", "關閉賞機 TV")))
            .accessibilityIdentifier("map3D.spotterTV.stop")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .glassBackground(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("map3D.spotterTV.waiting")
    }
}
