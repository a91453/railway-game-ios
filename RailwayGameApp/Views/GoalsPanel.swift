import GameCore
import GamePresentation
import SwiftUI

/// The scenario's goals (decision 86): its title and where it stands, each
/// goal with how far it is and the day it was met, and the days each
/// rating needs. Opened from the game menu and the economy panel, and by
/// itself when the scenario ends while playing. Everything shown is read
/// from `session.world`; the words come from GamePresentation.
struct GoalsPanel: View {
    let session: GameSession
    /// The achievements unlocked (decision 181), for the rank's link.
    var achievements: AchievementRecords?
    /// The station stamps (decision 353), for the passport's link.
    var stamps: StationStampRecords? = nil
    /// Decision 788: the winter event's badges, for its card.
    var winterEvent: WinterEventRecords? = nil
    /// Decision 2173: the opening festival's badges, for its card.
    var openingEvent: OpeningEventRecords? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                GoalsSections(session: session, achievements: achievements, stamps: stamps, winterEvent: winterEvent, openingEvent: openingEvent)
            }
            .navigationTitle(Text(verbatim: session.world.scenarioTitle(in: session.language) ?? session.language.text("Goals", "目標")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(verbatim: session.language.text("Done", "完成"))
                    }
                    .accessibilityIdentifier("goals.done")
                }
            }
        }
    }
}

/// Decision 683: what the city on the map is, its size by its residents and
/// its kind by its jobs, and how many more residents the next size needs.
/// Read when the panel opens and once a game day, not every tick: it reads
/// the whole land.
struct CityTitleSection: View {
    let session: GameSession
    @State private var title: CityTitle?
    @State private var isRead = false

    private var today: Int64 {
        session.world.clock.now.seconds / GameTime.secondsPerDay
    }

    var body: some View {
        let language = session.language
        Section {
            if let title {
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: title.headline(in: language))
                            .fontWeight(.semibold)
                        Text(verbatim: title.detail(in: language))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(Theme.textSecondary)
                    }
                } icon: {
                    Image(systemName: "building.2.fill")
                        .foregroundStyle(Theme.primary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("goals.cityTitle")
            } else if isRead {
                Text(verbatim: CityTitle.emptyText(in: language))
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityIdentifier("goals.cityTitle")
            } else {
                ProgressView()
            }
        } header: {
            Text(verbatim: language.text("The city", "城市"))
        } footer: {
            Text(verbatim: CityTitle.helpText(in: language))
        }
        // Read again after a command too (review L17-11): a station built
        // or land bought with the panel open adds residents at once.
        .task(id: CityTitleReading(day: today, commands: session.commandRevision)) {
            title = CityTitle(world: session.world)
            isRead = true
        }
    }
}

/// What the city's title was read for: the day and the commands so far.
private struct CityTitleReading: Hashable {
    let day: Int64
    let commands: Int
}

/// The goals panel's sections, also shown in the economy panel.
struct GoalsSections: View {
    let session: GameSession
    var achievements: AchievementRecords?
    var stamps: StationStampRecords? = nil
    var winterEvent: WinterEventRecords? = nil
    var openingEvent: OpeningEventRecords? = nil

