import GameCore
import GamePresentation
import SwiftUI

/// The passport of station stamps (decision 348): pages of eight, swiped
/// like a book, each stamp where the reference's layout puts it
/// (``StationStampPassport/layout(_:)``), with the date it was collected.
/// Opened from the achievements; since decision 353 also listed by
/// county or city; since decision 1098 also includes a collapsible
/// scenic rail Exploration Missions section (``ExplorationBounty``);
/// since decision 2261 also the districts along the lines with their
/// local food (``StationDistrictJournalPresenter``), which the page points
/// at until the player has opened it (decision 2304); since decision 2322
/// also the railway passport (``RailPassportPage``).
struct StationStampPassportView: View {
    let language: DisplayLanguage
    let records: StationStampRecords
    /// The real railways, for how many stamps there are; `nil` while they
    /// are read.
    var railways: RealRailways?
    /// The counties and cities (decision 353), for the list by county;
    /// `nil` while they are read.
    var placeNames: PlaceNames? = nil
    /// The active game world (decision 1098), for live exploration mission
    /// progress and region prioritization; `nil` when opened from the start screen.
    var world: GameWorld? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var total: Int?
    /// Decision 353: pages by date, or the list by county.
    @State private var arrangement = StationStampPassport.Arrangement.date
    /// Each real place's county, worked out once both are read.
    @State private var counties: [String: String]?
    /// Decision 1098: whether the collapsible exploration missions card is expanded.
    @State private var showsMissions = false
    /// Decision 1098: whether non-featured regions' missions are expanded inside the card.
    @State private var showsOtherRegions = false
    /// Decision 2261: the districts' pages, `nil` until their file is read.
    @State private var journal: StationPassportJournalStore.Opened?
    /// Decision 2304: whether the districts have ever been opened.
    @AppStorage(StationStampPassport.districtsSeenKey) private var districtsSeen = false

