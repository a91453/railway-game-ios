import GameCore
import GamePresentation
import SwiftUI

/// The station panel's operations page (ARCHITECTURE decision 224, option
/// A "月台俯視圖", 素材庫 railway-ui-redesign-2026-10-14, s4): how
/// many wait, each platform as a track seen from above with the train
/// standing at it now and how busy it has been, then the weather of the
/// next days. ``StationOperations`` works it out from the world; this view
/// only draws it. Other parts of the station's operations (the station's
/// shops, decision 222) join this section.
struct StationOperationsSection: View {
    let session: GameSession
    let station: StationID

    private struct ForecastKey: Equatable {
        let station: StationID
        let date: GameDate
        let language: DisplayLanguage
        let revision: Int
    }

    @State private var holiday: (key: ForecastKey, advisory: StationHolidayAdvisory)?

    var body: some View {
        let language = session.language
        let key = ForecastKey(station: station, date: session.world.clock.now.date,
                              language: language, revision: session.commandRevision)
        let page = StationOperations(world: session.world, station: station, use: session.platformUse)
        // Decision 912: the lines that stop at each platform.
        let changes = StationTransfers(world: session.world, station: station)
        let codes = LineBadge.codes(for: session.world.lines)
        Section {
            waitingRow(page, language: language)
            if page.platforms.isEmpty {
                Text(verbatim: language.text("No platform yet. Add one with the network tool.", "還沒有月台。請用路網工具加上月台。"))
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
            ForEach(page.platforms) { row in
                PlatformTrackRow(row: row, lineName: row.line.flatMap { session.world.line(id: $0)?.name },
                                 code: row.line.flatMap { codes[$0] }, language: language, lines: session.world.lines,
                                 stopping: (changes.linesAt[row.platform] ?? []).compactMap { id in
                                     session.world.line(id: id).map { PlatformTrackRow.Stopping(line: id, code: codes[id], name: $0.name, color: $0.color) }
                                 })
            }
            if let holiday, holiday.key == key {
                HolidayOperationsRow(advisory: holiday.advisory)
            }
            if !page.days.isEmpty {
                WeatherDaysCard(days: page.days, language: language)
            }
        } header: {
            Text(verbatim: language.text("Now at the station", "車站現況"))
        }
        .accessibilityIdentifier("station.operations")
        .task(id: key) {
            // Finding parallel tracks searches the network. Use a snapshot,
            // once per game day or edit, and discard a superseded result.
            let world = session.world
            let handle = Task.detached(priority: .userInitiated) { [station, language] in
                StationHolidayOperationsAdvisor.advisory(world: world, station: station, language: language)
            }
            let advisory = await withTaskCancellationHandler {
                await handle.value
            } onCancel: {
                handle.cancel()
            }
            guard !Task.isCancelled else { return }
            holiday = advisory.map { (key, $0) }
        }
    }

    private func waitingRow(_ page: StationOperations, language: DisplayLanguage) -> some View {
        HStack(spacing: 8) {
            (page.crowding == .full ? MapGlyph.full : page.crowding == .crowded ? MapGlyph.crowd : MapGlyph.person).image
                .resizable()
                .scaledToFit()
                .frame(width: 18, height: 18)
                .foregroundStyle(page.crowding == .normal ? Theme.textPrimary : page.crowding == .full ? Theme.error : Theme.warning)
                .accessibilityHidden(true)
            Text(verbatim: page.waitingText(in: language))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A platform seen from above (decision 224): its number on a warm disc, the
/// track in the map's teal with the train standing there drawn car by car
/// in its line's colour, and under it where the train goes and how busy
/// the platform has been, in words as well as a bar.
///
/// Decision 224, later (TestFlight, the station card on a phone held
/// sideways): the words are under the track, not beside it, so the track
/// and the bar do not squeeze them into a word a line ("空著", "0", "%");
/// where even that line is short, the bar gives way, then the minutes
/// seen, and a number never breaks.
private struct PlatformTrackRow: View {
    let row: StationOperations.Platform
    let lineName: String?
    let code: String?
    let language: DisplayLanguage
    /// The world's lines, which the colours are taken among.
    let lines: [ServiceLine]
    /// Decision 912: the lines whose trains stop at this platform.
    var stopping: [Stopping] = []

    struct Stopping: Hashable {
        let line: LineID
        let code: String?
        let name: String
        let color: LineColor?
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(verbatim: "\(row.number)")
                .font(.caption.weight(.heavy))
                .foregroundStyle(Theme.onAccent)
                .frame(width: 24, height: 24)
                .background(Theme.accent, in: Circle())
                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: 1.5))
            VStack(alignment: .leading, spacing: 3) {
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.track).frame(height: 6)
                    Capsule().fill(Palette.trackCentre).frame(height: 1.5)
                    if row.train != nil {
                        TrainSideView(color: row.line == nil ? Palette.train : Palette.lineColor(row.line!, custom: row.lineColor, among: lines),
                                      cars: min(max(row.cars, 1), 6))
                            .padding(.leading, 6)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                .clipped()
                .accessibilityHidden(true)
                HStack(spacing: 4) {
                    if let code, let line = row.line {
                        LineCodeBadge(code: code, color: Palette.lineColor(line, custom: row.lineColor, among: lines), size: .small)
                    }
                    Text(verbatim: row.trainText(lineName: lineName, in: language))
                        .font(.caption)
                        .foregroundStyle(row.train == nil ? Theme.textSecondary : Theme.textPrimary)
                        .lineLimit(1)
                }
                if !stopping.isEmpty {
                    HStack(spacing: 4) {
                        Text(verbatim: language.text("Stops here:", "停靠："))
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                        ForEach(stopping, id: \.self) { line in
                            if let code = line.code {
                                LineCodeBadge(code: code, color: Palette.lineColor(line.line, custom: line.color, among: lines), size: .small)
                            } else {
                                Text(verbatim: line.name).font(.caption)
                            }
                        }
                    }
                    .lineLimit(1)
                }
                if let busy = row.busyness, let text = row.busyText(in: language), let percent = row.busyPercent {
                    ViewThatFits(in: .horizontal) {
                        busyLine(busy, text: text, percent: percent, bar: true)
                        busyLine(busy, text: text, percent: percent, bar: false)
                        busyLine(busy, text: "\(percent)%", percent: percent, bar: false)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: accessibilityText))
        .accessibilityIdentifier("station.operations.platform.\(row.number)")
    }

    /// How busy the platform has been: the bar (where it fits), the share
    /// and its word, each on one line.
    private func busyLine(_ busy: StationOperations.Busyness, text: String, percent: Int, bar: Bool) -> some View {
        HStack(spacing: 4) {
            if bar {
                // No GeometryReader (CRASHSWEEP): this line stands in a
                // ViewThatFits, whose layouts SwiftUI's asynchronous
                // renderer may measure off the main thread, where a reader's
                // main-actor closure stops the app (CRASH101). The bar is
                // always this wide.
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.chip)
                    Capsule().fill(color(busy)).frame(width: Self.barWidth * Double(percent) / 100)
                }
                .frame(width: Self.barWidth, height: 6)
            }
            Text(verbatim: text)
                .font(.caption2.weight(.bold).monospacedDigit())
                .foregroundStyle(Theme.textPrimary)
                .fixedSize()
            Text(verbatim: busy.text(in: language))
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 5)
                .background(color(busy), in: Capsule())
                .foregroundStyle(busy == .packed ? Theme.onError : Theme.onPrimary)
                .fixedSize()
        }
    }