    var body: some View {
        let language = session.language
        let world = session.world
        // Decision 788: the winter event's card, while it is on.
        if let winterEvent, WinterEvent.isOn(at: Date()) {
            WinterEventSection(session: session, records: winterEvent)
        }
        // Decision 2173: the opening festival's, while it is on.
        if let openingEvent, OpeningEvent.isOn(at: EventClock.now) {
            OpeningEventSection(session: session, records: openingEvent, stamps: stamps?.count ?? 0)
        }
        // A free game's next steps, first.
        if let steps = session.nextSteps {
            NextStepsSection(steps: steps, language: language)
        }
        // Decision 183: the city's requests, in a free game.
        if world.hasCityRequests {
            CityRequestsSection(session: session)
        }
        if world.scenario == nil {
            // Decision 1072: optional long-term career goal.
            if let career = session.careerGoalProgress {
                CareerGoalSection(session: session, progress: career)
            }
            // Decision 181: a free game's long-term goal.
            CompanyRankSection(session: session, achievements: achievements, stamps: stamps)
        } else {
            Section {
                if let status = world.scenarioStatusText(in: language) {
                    Label {
                        Text(verbatim: status)
                            .fontWeight(.semibold)
                    } icon: {
                        Image(systemName: icon(of: world.scenario?.outcome))
                            .foregroundStyle(tint(of: world.scenario?.outcome))
                    }
                    .accessibilityIdentifier("goals.status")
                }
                // Decision 175: the days left before the red ends it.
                if let days = world.insolvencyCountdown {
                    Label {
                        Text(verbatim: insolvencyCountdownText(days, in: language) + language.text(
                            ": cash has been below zero at midnight",
                            "：午夜現金仍低於零"
                        ))
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.error)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Theme.error)
                    }
                    .accessibilityIdentifier("goals.insolvency")
                }
                if let story = world.scenario.flatMap({ Challenge.named($0.scenario.id) })?.story(in: language) {
                    Text(verbatim: story)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
                // Decision 387: how it ended, in its story's words.
                if let ending = world.scenario.flatMap({ ChallengeStory.named($0.scenario.id) })?.ending(in: world) {
                    HStack(alignment: .top, spacing: 10) {
                        StoryPortrait(speaker: ending.speaker, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: ending.speaker.name(in: language))
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Theme.primary)
                            Text(verbatim: ending.text(in: language))
                                .font(.footnote)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("goals.ending")
                }
            } footer: {
                if let ratings = world.scenarioRatingsText(in: language) {
                    Text(verbatim: ratings)
                }
            }
            Section {
                ForEach(Array(world.goalProgress(in: language).enumerated()), id: \.offset) { _, goal in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Image(systemName: goal.metOnDay == nil ? "circle" : "checkmark.circle.fill")
                                .foregroundStyle(goal.metOnDay == nil ? Theme.textSecondary : Theme.success)
                            Text(verbatim: goal.title)
                                .fontWeight(.semibold)
                            Spacer()
                            if let day = goal.metOnDay {
                                Text(verbatim: language.text("Day \(day)", "第 \(day) 天"))
                                    .font(.caption)
                                    .foregroundStyle(Theme.success)
                            }
                        }
                        ProgressView(value: goal.fraction)
                            .tint(goal.metOnDay == nil ? Theme.primary : Theme.success)
                        Text(verbatim: goal.detail)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .monospacedDigit()
                    }
                    .font(.footnote)
                    .padding(.vertical, 2)
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text(verbatim: language.text("Goals", "目標"))
            } footer: {
                Text(verbatim: language.text(
                    "Goals are checked every midnight. After a challenge ends, the game goes on.",
                    "每天午夜檢查目標。挑戰結束之後可以繼續玩下去。"
                ))
            }
            TodaySettlementsSection(session: session)
        }
        // Decision 683: the city's size and kind, in every game.
        CityTitleSection(session: session)
    }

    private func icon(of outcome: ScenarioOutcome?) -> String {
        switch outcome {
        case .completed?: "medal.fill"
        case .failed?: "xmark.octagon.fill"
        case nil: "flag.fill"
        }
    }

    private func tint(of outcome: ScenarioOutcome?) -> Color {
        switch outcome {
        case .completed?: Theme.success
        case .failed?: Theme.error
        case nil: Theme.primary
        }
    }
}

/// The city's requests (decision 183): the trust and the subsidies, the
/// requests in hand with their progress and days left, the month's offers
/// to take on or turn down, and the last results. "Show on map" takes the
/// map to the place asked about.
struct CityRequestsSection: View {
    let session: GameSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let language = session.language
        let world = session.world
        let rows = world.cityRequestRows(in: language, placeNames: session.placeNames)
        let room = (world.cityRequests?.active.count ?? 0) < (world.cityRequests?.capacity ?? 0)
        Section {
            if let trust = world.cityTrustText(in: language) {
                Text(verbatim: trust)
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("requests.trust")
            }
            if let subsidy = world.citySubsidyText(in: language) {
                Text(verbatim: subsidy)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
            }
            if rows.isEmpty {
                Text(verbatim: language.text("No requests this month. New ones come on the 1st.", "這個月沒有委託，下個月 1 日會有新的。"))
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
            ForEach(rows) { row in
                requestRow(row, room: room, language: language)
            }
            ForEach(world.cityRequestResults(in: language, placeNames: session.placeNames).prefix(5)) { result in
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: result.title)
                        Text(verbatim: result.text)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                } icon: {
                    Image(systemName: result.succeeded ? "checkmark.seal.fill" : "xmark.circle")
                        .foregroundStyle(result.succeeded ? Theme.success : Theme.textSecondary)
                }
                .font(.footnote)
            }
        } header: {
            Text(verbatim: language.text("City requests", "委託案"))
        } footer: {
            Text(verbatim: world.cityRequestsHelp(in: language))
        }
    }

    private func requestRow(_ row: CityRequestRow, room: Bool, language: DisplayLanguage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: row.isActive ? "hourglass" : "envelope.badge")
                    .foregroundStyle(row.isActive ? Theme.primary : Theme.textSecondary)
                Text(verbatim: row.title)
                    .fontWeight(.semibold)
                Spacer()
                Text(verbatim: row.rewardText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.success)
                    .monospacedDigit()
            }
            Text(verbatim: row.detail)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            if row.isActive {
                ProgressView(value: Double(row.progress) / 1_000)
                    .tint(Theme.primary)
            }
            HStack {
                Text(verbatim: row.progressText + " · " + row.daysLeftText)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
                Spacer()
            }
            HStack(spacing: 12) {
                if !row.isActive {
                    Button {
                        session.acceptRequest(row.id)
                    } label: {
                        Text(verbatim: language.text("Take on", "承接"))
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!room)
                    .accessibilityIdentifier("requests.accept.\(row.id)")
                }
                Button(role: row.isActive ? ButtonRole.destructive : nil) {
                    session.declineRequest(row.id)
                } label: {
                    Text(verbatim: row.isActive ? language.text("Give up", "放棄") : language.text("Turn down", "婉拒"))
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("requests.decline.\(row.id)")
                if row.location != nil {
                    Button {
                        // Decision 246: pointed out there, ringed, with
                        // its card.
                        session.showRequestOnMap(row.id)
                        dismiss()
                    } label: {
                        Label {
                            Text(verbatim: language.text("Show on map", "在地圖上看"))
                        } icon: {
                            Image(systemName: "mappin.and.ellipse")
                        }
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("requests.show.\(row.id)")
                }
            }
            .font(.caption)
        }
        .font(.footnote)
        .padding(.vertical, 2)
    }
}