    var body: some View {
        let pages = StationStampPassport.pages(records.stamps)
        let missions = ExplorationBounty.evaluate(world: world, records: records)
        let opened = journal.map { StationDistrictJournalPresenter.opened(in: $0.payload) }
        VStack(spacing: 12) {
            // Decision 2322: four titles are too many for a narrow phone with
            // the districts' count: it is left out there.
            ViewThatFits(in: .horizontal) {
                pagePicker(opened: opened)
                pagePicker(opened: nil)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            if StationStampPassport.pointsAtDistricts(seen: districtsSeen, stamps: records.count, showing: arrangement) {
                StationDistrictsPointer(language: language) { arrangement = .districts }
                    .padding(.horizontal, 20)
            }
            switch arrangement {
            case .date where pages.isEmpty:
                ScrollView {
                    VStack(spacing: 16) {
                        Text(verbatim: StationStampPassport.empty(in: language))
                            .font(.callout)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.horizontal, 24)
                            .padding(.top, 28)
                            .accessibilityIdentifier("stamps.empty")
                        explorationMissionsCard(missions: missions, maxListHeight: nil)
                            .padding(.horizontal, 16)
                    }
                    .padding(.bottom, 12)
                }
            case .date:
                TabView {
                    ForEach(pages.indices, id: \.self) { index in
                        StationStampPage(stamps: pages[index], number: index + 1, language: language)
                            .padding(.horizontal, 20)
                            .padding(.bottom, 36)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: pages.count > 1 ? .always : .never))
                .indexViewStyle(.page(backgroundDisplayMode: .always))
                explorationMissionsCard(missions: missions, maxListHeight: 260)
                    .padding(.horizontal, 16)
            case .county:
                countyList
                explorationMissionsCard(missions: missions, maxListHeight: 260)
                    .padding(.horizontal, 16)
            case .districts:
                districtList(missions: missions)
            case .passport:
                RailPassportPage(records: records, railways: railways, world: world, language: language)
            }
            Text(verbatim: StationStampPassport.footer(in: language))
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
        }
        .background(Theme.background)
        .navigationTitle(Text(verbatim: StationStampPassport.summary(count: records.count, total: total, in: language)))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if records.stamps.isEmpty {
                showsMissions = true
            }
            arrangement = .first(stamps: records.count)
        }
        .onChange(of: arrangement) {
            // The missions, open for a new player, leave the counties no room.
            if arrangement == .county, records.stamps.isEmpty { showsMissions = false }
            if arrangement == .districts { districtsSeen = true }
        }
        .task(id: records.count) {
            journal = await StationPassportJournalStore.open(beside: records)
        }
        .task(id: railways == nil) {
            guard let railways else { return }
            total = StationStamps.total(in: railways)
        }
        .task(id: arrangement == .county && railways != nil && placeNames != nil) {
            guard arrangement == .county, counties == nil, let railways, let placeNames else { return }
            counties = await Task.detached(priority: .userInitiated) {
                StationStampCounties.counties(of: railways, in: placeNames)
            }.value
        }
    }

    /// The switch between the pages. Its row closure is sendable: it stands
    /// in a ViewThatFits, measured off the main thread (CRASH101).
    private func pagePicker(opened: StationDistrictJournalPresenter.Opened?) -> some View {
        let language = language
        return Picker(selection: $arrangement) {
            ForEach(StationStampPassport.Arrangement.allCases, id: \.self) { @Sendable choice in
                Text(verbatim: choice.title(opened: opened, in: language)).tag(choice)
            }
        } label: {
            Text(verbatim: language.text("Show", "顯示"))
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("stamps.arrangement")
    }

    /// Decision 1098: collapsible scenic rail Exploration Missions card woven
    /// directly into the Stamp Passport (zero new persistent HUD buttons).
    @ViewBuilder
    private func explorationMissionsCard(missions: [ExplorationBountyProgress], maxListHeight: CGFloat?) -> some View {
        let completedCount = missions.filter(\.isCompleted).count
        let partitioned = ExplorationBounty.partition(missions, world: world, stamps: records.stamps)
        let activeRegion = ExplorationBountyRegion.detect(for: world)
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) {
                    showsMissions.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "safari.fill")
                        .foregroundStyle(Theme.primary)
                    Text(verbatim: ExplorationBounty.summary(completed: completedCount, total: missions.count, in: language))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    if let activeRegion {
                        Text(verbatim: activeRegion.title(in: language))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Theme.primaryOnTint)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.primary.opacity(0.12), in: Capsule())
                    }
                    Spacer()
                    Image(systemName: showsMissions ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("stamps.exploration.toggle")

            if showsMissions {
                let listContent = VStack(alignment: .leading, spacing: 10) {
                    ForEach(partitioned.featured) { item in
                        ExplorationMissionRow(progress: item, language: language)
                    }
                    if !partitioned.otherRegions.isEmpty {
                        Button {
                            withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) {
                                showsOtherRegions.toggle()
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: showsOtherRegions ? "chevron.up.circle" : "globe")
                                    .font(.caption)
                                Text(verbatim: ExplorationBounty.otherRegionsToggle(
                                    expanded: showsOtherRegions,
                                    count: partitioned.otherRegions.count,
                                    in: language
                                ))
                                .font(.caption.weight(.medium))
                                Spacer()
                            }
                            .foregroundStyle(Theme.primary)
                            .padding(.top, 2)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("stamps.exploration.otherRegions")

                        if showsOtherRegions {
                            ForEach(partitioned.otherRegions) { item in
                                ExplorationMissionRow(progress: item, language: language)
                            }
                        }
                    }
                }
                if let maxListHeight {
                    ScrollView {
                        listContent
                    }
                    .frame(maxHeight: maxListHeight)
                } else {
                    listContent
                }
            }
        }
        .padding(12)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.panelBorder, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stamps.exploration.section")
    }

    /// Decision 2261: the districts' pages, the missions after them.
    @ViewBuilder
    private func districtList(missions: [ExplorationBountyProgress]) -> some View {
        if let journal {
            let home = StationDistrictJournalPresenter.homeRegion(world: world, stamps: records.stamps)
            ScrollView {
                VStack(spacing: 16) {
                    StationDistrictJournalList(journal: journal, home: home, language: language)
                    explorationMissionsCard(missions: missions, maxListHeight: nil)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
        } else {
            Spacer()
            ProgressView()
            Spacer()
        }
    }

    /// Decision 353: each county or city with a real station, how many of
    /// its stamps are collected and which, after the reference's
    /// `cityGroups`.
    @ViewBuilder
    private var countyList: some View {
        if let counties {
            List(StationStampCounties.groups(of: records.stamps, counties: counties)) { group in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(verbatim: group.name(in: language))
                            .fontWeight(.semibold)
                        Spacer()
                        Text(verbatim: group.total > 0 ? "\(group.collected.count)/\(group.total)" : "\(group.collected.count)")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(group.collected.isEmpty ? Theme.textSecondary : Theme.textPrimary)
                    }
                    if group.total > 0 {
                        ProgressView(value: Double(group.collected.count), total: Double(group.total))
                            .tint(Theme.primary)
                    }
                    if !group.collected.isEmpty {
                        Text(verbatim: group.collected.map { $0.name(in: language) }.joined(separator: language.text(", ", "、")))
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("stamps.county.\(group.county)")
            }
            .scrollContentBackground(.hidden)
        } else {
            Spacer()
            ProgressView()
            Spacer()
        }
    }
}

/// The link to the passport (decision 2304), in the achievements and the
/// goals: what is in it, and how many stamps.
struct StationPassportLinkLabel: View {
    let count: Int
    let language: DisplayLanguage

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: StationStampPassport.entryTitle(in: language))
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(verbatim: StationStampPassport.entryDetail(count: count, in: language))
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
        } icon: {
            Image(systemName: "fork.knife")
                .foregroundStyle(Theme.primary)
        }
        .frame(minHeight: 44)
    }
}

