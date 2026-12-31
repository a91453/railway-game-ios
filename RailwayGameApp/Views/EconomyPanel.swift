import GameCore
import GamePresentation
import SwiftUI

/// The company's money (G1c, decision 36), after the reference's economy
/// details: the balance, free play or management, the fare rules, the last
/// hour by item, the income or cash flow statement for a period (this one
/// and the last), the balance sheet, the closed years (Phase 7a, decision
/// 85) and the last rows of the ledger.
///
/// Decision 717: over the whole screen, as the train roster is, in pages
/// (``EconomyPage``: the overview, the loans, the fares, the reports), each
/// in two columns where the window is wide enough and one where it is
/// narrow or the text large (``EconomyLayout``). Every size has the same
/// sections.
///
/// Everything shown is read from `session.world` when the view is drawn,
/// and every control calls a `GameSession` method that applies one
/// `GameWorld` command.
struct EconomyPanel: View {
    let session: GameSession
    /// Closes it: the screen's panel is what presents it.
    @Environment(GameScreenState.self) private var screen
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Decision 1256: the overview's first cards in the shared palette
    /// (``AlongTheme``): its status colours and metric tiles.
    @Environment(\.alongTheme) private var theme
    /// The page picked; shown while the world still has it
    /// (``EconomyLayout/showing(_:)``).
    @State private var page: EconomyPage
    @State private var period: FinancePeriod = .day
    @State private var statement: Statement = .income
    @State private var trendRange: FinanceTrendRange = .thirtyDays
    /// The flat fare on the stepper, in cents; until the player steps it,
    /// the fare in force (``FareRules/flatStart(baseline:)``, decision 643).
    @State private var flatFareChoice: Int64?
    /// The distance steps' first fare, in cents; `nil` until the panel
    /// takes the world's (``FareRules/bandStart(baseline:)``).
    @State private var bandStart: Int64?
    private struct CorridorInputs: Equatable {
        let proposedRules: FareRules
        let language: DisplayLanguage
        let lines: Int
        let stations: Int
        // Includes stop edits, fares and world replacements, even when paused.
        let commandRevision: Int
    }
    private struct CorridorRefresh: Equatable {
        let inputs: CorridorInputs
        let minute: Int64
        let trips: Int
    }
    @State private var corridor: (inputs: CorridorInputs, insight: CorridorPricingCompetitionInsight)?
    /// The day pass's price on the stepper, in cents; `nil` until the
    /// player moves it (decision 324).
    @State private var dayPassPrice: Int64?
    @State private var confirmsFreePlay = false
    /// Decision 715: the term loans, over the whole screen.
    @State private var showsTermLoans = false
    /// Decision 717: the fleet overview and the last month's report over
    /// this screen, which is there again when they close.
    @State private var showsFleet = false
    @State private var showsMonthReport = false
    /// The window's width, measured; `nil` until it is.
    @State private var width: CGFloat?
    /// Decision 1351: the revolving loan step quote last reviewed by the
    /// player, re-checked before borrowing so a drifted quote refreshes first.
    @State private var reviewedLoanStep: LoanStepQuoteSnapshot?
    @State private var loanStepNotice: String?

    /// - Parameter opening: The page it opens at (decision 336: the
    ///   insolvency bubble opens the loans).
    init(session: GameSession, opening: EconomyPage = .overview) {
        self.session = session
        _page = State(initialValue: opening)
    }

    var body: some View {
        let language = session.language
        let layout = EconomyLayout(world: session.world)
        let shown = layout.showing(page)
        let columns = layout.columns(of: shown)
        NavigationStack {
            // CRASHSWEEP-3: the width comes from `onGeometryChange`, whose
            // measuring closure is sendable, not from a GeometryReader.
            Group {
                if let width, layout.isSplit(shown, width: width, accessibilitySize: dynamicTypeSize.isAccessibilitySize) {
                    HStack(spacing: 0) {
                        Form {
                            sections(columns.leading)
                        }
                        .hardTopScrollEdge()
                        .accessibilityIdentifier("economy.leading")
                        Form {
                            sections(columns.trailing)
                        }
                        .hardTopScrollEdge()
                        .accessibilityIdentifier("economy.trailing")
                    }
                } else if width != nil {
                    Form {
                        sections(columns.all)
                    }
                    .hardTopScrollEdge()
                    .accessibilityIdentifier("economy.leading")
                } else {
                    // Not measured yet: nothing for a frame, rather than
                    // one column that turns into two.
                    Color(uiColor: .systemGroupedBackground)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .navigationTitle("Economy")
            .navigationBarTitleDisplayMode(.inline)
            // Two lists side by side: the bar's own scroll edge follows
            // only one of them, and the other's rows showed blurred through
            // the bar. A bar of the lists' own background hides both.
            .toolbarBackground(Color(uiColor: .systemGroupedBackground), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker(selection: Binding(get: { shown }, set: { page = $0 })) {
                        ForEach(layout.pages, id: \.self) { page in
                            Text(verbatim: page.title(in: language)).tag(page)
                        }
                    } label: {
                        Text(verbatim: language.text("Page", "分頁"))
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 440)
                    .accessibilityIdentifier("economy.pages")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        screen.panel = nil
                    }
                    .accessibilityIdentifier("economy.done")
                }
            }
            .safeAreaInset(edge: .bottom) {
                StatusBanner(session: session, announces: false)
            }
            .fullScreenCover(isPresented: $showsTermLoans) {
                TermLoanScreen(session: session)
                    .coversTheMap(session)
            }
            .sheet(isPresented: $showsFleet) {
                FleetOverviewSheet(session: session)
                    .coversTheMap(session)
            }
            .sheet(isPresented: $showsMonthReport, onDismiss: session.dismissMonthEnd) {
                MonthlyReportSheet(session: session)
                    .gameSheetDetents()
                    .coversTheMap(session)
            }
        }
    }

    // Decision 2271: a section or a group of modifiers is a type of its own,
    // so this view's type stays shallow: the runtime works a type out by
    // recursion on the main thread's 1 MB of stack.

