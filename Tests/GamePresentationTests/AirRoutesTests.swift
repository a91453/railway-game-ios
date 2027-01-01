import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 712: the maps flights reach. The player's first real map is
/// open, Taiwan's or a city's; on a map that is open, an airport that
/// flies to another opens it once it had enough passengers on the
/// company's trains in a day. The device remembers it, the game says so,
/// and the map picker's row of a closed map says what opens it.
@MainActor
final class AirRoutesTests: XCTestCase {
    private let taiwan = AirMap.taiwan.id
    private let hongKong = OverseasMap.hongKong.rawValue
    /// A player who began in Taiwan.
    private var fromTaiwan: AirRoutes { AirRoutes(cities: [.hongKong], opened: [taiwan]) }
    /// A player who began in Hong Kong, in a game there.
    private var fromHongKong: AirRoutes { AirRoutes(cities: [.hongKong], opened: [hongKong], here: hongKong) }

    // MARK: - Shared immutable real-world data cache (decision 2532)

    private struct DataKey: Hashable, Sendable {
        let overseas: Set<OverseasMap>
        let missing: Set<OverseasMap>
        let withManifest: Bool
    }

    private struct RailwaysKey: Hashable, Sendable {
        let overseas: Set<OverseasMap>
        let missing: Set<OverseasMap>
    }

    private static var taiwanBaseData: RealWorldData?
    private static var cachedGrounds: [OverseasMap: OverseasGround] = [:]
    private static var cachedNoBuilds: [OverseasMap: RealNoBuildLand?] = [:]
    private static var cachedAwaitedPlaces: [OverseasMap: OverseasPlace?] = [:]
    private static var cachedRailways: [RailwaysKey: RealRailways.Loaded] = [:]
    private static var cachedRealWorldData: [DataKey: RealWorldData] = [:]
    private static var blankTaiwanWorld: GameWorld?
    private static var blankHongKongWorld: GameWorld?

    override class func tearDown() {
        MainActor.assumeIsolated {
            taiwanBaseData = nil
            cachedGrounds = [:]
            cachedNoBuilds = [:]
            cachedAwaitedPlaces = [:]
            cachedRailways = [:]
            cachedRealWorldData = [:]
            blankTaiwanWorld = nil
            blankHongKongWorld = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func ground(_ city: OverseasMap) throws -> OverseasGround {
        if let cached = cachedGrounds[city] { return cached }
        let pack = try XCTUnwrap(HongKongRailwaysTests.pack(city))
        let loaded = try OverseasGround(city: city, pack: pack)
        cachedGrounds[city] = loaded
        return loaded
    }

    private static func taiwanBaseWorld() -> GameWorld {
        if let blankTaiwanWorld { return blankTaiwanWorld }
        let world = GameWorld.newWholeTaiwanGame()
        blankTaiwanWorld = world
        return world
    }

    private static func hongKongBaseWorld() throws -> GameWorld {
        if let blankHongKongWorld { return blankHongKongWorld }
        let world = GameWorld.newOverseasGame(try ground(.hongKong))
        blankHongKongWorld = world
        return world
    }

    private static func realWorldData(
        overseas: Set<OverseasMap>,
        missing: Set<OverseasMap> = [],
        withManifest: Bool = false
    ) -> RealWorldData {
        let key = DataKey(overseas: overseas, missing: missing, withManifest: withManifest)
        if let cached = cachedRealWorldData[key] { return cached }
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
        var awaited: [OverseasPlace] = []
        for city in OverseasMap.allCases where overseas.contains(city) {
            if missing.contains(city) {
                if withManifest {
                    let place: OverseasPlace?
                    if let cached = cachedAwaitedPlaces[city] {
                        place = cached
                    } else {
                        let loaded = manifest(city).flatMap { OverseasPlace(city: city, manifest: $0) }
                        cachedAwaitedPlaces[city] = loaded
                        place = loaded
                    }
                    if let place { awaited.append(place) }
                }
                continue
            }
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
            if let ground = try? ground(city) {
                overseasGrounds.append(ground)
            }
        }
        let railwaysKey = RailwaysKey(overseas: overseas, missing: missing)
        let loadedRailways: RealRailways.Loaded
        if let cached = cachedRailways[railwaysKey] {
            loadedRailways = cached
        } else {
            let loaded = RealRailways.load(
                overseas: overseas,
                pack: { missing.contains($0) ? nil : HongKongRailwaysTests.pack($0) },
                file: RealWorldDataLoadTests.file
            )
            cachedRailways[railwaysKey] = loaded
            loadedRailways = loaded
        }
        let railwayFiles = Set(loadedRailways.issues.map(\.file))
        let mergedIssues = (base.issues.filter { !railwayFiles.contains($0.file) } + loadedRailways.issues)
            .filter { issue in !awaited.contains { issue.file == "MapPacks/\($0.city.packFolder)" } }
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
        data.overseasAwaited = awaited
        data.overseasUnreadable = []
        data.sightVisitors = base.sightVisitors
        data.landCover = base.landCover
        cachedRealWorldData[key] = data
        return data
    }

    /// The whole of Taiwan with `riders` on the company's trains yesterday
    /// at the airport called `name`.
    private func taiwanWorld(_ name: String, riders: Int64) throws -> GameWorld {
        var world = Self.taiwanBaseWorld()
        let index = try XCTUnwrap(world.airports.firstIndex { $0.englishName == name }, name)
        world.airports[index].yesterdayRiders = riders
        return world
    }

    /// Hong Kong's map with `riders` at its airport yesterday.
    private func hongKongWorld(riders: Int64) throws -> GameWorld {
        var world = try Self.hongKongBaseWorld()
        world.airports[0].yesterdayRiders = riders
        return world
    }

    private func launcher(
        in directory: URL,
        demo: Bool = false,
        overseas: Set<OverseasMap> = [.hongKong],
        language: DisplayLanguage = .traditionalChinese
    ) async -> GameLauncher {
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: language)
        launcher.isDemoMode = demo
        let data = Self.realWorldData(overseas: overseas)
        await launcher.loadRealWorldData { data }.value
        return launcher
    }

    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("AirRoutesTests-\(UUID().uuidString)", isDirectory: true)
    }

    // MARK: - The rule

    /// The five airports with flights to Hong Kong, as the Civil Aviation
    /// Administration's tables list them; Songshan and the rest have none.
    /// Hong Kong's airport flies to Taiwan, and no Taiwan airport's
    /// domestic flights count as flights to Taiwan.
    func testTheAirportsThatFlyToEachMap() throws {
        let airports = Self.taiwanBaseWorld().airports
        XCTAssertEqual(airports.filter { $0.flies(to: .hongKong) }.map(\.englishName), [
            "Taoyuan Airport Terminal 1", "Taoyuan Airport Terminal 2", "Taichung International Airport", "Kaohsiung International Airport",
            "Hualien Airport",
        ])
        XCTAssertEqual(airports.filter { $0.flies(to: AirMap.taiwan) }.map(\.englishName), [])
        let there = try hongKongWorld(riders: 0).airports
        XCTAssertEqual(there.filter { $0.flies(to: AirMap.taiwan) }.map(\.name), ["香港國際機場"])
        XCTAssertTrue(AirMap.taiwan.airports.isSuperset(of: ["臺北桃園", "高雄", "臺中", "花蓮"]))
        XCTAssertFalse(AirMap.taiwan.airports.contains("香港"))
    }

    /// FUKUOKA-OPEN: Taoyuan and Kaohsiung fly to Fukuoka (tables 50-1 and
    /// 50-2), and Fukuoka Airport, on its own map, flies to Taiwan with the
    /// same figures at both ends.
    func testTheAirportsThatFlyToFukuoka() throws {
        let airports = Self.taiwanBaseWorld().airports
        XCTAssertEqual(airports.filter { $0.flies(to: .fukuoka) }.map(\.englishName), [
            "Taoyuan Airport Terminal 1", "Taoyuan Airport Terminal 2", "Kaohsiung International Airport",
        ])
        var world = GameWorld.newOverseasGame(try Self.ground(.fukuoka))
        XCTAssertEqual(world.airports.filter { $0.flies(to: AirMap.taiwan) }.map(\.name), ["福岡機場"])
        XCTAssertFalse(world.airports[0].flies(to: .hongKong))
        let place = try XCTUnwrap(AirportCatalog.overseasPlaces.first { $0.key == "fuk" })
        for route in place.routes {
            let taiwan = AirportCatalog.places.filter { $0.key.hasPrefix(route.to) }.flatMap(\.routes).first { $0.to == "fuk" }
            XCTAssertEqual(taiwan?.passengers, route.passengers, route.to)
            XCTAssertEqual(taiwan?.flights, route.flights, route.to)
        }
        world.airports[0].yesterdayRiders = 500
        XCTAssertEqual(AirRoutes(cities: [.fukuoka], opened: [OverseasMap.fukuoka.rawValue], here: OverseasMap.fukuoka.rawValue).earned(in: world), [.taiwan])
    }