/// The company's rank (decision 181): the score and title, each measure's
/// bar, what the next title needs, the next tile of the map, three next
/// milestones and the next town to reach. Measured when the panel opens
/// and once a game day, not every tick: the people served and the town
/// read the whole land.
struct CompanyRankSection: View {
    let session: GameSession
    let achievements: AchievementRecords?
    /// Decision 353: the passport's link beside the achievements'.
    var stamps: StationStampRecords? = nil
    @State private var rank: CompanyRank?
    @State private var town: UnservedCluster?
    /// What the achievements read, measured with the rank.
    @State private var facts: AchievementFacts?
    @Environment(\.dismiss) private var dismiss

    private var today: Int64 {
        session.world.clock.now.seconds / GameTime.secondsPerDay
    }

    var body: some View {
        let language = session.language
        Section {
            // Decision 200: a game with unlimited funds is not ranked.
            if session.world.economy.unlimitedFunds {
                Text(verbatim: GameEconomy.uncountedText(in: language))
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityIdentifier("goals.uncounted")
            } else if session.world.ruleModifiers.easesTheGame {
                // Decision 2257: nor is one with easier money rules.
                Text(verbatim: GameEconomy.easedRulesUncountedText(in: language))
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityIdentifier("goals.uncounted")
            } else if let rank {
                // Decision 224 (1C): the titles as a line, the company's
                // train where it stands.
                PromotionLineView(line: PromotionLine(rank: rank), language: language)
                VStack(alignment: .leading, spacing: 4) {
                    Label {
                        Text(verbatim: rank.headline(in: language))
                            .fontWeight(.semibold)
                    } icon: {
                        Image(systemName: rank.title == .tycoon ? "crown.fill" : "person.crop.circle.badge.checkmark")
                            .foregroundStyle(Theme.primary)
                    }
                    Text(verbatim: rank.nextTitleText(in: language))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("goals.rank")
                // Decision 224 (1C): the seven measures as a train's cars.
                ScoreTrainView(rank: rank, language: language)
                    .accessibilityIdentifier("goals.scoreTrain")
            } else {
                ProgressView()
            }
        } header: {
            Text(verbatim: language.text("Company rank", "公司評等"))
        } footer: {
            Text(verbatim: language.text(
                "Rises with your best day's riders, track, stations, net worth, people near stations, operating ratio and trains on time.",
                "最佳單日旅客、路網長度、車站數、淨值、車站附近的住戶、營業比與準點率越好，評等越高。"
            ))
        }
        .task(id: today) {
            rank = CompanyRank(world: session.world, highestTitle: session.news.highestCompanyTitle)
            town = UnservedCluster.largest(in: session.world)
            if achievements != nil { facts = AchievementFacts(world: session.world) }
        }
        .onChange(of: session.news.highestCompanyTitle) { _, highest in
            if let existing = rank {
                rank = CompanyRank(figures: existing.figures, highestTitle: highest)
            }
        }
        // Decision 224 (1C): today's trips under the rank.
        TodaySettlementsSection(session: session)
        if let rank {
            Section {
                if let tiles = session.mapExpansionText {
                    Label {
                        Text(verbatim: tiles)
                    } icon: {
                        Image(systemName: "square.grid.3x3.topleft.filled")
                    }
                    .font(.footnote)
                }
                ForEach(rank.milestones(), id: \.measure) { milestone in
                    Label {
                        Text(verbatim: milestone.text(in: language))
                            .monospacedDigit()
                    } icon: {
                        Image(systemName: "flag")
                    }
                    .font(.footnote)
                }
                if let town {
                    Button {
                        session.lookAt(town.center)
                        dismiss()
                    } label: {
                        Label {
                            Text(verbatim: town.suggestionText(in: session.world, language: language))
                        } icon: {
                            Image(systemName: "location.magnifyingglass")
                        }
                        .font(.footnote)
                    }
                    .accessibilityIdentifier("goals.nextTown")
                }
                if let achievements, session.world.moneyRulesCountNoFeats {
                    // Decision 200: the entry is greyed and says why; since
                    // decision 2257 for easier money rules too.
                    Label {
                        Text(verbatim: session.world.economy.unlimitedFunds
                            ? language.text(
                                "Achievements \(achievements.count)/\(Achievement.all.count): not counted with unlimited funds",
                                "成就 \(achievements.count)/\(Achievement.all.count)：資金無限的局不計成就"
                            )
                            : language.text(
                                "Achievements \(achievements.count)/\(Achievement.all.count): not counted with easier money rules",
                                "成就 \(achievements.count)/\(Achievement.all.count)：收支規則較輕鬆時不計成就"
                            ))
                    } icon: {
                        Image(systemName: "rosette")
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityIdentifier("goals.achievements")
                } else if let achievements {
                    NavigationLink {
                        AchievementsView(language: language, records: achievements, facts: facts)
                    } label: {
                        Label {
                            Text(verbatim: language.text(
                                "Achievements \(achievements.count)/\(Achievement.all.count)",
                                "成就 \(achievements.count)/\(Achievement.all.count)"
                            ))
                        } icon: {
                            Image(systemName: "rosette")
                        }
                        .font(.footnote)
                    }
                    .accessibilityIdentifier("goals.achievements")
                }
                // Decision 353: the passport too, which a game with
                // unlimited funds still fills (decision 348).
                if let stamps {
                    NavigationLink {
                        StationStampPassportView(
                            language: language, records: stamps, railways: session.railways, placeNames: session.placeNames, world: session.world
                        )
                    } label: {
                        Label {
                            Text(verbatim: StationStampPassport.summary(count: stamps.count, total: nil, in: language))
                        } icon: {
                            Image(systemName: "seal")
                        }
                        .font(.footnote)
                    }
                    .accessibilityIdentifier("goals.stamps")
                }
            } header: {
                Text(verbatim: language.text("Next steps", "下一步"))
            }
        }
    }
}

/// The new game page's challenges (decision 86; decision 381 moved them
/// there from the start screen): the week's (decision 87),
/// then the others, each with its story, goals, ratings and the player's
/// best; choosing one starts a new game on a blank map with it.
struct ChallengePicker: View {
    let launcher: GameLauncher
    @Environment(\.dismiss) private var dismiss
    /// The week when the picker opened.
    @State private var weekly = WeeklyChallenge(containing: Date())

    var body: some View {
        let language = launcher.language
        NavigationStack {
            List {
                Section {
                    Button {
                        dismiss()
                        launcher.startWeeklyChallenge()
                    } label: {
                        card(weekly.challenge, in: language)
                    }
                    .accessibilityIdentifier("challenge.weekly")
                } header: {
                    Text(verbatim: language.text("This week", "本週"))
                } footer: {
                    Text(verbatim: language.text(
                        "Everyone gets the same map until Sunday night, Taiwan time: \(weekly.daysLeft(from: Date())) days left.",
                        "到台灣時間週日午夜前，大家都玩同一張地圖：還剩 \(weekly.daysLeft(from: Date())) 天。"
                    ))
                }
                // Decision 90: Taiwan's railway history, on real maps that
                // wait for the real-world data.
                Section {
                    ForEach(Challenge.history) { challenge in
                        Button {
                            dismiss()
                            launcher.startChallenge(challenge)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                card(challenge, in: language)
                                if challenge.map == .pingxi {
                                    Label {
                                        Text(verbatim: PingxiChallenge.festivalText(in: language))
                                    } icon: {
                                        Image(systemName: "sparkles")
                                    }
                                    .font(.caption)
                                    .foregroundStyle(Theme.primary)
                                } else if challenge.map == .liuMingchuan {
                                    // Decision 153: its milestones and era.
                                    Label {
                                        Text(verbatim: LiuMingchuanChallenge.milestonesText(in: language))
                                    } icon: {
                                        Image(systemName: "flag.checkered")
                                    }
                                    .font(.caption)
                                    .foregroundStyle(Theme.primary)
                                } else if case .branchLine(let id) = challenge.map, let line = BranchLineChallenge.line(id) {
                                    // Decision 289: its milestones and sights.
                                    Label {
                                        Text(verbatim: line.cardText(in: language))
                                    } icon: {
                                        Image(systemName: "tram")
                                    }
                                    .font(.caption)
                                    .foregroundStyle(Theme.primary)
                                }
                            }
                        }
                        .disabled(launcher.railways == nil)
                        .accessibilityIdentifier("challenge.\(challenge.id)")
                    }
                } header: {
                    Text(verbatim: language.text("Taiwan railway history", "台灣鐵道史"))
                } footer: {
                    Text(verbatim: launcher.railways == nil
                        ? language.text("Waiting for the real-world data.", "正在等待實景資料。")
                        : language.text("On a map of the real place.", "在真實地點的地圖上開局。"))
                }
                Section {
                    ForEach(Challenge.sandbox) { challenge in
                        Button {
                            dismiss()
                            launcher.startChallenge(challenge)
                        } label: {
                            card(challenge, in: language)
                        }
                        .accessibilityIdentifier("challenge.\(challenge.id)")
                    }
                } header: {
                    Text(verbatim: language.text("Challenges", "挑戰"))
                } footer: {
                    Text(verbatim: language.text("A new map each time.", "每次都是新的地圖。"))
                }
            }
            .navigationTitle(Text(verbatim: language.text("Challenges", "挑戰")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(verbatim: language.text("Cancel", "取消"))
                    }
                }
            }
        }
    }

