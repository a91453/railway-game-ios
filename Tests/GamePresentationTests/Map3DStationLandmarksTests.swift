import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1020: the station landmarks (``Map3DStationLandmark``), one
/// rule for each: they stand before and after their line is bought, with
/// nothing of them in the room the trains and the platforms need; a
/// station of the game under one draws no building, entrances or canopies
/// of its own, only its platforms; Duoliang's stands on the South Link
/// Line's rails, the line between its two platforms.
@MainActor
final class Map3DStationLandmarksTests: XCTestCase {
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    // MARK: - Kyushu's games, each purchase made once (decision 2514)

    /// A game on Kyushu's map as far as a test goes on with it: begun at the
    /// `start`th place, the tiles round `covering` bought first, then
    /// `bought` in that order, each as the lines are sold together
    /// (`asSold`), with four times what every line costs, or one line by
    /// itself, with that once.
    private struct Game: Hashable, Sendable {
        var start = 0
        var covering: String?
        var asSold = true
        var bought: [[String]] = []

        /// A game that buys `lines` one by one.
        static func oneByOne(_ lines: String...) -> Game { Game(asSold: false, bought: lines.map { [$0] }) }

        /// The same game after `count` of its purchases.
        func after(_ count: Int) -> Game {
            var game = self
            game.bought = Array(bought.prefix(count))
            return game
        }

        /// The game before its last purchase.
        var before: Game { after(bought.count - 1) }

        func comes(before later: Game) -> Bool {
            bought.count <= later.bought.count && later.after(bought.count) == self
        }
    }

    private enum Offer: Sendable {
        case one(RealLineOffer), together(RealLineBundleOffer)
    }

    /// The games the tests go on with. Each purchase is laid out off the main
    /// actor, as the app does it (decision 497), and made on it, on a copy of
    /// the game before it, so that a prefix several tests share is bought
    /// once and lines of different games are laid out side by side. A session
    /// here is never handed out: a test gets a copy of its own.
    @MainActor
    private final class Games {
        private struct Made {
            let session: GameSession
            /// Each purchase, for the test that asks for the game to check.
            let purchases: [(lines: [String], bought: Bool, message: String)]
        }

        /// What the tests ask for last, one entry a test, in the order they
        /// run: a game is kept while one it comes before is left here.
        private var left: [Game]
        private var made: [Game: Result<Made, any Error>] = [:]
        private var underWay: Set<Game> = []
        private let offers = TestBuildPool<Game, Offer>()
        /// The first game asked for with a purchase in it: when one is that it
        /// does not lead to, more than one test is run.
        private var first: Game?, isAhead = false

        /// The map's ground, read once, and a game on it without a line.
        private let ground: OverseasGround, blank: GameSession

        init(tests: [Game]) throws {
            left = tests
            ground = try FukuokaRailwaysTests.ground()
            blank = try Map3DStationLandmarksTests.open(Game(), on: ground).kept()
            // The real railways on the map, the same for every game on it.
            _ = blank.realRailwayTraces
        }

        /// As ``GameSession/copy()``, but handed the ground's heights before
        /// `session`'s world, not after: they are looked over all along the
        /// world's track, which takes seconds once it has a Shinkansen.
        private func copy(_ session: GameSession) -> GameSession {
            let copy = blank.copy()
            copy.world = session.world
            copy.buyableRealLinesMemo = session.buyableRealLinesMemo
            return copy
        }

        /// A copy of `game`, which a test goes on with from here.
        func session(_ game: Game) throws -> GameSession {
            want(game, ahead: false)
            // More than one test is run: the rest are laid out ahead, on the
            // threads left over.
            if !game.bought.isEmpty, !isAhead {
                if let first { isAhead = !first.comes(before: game) } else { first = game }
                if isAhead { for later in left { want(later, ahead: true) } }
            }
            // Even where `game` is there, so that the threads are kept busy.
            buyWhatIsLaidOut()
            while made[game] == nil {
                offers.wait(forAnyOf: underWay)
                buyWhatIsLaidOut()
            }
            let found = try made[game]!.get()
            for purchase in found.purchases { XCTAssertTrue(purchase.bought, "\(purchase.lines): \(purchase.message)") }
            if let index = left.firstIndex(of: game) {
                left.remove(at: index)
                made = made.filter { kept, _ in underWay.contains { kept.comes(before: $0) } || left.contains { kept.comes(before: $0) } }
            }
            return copy(found.session)
        }

        /// Has `game`'s next purchase laid out: the first one not made yet.
        private func want(_ game: Game, ahead: Bool) {
            guard made[game] == nil else { return }
            guard !game.bought.isEmpty else {
                made[game] = Result { Made(session: copy(try Map3DStationLandmarksTests.open(game, on: ground).kept()), purchases: []) }
                return
            }
            want(game.before, ahead: ahead)
            wanted[game] = ahead && wanted[game] != false
            layOut(game)
        }

        /// The games to be bought, and whether each is only ahead.
        private var wanted: [Game: Bool] = [:]

        private func layOut(_ game: Game) {
            guard let ahead = wanted[game], let before = made[game.before], let lines = game.bought.last else { return }
            do {
                let session = try before.get().session, laying = session.realLineLaying
                let work: TestBuildPool<Game, Offer>.Work
                if game.asSold {
                    let bundle = try XCTUnwrap(session.realLineBundles.first { $0.lines.map(\.id) == lines }, "\(lines) sold together")
                    work = { _ in .together(laying.offer(for: bundle)) }
                } else {
                    let line = try XCTUnwrap(session.buyableRealLines.first { [$0.id] == lines }, "missing \(lines)")
                    work = { _ in .one(laying.offer(for: line)) }
                }
                underWay.insert(game)
                offers.start(game, ahead: ahead, work)
            } catch {
                made[game] = .failure(error)
                wanted[game] = nil
            }
        }

        /// Makes every purchase whose offer is there, and has what comes
        /// after each laid out.
        private func buyWhatIsLaidOut() {
            for game in underWay where offers.isMade(game) {
                underWay.remove(game)
                wanted[game] = nil
                made[game] = Result {
                    let before = try made[game.before]!.get(), session = copy(before.session)
                    let bought: Bool, problem: String?
                    switch try offers.take(game) {
                    case .one(let offer): (bought, problem) = (session.acquireRealLine(offer), offer.problem)
                    case .together(let offer): (bought, problem) = (session.acquireRealLines(offer), offer.problemText(in: .traditionalChinese))
                    }
                    let purchase = (lines: game.bought.last!, bought: bought, message: problem ?? session.message?.text ?? "")
                    return Made(session: session.kept(), purchases: before.purchases + [purchase])
                }
            }
            for game in Array(wanted.keys) where !underWay.contains(game) { layOut(game) }
        }

        func end() {
            offers.end()
            made = [:]
            underWay = []
            wanted = [:]
        }
    }

    private static var opened: Games?

    private static func session(_ game: Game) throws -> GameSession {
        if let opened { return try opened.session(game) }
        let made = try Games(tests: [
            beppu, hakata, izumi, kagoshimaChuo, kokura, kurume, miyazaki, nagasaki, nobeoka, oita, saga, sendai, takeoOnsen, shinkansen,
            tokuyama, tosu,
        ])
        opened = made
        return try made.session(game)
    }

    private static let shinkansen = Game.oneByOne(KyushuShinkansenTests.id)
    private static let kurume = shinkansen
    private static let hakata = Game.oneByOne("jrkyushu:RK", "kyushushinkansen:KS", "sanyoshinkansen:SY", "fksubway:K", "fksubway:N")
    private static let takeoOnsen = Game.oneByOne(RelayKamomeTests.id, NishiKyushuShinkansenTests.id)
    private static let kokura = Game(covering: Map3DKokuraStation.registration.id,
                                     bought: [[NippoLineTests.north, NippoLineTests.south], [KyushuShinkansenTests.id], [SanyoShinkansenTests.id]])
    private static let tosu = Game(bought: [[RelayKamomeTests.id]])
    private static let tokuyama = Game(bought: [[KyushuShinkansenTests.id], [SanyoShinkansenTests.id]])
    private static let izumi = Game(bought: [[KyushuShinkansenTests.id]])
    private static let sendai = izumi
    private static let nobeoka = Game(start: 7, covering: Map3DNobeokaStation.registration.id, bought: [[NippoLineTests.north, NippoLineTests.south]])
    private static let miyazaki = Game(start: 7, bought: [[NippoLineTests.north, NippoLineTests.south]])
    private static let kagoshimaChuo = Game(start: KagoshimaTramTests.kagoshima,
                                            bought: [[KagoshimaTramTests.one, KagoshimaTramTests.two], [KyushuShinkansenTests.id]])
    private static let nagasaki = Game(start: 3, bought: [[NagasakiTramTests.one, NagasakiTramTests.three], [NishiKyushuShinkansenTests.id]])
    private static let oita = Game(start: NippoLineTests.oita, bought: [[NippoLineTests.north, NippoLineTests.south], [HohiLineTests.id]])
    private static let beppu = oita.after(1)
    private static let saga = Game(start: 1, bought: [[RelayKamomeTests.id]])

    /// `game` on `ground` as it begins, before it buys a line.
    private static func open(_ game: Game, on ground: OverseasGround) throws -> GameSession {
        let landmark = try game.covering.map { try XCTUnwrap(Map3DLandmarkRegistry.registration($0)) }
        return try open(ground, start: game.start, balance: Money((game.asSold ? 4 : 1) * RelayKamomeTests.everyLine.amount), covering: landmark)
    }

    /// A game on Kyushu's map as the launcher starts it, with the tiles round
    /// `landmark` bought where there is one.
    private static func open(_ ground: OverseasGround, start: Int, balance: Money, covering landmark: Map3DLandmarkRegistration?) throws -> GameSession {
        var world = GameWorld.newOverseasGame(ground, balance: balance, start: start)
        try world.mapGround()
        if let landmark {
            let pos = try XCTUnwrap(RealWorldFrame(world: world)).worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            try buyTiles(to: PlanPoint(x: Int64(pos.x.rounded()), y: Int64(pos.y.rounded())), in: &world)
        }
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = try FukuokaRailwaysTests.railways()
        session.population = ground.population
        session.water = ground.water
        session.heights = ground.heights
        return session
    }