    /// 500 riders in a day at one of them open Hong Kong; 499 do not, nor
    /// any number at an airport with no flights there.
    func testFiveHundredRidersInADayOpenTheCity() throws {
        XCTAssertEqual(AirRoute.standardRiders, 500)
        XCTAssertEqual(fromTaiwan.routes, [AirRoute(from: taiwan, to: hongKong, riders: 500), AirRoute(from: hongKong, to: taiwan, riders: 500)])
        XCTAssertEqual(fromTaiwan.earned(in: try taiwanWorld("Kaohsiung International Airport", riders: 499)), [])
        XCTAssertEqual(fromTaiwan.earned(in: try taiwanWorld("Kaohsiung International Airport", riders: 500)), [AirMap(.hongKong)])
        XCTAssertEqual(fromTaiwan.earned(in: try taiwanWorld("Taichung International Airport", riders: 2_000)), [AirMap(.hongKong)])
        XCTAssertEqual(fromTaiwan.earned(in: try taiwanWorld("Taipei Songshan Airport", riders: 9_000)), [])
        XCTAssertEqual(fromTaiwan.earned(in: try taiwanWorld("Penghu Airport", riders: 9_000)), [])
    }

    /// The other way round: a player who began in Hong Kong opens Taiwan
    /// from Hong Kong's airport, by the same count.
    func testHongKongOpensTaiwanTheSameWay() throws {
        XCTAssertTrue(fromHongKong.canStart(hongKong))
        XCTAssertFalse(fromHongKong.canStart(taiwan))
        XCTAssertEqual(fromHongKong.earned(in: try hongKongWorld(riders: 499)), [])
        XCTAssertEqual(fromHongKong.earned(in: try hongKongWorld(riders: 500)), [.taiwan])
        // A game on Taiwan's map opens nothing towards Taiwan.
        var inTaiwan = fromHongKong
        inTaiwan.here = taiwan
        XCTAssertEqual(inTaiwan.earned(in: try hongKongWorld(riders: 5_000)), [])
    }

    /// A map the app does not offer is not opened, and one open already
    /// is not opened again. Before a first map is chosen any can start.
    func testOnlyAnOfferedClosedMapIsEarned() throws {
        let world = try taiwanWorld("Kaohsiung International Airport", riders: 800)
        XCTAssertEqual(AirRoutes().earned(in: world), [])
        XCTAssertEqual(AirRoutes(cities: [.hongKong], opened: [taiwan, hongKong]).earned(in: world), [])
        XCTAssertEqual(AirRoutes(cities: [], opened: [hongKong]).opened, [], "what is not offered is not open")
        let new = AirRoutes(cities: [.hongKong])
        XCTAssertTrue(new.canStart(taiwan) && new.canStart(hongKong))
        XCTAssertTrue(AirRoutes().canStart(taiwan), "with no city to open, Taiwan is as it always was")
    }

    /// Adding a map is data: a third one, with an airport name and its
    /// routes, is opened, listed and described by the same rule, and a
    /// route can ask its own count.
    func testAThirdMapIsOnlyData() throws {
        let tokyo = AirMap(id: "tokyo", english: "Tokyo", chinese: "東京", airports: ["東京成田", "東京羽田"])
        var routes = AirRoutes(
            maps: [.taiwan, AirMap(.hongKong), tokyo],
            routes: [
                AirRoute(from: taiwan, to: hongKong), AirRoute(from: hongKong, to: taiwan),
                AirRoute(from: taiwan, to: "tokyo", riders: 800), AirRoute(from: "tokyo", to: taiwan), AirRoute(from: "tokyo", to: "nowhere"),
            ],
            opened: [taiwan]
        )
        XCTAssertEqual(routes.routes.count, 4, "a route to a map that is not offered is dropped")
        XCTAssertFalse(routes.canStart("tokyo"))
        XCTAssertEqual(routes.earned(in: try taiwanWorld("Taoyuan Airport Terminal 1", riders: 600)), [AirMap(.hongKong)])
        XCTAssertEqual(routes.earned(in: try taiwanWorld("Taoyuan Airport Terminal 1", riders: 800)), [AirMap(.hongKong), tokyo])
        XCTAssertEqual(routes.earned(in: try taiwanWorld("Taipei Songshan Airport", riders: 800)), [tokyo], "Songshan flies to Haneda, not to Hong Kong")
        XCTAssertEqual(routes.earned(in: try taiwanWorld("Penghu Airport", riders: 9_000)), [])
        routes.best = ["tokyo": 320]
        XCTAssertEqual(
            routes.howToOpen("tokyo", in: .traditionalChinese),
            "還沒開航。在台灣的地圖上，收購一條飛東京的航線，或讓一座飛東京的機場一天有 800 人搭你的列車，就會開航。目前最多的一天：320／800 人。"
        )
        // Hong Kong has no route to Tokyo: a game there opens only Taiwan.
        routes.opened = [hongKong]
        routes.here = hongKong
        XCTAssertEqual(routes.earned(in: try hongKongWorld(riders: 9_000)), [.taiwan])
        // Songshan's row counts towards Tokyo by Tokyo's own count.
        routes.opened = [taiwan]
        routes.here = taiwan
        let songshan = try XCTUnwrap(try taiwanWorld("Taipei Songshan Airport", riders: 40).airportDays().first { $0.airport.englishName == "Taipei Songshan Airport" })
        XCTAssertEqual(songshan.airRouteText(in: .traditionalChinese, routes: routes), "東京航線：昨天 40／800 人搭你的列車，一天滿 800 人或收購一條飛東京的航線就開航，可以到東京經營。")
    }

    // MARK: - The picker's row

    /// A closed map's row says from where and how many, in both languages,
    /// and the best day once there is one.
    func testAClosedMapsRowSaysWhatOpensIt() {
        XCTAssertEqual(
            fromTaiwan.howToOpen(hongKong, in: .traditionalChinese),
            "還沒開航。在台灣的地圖上，收購一條飛香港的航線，或讓一座飛香港的機場一天有 500 人搭你的列車，就會開航。"
        )
        XCTAssertEqual(
            fromHongKong.howToOpen(taiwan, in: .traditionalChinese),
            "還沒開航。在香港的地圖上，收購一條飛台灣的航線，或讓一座飛台灣的機場一天有 500 人搭你的列車，就會開航。"
        )
        var some = fromHongKong
        some.best = [taiwan: 1_234]
        XCTAssertEqual(
            some.howToOpen(taiwan, in: .english),
            "Not open yet. On a map of Hong Kong, buy an air route to Taiwan, or carry 500 passengers in one day to or from an airport that flies there, and its flights open this map. Best day so far: 1,234 of 500."
        )
    }

    // MARK: - The airport's row

    /// The row of an airport that flies there says how far yesterday was,
    /// then that the flights are open; other airports' rows say nothing,
    /// and none does while the app offers no city.
    func testTheAirportsRowSaysHowFar() throws {
        let world = try taiwanWorld("Kaohsiung International Airport", riders: 320)
        let days = world.airportDays()
        let kaohsiung = try XCTUnwrap(days.first { $0.airport.englishName == "Kaohsiung International Airport" })
        let songshan = try XCTUnwrap(days.first { $0.airport.englishName == "Taipei Songshan Airport" })
        XCTAssertEqual(
            kaohsiung.airRouteText(in: .traditionalChinese, routes: fromTaiwan),
            "香港航線：昨天 320／500 人搭你的列車，一天滿 500 人或收購一條飛香港的航線就開航，可以到香港經營。"
        )
        XCTAssertEqual(
            kaohsiung.airRouteText(in: .english, routes: fromTaiwan),
            "Hong Kong flights: 320 of 500 rode your trains yesterday. Reach 500 in a day, or buy an air route to Hong Kong, to open the Hong Kong map."
        )
        XCTAssertEqual(
            kaohsiung.airRouteText(in: .traditionalChinese, routes: AirRoutes(cities: [.hongKong], opened: [taiwan, hongKong])),
            "香港航線已開航。回開始畫面按「新遊戲」→「實景地圖」，清單最上面就有「香港」。"
        )
        XCTAssertNil(songshan.airRouteText(in: .traditionalChinese, routes: fromTaiwan))
        XCTAssertNil(kaohsiung.airRouteText(in: .traditionalChinese, routes: AirRoutes()))
        // Hong Kong's airport, in a game there.
        let airport = try XCTUnwrap(try hongKongWorld(riders: 77).airportDays().first)
        XCTAssertEqual(airport.airRouteText(in: .traditionalChinese, routes: fromHongKong), "台灣航線：昨天 77／500 人搭你的列車，一天滿 500 人或收購一條飛台灣的航線就開航，可以到台灣經營。")
    }