    private func card(_ challenge: Challenge, in language: DisplayLanguage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: challenge.title(in: language))
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
            Text(verbatim: challenge.story(in: language))
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            ForEach(challenge.goalsText(in: language), id: \.self) { goal in
                Label {
                    Text(verbatim: goal)
                } icon: {
                    Image(systemName: "flag")
                }
                .font(.footnote)
                .foregroundStyle(Theme.textPrimary)
            }
            Text(verbatim: challenge.ratingsText(in: language))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            if let best = launcher.records.best[challenge.id] {
                Label {
                    Text(verbatim: best.text(in: language))
                } icon: {
                    Image(systemName: "medal.fill")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.success)
            }
        }
        .padding(.vertical, 4)
    }
}

/// The lessons (decision 266): one card each, in order, with the stars it
/// was passed with; a lesson opens once the one before it is passed.
struct LessonPicker: View {
    let launcher: GameLauncher
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let language = launcher.language
        NavigationStack {
            List {
                // Decision 266, later: every lesson passed, the way on is
                // free play, where every tool is open.
                if launcher.passedEveryLesson {
                    Section {
                        Label {
                            Text(verbatim: language.text(
                                "Every lesson passed. Free play has every tool from the start.",
                                "全部關卡都過了。自由模式一開始就有全部的工具。"
                            ))
                        } icon: {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundStyle(Theme.accent)
                        }
                        .font(.subheadline)
                        .foregroundStyle(Theme.textPrimary)
                        .accessibilityIdentifier("lessons.allPassed")
                        Button {
                            dismiss()
                            launcher.startNewGame()
                        } label: {
                            Text(verbatim: language.text("Start Free Play", "開始自由模式"))
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(ThemeProminentButtonStyle())
                        .accessibilityIdentifier("lessons.freePlay")
                    }
                }
                Section {
                    ForEach(Lesson.all) { lesson in
                        card(lesson, in: language)
                    }
                } footer: {
                    Text(verbatim: language.text(
                        "Each lesson teaches one thing in a short game. Pass one to open the next. Free play has every tool from the start.",
                        "每一關用一場短短的遊戲教一件事，過關就開下一關。自由模式一開始就有全部的工具。"
                    ))
                }
            }
            .navigationTitle(Text(verbatim: language.text("Lessons", "入門")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(verbatim: language.text(
                        "Lessons · ★ \(launcher.lessonStarTotal)/\(3 * Lesson.all.count)",
                        "入門 · ★ \(launcher.lessonStarTotal)/\(3 * Lesson.all.count)"
                    ))
                    .font(.headline)
                    .accessibilityIdentifier("lessons.title")
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(verbatim: language.text("Cancel", "取消"))
                    }
                }
            }
        }
    }

    private func card(_ lesson: Lesson, in language: DisplayLanguage) -> some View {
        let isOpen = launcher.isOpen(lesson)
        let stars = launcher.stars(of: lesson)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: "\(lesson.number)")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(Theme.onPrimary)
                    .frame(width: 28, height: 28)
                    .background(isOpen ? Theme.primary : Theme.textSecondary, in: Circle())
                Text(verbatim: lesson.challenge.title(in: language))
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 0)
                LessonStars(count: stars)
                    .accessibilityLabel(Text(verbatim: language.text("\(stars) of 3 stars", "3 顆星中的 \(stars) 顆")))
            }
            Text(verbatim: lesson.challenge.story(in: language))
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            Label {
                Text(verbatim: lesson.teaches(in: language))
            } icon: {
                Image(systemName: "graduationcap")
            }
            .font(.footnote)
            .foregroundStyle(Theme.textPrimary)
            ForEach(lesson.challenge.goalsText(in: language), id: \.self) { goal in
                Label {
                    Text(verbatim: goal)
                } icon: {
                    Image(systemName: "flag")
                }
                .font(.footnote)
                .foregroundStyle(Theme.textPrimary)
            }
            Text(verbatim: lesson.starsText(in: language))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            if isOpen {
                Button {
                    dismiss()
                    launcher.startLesson(lesson)
                } label: {
                    Text(verbatim: stars > 0 ? language.text("Play Again", "再玩一次") : language.text("Start", "開始"))
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(ThemeProminentButtonStyle())
                .accessibilityIdentifier("lesson.\(lesson.number).start")
            } else {
                Label {
                    Text(verbatim: language.text("Pass lesson \(lesson.number - 1) to open it.", "先通過第 \(lesson.number - 1) 關。"))
                } icon: {
                    Image(systemName: "lock.fill")
                }
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lesson.\(lesson.number)")
    }
}