    override class func tearDown() {
        MainActor.assumeIsolated {
            opened?.end()
            opened = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    /// The twelve station landmarks (Mojiko's, Penny's Bay's, Takeo-Onsen's,
    /// Kurume's, Kokura's and Kyushu batch 2's Tosu, Kagoshima-Chuo,
    /// Nagasaki and Oita) are registered as such, and Kumamoto's tower is
    /// not (no track runs through it).
    func testTheStationLandmarks() {
        let stations = Map3DLandmarkRegistry.landmarks.filter { $0.station != nil }.map(\.id)
        XCTAssertEqual(Set(stations), [
            "hakata-station", "kumamoto-station", "duoliang-station", "jp-mojiko-station",
            "hk-resort-station", "jp-station-takeo-onsen", "jp-station-kurume", "jp-station-kokura",
            "jp-station-tosu", "jp-station-kagoshima-chuo", "jp-station-nagasaki", "jp-station-oita",
            "jp-station-saga", "jp-station-miyazaki", "jp-station-beppu", "jp-station-sasebo",
            // Decision 1284: Kansai's four (Map3DKansaiStationsTests).
            "jp-station-osaka", "jp-station-shin-osaka", "jp-station-kyoto", "jp-station-hankyu-osaka-umeda",
            // Decision 1293: four of Kansai's south (Map3DKansaiStationsTests).
            "jp-station-kansai-airport", "jp-station-nankai-namba", "jp-station-shin-imamiya", "jp-station-tennoji",
            // Decision 1774: JR Shin-Tosu Station (Map3DShinTosuStationTests).
            "jp-station-shin-tosu",
            // Decision 1778: JR Shin-Shimonoseki Station (Map3DShinShimonosekiStationTests).
            "jp-station-shin-shimonoseki",
            // Decision 1780: JR Miyazaki Airport Station (Map3DMiyazakiAirportStationTests).
            "jp-station-miyazaki-airport",
            // Decision 1788: JR Hyugashi Station (Map3DHyugashiStationTests).
            "jp-station-hyugashi",
            // Decision 1789: JR Shin-Suizenji Station (Map3DShinSuizenjiStationTests).
            "jp-station-shin-suizenji",
            // Decision 1808: JR Aso Station (Map3DAsoStationTests).
            "jp-station-aso",
            // Decision 2226: JR Yufuin Station (Map3DYufuinStationTests).
            "jp-station-yufuin",
            // Decision 2121: Nankai's Wakayamashi (Map3DWakayamashiStationTests).
            "jp-station-wakayamashi",
            // Decision 2234: Izumi Station (Map3DIzumiStationTests).
            "jp-station-izumi", "jp-station-izumi-grounds",
            // Decision 2081: JR Maibara Station (Map3DMaibaraStationTests).
            "jp-station-maibara",
            // Decision 2129: JR Tokuyama Station (Map3DTokuyamaStationTests).
            "jp-station-tokuyama", "jp-station-yufuin",
            // Decision 2224: JR Nobeoka Station (Map3DNobeokaStationTests).
            "jp-station-nobeoka-encross",
            // Decision 2225: JR Sendai Station in Kagoshima (Map3DSendaiKyushuStationTests).
            "jp-station-sendai", "jp-station-sendai-grounds",
            // Decision 1902: the Kaohsiung light rail's Love Pier (Map3DLovePierStationTests).
            "tw-station-kaohsiung-c11-love-pier",
            // Decision 2003: Kaohsiung Main Station's canopy (Map3DKaohsiungNewStationTests).
            "tw-landmark-kaohsiung-new-station",
            // Decision 2080: Kobe Station's west front (Map3DKobeStationTests).
            "jp-station-kobe",
            // Decision 2222: Yilan Station and the forest across the street (Map3DYilanStationTests).
            "tw-station-yilan",
            // Decision 2247: Kemijärvi (Map3DDecision2247LandmarksTests).
            "fi-station-kemijarvi",
            // Decision 2235: Zuoying and Xinzuoying (Map3DZuoyingStationTests).
            "tw-station-hsr-zuoying",
            // Decision 2244: Taichung's high-speed station, Xinwuri and the metro's (Map3DTaichungHSRStationTests).
            "tw-station-hsr-taichung", "tw-station-hsr-taichung-grounds",
            // Decision 2298: the Taichung MRT's Beitun Main (Map3DBeitunMainStationTests).
            "tw-station-tmrt-beitun-main",
            // Decision 2308: TRA's and the Taichung MRT's Daqing (Map3DDaqingStationsTests).
            "tw-station-tra-daqing", "tw-station-tmrt-daqing",
            // Decision 2312: TRA's and the Taichung MRT's Songzhu (Map3DSongzhuStationsTests).
            "tw-station-tra-songzhu", "tw-station-tmrt-songzhu",
            // Decision 2399: TRA's Tanzi (Map3DDecision2399LandmarksTests).
            "tw-station-tra-tanzi",
            // Decision 2366: the Taichung MRT's Taichung City Hall (Map3DTaichungCityHallMRTStationTests).
            "tw-station-tmrt-taichung-city-hall",
            // Decision 2395: the Taichung MRT's Wenxin Zhongqing and Fengle Park (Map3DDecision2395LandmarksTests).
            "tw-station-tmrt-wenxin-zhongqing",
            "tw-station-tmrt-fengle-park",
            // Decision 2295: TRA's and the Taichung MRT's Wuri (Map3DWuriStationsTests).
            "tw-station-tra-wuri", "tw-station-tmrt-wuri",
            // Decision 2248: HSR Taoyuan and the Airport MRT's A18 (Map3DTaoyuanHSRStationTests).
            "tw-station-hsr-taoyuan", "tw-station-a18-taoyuan-hsr",
            // Decision 2273: high-speed Tainan and TRA's Shalun (Map3DTainanHSRStationTests).
            "tw-station-hsr-tainan", "tw-station-shalun",
            // Decision 2446: high-speed Hsinchu and TRA's Liujia (Map3DHsinchuHSRStationTests).
            "tw-station-hsr-hsinchu", "tw-station-tra-liujia",
            // Decision 2290: high-speed Miaoli (Map3DMiaoliHSRStationTests).
            "tw-station-hsr-miaoli",
            // Decision 2377: high-speed Changhua, Yunlin and Chiayi (Map3DDecision2377StationsTests).
            "tw-station-hsr-changhua", "tw-station-hsr-yunlin", "tw-station-hsr-chiayi",
            // Decision 2293: TRA Taichung's elevated station (Map3DTaichungTRAStationTests).
            "tw-station-tra-taichung",
            // Decision 2385: TRA's Taitung (Map3DDecision2385StationsTests).
            "tw-station-tra-taitung",
            // Decision 2482: TRA's Lilin and the Taichung MRT's Sihwei Elementary School and Nantun (Map3DDecision2482StationsTests).
            "tw-station-tra-lilin", "tw-station-tmrt-siwei-elementary-school", "tw-station-tmrt-nantun",
            // Decision 2498: the Taichung MRT's Jiushe, Wenxin Chongde and Jiuzhangli and TRA's Fengyuan (Map3DDecision2498StationsTests).
            "tw-station-tmrt-jiushe", "tw-station-tmrt-wenxin-chongde", "tw-station-tmrt-jiuzhangli", "tw-station-tra-fengyuan",
            // Decision 2502: the Taichung MRT's Wenhua Senior High School, Wenxin Yinghua, Shui-an Temple and Wenxin Forest Park and TRA's Wuquan (Map3DDecision2502StationsTests).
            "tw-station-tmrt-wenhua-senior-high", "tw-station-tmrt-wenxin-yinghua", "tw-station-tmrt-shuian-temple",
            "tw-station-tmrt-wenxin-forest-park", "tw-station-tra-wuquan",
            // Decision 2536: the Taichung MRT's Jiude and TRA's Toujiacuo (Map3DDecision2536LandmarksTests).
            "tw-station-tmrt-jiude", "tw-station-tra-toujiacuo",
        ])
        XCTAssertNil(Map3DKumamotoStationTower.registration.station)
        XCTAssertEqual(Map3DDuoliangStation.registration.station?.railHeight, 2.5)
        XCTAssertEqual(Map3DTakeoOnsenStation.registration.station?.railHeight, 10)
        XCTAssertEqual(Map3DKurumeStation.registration.station?.railHeight, 11.5)
        XCTAssertEqual(Map3DKokuraStation.registration.station?.railHeight, 12.3)
        XCTAssertNil(Map3DTosuStation.registration.station?.railHeight)
        XCTAssertEqual(Map3DKagoshimaChuoStation.registration.station?.railHeight, 12.0)
        XCTAssertEqual(Map3DNagasakiStation.registration.station?.railHeight, 9.5)
        XCTAssertEqual(Map3DOitaStation.registration.station?.railHeight, 9.5)
        XCTAssertEqual(Map3DSagaStation.registration.station?.railHeight, 9.5)
        XCTAssertEqual(Map3DMiyazakiStation.registration.station?.railHeight, 9.5)
        XCTAssertEqual(Map3DBeppuStation.registration.station?.railHeight, 9.5)
        XCTAssertEqual(Map3DSaseboStation.registration.station?.railHeight, 7.0)
        XCTAssertEqual(Map3DShinTosuStation.registration.station?.railHeight, 10.7)
        XCTAssertEqual(Map3DShinShimonosekiStation.registration.station?.railHeight, 10.3)
        XCTAssertEqual(Map3DMiyazakiAirportStation.registration.station?.railHeight, 7.9)
        XCTAssertEqual(Map3DHyugashiStation.registration.station?.railHeight, 7.0)
        XCTAssertEqual(Map3DHyugashiStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DShinSuizenjiStation.registration.station?.railHeight, 6.8)
        XCTAssertEqual(Map3DShinSuizenjiStation.registration.station?.suppressesPlatforms, .elevated)
        XCTAssertEqual(Map3DShinSuizenjiStation.registration.station?.maxShift, 0)
        XCTAssertEqual(Map3DLovePierStation.registration.station?.railHeight, 6.4)
        XCTAssertEqual(Map3DLovePierStation.registration.station?.suppressesPlatforms, .elevated)
        XCTAssertEqual(Map3DLovePierStation.registration.station?.maxShift, 0)
        // Its own platforms stay (decision 2442: 17 more); every other station's are cut for the game's.
        // Yilan's and Kemijärvi's have none, and are clear of the game's as they are laid (decisions 2222 and 2247).
        XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.station?.ownsPlatforms == true }.map(\.id),
                       ["jp-station-kokura", "jp-station-tosu", "jp-station-kagoshima-chuo",
                        "jp-station-nagasaki", "jp-station-oita", "jp-station-saga",
                        "jp-station-miyazaki", "jp-station-sasebo", "jp-station-osaka",
                        "jp-station-shin-osaka", "jp-station-kyoto", "jp-station-hankyu-osaka-umeda",
                        "jp-station-kansai-airport", "jp-station-nankai-namba", "jp-station-shin-imamiya",
                        "jp-station-hyugashi", "jp-station-aso", "jp-station-maibara",
                        "jp-station-tokuyama", "jp-station-nobeoka-encross", "jp-station-izumi",
                        "jp-station-izumi-grounds", "tw-station-kaohsiung-c11-love-pier", "jp-station-sendai",
                        "jp-station-sendai-grounds", "tw-station-yilan", "tw-station-hsr-tainan",
                        "tw-station-shalun", "jp-station-yufuin", "tw-station-hsr-taoyuan",
                        "tw-station-a18-taoyuan-hsr", "fi-station-kemijarvi",
                        "tw-station-hsr-hsinchu", "tw-station-tra-liujia", "tw-station-hsr-miaoli",
                        "tw-station-hsr-changhua", "tw-station-hsr-yunlin", "tw-station-hsr-chiayi",
                        "tw-station-hsr-taichung", "tw-station-hsr-taichung-grounds", "tw-station-tra-wuri",
                        "tw-station-tmrt-wuri", "tw-station-tmrt-beitun-main", "tw-station-tra-daqing",
                        "tw-station-tmrt-daqing", "tw-station-tra-songzhu", "tw-station-tmrt-songzhu",
                        "tw-station-tra-tanzi", "tw-station-tmrt-taichung-city-hall", "tw-station-tmrt-wenxin-zhongqing",
                        "tw-station-tmrt-fengle-park", "tw-station-tra-taichung", "tw-station-tra-taitung",
                        "tw-station-hsr-zuoying", "tw-station-tra-lilin", "tw-station-tmrt-siwei-elementary-school",
                        "tw-station-tmrt-nantun", "tw-station-tmrt-jiushe", "tw-station-tmrt-wenxin-chongde",
                        "tw-station-tmrt-jiuzhangli", "tw-station-tra-fengyuan",
                        "tw-station-tmrt-wenhua-senior-high", "tw-station-tmrt-wenxin-yinghua", "tw-station-tmrt-shuian-temple",
                        "tw-station-tmrt-wenxin-forest-park", "tw-station-tra-wuquan",
                        "tw-station-tmrt-jiude", "tw-station-tra-toujiacuo"])
        XCTAssertNil(Map3DAsoStation.registration.station?.railHeight)
        XCTAssertEqual(Map3DAsoStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DAsoStation.registration.station?.maxShift, 0)
        XCTAssertNil(Map3DYufuinStation.registration.station?.railHeight)
        XCTAssertEqual(Map3DYufuinStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DYufuinStation.registration.station?.maxShift, 0)
        XCTAssertEqual(Map3DZuoyingStation.registration.station?.railHeight, 4)
        XCTAssertEqual(Map3DZuoyingStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DZuoyingStation.registration.station?.maxShift, 0)
        XCTAssertEqual(Map3DTaichungHSRStation.registration.station?.railHeight, 22)
        XCTAssertEqual(Map3DTaichungHSRStation.registration.station?.keepsBelow, 10.9)
        XCTAssertEqual(Map3DTaichungHSRStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DTaichungHSRStation.registration.station?.maxShift, 0)
        XCTAssertNil(Map3DTaichungHSRStation.grounds.station?.railHeight, "Xinwuri and the MRT stay on the ground")
        XCTAssertEqual(Map3DTaichungHSRStation.grounds.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DTaichungHSRStation.grounds.station?.maxShift, 0)
        XCTAssertEqual(Map3DBeitunMainStation.registration.station?.railHeight, 2.5)
        XCTAssertEqual(Map3DBeitunMainStation.registration.station?.keepsBelow, 1.25)
        XCTAssertEqual(Map3DBeitunMainStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DBeitunMainStation.registration.station?.maxShift, 0)
        for (landmark, rails, shift) in [(Map3DDaqingTRAStation.registration, 10.75, 4.5),
                                         (Map3DDaqingMRTStation.registration, 16.35, 0),
                                         (Map3DSongzhuTRAStation.registration, 10.51, 4.5),
                                         (Map3DSongzhuMRTStation.registration, 16.77, 0),
                                         (Map3DTaichungCityHallMRTStation.registration, 11.8, 0)] as [(Map3DLandmarkRegistration, Float, Float)] {
            XCTAssertEqual(landmark.station?.railHeight, rails)
            XCTAssertEqual(landmark.station?.keepsBelow, 1.6)
            XCTAssertEqual(landmark.station?.suppressesPlatforms, .all)
            XCTAssertEqual(landmark.station?.maxShift, shift)
        }
        XCTAssertEqual(Map3DTanziTRAStation.registration.station?.railHeight, 16.6)
        XCTAssertEqual(Map3DTanziTRAStation.registration.station?.keepsBelow, 3)
        XCTAssertEqual(Map3DTanziTRAStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DTanziTRAStation.registration.station?.maxShift, 0)
        XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.station?.connection != nil }.map(\.id),
                       ["tw-station-hsr-hsinchu", "tw-station-tmrt-daqing", "tw-station-tmrt-songzhu"])
        for (landmark, rails, lowest) in [(Map3DHsinchuHSRStation.registration, 13.6, 11.2),
                                          (Map3DLiujiaTRAStation.registration, 10, 7.2)] as [(Map3DLandmarkRegistration, Float, Float)] {
            XCTAssertEqual(landmark.station?.railHeight, rails)
            XCTAssertEqual(landmark.station?.minRailHeight, lowest)
            XCTAssertEqual(landmark.station?.keepsBelow, 2.5)
            XCTAssertEqual(landmark.station?.suppressesPlatforms, .all)
            XCTAssertNil(landmark.station?.maxShift, "as far as its tracks ask, up to 6 m")
        }
        XCTAssertEqual(Map3DWuriTRAStation.registration.station?.railHeight, 2.36)
        XCTAssertEqual(Map3DWuriTRAStation.registration.station?.maxRailAboveGround, 4, "not the MRT's viaduct")
        XCTAssertEqual(Map3DWuriTRAStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DWuriTRAStation.registration.station?.maxShift, 1.5)
        XCTAssertEqual(Map3DWuriMRTStation.registration.station?.railHeight, 12.74)
        XCTAssertEqual(Map3DWuriMRTStation.registration.station?.keepsBelow, 2)
        XCTAssertEqual(Map3DWuriMRTStation.registration.station?.suppressesPlatforms, .elevated)
        XCTAssertEqual(Map3DWuriMRTStation.registration.station?.maxShift, 0)
        XCTAssertNil(Map3DTaoyuanHSRStation.registration.station?.railHeight, "its platforms are under the ground")
        XCTAssertEqual(Map3DTaoyuanHSRStation.registration.station?.suppressesPlatforms, Map3DStationLandmark.PlatformSuppression.none)
        XCTAssertEqual(Map3DTaoyuanHSRStation.registration.station?.maxShift, 0)
        XCTAssertEqual(Map3DTaoyuanHSRStation.airportMRT.station?.railHeight, 16.38)
        XCTAssertEqual(Map3DTaoyuanHSRStation.airportMRT.station?.keepsBelow, 5)
        XCTAssertEqual(Map3DTaoyuanHSRStation.airportMRT.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DTaoyuanHSRStation.airportMRT.station?.maxShift, 0)
        XCTAssertEqual(Map3DTaoyuanHSRStation.airportMRT.station?.clearsBetweenTracks, true)
        XCTAssertEqual(Map3DTainanHSRStation.registration.station?.railHeight, 13.7)
        XCTAssertEqual(Map3DTainanHSRStation.registration.station?.keepsBelow, 2.5)
        XCTAssertNil(Map3DTainanHSRStation.registration.station?.maxRailAboveGround)
        XCTAssertEqual(Map3DTainanHSRStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DTainanHSRStation.registration.station?.maxShift, 0)
        XCTAssertEqual(Map3DTainanHSRStation.shalun.station?.railHeight, 9.2)
        XCTAssertEqual(Map3DTainanHSRStation.shalun.station?.keepsBelow, 1.2)
        XCTAssertEqual(Map3DTainanHSRStation.shalun.station?.maxRailAboveGround, 12.5, "not the high-speed line's")
        XCTAssertEqual(Map3DTainanHSRStation.shalun.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DTainanHSRStation.shalun.station?.maxShift, 0)
        XCTAssertEqual(Map3DMiaoliHSRStation.registration.station?.railHeight, 16.5)
        XCTAssertEqual(Map3DMiaoliHSRStation.registration.station?.keepsBelow, 4.5)
        XCTAssertEqual(Map3DMiaoliHSRStation.registration.station?.minRailHeight, 9.9)
        XCTAssertEqual(Map3DMiaoliHSRStation.registration.station?.suppressesPlatforms, .elevated)
        XCTAssertEqual(Map3DMiaoliHSRStation.registration.station?.maxShift, 0.5)
        XCTAssertEqual(Map3DTaichungTRAStation.registration.station?.railHeight, 15.9)
        XCTAssertEqual(Map3DTaichungTRAStation.registration.station?.keepsBelow, 3.2)
        XCTAssertEqual(Map3DTaichungTRAStation.registration.station?.minRailHeight, 10.2)
        XCTAssertEqual(Map3DTaichungTRAStation.registration.station?.suppressesPlatforms, .elevated)
        XCTAssertEqual(Map3DTaichungTRAStation.registration.station?.maxShift, 3)
        XCTAssertNil(Map3DWakayamashiStation.registration.station?.railHeight)
        XCTAssertEqual(Map3DWakayamashiStation.registration.station?.suppressesPlatforms, Map3DStationLandmark.PlatformSuppression.none)
        XCTAssertEqual(Map3DWakayamashiStation.registration.station?.maxShift, 0)
        XCTAssertNil(Map3DYilanStation.registration.station?.railHeight)
        XCTAssertEqual(Map3DYilanStation.registration.station?.suppressesPlatforms, Map3DStationLandmark.PlatformSuppression.none)
        XCTAssertEqual(Map3DYilanStation.registration.station?.maxShift, 0)
        // Decisions 2222 and 2247: the two that stand for platforms beside them.
        XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.station.map { $0.platformReach > 0 } ?? false }.map(\.id),
                       ["tw-station-yilan", "fi-station-kemijarvi"])
        XCTAssertEqual(Map3DMaibaraStation.registration.station?.railHeight, 5.75)
        XCTAssertEqual(Map3DMaibaraStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DMaibaraStation.registration.station?.maxShift, 0)
        XCTAssertEqual(Map3DTokuyamaStation.registration.station?.railHeight, 18.5)
        XCTAssertEqual(Map3DTokuyamaStation.registration.station?.keepsBelow, 6)
        XCTAssertEqual(Map3DTokuyamaStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DTokuyamaStation.registration.station?.maxShift, 0)
        XCTAssertEqual(Map3DNobeokaStation.registration.station?.railHeight, 1.9)
        XCTAssertEqual(Map3DNobeokaStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DNobeokaStation.registration.station?.maxShift, 0)
        XCTAssertEqual(Map3DIzumiStation.registration.station?.railHeight, 13.8)
        XCTAssertEqual(Map3DIzumiStation.registration.station?.keepsBelow, 6.9)
        XCTAssertEqual(Map3DIzumiStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DIzumiStation.registration.station?.maxShift, 0)
        XCTAssertEqual(Map3DLandmarkRegistry.landmarks.filter { $0.station?.clearsBetweenTracks == true }.map(\.id), ["jp-station-izumi", "tw-station-a18-taoyuan-hsr"])
        XCTAssertNil(Map3DIzumiStation.grounds.station?.railHeight, "what stands on the ground stays there")
        XCTAssertEqual(Map3DIzumiStation.grounds.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DIzumiStation.grounds.station?.maxShift, 0)
        XCTAssertEqual(Map3DSendaiKyushuStation.registration.station?.railHeight, 5.3)
        XCTAssertEqual(Map3DSendaiKyushuStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DSendaiKyushuStation.registration.station?.maxShift, 0)
        XCTAssertNil(Map3DSendaiKyushuStation.grounds.station?.railHeight, "its forecourts stay on the ground")
        XCTAssertEqual(Map3DSendaiKyushuStation.grounds.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DSendaiKyushuStation.grounds.station?.maxShift, 0)
        XCTAssertEqual(Map3DKokuraStation.registration.station?.suppressesPlatforms, .elevated)
        XCTAssertEqual(Map3DTosuStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DKagoshimaChuoStation.registration.station?.suppressesPlatforms, .elevated)
        XCTAssertEqual(Map3DNagasakiStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DOitaStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DSagaStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DMiyazakiStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DBeppuStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DSaseboStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DOsakaStation.registration.station?.railHeight, 7.0)
        XCTAssertEqual(Map3DShinOsakaStation.registration.station?.railHeight, 5.9)
        XCTAssertEqual(Map3DShinOsakaStation.registration.station?.keepsBelow, 1.2)
        XCTAssertEqual(Map3DKyotoStation.registration.station?.railHeight, 11.5)
        XCTAssertEqual(Map3DHankyuOsakaUmedaStation.registration.station?.railHeight, 9.0)
        XCTAssertEqual(Map3DOsakaStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DShinOsakaStation.registration.station?.suppressesPlatforms, .elevated)
        XCTAssertEqual(Map3DKyotoStation.registration.station?.suppressesPlatforms, .elevated)
        XCTAssertEqual(Map3DHankyuOsakaUmedaStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertNil(Map3DKansaiAirportStation.registration.station?.railHeight)
        XCTAssertEqual(Map3DNankaiNambaStation.registration.station?.railHeight, 10.0)
        XCTAssertEqual(Map3DShinImamiyaStation.registration.station?.railHeight, 6.0)
        XCTAssertEqual(Map3DTennojiStation.registration.station?.railHeight, 5.0)
        XCTAssertEqual(Map3DTennojiStation.registration.station?.keepsBelow, 1.2)
        XCTAssertEqual(Map3DKansaiAirportStation.registration.station?.suppressesPlatforms, .all)
        XCTAssertEqual(Map3DNankaiNambaStation.registration.station?.suppressesPlatforms, .elevated)
        XCTAssertEqual(Map3DShinImamiyaStation.registration.station?.suppressesPlatforms, .elevated)
        XCTAssertEqual(Map3DTennojiStation.registration.station?.suppressesPlatforms, .elevated)
        let suppressing: Set<String> = [
            "jp-station-izumi", "jp-station-izumi-grounds",
            "jp-station-kokura", "jp-station-tosu", "jp-station-kagoshima-chuo",
            "jp-station-nagasaki", "jp-station-oita",
            "jp-station-saga", "jp-station-miyazaki", "jp-station-beppu", "jp-station-sasebo",
            "jp-station-osaka", "jp-station-shin-osaka", "jp-station-kyoto", "jp-station-hankyu-osaka-umeda",
            "jp-station-kansai-airport", "jp-station-nankai-namba", "jp-station-shin-imamiya", "jp-station-tennoji",
            "jp-station-hyugashi", "jp-station-shin-suizenji", "jp-station-aso", "jp-station-maibara",
            "jp-station-nobeoka-encross",
            "jp-station-tokuyama", "jp-station-yufuin", "jp-station-sendai", "jp-station-sendai-grounds",
            "tw-station-kaohsiung-c11-love-pier",
            "tw-station-hsr-zuoying",
            "tw-station-hsr-taichung", "tw-station-hsr-taichung-grounds",
            "tw-station-tmrt-beitun-main",
            "tw-station-tra-daqing", "tw-station-tmrt-daqing",
            "tw-station-tra-songzhu", "tw-station-tmrt-songzhu",
            "tw-station-tra-tanzi",
            "tw-station-tmrt-taichung-city-hall",
            "tw-station-tmrt-wenxin-zhongqing",
            "tw-station-tmrt-fengle-park",
            "tw-station-tra-wuri", "tw-station-tmrt-wuri",
            "tw-station-a18-taoyuan-hsr",
            "tw-station-hsr-tainan", "tw-station-shalun",
            "tw-station-hsr-hsinchu", "tw-station-tra-liujia",
            "tw-station-hsr-miaoli",
            "tw-station-hsr-changhua", "tw-station-hsr-yunlin", "tw-station-hsr-chiayi",
            "tw-station-tra-taichung",
            "tw-station-tra-taitung",
            "tw-station-tra-lilin", "tw-station-tmrt-siwei-elementary-school", "tw-station-tmrt-nantun",
            "tw-station-tmrt-jiushe", "tw-station-tmrt-wenxin-chongde", "tw-station-tmrt-jiuzhangli", "tw-station-tra-fengyuan",
            "tw-station-tmrt-wenhua-senior-high", "tw-station-tmrt-wenxin-yinghua", "tw-station-tmrt-shuian-temple",
            "tw-station-tmrt-wenxin-forest-park", "tw-station-tra-wuquan",
            "tw-station-tmrt-jiude", "tw-station-tra-toujiacuo",
        ]
        for landmark in Map3DLandmarkRegistry.landmarks where landmark.station != nil && !suppressing.contains(landmark.id) {
            XCTAssertEqual(landmark.station?.suppressesPlatforms, Map3DStationLandmark.PlatformSuppression.none, landmark.id)
        }
    }

    /// The builder round `landmark` on `world`, its track, real lines,
    /// platforms, viaducts, landmarks and stations laid as the scene lays them.
    static func built(round landmark: Map3DLandmarkRegistration, world: GameWorld, heights: HeightGrid?, railways: RealRailways? = nil,
                      reach: Double = 500) throws -> (builder: Map3DScene.Builder, built: Set<String>) {
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let reach = reach * metre
        let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)
        var builder = Map3DScene.Builder(originX: place.x.rounded(), originY: place.y.rounded(), region: region, world: world, heights: heights)
        let snapshot = world.railwaySnapshot()
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround(water: true)
        _ = builder.addTrack(snapshot)
        let realTrains = Map3DScene.realTrains(world: world, railways: railways, snapshot: snapshot, builder: &builder)
        builder.state.realTrains.realTrackLines = realTrains?.shownLanes ?? []
        builder.addPlatforms(snapshot, frame: frame)
        builder.addViaducts()
        let built = builder.addHongKongLandmarks(frame: frame, snapshot: snapshot)
        _ = builder.addStations(snapshot, frame: frame, shops: false)
        return (builder, built)
    }

    /// Hakata's and Kumamoto's stand with the Kyushu Shinkansen bought,
    /// its viaduct and platforms in the room their models leave (nothing
    /// of either in the trains' room), and stand for the line's Hakata
    /// and Kumamoto: neither draws a building, entrances or canopies of
    /// its own, and no footprint of the game's own building is under
    /// either. Before the line is bought both stand as scenery.
    func testTheyStandOverTheBoughtShinkansen() throws {
        let opened = try Self.session(Self.shinkansen.after(0))
        for landmark in [Map3DHakataStation.registration, Map3DKumamotoStation.registration, Map3DKumamotoStationTower.registration] {
            let (_, built) = try Self.built(round: landmark, world: opened.world, heights: opened.heights)
            XCTAssertTrue(built.contains(landmark.id), "\(landmark.id) before the line is bought")
        }
        let session = try Self.session(Self.shinkansen)
        let world = session.world
        let line = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: KyushuShinkansenTests.id)?.line)))
        for (landmark, name) in [(Map3DHakataStation.registration, "博多"), (Map3DKumamotoStation.registration, "熊本")] {
            let stop = try XCTUnwrap(line.stops.first { world.station(id: $0)?.name == name })
            let (builder, built) = try Self.built(round: landmark, world: world, heights: session.heights)
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            var probe = builder
            let place = probe.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame)
            XCTAssertLessThanOrEqual(place.share, Map3DScene.Builder.stationCutShare, "\(landmark.id): \(place.intrusion) m² in the trains' room")
            XCTAssertTrue(built.contains(landmark.id), "\(landmark.id) with the Shinkansen bought")
            // Its rails on the viaduct's, and nothing of it left in the
            // trains' room once cut.
            // Decision 1023: stretched up to them where they are higher
            // (Kumamoto's), stood down onto them where they are lower
            // (Hakata's 12.3 m over the viaduct's 10 m).
            let model = try XCTUnwrap(landmark.station?.railHeight)
            let half = Map3DHongKongLandmark.body(of: landmark.model(full: true))
            let drawn = try XCTUnwrap(place.room.railHeight(near: place.centre, within: max(half.x, half.y)), "\(landmark.id): the viaduct's rails under it")
            XCTAssertEqual(place.ground + (place.rails?.drawn ?? model), drawn, accuracy: 0.01,
                           "\(landmark.id): its rails on the viaduct's")
            XCTAssertLessThan(place.room.intrusion(of: place.mesh(landmark.model(full: true))), 0.01, "\(landmark.id) cut clear")
            XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(stop), "\(name) stands under \(landmark.id)")
            XCTAssertTrue(builder.state.stations.shellRoofed.contains(stop), "\(name): no kit canopy")
            XCTAssertFalse(builder.state.platforms.laidPlatforms.filter { $0.station == stop }.isEmpty, "\(name)'s platforms stay")
            for footprint in builder.state.stations.houseFootprints {
                let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(footprint.count))
                XCTAssertFalse(place.plan.covers(middle), "\(name): a building of the game's own under \(landmark.id)")
            }
            // Its rails as high in the model's room as the game lays them:
            // the viaduct's rails over the model's foot.
            let rails = world.network.platforms(of: stop).compactMap { platform -> Double? in
                guard let geometry = world.trackGeometry(of: platform.edge) else { return nil }
                return Double(geometry.location(at: (platform.start + platform.end) / 2).position.z) / Self.metre
            }
            print("STATION-LANDMARK \(landmark.id): ground \(place.ground) m, rails \(rails) m, model's \(String(describing: place.rails)), moved \(place.centre), \(place.intrusion) m² (\(place.share * 100) %) cut")
        }
    }

    /// Duoliang's stands on the South Link Line's drawn track (the real
    /// line's, not the player's), its rails (2.5 m over its foot) on the
    /// drawn rails' height, the line running between its two platforms
    /// with nothing of the model in a car's room; and the line there is
    /// as many tracks as the gap between the platforms takes.
    func testDuoliangStandsOnTheSouthLinkLine() throws {
        let (session, _) = try DemoRealLinesTrackReportTests.game(at: "金崙", in: "tra_sched", half: 4_000)
        let landmark = Map3DDuoliangStation.registration
        let (builder, built) = try Self.built(round: landmark, world: session.world, heights: session.heights, railways: session.railways)
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: session.world.railwaySnapshot(), frame: frame)
        XCTAssertTrue(built.contains(landmark.id), "Duoliang over the South Link Line")
        XCTAssertLessThanOrEqual(place.share, Map3DScene.Builder.stationCutShare, "\(place.intrusion) m² of the model in a car's room")
        // The drawn lanes through the model's middle: their rails at the
        // model's (its foot 2.5 m under them).
        let centre = place.centre
        let lanes = builder.state.realTrains.realTrackLines.compactMap { lane -> (distance: Float, rails: Float)? in
            var best: (distance: Float, rails: Float)?
            for (a, b) in zip(lane, lane.dropFirst()) {
                let ab = Map3DPoint(b.x - a.x, 0, b.z - a.z), ap = Map3DPoint(centre.x - a.x, 0, centre.z - a.z)
                let share = min(max(ab.dot(ap) / max(ab.dot(ab), 1e-6), 0), 1)
                let distance = (ap - ab * share).length
                if distance < best?.distance ?? .greatestFiniteMagnitude { best = (distance, a.y + (b.y - a.y) * share) }
            }
            return best.flatMap { $0.distance < 12 ? $0 : nil }
        }
        print("STATION-LANDMARK duoliang-station: ground \(place.ground) m, lanes \(lanes), model's \(String(describing: place.rails)), moved \(place.centre), \(place.intrusion) m² (\(place.share * 100) %) cut")
        XCTAssertFalse(lanes.isEmpty, "the line runs through it")
        let nearest = try XCTUnwrap(lanes.min { $0.distance < $1.distance })
        XCTAssertEqual(place.ground + (place.rails?.drawn ?? 2.5), nearest.rails, accuracy: 0.05, "its rails on the drawn rails")
        let cut = place.room.intrusion(of: place.mesh(landmark.model(full: true)))
        XCTAssertLessThan(cut, 0.01, "nothing of it left in the room once cut")
    }

    /// Regression: Hakata Station must stay standing when acquiring single
    /// lines (conventional or Shinkansen), Shinkansen + conventional lines
    /// together, or all Fukuoka lines passing through Hakata, without sinking
    /// to lower conventional track or disappearing over `stationCutShare`.
    func testHakataStandsAcrossMultipleAcquiredLines() throws {
        let landmark = Map3DHakataStation.registration
        // After the Relay Kamome, both Shinkansen and both subway lines.
        for milestone in [1, 3, 5] {
            let game = Self.hakata.after(milestone), acquired = game.bought.flatMap { $0 }
            let session = try Self.session(game)
            let (builder, built) = try Self.built(round: landmark, world: session.world, heights: session.heights, railways: session.railways)
            let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
            var probe = builder
            let place = probe.stationLandmarkPlace(landmark, snapshot: session.world.railwaySnapshot(), frame: frame)
            print("STATION-LANDMARK hakata-station after \(acquired): ground \(place.ground) m, rails \(String(describing: place.rails)), \(place.intrusion) m² (\(place.share * 100) %) cut, stands=\(place.stands)")
            XCTAssertTrue(place.stands, "hakata-station must stand after acquiring \(acquired) (share=\(place.share))")
            XCTAssertTrue(built.contains(landmark.id), "hakata-station must be built after acquiring \(acquired)")
            XCTAssertLessThan(place.room.intrusion(of: place.mesh(landmark.model(full: true))), 0.01, "hakata-station cut clear after \(acquired)")
        }
    }

    /// Decision 1187: Penny's Bay resort line terminus (`hk-resort-station`)
    /// stands on Hong Kong's map both before and after acquiring `hkmtr:DRL`,
    /// its open north track corridor clearing the branch line's tracks and
    /// platform, replacing the game's generic station house and kit canopy
    /// while keeping the laid platform, and staying above Hong Kong's
    /// `drawnGround` without sinking half a metre under terrain.
    func testHKResortStationStandsOverTheBranchLine() throws {
        let landmark = Map3DHKResortStation.registration
        let session = try HongKongMapTests.hongKong()
        let (_, before) = try Self.built(round: landmark, world: session.world, heights: session.heights, railways: session.railways)
        XCTAssertTrue(before.contains(landmark.id), "hk-resort-station before hkmtr:DRL is bought")

        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == "hkmtr:DRL" }, "hkmtr:DRL buyable")
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: real)), session.message?.text ?? "")
        let world = session.world
        let line = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: "hkmtr:DRL")?.line)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let anchorWorld = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let stop = try XCTUnwrap(line.stops.min { a, b in
            let pa = world.station(id: a)?.location ?? PlanPoint(x: 0, y: 0)
            let pb = world.station(id: b)?.location ?? PlanPoint(x: 0, y: 0)
            return hypot(Double(pa.x) - anchorWorld.x, Double(pa.y) - anchorWorld.y)
                < hypot(Double(pb.x) - anchorWorld.x, Double(pb.y) - anchorWorld.y)
        })

        let (builder, built) = try Self.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame)
        let model = landmark.model(full: true)
        let foot = try XCTUnwrap(model.footOutline())
        let groundSamples = LandmarkMesh.plinthSamples(foot.ring, step: 1).map { p in
            probe.drawnGround(x: place.centre.x + p.x, z: place.centre.z - p.y)
        }
        let groundMin = try XCTUnwrap(groundSamples.min()), groundMax = try XCTUnwrap(groundSamples.max())
        let sunk = groundMax - (place.ground + foot.z)
        let stopPlatforms = world.railwaySnapshot().platforms.filter { $0.platform.station == stop }
        let platformAnchors = stopPlatforms.compactMap { Map3DStreetLife.Path($0.points.map { probe.point($0) }) }
            .map { $0.at($0.length / 2).point }
        print("STATION-LANDMARK hk-resort-station: ground \(place.ground) m, drawnGround [\(groundMin), \(groundMax)] m (sunk \(sunk) m), centre \(place.centre), intrusion \(place.intrusion) m² (\(place.share * 100) %) cut, stands=\(place.stands), platformAnchors=\(platformAnchors), under=\(builder.state.stations.underStationLandmarks.contains(stop)), roofed=\(builder.state.stations.shellRoofed.contains(stop))")

        XCTAssertTrue(place.stands, "hk-resort-station must stand after hkmtr:DRL is bought (share=\(place.share))")
        XCTAssertTrue(built.contains(landmark.id), "hk-resort-station built after hkmtr:DRL is bought")
        XCTAssertLessThanOrEqual(place.share, Map3DScene.Builder.stationCutShare)
        XCTAssertLessThan(place.room.intrusion(of: place.mesh(model)), 0.01, "hk-resort-station cut clear")
        XCTAssertLessThan(sunk, Map3DLandmarkGroundTests.sunk, "hk-resort-station floor must not sink 0.5 m under drawnGround")
        XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(stop), "terminus stands under hk-resort-station")
        XCTAssertTrue(builder.state.stations.shellRoofed.contains(stop), "no generic kit canopy under hk-resort-station")
        XCTAssertFalse(builder.state.platforms.laidPlatforms.filter { $0.station == stop }.isEmpty, "laid platform stays")
        for footprint in builder.state.stations.houseFootprints {
            let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(footprint.count))
            XCTAssertFalse(place.plan.covers(middle), "no generic station house under hk-resort-station")
        }
    }

    /// Decision 1192: Takeo-Onsen Station (`jp-station-takeo-onsen`) stands on
    /// Kyushu's (`fukuoka`) map both before and after acquiring the Relay
    /// Kamome (`jrkyushu:RK`) and Nishi-Kyushu Shinkansen
    /// (`kyushushinkansen:NK`), its 10 m elevated rail deck aligned to the
    /// drawn viaduct rails, replacing the game's generic station house and kit
    /// canopy while keeping the across-the-platform transfer platforms, and
    /// crediting Project PLATEAU Takeo City (2022) (PDL 1.0) in Data Sources.
    func testTakeoOnsenStandsOverTheShinkansenAndRelayKamome() throws {
        let landmark = Map3DTakeoOnsenStation.registration
        let opened = try Self.session(Self.takeoOnsen.after(0))
        let (_, before) = try Self.built(round: landmark, world: opened.world, heights: opened.heights, railways: opened.railways)
        XCTAssertTrue(before.contains(landmark.id), "jp-station-takeo-onsen before RK/NK are bought")

        let session = try Self.session(Self.takeoOnsen)
        let world = session.world
        let stop = try XCTUnwrap(world.stations.first { $0.name == "武雄溫泉" }?.id, "武雄溫泉 station")

        let (builder, built) = try Self.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame)
        let model = try XCTUnwrap(landmark.station?.railHeight)
        let half = Map3DHongKongLandmark.body(of: landmark.model(full: true))
        let drawn = try XCTUnwrap(place.room.railHeight(near: place.centre, within: max(half.x, half.y)),
                                  "jp-station-takeo-onsen: the viaduct's rails under it")
        print("STATION-LANDMARK jp-station-takeo-onsen: ground \(place.ground) m, rails \(String(describing: place.rails)), drawn \(drawn) m, centre \(place.centre), intrusion \(place.intrusion) m² (\(place.share * 100) %) cut, stands=\(place.stands)")

        XCTAssertTrue(place.stands, "jp-station-takeo-onsen must stand after RK/NK are bought (share=\(place.share))")
        XCTAssertTrue(built.contains(landmark.id), "jp-station-takeo-onsen built after RK/NK are bought")
        XCTAssertLessThanOrEqual(place.share, Map3DScene.Builder.stationCutShare)
        XCTAssertEqual(place.ground + (place.rails?.drawn ?? model), drawn, accuracy: 0.01, "jp-station-takeo-onsen: its rails on the viaduct's")
        XCTAssertLessThan(place.room.intrusion(of: place.mesh(landmark.model(full: true))), 0.01, "jp-station-takeo-onsen cut clear")
        XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(stop), "武雄溫泉 stands under jp-station-takeo-onsen")
        XCTAssertTrue(builder.state.stations.shellRoofed.contains(stop), "no generic kit canopy under jp-station-takeo-onsen")
        XCTAssertFalse(builder.state.platforms.laidPlatforms.filter { $0.station == stop }.isEmpty, "laid platforms stay")
        for footprint in builder.state.stations.houseFootprints {
            let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(footprint.count))
            XCTAssertFalse(place.plan.covers(middle), "no generic station house under jp-station-takeo-onsen")
        }

        for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
            let buildings = try XCTUnwrap(DataSourceCredits.sections(in: language).flatMap(\.credits).first { $0.id == "fukuokaBuildings" })
            XCTAssertTrue(buildings.notice.contains("plateau-41206-takeo-shi-2022"), "\(language): PLATEAU Takeo 2022 credit")
            XCTAssertTrue(buildings.links.contains { $0.url == "https://www.geospatial.jp/ckan/dataset/plateau-41206-takeo-shi-2022" })
            XCTAssertTrue(buildings.links.contains { $0.url == "https://www.mlit.go.jp/plateau/site-policy/" })
        }
    }

    /// Decision 1197: Kurume Station (`jp-station-kurume`) stands on Kyushu's
    /// (`fukuoka`) map both before and after acquiring the Kyushu Shinkansen
    /// (`kyushushinkansen:KS`), its 11.5 m elevated rail deck aligned to the
    /// drawn viaduct rails, replacing the game's generic station house and kit
    /// canopy while keeping the side platforms, and crediting Project PLATEAU
    /// Kurume City (2020) (PDL 1.0) in Data Sources.
    func testKurumeStandsOverTheKyushuShinkansen() throws {
        let landmark = Map3DKurumeStation.registration
        let opened = try Self.session(Self.kurume.after(0))
        let (_, before) = try Self.built(round: landmark, world: opened.world, heights: opened.heights, railways: opened.railways)
        XCTAssertTrue(before.contains(landmark.id), "jp-station-kurume before KS is bought")

        let session = try Self.session(Self.kurume)
        let world = session.world
        let stop = try XCTUnwrap(world.stations.first { $0.name == "久留米" }?.id, "久留米 station")

        let (builder, built) = try Self.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame)
        let model = try XCTUnwrap(landmark.station?.railHeight)
        let half = Map3DHongKongLandmark.body(of: landmark.model(full: true))
        let drawn = try XCTUnwrap(place.room.railHeight(near: place.centre, within: max(half.x, half.y)),
                                  "jp-station-kurume: the viaduct's rails under it")
        print("STATION-LANDMARK jp-station-kurume: ground \(place.ground) m, rails \(String(describing: place.rails)), drawn \(drawn) m, centre \(place.centre), intrusion \(place.intrusion) m² (\(place.share * 100) %) cut, stands=\(place.stands)")

        XCTAssertTrue(place.stands, "jp-station-kurume must stand after KS is bought (share=\(place.share))")
        XCTAssertTrue(built.contains(landmark.id), "jp-station-kurume built after KS is bought")
        XCTAssertLessThanOrEqual(place.share, Map3DScene.Builder.stationCutShare)
        XCTAssertEqual(place.ground + (place.rails?.drawn ?? model), drawn, accuracy: 0.01, "jp-station-kurume: its rails on the viaduct's")
        XCTAssertLessThan(place.room.intrusion(of: place.mesh(landmark.model(full: true))), 0.01, "jp-station-kurume cut clear")
        XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(stop), "久留米 stands under jp-station-kurume")
        XCTAssertTrue(builder.state.stations.shellRoofed.contains(stop), "no generic kit canopy under jp-station-kurume")
        XCTAssertFalse(builder.state.platforms.laidPlatforms.filter { $0.station == stop }.isEmpty, "laid platforms stay")
        for footprint in builder.state.stations.houseFootprints {
            let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(footprint.count))
            XCTAssertFalse(place.plan.covers(middle), "no generic station house under jp-station-kurume")
        }

        for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
            let buildings = try XCTUnwrap(DataSourceCredits.sections(in: language).flatMap(\.credits).first { $0.id == "fukuokaBuildings" })
            XCTAssertTrue(buildings.notice.contains("plateau-40203-kurume-shi-2020"), "\(language): PLATEAU Kurume 2020 credit")
            XCTAssertTrue(buildings.links.contains { $0.url == "https://www.geospatial.jp/ckan/dataset/plateau-40203-kurume-shi-2020" })
            XCTAssertTrue(buildings.links.contains { $0.url == "https://www.mlit.go.jp/plateau/site-policy/" })
        }
    }

    static func fukuokaSessionBuyingKokuraLines() throws -> GameSession {
        try fukuokaSessionBuying(round: Map3DKokuraStation.registration, coverTiles: true, bundles: kokura.bought)
    }

    /// Decision 1200: Kokura Station (`jp-station-kokura`) stands on
    /// Kyushu's (`fukuoka`) map both before and after acquiring JR
    /// Kyushu's Nippo Line (`jrkyushu:NP` + `jrkyushu:NS`, bought first on
    /// Kokura's tile so its tracks stay on the ground) and the Sanyo
    /// Shinkansen (`sanyoshinkansen:SY`, with `kyushushinkansen:KS`), its
    /// 12.3 m elevated Shinkansen rail deck aligned to the drawn viaduct
    /// rails, suppressing generic elevated Shinkansen platform slabs and
    /// props (`suppressesPlatforms: .elevated`) while preserving
    /// ground-level conventional (`jrkyushu:NP`) platforms, `platformLines`
    /// street exclusion, and `stationRoom` clearance cutting, and crediting
    /// Project PLATEAU Kitakyushu City (2020) (PDL 1.0) in Data Sources.
    func testKokuraStandsOverTheShinkansenAndNippoLine() throws {
        let landmark = Map3DKokuraStation.registration
        let initial = try Self.session(Game())
        let (_, before) = try Self.built(round: landmark, world: initial.world, heights: initial.heights, railways: initial.railways)
        XCTAssertTrue(before.contains(landmark.id), "jp-station-kokura before SY/NP are bought")

        let session = try Self.session(Self.kokura)
        let world = session.world
        let stop = try XCTUnwrap(world.stations.first { $0.name == "小倉" }?.id, "小倉 station")
        let snapshot = world.railwaySnapshot()

        let (builder, built) = try Self.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let model = try XCTUnwrap(landmark.station?.railHeight)
        let half = Map3DHongKongLandmark.body(of: landmark.model(full: true))
        let drawn = try XCTUnwrap(place.room.railHeight(near: place.centre, within: max(half.x, half.y)),
                                  "jp-station-kokura: the viaduct's rails under it")
        let nearCut = place.room.intrusion(of: place.mesh(landmark.model(full: true)))
        let farCut = place.room.intrusion(of: place.mesh(landmark.model(full: false)))
        print("STATION-LANDMARK jp-station-kokura: ground \(place.ground) m, rails \(String(describing: place.rails)), drawn \(drawn) m, centre \(place.centre), intrusion \(place.intrusion) m² (\(place.share * 100) %) cut, nearCut \(nearCut) m², farCut \(farCut) m², stands=\(place.stands)")

        XCTAssertTrue(place.stands, "jp-station-kokura must stand after SY+NP are bought (share=\(place.share))")
        XCTAssertTrue(built.contains(landmark.id), "jp-station-kokura built after SY+NP are bought")
        XCTAssertLessThanOrEqual(place.share, Map3DScene.Builder.stationCutShare)
        XCTAssertEqual(place.ground + (place.rails?.drawn ?? model), drawn, accuracy: 0.01, "jp-station-kokura: its rails on the viaduct's")
        XCTAssertLessThan(nearCut, 0.01, "jp-station-kokura near cut clear")
        XCTAssertLessThan(farCut, 0.01, "jp-station-kokura far cut clear")
        XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(stop), "小倉 stands under jp-station-kokura")
        XCTAssertTrue(builder.state.stations.shellRoofed.contains(stop), "no generic kit canopy under jp-station-kokura")

        // Elevated generic platform slabs are suppressed; surface NP platforms remain laid.
        let laidAtStop = builder.state.platforms.laidPlatforms.filter { $0.station == stop }
        let snapStructures = snapshot.platforms.filter { $0.platform.station == stop }.map(\.structure)
        print("STATION-LANDMARK jp-station-kokura platforms: snapshot=\(snapStructures), laid=\(laidAtStop.map(\.structure))")
        XCTAssertFalse(laidAtStop.isEmpty, "surface conventional platforms stay at 小倉 (snapshot=\(snapStructures))")
        XCTAssertTrue(laidAtStop.allSatisfy { $0.structure == .surface }, "no elevated/bridge generic platform laid at 小倉: \(laidAtStop.map(\.structure))")
        XCTAssertFalse(snapshot.platforms.filter { $0.platform.station == stop && ($0.structure == .elevated || $0.structure == .bridge) }.isEmpty,
                       "snapshot actually has elevated SY platforms at 小倉")

        // `platformLines` keeps every non-tunnel platform (including suppressed elevated ones) for street exclusion.
        let nonTunnelAtStop = snapshot.platforms.filter { $0.platform.station == stop && $0.structure != .tunnel }
        XCTAssertGreaterThanOrEqual(builder.state.platforms.platformLines.count, nonTunnelAtStop.count)
        let elevatedPoints = Set(nonTunnelAtStop.filter { $0.structure == .elevated || $0.structure == .bridge }.compactMap { p in
            p.points.first.map { builder.point($0) + Map3DScene.Builder.lifted }
        })
        for point in elevatedPoints {
            XCTAssertTrue(builder.state.platforms.platformLines.contains(where: { $0.first == point }),
                          "suppressed elevated platform retains its line in platformLines")
        }

        // No generic station house under Kokura Station.
        for footprint in builder.state.stations.houseFootprints {
            let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(footprint.count))
            XCTAssertFalse(place.plan.covers(middle), "no generic station house under jp-station-kokura")
        }

        for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
            let buildings = try XCTUnwrap(DataSourceCredits.sections(in: language).flatMap(\.credits).first { $0.id == "fukuokaBuildings" })
            XCTAssertTrue(buildings.notice.contains("plateau-40100-kitakyushu-shi-2020"), "\(language): PLATEAU Kitakyushu 2020 credit")
            XCTAssertTrue(buildings.links.contains { $0.url == "https://www.geospatial.jp/ckan/dataset/plateau-40100-kitakyushu-shi-2020" })
            XCTAssertTrue(buildings.links.contains { $0.url == "https://www.mlit.go.jp/plateau/site-policy/" })
        }
    }

    /// Decision 1200: `.none`, `.elevated`, and `.all` suppression modes
    /// suppress only their targeted non-tunnel structures while keeping
    /// `platformLines`, `stationRoom` clearance, and underground platforms
    /// intact.
    func testPlatformSuppressionModes() throws {
        XCTAssertFalse(Map3DStationLandmark.PlatformSuppression.none.suppresses(.surface))
        XCTAssertFalse(Map3DStationLandmark.PlatformSuppression.none.suppresses(.elevated))
        XCTAssertFalse(Map3DStationLandmark.PlatformSuppression.none.suppresses(.bridge))
        XCTAssertFalse(Map3DStationLandmark.PlatformSuppression.none.suppresses(.tunnel))

        XCTAssertFalse(Map3DStationLandmark.PlatformSuppression.elevated.suppresses(.surface))
        XCTAssertTrue(Map3DStationLandmark.PlatformSuppression.elevated.suppresses(.elevated))
        XCTAssertTrue(Map3DStationLandmark.PlatformSuppression.elevated.suppresses(.bridge))
        XCTAssertFalse(Map3DStationLandmark.PlatformSuppression.elevated.suppresses(.tunnel))

        XCTAssertTrue(Map3DStationLandmark.PlatformSuppression.all.suppresses(.surface))
        XCTAssertTrue(Map3DStationLandmark.PlatformSuppression.all.suppresses(.elevated))
        XCTAssertTrue(Map3DStationLandmark.PlatformSuppression.all.suppresses(.bridge))
        XCTAssertFalse(Map3DStationLandmark.PlatformSuppression.all.suppresses(.tunnel))

        // Exercise `.none`, `.elevated`, and `.all` directly across all four
        // `TrackStructure` kinds (`.surface`, `.elevated`, `.bridge`, `.tunnel`)
        // at one station.
        var world = try GameWorld(
            bounds: WorldBounds(width: 65_536, height: 65_536),
            economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(speed: .normal)
        )
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: [Int16](repeating: 20, count: side * side)))])
        let stop = try world.buildStation(named: "小倉試", at: PlanPoint(x: 32_768, y: 16_384)).id
        let tracks: [(structure: TrackStructure, y: Int64, z: Int64)] = [
            (.surface, 16_384, 20 * 64),
            (.elevated, 20_480, 32 * 64),
            (.bridge, 24_576, 32 * 64),
            (.tunnel, 28_672, 10 * 64),
        ]
        for (structure, y, z) in tracks {
            let a = try world.buildTrackNode(at: WorldCoordinate(x: 6_400, y: y, z: z))
            let b = try world.buildTrackNode(at: WorldCoordinate(x: 57_600, y: y, z: z))
            let edge = try world.buildTrackEdge(from: a, to: b, structure: structure)
            try world.addTrackPlatform(stop, on: edge, from: 12_800, to: 25_600)
        }
        let snapshot = world.railwaySnapshot()
        let region = WorldRegion(bounds: world.bounds)

        func build(suppression: Map3DStationLandmark.PlatformSuppression) -> Map3DScene.Builder {
            var builder = Map3DScene.Builder(originX: 0, originY: 0, region: region, world: world)
            builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
            let stopping = Map3DStoppingTracks(world: world)
            builder.state.underground.undergroundStations = Map3DUndergroundStations(
                snapshot, point: builder.point, cover: builder.trackCover, stopping: stopping
            )
            builder.addGround()
            _ = builder.addTrack(snapshot)
            builder.addPlatforms(snapshot, suppressed: [stop: suppression])
            _ = builder.addStations(snapshot, frame: nil, shops: false)
            builder.addPlatformProps()
            return builder
        }

        let none = build(suppression: .none)
        let elevated = build(suppression: .elevated)
        let all = build(suppression: .all)

        let noneLaid = none.state.platforms.laidPlatforms.filter { $0.station == stop }
        let elevatedLaid = elevated.state.platforms.laidPlatforms.filter { $0.station == stop }
        let allLaid = all.state.platforms.laidPlatforms.filter { $0.station == stop }

        XCTAssertEqual(Set(noneLaid.map(\.structure)), [.surface, .elevated, .bridge])
        XCTAssertEqual(elevatedLaid.map(\.structure), [.surface])
        XCTAssertTrue(allLaid.isEmpty, ".all suppresses all surface/elevated/bridge generic platforms")

        // `platformLines` keeps every non-tunnel platform across `.none`, `.elevated`, and `.all`.
        XCTAssertEqual(none.state.platforms.platformLines.count, 3)
        XCTAssertEqual(elevated.state.platforms.platformLines.count, none.state.platforms.platformLines.count)
        XCTAssertEqual(all.state.platforms.platformLines.count, none.state.platforms.platformLines.count)

        // Underground platforms stay intact under `.all`.
        XCTAssertFalse(all.state.underground.laidUnderground.filter { $0.station == stop }.isEmpty)
        XCTAssertEqual(
            all.state.underground.laidUnderground.filter { $0.station == stop }.count,
            none.state.underground.laidUnderground.filter { $0.station == stop }.count
        )
    }

    /// Buys the map's tiles nearest `target` until the company owns it.
    private static func buyTiles(to target: PlanPoint, in world: inout GameWorld) throws {
        while !world.ownsGround(at: target) {
            let tile = try XCTUnwrap(world.mapTilesForSale().min { a, b in
                let aa = world.mapArea(of: a), ba = world.mapArea(of: b)
                let adx = Double((aa.minX + aa.maxX) / 2 - target.x), ady = Double((aa.minY + aa.maxY) / 2 - target.y)
                let bdx = Double((ba.minX + ba.maxX) / 2 - target.x), bdy = Double((ba.minY + ba.maxY) / 2 - target.y)
                return adx * adx + ady * ady < bdx * bdx + bdy * bdy
            })
            try world.buyMapTile(tile, passingMilestone: true)
        }
    }

    /// Starts on Kyushu (`start`), acquires the real-line bundles in order
    /// (acquiring map tiles around `landmark` first if `coverTiles` is set).
    static func fukuokaSessionBuying(start: Int = 0, round landmark: Map3DLandmarkRegistration,
                                     coverTiles: Bool = false, bundles: [[String]]) throws -> GameSession {
        let session = try open(FukuokaRailwaysTests.ground(), start: start, balance: Money(4 * RelayKamomeTests.everyLine.amount),
                               covering: coverTiles ? landmark : nil)
        for bundle in bundles {
            try TimetableCheckupAllBoughtTests.buyTogether(bundle, in: session)
        }
        return session
    }

    private func verifyStationLandmark(_ landmark: Map3DLandmarkRegistration, stationName: String, game: Game,
                                       extra: ((GameSession, Map3DScene.Builder, Map3DScene.Builder.StationLandmarkPlace) throws -> Void)? = nil) throws {
        // As the launcher starts it, no tile bought.
        let initial = try Self.session(Game(start: game.start))
        let (_, before) = try Self.built(round: landmark, world: initial.world, heights: initial.heights, railways: initial.railways)
        XCTAssertTrue(before.contains(landmark.id), "\(landmark.id) before buying lines")

        let session = try Self.session(game)
        let world = session.world
        let stop = try XCTUnwrap(world.stations.first { $0.name == stationName }?.id, "\(stationName) station")
        let snapshot = world.railwaySnapshot()

        let (builder, built) = try Self.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let near = landmark.model(full: true)
        let half = Map3DHongKongLandmark.body(of: near)
        let drawn = landmark.station?.railHeight == nil ? nil : place.room.railHeight(near: place.centre, within: max(half.x, half.y))
        let nearCut = place.room.intrusion(of: place.mesh(near))
        let farCut = place.room.intrusion(of: place.mesh(landmark.model(full: false)))

        var footRange = ""
        if let foot = near.footOutline() {
            let heights = LandmarkMesh.plinthSamples(foot.ring, step: 2).map {
                probe.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y)
            }
            if let low = heights.min(), let high = heights.max() {
                let sunk = high - (place.ground + foot.z)
                footRange = "footGround=[\(low)..\(high)], footZ=\(foot.z), sunk=\(sunk), plinths=\(place.plinths.count)"
                if landmark.station?.railHeight == nil || landmark.plinth != nil {
                    XCTAssertLessThan(sunk, Map3DLandmarkGroundTests.sunk, "\(landmark.id) floor must not sink 0.5 m under drawnGround")
                }
            }
        }
        print("STATION-LANDMARK \(landmark.id): ground \(place.ground) m, rails \(String(describing: place.rails)), drawn \(String(describing: drawn)) m, centre \(place.centre), intrusion \(place.intrusion) m² (\(place.share * 100) %) cut, nearCut \(nearCut) m², farCut \(farCut) m², stands=\(place.stands), \(footRange)")

        XCTAssertTrue(place.stands, "\(landmark.id) must stand (share=\(place.share))")
        XCTAssertTrue(built.contains(landmark.id), "\(landmark.id) built after acquiring lines")
        XCTAssertLessThanOrEqual(place.share, Map3DScene.Builder.stationCutShare)
        XCTAssertLessThan(nearCut, 0.01, "\(landmark.id) near cut clear")
        XCTAssertLessThan(farCut, 0.01, "\(landmark.id) far cut clear")
        if let model = landmark.station?.railHeight {
            let drawnHeight = try XCTUnwrap(drawn, "\(landmark.id): rails under it")
            XCTAssertEqual(place.ground + (place.rails?.drawn ?? model), drawnHeight, accuracy: 0.01, "\(landmark.id): its rails on the viaduct's")
        }
        XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(stop), "\(stationName) stands under \(landmark.id)")
        XCTAssertTrue(builder.state.stations.shellRoofed.contains(stop), "no generic kit canopy under \(landmark.id)")

        let laidAtStop = builder.state.platforms.laidPlatforms.filter { $0.station == stop }
        let snapAtStop = snapshot.platforms.filter { $0.platform.station == stop && $0.structure != .tunnel }
        print("STATION-LANDMARK \(landmark.id) platforms: snapshot=\(snapAtStop.map(\.structure)), laid=\(laidAtStop.map(\.structure))")
        XCTAssertFalse(snapAtStop.isEmpty, "snapshot has non-tunnel platforms at \(stationName)")
        switch try XCTUnwrap(landmark.station?.suppressesPlatforms) {
        case .all:
            XCTAssertTrue(laidAtStop.isEmpty, "all non-tunnel generic platforms suppressed at \(stationName)")
        case .elevated:
            XCTAssertTrue(laidAtStop.allSatisfy { $0.structure == .surface }, "no elevated/bridge platform laid at \(stationName)")
            XCTAssertFalse(snapAtStop.filter { $0.structure == .elevated || $0.structure == .bridge }.isEmpty,
                           "snapshot has elevated platforms at \(stationName)")
        case .none:
            XCTAssertFalse(laidAtStop.isEmpty)
        }

        XCTAssertGreaterThanOrEqual(builder.state.platforms.platformLines.count, snapAtStop.count)
        for point in Set(snapAtStop.compactMap { $0.points.first.map { builder.point($0) + Map3DScene.Builder.lifted } }) {
            XCTAssertTrue(builder.state.platforms.platformLines.contains { $0.first == point },
                          "\(landmark.id): suppressed platform retains its line in platformLines")
        }
        for footprint in builder.state.stations.houseFootprints {
            let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(footprint.count))
            XCTAssertFalse(place.plan.covers(middle), "no generic station house under \(landmark.id)")
        }
        try extra?(session, builder, place)
    }

    /// Decision 1213: Tosu Station (`jp-station-tosu`) stands on Kyushu's
    /// (`fukuoka`) map at ground level (`railHeight: nil`) over JR
    /// Kyushu's Relay Kamome (`jrkyushu:RK`), suppresses all generic
    /// surface platforms (`suppressesPlatforms: .all`), keeps
    /// `platformLines` street exclusion and `stationRoom` clearance cutting,
    /// and credits Project PLATEAU Tosu City (2025) (PDL 1.0) in Data Sources.
    func testTosuStandsOverTheRelayKamome() throws {
        try verifyStationLandmark(Map3DTosuStation.registration, stationName: "鳥栖", game: Self.tosu) { _, _, _ in
            for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
                let buildings = try XCTUnwrap(DataSourceCredits.sections(in: language).flatMap(\.credits).first { $0.id == "fukuokaBuildings" })
                XCTAssertTrue(buildings.notice.contains("plateau-41203-tosu-shi-2025"), "\(language): PLATEAU Tosu 2025 credit")
                XCTAssertTrue(buildings.links.contains { $0.url == "https://www.geospatial.jp/ckan/dataset/plateau-41203-tosu-shi-2025" })
            }
        }
    }

    /// Decision 2129: Tokuyama Station (`jp-station-tokuyama`) over the
    /// Sanyo Shinkansen (`sanyoshinkansen:SY`): not moved, none of it cut
    /// away, its own platforms in the place of the game's, and what is
    /// below the JR lines' platforms at the height it was built, though
    /// the game lays the rails lower than the real ones; and Project
    /// PLATEAU Shunan City (2024) in Data Sources.
    func testTokuyamaStandsOverTheSanyoShinkansen() throws {
        let landmark = Map3DTokuyamaStation.registration
        try verifyStationLandmark(landmark, stationName: "德山", game: Self.tokuyama) { _, _, place in
            XCTAssertLessThan(hypot(place.centre.x, place.centre.z), 0.05, "moved off its tracks")
            XCTAssertEqual(place.intrusion, 0, "both tracks between its platforms")
            let rails = try XCTUnwrap(place.rails)
            XCTAssertEqual(rails.drawn, 15.33, accuracy: 0.1)
            let model = landmark.model(full: true), stood = place.stood(model)
            for (built, drawn) in zip(model.vertices, stood.vertices) where built.z <= 6 {
                XCTAssertEqual(drawn.y - place.ground, built.z, accuracy: 0.001)
            }
            for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
                let buildings = try XCTUnwrap(DataSourceCredits.sections(in: language).flatMap(\.credits).first { $0.id == "fukuokaBuildings" })
                XCTAssertTrue(buildings.notice.contains("plateau-35215-shunan-shi-2024"), "\(language): PLATEAU Shunan 2024 credit")
                XCTAssertTrue(buildings.links.contains { $0.url == "https://www.geospatial.jp/ckan/dataset/plateau-35215-shunan-shi-2024" })
            }
        }
    }

    /// Decision 2224: Nobeoka Station (`jp-station-nobeoka-encross`) round
    /// the Nippo Line (`jrkyushu:NP` and `NS`): not moved, the game's six
    /// tracks where the real ones lie, track 1 along the building's
    /// platform, 2 and 3 either side of the island and the sidings in the
    /// yard east of it, so no more than the first platform's edge and south
    /// end is cut away for them; and Project PLATEAU Nobeoka City (2023) in Data
    /// Sources.
    func testNobeokaStandsRoundTheNippoLine() throws {
        let landmark = Map3DNobeokaStation.registration
        try verifyStationLandmark(landmark, stationName: "延岡", game: Self.nobeoka) { _, _, place in
            XCTAssertLessThan(hypot(place.centre.x, place.centre.z), 0.05, "moved off its tracks")
            XCTAssertLessThan(place.share, 0.035, "more than the first platform's edge and south end")
            // The tracks where they pass its origin, metres east of it.
            var tracks = Set<Int>()
            for stretch in place.room.stretches where stretch.half == Map3DScene.Builder.stationCarHalf {
                let (a, b) = (stretch.a, stretch.b)
                guard (a.z < place.centre.z) != (b.z < place.centre.z) else { continue }
                let share = (place.centre.z - a.z) / (b.z - a.z)
                tracks.insert(Int(((a.x + (b.x - a.x) * share - place.centre.x) * 10).rounded()))
            }
            let across = tracks.sorted().map { Float($0) / 10 }
            print("DECISION-2224 tracks \(across) m east")
            // The building's platform ends 4.4 m east, the island stands
            // from 12.5 to 18.3 m.
            XCTAssertEqual(across.count, 6)
            for (track, wanted) in zip(across, [4.6, 9.6, 20.6, 26.6, 33.1, 38.6] as [Float]) {
                XCTAssertEqual(track, wanted, accuracy: 0.3)
            }
            for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
                let buildings = try XCTUnwrap(DataSourceCredits.sections(in: language).flatMap(\.credits).first { $0.id == "fukuokaBuildings" })
                XCTAssertTrue(buildings.notice.contains("plateau-45203-nobeoka-shi-2023"), "\(language): PLATEAU Nobeoka 2023 credit")
                XCTAssertTrue(buildings.links.contains { $0.url == "https://www.geospatial.jp/ckan/dataset/plateau-45203-nobeoka-shi-2023" })
            }
        }
    }

    /// Decision 2234: Izumi Station on the Kyushu Shinkansen, whose rails
    /// the game lays 4.05 m higher than the model's: its hall goes up with
    /// them; what stands on the ground stays as it was built, and the way
    /// over the tracks still ends inside the hall. The game's tracks are
    /// some 4 m east of the real ones: its platforms are cut for the
    /// trains, and none of them is left between the two tracks.
    func testIzumiStandsOverTheKyushuShinkansen() throws {
        let landmark = Map3DIzumiStation.registration, grounds = Map3DIzumiStation.grounds
        try verifyStationLandmark(landmark, stationName: "出水", game: Self.izumi) { session, builder, place in
            let rails = try XCTUnwrap(place.rails)
            XCTAssertEqual(rails.drawn, 17.85, accuracy: 0.1)
            XCTAssertLessThan(place.share, 0.06, "its platforms' edges and the roofs' over them")
            let up = rails.drawn - rails.model
            for full in [true, false] {
                let model = landmark.model(full: full)
                for (built, drawn) in zip(model.vertices, place.stood(model).vertices) {
                    if built.z >= rails.model { XCTAssertEqual(drawn.y - place.ground, built.z + up, accuracy: 0.001) }
                    if built.z <= rails.model / 2 { XCTAssertEqual(drawn.y - place.ground, built.z, accuracy: 0.001) }
                }
            }
            var probe = builder
            let frame = try XCTUnwrap(RealWorldFrame(world: session.world)), snapshot = session.world.railwaySnapshot()
            let low = probe.stationLandmarkPlace(grounds, snapshot: snapshot, frame: frame)
            print("DECISION-2234 cut: the hall \(place.intrusion) m² (\(place.share * 100) %), the ground \(low.intrusion) m²")
            XCTAssertTrue(low.stands)
            XCTAssertNil(low.rails)
            XCTAssertEqual(low.intrusion, 0)
            XCTAssertEqual(low.ground, place.ground, accuracy: 0.001, "one ground under both")
            XCTAssertLessThan(hypot(low.centre.x - place.centre.x, low.centre.z - place.centre.z), 0.01)
            // Only the cars' own room in the way before; now what was left
            // of the eastern platform between the two tracks too.
            let half = Map3DHongKongLandmark.body(of: landmark.model(full: true)), reach = max(half.x, half.y) + 20
            let box = (min: place.centre - Map3DPoint(reach, 0, reach), max: place.centre + Map3DPoint(reach, 0, reach))
            let cars = probe.stationRoom(snapshot, within: box, platforms: false)
            let tracks = cars.stretches.filter { $0.half == Map3DScene.Builder.stationCarHalf }
            func beside(_ point: Map3DPoint) -> Int {
                tracks.filter { stretch in
                    let ab = Map3DPoint(stretch.b.x - stretch.a.x, 0, stretch.b.z - stretch.a.z)
                    let ap = Map3DPoint(point.x - stretch.a.x, 0, point.z - stretch.a.z), share = ab.dot(ap) / max(ab.dot(ab), 1e-6)
                    return share >= 0 && share <= 1 && (ap - ab * share).length < 3
                }.count
            }
            for full in [true, false] {
                let model = place.mesh(landmark.model(full: full))
                let between = stride(from: 0, to: model.indices.count - 2, by: 3).filter { at in
                    let corners = (0..<3).map { model.vertices[Int(model.indices[at + $0])].position }
                    let middle = (corners[0] + corners[1] + corners[2]) * (1 / Float(3))
                    return abs(middle.y - place.ground - rails.drawn - 0.6) < 0.7 && beside(middle) > 1
                }
                XCTAssertTrue(between.isEmpty, "\(full): \(between.count) pieces of a platform between the tracks")
            }
            // The game's own platforms neither float nor sink where they are
            // laid without it (the placement audit's R1 and R2).
            let stop = try XCTUnwrap(session.world.stations.first { $0.name == "出水" })
            let audit = Map3DPlacementAuditTests.platforms(of: stop.id, at: stop.point, world: session.world, session: session, snapshot: snapshot)
            XCTAssertFalse(audit.floating || audit.buried, "\(audit)")
        }
    }

    /// Decision 2225: JR Sendai Station in Kagoshima on the Kyushu
    /// Shinkansen, whose rails the game lays 8.33 m over the ground, not
    /// 3.80 m: its building goes up with them, its Shinkansen platforms at
    /// the trains' doors; its forecourts and the platforms on the ground
    /// stay as they were built, and what stands on those still reaches them.
    func testSendaiStandsOverTheKyushuShinkansen() throws {
        let landmark = Map3DSendaiKyushuStation.registration, grounds = Map3DSendaiKyushuStation.grounds
        try verifyStationLandmark(landmark, stationName: "川內", game: Self.sendai) { session, builder, place in
            XCTAssertLessThan(place.share, 0.02, "its platforms' edges only")
            let rails = try XCTUnwrap(place.rails)
            XCTAssertEqual(rails.drawn, 9.83, accuracy: 0.1)
            let up = rails.drawn - rails.model
            for full in [true, false] {
                let model = landmark.model(full: full)
                for (built, drawn) in zip(model.vertices, place.stood(model).vertices) {
                    if built.z >= rails.model { XCTAssertEqual(drawn.y - place.ground, built.z + up, accuracy: 0.001) }
                    if built.z <= rails.model / 2 { XCTAssertEqual(drawn.y - place.ground, built.z, accuracy: 0.001) }
                }
            }
            var probe = builder
            let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
            let low = probe.stationLandmarkPlace(grounds, snapshot: session.world.railwaySnapshot(), frame: frame)
            print("DECISION-2225 grounds: ground \(low.ground) m, cut \(low.intrusion) m² (\(low.share * 100) %), building cut \(place.intrusion) m² (\(place.share * 100) %)")
            XCTAssertTrue(low.stands)
            XCTAssertNil(low.rails)
            XCTAssertEqual(low.ground + grounds.sink, place.ground + landmark.sink, accuracy: 0.001, "one ground under both")
            XCTAssertLessThan(hypot(low.centre.x - place.centre.x, low.centre.z - place.centre.z), 0.01)
            XCTAssertLessThan(low.share, 0.01)
            // The game's own platforms neither float nor sink where they are
            // laid without it (the placement audit's R1 and R2).
            let stop = try XCTUnwrap(session.world.stations.first { $0.name == "川內" })
            let audit = Map3DPlacementAuditTests.platforms(of: stop.id, at: stop.point, world: session.world, session: session,
                                                           snapshot: session.world.railwaySnapshot())
            XCTAssertFalse(audit.floating || audit.buried, "\(audit)")
            let model = grounds.model(full: true)
            for (built, drawn) in zip(model.vertices, low.stood(model).vertices) {
                XCTAssertEqual(drawn.y - low.ground, built.z, accuracy: 0.001)
            }
        }
    }

    private static func verifyTramStops(prefix: String, landmarkID: String, session: GameSession, builder: Map3DScene.Builder,
                                        place: Map3DScene.Builder.StationLandmarkPlace, requireClearFootprint: Bool) {
        let world = session.world
        let snapshot = world.railwaySnapshot()
        let tramStops = world.stations.filter { station in
            guard station.name.contains(prefix), station.name != prefix else { return false }
            let x = Double(station.location.x), y = Double(station.location.y)
            return x >= builder.region.minX && x <= builder.region.maxX
                && y >= builder.region.minY && y <= builder.region.maxY
        }
        XCTAssertFalse(tramStops.isEmpty, "expected tram stops near \(prefix)")
        for tram in tramStops {
            let tramLaid = builder.state.platforms.laidPlatforms.filter { $0.station == tram.id }
            let tramSnap = snapshot.platforms.filter { $0.platform.station == tram.id }
            let tramPos = builder.point(x: Double(tram.location.x), y: Double(tram.location.y), height: 0)
            let covered = place.plan.covers(tramPos)
            print("STATION-LANDMARK \(landmarkID) tram '\(tram.name)': covers=\(covered), snap=\(tramSnap.map(\.structure)), laid=\(tramLaid.map(\.structure))")
            XCTAssertFalse(tramSnap.isEmpty)
            if requireClearFootprint {
                XCTAssertFalse(covered, "\(landmarkID): tram stop '\(tram.name)' stays clear of footprint")
            }
            XCTAssertEqual(tramLaid.count, tramSnap.count, "\(landmarkID): tram stop '\(tram.name)' keeps all its street platforms")
        }
    }

    /// Decision 1213: Kagoshima-Chuo Station (`jp-station-kagoshima-chuo`)
    /// stands over the elevated Kyushu Shinkansen (`kyushushinkansen:KS`,
    /// `railHeight: 12.0`) and Kagoshima City Tram (`kagoshimatram:1` + `2`),
    /// suppressing generic elevated Shinkansen platforms while keeping
    /// ground-level tram stop platforms and East Exit tram tracks intact.
    func testKagoshimaChuoStandsOverTheShinkansenAndTram() throws {
        try verifyStationLandmark(Map3DKagoshimaChuoStation.registration, stationName: "鹿兒島中央", game: Self.kagoshimaChuo) { session, builder, place in
            Self.verifyTramStops(prefix: "鹿兒島中央", landmarkID: "jp-station-kagoshima-chuo", session: session, builder: builder,
                                 place: place, requireClearFootprint: false)
        }
    }

    /// Decision 1213: Nagasaki Station (`jp-station-nagasaki`) stands over
    /// the elevated Nishi-Kyushu Shinkansen (`kyushushinkansen:NK`,
    /// `railHeight: 9.5`) alongside Nagasaki Electric Tramway Routes 1 & 3,
    /// suppressing generic platforms at `長崎` while checking tram clearance.
    func testNagasakiStandsOverTheShinkansenAndTram() throws {
        try verifyStationLandmark(Map3DNagasakiStation.registration, stationName: "長崎", game: Self.nagasaki) { session, builder, place in
            Self.verifyTramStops(prefix: "長崎", landmarkID: "jp-station-nagasaki", session: session, builder: builder,
                                 place: place, requireClearFootprint: true)
        }
    }

    /// Decision 1213: Oita Station (`jp-station-oita`) stands over the
    /// three-line elevated junction of JR Kyushu Nippo (`jrkyushu:NP`,
    /// `jrkyushu:NS`) and Hohi (`jrkyushu:HH`) lines (`railHeight: 9.5`),
    /// suppressing all generic platforms (`suppressesPlatforms: .all`).
    func testOitaStandsOverTheNippoAndHohiLines() throws {
        try verifyStationLandmark(Map3DOitaStation.registration, stationName: "大分", game: Self.oita)
    }

    /// Decision 1227: Saga Station (`jp-station-saga`) stands over the
    /// elevated JR Kyushu Relay Kamome (`jrkyushu:RK`, `railHeight: 9.5`),
    /// suppressing all generic platforms (`suppressesPlatforms: .all`).
    func testSagaStandsOverTheRelayKamome() throws {
        try verifyStationLandmark(Map3DSagaStation.registration, stationName: "佐賀", game: Self.saga)
    }

    /// Decision 1227: Miyazaki Station (`jp-station-miyazaki`) stands over the
    /// elevated JR Kyushu Nippo Main Line south (`jrkyushu:NS`,
    /// `railHeight: 9.5`), suppressing all generic platforms (`suppressesPlatforms: .all`).
    func testMiyazakiStandsOverTheNippoLine() throws {
        try verifyStationLandmark(Map3DMiyazakiStation.registration, stationName: "宮崎", game: Self.miyazaki)
    }

    /// Decision 1227: Beppu Station (`jp-station-beppu`) stands over the
    /// elevated JR Kyushu Nippo Main Line north (`jrkyushu:NP`,
    /// `railHeight: 9.5`), suppressing all generic platforms (`suppressesPlatforms: .all`).
    func testBeppuStandsOverTheNippoLine() throws {
        try verifyStationLandmark(Map3DBeppuStation.registration, stationName: "別府", game: Self.beppu)
    }

    /// Decision 1230: Sasebo Station (`jp-station-sasebo`) stands on Kyushu's
    /// (`fukuoka`, Nagasaki Prefecture) real terrain as scenery before any line
    /// reaches it, aligns its 7.0 m elevated rail deck and suppresses all
    /// generic non-tunnel platform slabs (`suppressesPlatforms: .all`) when a
    /// player lays an elevated track and station along its JR Sasebo Line
    /// corridor, keeps `platformLines` street exclusion and `stationRoom`
    /// clearance cutting, and credits Project PLATEAU Sasebo City (2022)
    /// (PDL 1.0) in Data Sources across EN/ZH/JA.
    func testSaseboStandsOnNagasakiGroundAndCreditsPlateau() throws {
        let landmark = Map3DSaseboStation.registration
        let session = try Self.fukuokaSessionBuying(start: 3, round: landmark, coverTiles: true, bundles: [])
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let near = landmark.model(full: true)

        // 1. Scenery stand on Nagasaki Prefecture's real terrain before track.
        let (beforeBuilder, beforeBuilt) = try Self.built(round: landmark, world: session.world, heights: session.heights, railways: session.railways)
        XCTAssertTrue(beforeBuilt.contains(landmark.id), "jp-station-sasebo stands as scenery on Nagasaki ground")
        var beforeProbe = beforeBuilder
        let sceneryPlace = beforeProbe.stationLandmarkPlace(landmark, snapshot: session.world.railwaySnapshot(), frame: frame)
        if let foot = near.footOutline() {
            let heights = LandmarkMesh.plinthSamples(foot.ring, step: 2).map {
                beforeProbe.drawnGround(x: sceneryPlace.centre.x + $0.x, z: sceneryPlace.centre.z - $0.y)
            }
            let low = try XCTUnwrap(heights.min()), high = try XCTUnwrap(heights.max())
            let sunk = high - (sceneryPlace.ground + foot.z)
            print("STATION-LANDMARK jp-station-sasebo scenery: ground \(sceneryPlace.ground) m, footGround=[\(low)..\(high)], footZ=\(foot.z), sunk=\(sunk), plinths=\(sceneryPlace.plinths.count), stands=\(sceneryPlace.stands)")
            XCTAssertLessThan(sunk, Map3DLandmarkGroundTests.sunk, "jp-station-sasebo floor must not sink 0.5 m under drawnGround")
        }

        // 2. Player-laid elevated track + station along JR Sasebo Line (`w1323398725`).
        var world = session.world
        let anchor = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let aPlan = PlanPoint(x: Int64((anchor.x - 54.20 * Self.metre).rounded()),
                              y: Int64((anchor.y - 32.55 * Self.metre).rounded()))
        let midPlan = PlanPoint(x: Int64((anchor.x - 3.67 * Self.metre).rounded()),
                                y: Int64((anchor.y + 9.19 * Self.metre).rounded()))
        let bPlan = PlanPoint(x: Int64((anchor.x + 99.09 * Self.metre).rounded()),
                              y: Int64((anchor.y + 96.38 * Self.metre).rounded()))
        for target in [aPlan, midPlan, bPlan] { try Self.buyTiles(to: target, in: &world) }
        if let heights = session.heights {
            try world.setGround(heights.ground(of: world.missingGroundBlocks(under: [aPlan, midPlan, bPlan]), frame: frame))
        }
        let groundTop = max(
            world.groundHeight(at: aPlan) ?? 0,
            world.groundHeight(at: midPlan) ?? 0,
            world.groundHeight(at: bPlan) ?? 0,
            Int64((Double(sceneryPlace.ground) * Self.metre).rounded())
        )
        let railZ = groundTop + Int64(9 * WorldCoordinate.unitsPerMetre)
        let stop = try world.buildStation(named: "佐世保", at: midPlan).id
        let nodeA = try world.buildTrackNode(at: WorldCoordinate(x: aPlan.x, y: aPlan.y, z: railZ))
        let nodeB = try world.buildTrackNode(at: WorldCoordinate(x: bPlan.x, y: bPlan.y, z: railZ))
        let edge = try world.buildTrackEdge(from: nodeA, to: nodeB, structure: .elevated)
        try world.addTrackPlatform(stop, on: edge, from: Int64(35 * WorldCoordinate.unitsPerMetre),
                                   to: Int64(125 * WorldCoordinate.unitsPerMetre))

        let snapshot = world.railwaySnapshot()
        let (builder, built) = try Self.built(round: landmark, world: world, heights: session.heights, railways: session.railways)
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let half = Map3DHongKongLandmark.body(of: near)
        let drawn = try XCTUnwrap(place.room.railHeight(near: place.centre, within: max(half.x, half.y)),
                                  "jp-station-sasebo: player-laid elevated rails under it")
        let nearCut = place.room.intrusion(of: place.mesh(near))
        let farCut = place.room.intrusion(of: place.mesh(landmark.model(full: false)))

        var footRange = ""
        if let foot = near.footOutline() {
            let heights = LandmarkMesh.plinthSamples(foot.ring, step: 2).map {
                probe.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y)
            }
            if let low = heights.min(), let high = heights.max() {
                let sunk = high - (place.ground + foot.z)
                footRange = "footGround=[\(low)..\(high)], footZ=\(foot.z), sunk=\(sunk), plinths=\(place.plinths.count)"
                XCTAssertLessThan(sunk, Map3DLandmarkGroundTests.sunk, "jp-station-sasebo floor must not sink 0.5 m under drawnGround")
            }
        }
        print("STATION-LANDMARK jp-station-sasebo elevated: ground \(place.ground) m, rails \(String(describing: place.rails)), drawn \(drawn) m, centre \(place.centre), intrusion \(place.intrusion) m² (\(place.share * 100) %) cut, nearCut \(nearCut) m², farCut \(farCut) m², stands=\(place.stands), \(footRange)")

        XCTAssertTrue(place.stands, "jp-station-sasebo must stand over player-laid elevated track (share=\(place.share))")
        XCTAssertTrue(built.contains(landmark.id), "jp-station-sasebo built with player-laid elevated track")
        XCTAssertLessThanOrEqual(place.share, Map3DScene.Builder.stationCutShare)
        XCTAssertEqual(place.ground + (place.rails?.drawn ?? 7.0), drawn, accuracy: 0.01, "jp-station-sasebo: its 7.0 m deck aligned to elevated rails")
        XCTAssertLessThan(nearCut, 0.01, "jp-station-sasebo near cut clear")
        XCTAssertLessThan(farCut, 0.01, "jp-station-sasebo far cut clear")
        XCTAssertTrue(builder.state.stations.underStationLandmarks.contains(stop), "佐世保 stands under jp-station-sasebo")
        XCTAssertTrue(builder.state.stations.shellRoofed.contains(stop), "no generic kit canopy under jp-station-sasebo")

        let laidAtStop = builder.state.platforms.laidPlatforms.filter { $0.station == stop }
        let snapAtStop = snapshot.platforms.filter { $0.platform.station == stop && $0.structure != .tunnel }
        print("STATION-LANDMARK jp-station-sasebo platforms: snapshot=\(snapAtStop.map(\.structure)), laid=\(laidAtStop.map(\.structure))")
        XCTAssertFalse(snapAtStop.isEmpty, "snapshot has elevated platform at 佐世保")
        XCTAssertTrue(laidAtStop.isEmpty, "all non-tunnel generic platforms suppressed at 佐世保")
        XCTAssertGreaterThanOrEqual(builder.state.platforms.platformLines.count, snapAtStop.count)
        for point in Set(snapAtStop.compactMap { $0.points.first.map { builder.point($0) + Map3DScene.Builder.lifted } }) {
            XCTAssertTrue(builder.state.platforms.platformLines.contains { $0.first == point },
                          "jp-station-sasebo: suppressed platform retains its line in platformLines")
        }
        for footprint in builder.state.stations.houseFootprints {
            let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(footprint.count))
            XCTAssertFalse(place.plan.covers(middle), "no generic station house under jp-station-sasebo")
        }

        // 3. Project PLATEAU Sasebo City (2022) PDL 1.0 credit in EN / ZH / JA.
        for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
            let buildings = try XCTUnwrap(DataSourceCredits.sections(in: language).flatMap(\.credits).first { $0.id == "fukuokaBuildings" })
            XCTAssertTrue(buildings.notice.contains("plateau-42202-sasebo-shi-2022"), "\(language): PLATEAU Sasebo 2022 credit")
            XCTAssertTrue(buildings.links.contains { $0.url == "https://www.geospatial.jp/ckan/dataset/plateau-42202-sasebo-shi-2022" })
            XCTAssertTrue(buildings.links.contains { $0.url == "https://www.mlit.go.jp/plateau/site-policy/" })
        }
    }
}

