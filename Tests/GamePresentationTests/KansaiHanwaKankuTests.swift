import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1303: JR Hanwa Line (`jrwest:R` with Hineno Depot), JR Kansai
/// Airport Line (`jrwest:S`), and Limited Express Haruka (`jrwest:HRK`
/// merging onto `jrwest:S` past Hineno to Kansai Airport Tracks 3–4).
@MainActor
final class KansaiHanwaKankuTests: XCTestCase {
    static let bundle = ["jrwest:R", "jrwest:S", "jrwest:HRK"]

    // Decision 2531: what the tests below begin with, each bought once.
    private static let asSold = KansaiBoughtGames.Plan.sold(bundle)
    private static let flatOneByOne = KansaiBoughtGames.Plan.lines(bundle, .init(flat: true)), oneByOne = KansaiBoughtGames.Plan.lines(bundle)
    private static let withoutHaruka = KansaiBoughtGames.Plan.lines(Array(bundle.prefix(2)))
    private static let simpleAsSold = KansaiBoughtGames.Plan.sold(Array(bundle.prefix(2)), .init(rules: .simple))
    private static var games: KansaiBoughtGames?

    private static func shared() -> KansaiBoughtGames {
        let shared = games ?? KansaiBoughtGames([withoutHaruka, asSold, asSold, simpleAsSold, oneByOne, flatOneByOne])
        games = shared
        return shared
    }

