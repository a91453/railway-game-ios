import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1786 (`REGIONAL-STARTER-LOAN-KANSAI-KYUSHU`): opening construction
/// financing for Kansai and Kyushu so standard limited-funds games can
/// immediately acquire at least one real railway line while keeping working
/// capital, exact balance-sheet identities, save compatibility, and trilingual
/// notices — leaving Taiwan, Hong Kong, Rovaniemi, blank maps, Demo mode, and
/// unlimited-funds games untouched.
@MainActor
final class RegionalStarterLoanTests: XCTestCase {
    private func makeDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("RegionalStarterLoanTests-\(UUID().uuidString)", isDirectory: true)
    }

    private func makeLauncher(
        in directory: URL,
        overseas: Set<OverseasMap>,
        language: DisplayLanguage = .traditionalChinese,
        demo: Bool = false
    ) async -> GameLauncher {
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: language)
        launcher.isDemoMode = demo
        launcher.carriedManifest = { city in try? HongKongRailwaysTests.pack(city)?.file("pack", "json") }
        await launcher.loadRealWorldData {
            RealWorldData.load(overseas: overseas, pack: HongKongRailwaysTests.pack, file: RealWorldDataLoadTests.file)
        }.value
        return launcher
    }

    // MARK: - Plan math and eligibility

    func testPlanCoversCheapestLineSafetyMarginAndWorkingCapitalInLoanSteps() {
        let step = CompanyAccounts.loanStep.amount
        let standard = NewGameOptions.Difficulty.standard.startingBalance // NT$9,000,000

        // Kansai default (Osaka): jrwest:O NT$78,974,335 -> target NT$93,000,000, loan NT$84,000,000.
        let kansai = RegionalStarterLoan.plan(
            for: .kansai,
            start: 0,
            wholeMap: false,
            currentBalance: standard,
            mode: .management,
            unlimitedFunds: false,
            isDemo: false
        )
        XCTAssertNotNil(kansai)
        if let kansai {
            XCTAssertEqual(kansai.targetOpeningCash, Money(9_300_000_000))
            XCTAssertEqual(kansai.principal, Money(8_400_000_000))
            XCTAssertEqual(kansai.principal.amount % step, 0)
            XCTAssertEqual(kansai.years, 10)
            XCTAssertEqual(kansai.rate, 630)
            XCTAssertEqual(kansai.totalInterest, Money(5_292_000_000))
            XCTAssertEqual(kansai.dailyCashInterest, .zero)
        }

        // Kyushu default (Fukuoka start=0): fksubway:N NT$76,047,365 -> target NT$89,700,000, loan NT$80,700,000.
        let fukuoka = RegionalStarterLoan.plan(
            for: .fukuoka,
            start: 0,
            wholeMap: false,
            currentBalance: standard,
            mode: .management,
            unlimitedFunds: false,
            isDemo: false
        )
        XCTAssertNotNil(fukuoka)
        if let fukuoka {
            XCTAssertEqual(fukuoka.targetOpeningCash, Money(8_970_000_000))
            XCTAssertEqual(fukuoka.principal, Money(8_070_000_000))
            XCTAssertEqual(fukuoka.principal.amount % step, 0)
            XCTAssertEqual(fukuoka.years, 10)
            XCTAssertEqual(fukuoka.rate, 630)
            XCTAssertEqual(fukuoka.totalInterest, Money(5_084_100_000))
            XCTAssertEqual(fukuoka.dailyCashInterest, .zero)
        }

        // Kyushu local starts & wholeMap scale cleanly to their measured cheapest bundle.
        let kyushuCases: [(start: Int, wholeMap: Bool, target: Int64, loan: Int64)] = [
            (2, false, 5_940_000_000, 5_040_000_000), // Kumamoto tram NT$48,540,275
            (3, false, 5_160_000_000, 4_260_000_000), // Nagasaki tram NT$41,397,147
            (4, false, 6_660_000_000, 5_760_000_000), // Kagoshima tram NT$55,090,652
            (5, false, 5_880_000_000, 4_980_000_000), // Yamaguchi / Kitakyushu Monorail NT$47,824,275
            (0, true, 4_890_000_000, 3_990_000_000),  // Kyushu wholeMap Kitakyushu Monorail NT$38,986,035
        ]
        for entry in kyushuCases {
            let plan = RegionalStarterLoan.plan(
                for: .fukuoka,
                start: entry.start,
                wholeMap: entry.wholeMap,
                currentBalance: standard,
                mode: .management,
                unlimitedFunds: false,
                isDemo: false
            )
            XCTAssertEqual(plan?.targetOpeningCash, Money(entry.target), "start=\(entry.start) wholeMap=\(entry.wholeMap)")
            XCTAssertEqual(plan?.principal, Money(entry.loan), "start=\(entry.start) wholeMap=\(entry.wholeMap)")
            XCTAssertEqual((plan?.principal.amount ?? -1) % step, 0)
        }

        // Easy and Expert difficulties adjust principal so equity reflects difficulty while reaching target cash.
        let easyKansai = RegionalStarterLoan.plan(
            for: .kansai,
            currentBalance: NewGameOptions.Difficulty.easy.startingBalance,
            mode: .management,
            unlimitedFunds: false,
            isDemo: false
        )
        XCTAssertEqual(easyKansai?.principal, Money(7_800_000_000))
        let expertKansai = RegionalStarterLoan.plan(
            for: .kansai,
            currentBalance: NewGameOptions.Difficulty.expert.startingBalance,
            mode: .management,
            unlimitedFunds: false,
            isDemo: false
        )
        XCTAssertEqual(expertKansai?.principal, Money(8_850_000_000))

        // Already above target cash -> nil.
        XCTAssertNil(RegionalStarterLoan.plan(
            for: .kansai,
            currentBalance: Money(9_300_000_000),
            mode: .management,
            unlimitedFunds: false,
            isDemo: false
        ))

        // Free play, unlimited funds, Demo mode, Hong Kong, and Rovaniemi -> nil.
        XCTAssertNil(RegionalStarterLoan.plan(for: .kansai, currentBalance: standard, mode: .free, unlimitedFunds: false, isDemo: false))
        XCTAssertNil(RegionalStarterLoan.plan(for: .kansai, currentBalance: standard, mode: .management, unlimitedFunds: true, isDemo: false))
        XCTAssertNil(RegionalStarterLoan.plan(for: .kansai, currentBalance: standard, mode: .management, unlimitedFunds: false, isDemo: true))
        XCTAssertNil(RegionalStarterLoan.plan(for: .hongKong, currentBalance: standard, mode: .management, unlimitedFunds: false, isDemo: false))
        XCTAssertNil(RegionalStarterLoan.plan(for: .rovaniemi, currentBalance: standard, mode: .management, unlimitedFunds: false, isDemo: false))
    }

    // MARK: - End-to-end opening, acquisition, accounting identity, and save round-trip

    func testKansaiStandardStartAcquiresOsakaLoopLineWithWorkingCapitalAndValidSave() async throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = await makeLauncher(in: directory, overseas: [.kansai], language: .traditionalChinese)
        XCTAssertTrue(launcher.startOverseasMap(.kansai, start: 0), launcher.message?.text ?? "")
        let session = try XCTUnwrap(launcher.session)
        let world = session.world

        // Opening cash = NT$93,000,000 (NT$9M equity + NT$84M 10-year starter term loan).
        XCTAssertEqual(world.economy.balance, Money(9_300_000_000))
        XCTAssertEqual(world.accounts.loan, .zero)
        XCTAssertEqual(world.accounts.termLoans.count, 1)
        let loan = try XCTUnwrap(world.accounts.termLoans.first)
        XCTAssertEqual(loan.principal, Money(8_400_000_000))
        XCTAssertEqual(loan.years, 10)
        XCTAssertEqual(loan.rate, 630)
        XCTAssertEqual(loan.interest, Money(5_292_000_000))

        // Balance sheet accounting identity holds exactly.
        let sheet = world.balanceSheet()
        XCTAssertEqual(sheet.cash, Money(9_300_000_000))
        XCTAssertEqual(sheet.termLoans, Money(8_400_000_000))
        XCTAssertEqual(sheet.equity, NewGameOptions.Difficulty.standard.startingBalance)
        XCTAssertEqual(sheet.totalAssets, sheet.loan + sheet.termLoans + sheet.taxPayable + sheet.equity)
        XCTAssertNil(world.accountsProblem())

        // Save serialization and restore pass at SavedGame.currentVersion (130).
        let encoded = try SaveLibrary.encode(world, at: Date(timeIntervalSince1970: 1_797_800_000))
        let restored = try SaveLibrary.decode(encoded)
        XCTAssertEqual(restored, world)
        let savedJSON = try JSONEncoder().encode(SavedGame(world: world))
        let decodedSaved = try JSONDecoder().decode(SavedGame.self, from: savedJSON).world
        XCTAssertEqual(decodedSaved, world)
        XCTAssertNil(restored.accountsProblem())

        // Zero daily interest drain during early days before acquiring or operating.
        var idle = world
        try idle.advance(ticks: 7 * 1_440)
        XCTAssertEqual(idle.economy.balance, world.economy.balance)

        // Directly acquire the cheapest real line (Osaka Loop Line jrwest:O) with cash alone and keep >= NT$6M working capital.
        let bundle = try XCTUnwrap(session.realLineBundles.first { $0.id == "jrwest:O" })
        let offer = session.realLineBundleOffer(for: bundle)
        let price = try XCTUnwrap(offer.price, offer.problem ?? "")
        XCTAssertLessThan(price.total, world.economy.balance)
        XCTAssertGreaterThanOrEqual(world.economy.balance - price.total, RegionalStarterLoan.workingCapitalBuffer)
        XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")
        XCTAssertGreaterThanOrEqual(session.world.economy.balance, RegionalStarterLoan.workingCapitalBuffer)
        let afterSheet = session.world.balanceSheet()
        XCTAssertEqual(afterSheet.totalAssets, afterSheet.loan + afterSheet.termLoans + afterSheet.taxPayable + afterSheet.equity)
        XCTAssertNil(session.world.accountsProblem())
    }

    func testKyushuStandardStartsAcquireCheapestRealLineWithWorkingCapitalAndValidSave() async throws {
        // 1. Default Fukuoka start (start=0): acquires Nanakuma Line (fksubway:N).
        do {
            let directory = makeDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let launcher = await makeLauncher(in: directory, overseas: [.fukuoka], language: .traditionalChinese)
            XCTAssertTrue(launcher.startOverseasMap(.fukuoka, start: 0), launcher.message?.text ?? "")
            let session = try XCTUnwrap(launcher.session)
            let world = session.world
            XCTAssertEqual(world.economy.balance, Money(8_970_000_000))
            XCTAssertEqual(world.accounts.termLoans.count, 1)
            XCTAssertEqual(world.accounts.termLoans.first?.principal, Money(8_070_000_000))
            let sheet = world.balanceSheet()
            XCTAssertEqual(sheet.equity, NewGameOptions.Difficulty.standard.startingBalance)
            XCTAssertEqual(sheet.totalAssets, sheet.loan + sheet.termLoans + sheet.taxPayable + sheet.equity)
            XCTAssertNil(world.accountsProblem())

            let encoded = try SaveLibrary.encode(world, at: Date(timeIntervalSince1970: 1_797_800_000))
            let restored = try SaveLibrary.decode(encoded)
            XCTAssertEqual(restored, world)
            let savedJSON = try JSONEncoder().encode(SavedGame(world: world))
            XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: savedJSON).world, world)

            let bundle = try XCTUnwrap(session.realLineBundles.first { $0.id == "fksubway:N" })
            let offer = session.realLineBundleOffer(for: bundle)
            let price = try XCTUnwrap(offer.price, offer.problem ?? "")
            XCTAssertGreaterThanOrEqual(world.economy.balance - price.total, RegionalStarterLoan.workingCapitalBuffer)
            XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")
            XCTAssertGreaterThanOrEqual(session.world.economy.balance, RegionalStarterLoan.workingCapitalBuffer)
            XCTAssertNil(session.world.accountsProblem())
        }

        // 2. Kumamoto start (start=2): acquires Kumamoto City Tram (kumamotocity:A+B) with tailored starter loan.
        do {
            let directory = makeDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let launcher = await makeLauncher(in: directory, overseas: [.fukuoka], language: .traditionalChinese)
            XCTAssertTrue(launcher.startOverseasMap(.fukuoka, start: 2), launcher.message?.text ?? "")
            let session = try XCTUnwrap(launcher.session)
            let world = session.world
            XCTAssertEqual(world.economy.balance, Money(5_940_000_000))
            XCTAssertEqual(world.accounts.termLoans.first?.principal, Money(5_040_000_000))
            let bundle = try XCTUnwrap(session.realLineBundles.first { $0.id == "kumamotocity:A+kumamotocity:B" })
            let offer = session.realLineBundleOffer(for: bundle)
            let price = try XCTUnwrap(offer.price, offer.problem ?? "")
            XCTAssertGreaterThanOrEqual(world.economy.balance - price.total, RegionalStarterLoan.workingCapitalBuffer)
            XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")
            XCTAssertGreaterThanOrEqual(session.world.economy.balance, RegionalStarterLoan.workingCapitalBuffer)
            XCTAssertNil(session.world.accountsProblem())
        }
    }

    // MARK: - Unaffected maps and modes

    func testOtherRegionsAndModesReceiveNoStarterLoan() async throws {
        let standardBalance = NewGameOptions.Difficulty.standard.startingBalance

        // Taiwan (whole Taiwan)
        do {
            let directory = makeDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
            launcher.startWholeTaiwan()
            let world = try XCTUnwrap(launcher.session?.world)
            XCTAssertEqual(world.economy.balance, standardBalance)
            XCTAssertTrue(world.accounts.termLoans.isEmpty)
        }

        // Blank map
        do {
            let directory = makeDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
            launcher.startNewGame()
            let world = try XCTUnwrap(launcher.session?.world)
            XCTAssertEqual(world.economy.balance, standardBalance)
            XCTAssertTrue(world.accounts.termLoans.isEmpty)
        }

        // Hong Kong
        do {
            let directory = makeDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let launcher = await makeLauncher(in: directory, overseas: [.hongKong], language: .traditionalChinese)
            XCTAssertTrue(launcher.startOverseasMap(.hongKong), launcher.message?.text ?? "")
            let world = try XCTUnwrap(launcher.session?.world)
            XCTAssertEqual(world.economy.balance, standardBalance)
            XCTAssertTrue(world.accounts.termLoans.isEmpty)
        }

        // Rovaniemi
        do {
            let directory = makeDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let launcher = await makeLauncher(in: directory, overseas: [.rovaniemi], language: .traditionalChinese)
            XCTAssertTrue(launcher.startOverseasMap(.rovaniemi), launcher.message?.text ?? "")
            let world = try XCTUnwrap(launcher.session?.world)
            XCTAssertEqual(world.economy.balance, standardBalance)
            XCTAssertTrue(world.accounts.termLoans.isEmpty)
        }

        // Kansai with unlimited funds
        do {
            let directory = makeDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let launcher = await makeLauncher(in: directory, overseas: [.kansai], language: .traditionalChinese)
            launcher.newGameOptions.funds = .unlimited
            XCTAssertTrue(launcher.startOverseasMap(.kansai), launcher.message?.text ?? "")
            let world = try XCTUnwrap(launcher.session?.world)
            XCTAssertTrue(world.economy.unlimitedFunds)
            XCTAssertEqual(world.economy.balance, standardBalance)
            XCTAssertTrue(world.accounts.termLoans.isEmpty)
        }

        // Kansai in Demo mode
        do {
            let directory = makeDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let launcher = await makeLauncher(in: directory, overseas: [.kansai], language: .traditionalChinese, demo: true)
            XCTAssertTrue(launcher.startOverseasMap(.kansai), launcher.message?.text ?? "")
            let world = try XCTUnwrap(launcher.session?.world)
            XCTAssertTrue(world.economy.unlimitedFunds)
            XCTAssertEqual(world.economy.balance, standardBalance)
            XCTAssertTrue(world.accounts.termLoans.isEmpty)
        }
    }

    // MARK: - Trilingual opening notice and NewsLog

    func testTrilingualOpeningFinancingNoticeAndNewsLog() async throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = await makeLauncher(in: directory, overseas: [.kansai], language: .japanese)
        XCTAssertTrue(launcher.startOverseasMap(.kansai, start: 0), launcher.message?.text ?? "")
        let session = try XCTUnwrap(launcher.session)
        let loan = try XCTUnwrap(session.world.accounts.termLoans.first)
        let grant = RegionalStarterLoan.Grant(city: .kansai, loan: loan, targetOpeningCash: Money(9_300_000_000))

        // Direct formatting in all 3 languages (TWD).
        let en = grant.noticeText(in: .english, currency: .twd)
        let zh = grant.noticeText(in: .traditionalChinese, currency: .twd)
        let ja = grant.noticeText(in: .japanese, currency: .twd)
        let expectedAmount = Money(8_400_000_000).moneyText(in: .twd)

        XCTAssertEqual(loan.principal, Money(8_400_000_000))
        XCTAssertEqual(
            en,
            "Opening financing of \(expectedAmount) (10-year term) has been approved to help acquire your first real line. Repay when due or early in Finance."
        )
        XCTAssertEqual(
            zh,
            "已核撥開局建設融資 \(expectedAmount)（10 年期），協助收購首條真實路線，往後依期償還或於「財務」提前還款。"
        )
        XCTAssertEqual(
            ja,
            "最初の実在路線の買収に向けて、開業建設融資 \(expectedAmount)（期間10年の定期借入）が承認されました。満期時に返済するか、「財務」から繰上返済できます。"
        )
        XCTAssertFalse(ja.contains("Opening financing"), "Japanese must not fall back to English")

        // NewsLog entry renders cleanly in all 3 languages without falling back to English in Japanese.
        let newsItem = try XCTUnwrap(session.news.items.first)
        XCTAssertEqual(newsItem.category, .success)
        XCTAssertEqual(newsItem.day, 0)
        let expectedCurrency = session.displayCurrency
        XCTAssertEqual(newsItem.text(in: .english), grant.noticeText(in: .english, currency: expectedCurrency))
        XCTAssertEqual(newsItem.text(in: .traditionalChinese), grant.noticeText(in: .traditionalChinese, currency: expectedCurrency))
        XCTAssertEqual(newsItem.text(in: .japanese), grant.noticeText(in: .japanese, currency: expectedCurrency))
        XCTAssertFalse(newsItem.text(in: .japanese).contains("Opening financing"))

        // Status message set on opening in launcher's language.
        XCTAssertEqual(session.message?.kind, .success)
        XCTAssertEqual(session.message?.text, grant.noticeText(in: .japanese, currency: expectedCurrency))

        // Local currency (JPY) formatting works cleanly without hardcoded NT$.
        let jaJPY = grant.noticeText(in: .japanese, currency: .jpy)
        XCTAssertTrue(jaJPY.contains(DisplayCurrency.jpy.symbol))
        XCTAssertFalse(jaJPY.contains("NT$"))
    }
}
