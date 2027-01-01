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
    // MARK: - Shared immutable data, parallel bundle offers, and teardown (decision 2532)

    private struct StartKey: Hashable, Sendable {
        let city: OverseasMap
        let start: Int
        let wholeMap: Bool
        let bundleID: String
    }

    private struct PreparedStart {
        let started: Bool
        let startMessage: String
        let opening: GameSession?
        let offer: RealLineBundleOffer?
    }

    /// Starts checked by both the single-city end-to-end tests and the
    /// all-starts sweep, so their opening session and bundle offer are built once.
    private static let reusedKeys: Set<StartKey> = [
        StartKey(city: .kansai, start: 0, wholeMap: false, bundleID: "jrwest:O"),
        StartKey(city: .fukuoka, start: 0, wholeMap: false, bundleID: "fksubway:N"),
        StartKey(city: .fukuoka, start: 2, wholeMap: false, bundleID: "kumamotocity:A+kumamotocity:B"),
    ]

    private static var taiwanBaseData: RealWorldData?
    private static var cachedGrounds: [OverseasMap: OverseasGround] = [:]
    private static var cachedNoBuilds: [OverseasMap: RealNoBuildLand?] = [:]
    private static var cachedRailways: [Set<OverseasMap>: RealRailways.Loaded] = [:]
    private static var cachedRealWorldData: [Set<OverseasMap>: RealWorldData] = [:]
    private static var sharedStarts: [StartKey: PreparedStart] = [:]
    private static let offers = TestBuildPool<StartKey, RealLineBundleOffer>()

    override class func tearDown() {
        MainActor.assumeIsolated {
            offers.end()
            sharedStarts = [:]
            cachedRealWorldData = [:]
            cachedRailways = [:]
            cachedNoBuilds = [:]
            cachedGrounds = [:]
            taiwanBaseData = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func realWorldData(overseas: Set<OverseasMap>) -> RealWorldData {
        if let cached = cachedRealWorldData[overseas] { return cached }
        let base: RealWorldData
        if let existing = taiwanBaseData {
            base = existing
        } else {
            let loaded = RealWorldData.load(
                overseas: [],
                pack: { _ in nil },
                manifest: { _ in nil },
                file: RealWorldDataLoadTests.file
            )
            taiwanBaseData = loaded
            base = loaded
        }
        var places = base.places
        var overseasGrounds: [OverseasGround] = []
        for city in OverseasMap.allCases where overseas.contains(city) {
            let land: RealNoBuildLand?
            if let cached = cachedNoBuilds[city] {
                land = cached
            } else {
                let loaded = HongKongRailwaysTests.pack(city)?.noBuildLand(airfields: false)
                cachedNoBuilds[city] = loaded
                land = loaded
            }
            if let land {
                let taiwan = places?.noBuild
                places?.noBuild = taiwan.map { $0.adding(land) } ?? land
            }
            let ground: OverseasGround?
            if let cached = cachedGrounds[city] {
                ground = cached
            } else if let pack = HongKongRailwaysTests.pack(city),
                      let loaded = try? OverseasGround(city: city, pack: pack) {
                cachedGrounds[city] = loaded
                ground = loaded
            } else {
                ground = nil
            }
            if let ground { overseasGrounds.append(ground) }
        }
        let loadedRailways: RealRailways.Loaded
        if let cached = cachedRailways[overseas] {
            loadedRailways = cached
        } else {
            let loaded = RealRailways.load(
                overseas: overseas,
                pack: HongKongRailwaysTests.pack,
                file: RealWorldDataLoadTests.file
            )
            cachedRailways[overseas] = loaded
            loadedRailways = loaded
        }
        let railwayFiles = Set(loadedRailways.issues.map(\.file))
        let mergedIssues = base.issues.filter { !railwayFiles.contains($0.file) } + loadedRailways.issues
        var data = RealWorldData(
            population: base.population,
            places: places,
            water: base.water,
            heights: base.heights,
            coverage: base.coverage,
            placeNames: base.placeNames,
            realBuses: base.realBuses,
            coaches: base.coaches,
            railways: loadedRailways.railways,
            issues: mergedIssues
        )
        data.overseas = overseasGrounds
        data.overseasAwaited = []
        data.overseasUnreadable = []
        data.sightVisitors = base.sightVisitors
        data.landCover = base.landCover
        cachedRealWorldData[overseas] = data
        return data
    }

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
        let data = Self.realWorldData(overseas: overseas)
        await launcher.loadRealWorldData { data }.value
        return launcher
    }

    private func prepareStart(
        city: OverseasMap,
        start: Int,
        wholeMap: Bool = false,
        bundleID: String
    ) async throws -> PreparedStart {
        let key = StartKey(city: city, start: start, wholeMap: wholeMap, bundleID: bundleID)
        if let cached = Self.sharedStarts[key] {
            return PreparedStart(
                started: cached.started,
                startMessage: cached.startMessage,
                opening: cached.opening?.copy().kept(),
                offer: cached.offer
            )
        }
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = await makeLauncher(in: directory, overseas: [city], language: .traditionalChinese)
        let started = launcher.startOverseasMap(city, wholeMap: wholeMap, start: start)
        let startMessage = launcher.message?.text ?? ""
        let opening = launcher.session?.kept()
        let offer: RealLineBundleOffer?
        if let opening, let bundle = opening.realLineBundles.first(where: { $0.id == bundleID }) {
            offer = opening.realLineBundleOffer(for: bundle)
        } else {
            offer = nil
        }
        let prepared = PreparedStart(started: started, startMessage: startMessage, opening: opening, offer: offer)
        if Self.reusedKeys.contains(key) {
            Self.sharedStarts[key] = prepared
        }
        return PreparedStart(
            started: prepared.started,
            startMessage: prepared.startMessage,
            opening: prepared.opening?.copy().kept(),
            offer: prepared.offer
        )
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

        // Kyushu local starts (0...7) & wholeMap scale cleanly to their measured cheapest bundle.
        let kyushuCases: [(start: Int, wholeMap: Bool, target: Int64, loan: Int64)] = [
            (1, false, 20_130_000_000, 19_230_000_000),  // Saga jrkyushu:RK NT$177,288,597
            (2, false, 5_940_000_000, 5_040_000_000),    // Kumamoto tram NT$48,540,275
            (3, false, 5_160_000_000, 4_260_000_000),    // Nagasaki tram NT$41,397,147
            (4, false, 6_660_000_000, 5_760_000_000),    // Kagoshima tram NT$55,090,652
            (5, false, 5_880_000_000, 4_980_000_000),    // Shimonoseki / Kitakyushu Monorail NT$47,824,275
            (6, false, 50_610_000_000, 49_710_000_000),  // Oita jrkyushu:HH NT$454,628,326
            (7, false, 196_380_000_000, 195_480_000_000), // Miyazaki jrkyushu:NP+NS NT$1,779,797,397
            (0, true, 4_890_000_000, 3_990_000_000),     // Kyushu wholeMap Kitakyushu Monorail NT$38,986,035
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
            XCTAssertEqual(plan?.targetOpeningCash, Money(entry.target), "fukuoka start=\(entry.start) wholeMap=\(entry.wholeMap)")
            XCTAssertEqual(plan?.principal, Money(entry.loan), "fukuoka start=\(entry.start) wholeMap=\(entry.wholeMap)")
            XCTAssertEqual((plan?.principal.amount ?? -1) % step, 0)
        }

        // Kansai local starts (0...5) & wholeMap scale cleanly to their measured cheapest bundle.
        let kansaiCases: [(start: Int, wholeMap: Bool, target: Int64, loan: Int64)] = [
            (1, false, 21_150_000_000, 20_250_000_000), // Kyoto hankyu:HK NT$186,748,399
            (2, false, 10_740_000_000, 9_840_000_000),  // Kobe jrwest:O (incl. land) NT$91,909,454
            (3, false, 11_010_000_000, 10_110_000_000), // Nara jrwest:O (incl. land) NT$94,459,454
            (4, false, 26_940_000_000, 26_040_000_000), // Otsu hankyu:HK (incl. land) NT$239,248,399
            (5, false, 25_650_000_000, 24_750_000_000), // Wakayama jrwest:R+S NT$227,642,775
            (0, true, 9_300_000_000, 8_400_000_000),    // Kansai wholeMap jrwest:O NT$78,974,335
        ]
        for entry in kansaiCases {
            let plan = RegionalStarterLoan.plan(
                for: .kansai,
                start: entry.start,
                wholeMap: entry.wholeMap,
                currentBalance: standard,
                mode: .management,
                unlimitedFunds: false,
                isDemo: false
            )
            XCTAssertEqual(plan?.targetOpeningCash, Money(entry.target), "kansai start=\(entry.start) wholeMap=\(entry.wholeMap)")
            XCTAssertEqual(plan?.principal, Money(entry.loan), "kansai start=\(entry.start) wholeMap=\(entry.wholeMap)")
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
        let prepared = try await prepareStart(city: .kansai, start: 0, bundleID: "jrwest:O")
        XCTAssertTrue(prepared.started, prepared.startMessage)
        let session = try XCTUnwrap(prepared.opening)
        defer { _ = session.kept() }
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
        let offer = prepared.offer ?? session.realLineBundleOffer(for: bundle)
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
            let prepared = try await prepareStart(city: .fukuoka, start: 0, bundleID: "fksubway:N")
            XCTAssertTrue(prepared.started, prepared.startMessage)
            let session = try XCTUnwrap(prepared.opening)
            defer { _ = session.kept() }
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
            let offer = prepared.offer ?? session.realLineBundleOffer(for: bundle)
            let price = try XCTUnwrap(offer.price, offer.problem ?? "")
            XCTAssertGreaterThanOrEqual(world.economy.balance - price.total, RegionalStarterLoan.workingCapitalBuffer)
            XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")
            XCTAssertGreaterThanOrEqual(session.world.economy.balance, RegionalStarterLoan.workingCapitalBuffer)
            XCTAssertNil(session.world.accountsProblem())
        }

        // 2. Kumamoto start (start=2): acquires Kumamoto City Tram (kumamotocity:A+B) with tailored starter loan.
        do {
            let prepared = try await prepareStart(city: .fukuoka, start: 2, bundleID: "kumamotocity:A+kumamotocity:B")
            XCTAssertTrue(prepared.started, prepared.startMessage)
            let session = try XCTUnwrap(prepared.opening)
            defer { _ = session.kept() }
            let world = session.world
            XCTAssertEqual(world.economy.balance, Money(5_940_000_000))
            XCTAssertEqual(world.accounts.termLoans.first?.principal, Money(5_040_000_000))
            let bundle = try XCTUnwrap(session.realLineBundles.first { $0.id == "kumamotocity:A+kumamotocity:B" })
            let offer = prepared.offer ?? session.realLineBundleOffer(for: bundle)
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
            let world = try XCTUnwrap(launcher.session?.kept().world)
            XCTAssertEqual(world.economy.balance, standardBalance)
            XCTAssertTrue(world.accounts.termLoans.isEmpty)
        }

        // Blank map
        do {
            let directory = makeDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
            launcher.startNewGame()
            let world = try XCTUnwrap(launcher.session?.kept().world)
            XCTAssertEqual(world.economy.balance, standardBalance)
            XCTAssertTrue(world.accounts.termLoans.isEmpty)
        }

        // Hong Kong
        do {
            let directory = makeDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let launcher = await makeLauncher(in: directory, overseas: [.hongKong], language: .traditionalChinese)
            XCTAssertTrue(launcher.startOverseasMap(.hongKong), launcher.message?.text ?? "")
            let world = try XCTUnwrap(launcher.session?.kept().world)
            XCTAssertEqual(world.economy.balance, standardBalance)
            XCTAssertTrue(world.accounts.termLoans.isEmpty)
        }

        // Rovaniemi
        do {
            let directory = makeDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let launcher = await makeLauncher(in: directory, overseas: [.rovaniemi], language: .traditionalChinese)
            XCTAssertTrue(launcher.startOverseasMap(.rovaniemi), launcher.message?.text ?? "")
            let world = try XCTUnwrap(launcher.session?.kept().world)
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
            let world = try XCTUnwrap(launcher.session?.kept().world)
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
            let world = try XCTUnwrap(launcher.session?.kept().world)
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
        let session = try XCTUnwrap(launcher.session).kept()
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

    // MARK: - Decision 1801 (PATCH-4 / R-04): full starts coverage & pack.json order lock

    private struct PackStartsManifest: Decodable {
        struct StartEntry: Decodable, Equatable {
            let name: String
            let english: String
        }
        let starts: [StartEntry]
    }

    private static var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    /// Decision 1801: locks the `starts` name order in `fukuoka/pack.json` and
    /// `kansai/pack.json` so reordering or inserting a starting city cannot
    /// silently misalign `RegionalStarterLoan.referenceCheapestLinePrice`.
    func testMapPackStartsOrderMatchesStarterLoanIndices() throws {
        let fukuokaURL = Self.repoRoot.appendingPathComponent("RailwayGameApp/Resources/MapPacks/fukuoka/pack.json")
        let fukuokaManifest = try JSONDecoder().decode(PackStartsManifest.self, from: Data(contentsOf: fukuokaURL))
        XCTAssertEqual(
            fukuokaManifest.starts,
            [
                .init(name: "福岡", english: "Fukuoka"),
                .init(name: "佐賀", english: "Saga"),
                .init(name: "熊本", english: "Kumamoto"),
                .init(name: "長崎", english: "Nagasaki"),
                .init(name: "鹿兒島", english: "Kagoshima"),
                .init(name: "下關", english: "Shimonoseki"),
                .init(name: "大分", english: "Oita"),
                .init(name: "宮崎", english: "Miyazaki"),
            ],
            "fukuoka/pack.json starts order must stay aligned with RegionalStarterLoan indices 0...7"
        )

        let kansaiURL = Self.repoRoot.appendingPathComponent("RailwayGameApp/Resources/MapPacks/kansai/pack.json")
        let kansaiManifest = try JSONDecoder().decode(PackStartsManifest.self, from: Data(contentsOf: kansaiURL))
        XCTAssertEqual(
            kansaiManifest.starts,
            [
                .init(name: "大阪", english: "Osaka"),
                .init(name: "京都", english: "Kyoto"),
                .init(name: "神戶", english: "Kobe"),
                .init(name: "奈良", english: "Nara"),
                .init(name: "大津", english: "Otsu"),
                .init(name: "和歌山", english: "Wakayama"),
            ],
            "kansai/pack.json starts order must stay aligned with RegionalStarterLoan indices 0...5"
        )
    }

    private struct StartAcquisitionCase {
        let start: Int
        let wholeMap: Bool
        let label: String
        let expectedCheapestBundleID: String
    }

    private func verifyEveryStartCanAcquireCheapestRealLine(
        city: OverseasMap,
        cases: [StartAcquisitionCase]
    ) async throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = await makeLauncher(in: directory, overseas: [city], language: .traditionalChinese)

        struct PendingCase {
            let entry: StartAcquisitionCase
            let key: StartKey
            let opening: GameSession
            let bundle: RealLineBundle
            let precomputedOffer: RealLineBundleOffer?
            let startMessage: String
        }

        // Schedule the heaviest bundles first (LPT) so worker threads finish closer together.
        func offerWeight(_ bundleID: String) -> Int {
            switch bundleID {
            case "jrkyushu:NP+jrkyushu:NS": return 5
            case "jrkyushu:HH", "jrwest:R+jrwest:S": return 4
            case "jrkyushu:RK", "hankyu:HK": return 3
            case "kumamotocity:A+kumamotocity:B", "nagasakitram:1+nagasakitram:3", "kagoshimatram:1+kagoshimatram:2": return 2
            default: return 1
            }
        }

        var failuresByIndex: [Int: [String]] = [:]
        var pendingByIndex: [Int: PendingCase] = [:]
        var toSchedule: [(weight: Int, key: StartKey, laying: RealLineLaying, bundle: RealLineBundle)] = []

        for (index, entry) in cases.enumerated() {
            let key = StartKey(city: city, start: entry.start, wholeMap: entry.wholeMap, bundleID: entry.expectedCheapestBundleID)
            let session: GameSession
            let startMessage: String
            let precomputedOffer: RealLineBundleOffer?
            if let cached = Self.sharedStarts[key], cached.started, let opening = cached.opening {
                session = opening
                startMessage = cached.startMessage
                precomputedOffer = cached.offer
            } else {
                guard launcher.startOverseasMap(city, wholeMap: entry.wholeMap, start: entry.start),
                      let startedSession = launcher.session else {
                    failuresByIndex[index, default: []].append("\(entry.label): failed to start (\(launcher.message?.text ?? "no message"))")
                    continue
                }
                session = startedSession.kept()
                startMessage = launcher.message?.text ?? ""
                precomputedOffer = nil
            }

            let openingCash = session.world.economy.balance
            guard let expectedTarget = RegionalStarterLoan.targetOpeningCash(
                for: city, start: entry.start, wholeMap: entry.wholeMap
            ) else {
                failuresByIndex[index, default: []].append("\(entry.label): missing targetOpeningCash")
                continue
            }
            if openingCash != expectedTarget {
                failuresByIndex[index, default: []].append("\(entry.label): openingCash=\(openingCash.amount) != expectedTarget=\(expectedTarget.amount)")
            }

            guard let bundle = session.realLineBundles.first(where: { $0.id == entry.expectedCheapestBundleID }) else {
                failuresByIndex[index, default: []].append("\(entry.label): bundle \(entry.expectedCheapestBundleID) not found in realLineBundles")
                continue
            }

            pendingByIndex[index] = PendingCase(
                entry: entry,
                key: key,
                opening: session,
                bundle: bundle,
                precomputedOffer: precomputedOffer,
                startMessage: startMessage
            )
            if precomputedOffer == nil {
                let laying = session.realLineLaying
                toSchedule.append((offerWeight(bundle.id), key, laying, bundle))
            }
        }

        for item in toSchedule.sorted(by: { $0.weight > $1.weight }) {
            let laying = item.laying
            let bundle = item.bundle
            Self.offers.start(item.key, ahead: false) { _ in laying.offer(for: bundle) }
        }

        var failures: [String] = []
        for index in cases.indices {
            if let early = failuresByIndex[index] {
                failures.append(contentsOf: early)
            }
            guard let pending = pendingByIndex[index] else { continue }
            let entry = pending.entry
            let offer = try pending.precomputedOffer ?? Self.offers.take(pending.key)
            if Self.reusedKeys.contains(pending.key), Self.sharedStarts[pending.key] == nil {
                Self.sharedStarts[pending.key] = PreparedStart(
                    started: true,
                    startMessage: pending.startMessage,
                    opening: pending.opening,
                    offer: offer
                )
            }
            let session = Self.reusedKeys.contains(pending.key) ? pending.opening.copy().kept() : pending.opening
            defer { _ = session.kept() }
            let openingCash = session.world.economy.balance
            guard offer.problem == nil, let price = offer.price else {
                failures.append("\(entry.label): bundle \(pending.bundle.id) offer unavailable (\(offer.problem ?? "nil price"))")
                continue
            }
            let remaining = openingCash - price.total
            if remaining < RegionalStarterLoan.workingCapitalBuffer {
                failures.append(
                    "\(entry.label): bundle \(pending.bundle.id) costs \(price.total.amount) cents, openingCash=\(openingCash.amount), remaining=\(remaining.amount) < buffer \(RegionalStarterLoan.workingCapitalBuffer.amount)"
                )
                continue
            }
            guard session.acquireRealLines(offer) else {
                failures.append(
                    "\(entry.label): acquire \(pending.bundle.id) (cost=\(price.total.amount), openingCash=\(openingCash.amount)) failed: \(session.message?.text ?? "unknown")"
                )
                continue
            }
            if session.world.economy.balance < RegionalStarterLoan.workingCapitalBuffer {
                failures.append(
                    "\(entry.label): post-acquisition cash \(session.world.economy.balance.amount) < buffer \(RegionalStarterLoan.workingCapitalBuffer.amount) after buying \(pending.bundle.id)"
                )
            }
            let sheet = session.world.balanceSheet()
            if sheet.totalAssets != sheet.loan + sheet.termLoans + sheet.taxPayable + sheet.equity {
                failures.append("\(entry.label): balance sheet mismatch after buying \(pending.bundle.id)")
            }
            if let problem = session.world.accountsProblem() {
                failures.append("\(entry.label): accountsProblem after buying \(pending.bundle.id): \(problem)")
            }
        }
        XCTAssertEqual(failures, [], "Regional starter loan start-point failures:\n\(failures.joined(separator: "\n"))")
    }

    /// Decision 1801: verifies all 8 Kyushu starts (`0...7`: Fukuoka, Saga,
    /// Kumamoto, Nagasaki, Kagoshima, Shimonoseki, Oita, Miyazaki) plus
    /// `wholeMap` receive enough opening financing to buy the cheapest
    /// immediately-acquirable real line while keeping >= `workingCapitalBuffer`.
    func testAllKyushuStartsAcquireCheapestRealLineWithWorkingCapital() async throws {
        try await verifyEveryStartCanAcquireCheapestRealLine(
            city: .fukuoka,
            cases: [
                .init(start: 0, wholeMap: false, label: "fukuoka start=0 (Fukuoka)", expectedCheapestBundleID: "fksubway:N"),
                .init(start: 1, wholeMap: false, label: "fukuoka start=1 (Saga)", expectedCheapestBundleID: "jrkyushu:RK"),
                .init(start: 2, wholeMap: false, label: "fukuoka start=2 (Kumamoto)", expectedCheapestBundleID: "kumamotocity:A+kumamotocity:B"),
                .init(start: 3, wholeMap: false, label: "fukuoka start=3 (Nagasaki)", expectedCheapestBundleID: "nagasakitram:1+nagasakitram:3"),
                .init(start: 4, wholeMap: false, label: "fukuoka start=4 (Kagoshima)", expectedCheapestBundleID: "kagoshimatram:1+kagoshimatram:2"),
                .init(start: 5, wholeMap: false, label: "fukuoka start=5 (Shimonoseki)", expectedCheapestBundleID: "kitakyushumonorail:KM"),
                .init(start: 6, wholeMap: false, label: "fukuoka start=6 (Oita)", expectedCheapestBundleID: "jrkyushu:HH"),
                .init(start: 7, wholeMap: false, label: "fukuoka start=7 (Miyazaki)", expectedCheapestBundleID: "jrkyushu:NP+jrkyushu:NS"),
                .init(start: 0, wholeMap: true, label: "fukuoka wholeMap", expectedCheapestBundleID: "kitakyushumonorail:KM"),
            ]
        )
    }

    /// Decision 1801: verifies all 6 Kansai starts (`0...5`: Osaka, Kyoto, Kobe,
    /// Nara, Otsu, Wakayama) plus `wholeMap` receive enough opening financing
    /// to buy the cheapest immediately-acquirable real line while keeping
    /// >= `workingCapitalBuffer`.
    func testAllKansaiStartsAcquireCheapestRealLineWithWorkingCapital() async throws {
        try await verifyEveryStartCanAcquireCheapestRealLine(
            city: .kansai,
            cases: [
                .init(start: 0, wholeMap: false, label: "kansai start=0 (Osaka)", expectedCheapestBundleID: "jrwest:O"),
                .init(start: 1, wholeMap: false, label: "kansai start=1 (Kyoto)", expectedCheapestBundleID: "hankyu:HK"),
                .init(start: 2, wholeMap: false, label: "kansai start=2 (Kobe)", expectedCheapestBundleID: "jrwest:O"),
                .init(start: 3, wholeMap: false, label: "kansai start=3 (Nara)", expectedCheapestBundleID: "jrwest:O"),
                .init(start: 4, wholeMap: false, label: "kansai start=4 (Otsu)", expectedCheapestBundleID: "hankyu:HK"),
                .init(start: 5, wholeMap: false, label: "kansai start=5 (Wakayama)", expectedCheapestBundleID: "jrwest:R+jrwest:S"),
                .init(start: 0, wholeMap: true, label: "kansai wholeMap", expectedCheapestBundleID: "jrwest:O"),
            ]
        )
    }
}
