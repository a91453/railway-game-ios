import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2013: the New Year's fireworks over the 3D map's night: when
/// they go up, where, what of, and how few at the most.
final class Map3DNewYearFireworksTests: XCTestCase {
    private typealias Fireworks = Map3DNewYearFireworks
    private let taipei = WinterEvent.calendar(in: TimeZone(identifier: "Asia/Taipei")!)

    private func date(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0, _ second: Int = 0) -> Date {
        taipei.date(from: DateComponents(year: month == 12 || month == 11 ? 2026 : 2027, month: month, day: day, hour: hour, minute: minute, second: second))!
    }

    private func site(_ name: String) throws -> Fireworks.Site { try XCTUnwrap(Fireworks.sites.first { $0.name == name }) }

    /// One place at the scene's middle, on ground 10 m high.
    private func stars(_ name: String, at date: Date, game: Int64? = nil, switchedOn: Bool = true, still: Bool = false, night: Float = 1,
                       light: Bool = false, eye: Map3DPoint = Map3DPoint(0, 200, 1_500)) throws -> [Fireworks.Star] {
        let place = Fireworks.Place(site: try site(name), x: 0, z: 0)
        return Fireworks.stars(at: date, gameSecond: game, switchedOn: switchedOn, still: still, night: night, light: light, eye: eye,
                               places: { [place] }, calendar: taipei) { _, _ in 10 }
    }

    /// The most stars in the air at once in the `seconds` from `date`.
    private func most(_ frame: (Date) throws -> [Fireworks.Star], from date: Date, for seconds: Double = 60) rethrows -> Int {
        try stride(from: 0, through: seconds, by: 0.25).map { try frame(date.addingTimeInterval($0)).count }.max() ?? 0
    }

    // MARK: - When

    func testTheShowIsNewYearsEveAndDayWithAFewTheDaysRound() {
        func mode(_ date: Date) -> Fireworks.Mode? { Fireworks.mode(at: date, calendar: taipei) }
        XCTAssertNil(mode(date(12, 25, 23, 59, 59)))
        XCTAssertEqual(mode(date(12, 26, 0)), .nowAndThen)
        XCTAssertEqual(mode(date(12, 31, 17, 59, 59)), .nowAndThen)
        XCTAssertEqual(mode(date(12, 31, 18)), .show)
        XCTAssertEqual(mode(date(1, 1, 0)), .show)
        XCTAssertEqual(mode(date(1, 1, 23, 59, 59)), .show)
        XCTAssertEqual(mode(date(1, 2, 0)), .nowAndThen)
        XCTAssertEqual(mode(date(1, 6, 23, 59, 59)), .nowAndThen)
        XCTAssertNil(mode(date(1, 7, 0)))
        XCTAssertNil(mode(date(6, 15, 21)))
        XCTAssertNil(mode(date(11, 30, 21)))
        // The settings' "Festive decorations" off.
        XCTAssertNil(Fireworks.mode(at: date(12, 31, 21), switchedOn: false, calendar: taipei))
    }

    func testTheGamesOwnNewYearsNightIsAShowWhileTheWinterEventIsOn() {
        func second(_ month: Int, _ day: Int, _ hour: Int, year: Int64) -> Int64 {
            GameCalendar.day(year: year, month: month, day: day) * GameTime.secondsPerDay + Int64(hour) * 3_600
        }
        let real = date(12, 10, 15)
        func mode(_ game: Int64, at date: Date? = nil) -> Fireworks.Mode? { Fireworks.mode(at: date ?? real, gameSecond: game, calendar: taipei) }
        for year in [Int64(0), 1, 2, 30] {
            XCTAssertNil(mode(second(12, 31, 20, year: year) - 1))
            XCTAssertEqual(mode(second(12, 31, 20, year: year)), .show)
            XCTAssertEqual(mode(second(1, 1, 2, year: year + 1) - 1), .show)
            XCTAssertNil(mode(second(1, 1, 2, year: year + 1)))
        }
        // Not outside the event, nor with the decorations off.
        XCTAssertNil(mode(second(12, 31, 22, year: 0), at: date(6, 15, 21)))
        XCTAssertNil(Fireworks.mode(at: real, gameSecond: second(12, 31, 22, year: 0), switchedOn: false, calendar: taipei))
    }