    /// The busy bar's width.
    private static let barWidth: CGFloat = 44

    private func color(_ busy: StationOperations.Busyness) -> Color {
        switch busy {
        case .quiet: Theme.primary
        case .busy: Theme.warning
        case .packed: Theme.error
        }
    }

    private var accessibilityText: String {
        var parts = [language.text("Platform \(row.number)", "第 \(row.number) 月台"), row.trainText(lineName: lineName, in: language)]
        if let busy = row.busyness, let text = row.busyText(in: language) {
            parts.append(text + " " + busy.text(in: language))
        }
        if !stopping.isEmpty {
            parts.append(language.text("Stops here: ", "停靠：") + stopping.map(\.name).joined(separator: language.text(", ", "、")))
        }
        return parts.joined(separator: ", ")
    }
}

/// A train seen from the side, car by car (the map's close-up cars,
/// decision 205): the line's colour, a navy outline and a window band.
private struct TrainSideView: View {
    let color: Color
    let cars: Int

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<cars, id: \.self) { index in
                UnevenRoundedRectangle(cornerRadii: .init(topLeading: 3, bottomLeading: 3, bottomTrailing: 3,
                                                          topTrailing: index == cars - 1 ? 8 : 3), style: .continuous)
                    .fill(color)
                    .overlay(
                        UnevenRoundedRectangle(cornerRadii: .init(topLeading: 3, bottomLeading: 3, bottomTrailing: 3,
                                                                  topTrailing: index == cars - 1 ? 8 : 3), style: .continuous)
                            .strokeBorder(Palette.ink, lineWidth: 1.2)
                    )
                    .overlay(alignment: .top) {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Palette.markerFill)
                            .frame(height: 3)
                            .padding(.horizontal, 3)
                            .padding(.top, 3)
                    }
                    .frame(width: 18, height: 12)
            }
        }
    }
}

/// Decision 1622. Each line wraps independently, including at accessibility sizes.
private struct HolidayOperationsRow: View {
    let advisory: StationHolidayAdvisory

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: advisory.title)
                .font(.subheadline.weight(.semibold))
            Text(verbatim: advisory.service)
            Text(verbatim: advisory.operations)
                .foregroundStyle(Theme.textSecondary)
        }
        .font(.footnote)
        .foregroundStyle(Theme.textPrimary)
        .monospacedDigit()
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("station.holidayOperations")
    }
}