/// Three stars, `count` of them filled (decision 266): SF Symbols, as the
/// interface's icons are (decision 121).
struct LessonStars: View {
    let count: Int
    var shown = 3

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { index in
                Image(systemName: index < count && index < shown ? "star.fill" : "star")
                    .foregroundStyle(index < count && index < shown ? Theme.accent : Theme.textSecondary)
            }
        }
        .font(.subheadline)
    }
}

/// How a lesson ended (decision 266): its stars, lit one after another
/// (`MotionRule.pop`, 0.15 s apart, at once with Reduce Motion), and the
/// next lesson, the same again, or the game played on; decision 1890: or,
/// under the next lesson, the player's own game it was started from.
struct LessonResultCard: View {
    let result: LessonResult
    let language: DisplayLanguage
    let next: () -> Void
    let again: () -> Void
    let keepPlaying: () -> Void
    /// Decision 1890: back to the game the lesson was started from
    /// (``GameLauncher/gameBeforeLesson``); `nil` when there is none.
    var back: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lit = 0

    var body: some View {
        // Decision 1942: it scrolls where the card is taller than the sheet
        // (a phone on its side, the largest text), however many buttons it
        // has, and stands in the middle where it is not.
        ScrollView {
            card.frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center, for: .alignment)
        // A light tap as each star lights; one for them all with Reduce
        // Motion, none without a star.
        .sensoryFeedback(.impact(weight: .light), trigger: lit)
        .task {
            guard !reduceMotion else {
                lit = result.stars
                return
            }
            for star in 1...max(1, result.stars) where star <= result.stars {
                try? await Task.sleep(for: .milliseconds(150))
                withAnimation(MotionRule.pop.layout(reduceMotion: reduceMotion)) { lit = star }
            }
        }
    }