/// Decision 2514: what a class's tests build off their own thread, each
/// thing once by its key, on at most ``most`` threads, each with the 16 MiB
/// of stack a debug build of a scene or of a line's offer needs. What a test
/// waits for goes before what is built ahead for the tests after it, which
/// leaves one thread free. A result is kept until it is taken, once.
final class TestBuildPool<Key: Hashable & Sendable, Value>: @unchecked Sendable {
    typealias Work = @Sendable (_ isCancelled: @escaping @Sendable () -> Bool) throws -> Value

    private let state = NSCondition()
    private let most = 4
    private var waiting: [(key: Key, ahead: Bool, work: Work)] = []
    private var running: [Key: Bool] = [:]
    private var made: [Key: Result<Value, any Error>] = [:]
    private var threads = 0, calledOff = false

    /// Has `key` built, unless it is or was already and nobody took it.
    func start(_ key: Key, ahead: Bool = false, _ work: @escaping Work) {
        state.withLock {
            if let at = waiting.firstIndex(where: { $0.key == key }) {
                if !ahead { waiting[at].ahead = false }
            } else if running[key] == nil, made[key] == nil {
                waiting.append((key, ahead, work))
            }
            guard threads < most, nextIndex() != nil else { return }
            threads += 1
            let thread = Thread { [self] in run() }
            thread.stackSize = 16 << 20
            #if os(macOS)
            thread.qualityOfService = .userInitiated
            #endif
            thread.start()
        }
    }