    // MARK: - Decision 763: buying a route

    /// A managed whole of Taiwan with money enough for any air route.
    private func managedTaiwan() -> GameWorld {
        var world = GameWorld.newGame(anchor: WholeTaiwan.anchor, bounds: WholeTaiwan.bounds, balance: Money(10_000_000_000_000), land: [], rules: .simple)
        world.setEconomyMode(.management)
        return world
    }

    private func buy(_ airport: String, to destination: String, in world: inout GameWorld) throws {
        let listing = try XCTUnwrap(AirRouteMarket.listings(in: world).first { $0.airportName == airport && $0.destination.name == destination }, "\(airport) → \(destination)")
        try world.buyAirRoute(from: listing.airport, to: listing.destination.name, farAirport: listing.farAirport, metres: listing.metres, size: .narrowBody, frequency: .real)
    }

    /// Owning any air route to Hong Kong opens it with no riders at all;
    /// a route to anywhere else does not. Selling it before the check
    /// leaves nothing to open by.
    func testAnAirRouteToTheCityOpensIt() throws {
        var world = managedTaiwan()
        XCTAssertEqual(fromTaiwan.earned(in: world), [])
        try buy("臺北松山機場", to: "澎湖", in: &world)
        try buy("桃園機場第一航廈", to: "東京成田", in: &world)
        XCTAssertEqual(fromTaiwan.earned(in: world), [], "Penghu and Tokyo are no Hong Kong")
        for airport in ["桃園機場第一航廈", "高雄國際機場", "臺中國際機場"] {
            var one = world
            try buy(airport, to: "香港", in: &one)
            XCTAssertEqual(one.airports.map(\.yesterdayRiders).max(), 0)
            XCTAssertEqual(fromTaiwan.earned(in: one), [AirMap(.hongKong)], airport)
            XCTAssertEqual(AirRoutes(cities: [.hongKong], opened: [taiwan, hongKong]).earned(in: one), [], "open already")
            let id = try XCTUnwrap(one.airRoutes.last?.id)
            try one.sellAirRoute(id)
            XCTAssertEqual(fromTaiwan.earned(in: one), [])
        }
    }

    /// The other way: Hong Kong's airport's route to a Taiwan airport opens
    /// Taiwan for a player who began in Hong Kong.
    func testAnAirRouteFromHongKongOpensTaiwan() throws {
        var world = try hongKongWorld(riders: 0)
        world.setEconomyMode(.management)
        world.economy.earn(Money(10_000_000_000_000))
        let listings = AirRouteMarket.listings(in: world)
        let toTaoyuan = try XCTUnwrap(listings.first { $0.destination.name == "臺北桃園" }, listings.map(\.destination.name).joined(separator: "、"))
        XCTAssertEqual(fromHongKong.earned(in: world), [])
        try world.buyAirRoute(from: toTaoyuan.airport, to: toTaoyuan.destination.name, farAirport: toTaoyuan.farAirport, metres: toTaoyuan.metres,
                              size: .narrowBody, frequency: .real)
        XCTAssertEqual(fromHongKong.earned(in: world), [.taiwan])
    }

    /// The offer says what buying the route opens, while the map is
    /// closed and only for its airports.
    func testTheOfferSaysItOpensTheCity() {
        XCTAssertEqual(fromTaiwan.opensByBuying("香港", in: .traditionalChinese), "收購這條航線也會開航香港：之後開新遊戲可以選香港的地圖。")
        XCTAssertEqual(fromTaiwan.opensByBuying("香港", in: .english), "Buying this route also opens the Hong Kong map: you can start a new game there.")
        XCTAssertNil(fromTaiwan.opensByBuying("澎湖", in: .traditionalChinese))
        XCTAssertNil(fromTaiwan.opensByBuying("東京成田", in: .traditionalChinese))
        XCTAssertNil(AirRoutes(cities: [.hongKong], opened: [taiwan, hongKong]).opensByBuying("香港", in: .traditionalChinese), "open already")
        XCTAssertNil(AirRoutes().opensByBuying("香港", in: .traditionalChinese), "no city offered")
        XCTAssertEqual(fromHongKong.opensByBuying("高雄", in: .traditionalChinese), "收購這條航線也會開航台灣：之後開新遊戲可以選台灣的地圖。")
    }