/// Decision 2304: the way to the districts and their food, for a player who
/// has not seen them yet.
private struct StationDistrictsPointer: View {
    let language: DisplayLanguage
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                Image(systemName: "fork.knife")
                    .foregroundStyle(Theme.primary)
                Text(verbatim: StationStampPassport.districtsPointer(in: language))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(minHeight: 44)
            .background(Theme.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("stamps.districts.pointer")
    }
}

/// One page of the passport: 0.73 as wide as it is tall (the reference's
/// page), its stamps laid out on it and its number at the foot.
private struct StationStampPage: View {
    let stamps: [StationStamp]
    let number: Int
    let language: DisplayLanguage

    var body: some View {
        let stamps = stamps
        let number = number
        let language = language
        let layout = StationStampPassport.layout(stamps.map(\.id))
        // A sendable closure, not main-actor code (CRASHSWEEP-3): SwiftUI
        // calls a GeometryReader's closure again whenever its size
        // changes, which its asynchronous renderer may do off the main
        // thread (CRASH101).
        GeometryReader { @Sendable proxy in
            StationStampPageFace(stamps: stamps, layout: layout, number: number, language: language, size: proxy.size)
        }
        .aspectRatio(0.73, contentMode: .fit)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.panelBorder, lineWidth: 1))
    }
}

/// ``StationStampPage``'s stamps and number at the size its reader gives.
private struct StationStampPageFace: View {
    let stamps: [StationStamp]
    let layout: [StationStampPassport.Placement]
    let number: Int
    let language: DisplayLanguage
    let size: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(stamps.indices, id: \.self) { index in
                let place = layout[index]
                let side = size.width * place.width / 100
                StationStampMark(stamp: stamps[index], language: language, side: side)
                    .rotationEffect(.degrees(place.angle))
                    .position(x: size.width * place.x / 100, y: size.height * place.y / 100)
            }
            Text(verbatim: number.formatted(.number.precision(.integerLength(2...))))
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.textSecondary)
                .position(x: size.width / 2, y: size.height - 14)
                .accessibilityHidden(true)
        }
    }
}

/// A station's stamp: its name in the game's language, the other
/// language's beneath it, and the date, inside a heavy and a thin border
/// of the railway's ink (``InkStampFrame``, as the trip stamps).
struct StationStampMark: View {
    let stamp: StationStamp
    let language: DisplayLanguage
    let side: CGFloat