    func testNoneByDayWithReduceMotionOrWithTheDecorationsOff() throws {
        let eve = date(12, 31, 21)
        XCTAssertGreaterThan(try most({ try stars("kobe-port", at: $0) }, from: eve), 50)
        XCTAssertEqual(try most({ try stars("kobe-port", at: $0, still: true) }, from: eve), 0)
        XCTAssertEqual(try most({ try stars("kobe-port", at: $0, switchedOn: false) }, from: eve), 0)
        XCTAssertEqual(try most({ try stars("kobe-port", at: $0) }, from: date(12, 20, 21)), 0)
        // The light the map is drawn in decides, not the clock: noon has
        // none, and the photo mode's night at noon has them.
        let noon = Map3DLighting(minute: 12 * 60), night = Map3DLighting(minute: 22 * 60)
        XCTAssertEqual(try most({ try stars("kobe-port", at: $0, night: noon.night) }, from: date(1, 1, 12)), 0)
        XCTAssertGreaterThan(try most({ try stars("kobe-port", at: $0, night: night.night) }, from: date(1, 1, 12)), 50)
        // Nor the polar night's pale noon; dimmer at dusk.
        XCTAssertEqual(Fireworks.darkness(Map3DLighting.polarNoon.night), 0)
        XCTAssertGreaterThan(Fireworks.darkness(0.5), 0)
        XCTAssertLessThan(Fireworks.darkness(0.5), 1)
        XCTAssertEqual(Fireworks.darkness(night.night), 1)
    }

    func testSalvosComeInTurnAndOneIsOverBeforeTheNext() {
        for (mode, apart, flowers) in [(Fireworks.Mode.show, 8.0...12.0, 2...4), (.nowAndThen, 45.0...60.0, 1...2)] {
            for site in Fireworks.sites {
                var counts: Set<Int> = []
                for number in 80_000_000..<80_000_060 {
                    let begins = Fireworks.begins(number, of: site.salvo, mode), next = Fireworks.begins(number + 1, of: site.salvo, mode)
                    XCTAssertTrue(apart.contains(next - begins), "\(site.name): \(next - begins)")
                    XCTAssertEqual(Fireworks.salvo(of: site.salvo, mode, at: begins).number, number)
                    XCTAssertEqual(Fireworks.salvo(of: site.salvo, mode, at: next - 0.001).number, number)
                    let shells = Fireworks.shells(at: site, mode, number: number)
                    counts.insert(shells.count)
                    XCTAssertTrue(flowers.contains(shells.count))
                    XCTAssertLessThan(shells.map(\.ends).max() ?? 0, next - begins)
                    for shell in shells where shell.flower != .towerCascade { XCTAssertTrue((0.9...1.2).contains(shell.climbs)) }
                }
                XCTAssertEqual(counts, Set(flowers), site.name)
            }
        }
        // Paired venues share a salvo (Victoria Harbour barges, Sun Moon Lake
        // piers); every distinct show starts at its own time.
        let harbourSalvos = Set(Fireworks.sites.filter { $0.name.hasPrefix("victoria-harbour-") }.map(\.salvo))
        XCTAssertEqual(harbourSalvos, ["victoria-harbour"])
        let sunMoonSalvos = Set(Fireworks.sites.filter { $0.name.hasPrefix("sun-moon-lake-") }.map(\.salvo))
        XCTAssertEqual(sunMoonSalvos, ["sun-moon-lake"])
        XCTAssertEqual(Set(Fireworks.sites.filter { $0.area == .hongKong }.map(\.salvo)), ["victoria-harbour", "lantau-pennys-bay"])
        let first = Set(Fireworks.sites.map(\.salvo)).map { Fireworks.begins(80_000_000, of: $0, .show) }
        XCTAssertEqual(Set(first).count, first.count)
    }