    func isMade(_ key: Key) -> Bool { state.withLock { made[key] != nil } }

    /// Waits for one of `keys`, each started and not taken, to be built; not
    /// at all where there are none.
    func wait(forAnyOf keys: some Collection<Key>) {
        state.lock()
        defer { state.unlock() }
        while !keys.isEmpty, !keys.contains(where: { made[$0] != nil }) { state.wait() }
    }

    /// What was built for `key`, waited for and let go of here.
    func take(_ key: Key) throws -> Value {
        state.lock()
        defer { state.unlock() }
        while made[key] == nil {
            guard running[key] != nil || waiting.contains(where: { $0.key == key }) else { throw NeverStarted(key: key) }
            state.wait()
        }
        return try made.removeValue(forKey: key)!.get()
    }

    /// Calls off what waits and what runs, waits for every thread to end
    /// and lets go of what was built.
    func end() {
        state.lock()
        defer { state.unlock() }
        calledOff = true
        waiting = []
        while threads > 0 { state.wait() }
        made = [:]
        calledOff = false
    }

    struct NeverStarted: Error { let key: Key }

    /// The next to build: with the lock held.
    private func nextIndex() -> Int? {
        waiting.firstIndex { !$0.ahead } ?? (running.values.filter { $0 }.count < most - 1 ? waiting.indices.first : nil)
    }

    private func run() {
        state.lock()
        while let index = nextIndex() {
            let (key, ahead, build) = waiting.remove(at: index)
            running[key] = ahead
            state.unlock()
            let result = Result { try build { [self] in state.withLock { calledOff } } }
            state.lock()
            running[key] = nil
            if !calledOff { made[key] = result }
            state.broadcast()
        }
        threads -= 1
        state.broadcast()
        state.unlock()
    }
}