    var body: some View {
        let ink = stamp.ink.color
        let other: DisplayLanguage = language.base == .english ? .traditionalChinese : .english
        let second = stamp.name(in: other)
        VStack(spacing: side * 0.03) {
            Text(verbatim: stamp.name(in: language))
                .font(.system(size: side * 0.2, weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
            if second != stamp.name(in: language) {
                Text(verbatim: second)
                    .font(.system(size: side * 0.1, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            Rectangle()
                .frame(height: max(1, side * 0.015))
                .padding(.horizontal, side * 0.08)
            Text(verbatim: StationStampPassport.dateLabel(stamp.earned))
                .font(.system(size: side * 0.09, weight: .bold, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .padding(side * 0.1)
        .frame(width: side, height: side)
        .overlay(
            RoundedRectangle(cornerRadius: side * 0.06, style: .continuous)
                .strokeBorder(ink, lineWidth: max(1, side * 0.012))
                .padding(side * 0.06)
        )
        .inkStamp(ink, cornerRadius: side * 0.1, lineWidth: max(2, side * 0.035))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(stamp.name(in: language)), \(StationStampPassport.dateLabel(stamp.earned))"))
        .accessibilityIdentifier("stamp.\(stamp.key)")
    }
}

extension StationStampInk {
    /// The theme colour of the ink (decision 348).
    var color: Color {
        switch self {
        case .navy: Theme.textPrimary
        case .amber: Theme.warning
        case .red: Theme.error
        case .teal: Theme.primary
        }
    }
}

/// One scenic rail exploration mission row inside the passport (decision 1098).
private struct ExplorationMissionRow: View {
    let progress: ExplorationBountyProgress
    let language: DisplayLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: progress.isCompleted ? "checkmark.circle.fill" : progress.mission.symbolName)
                    .font(.subheadline)
                    .foregroundStyle(progress.isCompleted ? Theme.success : Theme.primary)
                Text(verbatim: progress.mission.title(in: language))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 4)
                if progress.isCompleted {
                    Text(verbatim: ExplorationBounty.completedLabel(in: language))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.successOnTint)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Theme.success.opacity(0.14), in: Capsule())
                } else {
                    Text(verbatim: progress.counterText)
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Text(verbatim: progress.mission.description(in: language))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            ProgressView(value: progress.fraction, total: 1.0)
                .tint(progress.isCompleted ? Theme.success : Theme.primary)
            HStack(spacing: 4) {
                Text(verbatim: progress.mission.region.title(in: language))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Theme.textSecondary)
                Text(verbatim: "·")
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
                Text(verbatim: progress.nextHint(in: language))
                    .font(.caption2)
                    .foregroundStyle(progress.isCompleted ? Theme.success : Theme.textSecondary)
                    .lineLimit(2)
            }
        }
        .padding(10)
        .background(Theme.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("stamps.exploration.mission.\(progress.id)")
    }
}

/// Decision 2261: a region's lines, each with its badge's progress and its
/// stations' cards; a line folds away with a tap.
private struct StationDistrictJournalList: View {
    let journal: StationPassportJournalStore.Opened
    let home: PassportRegionCode?
    let language: DisplayLanguage
    @State private var region: PassportRegionCode
    @State private var folded: Set<String> = []

    init(journal: StationPassportJournalStore.Opened, home: PassportRegionCode?, language: DisplayLanguage) {
        self.journal = journal
        self.home = home
        self.language = language
        _region = State(initialValue: StationDistrictJournalPresenter.firstRegion(home: home))
    }

    var body: some View {
        let shown = StationDistrictJournalPresenter(payload: journal.payload, region: region, language: language)
        let language = language
        let folded = $folded
        // The rows' closures are sendable, not main-actor code: a lazy stack
        // builds its cells as it lays them out (CRASHSWEEP-2).
        LazyVStack(alignment: .leading, spacing: 12) {
            if let notice = journal.notice {
                Label {
                    Text(verbatim: StationDistrictJournalPresenter.text(of: notice, in: language))
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.footnote)
                .foregroundStyle(Theme.warning)
                .accessibilityIdentifier("stamps.districts.notice")
            }
            if let note = StationDistrictJournalPresenter.elsewhereNote(home: home, in: language) {
                Text(verbatim: note)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityIdentifier("stamps.districts.elsewhere")
            }
            if StationDistrictJournalPresenter.regions.count > 1 {
                Picker(selection: $region) {
                    ForEach(StationDistrictJournalPresenter.regions, id: \.self) { @Sendable choice in
                        Text(verbatim: StationDistrictJournalPresenter.title(of: choice, in: language)).tag(choice)
                    }
                } label: {
                    Text(verbatim: language.text("Show", "顯示"))
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("stamps.districts.region")
            }
            Text(verbatim: shown.summary)
                .font(.subheadline.monospacedDigit().weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityIdentifier("stamps.districts.summary")
            ForEach(shown.lines) { @Sendable line in
                StationDistrictLineSection(line: line, folded: folded, language: language)
            }
        }
        .padding(.top, 4)
    }
}

/// A line's header and, unless it is folded away, its stations' cards.
private struct StationDistrictLineSection: View {
    let line: StationDistrictJournalPresenter.Line
    @Binding var folded: Set<String>
    let language: DisplayLanguage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            StationDistrictLineHeader(line: line, isFolded: folded.contains(line.id), language: language) {
                withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) {
                    folded.formSymmetricDifference([line.id])
                }
            }
            if !folded.contains(line.id) {
                ForEach(line.cards) { @Sendable card in
                    StationDistrictCard(card: card)
                }
            }
        }
    }
}

/// A line's name, how far its badge is, and the fold.
private struct StationDistrictLineHeader: View {
    let line: StationDistrictJournalPresenter.Line
    let isFolded: Bool
    let language: DisplayLanguage
    let toggle: () -> Void

    var body: some View {
        let tint = line.isEarned ? Theme.success : Theme.primary
        Button(action: toggle) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: line.isEarned ? "rosette" : "tram.fill")
                        .foregroundStyle(tint)
                    Text(verbatim: line.name)
                        .font(.headline)
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 4)
                    Image(systemName: isFolded ? "chevron.down" : "chevron.up")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                ProgressView(value: line.fraction)
                    .tint(tint)
                Text(verbatim: line.progress)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(line.isEarned ? Theme.success : Theme.textSecondary)
            }
            .multilineTextAlignment(.leading)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: line.accessibilityLabel))
        .accessibilityValue(Text(verbatim: isFolded ? language.text("Collapsed", "已收合") : language.text("Expanded", "已展開")))
        .accessibilityIdentifier("stamps.districts.line.\(line.id)")
    }
}

