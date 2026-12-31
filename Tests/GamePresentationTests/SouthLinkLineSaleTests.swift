import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1601: the TRA South-Link Line (Fangliao–Taitung, 12 stations,
/// single but for the double stretch through the Central Tunnel between
/// Fangye and Dawu) on sale on Taiwan's real-world map, with the Fangliao
/// sidings past Fangliao, its real timetable, Taitung shared with the
/// Taitung Line, and the Blue Train drawn as itself.
@MainActor
final class SouthLinkLineSaleTests: XCTestCase {
    static let id = RealBranchLine.southLinkLine
    static let stops = ["枋寮", "加祿", "內獅", "枋山", "枋野", "大武", "瀧溪", "金崙", "太麻里", "知本", "康樂", "臺東"]

    /// The tracks each station is laid with (`tra_branch_runs.json`): the
    /// ends as many as stand there at once (Fangliao's longest waits in its
    /// sidings, Taitung's four overnight sets on its four tracks), and
    /// every station between its real passing tracks: Neishi one, where two
    /// trains cannot pass, Fangye three though no passenger calls there.
    static let tracks: [String: Int] = [
        "枋寮": 3, "加祿": 4, "內獅": 1, "枋山": 2, "枋野": 3, "大武": 3, "瀧溪": 3, "金崙": 3, "太麻里": 2, "知本": 2, "康樂": 2, "臺東": 4,
    ]

    /// A new Taiwan game centred on the South-Link Line (near Dawu), tile
    /// by tile, with the requested rules.
    static func game(at latitude: Double = 22.55, _ longitude: Double = 120.86, rules: NewGameRules = .realistic) throws -> GameSession {
        try YilanLineSaleTests.game(at: latitude, longitude, rules: rules)
    }

    func testTheRunsAreTheRealDay() throws {
        let railways = try BundledRealData.railways()
        let runs = try XCTUnwrap(railways.branchRuns[RealBranchLine.southLinkNetwork])
        XCTAssertEqual(runs.stops, Self.stops)
        XCTAssertEqual(runs.runs.filter { !$0.positioning }.count, 44)
        XCTAssertEqual(runs.runs.filter(\.positioning).count, 2, "a Friday night's and a Saturday morning's")
        XCTAssertEqual(runs.overnight, ["枋寮": 5, "臺東": 4])
        XCTAssertEqual(runs.tracks, Self.tracks)
        // Fangye is a signal station: every run through it passes it.
        let through = runs.runs.filter { run in !run.positioning && run.calls.dropFirst().dropLast().contains { $0.station == "枋野" } }
        XCTAssertEqual(through.count, 40)
        XCTAssertTrue(through.allSatisfy { $0.passes.contains("枋野") })
        XCTAssertEqual(RealLineDepotSite.sites(of: Self.id).map(\.chinese), ["枋寮留置線"])
        XCTAssertEqual(TrackGauge.ofRealLine(Self.id), .cape)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: Self.id), "emu800")
        // Each limited express run as the stock of its model.
        let raw = try XCTUnwrap(JSONSerialization.jsonObject(with: BundledRealData.file("tra_branch_runs", "json")) as? [String: Any])
        let entry = try XCTUnwrap((raw["lines"] as? [[String: Any]])?.first { $0["id"] as? String == "southlink" })
        let models = Set(try XCTUnwrap(entry["runs"] as? [[String: Any]]).compactMap { $0["model"] as? String })
        XCTAssertEqual(models, ["自強(3000障)", "自強(3000親障)", "自強(普,障)", "莒光"])
        for model in models {
            XCTAssertNotNil(Map3DRealTrains.traFormation(model: model), model)
        }
        XCTAssertEqual(Map3DRealTrains.traFormation(model: "莒光")?.key, "E200CK")
        XCTAssertEqual(Map3DRealTrains.traFormation(model: "自強(普,障)")?.key, "puyuma")
    }

    /// The Blue Train (藍皮解憂號, trains 5898 and 5899, `普通車(專)` in the
    /// timetable) is drawn as itself, its R100 and five blue coaches, not
    /// as the Chu-Kuang's nine cars its `普通車` had made it.
    func testTheBlueTrainIsDrawnAsItself() throws {
        XCTAssertEqual(Map3DRealTrains.traFormation(model: Map3DRealTrains.blueTrainModel), .init(key: "BLUE", cars: 6))
        XCTAssertEqual(Map3DRealTrains.traFormation(model: "莒光(專)"), .init(key: "E200CK", cars: 9), "the other charters as before")
        let schedule = try RealDailySchedule(data: BundledRealData.file("tra-south-link-schedule", "json"))
        let blue = schedule.trains.filter { $0.number == "5898" || $0.number == "5899" }
        XCTAssertEqual(blue.map(\.number).sorted(), ["5898", "5899"])
        let raw = try XCTUnwrap(JSONSerialization.jsonObject(with: BundledRealData.file("tra-south-link-schedule", "json")) as? [String: Any])
        let trains = try XCTUnwrap(raw["trains"] as? [[String: Any]])
        for number in ["5898", "5899"] {
            let train = try XCTUnwrap(trains.first { $0["train"] as? String == number }, number)
            let model = try XCTUnwrap(train["carName"] as? String, number)
            XCTAssertEqual(model, Map3DRealTrains.blueTrainModel, number)
            XCTAssertEqual(Map3DRealTrains.traFormation(model: model)?.key, "BLUE", number)
        }
        // And every other model on the line as a set the game has, or the
        // line's own: the locals, and the business charter whose stock the
        // timetable does not name, drawn as on every Taiwan Railway line.
        var own: Set<String> = []
        for train in trains {
            let model = try XCTUnwrap(train["carName"] as? String)
            if Map3DRealTrains.traFormation(model: model) == nil { own.insert(model) }
        }
        XCTAssertEqual(own, ["區間車", "區間快", "自強(商專)"])
    }

    /// Its name in the three languages, as the sale list shows it.
    func testItsName() throws {
        let session = try Self.roundIt()
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id }, "on sale")
        XCTAssertFalse(line.isDoubleTrack, "single but for one stretch")
        XCTAssertTrue(line.isSouthLinkLine)
        XCTAssertTrue(line.isEasternTrunkLine)
        XCTAssertEqual(line.name(in: .english), "South-Link Line")
        XCTAssertEqual(line.name(in: .traditionalChinese), "南迴線")
        XCTAssertEqual(line.name(in: .japanese), "南廻線")
    }

    // MARK: - The Fangliao sidings

    /// The real track through Fangliao station and on north-west over the
    /// Beishi River as the Pingtung Line (OpenStreetMap, ODbL: ways
    /// 146948619, 101917167, 101917168, 966439376).
    static let fangliaoLine: [(Double, Double)] = [
        (22.366375, 120.597135), (22.368234, 120.595295), (22.370585, 120.593577), (22.370976, 120.593278), (22.383213, 120.584085),
    ]
    /// The South-Link Line south-east of Fangliao, toward Jialu (ways
    /// 798047998, 667346634).
    static let southLinkMain: [(Double, Double)] = [
        (22.366257, 120.597341), (22.365776, 120.598206), (22.364792, 120.599957), (22.363, 120.603161),
    ]

    /// The Fangliao sidings: past the line's west end, their leads off the
    /// real track at the north end of the station's ground, past its loops,
    /// and the yard beside the Pingtung Line's track north of the river,
    /// never over it nor near the South-Link Line's own track.
    func testTheDepotSite() throws {
        let sites = RealLineDepotSite.sites(of: Self.id)
        let fangliao = try XCTUnwrap(sites.first)
        XCTAssertEqual(sites.count, 1, "Taitung's overnight sets stand on its own tracks")
        XCTAssertEqual(fangliao.english, "Fangliao Sidings")
        XCTAssertEqual(fangliao.beyond, "枋寮")
        XCTAssertNil(fangliao.stablesFor)
        XCTAssertTrue((4...6).contains(fangliao.sidings), "the data contract's 4 to 6")
        XCTAssertEqual(fangliao.name(in: .english), "Fangliao Sidings")
        XCTAssertEqual(fangliao.name(in: .traditionalChinese), "枋寮留置線")
        XCTAssertEqual(fangliao.name(in: .japanese), "枋寮留置線")
        let overnight = try XCTUnwrap(BundledRealData.railways().branchRuns[RealBranchLine.southLinkNetwork]).overnight
        XCTAssertGreaterThanOrEqual(fangliao.sidings, try XCTUnwrap(overnight["枋寮"]))

        let junction = (fangliao.junction.latitude, fangliao.junction.longitude)
        XCTAssertLessThan(TaitungLineSaleTests.metres(junction, from: Self.fangliaoLine), 15, "the leads leave the real track")
        // Past the station's middle and its loops (some 250 m north-west
        // of it), short of the river bridge (north end 22.370976).
        let station = (22.368247, 120.595286), bridge = (22.370976, 120.593278)
        XCTAssertGreaterThan(TaitungLineSaleTests.metres(junction, station), 250)
        XCTAssertLessThan(junction.0, bridge.0)
        for end in [fangliao.yard.start, fangliao.yard.end] {
            let point = (end.latitude, end.longitude)
            let pingtung = TaitungLineSaleTests.metres(point, from: Self.fangliaoLine)
            XCTAssertGreaterThan(pingtung, 40, "the yard clear of the Pingtung Line's track")
            XCTAssertLessThan(pingtung, 150, "and beside it")
            XCTAssertGreaterThan(point.0, bridge.0, "north of the river")
            XCTAssertGreaterThan(TaitungLineSaleTests.metres(point, from: Self.southLinkMain), 500, "far from the South-Link Line's own track")
        }
    }

    // MARK: - Bought

    /// The South-Link Line is sold by itself, lays its 12 stations with one
    /// stretch of second track (Fangye to Dawu, from and to the first),
    /// each station its tracks, the Fangliao sidings, and runs 8-car
    /// trains.
    func testTheSouthLinkLineBuysCleanlyOnTheRealMap() throws {
        let session = try Self.roundIt()
        let listing = try XCTUnwrap(session.realLineListings.first { $0.bundle.lines.map(\.id) == [Self.id] }, "sold by itself")
        let real = try XCTUnwrap(listing.bundle.lines.first)
        session.perform { (world: inout GameWorld) throws(GameError) -> String in
            world.setUnlimitedFunds(true)
            return ""
        }
        let offer = session.realLineOffer(for: real)
        XCTAssertNil(offer.problem, offer.problem ?? "")
        let acquisition = try XCTUnwrap(offer.acquisition)
        XCTAssertEqual(acquisition.stops.map(\.name), Self.stops)
        XCTAssertEqual(acquisition.cars, 8)
        XCTAssertEqual(acquisition.trains.count, 9)
        let depots = ([acquisition.depot] + (acquisition.moreDepots ?? [])).compactMap { $0?.name }
        XCTAssertEqual(depots, ["枋寮留置線"])

        // The second track: piece 1, leaving the first track short of
        // Fangye and coming back onto it past Dawu, some 23 km.
        let second = acquisition.pieces[1]
        XCTAssertEqual(second.start?.piece, 0, "leaves the first track")
        XCTAssertEqual(second.end?.piece, 0, "comes back onto it")
        let length = (try XCTUnwrap(second.distances.last) - (try XCTUnwrap(second.distances.first))) / RealLineAcquisition.metre
        XCTAssertEqual(length, 23_500, accuracy: 2_000)
        XCTAssertFalse(acquisition.pieces.dropFirst(2).contains { $0.start?.piece == 0 && $0.end?.piece == 0 && $0.nodes.count > 20 },
                       "one stretch of second track")

        XCTAssertTrue(session.acquireRealLine(offer), session.message?.text ?? "")
        let world = session.world
        let bought = try XCTUnwrap(world.acquisition(of: Self.id)?.line.flatMap { world.line(id: $0) })
        XCTAssertEqual(bought.stops.count, 12)
        XCTAssertEqual(bought.assignedTrains.count, 9)
        for trainID in bought.assignedTrains {
            XCTAssertEqual(try XCTUnwrap(world.train(id: trainID)).cars, 8)
        }
        // Each station its tracks: one at Neishi, Fangye and Dawu two
        // main tracks and a loop.
        for stationID in bought.stops {
            let station = try XCTUnwrap(world.station(id: stationID))
            let expected = try XCTUnwrap(Self.tracks[station.name], station.name)
            XCTAssertEqual(world.network.platforms(of: stationID).count, expected, station.name)
        }
        // Five sets in the Fangliao sidings overnight, four at Taitung.
        let depot = try XCTUnwrap(bought.depots.first)
        XCTAssertEqual(world.network.platforms(of: depot).count, 6)
        let taitung = try XCTUnwrap(bought.stops.first { world.station(id: $0)?.name == "臺東" })
        XCTAssertEqual(world.trains.filter { world.stationsStoppedAt(by: $0.id) == [depot] }.count, 5)
        XCTAssertEqual(world.trains.filter { world.stationsStoppedAt(by: $0.id) == [taitung] }.count, 4)
    }

    /// The Taitung Line and the South-Link Line meet at Taitung, the end
    /// of both; bought in either order, Taitung is one station at one
    /// level, no platform laid over another, and both run.
    func testTheTaitungLineAndTheSouthLinkLineShareTaitungInEitherOrder() throws {
        for order in [[RealBranchLine.taitungLine, Self.id], [Self.id, RealBranchLine.taitungLine]] {
            let session = try Self.wholeTaiwan()
            let laidBy = try SharedStationLayoutTests.buy(order, on: session)
            let laid = SharedStationLayoutTests.platforms(of: session.world, laidBy: laidBy)
            XCTAssertEqual(session.world.stations.filter { $0.name == "臺東" }.count, 1, "\(order): one Taitung")
            XCTAssertEqual(SharedStationLayoutTests.stacked(laid, in: session.world), [], "\(order): no stacked platforms")
            XCTAssertEqual(SharedStationLayoutTests.uneven(laid, in: session.world), [], "\(order): Taitung at one level")
            for id in order {
                let line = session.world.acquisition(of: id)?.line.flatMap { session.world.line(id: $0) }
                XCTAssertFalse(line?.assignedTrains.isEmpty ?? true, "\(order): \(id) runs")
            }
        }
    }

    // MARK: - The line alone, bought once and its two days played once (decision 2457)

    /// What the tests ask of a minute of the line's days.
    private struct Look: Sendable {
        /// The trains deadlocked.
        let stuck: [TrainID]
        /// The loops trains stood at to cross another (until 10:00 of the
        /// first day, all that is asked of them).
        let loops: Set<StationID>
        /// The day each run was last sent out on.
        let runDays: [Int64?]
        /// Whether an empty train was on its way out of Taitung.
        let emptyOutOfTaitung: Bool
    }

    /// The line bought alone in a game round it, only read, and its two days
    /// from the purchase: played on past the hour one test asks for while
    /// the next buy their lines.
    private static var alone: GameWorld?
    private static var days: PlayedApart<Look>?
    /// The game round the line and the whole of Taiwan, nothing bought: only
    /// copied once opened.
    private static var round: GameSession?, whole: GameSession?

    override class func tearDown() {
        MainActor.assumeIsolated {
            days?.callOff()
            days = nil
            alone = nil
            round = nil
            whole = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func roundIt() throws -> GameSession {
        let opened = try round ?? game().kept()
        round = opened
        return opened.copy()
    }

    private static func wholeTaiwan() throws -> GameSession {
        let opened = try whole ?? TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic).kept()
        whole = opened
        return opened.copy()
    }

    private static func lineAlone() throws -> GameWorld {
        if let alone { return alone }
        let world = try TimetableCheckupWorlds.taiwan(id, rules: .realistic)
        alone = world
        return world
    }

    private static func twoDays() throws -> PlayedApart<Look> {
        if let days { return days }
        var world = try lineAlone()
        world.setSpeed(.normal)
        let line = try XCTUnwrap(world.lines.first(where: \.hasRuns))
        let taitung = try XCTUnwrap(line.stops.first { world.station(id: $0)?.name == "臺東" })
        let played = PlayedApart(world, until: 2 * GameTime.secondsPerDay) { world, before in
            Look(stuck: world.deadlockedTrains(),
                 loops: before < 10 * 3_600 ? Set(world.trains.compactMap { world.passingPlace(of: $0.id) }) : [],
                 runDays: world.line(id: line.id)?.runDays ?? [],
                 emptyOutOfTaitung: world.trains.contains { $0.isDeadheading && $0.timetable.first?.station == taitung })
        }
        days = played
        return played
    }

    /// Two whole days (48 hours) of the South-Link Line alone under the
    /// realistic rules: no train stands deadlocked for more than ten
    /// minutes, the single stretches' meets included.
    func testTwoDaysWithoutADeadlock() throws {
        let (minutes, world) = try Self.twoDays().all()
        XCTAssertGreaterThanOrEqual(world.clock.now.seconds, 2 * GameTime.secondsPerDay)
        var since: [TrainID: Int64] = [:]
        var worst: (minutes: Int64, train: String, at: Int64) = (0, "", 0)
        for minute in minutes {
            let now = minute.now
            let stuck = Set(minute.look.stuck)
            since = since.filter { stuck.contains($0.key) }
            for train in stuck {
                let from = since[train] ?? now
                since[train] = from
                let minutes = (now - from) / 60
                if minutes > worst.minutes { worst = (minutes, world.train(id: train)?.name ?? "", now) }
            }
        }
        XCTAssertLessThanOrEqual(
            worst.minutes, 10,
            "\(worst.train) deadlocked \(worst.minutes) min, until day \(worst.at / GameTime.secondsPerDay) \(worst.at % GameTime.secondsPerDay / 3_600):\(worst.at % 3_600 / 60)"
        )
    }

    /// Decision 1674: the 08:30 out of Fangliao, which calls nowhere before
    /// Zhiben, is sent out on the first day though trains are coming at it
    /// over the single line, and trains cross at the loops between. Before,
    /// it never found its 80 km free and was dropped at 09:00.
    func testTheMorningExpressOutOfFangliaoCrossesAtALoop() throws {
        let line = try XCTUnwrap(try Self.lineAlone().lines.first(where: \.hasRuns))
        let express = try XCTUnwrap(line.runs.firstIndex { $0.times.first?.departure == 8 * 3_600 + 30 * 60 + 47 })
        let morning = try Self.twoDays().minutes(before: 10 * 3_600)
        XCTAssertEqual(try XCTUnwrap(morning.last).look.runDays[express], 0, "the 08:30 out of Fangliao was not sent out")
        XCTAssertFalse(morning.allSatisfy(\.look.loops.isEmpty), "no train stood at a loop to cross another")
    }

    /// Decision 1752: the 10:14 out of Taitung, whose first call is Zhiben,
    /// is sent though an empty train out of Fangliao's sidings is on its
    /// way to Zhiben's main track: it takes the loop's other track. It was
    /// held at Taitung for that train until it was dropped at 10:44. And
    /// no two trains are let into the single line between two loops from
    /// both ends: with the 10:14 running, the 11:51 out of Fangliao and an
    /// empty train out of Taitung met face to face between Jinlun and
    /// Longxi at 12:34 and stood there for good.
    func testTheMidMorningOutOfTaitungTakesZhibensOtherTrack() throws {
        let world = try Self.lineAlone()
        let line = try XCTUnwrap(world.lines.first(where: \.hasRuns))
        let run = try XCTUnwrap(line.runs.firstIndex { $0.times.first?.departure == 10 * 3_600 + 14 * 60 })
        let played = try Self.twoDays().minutes(before: 13 * 3_600)
        XCTAssertEqual(try XCTUnwrap(played.last).look.runDays[run], 0, "the 10:14 out of Taitung was not sent out")
        let stuck = played.first { !$0.look.stuck.isEmpty }
        XCTAssertNil(stuck.map { minute in
            "\(minute.look.stuck.first.flatMap { world.train(id: $0)?.name } ?? "") at \(minute.now / 3_600):\(minute.now % 3_600 / 60)"
        }, "a train was deadlocked")
    }

    /// Decision 1752: a train with no run to take is not sent the 98 km to
    /// Fangliao's sidings from a full Taitung while a run leaves Taitung
    /// before the next train comes in. On the second morning one left at
    /// 09:58, with the 10:14 and 10:18 due out before the 10:56 arrival,
    /// and stood on Zhiben's loop for 47 minutes on its way.
    func testATrainStaysAtAFullTaitungWhenARunLeavesFirst() throws {
        let played = try Self.twoDays().minutes(before: GameTime.secondsPerDay + 10 * 3_600 + 10 * 60)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(played.last).now, GameTime.secondsPerDay + 10 * 3_600 + 10 * 60)
        let left = played.first { $0.now > GameTime.secondsPerDay + 9 * 3_600 && $0.look.emptyOutOfTaitung }?.now
        XCTAssertNil(left.map { "\($0 % GameTime.secondsPerDay / 3_600):\($0 % 3_600 / 60)" }, "an empty train left a full Taitung on the second morning")
    }

    /// Decision 1674: the rule is for single lines, and this is one: more
    /// than half of its track is the only way between its ends.
    func testTheLineCountsAsASingleLine() throws {
        let world = try Self.lineAlone()
        let line = try XCTUnwrap(world.lines.first(where: \.hasRuns))
        let train = try XCTUnwrap(line.assignedTrains.first.flatMap { world.train(id: $0) })
        var memo = GameWorld.PathMemo()
        XCTAssertTrue(world.isSingleLine(line, length: train.length, memo: &memo))
    }

    /// Decision 1674: a double line is none, though its plans run both
    /// ways along one of its tracks: the Sanyo Shinkansen between Shin-Kobe
    /// and Shin-Osaka, two stations where every train turns round. Counted
    /// as single, its trains waited to cross at loops it does not have, and
    /// 27 runs of its day were not sent.
    func testADoubleLineOfTwoStationsIsNoSingleLine() throws {
        let world = try TimetableCheckupWorlds.taiwan("sanyoshinkansen:SYK", rules: .realistic)
        let line = try XCTUnwrap(world.lines.first(where: \.hasRuns))
        let train = try XCTUnwrap(line.assignedTrains.first.flatMap { world.train(id: $0) })
        var memo = GameWorld.PathMemo()
        XCTAssertFalse(world.isSingleLine(line, length: train.length, memo: &memo))
    }

    /// Every line on sale on the whole of Taiwan bought in one world, the
    /// South-Link and Taitung Lines first, on the real ground and on flat
    /// ground (decision 1268's every-line check, with this line first).
    /// By hand (`EVERY_LINE=1`): it takes minutes. ci.yml's every-line
    /// jobs buy the same lines in the game's order every night
    /// (`TaiwanEveryLineTests`, `TaiwanEveryLineFlatTests`).
    func testEveryTaiwanLineWithTheSouthLinkLineOnTheRealGround() throws {
        try RealLineDualGroundTests.buysEveryLine(of: .taiwan, flat: false, first: [Self.id, RealBranchLine.taitungLine], nightly: true)
    }

    func testEveryTaiwanLineWithTheSouthLinkLineOnFlatGround() throws {
        try RealLineDualGroundTests.buysEveryLine(of: .taiwan, flat: true, first: [Self.id, RealBranchLine.taitungLine], nightly: true)
    }

    /// The South-Link Line's timetable file reads as a day's timetable,
    /// every train calling only at the line's stations, and the game
    /// reads it.
    func testTheTimetableFileReads() throws {
        let schedule = try RealDailySchedule(data: BundledRealData.file("tra-south-link-schedule", "json"))
        XCTAssertEqual(schedule.date, "20261019")
        XCTAssertEqual(schedule.trains.count, 44)
        let operations = try XCTUnwrap(BundledRealData.railways().operations)
        XCTAssertEqual(operations.schedule(forSystem: "tra-south-link")?.trains.count, 44, "the game reads it")
        let names = Set(Self.stops)
        for train in schedule.trains {
            XCTAssertTrue(train.stops.allSatisfy { names.contains($0.name) }, train.number)
        }
    }
}