    private var card: some View {
        VStack(spacing: 14) {
            Text(verbatim: result.title(in: language))
                .font(.title2.weight(.bold))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityIdentifier("lessonResult.title")
            LessonStars(count: result.stars, shown: lit)
                .font(.largeTitle)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: language.text("\(result.stars) of 3 stars", "3 顆星中的 \(result.stars) 顆")))
                .accessibilityIdentifier("lessonResult.stars")
            Text(verbatim: result.detail(in: language))
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            if back != nil {
                Text(verbatim: LessonResult.backNote(in: language))
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            if result.next != nil {
                Button(action: next) {
                    Text(verbatim: language.text("Next Lesson", "下一關"))
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(ThemeProminentButtonStyle())
                .accessibilityIdentifier("lessonResult.next")
            }
            if let back {
                Button(action: back) {
                    Text(verbatim: LessonResult.backText(in: language))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityHint(Text(verbatim: LessonResult.backNote(in: language)))
                .accessibilityIdentifier("lessonResult.back")
            }
            Button(action: again) {
                Text(verbatim: language.text("Play Again", "再玩一次"))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("lessonResult.again")
            Button(action: keepPlaying) {
                Text(verbatim: language.text("Keep Playing", "繼續玩"))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier("lessonResult.keepPlaying")
        }
        .padding(24)
        .frame(maxWidth: 360)
    }
}

/// Decision 788: the winter event's card, while it is on by the device's
/// date: this week's mission and whether the network meets it, and the
/// season's five badges. The badges' drawings are SF Symbols until the
/// studio's are made. Read when the panel opens and once a game day.
struct WinterEventSection: View {
    let session: GameSession
    let records: WinterEventRecords
    @State private var facts: WinterMissionFacts?

    private var today: Int64 {
        session.world.clock.now.seconds / GameTime.secondsPerDay
    }

    var body: some View {
        let language = session.language
        let now = Date()
        let state = WinterEvent.phase(at: now)
        let season = state.season
        Section {
            if case .week(let week) = state.phase, let mission = WinterMission.of(week: week) {
                missionRow(mission, week: week, season: season, language: language)
            } else {
                Text(verbatim: language.text(
                    "The event ends on 6 January. Here are the badges you earned.",
                    "活動 1/6 結束，這是你拿到的徽章。"
                ))
                .font(.footnote)
            }
            if let season {
                badgesRow(season: season, language: language)
                if WinterMission.all.contains(where: { $0.unlocksLivery && records.hasEarned($0, season: season) }) {
                    Label {
                        Text(verbatim: language.text("The Christmas livery is yours to keep.", "聖誕塗裝已永久解鎖。"))
                    } icon: {
                        Image(systemName: "paintbrush.fill")
                            .foregroundStyle(Theme.primary)
                    }
                    .font(.footnote)
                }
                if records.hasAllBadges(season: season) {
                    Label {
                        Text(verbatim: language.text(
                            "All five badges: the winter keepsake card is yours.",
                            "五枚徽章都到手了，獲得冬季紀念卡。"
                        ))
                        .fontWeight(.semibold)
                    } icon: {
                        Image(systemName: "star.fill")
                            .foregroundStyle(Theme.primary)
                    }
                    .accessibilityIdentifier("goals.winter.keepsake")
                }
            }
        } header: {
            Text(verbatim: language.text("Winter Event \(WinterEvent.periodText)", "冬季活動 \(WinterEvent.periodText)"))
        } footer: {
            Text(verbatim: language.text(
                "A mission each week: finish it within its week for its badge. Badges stay on this device, in every game.",
                "每週一個任務，在那一週內完成就拿到徽章。徽章留在這台裝置上，開新遊戲也還在。"
            ))
        }
        .task(id: today) {
            facts = WinterMissionFacts(world: session.world, liveried: session.christmasLiveryLines)
        }
    }

    private func missionRow(_ mission: WinterMission, week: Int, season: Int?, language: DisplayLanguage) -> some View {
        let earned = season.map { records.hasEarned(mission, season: $0) } ?? false
        let met = facts.map { mission.isMet(by: $0) } ?? false
        return Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: language.text(
                    "Week \(week) (\(WinterEvent.datesText(ofWeek: week))): \(mission.title(in: language))",
                    "第 \(week) 週（\(WinterEvent.datesText(ofWeek: week))）：\(mission.title(in: language))"
                ))
                .fontWeight(.semibold)
                Text(verbatim: mission.how(in: language, facts: facts))
                    .font(.footnote)
                if earned {
                    Text(verbatim: language.text("Done: badge earned.", "已完成，拿到徽章。"))
                        .font(.caption)
                        .foregroundStyle(Theme.success)
                } else if let facts, let progress = mission.progress(of: facts) {
                    Text(verbatim: "\(progress.now.groupedText) / \(progress.need.groupedText)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                } else if met {
                    Text(verbatim: language.text("Met: the badge comes at midnight.", "已達成，午夜就會拿到徽章。"))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        } icon: {
            // Decision 814: the week's badge, in colour once earned.
            Image(decorative: mission.badgeImageName)
                .resizable()
                .frame(width: 28, height: 28)
                .grayscale(earned ? 0 : 1)
                .opacity(earned ? 1 : 0.5)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("goals.winter.mission")
    }

    private func badgesRow(season: Int, language: DisplayLanguage) -> some View {
        HStack(spacing: 12) {
            ForEach(WinterMission.all) { mission in
                let earned = records.hasEarned(mission, season: season)
                VStack(spacing: 4) {
                    // Decision 814: as the achievements' badges (decision
                    // 396), not yet earned is grey and faint.
                    Image(decorative: mission.badgeImageName)
                        .resizable()
                        .frame(width: 32, height: 32)
                        .grayscale(earned ? 0 : 1)
                        .opacity(earned ? 1 : 0.4)
                    Text(verbatim: mission.badge(in: language))
                        .font(.caption2)
                        .foregroundStyle(earned ? Theme.textPrimary : Theme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text(verbatim: earned
                    ? language.text("\(mission.badge(in: language)): earned", "\(mission.badge(in: language))：已拿到")
                    : language.text("\(mission.badge(in: language)): not yet", "\(mission.badge(in: language))：還沒拿到")))
            }
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("goals.winter.badges")
    }
}

/// Decision 2173: the opening festival's card, while it is on by the
/// device's date: the station master's greeting, the three missions with
/// their badges, and the button that sends the fireworks up.
struct OpeningEventSection: View {
    let session: GameSession
    let records: OpeningEventRecords
    /// The station stamps in the passport.
    let stamps: Int
    @Environment(GameScreenState.self) private var screen: GameScreenState?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(WinterEvent.decorationsKey) private var festiveDecorations = true
    @AppStorage(Map3DQuality.key) private var map3DQuality: Map3DQuality = .forThisDevice

    var body: some View {
        let language = session.language
        Section {
            greeting(language)
            ForEach(OpeningMission.all) { mission in
                row(mission, language: language)
            }
            if records.hasLivery {
                Label {
                    Text(verbatim: language.text(
                        "The opening livery is yours to keep. Put it on from a line's panel.",
                        "「祝・開業」紀念塗裝已永久解鎖，在路線面板就能套用。"
                    ))
                } icon: {
                    Image(systemName: "paintbrush.fill")
                        .foregroundStyle(Theme.primary)
                }
                .font(.footnote)
                .accessibilityIdentifier("goals.opening.livery")
            }
            fireworks(language)
        } header: {
            Text(verbatim: language.text("Opening Festival \(OpeningEvent.periodText)", "開業紀念祭 \(OpeningEvent.periodText)"))
        } footer: {
            Text(verbatim: language.text(
                "Do the missions in any order. Badges stay on this device, in every game.",
                "任務不分先後。徽章留在這台裝置上，開新遊戲也還在。"
            ))
        }
        // A mission the network already meets is done as the card opens.
        .task { session.noteOpeningDeed(nil) }
    }

    /// The station master in its ordinary uniform, the opening's rosette by it.
    private func greeting(_ language: DisplayLanguage) -> some View {
        HStack(alignment: .center, spacing: 12) {
            StationMasterAvatar(size: 64, mood: .happy)
                .overlay(alignment: .bottomTrailing) {
                    if festiveDecorations {
                        Image(decorative: OpeningStationMaster.rosetteImageName)
                            .resizable()
                            .frame(width: 28, height: 28)
                            .offset(x: 6, y: 4)
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: language.text("Open for Service!", "全線開業！"))
                    .font(.headline)
                Text(verbatim: language.text(
                    "Thank you for riding with us. Celebrate the opening with three missions.",
                    "謝謝你來搭車。完成三項任務，一起慶祝開業。"
                ))
                .font(.footnote)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("goals.opening.greeting")
    }

    private func row(_ mission: OpeningMission, language: DisplayLanguage) -> some View {
        let earned = records.hasEarned(mission)
        return Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: mission.title(in: language))
                    .fontWeight(.semibold)
                Text(verbatim: mission.how(in: language))
                    .font(.footnote)
                if earned {
                    Text(verbatim: language.text(
                        "Done: \(mission.badge(in: language))", "已完成：\(mission.badge(in: language))"
                    ))
                    .font(.caption)
                    .foregroundStyle(Theme.success)
                } else if let progress = mission.progress(of: OpeningFacts(stamps: stamps)) {
                    Text(verbatim: "\(progress.now.groupedText) / \(progress.need.groupedText)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        } icon: {
            Image(decorative: mission.badgeImageName)
                .resizable()
                .frame(width: 32, height: 32)
                .grayscale(earned ? 0 : 1)
                .opacity(earned ? 1 : 0.5)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("goals.opening.mission.\(mission.id)")
    }

    /// The fireworks' button, which shows them on the 3D map; a line on why
    /// there are none where they are switched off.
    @ViewBuilder private func fireworks(_ language: DisplayLanguage) -> some View {
        if let screen, session.tutorial == nil, map3DQuality.shows3D {
            if reduceMotion || !festiveDecorations {
                Text(verbatim: reduceMotion
                    ? language.text("The fireworks rest while Reduce Motion is on.", "開啟「減少動態效果」時不施放煙火。")
                    : language.text("Turn on Festive Decorations in Settings to see the fireworks.", "在設定開啟「節慶裝飾」就能看煙火。"))
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            } else {
                Button {
                    session.celebrateOpening()
                    dismiss()
                    if !screen.showsMap3D {
                        screen.panel = nil
                        screen.map3DHandoff = nil
                        screen.showsMap3D = true
                    }
                } label: {
                    Label {
                        Text(verbatim: language.text("Launch the Opening Fireworks", "施放開業慶祝煙火"))
                    } icon: {
                        Image(systemName: "fireworks")
                    }
                    .frame(minHeight: 44)
                }
                .accessibilityIdentifier("goals.opening.fireworks")
            }
        }
    }
}

/// Decision 1072: progress toward the optional long-term career goal chosen
/// for this game, shown in the goals panel.
struct CareerGoalSection: View {
    let session: GameSession
    let progress: CareerGoalProgress
    @State private var showingCelebration = false

    var body: some View {
        let language = session.language
        Section {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: progress.isAchieved ? "trophy.fill" : "flag.fill")
                        .foregroundStyle(progress.isAchieved ? Theme.success : Theme.primary)
                    Text(verbatim: progress.title)
                        .fontWeight(.semibold)
                    Spacer()
                    if let day = progress.achievedDay {
                        Text(verbatim: language.text("Day \(day + 1)", "第 \(day + 1) 天"))
                            .font(.caption)
                            .foregroundStyle(Theme.success)
                    }
                }
                ProgressView(value: progress.fraction)
                    .tint(progress.isAchieved ? Theme.success : Theme.primary)
                Text(verbatim: progress.progressText)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
            }
            .padding(.vertical, 2)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("goals.careerGoal")

            if progress.isAchieved {
                Button {
                    showingCelebration = true
                } label: {
                    Label(
                        language.text("View Celebration & Credits", "重看通關紀念與製作名單"),
                        systemImage: "sparkles"
                    )
                }
                .accessibilityIdentifier("goals.careerGoal.replayCredits")
            }
        } header: {
            Text(verbatim: language.text("Career goal", "經營志向"))
        } footer: {
            Text(verbatim: progress.detail)
        }
        .sheet(isPresented: $showingCelebration) {
            CareerGoalCelebrationSheet(session: session)
        }
    }
}

/// Decision 1072: one-time celebration and credits moment shown when the
/// player reaches their chosen long-term career goal. Closing it marks the
/// moment as shown and lets the player keep playing as usual.
struct CareerGoalCelebrationSheet: View {
    let session: GameSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let language = session.language
        NavigationStack {
            List {
                if let celebration = session.careerGoalCelebration {
                    Section {
                        VStack(alignment: .center, spacing: 10) {
                            Image(systemName: "trophy.fill")
                                .font(.system(size: 44))
                                .foregroundStyle(Theme.success)
                            Text(verbatim: celebration.headline)
                                .font(.title2.weight(.bold))
                                .multilineTextAlignment(.center)
                            Text(verbatim: celebration.goalTitle)
                                .font(.headline)
                                .foregroundStyle(Theme.primary)
                                .multilineTextAlignment(.center)
                            Text(verbatim: celebration.achievedDayText)
                                .font(.subheadline)
                                .foregroundStyle(Theme.textSecondary)
                            Text(verbatim: celebration.message)
                                .font(.footnote)
                                .foregroundStyle(Theme.textSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.top, 2)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .accessibilityIdentifier("careerGoal.celebration.header")
                    }

                    Section {
                        ForEach(celebration.stats) { stat in
                            LabeledContent(stat.label, value: stat.value)
                                .monospacedDigit()
                        }
                    } header: {
                        Text(verbatim: language.text("Company Milestone", "經營里程碑"))
                    }
                }

                // Credits & data sources, reusing DataSourceCredits from DataSourcesView.
                ForEach(DataSourceCredits.sections(in: language)) { section in
                    Section {
                        ForEach(section.credits) { credit in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: credit.title)
                                    .font(.subheadline.weight(.semibold))
                                Text(verbatim: credit.notice)
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            .padding(.vertical, 2)
                        }
                    } header: {
                        Text(verbatim: section.title)
                    }
                }

                Section {
                    Text(verbatim: "© 2026 CHIENLIN YEH")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                    Button {
                        session.dismissCareerGoalCelebration()
                        dismiss()
                    } label: {
                        Text(verbatim: language.text("Keep Playing", "繼續經營"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("careerGoal.celebration.keepPlaying")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(Text(verbatim: language.text("Credits", "製作名單")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("Keep Playing", "繼續經營")) {
                        session.dismissCareerGoalCelebration()
                        dismiss()
                    }
                    .accessibilityIdentifier("careerGoal.celebration.done")
                }
            }
            .onDisappear {
                session.dismissCareerGoalCelebration()
            }
        }
    }
}