    override class func tearDown() {
        MainActor.assumeIsolated {
            games?.end()
            games = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    /// Hineno Depot metadata matches the surveyed OSM yard (way 360576809)
    /// and fans away south-east of the Hanwa Line onto dry yard ground.
    func testHinenoDepotSiteMetadata() {
        let sites = RealLineDepotSite.sites(of: "jrwest:R")
        XCTAssertEqual(sites.map(\.chinese), ["日根野支所"])
        XCTAssertEqual(sites.map(\.english), ["Hineno Depot"])
        let site = RealLineDepotSite.hineno
        XCTAssertEqual(site.sidings, 18)
        XCTAssertNil(site.beyond)
        XCTAssertTrue(site.compact)
        XCTAssertTrue((34.380...34.391).contains(site.junction.latitude))
        XCTAssertTrue((135.320...135.332).contains(site.junction.longitude))
        XCTAssertTrue((34.380...34.385).contains(site.yard.start.latitude))
        XCTAssertTrue((34.380...34.385).contains(site.yard.end.latitude))
    }

    /// Under simple signalling only Hanwa + Kansai Airport are bundled on
    /// sale (Haruka requires block sections); under realistic rules all
    /// three lines sell together on both real and flat ground.
    func testSimpleVsRealisticBundlesAndAcquireOnRealAndFlatGround() throws {
        let simple = try Self.shared().opened(.init(rules: .simple))
        let simpleIds = simple.buyableRealLines.map(\.id)
        XCTAssertTrue(simpleIds.contains("jrwest:R"))
        XCTAssertTrue(simpleIds.contains("jrwest:S"))
        XCTAssertFalse(simpleIds.contains("jrwest:HRK"))
        let simpleOffer = try XCTUnwrap(simple.realLineBundles.first { $0.lines.contains { $0.id == "jrwest:R" } })
        XCTAssertEqual(simpleOffer.lines.map(\.id), ["jrwest:R", "jrwest:S"])

        let games = try Self.shared().games([Self.oneByOne, Self.flatOneByOne])
        for (flat, bought) in zip([false, true], games) {
            let session = try Self.shared().opened(.init(flat: flat))
            let realisticBundle = try XCTUnwrap(session.realLineBundles.first { $0.lines.contains { $0.id == "jrwest:R" } })
            XCTAssertEqual(realisticBundle.lines.map(\.id), Self.bundle)

            XCTAssertEqual(bought.purchases.map(\.offer.bundle.first.id), Self.bundle)
            let offers = bought.purchases.map { purchase -> RealLineOffer in
                let offer = purchase.offer.offers[0], id = offer.line.id
                XCTAssertNil(offer.problem, "flat=\(flat) \(id)")
                XCTAssertTrue(purchase.isBought, "flat=\(flat) \(id): \(purchase.message)")
                return offer
            }
            let world = bought.session.world

            // Hineno Depot on its real nineteen tracks (decision 2416), a
            // Hanwa 223/225 set on each overnight (28 in all).
            let depot = try XCTUnwrap(world.stations.first { $0.isDepot && $0.name == "日根野支所" })
            XCTAssertEqual(world.network.platforms(of: depot.id).count, 19)
            let hanwa = try XCTUnwrap(world.acquisition(of: "jrwest:R")?.line.flatMap { world.line(id: $0) })
            XCTAssertEqual(hanwa.depots, [depot.id])
            XCTAssertEqual(hanwa.assignedTrains.count, 28)
            XCTAssertEqual(world.trains.count { $0.cars == 8 && world.stationsStoppedAt(by: $0.id).contains(depot.id) }, 19)

            // Kansai Airport Station shared cleanly on S's 2 tracks; HRK builds
            // no extra track/platforms past the Sky Gate merge junction.
            let kixStations = world.stations.filter { $0.name == "關西機場" }
            XCTAssertEqual(kixStations.count, 1, "flat=\(flat)")
            let kix = try XCTUnwrap(kixStations.first)
            let kixPlatforms = world.network.platforms(of: kix.id)
            XCTAssertEqual(kixPlatforms.count, 2, "flat=\(flat)")

            let kanku = try XCTUnwrap(world.acquisition(of: "jrwest:S")?.line.flatMap { world.line(id: $0) })
            let haruka = try XCTUnwrap(world.acquisition(of: "jrwest:HRK")?.line.flatMap { world.line(id: $0) })
            let harukaPlan = try XCTUnwrap(offers[2].acquisition)
            XCTAssertEqual(kanku.assignedTrains.count, 2)
            // Decision 2416: six sets, a round trip on the Hanwa Line's
            // track taking longer than on its own (decision 1746's five).
            XCTAssertEqual(haruka.assignedTrains.count, 6)
            XCTAssertTrue(haruka.stops.contains(kix.id))
            XCTAssertTrue(kanku.stops.contains(kix.id))
            XCTAssertEqual(harukaPlan.pieces.prefix(2).compactMap(\.gaps).count, 2, "flat=\(flat)")
            XCTAssertTrue(harukaPlan.pieces.prefix(2).allSatisfy { $0.gaps == [] }, "line-end corridor ends at merge")
        }
    }

    /// Removing and rebuying Haruka restores it cleanly. Decision 2386: the
    /// Hanwa Line cannot be removed while the Kansai Airport Line runs on its
    /// track at Hineno, nor that line while Haruka does over the bridge; the
    /// last on the track goes first, and the three are bought again.
    func testBundleBoughtAgain() throws {
        let games = Self.shared()
        func bought() throws -> GameSession {
            let game = try games.game(Self.asSold)
            game.checkBought(Self.bundle)
            return game.session
        }
        let all = try Self.removedAndLaidOutAgain(Self.bundle, in: bought(), by: games)
        try RealLineBoughtAgainTests.boughtAgain(Self.bundle, removing: ["jrwest:HRK"], bought)
        try all()
    }

    /// `bundle`, each line but the last under the next one's trains, taken
    /// up from the last to the first and bought again together: every
    /// platform stands where it stood. `session` has them bought; what it
    /// returns is to be called, and buys them again once `games`' threads
    /// have laid them out (decision 2531).
    static func removedAndLaidOutAgain(_ bundle: [String], in session: GameSession, by games: KansaiBoughtGames) throws -> () throws -> Void {
        let stood = RealLineBoughtAgainTests.standing(in: session.world)
        let ids = try bundle.map { try XCTUnwrap(session.world.acquisition(of: $0)?.line, $0) }
        for (host, on) in zip(ids, ids.dropFirst()) {
            let guest = try XCTUnwrap(session.world.line(id: on)?.name)
            XCTAssertEqual(session.lineRemovalRefusal(host), "\(guest)的列車行駛在這條線的軌道上，請先刪除\(guest)。")
            session.selectLine(host)
            session.removeSelectedLine()
            XCTAssertNotNil(session.world.line(id: host))
        }
        for index in ids.indices.reversed() {
            XCTAssertNil(session.lineRemovalRefusal(ids[index]), bundle[index])
            session.selectLine(ids[index])
            session.removeSelectedLine()
            XCTAssertNil(session.world.line(id: ids[index]))
        }
        let listed = try XCTUnwrap(session.realLineBundles.first { $0.lines.contains { $0.id == bundle[0] } })
        XCTAssertEqual(listed.lines.map(\.id), bundle)
        let laying = session.kept().realLineLaying
        let again = games.begin { laying.offer(for: listed) }
        return {
            let offer = try games.finish(again)
            XCTAssertNil(offer.problemText(in: .traditionalChinese), offer.problemText(in: .traditionalChinese) ?? "")
            XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")
            XCTAssertEqual(session.kept().world.network.platforms.count, stood.count)
            XCTAssertEqual(RealLineBoughtAgainTests.moved(RealLineBoughtAgainTests.standing(in: session.world), from: stood), [])
        }
    }

    /// Decision 2416: the Hanwa Line and the Kansai Airport Line both taken
    /// up and bought again under the simple rules too, Hineno Depot is laid
    /// again on its real tracks.
    func testHinenoDepotIsLaidAgainWithBothLines() throws {
        let lines = Array(Self.bundle.prefix(2))
        let games = Self.shared(), game = try games.game(Self.simpleAsSold), session = game.session
        game.checkBought(lines)
        func sidings() -> Int {
            session.world.stations.filter { $0.isDepot && $0.name == "日根野支所" }.reduce(0) { $0 + session.world.network.platforms(of: $1.id).count }
        }
        for time in ["first", "again"] {
            // The first time they are bought already.
            if time == "again" {
                let listed = try XCTUnwrap(session.realLineBundles.first { $0.lines.contains { $0.id == lines[0] } }, "\(lines[0]) on sale")
                XCTAssertEqual(listed.lines.map(\.id), lines)
                let laying = session.kept().realLineLaying
                let offer = try games.finish(games.begin { laying.offer(for: listed) })
                XCTAssertTrue(session.acquireRealLines(offer), "\(offer.problemText(in: .traditionalChinese) ?? session.message?.text ?? "")")
            }
            XCTAssertEqual(sidings(), 19, time)
            guard time == "first" else { break }
            for id in lines.reversed() {
                session.selectLine(try XCTUnwrap(session.world.acquisition(of: id)?.line, id))
                session.removeSelectedLine()
                XCTAssertNil(session.world.acquisition(of: id)?.line, id)
            }
        }
    }

    /// Decision 2416: a Hanwa Line whose stations have no loop to stand
    /// aside in, as one bought before them has, is not offered the timetable
    /// that has its trains wait there, and no Haruka is laid on its track;
    /// one with them is offered it.
    func testAHanwaLineWithoutLoopsKeepsItsTimetable() throws {
        let game = try Self.shared().game(Self.withoutHaruka), session = game.session
        game.checkBought(Array(Self.bundle.prefix(2)))
        let id = try XCTUnwrap(session.world.acquisition(of: "jrwest:R")?.line)
        XCTAssertFalse(session.refreshesRealTimetable(id), "as bought")
        var world = session.world
        try world.removeLineRuns(id, at: [0])
        XCTAssertEqual(RealLineTimetableRefresh.latest(of: id, in: world, railways: session.railways)?.isUpToDate, false)
        XCTAssertTrue(RealLineLaying.standsAside(on: "jrwest:R", in: world))
        // A station with two tracks where the timetable has a loop.
        let plain = try XCTUnwrap(world.stations.first { $0.name == "富木" }), loops = try XCTUnwrap(world.stations.first { $0.name == "鳳" })
        XCTAssertEqual([plain, loops].map { world.network.platforms(of: $0.id).count }, [2, 4])
        try world.renameStation(loops.id, to: "富木")
        try world.renameStation(plain.id, to: "鳳")
        XCTAssertFalse(RealLineLaying.standsAside(on: "jrwest:R", in: world))
        XCTAssertNil(RealLineTimetableRefresh.latest(of: id, in: world, railways: session.railways))
        XCTAssertTrue(RealLineLaying.standsAside(on: "jrwest:S", in: world))
    }
}

/// Decision 1303: Tennoji level separation, Oyamazaki 3D clearance, and
/// Tennoji/Kansai Airport landmark checks split into their own class so
/// CI shards stay balanced well below the 35-minute limit.
@MainActor
final class KansaiHanwaKankuClearanceTests: XCTestCase {
    // Decision 2531: the two games' lines laid out side by side.
    private static var games: KansaiBoughtGames?

    override class func tearDown() {
        MainActor.assumeIsolated {
            games?.end()
            games = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    /// Tennoji sits 5.0 m above the cutting for Hanwa while Loop and Haruka
    /// stay in the cutting, and Kansai Airport stands cleanly with zero
    /// platform intrusion; Oyamazaki keeps Haruka clear of Hankyu.
    func testTennojiLevelsKansaiAirportAndOyamazakiClearance() throws {
        // Begun round `southAirportStart` under the game's own rules, as
        // `Map3DKansaiStationsTests.session(start:buying:)` has it.
        let order = ["osakametro:M", "jrwest:A", "jrwest:O", "hankyu:HK"] + KansaiHanwaKankuTests.bundle
        let kixPlan = KansaiBoughtGames.Plan.lines(KansaiHanwaKankuTests.bundle, .init(start: Map3DKansaiStationsTests.southAirportStart, rules: nil))
        let games = KansaiBoughtGames([.lines(order), kixPlan])
        Self.games = games
        let game = try games.game(.lines(order), ahead: true), session = game.session
        game.checkBought(order)
        let world = session.world

        // Tennoji: Hanwa deck sits ~5 m above cutting Loop & Haruka platforms.
        let tennoji = try XCTUnwrap(world.stations.first { $0.name == "天王寺" })
        func platformZ(_ realLine: String) throws -> Double {
            let lineID = try XCTUnwrap(world.acquisition(of: realLine)?.line)
            let line = try XCTUnwrap(world.line(id: lineID))
            let index = try XCTUnwrap(line.stops.firstIndex(of: tennoji.id))
            let edge = try XCTUnwrap(line.routePreferences.first { $0.to == index }?.platform.edge)
            let e = try XCTUnwrap(world.network.edge(edge))
            let nodeA = try XCTUnwrap(world.network.node(e.from))
            return Double(nodeA.position.z) / Double(WorldCoordinate.unitsPerMetre)
        }
        let rZ = try platformZ("jrwest:R")
        let oZ = try platformZ("jrwest:O")
        let hrkZ = try platformZ("jrwest:HRK")
        XCTAssertGreaterThan(rZ - oZ, 3.5, "Hanwa deck above cutting Loop Line")
        XCTAssertGreaterThan(rZ - hrkZ, 3.5, "Hanwa deck above cutting Haruka")

        // Oyamazaki (~34.892°N): the track Haruka runs on clears the Hankyu
        // Kyoto Line grade-separated where they cross (3D clearance).
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let oyamazaki = WorldVector(frame.worldPosition(latitude: 34.892, longitude: 135.680))
        let reach = 600 * RealLineAcquisition.metre
        func edgesNearOyamazaki(_ realLine: String) throws -> [WorldCoordinate] {
            let edges = try XCTUnwrap(world.acquisition(of: realLine)?.track)
            return edges.compactMap { id -> WorldCoordinate? in
                guard let e = world.network.edge(id),
                      let from = world.network.node(e.from) else { return nil }
                return (WorldVector(from.position.plan) - oyamazaki).length < reach ? from.position : nil
            }
        }
        // Decision 2612: on the JR Kyoto Line's fast pair there, with no track
        // of its own.
        XCTAssertEqual(try edgesNearOyamazaki("jrwest:HRK"), [])
        let hrkPts = try edgesNearOyamazaki("jrwest:A")
        let hkPts = try edgesNearOyamazaki("hankyu:HK")
        XCTAssertFalse(hrkPts.isEmpty)
        XCTAssertFalse(hkPts.isEmpty)
        for p in hrkPts {
            for q in hkPts {
                let planM = (WorldVector(p.plan) - WorldVector(q.plan)).length / RealLineAcquisition.metre
                let dzM = abs(Double(p.z - q.z)) / RealLineAcquisition.metre
                XCTAssertTrue(planM > 4.0 || dzM >= 7.5, "Haruka clears Hankyu at Oyamazaki (plan=\(planM) m, dz=\(dzM) m)")
            }
        }

        // Landmark geometry checks: Tennoji and Kansai Airport both stand without post-cut intrusion.
        // Reuse `session` (start 0, M + A + O + HK + R + S + HRK already bought) for Tennoji,
        // and buy only the Hanwa/Kanku/Haruka bundle around southAirportStart for Kansai Airport.
        let kix = try games.game(kixPlan), kixSession = kix.session
        kix.checkBought(KansaiHanwaKankuTests.bundle)
        for (landmark, targetSession) in [
            (Map3DTennojiStation.registration, session),
            (Map3DKansaiAirportStation.registration, kixSession),
        ] {
            let measured = try Map3DKansaiStationsTests.measure(landmark, in: targetSession)
            XCTAssertTrue(measured.place.stands, landmark.id)
            XCTAssertTrue(measured.built, landmark.id)
            XCTAssertLessThan(measured.nearCut, 0.01, landmark.id)
            XCTAssertLessThan(measured.farCut, 0.01, landmark.id)
        }
    }
}

/// Decision 1303: 24-hour realistic run of Osaka Loop + Hanwa + Kansai Airport
/// + Haruka split into its own test class so CI shards balance cleanly.
@MainActor
final class KansaiHanwaKankuDayTests: XCTestCase {
    /// Full 24-hour run of Hanwa + Kansai Airport + Haruka together with
    /// Osaka Loop Line finishes with zero deadlocks and trips run on every line.
    func testBundleRunsTwentyFourHoursWithoutDeadlock() throws {
        let session = try KansaiRailwaysTests.kansai(flat: false, rules: .realistic)
        _ = try SharedStationLayoutTests.buy(["jrwest:O"] + KansaiHanwaKankuTests.bundle, on: session)
        var world = session.world
        var stuck = 0
        for _ in 0..<(24 * 60) {
            try world.advance(ticks: 1)
            if !world.deadlockedTrains().isEmpty { stuck += 1 }
        }
        XCTAssertEqual(stuck, 0, "0 deadlocked minutes over 24 hours")
        var summary: [String] = []
        for id in ["jrwest:O"] + KansaiHanwaKankuTests.bundle {
            let line = try XCTUnwrap(world.acquisition(of: id)?.line.flatMap { world.line(id: $0) })
            let sent = zip(line.runs, line.runDays).count { $0.1 != nil }
            summary.append("\(id) \(sent)/\(line.runs.count)")
            XCTAssertGreaterThan(sent, 0, id)
            // Decision 1385: every run of the Haruka's is sent, with one
            // set overnight at each of its six stations (Kyoto's bay and
            // the track beside it hold two trains, not four). With three
            // overnight at Kyoto one of its 74 runs was not sent.
            // Decision 1746: at five of them (not Osaka), 75 runs.
            if id == "jrwest:HRK" { XCTAssertEqual(sent, line.runs.count, id) }
        }
        // Decision 1746: the Haruka's trains come in on time. Leaving the
        // airport with the Kansai Airport Line's train they shared its two
        // platforms so that 30 of a day's 34 from Kyoto waited at Hineno
        // for one and came in 8 or 14 minutes late (its runs' departures,
        // which the checkup counts, were on time). Its day now fits
        // between that line's trains: none in service comes in over two
        // minutes late but the last from Kyoto (22:11), which waits for
        // the set that stands at the airport overnight.
        let haruka = try XCTUnwrap(world.acquisition(of: "jrwest:HRK")?.line)
        let trips = world.tripLog.filter { $0.line == haruka && !$0.isDeadhead && !$0.isInterrupted && $0.arrival != nil }
        let late = trips.filter { ($0.delay ?? 0) > 2 * GameTime.secondsPerMinute }
        XCTAssertGreaterThanOrEqual(trips.count, 60, "the day's trains in service")
        XCTAssertLessThanOrEqual(late.count, 1, "\(late.map { "\($0.scheduledDeparture.seconds) +\($0.delay ?? 0) s" })")
        XCTAssertTrue(late.allSatisfy { $0.scheduledDeparture.seconds % GameTime.secondsPerDay >= 22 * 3600 }, "only the day's last")
        summary.append("jrwest:HRK in service \(trips.count), over 2 min late in \(late.count), worst \(trips.compactMap(\.delay).max() ?? 0) s")
        FileHandle.standardError.write(Data("KANSAI_HANWA_KANKU_DAY: stuck=\(stuck); \(summary.joined(separator: ", "))\n".utf8))
    }
}

// MARK: - Each purchase made once (decision 2531)

/// Decision 2531: the Kansai games a class's tests ask for, each purchase
/// made once however many of them begin with it. A game is an opening and
/// what is bought on it in order; the next purchase is made on a copy of
/// the game that has the ones before it, as a player's next purchase would
/// be. The offers are laid out on ``TestBuildPool``'s threads, the
/// purchases made here. Used by `KansaiHanwaKankuTests`,
/// `KansaiWave2BKeihanNankaiTests` and `KansaiEveryLineDualGroundTests`'
/// classes, each with games of its own that its `tearDown()` ends.
@MainActor
final class KansaiBoughtGames {
    struct Opening: Hashable, Sendable {
        var start = 0, balance = Money(400_000_000_000), flat = false, rules: NewGameRules? = .realistic
    }

    enum Purchase: Hashable, Sendable {
        /// The line by itself (`SharedStationLayoutTests.buy(_:on:)`).
        case line(String)
        /// The bundle that holds the line, as it is sold; nothing where a
        /// purchase before brought it
        /// (`TimetableCheckupAllBoughtTests.buyAsSold(_:in:)`).
        case sold(String)
    }

    struct Plan: Hashable, Sendable {
        var opening = Opening()
        var order: [Purchase]

        static func lines(_ ids: [String], _ opening: Opening = Opening()) -> Plan { Plan(opening: opening, order: ids.map(Purchase.line)) }
        static func sold(_ ids: [String], _ opening: Opening = Opening()) -> Plan { Plan(opening: opening, order: ids.map(Purchase.sold)) }

        var before: Plan { Plan(opening: opening, order: Array(order.dropLast())) }
        func begins(_ later: Plan) -> Bool { opening == later.opening && later.order.starts(with: order) }
    }

    /// A purchase as it was made, for the tests to judge.
    struct Made {
        /// The offer, without the worlds built to price it.
        let offer: RealLineBundleOffer
        let isBought: Bool
        let message: String
        /// The world with it bought.
        let world: GameWorld
    }

    /// A game of the test's own and the purchases made in it.
    struct Game {
        let session: GameSession
        let purchases: [Made]
        /// Which purchase laid each platform, by its first line's id.
        let laidBy: [TrackPlatform: String]
    }

    struct NotOnSale: Error { let purchase: Purchase, plan: Plan }

    private enum Work: Hashable, Sendable { case purchase(Plan), other(Int) }

    private var left: [Plan]
    private var blanks: [Opening: GameSession] = [:]
    private var made: [Plan: Result<Game, any Error>] = [:]
    private var wanted: [Plan: Bool] = [:]
    private var underWay: Set<Plan> = []
    private var first: [Plan]?
    private var others = 0
    private let pool = TestBuildPool<Work, RealLineBundleOffer>()

    /// Games for a class whose tests ask for `plans`, each as often as it
    /// is asked for: what none of them still needs is let go of.
    init(_ plans: [Plan]) { left = plans }

    /// The game of `plan` (``games(_:ahead:)``).
    func game(_ plan: Plan, ahead: Bool = false) throws -> Game { try games([plan], ahead: ahead)[0] }

    /// The games of `plans`, laid out side by side, each a copy the caller
    /// may change. The class's other games are begun meanwhile with
    /// `ahead`, or once a second test asks for some: a test run by itself
    /// has only its own bought.
    func games(_ plans: [Plan], ahead: Bool = false) throws -> [Game] {
        begin(plans)
        if ahead || (first.map { !plans.contains(where: $0.contains) } ?? false) { beginTheRest() }
        first = first ?? plans
        while plans.contains(where: { made[$0] == nil }) { buyNext() }
        let games = try plans.map { plan in
            let game = try made[plan]!.get()
            return Game(session: try copy(game.session, plan.opening), purchases: game.purchases, laidBy: game.laidBy)
        }
        for plan in plans {
            if let asked = left.firstIndex(of: plan) { left.remove(at: asked) }
        }
        made = made.filter { kept, _ in left.contains { kept.begins($0) } || underWay.contains { kept.begins($0) } }
        return games
    }

    /// Has the games of `plans` laid out, side by side.
    func begin(_ plans: [Plan]) {
        for plan in plans { want(plan, ahead: false) }
    }

    /// A game of the opening with nothing bought.
    func opened(_ opening: Opening) throws -> GameSession { try blank(opening).copy().kept() }

    /// Whether the game of `plan` is there to be had without waiting.
    func hasMade(_ plan: Plan) -> Bool { made[plan] != nil }

    /// Waits for the next offer laid out and buys it.
    func buyNext() {
        pool.wait(forAnyOf: underWay.map(Work.purchase))
        buyWhatIsLaidOut()
    }

    /// Has the games the class's tests have yet to ask for laid out.
    func beginTheRest() {
        for plan in left { want(plan, ahead: true) }
    }

    /// `SharedStationLayoutTests.buy(_:on:)` on a game of the test's own,
    /// the purchases ahead made meanwhile.
    func buy(
        _ ids: [String], on session: GameSession, laying change: (inout RealLineLaying) -> Void = { _ in },
        file: StaticString = #filePath, line: UInt = #line
    ) throws -> [TrackPlatform: String] {
        var laidBy: [TrackPlatform: String] = [:]
        for id in ids {
            let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, "\(ids): \(id) on sale", file: file, line: line)
            var laying = session.realLineLaying
            change(&laying)
            let offer = try finish(begin { [laying] in RealLineBundleOffer(bundle: RealLineBundle([real]), offers: [laying.offer(for: real)]) }).offers[0]
            XCTAssertNil(offer.problem, "\(ids): \(id)", file: file, line: line)
            XCTAssertTrue(session.acquireRealLine(offer), "\(ids): \(id): \(session.message?.text ?? "")", file: file, line: line)
            for platform in session.kept().world.network.platforms where laidBy[platform] == nil { laidBy[platform] = id }
        }
        return laidBy
    }

    /// Begins laying out an offer of the test's own.
    func begin(_ layOut: @escaping @Sendable () -> RealLineBundleOffer) -> Int {
        others += 1
        pool.start(.other(others)) { _ in layOut() }
        return others
    }

    /// The offer begun as `number`, the purchases ahead made meanwhile.
    func finish(_ number: Int) throws -> RealLineBundleOffer {
        while !pool.isMade(.other(number)) {
            pool.wait(forAnyOf: [.other(number)] + underWay.map(Work.purchase))
            buyWhatIsLaidOut()
        }
        return try pool.take(.other(number))
    }

    /// Ends every thread and lets go of every game: for `tearDown()`.
    func end() {
        pool.end()
        (made, blanks, wanted, underWay, left) = ([:], [:], [:], [], [])
    }

    /// A copy of `session`, by way of the blank game: handing a game with
    /// lines its heights reads the ground under every track again.
    private func copy(_ session: GameSession, _ opening: Opening) throws -> GameSession {
        let copy = try blank(opening).copy()
        copy.world = session.world
        copy.buyableRealLinesMemo = session.buyableRealLinesMemo
        return copy.kept()
    }

    private func blank(_ opening: Opening) throws -> GameSession {
        if let blank = blanks[opening] { return blank }
        let blank = try KansaiRailwaysTests.kansai(start: opening.start, balance: opening.balance, flat: opening.flat, rules: opening.rules).kept()
        // Every opening reads the same railways; the key tells the map.
        blank.realRailwayTracesMemo = blanks.values.first?.realRailwayTracesMemo
        _ = blank.realRailwayTraces
        blanks[opening] = blank
        return blank
    }

    private func want(_ plan: Plan, ahead: Bool) {
        guard made[plan] == nil else { return }
        guard !plan.order.isEmpty else {
            made[plan] = Result { Game(session: try blank(plan.opening), purchases: [], laidBy: [:]) }
            return
        }
        want(plan.before, ahead: ahead)
        wanted[plan] = ahead && wanted[plan] != false
        layOut(plan)
    }

    private func layOut(_ plan: Plan) {
        guard let ahead = wanted[plan], let before = made[plan.before], let purchase = plan.order.last else { return }
        do {
            let session = try before.get().session
            let laying = session.realLineLaying
            switch purchase {
            case .line(let id):
                guard let line = session.buyableRealLines.first(where: { $0.id == id }) else { throw NotOnSale(purchase: purchase, plan: plan) }
                pool.start(.purchase(plan), ahead: ahead) { _ in RealLineBundleOffer(bundle: RealLineBundle([line]), offers: [laying.offer(for: line)]) }
            case .sold(let id) where session.world.acquisition(of: id) != nil:
                // Sold with one before it.
                made[plan] = .success(try before.get())
                wanted[plan] = nil
                return
            case .sold(let id):
                guard let bundle = session.realLineBundles.first(where: { $0.lines.contains { $0.id == id } }) else {
                    throw NotOnSale(purchase: purchase, plan: plan)
                }
                pool.start(.purchase(plan), ahead: ahead) { _ in laying.offer(for: bundle) }
            }
            underWay.insert(plan)
        } catch {
            made[plan] = .failure(error)
            wanted[plan] = nil
        }
    }

    private func buyWhatIsLaidOut() {
        for plan in underWay where pool.isMade(.purchase(plan)) {
            underWay.remove(plan)
            wanted[plan] = nil
            made[plan] = Result {
                let offer = try pool.take(.purchase(plan)), before = try made[plan.before]!.get()
                let session = try copy(before.session, plan.opening)
                let isBought = session.acquireRealLines(offer)
                var laidBy = before.laidBy
                for platform in session.world.network.platforms where laidBy[platform] == nil { laidBy[platform] = offer.bundle.first.id }
                let bought = Made(offer: offer.withoutTrials, isBought: isBought, message: session.message?.text ?? "", world: session.world)
                return Game(session: session.kept(), purchases: before.purchases + [bought], laidBy: laidBy)
            }
        }
        while let next = wanted.keys.first(where: { !underWay.contains($0) && made[$0.before] != nil }) { layOut(next) }
    }
}

extension KansaiBoughtGames.Game {
    /// Every purchase went through and brought `ids` and no other line, as
    /// `SharedStationLayoutTests.buy(_:on:)` and
    /// `TimetableCheckupAllBoughtTests.buyAsSold(_:in:)` have it.
    @MainActor
    func checkBought(_ ids: [String], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(purchases.flatMap { $0.offer.bundle.lines.map(\.id) }.sorted(), ids.sorted(), "the lines bought", file: file, line: line)
        for purchase in purchases {
            let ids = purchase.offer.bundle.lines.map(\.id)
            let problem = purchase.offer.problemText(in: .traditionalChinese)
            XCTAssertNil(problem, "\(ids)", file: file, line: line)
            XCTAssertTrue(purchase.isBought, "\(ids) not bought: \(problem ?? purchase.message)", file: file, line: line)
        }
    }
}