    private struct BalancePart: View {
        let host: EconomyPanel
        var body: some View { host.balanceSection }
    }

    private struct GoalsPart: View {
        let host: EconomyPanel
        var body: some View { host.goalsSection }
    }

    private struct TrendPart: View {
        let host: EconomyPanel
        var body: some View { host.trendSection }
    }

    private struct PunctualityPart: View {
        let host: EconomyPanel
        var body: some View { host.punctualitySection }
    }

    private struct FleetPart: View {
        let host: EconomyPanel
        var body: some View { host.fleetSection }
    }

    private struct ModePart: View {
        let host: EconomyPanel
        var body: some View { host.modeSection }
    }

    private struct LoanPart: View {
        let host: EconomyPanel
        var body: some View { host.loanSection }
    }

    private struct TermLoanPart: View {
        let host: EconomyPanel
        var body: some View { host.termLoanSection }
    }

    private struct FaresPart: View {
        let host: EconomyPanel
        var body: some View { host.faresSection }
    }

    private struct DayPassPart: View {
        let host: EconomyPanel
        var body: some View { host.dayPassSection }
    }

    private struct ReportPart: View {
        let host: EconomyPanel
        var body: some View { host.reportSection }
    }

    private struct LastHourPart: View {
        let host: EconomyPanel
        var body: some View { host.lastHourSection }
    }

    private struct BalanceSheetPart: View {
        let host: EconomyPanel
        var body: some View { host.balanceSheetSection }
    }

    private struct ClosedYearsPart: View {
        let host: EconomyPanel
        var body: some View { host.closedYearsSection }
    }

    private struct LedgerPart: View {
        let host: EconomyPanel
        var body: some View { host.ledgerSection }
    }

    private struct TodayPart: View {
        let host: EconomyPanel
        let today: TodayAccount
        var body: some View { host.todaySection(today) }
    }

    private var accounts: CompanyAccounts {
        session.world.accounts
    }

    /// A column's sections, in order.
    private func sections(_ list: [EconomySection]) -> some View {
        ForEach(list, id: \.self) { section in
            self.section(section)
        }
    }

    @ViewBuilder
    private func section(_ section: EconomySection) -> some View {
        switch section {
        case .balance: BalancePart(host: self)
        case .today:
            if let today = session.world.todayAccount() {
                TodayPart(host: self, today: today)
            }
        case .goals: GoalsPart(host: self)
        case .contracts: GovernmentContractsSection(session: session)
        case .trend: TrendPart(host: self)
        case .punctuality: PunctualityPart(host: self)
        case .shortcuts: FleetPart(host: self)
        case .mode: ModePart(host: self)
        case .loan: LoanPart(host: self)
        case .termLoans: TermLoanPart(host: self)
        case .fares: FaresPart(host: self)
        case .dayPass: DayPassPart(host: self)
        case .report: ReportPart(host: self)
        case .lastHour: LastHourPart(host: self)
        case .balanceSheet: BalanceSheetPart(host: self)
        case .closedYears: ClosedYearsPart(host: self)
        case .ledger: LedgerPart(host: self)
        }
    }

    // MARK: - Sections