/// The next days' weather at the station (decision 224): each day's
/// weather, and what it takes off the riders here, in words.
private struct WeatherDaysCard: View {
    let days: [StationOperations.Day]
    let language: DisplayLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: language.text("Forecast", "預報"))
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.textSecondary)
            ForEach(days) { day in
                HStack(spacing: 8) {
                    Text(verbatim: day.dayText(in: language))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 64, alignment: .leading)
                    Image(systemName: day.typhoon ? "tropicalstorm" : day.weather.symbolName)
                        .symbolRenderingMode(.multicolor)
                        .frame(width: 20)
                        .accessibilityHidden(true)
                    Text(verbatim: day.weatherText(in: language))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 4)
                    if let effect = day.effectText(in: language) {
                        Text(verbatim: effect)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.warning)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 2)
        .accessibilityIdentifier("station.operations.forecast")
    }
}

/// Decision 1344: the dwell-time estimate at the station's busiest door
/// (decision 1314), folded until opened. It starts from the riders waiting
/// now and follows them until the player sets the counts; a wider platform
/// and getting off on one side and on at the other are tried beside today's.
/// Read only: nothing at the station changes.
struct StationDwellLabSection: View {
    let session: GameSession
    let station: StationID

    @State private var expanded = false
    /// The counts the player set; `nil` follows the riders waiting now.
    @State private var counts: StationDwellLab.Counts?
    /// A wider platform is tried from the start, so a comparison shows.
    @State private var widthCM: Int64 = StationDwellLab.suggestedWidthCM
    @State private var dualSide = false

    private enum Field {
        case alighting, boarding, standing
    }

    var body: some View {
        let language = session.language
        Section {
            DisclosureGroup(isExpanded: $expanded) {
                if expanded {
                    content(language)
                }
            } label: {
                Label {
                    Text(verbatim: StationDwellLab.title(in: language))
                } icon: {
                    Image(systemName: "stopwatch")
                }
            }
            .accessibilityIdentifier("station.dwellLab")
        }
    }

    @ViewBuilder
    private func content(_ language: DisplayLanguage) -> some View {
        let seeded = StationDwellLab.seed(world: session.world, station: station)
        let lab = StationDwellLab(counts: counts ?? seeded, proposedWidthCM: widthCM, dualSide: dualSide)
        Text(verbatim: language.text("Busiest door of one train", "一列車最繁忙的車門"))
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.textSecondary)
        countStepper(language.text("Getting off", "下車"), field: .alighting, seeded: seeded, value: lab.counts.alighting)
        countStepper(language.text("Getting on", "上車"), field: .boarding, seeded: seeded, value: lab.counts.boarding)
        countStepper(language.text("Standing by the door, riding on", "門邊站立續乘"), field: .standing, seeded: seeded,
                     value: lab.counts.standing)
        if counts != nil {
            Button {
                counts = nil
            } label: {
                Label {
                    Text(verbatim: language.text("Use the riders waiting now", "改用目前候車人數"))
                } icon: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .font(.footnote)
            }
            .accessibilityIdentifier("station.dwellLab.reset")
        }
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: language.text("Platform width", "月台寬度"))
                .font(.subheadline)
            Picker(selection: $widthCM) {
                ForEach(StationDwellLab.widths, id: \.self) { width in
                    Text(verbatim: StationDwellLab.widthText(width, in: language)).tag(width)
                }
            } label: {
                Text(verbatim: language.text("Platform width", "月台寬度"))
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .accessibilityIdentifier("station.dwellLab.width")
        }
        Toggle(isOn: $dualSide) {
            Text(verbatim: language.text("Off one side, on the other", "一側下車、一側上車"))
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("station.dwellLab.dualSide")
        ForEach(lab.rows(in: language)) { row in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: row.title)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Text(verbatim: row.secondsText(in: language))
                    .monospacedDigit()
                    .fixedSize()
            }
            .font(.subheadline.weight(row.isPlan ? .semibold : .regular))
            .foregroundStyle(Theme.textPrimary)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("station.dwellLab.\(row.id)")
        }
        if let saving = lab.savingText(in: language) {
            let saves = (lab.comparison?.deltaSeconds ?? 0) < 0
            Label {
                Text(verbatim: saving)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: saves ? "checkmark.circle.fill" : "minus.circle")
                    .foregroundStyle(saves ? Theme.success : Theme.textSecondary)
            }
            .font(.subheadline)
            .accessibilityIdentifier("station.dwellLab.saving")
        }
        if let bottleneck = lab.bottleneckText(in: language) {
            Text(verbatim: bottleneck)
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        Text(verbatim: StationDwellLab.note(in: language))
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func countStepper(_ title: String, field: Field, seeded: StationDwellLab.Counts, value: Int64) -> some View {
        Stepper(value: Binding(
            get: { value },
            set: { newValue in
                var changed = counts ?? seeded
                switch field {
                case .alighting: changed.alighting = newValue
                case .boarding: changed.boarding = newValue
                case .standing: changed.standing = newValue
                }
                counts = changed
            }
        ), in: StationDwellLab.countRange) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: title)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Text(verbatim: "\(value)")
                    .monospacedDigit()
                    .fixedSize()
            }
            .font(.subheadline)
        }
        .accessibilityValue(Text(verbatim: "\(value)"))
    }
}
