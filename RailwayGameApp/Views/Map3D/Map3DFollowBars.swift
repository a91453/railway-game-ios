import Foundation
import GameCore
import GamePresentation
import SwiftUI
import UIKit

/// One of ``Map3DFollowBar``'s places to follow the train from.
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

    var body: some View {
        let blocked = unavailable != nil && selection != option
        Button {
            // Decision 578 (FOLLOWVIEW-2): a screenshot run once kept 後方
            // after its tap on 車窗; the UI test trace says whether the
            // action ran, if it happens again.
            UITestTrace.action("map3D.follow.\(option.rawValue) (was \(selection.rawValue))")
            selection = option
        } label: {
            Text(verbatim: aircraft ? option.aircraftText(in: language) : ferry ? option.ferryText(in: language) : option.text(in: language))
                .font(.caption.weight(.bold))
                .fixedSize()
                .padding(.horizontal, 8)
                .frame(minHeight: 26)
                .background(selection == option ? Theme.primary : Theme.chip, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .foregroundStyle(selection == option ? Theme.onPrimary : Theme.textPrimary)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(blocked)
        .opacity(blocked ? 0.4 : 1)
        .accessibilityHint(Text(verbatim: unavailable ?? (santa ? SantaFlight.hint(option, in: language) : aircraft ? option.aircraftHint(in: language)
                                                          : ferry ? option.ferryHint(in: language) : option.hint(in: language))))
        .accessibilityAddTraits(selection == option ? .isSelected : [])
        .accessibilityIdentifier("map3D.follow.\(option.rawValue)")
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
    /// Decision 403 (續二): takes a photo of the 3D map.
    let takePhoto: () -> Void

    var body: some View {
        // Decision 403 (續): five views; where they do not fit beside the
        // name in one row, they take a row of their own under it.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 9) {
                title
                choices
                actions
                stop
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 9) {
                    title
                    Spacer(minLength: 0)
                    actions
                    stop
                }
                HStack(spacing: 9) { choices }
            }
        }
        // Decision 337: a long name gives way on a narrow phone, the
        // buttons never.
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 13)
        .padding(.vertical, 2)
        .glassBackground(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .hudFrameMark("map3D.followBar")
        .accessibilityHint(Text(verbatim: session.language.text("Pinch to move closer or farther.", "兩指縮放，拉近或拉遠。")))
    }

    @ViewBuilder private var title: some View {
        if let line = session.map3DWorld.followBarInfo(of: train.id, in: session.language)?.line {
            LineCodeBadge(code: LineBadge.codes(for: session.map3DWorld.lines)[line] ?? "",
                          color: Palette.lineColor(line, custom: session.map3DWorld.line(id: line)?.color), size: .small)
        }
        Text(verbatim: train.name)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Theme.textPrimary)
            .monospacedDigit()
            .lineLimit(1)
    }

    private var choices: some View {
        let selection = $view
        let language = session.language
        // Decision 578: the station view waits while the next stop is too far.
        let stationOffered = Map3DFollow.stationViewIsOffered(remainingMetres: session.map3DWorld.map3DMetresToLookoutStop(of: train.id))
        let tooFar = Map3DFollow.stationTooFarText(in: language)
        // A sendable closure, not main-actor code (CRASHSWEEP): the bar's
        // two layouts stand in a ViewThatFits, which SwiftUI's asynchronous
        // renderer may measure, and build, off the main thread (CRASH101).
        return ForEach(Map3DFollow.View.allCases, id: \.self) { @Sendable option in
            Map3DFollowChoice(option: option, selection: selection, language: language,
                              unavailable: option == .station && !stationOffered ? tooFar : nil)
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
                    .background(Theme.primary, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .foregroundStyle(Theme.onPrimary)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text(verbatim: ManualDrive.startHint(in: session.language)))
            .accessibilityIdentifier("map3D.drive.start")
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
        Button(action: takePhoto) {
            roundIcon("camera.fill")
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: session.language.text("Take Photo", "拍照")))
        .accessibilityHint(Text(verbatim: session.language.text("Saves the 3D view as a picture to share.", "把現在的 3D 畫面存成照片，可以分享。")))
        .accessibilityIdentifier("map3D.follow.photo")
    }

    /// The horn's symbol: SF Symbols 5's horn, or a speaker where a system
    /// has none.
    static let hornSymbol = UIImage(systemName: "horn.blast.fill") != nil ? "horn.blast.fill" : "speaker.wave.3.fill"

    private func roundIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.caption.weight(.heavy))
            .frame(width: 26, height: 26)
            .background(Theme.chip, in: Circle())
            .foregroundStyle(Theme.textPrimary)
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
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 13)
        .padding(.vertical, 2)
        .glassBackground(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .hudFrameMark("map3D.busFollowBar")
        .accessibilityHint(Text(verbatim: session.language.text("Pinch to move closer or farther.", "兩指縮放，拉近或拉遠。")))
    }

    private var title: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(facts.color.map { Palette.color($0) } ?? Palette.train)
                .frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: facts.routeName + " · " + facts.directionText)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(verbatim: facts.stopText)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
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
            .background(Theme.chip, in: Circle())
            .foregroundStyle(Theme.textPrimary)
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
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 13)
        .padding(.vertical, 2)
        .glassBackground(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .hudFrameMark("map3D.cabinFollowBar")
        .accessibilityHint(Text(verbatim: session.language.text("Pinch to move closer or farther.", "兩指縮放，拉近或拉遠。")))
    }

    private var title: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(Palette.cableway)
                .frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: ([facts.name, facts.kind].compactMap { $0 } + [facts.directionText]).joined(separator: " · "))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(verbatim: facts.stopText)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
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
            .background(Theme.chip, in: Circle())
            .foregroundStyle(Theme.textPrimary)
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
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 13)
        .padding(.vertical, 2)
        .glassBackground(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .hudFrameMark("map3D.ferryFollowBar")
        .accessibilityHint(Text(verbatim: session.language.text("Pinch to move closer or farther.", "兩指縮放，拉近或拉遠。")))
    }

    private var title: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(Palette.ferry)
                .frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: [facts.name, facts.directionText].joined(separator: " · "))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(verbatim: facts.stopText)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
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
            .background(Theme.chip, in: Circle())
            .foregroundStyle(Theme.textPrimary)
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
                ProgressView(value: window.progress)
                    .tint(Theme.primary)
                    .accessibilityLabel(Text(verbatim: language.text("Flight", "航程")))
                    .accessibilityValue(Text(verbatim: window.remainingText))
                Text(verbatim: window.toText)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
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
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 13)
        .padding(.vertical, 2)
        .glassBackground(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .hudFrameMark("map3D.aircraftFollowBar")
        .accessibilityHint(Text(verbatim: session.language.text("Pinch to move closer or farther.", "兩指縮放，拉近或拉遠。")))
    }

    private var title: some View {
        HStack(spacing: 7) {
            Image(systemName: santa ? "gift.fill" : "airplane")
                .font(.footnote.weight(.bold))
                .foregroundStyle(Theme.textSecondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: [facts.name, facts.directionText].joined(separator: " · "))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(verbatim: facts.stopText)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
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
            .background(Theme.chip, in: Circle())
            .foregroundStyle(Theme.textPrimary)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}