    /// Today's fares, running costs and result, to the last full hour
    /// (``TodayAccount``).
    private func todaySection(_ today: TodayAccount) -> some View {
        let language = session.language
        let rows = today.rows(in: language)
        // Decision 1256: the same three lines as metric tiles, two a row,
        // the result in the palette's gain or loss colour.
        let items = rows.enumerated().map { index, row in
            AlongMetricItem(
                id: "economy.today.\(index)",
                label: row.title,
                value: row.value,
                valueColor: index == rows.count - 1 ? (today.result < .zero ? theme.colors.statusRed : theme.colors.statusGreen) : nil
            )
        }
        return Section {
            if !items.isEmpty {
                AlongMetricGrid(items: items, columns: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
                    .padding(.vertical, 4)
            }
        } header: {
            Text(verbatim: today.title(in: language))
        } footer: {
            Text(verbatim: today.note(in: language))
        }
        .accessibilityIdentifier("economy.today")
    }

    /// Decision 524, later: every passenger line's trips on time over the
    /// last seven settled days, beside Taiwan Railway's past year, the
    /// same figure the line card shows for one line. Nothing below ten
    /// trips or without realistic operation.
    @ViewBuilder
    private var punctualitySection: some View {
        if let weekly = session.world.companyWeeklyPunctuality() {
            Section {
                Text(verbatim: weekly.companyText(in: session.language))
                    .monospacedDigit()
                    .accessibilityIdentifier("economy.weeklyPunctuality")
            }
        }
    }

    /// Decision 336, later: the trains and their sale, from
    /// the company's money too, not only behind Build → Train.
    private var fleetSection: some View {
        Section {
            Button {
                showsFleet = true
            } label: {
                Label {
                    Text(verbatim: session.language.text("Fleet Overview…", "車隊總覽…"))
                } icon: {
                    Image(systemName: "list.bullet.rectangle.portrait")
                }
            }
            .accessibilityIdentifier("economy.fleet")
            // UI audit 2026-10-30: the last month's report again, which
            // otherwise only opened once, as the month closed.
            if let report = session.lastMonthReport {
                Button {
                    showsMonthReport = true
                } label: {
                    Label {
                        Text(verbatim: session.language.text(
                            "Month \(report.month + 1) Report…", "第 \(report.month + 1) 個月月報…"
                        ))
                    } icon: {
                        Image(systemName: "doc.text.magnifyingglass")
                    }
                }
                .accessibilityIdentifier("economy.monthlyReport")
            }
        }
    }

    /// Decision 176: how the company is growing, over 30 days, 90 days, a
    /// year or all its closed years.
    private var trendSection: some View {
        Section {
            Picker(selection: $trendRange) {
                ForEach(FinanceTrendRange.allCases, id: \.self) { range in
                    Text(verbatim: range.displayName(in: session.language)).tag(range)
                }
            } label: {
                Text(verbatim: session.language.text("Range", "範圍"))
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("economy.trend.range")
            // Decision 471: the charts drawn again only when what they are
            // made from changes, not at every tick.
            let source = FinanceHistory.Source(trendRange, world: session.world)
            let language = session.language
            TickStable(StableKey(source, language)) {
                FinanceTrendCharts(history: source.history(), language: language)
            }
        } header: {
            Text(verbatim: session.language.text("Trends", "趨勢"))
        }
    }

    private var balanceSection: some View {
        let currency = session.displayCurrency
        return Section {
            HStack(spacing: 12) {
                // Decision 1256: the palette's status pair, its tinted
                // ground under its own colour (AlongTheme).
                let inTheRed = session.world.economy.showsInTheRed
                ZStack {
                    RoundedRectangle(cornerRadius: theme.dimens.cornerControl, style: .continuous)
                        .fill(inTheRed ? theme.colors.statusRedBg : theme.colors.statusGreenBg)
                        .frame(width: 44, height: 44)
                    Image(systemName: "banknote.fill")
                        .font(.body.weight(.bold))
                        .foregroundStyle(inTheRed ? theme.colors.statusRed : theme.colors.statusGreen)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Balance")
                        .font(.caption)
                        .foregroundStyle(theme.colors.textSecondary)
                    // Decision 200: "∞" with unlimited funds. Decision 523,
                    // continued: in 萬 or 億 in Chinese, every dollar under it.
                    Text(verbatim: session.world.economy.cashText(in: session.language, currency: currency))
                        .font(theme.typography.metricValueLarge)
                        .foregroundStyle(inTheRed ? theme.colors.statusRed : theme.colors.textPrimary)
                    // Decision 523: a rough US dollar figure under the
                    // balance, English only (when showing NT$).
                    if !session.world.economy.unlimitedFunds,
                       let reference = session.world.economy.balance.usDollarReferenceText(in: session.language, currency: currency) {
                        Text(verbatim: reference)
                            .font(.caption)
                            .foregroundStyle(theme.colors.textSecondary)
                            .monospacedDigit()
                            .accessibilityIdentifier("economy.balance.usd")
                    }
                    if !session.world.economy.unlimitedFunds,
                       session.world.economy.balance.compactText(in: session.language, currency: currency) != session.world.economy.balance.moneyText(in: currency) {
                        Text(verbatim: session.world.economy.balance.moneyText(in: currency))
                            .font(.caption)
                            .foregroundStyle(theme.colors.textSecondary)
                            .monospacedDigit()
                            .accessibilityIdentifier("economy.balance.exact")
                    }
                }
            }
            .padding(.vertical, 4)
            // Decision 523 / 1079: the currency note.
            if let note = Money.currencyNoteText(in: session.language, currency: currency) {
                Text(verbatim: note)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityIdentifier("economy.currencyNote")
            }
            // Decision 160: the tiles of the map owned, and what the next
            // costs and needs.
            if let map = session.mapExpansionText {
                Text(verbatim: map)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityIdentifier("economy.mapExpansion")
            }
            // Decision 162, later: the fuel price while a spell lasts, not
            // only the station master's first day.
            if let fuel = session.world.fuelText(in: session.language) {
                Text(verbatim: fuel)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityIdentifier("economy.fuel")
            }
        }
    }

    /// Free play or management, and the one-way switch to free play.
    private var modeSection: some View {
        Section {
            LabeledContent("Mode", value: accounts.mode.displayName(in: session.language))
            // Decision 200: what unlimited funds mean.
            if session.world.economy.unlimitedFunds {
                Text(verbatim: session.language.text(
                    "Unlimited funds: building and buying cost nothing. Fares and costs are still counted. Games with unlimited funds do not count for achievements.",
                    "資金無限：建造與購買都不扣款，票收與成本照常計算。資金無限的局不計成就。"
                ))
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .accessibilityIdentifier("economy.unlimitedFunds")
            }
            // Free play cannot become managed again (decision 46), so the
            // switch goes one way, after a confirmation. Decision 86,
            // later: not while a challenge is being played.
            if accounts.mode == .management {
                Button("Switch to Free Play", role: .destructive) {
                    confirmsFreePlay = true
                }
                .disabled(session.isFreePlayLocked)
                .confirmationDialog("Switch to Free Play", isPresented: $confirmsFreePlay, titleVisibility: .visible) {
                    Button("Switch to Free Play", role: .destructive) {
                        session.setEconomyMode(.free)
                    }
                } message: {
                    Text(verbatim: GameSession.freePlaySwitchText(in: session.language))
                }
                if session.isFreePlayLocked {
                    Text(verbatim: GameSession.freePlayLockedText(in: session.language))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        } footer: {
            Text(accounts.mode == .management
                ? "Passengers pay as they board. Running and upkeep are settled every hour, energy and staff every day, and the balance may go below zero."
                : "Free play: no fares and no running costs.")
        }
    }

    /// Decision 86: the challenge's goals, opening the goals panel's
    /// sections.
    private var goalsSection: some View {
        Section {
            NavigationLink {
                Form {
                    GoalsSections(session: session)
                }
                .navigationTitle(Text(verbatim: session.world.scenarioTitle(in: session.language) ?? ""))
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: session.world.scenarioTitle(in: session.language) ?? "")
                        .fontWeight(.semibold)
                    if let status = session.world.scenarioStatusText(in: session.language) {
                        Text(verbatim: status)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            .accessibilityIdentifier("economy.goals")
        } header: {
            Text(verbatim: session.language.text("Challenge", "挑戰"))
        }
    }

    /// Decision 67: borrowing and repaying in steps, with the daily
    /// interest. The words come from GamePresentation in the game's
    /// language. Decision 1351: validates the reviewed quote before borrowing.
    private var loanSection: some View {
        let language = session.language
        let liveDrift = reviewedLoanStep.map { session.world.validateLoanStepQuote($0) }
        let staleNotice: String? = loanStepNotice ?? (liveDrift?.isCurrent == false ? liveDrift?.noticeText(in: language) : nil)
        return Section {
            Text(verbatim: accounts.loanText(in: language))
                .monospacedDigit()
                .accessibilityIdentifier("economy.loan")
            // Decision 374: what the next step costs, before it is borrowed.
            if let preview = session.world.loanPreview() {
                loanPreviewText(preview)
            }
            if let staleNotice {
                Label {
                    Text(verbatim: staleNotice)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Theme.warning)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("economy.loan.quoteUpdated")
            }
            HStack {
                Button {
                    if let snapshot = reviewedLoanStep {
                        let check = session.borrowLoanStep(matching: snapshot)
                        switch check {
                        case .current:
                            loanStepNotice = nil
                            reviewedLoanStep = session.world.loanStepQuoteSnapshot()
                        case .updated(let refreshed):
                            reviewedLoanStep = refreshed
                            loanStepNotice = check.noticeText(in: language)
                        case .unavailable:
                            reviewedLoanStep = nil
                            loanStepNotice = check.noticeText(in: language)
                        }
                    } else {
                        session.borrowLoanStep()
                        loanStepNotice = nil
                        reviewedLoanStep = session.world.loanStepQuoteSnapshot()
                    }
                } label: {
                    Text(verbatim: language.text("Borrow \(CompanyAccounts.loanStep.moneyText)", "借入 \(CompanyAccounts.loanStep.moneyText)"))
                        .frame(minHeight: 44)
                }
                .disabled(accounts.mode != .management || accounts.loan >= CompanyAccounts.maximumLoan)
                .accessibilityIdentifier("economy.borrow")
                Spacer()
                Button {
                    session.repayLoanStep()
                    loanStepNotice = nil
                    reviewedLoanStep = session.world.loanStepQuoteSnapshot()
                } label: {
                    Text(verbatim: language.text("Repay \(CompanyAccounts.loanStep.moneyText)", "償還 \(CompanyAccounts.loanStep.moneyText)"))
                        .frame(minHeight: 44)
                }
                .disabled(accounts.loan == .zero)
                .accessibilityIdentifier("economy.repay")
            }
            .buttonStyle(.borderless)
        } header: {
            Text(verbatim: language.text("Loan", "貸款"))
        } footer: {
            Text(verbatim: CompanyAccounts.loanTermsText(in: language))
        }
        .onAppear {
            if reviewedLoanStep == nil {
                reviewedLoanStep = session.world.loanStepQuoteSnapshot()
            }
        }
    }

    /// Decision 715: how many term loans there are and what they come to,
    /// how much more the bank lends, and the button that opens the
    /// contracts and the form that signs one (``TermLoanScreen``).
    private var termLoanSection: some View {
        let language = session.language
        let board = session.world.termLoanBoard()
        return Section {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: board.summaryText(in: language))
                if let next = board.nextDueText(in: language) {
                    Text(verbatim: next)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("economy.termLoans")
            Text(verbatim: board.creditText(in: language))
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("economy.termLoans.credit")
            // Free play with none signed has nothing to open.
            if board.blocked != .freePlay || !board.contracts.isEmpty {
                Button {
                    showsTermLoans = true
                } label: {
                    Text(verbatim: language.text("Contracts and Borrowing…", "合約與借入…"))
                }
                .accessibilityIdentifier("economy.termLoans.open")
            }
        } header: {
            Text(verbatim: language.text("Term loans", "定期貸款"))
        }
    }

    /// Decision 374: the interest the next step adds each day, what it
    /// comes to over a month and a year, and what the company would keep
    /// a day with it, in red when that is a loss.
    private func loanPreviewText(_ preview: LoanPreview) -> some View {
        let language = session.language
        return VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: preview.paymentText(in: language))
                .font(.subheadline)
            Text(verbatim: preview.totalText(in: language))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            if let result = preview.resultText(in: language) {
                Text(verbatim: result)
                    .font(.caption)
                    .foregroundStyle((preview.dailyResultAfter ?? .zero) < .zero ? Theme.error : Theme.textSecondary)
            }
        }
        .monospacedDigit()
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("economy.loanPreview")
    }

    /// Decision 374: how many riders the fare on the stepper would keep,
    /// against now.
    @ViewBuilder
    private func fareDemandText(_ rules: FareRules, id: String) -> some View {
        if let hint = session.world.fareDemandHint(for: rules) {
            Text(verbatim: hint.text(in: session.language))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(hint.isWarning ? Theme.warning : Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(id)
        }
    }

    /// Decision 1616: decision 1578's reading of the longest line at the
    /// fare on the stepper.
    @ViewBuilder
    private func corridorCompetitionText(_ inputs: CorridorInputs) -> some View {
        // Keep the row in place during a clock refresh, never across fare edits.
        if let corridor, corridor.inputs == inputs {
            let insight = corridor.insight
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: insight.texts.corridor)
                    .foregroundStyle(Theme.textSecondary)
                Text(verbatim: insight.texts.delay)
                    .foregroundStyle(insight.isPunctual ? Theme.textSecondary : Theme.warning)
                Text(verbatim: insight.texts.health)
                    .foregroundStyle(corridorHealthColor(insight.health.level))
                if let air = insight.texts.air {
                    Text(verbatim: air)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .font(.caption)
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("economy.corridorCompetition")
        }
    }

    private func corridorHealthColor(_ level: CorridorPricingHealth.Level) -> Color {
        switch level {
        case .premiumRoom: Theme.success
        case .withinCeiling: Theme.textSecondary
        case .overCeiling: Theme.warning
        }
    }

    private var faresSection: some View {
        let language = session.language
        let start = Binding(
            get: { bandStart ?? accounts.effectiveFareRules.bandStart(baseline: accounts.fareBaseline) },
            set: { bandStart = $0 }
        )
        let bands = FareRules.distanceBands(startingAt: Money(start.wrappedValue), baseline: accounts.fareBaseline)
        let network = session.world
        let inputs = CorridorInputs(proposedRules: .distance(bands), language: language, lines: network.lines.count,
                                    stations: network.stations.count, commandRevision: session.commandRevision)
        let refresh = CorridorRefresh(inputs: inputs, minute: network.clock.now.minute, trips: network.tripLog.count)
        return Section {
            LabeledContent("Rules", value: accounts.effectiveFareRules.displayText(in: session.language))
            let flatFare = flatFareChoice ?? accounts.effectiveFareRules.flatStart(baseline: accounts.fareBaseline)
            Stepper(value: Binding(get: { flatFare }, set: { flatFareChoice = $0 }), in: FareRules.flatFareRange, step: 25) {
                Text("Flat fare \(Money(flatFare).centsText)")
                    .monospacedDigit()
            }
            fareDemandText(.flat(Money(flatFare)), id: "economy.flatFareDemand")
            Button("Charge a flat fare of \(Money(flatFare).centsText)") {
                session.setFareRules(.flat(Money(flatFare)))
            }
            // TestFlight 59.1: the distance steps from a fare of the
            // player's, the standard five scaled to it.
            Stepper(value: start, in: FareRules.bandStartRange, step: Int(FareRules.bandStartStep)) {
                Text(verbatim: language.text("Distance fares from \(Money(start.wrappedValue).centsText)", "階梯票價起價 \(Money(start.wrappedValue).centsText)"))
                    .monospacedDigit()
            }
            .accessibilityIdentifier("economy.bandStart")
            VStack(alignment: .leading, spacing: 2) {
                ForEach(FareRules.bandsText(bands, in: language), id: \.self) { band in
                    Text(verbatim: band)
                }
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(Theme.textSecondary)
            .accessibilityIdentifier("economy.bandPreview")
            // Decision 663: what high-speed trips pay instead.
            if let highSpeed = session.world.highSpeedFareText(in: language) {
                Text(verbatim: highSpeed)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("economy.highSpeedFares")
            }
            fareDemandText(.distance(bands), id: "economy.bandDemand")
            // Decision 1616: the longest line's delays, the fare riders
            // will pay on it, and its share against flights.
            corridorCompetitionText(inputs)
            Button {
                session.setFareRules(.distance(bands))
            } label: {
                Text(verbatim: language.text("Charge by distance from \(bands[0].fare.centsText)", "改收階梯票價（\(bands[0].fare.centsText) 起）"))
            }
            .accessibilityIdentifier("economy.chargeByDistance")
        } header: {
            Text("Fares")
        } footer: {
            if accounts.mode == .management {
                Text(verbatim: FareDemandHint.usualFareText(accounts.fareBaseline, in: session.language))
            }
        }
        .task(id: refresh) {
            let world = session.world
            let work = Task.detached(priority: .userInitiated) {
                guard !Task.isCancelled else { return nil as CorridorPricingCompetitionInsight? }
                return world.corridorCompetitionInsight(for: inputs.proposedRules, in: language)
            }
            let insight = await withTaskCancellationHandler {
                await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled else { return }
            corridor = insight.map { (inputs, $0) }
        }
    }

    /// Decision 324: the day pass, a ticket for a day of rides that the
    /// sights' visitors buy.
    private var dayPassSection: some View {
        let language = session.language
        let card = DayPassCard(world: session.world)
        let price = Binding(
            get: { dayPassPrice ?? card.suggestedPrice.amount },
            set: { dayPassPrice = $0 }
        )
        return Section {
            Label {
                Text(verbatim: card.statusText(in: language))
            } icon: {
                Image(systemName: "ticket")
                    .foregroundStyle(Theme.primary)
            }
            .accessibilityIdentifier("economy.dayPass.status")
            Text(verbatim: card.explanation(in: language))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            if let unavailable = card.unavailableText(in: language) {
                Text(verbatim: unavailable)
                    .font(.caption)
                    .foregroundStyle(Theme.warning)
            } else {
                Stepper(value: price, in: DayPassCard.priceRange, step: Int(DayPassCard.priceStep)) {
                    Text(verbatim: language.text("Price \(Money(price.wrappedValue).centsText)", "售價 \(Money(price.wrappedValue).centsText)"))
                        .monospacedDigit()
                }
                .accessibilityIdentifier("economy.dayPass.price")
                Button {
                    session.setDayPass(Money(price.wrappedValue))
                } label: {
                    Text(verbatim: DayPassCard.sellText(Money(price.wrappedValue), in: language))
                }
                .disabled(card.price == Money(price.wrappedValue))
                .accessibilityIdentifier("economy.dayPass.sell")
                if let today = card.todayText(in: language) {
                    Text(verbatim: today)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityIdentifier("economy.dayPass.today")
                }
                if card.price != nil {
                    Button(role: .destructive) {
                        session.setDayPass(nil)
                    } label: {
                        Text(verbatim: DayPassCard.stopText(in: language))
                    }
                    .accessibilityIdentifier("economy.dayPass.stop")
                }
            }
        } header: {
            Text(verbatim: card.title(in: language))
        }
    }

    private var lastHourSection: some View {
        Section("Last hour") {
            let totals = session.world.recentLedgerTotals()
            if totals.isEmpty {
                Text("Nothing settled in the last hour.")
                    .foregroundStyle(Theme.textSecondary)
            }
            ForEach(totals, id: \.item) { total in
                LabeledContent(total.item.displayName(in: session.language), value: total.amountText)
                    .monospacedDigit()
            }
            // Decision 155: the tons made and carried, once there is any.
            if let freight = session.world.freightTotalsText(in: session.language) {
                Text(verbatim: freight)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Decision 1351: one-line freight yard fill-up / delivery ETA summary.
            if let forecast = session.world.freightForecastSummaryText(in: session.language) {
                Text(verbatim: forecast)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("economy.freightForecast")
            }
        }
    }

    /// Which statement the report shows (Phase 7a): the reference's
    /// income and cash flow statements, switched as its
    /// `flow-dashboard-statement-switch` does.
    private enum Statement: Hashable, CaseIterable {
        case income, cashFlow
    }

    private var reportSection: some View {
        Section {
            Picker("Period", selection: $period) {
                ForEach(FinancePeriod.allCases, id: \.self) { period in
                    Text(period.displayName(in: session.language)).tag(period)
                }
            }
            .pickerStyle(.segmented)
            Picker(selection: $statement) {
                // Its own key, not "Income": alone that word is the money
                // earned (the rings, the money rules; decision 2496).
                Text(verbatim: session.language.text("Income statement", "損益表")).tag(Statement.income)
                Text(verbatim: session.language.text("Cash flows", "現金流量表")).tag(Statement.cashFlow)
            } label: {
                Text(verbatim: session.language.text("Statement", "報表類型"))
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("economy.statement")
            let report = session.world.financeReport(period)
            // The cash now ends this period so far; the last one ended with
            // what this one started with.
            let cash = session.world.economy.balance
            StatementGrid(
                rows: statement == .income
                    ? report.current.incomeStatementRows(previous: report.previous, in: session.language)
                    : report.current.cashFlowRows(
                        previous: report.previous,
                        // Decision 200: no cash in hand to show with
                        // unlimited funds.
                        closingCash: session.world.economy.unlimitedFunds ? nil : (cash, cash - report.current.netCashFlow),
                        in: session.language
                    ),
                currentTitle: session.language.text("This", "本期"), previousTitle: session.language.text("Last", "上期"),
                language: session.language
            )
            // Decision 480: the period's income and costs by kind.
            FinanceCompositionChart(
                composition: FinanceComposition(report.current, hasRecords: !accounts.days.isEmpty), language: session.language
            )
        } header: {
            Text("Report")
        } footer: {
            // Decision 131: only a managed company's midnights charge the
            // tax; decision 734: or its years, with the annual taxes.
            if session.world.accounts.mode == .management {
                Text(verbatim: session.world.taxTermsText(in: session.language))
            }
        }
    }

    /// Phase 7a: the balance sheet now, beside the last year's closing.
    private var balanceSheetSection: some View {
        Section {
            let sheet = session.world.balanceSheet()
            let closed = session.world.lastClosedYear
            StatementGrid(
                rows: sheet.rows(previous: closed?.closing, in: session.language),
                currentTitle: session.language.text("Now", "目前"),
                previousTitle: closed.map { session.language.text("\($0.yearText(in: session.language)) end", "\($0.yearText(in: session.language))底") },
                language: session.language
            )
            .accessibilityIdentifier("economy.balanceSheet")
        } header: {
            Text(verbatim: session.language.text("Balance sheet", "資產負債表"))
        } footer: {
            let sheet = session.world.balanceSheet()
            let lines = AssetClass.allCases.map { sheet.depreciationText(of: $0, in: session.language) }
                + [session.world.unrecordedAssetsText(in: session.language)].compactMap { $0 }
            Text(verbatim: lines.joined(separator: "\n"))
        }
    }

    /// Phase 7a: every closed year kept, the latest first, each opening its
    /// year-end report.
    private var closedYearsSection: some View {
        Section {
            let years = session.world.accounts.years
            if years.isEmpty {
                Text(verbatim: session.language.text("A year closes at the end of December.", "每年 12 月 31 日結算一次年度決算。"))
                    .foregroundStyle(Theme.textSecondary)
            }
            ForEach(years.reversed(), id: \.year) { year in
                NavigationLink {
                    let previous = years.last { $0.year == year.year - 1 }
                    YearEndReport(statement: year, previous: previous, language: session.language,
                                  unlimitedFunds: session.world.economy.unlimitedFunds,
                                  appraisal: YearEndAppraisal(statement: year, previous: previous, world: session.world))
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: year.titleText(in: session.language))
                            .fontWeight(.semibold)
                        Text(verbatim: year.headlineText(in: session.language))
                            .font(.caption)
                            .foregroundStyle(year.income.netProfit < .zero ? Theme.error : Theme.textSecondary)
                    }
                    .font(.footnote)
                    .monospacedDigit()
                }
                .accessibilityIdentifier("economy.closedYear.\(year.year)")
            }
        } header: {
            Text(verbatim: session.language.text("Year-end closings", "年度決算"))
        }
    }

    private var ledgerSection: some View {
        Section("Ledger") {
            let rows = session.world.recentLedgerRows()
            if rows.isEmpty {
                Text("No rows yet.")
                    .foregroundStyle(Theme.textSecondary)
            }
            // Decision 471: each row keeps its ID as newer rows come in above it.
            ForEach(rows) { row in
                let entry = row.entry
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(entry.kind.displayName(in: session.language))
                            .fontWeight(.semibold)
                        Spacer()
                        Text(entry.amountText)
                            .foregroundStyle(entry.amount < .zero ? Theme.error : Theme.success)
                    }
                    Text(entry.time.displayText(in: session.language))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                .font(.footnote)
                .monospacedDigit()
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Decision 715: the term loans, over the whole screen as the train
/// roster is (the owner, 2026-11-13: the panel beside the map on a phone
/// shows some 230 points, three rows of a form). The form signs one: an
/// amount in steps of ``CompanyAccounts/loanStep`` up to the most the bank
/// lends, a term of 1 to 10 years, the bank's quote for the two, and a
/// question before it is signed. Beside it, or under it where the screen
/// is narrow or the text large, every contract, the soonest due first,
/// with what paying it back today costs and a question before that too.
///
/// Everything shown is read from `session.world` when the view is drawn
/// (``TermLoanBoard``, GameCore's own quotes), and both buttons call a
/// `GameSession` method that applies one `GameWorld` command.
private struct TermLoanScreen: View {
    let session: GameSession
    /// The amount on the stepper; `nil` until the player moves it.
    @State private var principalChoice: Money?
    @State private var years: Int64 = 1
    @State private var confirmsSigning = false
    /// Decision 1351: immutable quote snapshots for stale-quote protection.
    @State private var displayedSnapshot: TermLoanQuoteSnapshot?
    @State private var signingSnapshot: TermLoanQuoteSnapshot?
    @State private var quoteUpdateNotice: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The least width that holds the form and the contracts side by side.
    private static let twoColumns: CGFloat = 640

    /// The screen's width, once measured.
    @State private var width: CGFloat?

    var body: some View {
        let language = session.language
        let board = session.world.termLoanBoard()
        NavigationStack {
            // The width comes from `onGeometryChange`, not a GeometryReader
            // (CRASHSWEEP-2), as the train roster's table: nothing before
            // the first measure but the background.
            Group {
                if let width, width >= Self.twoColumns, !dynamicTypeSize.isAccessibilitySize {
                    HStack(spacing: 0) {
                        Form {
                            borrowSection(board)
                        }
                        .hardTopScrollEdge()
                        .accessibilityIdentifier("termLoan.form")
                        Form {
                            contractsSection(board)
                        }
                        .hardTopScrollEdge()
                        .accessibilityIdentifier("termLoan.contracts")
                    }
                } else if width != nil {
                    Form {
                        borrowSection(board)
                        contractsSection(board)
                    }
                    .hardTopScrollEdge()
                    .accessibilityIdentifier("termLoan.form")
                } else {
                    Color(uiColor: .systemGroupedBackground)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .navigationTitle(Text(verbatim: language.text("Term Loans", "定期貸款")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(verbatim: language.text("Done", "完成"))
                    }
                    .accessibilityIdentifier("termLoan.done")
                }
            }
            .safeAreaInset(edge: .bottom) {
                StatusBanner(session: session, announces: false)
            }
        }
    }

    /// Every contract, the soonest due first.
    private func contractsSection(_ board: TermLoanBoard) -> some View {
        let language = session.language
        return Section {
            if board.contracts.isEmpty {
                Text(verbatim: language.text("No term loans yet.", "還沒有定期貸款。"))
                    .foregroundStyle(Theme.textSecondary)
            }
            ForEach(board.contracts) { contract in
                TermLoanRow(
                    contract: contract,
                    language: language,
                    snapshot: { session.world.termLoanRepaymentSnapshot(for: contract.id) },
                    repay: { session.repayTermLoanEarly(matching: $0) }
                )
            }
        } header: {
            Text(verbatim: language.text("Contracts", "合約"))
        } footer: {
            if !board.contracts.isEmpty {
                Text(verbatim: board.summaryText(in: language))
                    .monospacedDigit()
            }
        }
    }

    /// The form, or why the bank signs nothing now.
    @ViewBuilder
    private func borrowSection(_ board: TermLoanBoard) -> some View {
        let language = session.language
        let liveDrift = displayedSnapshot.map { session.world.validateTermLoanQuote($0) }
        let activeNotice: String? = quoteUpdateNotice ?? (liveDrift?.isCurrent == false ? liveDrift?.noticeText(in: language) : nil)
        Section {
            Text(verbatim: board.creditText(in: language))
                .monospacedDigit()
                .foregroundStyle(board.blocked == nil ? Theme.textPrimary : Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("termLoan.credit")
            if let activeNotice {
                Label {
                    Text(verbatim: activeNotice)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Theme.warning)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("termLoan.quoteUpdated")
            }
            if let principal = board.principal(for: principalChoice), let choices = board.principalChoices {
                let step = CompanyAccounts.loanStep.amount
                let amount = Binding(get: { principal.amount }, set: { newAmount in
                    let money = Money(newAmount)
                    principalChoice = money
                    quoteUpdateNotice = nil
                    displayedSnapshot = session.world.termLoanQuoteSnapshot(principal: money, years: years)
                })
                Stepper(value: amount, in: choices, step: Int64.Stride(step)) {
                    Text(verbatim: language.text("Amount \(principal.moneyText)", "金額 \(principal.moneyText)"))
                        .monospacedDigit()
                }
                .accessibilityIdentifier("termLoan.amount")
                // The stepper goes a step at a time; the slider crosses a
                // large credit in one drag.
                if choices.upperBound >= 4 * step {
                    Slider(
                        value: Binding(get: { Double(principal.amount / step) }, set: { newSteps in
                            let money = Money(Int64(newSteps) * step)
                            principalChoice = money
                            quoteUpdateNotice = nil
                            displayedSnapshot = session.world.termLoanQuoteSnapshot(principal: money, years: years)
                        }),
                        in: 1...Double(choices.upperBound / step), step: 1
                    ) {
                        Text(verbatim: language.text("Amount", "金額"))
                    }
                    .accessibilityValue(Text(verbatim: principal.moneyText))
                    .accessibilityIdentifier("termLoan.amountSlider")
                }
                let termBinding = Binding(get: { years }, set: { newYears in
                    years = newYears
                    quoteUpdateNotice = nil
                    displayedSnapshot = session.world.termLoanQuoteSnapshot(principal: principal, years: newYears)
                })
                Stepper(value: termBinding, in: TermLoanBoard.yearChoices) {
                    Text(verbatim: language.text(
                        "Term \(TermLoanBoard.yearsText(years, in: language))", "年期 \(TermLoanBoard.yearsText(years, in: language))"
                    ))
                    .monospacedDigit()
                }
                .accessibilityIdentifier("termLoan.years")
                if let quote = try? session.world.termLoanQuote(principal: principal, years: years) {
                    let rows = quote.rows(in: language)
                    ForEach(rows, id: \.title) { row in
                        LabeledContent {
                            Text(verbatim: row.value)
                                .foregroundStyle(Theme.textPrimary)
                        } label: {
                            Text(verbatim: row.title)
                        }
                        .font(row.title == rows.last?.title ? .body.bold() : .body)
                        .monospacedDigit()
                    }
                    Button {
                        if let drift = liveDrift, !drift.isCurrent {
                            switch drift {
                            case .updated(let refreshed, _):
                                principalChoice = refreshed.principal
                                years = refreshed.years
                                displayedSnapshot = refreshed
                                quoteUpdateNotice = drift.noticeText(in: language)
                            case .unavailable:
                                displayedSnapshot = nil
                                quoteUpdateNotice = drift.noticeText(in: language)
                            case .current:
                                break
                            }
                            return
                        }
                        let snapshot = session.world.termLoanQuoteSnapshot(principal: principal, years: years)
                        displayedSnapshot = snapshot
                        signingSnapshot = snapshot
                        quoteUpdateNotice = nil
                        confirmsSigning = true
                    } label: {
                        Text(verbatim: language.text("Borrow \(principal.moneyText)…", "借入 \(principal.moneyText)…"))
                            .frame(minHeight: 44, alignment: .leading)
                    }
                    .accessibilityIdentifier("termLoan.sign")
                    .confirmationDialog(
                        Text(verbatim: language.text(
                            "Sign a term loan for \(TermLoanBoard.yearsText(signingSnapshot?.years ?? years, in: language))?",
                            "簽 \(TermLoanBoard.yearsText(signingSnapshot?.years ?? years, in: language))的定期貸款？"
                        )),
                        isPresented: $confirmsSigning, titleVisibility: .visible
                    ) {
                        Button {
                            if let snapshot = signingSnapshot {
                                let check = session.takeTermLoan(matching: snapshot)
                                switch check {
                                case .current:
                                    principalChoice = nil
                                    displayedSnapshot = nil
                                    signingSnapshot = nil
                                    quoteUpdateNotice = nil
                                case .updated(let refreshed, _):
                                    principalChoice = refreshed.principal
                                    years = refreshed.years
                                    displayedSnapshot = refreshed
                                    signingSnapshot = nil
                                    quoteUpdateNotice = check.noticeText(in: language)
                                case .unavailable:
                                    displayedSnapshot = nil
                                    signingSnapshot = nil
                                    quoteUpdateNotice = check.noticeText(in: language)
                                }
                            } else {
                                session.takeTermLoan(principal: principal, years: years)
                                principalChoice = nil
                                displayedSnapshot = nil
                            }
                        } label: {
                            let confirmAmount = (signingSnapshot?.principal ?? principal).moneyText
                            Text(verbatim: language.text("Sign and Borrow \(confirmAmount)", "簽約，借入 \(confirmAmount)"))
                        }
                        .accessibilityIdentifier("termLoan.sign.confirm")
                    } message: {
                        if let snapshot = signingSnapshot {
                            let date = GameDate(day: snapshot.dueDay).text(in: language)
                            Text(verbatim: language.text(
                                "You get \(snapshot.principal.moneyText) now and pay \(snapshot.total.moneyText) in one sum on \(date). Repaying before then costs an early fee.",
                                "現在拿到 \(snapshot.principal.moneyText)，\(date)一次付 \(snapshot.total.moneyText)。提前還要付違約金。"
                            ))
                        } else {
                            Text(verbatim: quote.confirmText(in: language))
                        }
                    }
                } else {
                    Text(verbatim: GameError.invalidTermLoan.playerMessage(in: language))
                        .font(.footnote)
                        .foregroundStyle(Theme.warning)
                }
            }
        } header: {
            Text(verbatim: language.text("Borrow", "借入"))
        } footer: {
            Text(verbatim: TermLoanBoard.termsText(in: language))
        }
        .onAppear {
            if displayedSnapshot == nil, let principal = board.principal(for: principalChoice) {
                displayedSnapshot = session.world.termLoanQuoteSnapshot(principal: principal, years: years)
            }
        }
    }
}

/// One term loan in ``TermLoanScreen``: what was borrowed and what is paid
/// when it falls due, its term, rate and due day, and the button that asks
/// to pay it back today, with what that costs and what the sum is made
/// of. The button is off, with the
/// reason above it, when the cash in hand does not pay it.
private struct TermLoanRow: View {
    let contract: TermLoanBoard.Contract
    let language: DisplayLanguage
    /// Captures the current early-repayment quote snapshot right before confirmation.
    let snapshot: () -> TermLoanRepaymentSnapshot?
    /// Pays it back only when the snapshot still matches (decision 1351).
    let repay: (TermLoanRepaymentSnapshot) -> TermLoanRepaymentCheck
    @State private var confirms = false
    @State private var repaySnapshot: TermLoanRepaymentSnapshot?
    @State private var repayNotice: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    principal
                    Spacer(minLength: 12)
                    due
                }
                VStack(alignment: .leading, spacing: 2) {
                    principal
                    due
                }
            }
            Text(verbatim: contract.loan.termsText(in: language))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            Text(verbatim: contract.repaymentText(in: language))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            if let shortfall = contract.shortfallText(in: language) {
                Label {
                    Text(verbatim: shortfall)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.caption)
                .foregroundStyle(Theme.warning)
                .accessibilityIdentifier("termLoan.shortfall.\(contract.id)")
            }
            if let repayNotice {
                Label {
                    Text(verbatim: repayNotice)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(Theme.warning)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("termLoan.repayQuoteUpdated.\(contract.id)")
            }
            Button {
                repaySnapshot = snapshot()
                repayNotice = nil
                confirms = true
            } label: {
                // 44 points to touch, not the text's 20.
                Text(verbatim: contract.repayText(in: language))
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .disabled(!contract.canRepay)
            .accessibilityIdentifier("termLoan.repay.\(contract.id)")
            // On the button, so the question points at the loan it is about.
            .confirmationDialog(
                Text(verbatim: language.text("Repay this term loan today?", "今天提前還這筆定期貸款？")),
                isPresented: $confirms, titleVisibility: .visible
            ) {
                Button {
                    if let snap = repaySnapshot {
                        let check = repay(snap)
                        repayNotice = check.isCurrent ? nil : check.noticeText(in: language)
                        repaySnapshot = nil
                    }
                } label: {
                    let payTotal = (repaySnapshot?.total ?? contract.repayment.total).moneyText
                    Text(verbatim: language.text("Pay \(payTotal)", "付 \(payTotal)"))
                }
            } message: {
                Text(verbatim: contract.repaymentText(in: language))
            }
        }
        .monospacedDigit()
        .fixedSize(horizontal: false, vertical: true)
    }

    private var principal: some View {
        Text(verbatim: contract.loan.principal.moneyText)
            .font(.body.bold())
    }

    private var due: some View {
        Text(verbatim: contract.loan.dueTotalText(in: language))
            .font(.subheadline)
    }
}