    /// The launcher opens the city the moment the player buys the route,
    /// not at midnight: it says so and the device remembers.
    func testBuyingTheRouteOpensTheCityAtOnce() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        var before = LauncherPreferences()
        before.hasLaunched = true
        before.write(to: directory.appendingPathComponent(GameLauncher.preferencesFileName))
        let launcher = await launcher(in: directory)
        let session = GameSession(world: managedTaiwan(), language: .traditionalChinese).kept()
        defer { _ = launcher.session?.kept() }
        launcher.checkAirRoutes(of: session)
        XCTAssertEqual(launcher.preferences.airRoutesOpened, ["taiwan"])
        let listing = try XCTUnwrap(session.airRouteListings.first { $0.airportName == "高雄國際機場" && $0.destination.name == "香港" })
        XCTAssertEqual(session.airRouteOpensMapText(listing), "收購這條航線也會開航香港：之後開新遊戲可以選香港的地圖。")
        let time = session.world.clock.now
        XCTAssertTrue(session.buyAirRoute(listing, size: .narrowBody, frequency: .real), session.message?.text ?? "")
        XCTAssertEqual(session.world.clock.now, time)
        XCTAssertEqual(launcher.preferences.airRoutesOpened, ["taiwan", "hongKong"])
        XCTAssertEqual(session.airRoutes.opened, [taiwan, hongKong])
        XCTAssertEqual(session.message?.text, "台灣↔香港開航了。回開始畫面按「新遊戲」→「實景地圖」，清單最上面就有「香港」。")
        XCTAssertEqual(session.news.items.filter { $0.category == .achievement }.count, 1)
        XCTAssertNil(session.airRouteOpensMapText(listing))
        XCTAssertTrue(launcher.startOverseasMap(.hongKong), launcher.message?.text ?? "")
    }

    // MARK: - The launcher

    /// A player from before the maps were chosen began in Taiwan: the
    /// launcher keeps the city's map closed, with the way to open it; a
    /// game whose airport had its riders opens it, says so once in the
    /// status line and the news, and the device remembers, with the best
    /// day before that.
    func testTheLauncherOpensTheCityAndRemembers() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        var before = LauncherPreferences()
        before.hasLaunched = true
        before.write(to: directory.appendingPathComponent(GameLauncher.preferencesFileName))
        let launcher = await launcher(in: directory)
        XCTAssertEqual(launcher.preferences.airRoutesOpened, ["taiwan"])
        XCTAssertEqual(launcher.airRoutes, fromTaiwan)
        XCTAssertFalse(launcher.startOverseasMap(.hongKong))
        XCTAssertEqual(launcher.message?.text, fromTaiwan.howToOpen(hongKong, in: .traditionalChinese))
        XCTAssertNil(launcher.session)

        let short = GameSession(world: try taiwanWorld("Kaohsiung International Airport", riders: 499), language: .traditionalChinese).kept()
        launcher.checkAirRoutes(of: short)
        XCTAssertEqual(short.airRoutes.opened, [taiwan])
        XCTAssertNil(short.message)
        XCTAssertEqual(launcher.preferences.airRoutesOpened, ["taiwan"])
        XCTAssertEqual(launcher.preferences.airRouteBest, ["hongKong": 499])
        XCTAssertTrue(launcher.airRoutes.howToOpen(hongKong, in: .traditionalChinese).hasSuffix("目前最多的一天：499／500 人。"))

        let session = GameSession(world: try taiwanWorld("Kaohsiung International Airport", riders: 500), language: .traditionalChinese).kept()
        launcher.checkAirRoutes(of: session)
        XCTAssertEqual(launcher.preferences.airRoutesOpened, ["taiwan", "hongKong"])
        XCTAssertEqual(session.airRoutes.opened, [taiwan, hongKong])
        XCTAssertEqual(session.message?.kind, .success)
        XCTAssertEqual(session.message?.text, "台灣↔香港開航了。回開始畫面按「新遊戲」→「實景地圖」，清單最上面就有「香港」。")
        XCTAssertEqual(session.news.items.filter { $0.category == .achievement }.count, 1)
        // The next midnight says nothing more.
        session.message = nil
        launcher.checkAirRoutes(of: session)
        XCTAssertNil(session.message)
        XCTAssertEqual(session.news.items.filter { $0.category == .achievement }.count, 1)

        // The next launch has it open, and starts the city's map.
        let next = await self.launcher(in: directory)
        defer { _ = next.session?.kept() }
        XCTAssertEqual(next.airRoutes.opened, [taiwan, hongKong])
        XCTAssertTrue(next.startOverseasMap(.hongKong), next.message?.text ?? "")
        XCTAssertEqual(next.session?.airRoutes.opened, [taiwan, hongKong])
        XCTAssertEqual(next.session?.airRoutes.here, hongKong)
    }

    /// A player who opened Hong Kong in the build before keeps it, with
    /// Taiwan.
    func testAPlayerOfTheBuildBeforeKeepsBoth() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        var before = LauncherPreferences()
        before.hasLaunched = true
        before.airRoutesOpened = ["hongKong"]
        before.write(to: directory.appendingPathComponent(GameLauncher.preferencesFileName))
        let launcher = await launcher(in: directory)
        XCTAssertEqual(launcher.preferences.airRoutesOpened, ["taiwan", "hongKong"])
    }

    func testOnlyTheFirstMapReachedByFlightsNeedsConfirmation() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let routes = AirRoutes(cities: OverseasMaps.open)
        let hint = try XCTUnwrap(routes.firstMapHint(in: .traditionalChinese))
        for name in ["台灣", "香港", "九州・山口", "京阪神", "第一次玩建議從台灣或香港開始", "羅瓦涅米隨時可玩", "不占這次選擇"] {
            XCTAssertTrue(hint.contains(name), hint)
        }
        let englishHint = try XCTUnwrap(routes.firstMapHint(in: .english))
        XCTAssertTrue(englishHint.contains("Flights unlock the others"), englishHint)
        XCTAssertTrue(englishHint.contains("Taiwan or Hong Kong is a great place to start"), englishHint)
        XCTAssertTrue(englishHint.contains("doesn't count as your first choice"), englishHint)
        XCTAssertNil(AirRoutes(cities: [.rovaniemi]).firstMapHint(in: .english))
        for map in routes.maps { XCTAssertEqual(routes.firstMap(map.id), map) }

        let launcher = await launcher(in: directory, overseas: [.hongKong, .rovaniemi])
        XCTAssertNil(launcher.firstMapConfirmation(for: OverseasMap.rovaniemi.rawValue))
        XCTAssertNil(launcher.firstMapConfirmation(for: OverseasMap.kansai.rawValue), "not offered")
        XCTAssertEqual(launcher.firstMapConfirmation(for: taiwan), "要選台灣作為第一張實景地圖嗎？")
        XCTAssertEqual(launcher.firstMapConfirmation(for: hongKong), "要選香港作為第一張實景地圖嗎？")
        XCTAssertEqual(launcher.preferences.airRoutesOpened, [], "previewing a choice takes no map")
        launcher.isDemoMode = true
        XCTAssertNil(launcher.firstMapConfirmation(for: taiwan))
        launcher.isDemoMode = false
        launcher.startWholeTaiwan()
        _ = launcher.session?.kept()
        XCTAssertNil(launcher.airRoutes.firstMapHint(in: .traditionalChinese))
        XCTAssertNil(launcher.firstMapConfirmation(for: taiwan))
        XCTAssertNil(launcher.firstMapConfirmation(for: hongKong))
    }

    /// Decision 1782: Kansai and Kyushu/Yamaguchi warn new players on the first-map
    /// confirmation that their real lines cost more than default starting cash,
    /// while Taiwan and Hong Kong keep the concise confirmation.
    func testFirstMapConfirmationWarnsForHighStartCostRegions() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcherZH = await launcher(in: directory, overseas: OverseasMaps.open, language: .traditionalChinese)
        let launcherEN = await launcher(in: directory, overseas: OverseasMaps.open, language: .english)
        let launcherJA = await launcher(in: directory, overseas: OverseasMaps.open, language: .japanese)
        XCTAssertNil(launcherZH.firstMapConfirmation(for: OverseasMap.rovaniemi.rawValue))
        XCTAssertEqual(launcherZH.firstMapConfirmation(for: taiwan), "要選台灣作為第一張實景地圖嗎？")
        XCTAssertEqual(launcherZH.firstMapConfirmation(for: hongKong), "要選香港作為第一張實景地圖嗎？")

        for (id, regionZH, regionEN, regionJA) in [
            (OverseasMap.fukuoka.rawValue, "九州・山口", "Kyushu and Yamaguchi", "九州・山口"),
            (OverseasMap.kansai.rawValue, "日本・京阪神", "Japan · Kansai", "日本・京阪神"),
        ] {
            let zh = try XCTUnwrap(launcherZH.firstMapConfirmation(for: id))
            XCTAssertTrue(zh.contains(regionZH), zh)
            XCTAssertTrue(zh.contains("真實路線需要較高資金"), zh)
            XCTAssertTrue(zh.contains("羅瓦涅米"), zh)

            let en = try XCTUnwrap(launcherEN.firstMapConfirmation(for: id))
            XCTAssertTrue(en.contains(regionEN), en)
            XCTAssertTrue(en.contains("Real lines here cost more than starting cash"), en)
            XCTAssertTrue(en.contains("Rovaniemi"), en)

            let ja = try XCTUnwrap(launcherJA.firstMapConfirmation(for: id))
            XCTAssertTrue(ja.contains(regionJA), ja)
            XCTAssertTrue(ja.contains("実在路線は初期資金より高額"), ja)
            XCTAssertTrue(ja.contains("ロヴァニエミ"), ja)
        }
    }

    /// A new player chooses the first map: Hong Kong can be it. Taiwan is
    /// then closed, its whole map and its places, until Hong Kong's
    /// airport had its riders; the next launch still knows.
    func testANewPlayerCanBeginInHongKong() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = await launcher(in: directory)
        XCTAssertEqual(launcher.preferences.airRoutesOpened, [])
        XCTAssertTrue(launcher.airRoutes.canStart(taiwan) && launcher.airRoutes.canStart(hongKong))
        XCTAssertTrue(launcher.startOverseasMap(.hongKong), launcher.message?.text ?? "")
        XCTAssertEqual(launcher.preferences.airRoutesOpened, ["hongKong"])
        XCTAssertEqual(launcher.session?.airRoutes.here, hongKong)
        let first = try XCTUnwrap(launcher.session).kept()

        let again = await self.launcher(in: directory)
        defer { _ = again.session?.kept() }
        XCTAssertEqual(again.airRoutes.opened, [hongKong])
        again.startWholeTaiwan()
        XCTAssertNil(again.session)
        XCTAssertEqual(again.message?.text, "還沒開航。在香港的地圖上，收購一條飛台灣的航線，或讓一座飛台灣的機場一天有 500 人搭你的列車，就會開航。")
        again.startNewGame(at: try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)))
        XCTAssertNil(again.session)
        XCTAssertNil(again.openRealWorldGame(at: try XCTUnwrap(GeoAnchor(latitudeDegrees: 22.6273, longitudeDegrees: 120.3014))))
        XCTAssertNil(again.session)

        var world = first.world
        world.airports[0].yesterdayRiders = 640
        let session = GameSession(world: world, language: .traditionalChinese).kept()
        again.checkAirRoutes(of: session)
        XCTAssertEqual(again.preferences.airRoutesOpened, ["hongKong", "taiwan"])
        XCTAssertEqual(session.message?.text, "香港↔台灣開航了。回開始畫面按「新遊戲」→「實景地圖」，清單最上面就有「全台灣」。")
        again.startWholeTaiwan()
        XCTAssertEqual(again.session?.airRoutes.here, taiwan)
    }

    /// And Taiwan first closes Hong Kong, as before.
    func testANewPlayerWhoBeginsInTaiwan() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = await launcher(in: directory)
        defer { _ = launcher.session?.kept() }
        launcher.startWholeTaiwan()
        XCTAssertNotNil(launcher.session)
        XCTAssertEqual(launcher.preferences.airRoutesOpened, ["taiwan"])
        XCTAssertFalse(launcher.startOverseasMap(.hongKong))
    }

    /// A demo's trains are not the player's: its riders open nothing. The
    /// demo mode has every map open without remembering any.
    func testADemoOpensNothingAndTheDemoModeHasAllOpen() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = await launcher(in: directory)
        defer { _ = launcher.session?.kept() }
        launcher.rememberAirRoutes([taiwan])
        let demo = GameSession(world: try taiwanWorld("Kaohsiung International Airport", riders: 5_000), language: .english).kept()
        demo.news.isDemo = true
        launcher.checkAirRoutes(of: demo)
        XCTAssertEqual(launcher.preferences.airRoutesOpened, ["taiwan"])
        XCTAssertNil(launcher.preferences.airRouteBest)
        XCTAssertNil(demo.message)

        launcher.isDemoMode = true
        XCTAssertEqual(launcher.airRoutes.opened, [taiwan, hongKong])
        XCTAssertTrue(launcher.startOverseasMap(.hongKong), launcher.message?.text ?? "")
        XCTAssertEqual(launcher.preferences.airRoutesOpened, ["taiwan"])
        launcher.isDemoMode = false
        XCTAssertEqual(launcher.airRoutes.opened, [taiwan])
    }

    /// While the app reads no city (``OverseasMaps/open`` empty) nothing is
    /// offered: no game says anything of flights to open, whatever its
    /// airports carried, a game the launcher starts is told so, and
    /// Taiwan starts as it always did.
    func testNothingIsOfferedWhileNoCityIsRead() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = await launcher(in: directory, overseas: [])
        defer { _ = launcher.session?.kept() }
        XCTAssertEqual(launcher.airRoutes, AirRoutes())
        let session = GameSession(world: try taiwanWorld("Kaohsiung International Airport", riders: 5_000), language: .english).kept()
        launcher.checkAirRoutes(of: session)
        XCTAssertNil(session.message)
        XCTAssertEqual(launcher.preferences.airRoutesOpened, [])
        XCTAssertNil(session.world.airportDays().first { $0.airport.flies(to: .hongKong) }?.airRouteText(in: .english, routes: session.airRoutes))
        launcher.startWholeTaiwan()
        XCTAssertNotNil(launcher.session)
        XCTAssertEqual(launcher.preferences.airRoutesOpened, [])
    }

    /// A game the launcher starts knows what is offered, so its airports'
    /// rows show how far they are.
    func testAGameBegunKnowsWhatIsOffered() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = await launcher(in: directory)
        defer { _ = launcher.session?.kept() }
        launcher.startWholeTaiwan()
        XCTAssertEqual(launcher.session?.airRoutes, fromTaiwan)
    }

    /// Preferences written before the flights read as none opened, and
    /// the list is kept in the file.
    func testThePreferencesKeepTheOpenedMaps() throws {
        let before = try JSONEncoder().encode(LauncherPreferences())
        XCTAssertFalse(String(decoding: before, as: UTF8.self).contains("air"))
        XCTAssertNil(try JSONDecoder().decode(LauncherPreferences.self, from: before).airRoutesOpened)
        var preferences = LauncherPreferences()
        preferences.airRoutesOpened = ["hongKong", "taiwan"]
        preferences.airRouteBest = ["taiwan": 120]
        let read = try JSONDecoder().decode(LauncherPreferences.self, from: JSONEncoder().encode(preferences))
        XCTAssertEqual(read.airRoutesOpened, ["hongKong", "taiwan"])
        XCTAssertEqual(read.airRouteBest, ["taiwan": 120])
    }

    // MARK: - Hong Kong's own airport

    /// Hong Kong's map has Hong Kong International Airport, at the Airport
    /// Express's station; its flights to Taiwan carry what Taiwan's
    /// airports' flights to it do, and all of them are international.
    func testHongKongsMapHasItsAirport() throws {
        let world = try Self.hongKongBaseWorld()
        XCTAssertEqual(world.airports.map(\.name), ["香港國際機場"])
        let airport = try XCTUnwrap(world.airports.first)
        XCTAssertEqual(airport.dailyPassengers, 61_000_000 / 365)
        XCTAssertEqual(airport.dailyFlights, 394_730 / 365)
        XCTAssertEqual(airport.destinations.map(\.englishName), ["Taipei Taoyuan", "Kaohsiung", "Taichung", "Hualien", ""])
        XCTAssertTrue(airport.destinations.allSatisfy { !$0.isDomestic })
        XCTAssertEqual(airport.destinations.map(\.yearlyPassengers).reduce(0, +), 61_000_000)
        XCTAssertEqual(airport.destinations.map(\.yearlyFlights).reduce(0, +), 394_730)
        XCTAssertFalse(OverseasMap.allCases.contains { airport.flies(to: $0) })
        // Both ends of each route agree.
        for (key, name) in [("khh", "高雄"), ("rmq", "臺中"), ("hun", "花蓮")] {
            let place = try XCTUnwrap(AirportCatalog.places.first { $0.key == key })
            let there = try XCTUnwrap(AirportCatalog.destinations(of: place).first { $0.name == "香港" })
            let here = try XCTUnwrap(airport.destinations.first { $0.name == name })
            XCTAssertEqual(here.yearlyPassengers, there.yearlyPassengers, key)
            XCTAssertEqual(here.yearlyFlights, there.yearlyFlights, key)
        }
        // Taiwan's maps do not hold it, and a game of Hong Kong read back
        // keeps it.
        XCTAssertFalse(Self.taiwanBaseWorld().airports.contains { $0.name == "香港國際機場" })
        XCTAssertEqual(AirportCatalog.withAirports(world).airports, world.airports)
    }

    // MARK: - Decision 818: Rovaniemi

    /// Rovaniemi's row is open from the start, before and after the player
    /// chose a first map, and starting there remembers no first map, so
    /// Hong Kong is still opened by flights only.
    func testRovaniemiIsOfferedFromTheStart() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = await launcher(in: directory, overseas: [.hongKong, .rovaniemi])
        defer { _ = launcher.session?.kept() }
        XCTAssertEqual(launcher.overseasMapRows(in: .english), [
            OverseasMapRow(city: .hongKong, closed: nil),
            OverseasMapRow(city: .rovaniemi, closed: nil),
        ])
        XCTAssertTrue(launcher.startOverseasMap(.rovaniemi), launcher.message?.text ?? "")
        _ = launcher.session?.kept()
        XCTAssertEqual(launcher.preferences.airRoutesOpened ?? [], [])
        launcher.rememberAirRoutes([taiwan])
        let rows = launcher.overseasMapRows(in: .english)
        XCTAssertEqual(rows.map(\.city), [.hongKong, .rovaniemi])
        XCTAssertNotNil(rows[0].closed, "Hong Kong waits for its flights")
        XCTAssertNil(rows[1].closed)
        XCTAssertTrue(launcher.startOverseasMap(.rovaniemi), launcher.message?.text ?? "")
        _ = launcher.session?.kept()
        XCTAssertEqual(launcher.preferences.airRoutesOpened, [taiwan])
        XCTAssertFalse(launcher.startOverseasMap(.hongKong))
    }

    /// Without Rovaniemi's ground (its pack could not be read) it has no
    /// row and does not start; there are no rows at all while the
    /// real-world data is read.
    func testRovaniemiHasNoRowWithoutItsGround() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .english)
        XCTAssertEqual(launcher.overseasMapRows(in: .english), [])
        let data = Self.realWorldData(overseas: [.hongKong, .rovaniemi], missing: [.rovaniemi])
        await launcher.loadRealWorldData { data }.value
        XCTAssertEqual(launcher.overseasMapRows(in: .english), [OverseasMapRow(city: .hongKong, closed: nil)])
        XCTAssertFalse(launcher.startOverseasMap(.rovaniemi))
        XCTAssertNil(launcher.session)
    }

    // MARK: - Decision 858: a city whose map pack is not on the device

    /// The app's own copy of a city's `pack.json`, as the app people
    /// install carries it (without the pack's files).
    private nonisolated static func manifest(_ city: OverseasMap) -> Data? {
        try? HongKongRailwaysTests.pack(city)?.file("pack", "json")
    }

    /// A launcher whose real-world data was read with none of `missing`'s
    /// map packs on the device.
    private func launcher(in directory: URL, without missing: Set<OverseasMap>) async -> GameLauncher {
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        let data = Self.realWorldData(overseas: [.hongKong, .rovaniemi], missing: missing, withManifest: true)
        await launcher.loadRealWorldData { data }.value
        return launcher
    }

    /// Until a city's map pack is downloaded its row says so and starts
    /// nothing; its flights are as they would be with it, so the player's
    /// first map is still remembered; Taiwan's maps are as ever. Once the
    /// pack is in and the data read again, the row is open, with no
    /// restart.
    func testACityWithoutItsMapPackWaitsForItsDownload() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = await launcher(in: directory, without: [.hongKong, .rovaniemi])
        XCTAssertEqual(launcher.overseasGrounds.map(\.city), [])
        XCTAssertEqual(launcher.overseasAwaited.map(\.city), [.hongKong, .rovaniemi])
        XCTAssertNotNil(launcher.population, "Taiwan's data does not wait")
        XCTAssertFalse(launcher.realWorldIssues.contains { $0.file.hasPrefix("MapPacks/") }, "a pack still to come is not a broken file")
        XCTAssertEqual(launcher.airRoutes, AirRoutes(cities: [.hongKong]))

        let failed = launcher.overseasMapRows(in: .traditionalChinese) { _ in .failed("no network") }
        XCTAssertEqual(failed, [
            OverseasMapRow(city: .hongKong, closed: "香港的地圖下載失敗。點這裡再試一次。", waitsForDownload: true, asksForDownload: true),
            OverseasMapRow(city: .rovaniemi, closed: "羅瓦涅米的地圖下載失敗。點這裡再試一次。", waitsForDownload: true, asksForDownload: true),
        ])
        let coming = launcher.overseasMapRows(in: .english) { _ in .downloading }
        XCTAssertEqual(coming.map(\.closed), [
            "The map of Hong Kong is downloading. You can play here once it has.",
            "The map of Rovaniemi is downloading. You can play here once it has.",
        ])
        XCTAssertFalse(launcher.startOverseasMap(.rovaniemi))
        XCTAssertEqual(launcher.message?.text, OverseasMap.rovaniemi.notDownloadedText(.bundled, in: .traditionalChinese))
        XCTAssertNil(launcher.session)

        // A player whose first map was Taiwan: Hong Kong's row waits for
        // its flights first, as with the pack.
        launcher.rememberAirRoutes([taiwan])
        let rows = launcher.overseasMapRows(in: .traditionalChinese) { _ in .downloading }
        XCTAssertEqual(rows[0], OverseasMapRow(city: .hongKong, closed: launcher.airRoutes.howToOpen(hongKong, in: .traditionalChinese)))
        XCTAssertTrue(rows[1].waitsForDownload)

        // The packs arrive: the data is read again, the rows open.
        let reloaded = Self.realWorldData(overseas: [.hongKong, .rovaniemi], missing: [], withManifest: true)
        await launcher.reloadRealWorldData { reloaded }.value
        defer { _ = launcher.session?.kept() }
        XCTAssertFalse(launcher.isLoadingRealWorldData)
        XCTAssertEqual(launcher.overseasAwaited.map(\.city), [])
        XCTAssertEqual(launcher.overseasMapRows(in: .traditionalChinese).last, OverseasMapRow(city: .rovaniemi, closed: nil))
        XCTAssertTrue(launcher.startOverseasMap(.rovaniemi), launcher.message?.text ?? "")
    }

    /// A game saved on a city's map is not opened while that city's map
    /// pack is not on the device: it would be played on no ground, or
    /// Taiwan's. The save stays, and opens once the pack is in.
    func testASaveOnACityWithoutItsMapPackIsKeptAndNotOpened() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = await launcher(in: directory, without: [])
        XCTAssertTrue(first.startOverseasMap(.rovaniemi), first.message?.text ?? "")
        let world = try XCTUnwrap(first.session?.kept().world)
        first.returnToStart()

        let later = await launcher(in: directory, without: [.rovaniemi])
        defer { _ = later.session?.kept() }
        XCTAssertEqual(later.awaitedCity(of: world), .rovaniemi)
        XCTAssertNil(later.awaitedCity(of: Self.taiwanBaseWorld()))
        XCTAssertNil(later.population(for: world), "not Taiwan's people")
        XCTAssertNil(later.water(for: world))
        XCTAssertNil(later.heights(for: world))
        XCTAssertNotNil(later.population(for: Self.taiwanBaseWorld()))
        let saves = later.entries.filter { $0.kind == .autosave }.count
        XCTAssertGreaterThan(saves, 0)
        await later.continueGame()?.value
        XCTAssertNil(later.session)
        XCTAssertEqual(later.message?.kind, .failure)
        XCTAssertEqual(later.message?.text, OverseasMap.rovaniemi.notDownloadedText(.bundled, in: .traditionalChinese))
        XCTAssertEqual(later.entries.filter { $0.kind == .autosave }.count, saves, "the save is kept")

        let reloaded = Self.realWorldData(overseas: [.hongKong, .rovaniemi], missing: [], withManifest: true)
        await later.reloadRealWorldData { reloaded }.value
        await later.continueGame()?.value
        let session = try XCTUnwrap(later.session, later.message?.text ?? "").kept()
        XCTAssertNotNil(session.population)
        XCTAssertEqual(session.world.geoAnchor, world.geoAnchor)
    }

    // MARK: - Decision 1118: Japan's map pack comes only at the player's word

    /// The cities the app was asked to fetch (``MapPackDownloads/ask(_:)``).
    private final class Asked: @unchecked Sendable {
        private let lock = NSLock()
        private var held: [OverseasMap] = []
        var cities: [OverseasMap] { lock.withLock { held } }
        func add(_ city: OverseasMap) { lock.withLock { held.append(city) } }
    }

    /// Decision 1229: the optional prefecture parts the app was asked to fetch.
    private final class AskedParts: @unchecked Sendable {
        private let lock = NSLock()
        private var held: [MapPackPart] = []
        var list: [MapPackPart] { lock.withLock { held } }
        func add(_ part: MapPackPart) { lock.withLock { held.append(part) } }
        func clear() { lock.withLock { held.removeAll() } }
    }

    /// Stands in for the app's downloader: keeps what was asked for and
    /// says it is downloading, as the app does. Japan's pack begins as on
    /// a device that never had it.
    private func asked() -> Asked {
        let asked = Asked()
        MapPackDownloads.setAsker { city in
            asked.add(city)
            MapPackDownloads.note(city, .downloading)
        }
        MapPackDownloads.note(.fukuoka, .notAsked)
        addTeardownBlock {
            MapPackDownloads.setAsker(nil)
            MapPackDownloads.setPartAsker(nil)
            MapPackDownloads.forget(.fukuoka)
            MapPackDownloads.forget(.hongKong)
        }
        return asked
    }

    /// A launcher whose real-world data was read with Hong Kong's map pack
    /// on the device and Japan's there only when `japan`.
    private func launcher(in directory: URL, japan: Bool) async -> GameLauncher {
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        let data = Self.realWorldData(overseas: [.hongKong, .fukuoka], missing: japan ? [] : [.fukuoka], withManifest: true)
        await launcher.loadRealWorldData { data }.value
        return launcher
    }

    func testFailedPrefetchCanBeRetriedFromThePickerUnlessFlightsAreClosed() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = await launcher(in: directory, without: [.hongKong, .rovaniemi])
        let asked = asked()
        defer { MapPackDownloads.forget(.rovaniemi) }
        MapPackDownloads.note(.hongKong, .failed("offline"))
        MapPackDownloads.note(.rovaniemi, .refused(.noManifest))
        for row in launcher.overseasMapRows(in: .english) {
            XCTAssertTrue(row.asksForDownload)
            XCTAssertTrue(try XCTUnwrap(row.closed).contains("Tap here to try again"))
            XCTAssertTrue(launcher.askForMapPack(of: row.city))
            XCTAssertFalse(launcher.askForMapPack(of: row.city))
        }
        XCTAssertEqual(asked.cities, [.hongKong, .rovaniemi])
        XCTAssertTrue(launcher.airRoutes.opened.isEmpty)
        XCTAssertTrue(launcher.overseasMapRows(in: .english).allSatisfy { !$0.asksForDownload })
        launcher.rememberAirRoutes([taiwan])
        MapPackDownloads.note(.hongKong, .failed("offline"))
        let locked = try XCTUnwrap(launcher.overseasMapRows(in: .english).first)
        XCTAssertFalse(locked.asksForDownload)
        XCTAssertEqual(locked.closed, launcher.airRoutes.howToOpen(hongKong, in: .english))
        XCTAssertFalse(launcher.askForMapPack(of: .hongKong))
    }

    /// Japan's map is not downloaded with the app: its row in the map
    /// picker says so and a tap on it asks for the pack, once; from then
    /// on it says how far the download is, and opens when it is read.
    func testJapansRowAsksForItsMapPackWhenTapped() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let asked = asked()
        let launcher = await launcher(in: directory, japan: false)
        XCTAssertEqual(launcher.overseasAwaited.map(\.city), [.fukuoka])
        XCTAssertEqual(asked.cities, [], "reading the data asks for nothing")

        let japan = { try XCTUnwrap(launcher.overseasMapRows(in: .traditionalChinese).first { $0.city == .fukuoka }) }
        XCTAssertEqual(try japan(), OverseasMapRow(
            city: .fukuoka, closed: "日本・九州的地圖還沒下載。點這裡開始下載。", waitsForDownload: true, asksForDownload: true
        ))
        let hongKong = try XCTUnwrap(launcher.overseasMapRows(in: .traditionalChinese).first { $0.city == .hongKong })
        XCTAssertEqual(hongKong, OverseasMapRow(city: .hongKong, closed: nil), "a map that is here is as ever")
        XCTAssertFalse(launcher.askForMapPack(of: .hongKong))

        XCTAssertTrue(launcher.askForMapPack(of: .fukuoka))
        XCTAssertEqual(asked.cities, [.fukuoka])
        XCTAssertEqual(try japan(), OverseasMapRow(city: .fukuoka, closed: "日本・九州的地圖下載中，下載完就可以玩。", waitsForDownload: true))
        MapPackDownloads.noteProgress(.fukuoka, 0.425)
        XCTAssertEqual(try japan().closed, "日本・九州的地圖下載中（42%），下載完就可以玩。")
        XCTAssertFalse(launcher.askForMapPack(of: .fukuoka), "not asked for twice")
        XCTAssertFalse(launcher.startOverseasMap(.fukuoka))
        XCTAssertEqual(launcher.message?.text, "日本・九州的地圖下載中（42%），下載完就可以玩。")
        XCTAssertEqual(asked.cities, [.fukuoka])

        // No network: the row says so, and a tap tries again at once.
        MapPackDownloads.note(.fukuoka, .failed("offline"))
        XCTAssertEqual(try japan(), OverseasMapRow(
            city: .fukuoka, closed: "日本・九州的地圖下載失敗。點這裡再試一次。", waitsForDownload: true, asksForDownload: true
        ))
        XCTAssertTrue(launcher.askForMapPack(of: .fukuoka))
        XCTAssertEqual(asked.cities, [.fukuoka, .fukuoka])

        // One the player removed is fetched again only in the settings.
        MapPackDownloads.note(.fukuoka, .removed)
        XCTAssertFalse(try japan().asksForDownload)
        XCTAssertFalse(launcher.askForMapPack(of: .fukuoka))
    }

    /// Picking Japan for a new game while its pack is not on the device
    /// asks for it and starts nothing; a player whose flights to Japan
    /// have not opened asks for nothing.
    func testStartingOnJapanWithoutItsMapPackAsksForIt() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let asked = asked()
        let launcher = await launcher(in: directory, japan: false)
        XCTAssertFalse(launcher.startOverseasMap(.fukuoka))
        XCTAssertNil(launcher.session)
        XCTAssertEqual(asked.cities, [.fukuoka])
        XCTAssertEqual(launcher.message?.text, "日本・九州的地圖下載中，下載完就可以玩。")
        XCTAssertEqual(launcher.preferences.airRoutesOpened ?? [], [], "no map is taken as the first before it starts")

        MapPackDownloads.note(.fukuoka, .notAsked)
        launcher.rememberAirRoutes([taiwan])
        XCTAssertFalse(launcher.startOverseasMap(.fukuoka))
        XCTAssertFalse(launcher.askForMapPack(of: .fukuoka))
        XCTAssertEqual(asked.cities, [.fukuoka], "a closed map's pack is not asked for")
        XCTAssertEqual(
            launcher.overseasMapRows(in: .traditionalChinese).first { $0.city == .fukuoka }?.closed,
            launcher.airRoutes.howToOpen(OverseasMap.fukuoka.rawValue, in: .traditionalChinese)
        )
    }

    /// The flights to Japan opening asks for its map pack, so it is there
    /// when the player flies; Hong Kong's, which is on the device, is not
    /// asked for.
    func testTheFlightsOpeningAsksForJapansMapPack() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        var before = LauncherPreferences()
        before.hasLaunched = true
        before.write(to: directory.appendingPathComponent(GameLauncher.preferencesFileName))
        let asked = asked()
        MapPackDownloads.note(.hongKong, .downloaded)
        let launcher = await launcher(in: directory, japan: false)
        XCTAssertEqual(launcher.preferences.airRoutesOpened, ["taiwan"])

        let short = GameSession(world: try taiwanWorld("Kaohsiung International Airport", riders: 499), language: .traditionalChinese).kept()
        launcher.checkAirRoutes(of: short)
        XCTAssertEqual(asked.cities, [])

        let session = GameSession(world: try taiwanWorld("Kaohsiung International Airport", riders: 500), language: .traditionalChinese).kept()
        launcher.checkAirRoutes(of: session)
        XCTAssertEqual(Set(launcher.preferences.airRoutesOpened ?? []), ["taiwan", "hongKong", "fukuoka"])
        XCTAssertEqual(asked.cities, [.fukuoka])
        XCTAssertEqual(MapPackDownloads.status(.fukuoka), .downloading)
        // The next midnight asks for nothing more.
        launcher.checkAirRoutes(of: session)
        XCTAssertEqual(asked.cities, [.fukuoka])
    }

    /// A save on Japan's map opened while its pack is not on the device
    /// (the player removed the app and put it back, or changed device) is
    /// kept and not opened, and the pack is asked for; once it is read,
    /// the save opens.
    func testASaveOnJapanWithoutItsMapPackAsksForIt() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = await launcher(in: directory, japan: true)
        XCTAssertTrue(first.startOverseasMap(.fukuoka), first.message?.text ?? "")
        let world = try XCTUnwrap(first.session?.kept().world)
        first.returnToStart()

        let asked = asked()
        let later = await launcher(in: directory, japan: false)
        defer { _ = later.session?.kept() }
        XCTAssertEqual(later.awaitedCity(of: world), .fukuoka)
        let saves = later.entries.filter { $0.kind == .autosave }.count
        XCTAssertGreaterThan(saves, 0)
        await later.continueGame()?.value
        XCTAssertNil(later.session)
        XCTAssertEqual(asked.cities, [.fukuoka])
        XCTAssertEqual(later.message?.kind, .failure)
        XCTAssertEqual(later.message?.text, "日本・九州的地圖下載中，下載完就可以玩。")
        XCTAssertEqual(later.entries.filter { $0.kind == .autosave }.count, saves, "the save is kept")

        let reloaded = Self.realWorldData(overseas: [.hongKong, .fukuoka], missing: [], withManifest: true)
        await later.reloadRealWorldData { reloaded }.value
        await later.continueGame()?.value
        let session = try XCTUnwrap(later.session, later.message?.text ?? "").kept()
        XCTAssertEqual(session.world.geoAnchor, world.geoAnchor)
        XCTAssertEqual(asked.cities, [.fukuoka])
    }

    /// MAP-PACK-99: the first launch after an update of the app, with a
    /// save on Japan's map: the pack on the device is the earlier
    /// version, so the save is not opened and the start screen says the
    /// map is downloading. What it says follows the download (0.6.0 (161)
    /// went on saying 99% until the app was opened again), and once the
    /// pack is read it says the map can be played, in the same launch.
    func testTheMessageOfJapansDownloadFollowsItAfterAnUpdate() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = await launcher(in: directory, japan: true)
        XCTAssertTrue(first.startOverseasMap(.fukuoka), first.message?.text ?? "")
        _ = first.session?.kept()
        first.returnToStart()

        _ = asked()
        let later = await launcher(in: directory, japan: false)
        defer { _ = later.session?.kept() }
        // The app at launch: the earlier version is not taken, the pack is
        // fetched, and what is on the device counts as all come.
        MapPackDownloads.note(.fukuoka, .downloading)
        MapPackDownloads.noteProgress(.fukuoka, 1)
        await later.continueGame()?.value
        XCTAssertNil(later.session)
        XCTAssertEqual(later.message?.text, "日本・九州的地圖下載中（99%），下載完就可以玩。")

        // The new version's download begins, and moves.
        MapPackDownloads.restartProgress(.fukuoka)
        later.refreshMapPackMessage()
        XCTAssertEqual(later.message?.text, "日本・九州的地圖下載中，下載完就可以玩。")
        MapPackDownloads.noteProgress(.fukuoka, 0.305)
        later.refreshMapPackMessage()
        XCTAssertEqual(later.message, StatusMessage(kind: .failure, text: "日本・九州的地圖下載中（30%），下載完就可以玩。"))

        // It is taken, and read without the app being opened again.
        MapPackDownloads.note(.fukuoka, .downloaded)
        later.refreshMapPackMessage()
        XCTAssertEqual(later.message?.text, "日本・九州的地圖下載中，下載完就可以玩。", "not read yet")
        let reloaded = Self.realWorldData(overseas: [.hongKong, .fukuoka], missing: [], withManifest: true)
        await later.reloadRealWorldData { reloaded }.value
        XCTAssertEqual(later.message, StatusMessage(kind: .success, text: "日本・九州的地圖下載好了，現在可以玩。"))
        await later.continueGame()?.value
        XCTAssertNotNil(later.session, later.message?.text ?? "")
    }

    /// MAP-PACK-99: a message that is no longer the download's is left as
    /// it is, and the download's is said in Japanese and English too.
    func testAnotherMessageIsNotTakenForTheDownloads() async throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = asked()
        let launcher = await launcher(in: directory, japan: false)
        XCTAssertFalse(launcher.startOverseasMap(.fukuoka))
        XCTAssertEqual(launcher.message?.text, "日本・九州的地圖下載中，下載完就可以玩。")
        launcher.message = StatusMessage(kind: .failure, text: "別的事")
        MapPackDownloads.noteProgress(.fukuoka, 0.5)
        launcher.refreshMapPackMessage()
        XCTAssertEqual(launcher.message?.text, "別的事")
        launcher.message = StatusMessage(kind: .failure, text: "日本・九州的地圖下載中，下載完就可以玩。")
        launcher.refreshMapPackMessage()
        XCTAssertEqual(launcher.message?.text, "日本・九州的地圖下載中，下載完就可以玩。", "forgotten once another message stood")

        XCTAssertEqual(OverseasMap.fukuoka.downloadedText(in: .english), "The map of Japan · Kyushu has downloaded. You can play here now.")
        XCTAssertEqual(OverseasMap.fukuoka.downloadedText(in: .japanese), "日本・九州の地図のダウンロードが完了しました。ここで遊べます。")
    }

    // MARK: - Decision 1229: per-prefecture lookup and on-demand triggers

    /// Compact inland prefecture regions map each of Japan's 8 start places
    /// 1-to-1 with zero false-positive downloads on Fukuoka start, detect
    /// prefectures needed by saved games, and trigger background part requests
    /// on start, save open, and land expansion.
    func testJapansOptionalPrefecturePartLookupAndOnDemandTriggers() async throws {
        // 1. Exact start-index -> optional part mapping matching fukuoka/pack.json.
        XCTAssertNil(OverseasMap.fukuoka.partFolder(forStartIndex: 0))
        XCTAssertEqual(OverseasMap.fukuoka.partFolder(forStartIndex: 1), "fukuoka-saga")
        XCTAssertEqual(OverseasMap.fukuoka.partFolder(forStartIndex: 2), "fukuoka-kumamoto")
        XCTAssertEqual(OverseasMap.fukuoka.partFolder(forStartIndex: 3), "fukuoka-nagasaki")
        XCTAssertEqual(OverseasMap.fukuoka.partFolder(forStartIndex: 4), "fukuoka-kagoshima")
        XCTAssertEqual(OverseasMap.fukuoka.partFolder(forStartIndex: 5), "fukuoka-yamaguchi")
        XCTAssertEqual(OverseasMap.fukuoka.partFolder(forStartIndex: 6), "fukuoka-oita")
        XCTAssertEqual(OverseasMap.fukuoka.partFolder(forStartIndex: 7), "fukuoka-miyazaki")
        XCTAssertNil(OverseasMap.fukuoka.partFolder(forStartIndex: 8))
        XCTAssertNil(OverseasMap.hongKong.partFolder(forStartIndex: 1))

        // 2. Start-tile geographic region intersections match 1-to-1 with zero false positives.
        let ground = try Self.ground(.fukuoka)
        let fullFrame = RealWorldFrame(anchor: ground.anchor, bounds: ground.bounds)
        let expectedByStart: [Int: Set<String>] = [
            0: [],
            1: ["fukuoka-saga"],
            2: ["fukuoka-kumamoto"],
            3: ["fukuoka-nagasaki"],
            4: ["fukuoka-kagoshima"],
            5: ["fukuoka-yamaguchi"],
            6: ["fukuoka-oita"],
            7: ["fukuoka-miyazaki"],
        ]
        for (start, expected) in expectedByStart {
            let tiles = ground.layout.startTiles(at: start)
            XCTAssertEqual(
                OverseasMap.fukuoka.partFolders(intersecting: tiles, in: fullFrame, bounds: ground.bounds),
                expected,
                "start index \(start)"
            )
        }

        // 3. `partFolders(neededBy:ground:)` for normal starts and whole-map saves.
        let fukuokaWorld = GameWorld.newOverseasGame(ground, wholeMap: false, start: 0)
        XCTAssertEqual(OverseasMap.fukuoka.partFolders(neededBy: fukuokaWorld, ground: ground), [])
        let kumamotoWorld = GameWorld.newOverseasGame(ground, wholeMap: false, start: 2)
        XCTAssertEqual(OverseasMap.fukuoka.partFolders(neededBy: kumamotoWorld, ground: ground), ["fukuoka-kumamoto"])
        var wholeJapan = GameWorld.newOverseasGame(ground, wholeMap: true)
        XCTAssertEqual(OverseasMap.fukuoka.partFolders(neededBy: wholeJapan, ground: ground), [])
        let frame = try XCTUnwrap(RealWorldFrame(world: wholeJapan))
        let kagoshimaPt = frame.worldPosition(latitude: 31.584, longitude: 130.541)
        _ = try wholeJapan.buildStation(
            named: "鹿兒島中央",
            at: PlanPoint(x: Int64(kagoshimaPt.x.rounded()), y: Int64(kagoshimaPt.y.rounded()))
        )
        XCTAssertEqual(OverseasMap.fukuoka.partFolders(neededBy: wholeJapan, ground: ground), ["fukuoka-kagoshima"])

        // 4. Launcher triggers on start, save open, and land expansion.
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let askedParts = AskedParts()
        for part in OverseasMap.fukuoka.parts {
            MapPackDownloads.note(part, .notAsked)
        }
        MapPackDownloads.setPartAsker { part in
            askedParts.add(part)
            MapPackDownloads.note(part, .downloading)
        }
        addTeardownBlock {
            MapPackDownloads.setPartAsker(nil)
            MapPackDownloads.forget(.fukuoka)
            for folder in OverseasMap.fukuoka.partFolders {
                MapPackChoices.setPart(folder, removed: false)
            }
        }

        let launcher = await launcher(in: directory, japan: true)
        defer { _ = launcher.session?.kept() }
        launcher.newGameOptions.funds = .unlimited
        // Starting in Fukuoka (base) asks ZERO optional prefectures.
        XCTAssertTrue(launcher.startOverseasMap(.fukuoka, start: 0), launcher.message?.text ?? "")
        XCTAssertEqual(askedParts.list, [])

        // Buying an adjacent tile south into Saga asks ONLY `fukuoka-saga`.
        let fukuokaSession = try XCTUnwrap(launcher.session).kept()
        // New games start in management mode where buying a 5th tile requires
        // daily ridership; switch to free mode to exercise tile purchase directly.
        fukuokaSession.world.setEconomyMode(.free)
        let fukuokaFrame = try XCTUnwrap(RealWorldFrame(world: fukuokaSession.world))
        let sagaTile = try XCTUnwrap(
            fukuokaSession.world.mapTilesForSale().first { tile in
                OverseasMap.fukuoka.partFolders(intersecting: [tile], in: fukuokaFrame, bounds: fukuokaSession.world.bounds) == ["fukuoka-saga"]
            },
            "expected a for-sale tile south of Fukuoka intersecting Saga"
        )
        fukuokaSession.startChoosingMapTile()
        let area = fukuokaSession.world.mapArea(of: sagaTile)
        XCTAssertTrue(fukuokaSession.tapMapExpansion(at: PlanPoint(x: (area.minX + area.maxX) / 2, y: (area.minY + area.maxY) / 2)))
        XCTAssertTrue(fukuokaSession.buyChosenMapTile(), fukuokaSession.message?.text ?? "")
        _ = fukuokaSession.kept()
        XCTAssertEqual(askedParts.list, [MapPackPart(city: .fukuoka, folder: "fukuoka-saga")])

        // Starting in Kumamoto starts immediately and asks ONLY `fukuoka-kumamoto`.
        askedParts.clear()
        XCTAssertTrue(launcher.startOverseasMap(.fukuoka, start: 2), launcher.message?.text ?? "")
        _ = launcher.session?.kept()
        XCTAssertEqual(askedParts.list, [MapPackPart(city: .fukuoka, folder: "fukuoka-kumamoto")])
        launcher.returnToStart()

        // Reopening the Kumamoto save opens immediately (non-blocking) and requests Kumamoto when `.notAsked`.
        askedParts.clear()
        MapPackDownloads.note(MapPackPart(city: .fukuoka, folder: "fukuoka-kumamoto"), .notAsked)
        await launcher.continueGame()?.value
        XCTAssertNotNil(launcher.session)
        _ = launcher.session?.kept()
        XCTAssertEqual(askedParts.list, [MapPackPart(city: .fukuoka, folder: "fukuoka-kumamoto")])
        launcher.returnToStart()

        // If the player explicitly removed Kumamoto, reopening the save does NOT re-ask it.
        askedParts.clear()
        MapPackDownloads.note(MapPackPart(city: .fukuoka, folder: "fukuoka-kumamoto"), .removed)
        await launcher.continueGame()?.value
        XCTAssertNotNil(launcher.session)
        _ = launcher.session?.kept()
        XCTAssertEqual(askedParts.list, [])
    }
}