/// A station's card: its steps, its district and food, and how to get on.
private struct StationDistrictCard: View {
    let card: StationDistrictJournalPresenter.Card

    var body: some View {
        let tint = card.isComplete ? Theme.success : card.stage == .locked ? Theme.textSecondary : Theme.primary
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: card.symbolName)
                    .foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: card.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(verbatim: card.lineName)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 4)
                Text(verbatim: card.stateTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Theme.chip, in: Capsule())
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { steps }
                VStack(alignment: .leading, spacing: 4) { steps }
            }
            Text(verbatim: card.place)
                .font(.footnote)
                .foregroundStyle(Theme.textPrimary)
            Label {
                Text(verbatim: card.food)
            } icon: {
                Image(systemName: "fork.knife")
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.textPrimary)
            if let story = card.foodStory {
                Text(verbatim: story)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
            if let clue = card.clue {
                Label {
                    Text(verbatim: clue)
                } icon: {
                    Image(systemName: "lightbulb.fill")
                }
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.panelBorder, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: card.accessibilityLabel))
        .accessibilityIdentifier("stamps.districts.station.\(card.id)")
    }

    private var steps: some View {
        // Sendable: the card's two layouts stand in a ViewThatFits (CRASH101).
        ForEach(card.steps) { @Sendable step in
            StationDistrictStep(step: step)
        }
    }
}

/// One of a card's steps, ticked once it is done.
private struct StationDistrictStep: View {
    let step: StationDistrictJournalPresenter.Step

    var body: some View {
        Label {
            Text(verbatim: step.title)
        } icon: {
            Image(systemName: step.isDone ? "checkmark.circle.fill" : "circle")
        }
        .font(.caption)
        .foregroundStyle(step.isDone ? Theme.success : Theme.textSecondary)
    }
}