    func testTheSameMomentAlwaysLooksTheSame() throws {
        let moment = date(12, 31, 23, 59, 58)
        for second in stride(from: 0.0, to: 12, by: 0.7) {
            let at = moment.addingTimeInterval(second)
            XCTAssertEqual(try stars("taipei-101", at: at), try stars("taipei-101", at: at))
        }
        // Another salvo, or another place, is not the same one again.
        let kobe = try site("kobe-port"), osaka = try site("osaka-tempozan")
        XCTAssertNotEqual(Fireworks.shells(at: kobe, .show, number: 7).map(\.seed), Fireworks.shells(at: kobe, .show, number: 8).map(\.seed))
        XCTAssertNotEqual(Fireworks.shells(at: kobe, .show, number: 7).map(\.seed), Fireworks.shells(at: osaka, .show, number: 7).map(\.seed))
        // Every flower comes up.
        XCTAssertEqual(Set((0..<60).flatMap { Fireworks.shells(at: kobe, .show, number: $0).map(\.flower) }), [.peony, .willow, .ring])
    }

    // MARK: - Where

    /// Each map's box in degrees, as its pack's `pack.json` says
    /// (``WholeTaiwan``'s for Taiwan).
    private func extent(of area: Fireworks.Area) throws -> MapPack.Extent {
        let pack: String
        switch area {
        case .taiwan: return MapPack.Extent(north: WholeTaiwan.north, south: WholeTaiwan.south, west: WholeTaiwan.west, east: WholeTaiwan.east)
        case .hongKong: pack = "hongkong"
        case .kansai: pack = "kansai"
        case .kyushu: pack = "fukuoka"
        case .rovaniemi: pack = "rovaniemi"
        }
        struct Pack: Decodable { let extent: MapPack.Extent }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try JSONDecoder().decode(Pack.self, from: Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/MapPacks/\(pack)/pack.json"))).extent
    }

    func testEveryPlaceIsOnItsMap() throws {
        XCTAssertEqual(Set(Fireworks.sites.map(\.area)), Set(Fireworks.Area.allCases))
        XCTAssertEqual(Set(Fireworks.sites.map(\.name)).count, Fireworks.sites.count)
        for site in Fireworks.sites {
            let box = try extent(of: site.area)
            XCTAssertTrue((box.south...box.north).contains(site.latitude), site.name)
            XCTAssertTrue((box.west...box.east).contains(site.longitude), site.name)
        }
    }

    func testAMapHasItsOwnPlacesAndABlankOneNone() throws {
        func world(_ latitude: Double, _ longitude: Double) throws -> GameWorld {
            GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)))
        }
        let taipei = try world(25.0478, 121.5170)
        let places = Fireworks.places(in: taipei, origin: (0, 0))
        XCTAssertEqual(places.map(\.site.name), ["taipei-101", "dadaocheng"])
        // In the scene's metres from its origin: some 4.8 km east and
        // 1.5 km south of Taipei Main Station, the map's middle.
        let frame = try XCTUnwrap(RealWorldFrame(world: taipei))
        let there = try XCTUnwrap(Fireworks.places(in: taipei, origin: (frame.middleX, frame.middleY)).first)
        XCTAssertEqual(there.x, 4_785, accuracy: 60)
        XCTAssertEqual(there.z, 1_535, accuracy: 60)
        XCTAssertEqual(Fireworks.places(in: try world(22.2988, 114.1722), origin: (0, 0)).map(\.site.area), [.hongKong, .hongKong])
        XCTAssertEqual(Fireworks.places(in: try world(66.4985, 25.7124), origin: (0, 0)).map(\.site.area), [.rovaniemi, .rovaniemi])
        let kaohsiung = Set(Fireworks.places(in: try world(22.6394, 120.3026), origin: (0, 0)).map(\.site.name))
        XCTAssertTrue(kaohsiung.isSuperset(of: ["kaohsiung-harbour", "kaohsiung-dream-mall"]))
        XCTAssertEqual(Fireworks.places(in: DemoWorld.make(in: .english), origin: (0, 0)), [])
    }

    func testTheyBurstAtSafeHeightsAndNeverComeDownToTheGround() throws {
        for site in Fireworks.sites where !site.isTower {
            for number in 0..<60 {
                for shell in Fireworks.shells(at: site, .show, number: number) {
                    XCTAssertTrue((120...260).contains(shell.height), "\(site.name): \(shell.height)")
                    XCTAssertLessThanOrEqual(Map3DPoint(shell.east, 0, shell.south).length, 90.01)
                }
            }
        }
        // Once burst no star is under 15 m over the ground (10 m here).
        for second in stride(from: 0.0, to: 240, by: 0.2) {
            for star in try stars("nagasaki-harbour", at: date(12, 31, 22).addingTimeInterval(second)) where star.along.x != 0 {
                XCTAssertGreaterThan(star.position.y, 25)
            }
        }
    }

    func testTaipei101sComeOutOfTheTowerInTiersAndAboveIt() throws {
        XCTAssertEqual(Fireworks.towerHeights.max(), 460)
        XCTAssertEqual(Fireworks.towerHeights.min(), 180)
        let tower = try site("taipei-101")
        for number in 0..<60 {
            let shells = Fireworks.shells(at: tower, .show, number: number)
            XCTAssertEqual(shells.filter { $0.flower == .towerCascade }.count, 1)
            for shell in shells.dropFirst() { XCTAssertTrue((460...510).contains(shell.height)) }
            // Each tier starts on the tower's side at its own height, thrown
            // outwards, the highest first.
            let cascade = shells[0]
            var tiers: [Float: Double] = [:]
            for star in 0..<cascade.flower.stars {
                let way = Fireworks.way(of: star, in: cascade)
                tiers[cascade.height + way.from.y] = way.waits
                XCTAssertEqual(Map3DPoint(way.from.x, 0, way.from.z).length, Fireworks.towerSide, accuracy: 0.01)
                XCTAssertGreaterThan(way.from.x * way.out.x + way.from.z * way.out.z, 0)
            }
            XCTAssertEqual(tiers.keys.sorted(by: >), Fireworks.towerHeights)
            XCTAssertEqual(tiers.sorted { $0.key > $1.key }.map(\.value), tiers.values.sorted())
        }
    }

    // MARK: - Midnight (decision 2419)

    /// 23:59:45 as any evening, 23:59:55 an empty sky, 00:00:15 the finale,
    /// 00:01:30 as any evening again, at every place.
    func testAHushBeforeMidnightThenTheFinaleThenAsBefore() throws {
        let midnight = date(1, 1, 0)
        func stars(_ name: String, from: Double, until: Double) throws -> [Int] {
            try stride(from: from, to: until, by: 0.25).map { try self.stars(name, at: midnight.addingTimeInterval($0)).count }
        }
        for site in Fireworks.sites {
            XCTAssertGreaterThan(try stars(site.name, from: -40, until: -10).max() ?? 0, 50, site.name)
            XCTAssertEqual(try stars(site.name, from: -10, until: 0).max(), 0, "\(site.name): the hush")
            let finale = try stars(site.name, from: 0, until: 60), after = try stars(site.name, from: 60, until: 120)
            XCTAssertGreaterThan(try stars(site.name, from: 14, until: 16).min() ?? 0, 0, site.name)
            XCTAssertGreaterThan(finale.reduce(0, +), after.reduce(0, +) * 2, "\(site.name): denser")
            XCTAssertLessThanOrEqual(finale.max() ?? 0, 768, site.name)
            // Its last flowers are out as it ends, and the evening's come back.
            XCTAssertEqual(try stars(site.name, from: 59.75, until: 60).max(), 0, site.name)
            XCTAssertGreaterThan(try stars(site.name, from: 80, until: 100).max() ?? 0, 50, site.name)
        }
        // From a minute and a half on, exactly what the evening's salvos are.
        let place = Fireworks.Place(site: try site("kobe-port"), x: 0, z: 0), late = midnight.addingTimeInterval(90)
        let salvo = Fireworks.salvo(of: place.site.salvo, .show, at: late.timeIntervalSinceReferenceDate)
        let shells = Fireworks.shells(at: place.site, .show, number: salvo.number).filter { salvo.seconds >= $0.waits && salvo.seconds < $0.ends }
        XCTAssertEqual(try self.stars("kobe-port", at: late).isEmpty, shells.isEmpty)
    }

    /// The seconds since the new year, by the clock of the calendar alone.
    func testTheNewYearIsTheCalendarsOwnMidnight() throws {
        XCTAssertEqual(Fireworks.sinceNewYear(date(12, 31, 23, 59, 55), calendar: taipei), -5)
        XCTAssertEqual(Fireworks.sinceNewYear(date(1, 1, 0), calendar: taipei), 0)
        XCTAssertEqual(try XCTUnwrap(Fireworks.sinceNewYear(date(1, 1, 0, 0, 15).addingTimeInterval(0.5), calendar: taipei)), 15.5, accuracy: 1e-5)
        XCTAssertNil(Fireworks.sinceNewYear(date(1, 2, 0), calendar: taipei))
        XCTAssertNil(Fireworks.sinceNewYear(date(12, 30, 23, 59, 59), calendar: taipei))
        // An hour later in Tokyo's: the same moment is an hour into its year.
        let tokyo = WinterEvent.calendar(in: TimeZone(identifier: "Asia/Tokyo")!)
        XCTAssertEqual(Fireworks.sinceNewYear(date(1, 1, 0), calendar: tokyo), 3_600)
        // The game's own New Year has no count: its night at noon in
        // December is a show like any other.
        let game = GameCalendar.day(year: 3, month: 12, day: 31) * GameTime.secondsPerDay + 86_395
        XCTAssertGreaterThan(try most({ try stars("kobe-port", at: $0, game: game) }, from: date(12, 10, 12)), 50)
    }

    /// The finale's rounds: a great one high over the others four times,
    /// the first at the stroke; every one up within the minute; Taipei
    /// 101's own among its.
    func testTheFinalesGreatOnesStandHighOverTheOthers() {
        for site in Fireworks.sites {
            let partners = Fireworks.sites.filter { $0.salvo == site.salvo }.map(\.name).sorted()
            let place = partners.firstIndex(of: site.name)!
            var shells: [Fireworks.Shell] = []
            for second in 0..<60 {
                for shell in Fireworks.finaleShells(at: site, place: place, of: partners.count, around: Double(second)) where !shells.contains(shell) { shells.append(shell) }
            }
            let crowns = shells.filter { $0.flower == .crown }, others = shells.filter { $0.flower != .crown && $0.flower != .towerCascade }
            XCTAssertGreaterThanOrEqual(shells.count * partners.count, 80, site.name)
            if partners.count == 1 {
                XCTAssertEqual(crowns.count, 4, site.name)
                XCTAssertEqual(crowns.map(\.waits).min(), 0, site.name)
            }
            for crown in crowns { XCTAssertGreaterThan(crown.height, (others.map(\.height).max() ?? 0) + 20, site.name) }
            XCTAssertTrue(shells.allSatisfy { $0.waits >= 0 && $0.ends <= Fireworks.finale }, site.name)
            XCTAssertEqual(shells.contains { $0.flower == .towerCascade }, site.isTower, site.name)
        }
    }

    /// The finale's stars at every fifth of a second, wherever two or three
    /// shows are within sight of one another: never cut short by the most
    /// there may be, so none goes out as another opens; half on a light look.
    func testTheFinaleKeepsToTheBudget() throws {
        func places(_ names: [String]) throws -> [Fireworks.Place] {
            let sites = try names.map(site), first = sites[0], metres = 111_320.0
            return sites.map { site in
                Fireworks.Place(site: site, x: Float((site.longitude - first.longitude) * metres * cos(first.latitude * .pi / 180)),
                                z: Float((first.latitude - site.latitude) * metres))
            }
        }
        let shows = [["victoria-harbour-west", "victoria-harbour-east", "lantau-pennys-bay"], ["osaka-tempozan", "osaka-sakurajima"],
                     ["taipei-101", "dadaocheng"], ["dadaocheng", "taipei-101"], ["kaohsiung-harbour", "kaohsiung-dream-mall"],
                     ["taichung-opera", "taichung-central-park"], ["sun-moon-lake-shuishe", "sun-moon-lake-ita-thao"]]
        for names in shows {
            let places = try places(names)
            for away: Float in [800, 5_000, 8_000] {
                for light in [false, true] {
                    let most = most({ at in
                        Fireworks.stars(at: at, still: false, night: 1, light: light, eye: Map3DPoint(0, 300, away), places: { places },
                                        calendar: self.taipei) { _, _ in 0 }
                    }, from: date(1, 1, 0))
                    // Under it, not at it: a frame at the most was cut short.
                    XCTAssertLessThan(most, Fireworks.mostStars(light: light), "\(names) from \(away) m, light \(light)")
                    XCTAssertGreaterThan(most, light ? 90 : 180, "\(names) from \(away) m, light \(light)")
                }
            }
        }
    }

    // MARK: - How many

    func testNoneBeyondTheReach() throws {
        let eve = date(12, 31, 21), quiet = date(12, 28, 21)
        func seen(_ away: Float, _ date: Date) throws -> Int {
            try most({ try stars("kobe-port", at: $0, eye: Map3DPoint(0, 270, away)) }, from: date, for: 120)
        }
        XCTAssertGreaterThan(try seen(11_600, eve), 0)
        XCTAssertEqual(try seen(12_001, eve), 0)
        XCTAssertGreaterThan(try seen(4_100, quiet), 0)
        XCTAssertEqual(try seen(4_501, quiet), 0)
        // From straight above, too.
        XCTAssertEqual(try most({ try stars("kobe-port", at: $0, eye: Map3DPoint(0, 13_000, 0)) }, from: eve), 0)
        // They fade in at the edge.
        let near = try XCTUnwrap(stride(from: 0.0, to: 12, by: 0.25).lazy.map { eve.addingTimeInterval($0) }.first { try !self.stars("kobe-port", at: $0).isEmpty })
        let whole = try stars("kobe-port", at: near), edge = try stars("kobe-port", at: near, eye: Map3DPoint(0, 270, 11_850))
        XCTAssertLessThan(try XCTUnwrap(edge.map(\.light).max()), try XCTUnwrap(whole.map(\.light).max()) * 0.6)
    }

    func testNeverMoreThanItsBudgetAndHalfOnALightLook() throws {
        XCTAssertEqual(Fireworks.mostStars(light: false), 768)
        XCTAssertEqual(Fireworks.mostStars(light: true), 384)
        // The two places in reach at once: the harbour's barges, and Taipei's.
        for (names, apart) in [(["victoria-harbour-west", "victoria-harbour-east"], Float(1_290)), (["taipei-101", "dadaocheng"], 6_200)] {
            let places = try [Fireworks.Place(site: site(names[0]), x: 0, z: 0), .init(site: site(names[1]), x: apart, z: 0)]
            func count(light: Bool) -> Int {
                most({ at in
                    Fireworks.stars(at: at, still: false, night: 1, light: light, eye: Map3DPoint(apart / 2, 300, 800), places: { places },
                                    calendar: self.taipei) { _, _ in 0 }
                }, from: date(12, 31, 23), for: 300)
            }
            let full = count(light: false), half = count(light: true)
            XCTAssertLessThanOrEqual(full, 768)
            XCTAssertLessThanOrEqual(half, 384)
            XCTAssertLessThanOrEqual(half, full / 2 + 8)
            XCTAssertGreaterThan(full, 250)
        }
        // More places than there are, all at one spot: still no more.
        let crowd = Fireworks.sites.map { Fireworks.Place(site: $0, x: 0, z: 0) }
        for light in [false, true] {
            var reached = 0
            for second in stride(from: 0.0, to: 60, by: 0.25) {
                reached = max(reached, Fireworks.stars(at: date(12, 31, 23).addingTimeInterval(second), still: false, night: 1, light: light,
                                                       eye: Map3DPoint(0, 300, 800), places: { crowd }, calendar: taipei) { _, _ in 0 }.count)
            }
            XCTAssertEqual(reached, Fireworks.mostStars(light: light))
        }
    }

    func testTheLightLookIsTheRidesLightestTheLowestGPUsAndFewerPixels() {
        XCTAssertFalse(Fireworks.isLight(ride: nil, tier: .standard, fewerPixels: false))
        XCTAssertFalse(Fireworks.isLight(ride: .standard, tier: .higher, fewerPixels: false))
        XCTAssertTrue(Fireworks.isLight(ride: .light, tier: .higher, fewerPixels: false))
        XCTAssertTrue(Fireworks.isLight(ride: nil, tier: .lower, fewerPixels: false))
        XCTAssertTrue(Fireworks.isLight(ride: nil, tier: nil, fewerPixels: false))
        XCTAssertTrue(Fireworks.isLight(ride: .ultra, tier: .higher, fewerPixels: true))
    }

    // MARK: - What the shader reads

    func testAStarIsWhatTheShaderReads() throws {
        let star = Fireworks.Star(position: Map3DPoint(1, 2, 3), width: 4, along: Map3DPoint(5, 6, 7), light: 0.5, colour: Map3DPalette.fireworkBlue, heat: 0)
        XCTAssertEqual(star.floats.count, Fireworks.floatsAStar)
        XCTAssertEqual(star.floats[0..<8], [1, 2, 3, 4, 5, 6, 7, 0.5])
        XCTAssertEqual(star.floats[8..<11].map { Int(($0 * 255).rounded()) }, [0x54, 0xB6, 0xD6])
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        func source(_ name: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/Map3D/\(name)"), encoding: .utf8)
        }
        // Three float4s, one instanced draw, laid over and writing no depth.
        let metal = try source("Map3DShaders.metal"), view = try source("Map3DMetalView.swift")
        let layout = try XCTUnwrap(metal.range(of: "struct Map3DFireworkStar {\n    float4 middle;\n    float4 along;\n    float4 colour;\n};"))
        XCTAssertFalse(layout.isEmpty)
        XCTAssertEqual(view.components(separatedBy: "setRenderPipelineState(fireworkDrawing.pipeline)").count, 2)
        XCTAssertTrue(view.contains("vertexCount: Map3DNewYearFireworks.verticesAStar, instanceCount: stars)"))
        XCTAssertTrue(view.contains("starDepth.isDepthWriteEnabled = false"))
        // Every star is finite, with a way to point and a width.
        for second in stride(from: 0.0, to: 60, by: 0.3) {
            for star in try stars("taipei-101", at: date(12, 31, 23).addingTimeInterval(second)) {
                XCTAssertTrue(star.floats.allSatisfy(\.isFinite))
                XCTAssertGreaterThan(star.along.length, 0)
                XCTAssertGreaterThan(star.width, 0)
                XCTAssertTrue((0...1).contains(star.light))
            }
        }
    }
}
