import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// SHINKANSEN-SALE (decision 975) & KYUSHU-SHINKANSEN-KAGOSHIMA (decision
/// 1082): the unified 12-station Kyushu Shinkansen from Hakata to
/// Kagoshima-Chuo, on sale by itself: its data in the map pack, the line
/// bought alone with its two real depots (Kumamoto General Rolling Stock
/// Depot at Tomiai and Sendai Sidings, retiring the temporary Kumamoto yard
/// and split `KS2` line), all twelve stations' real platforms, and its day.
/// Bought with the subway's lines, its Hakata stands on its viaduct over
/// theirs (`SharedStationLayoutKyushuTests.testTheKyushuShinkansensHakataStandsOverTheSubways`);
/// its day's lateness is the checkup's
/// (`TimetableCheckupAllBoughtTests.testFukuokaShinkansen`).
@MainActor
final class KyushuShinkansenTests: XCTestCase {
    static let id = "kyushushinkansen:KS"
    private static let metre = Double(WorldCoordinate.unitsPerMetre)
    static let stops = [
        "博多", "新鳥栖", "久留米", "筑後船小屋", "新大牟田", "新玉名",
        "熊本", "新八代", "新水俁", "出水", "川內", "鹿兒島中央",
    ]
    /// Decision 995 & decision 1082: each of the twelve stations' real
    /// platforms: tracks, islands and side platforms.
    /// Hakata 島式 3 面 6 線, Shin-Tosu 島式 2 面 4 線, Chikugo-Funagoya
    /// 2 面 3 線 (1 island + 1 side), Kumamoto 島式 2 面 4 線 (real
    /// intermediate layout, temporary yard retired), Shin-Minamata 2 面 3 線
    /// (1 island + 1 side), Kagoshima-Chuo 島式 2 面 4 線 (head-end
    /// terminal), the others 相対式 2 面 2 線 (Sendai at ground level).
    static let real: [String: (tracks: Int, islands: Int, sides: Int)] = [
        "博多": (6, 3, 0), "新鳥栖": (4, 2, 0), "久留米": (2, 0, 2), "筑後船小屋": (3, 1, 1),
        "新大牟田": (2, 0, 2), "新玉名": (2, 0, 2), "熊本": (4, 2, 0), "新八代": (2, 0, 2),
        "新水俁": (3, 1, 1), "出水": (2, 0, 2), "川內": (2, 0, 2), "鹿兒島中央": (4, 2, 0),
    ]

    /// Japan's map has five systems; JR Kyushu's Shinkansen system has the
    /// unified 12-station Kyushu Shinkansen (`KS`) and the Nishi-Kyushu
    /// Shinkansen (`NK`), with `KS2` and the temporary Kumamoto yard retired.
    func testThePackHasTheLine() throws {
        XCTAssertEqual(OverseasMap.fukuoka.systems, ["fksubway", "kyushushinkansen", "jrkyushu", "sanyoshinkansen", "kumamotocity", "nagasakitram", "kagoshimatram", "kitakyushumonorail"], "the Relay Kamome's own system since decision 1028, the Sanyo Shinkansen's since 1029, the Kumamoto City Tram's since 1041, the Nagasaki and Kagoshima trams' since 1102 and 1119, the Kitakyushu Monorail's since 1272")
        XCTAssertEqual(OverseasMap.map(ofSystem: "kyushushinkansen"), .fukuoka)
        XCTAssertEqual(OverseasMap.map(ofSystem: "fksubway"), .fukuoka)
        XCTAssertNil(OverseasMap.map(ofSystem: "thsr_sched"), "Taiwan's are on no overseas map")
        for map in OverseasMap.allCases {
            XCTAssertEqual(map.systems.first, map.system, "\(map)")
        }

        XCTAssertEqual(FukuokaRailwaysTests.open.issues, [])
        let railways = try FukuokaRailwaysTests.railways()
        XCTAssertEqual(
            Set(railways.lines.filter { $0.system.id == "kyushushinkansen" }.map(\.lineKey)),
            ["kyushushinkansen|KS", "kyushushinkansen|NK"]
        )
        let stations = railways.stations.filter { $0.system.id == "kyushushinkansen" && Self.stops.contains($0.chinese) }
        XCTAssertEqual(stations.map(\.chinese).sorted(), Self.stops.sorted())
        XCTAssertEqual(stations.first { $0.chinese == "博多" }?.english, "Hakata")
        XCTAssertEqual(stations.first { $0.chinese == "熊本" }?.english, "Kumamoto")
        XCTAssertEqual(stations.first { $0.chinese == "出水" }?.english, "Izumi")
        XCTAssertEqual(stations.first { $0.chinese == "川內" }?.english, "Sendai")
        XCTAssertEqual(stations.first { $0.chinese == "鹿兒島中央" }?.english, "Kagoshima-Chuo")
        XCTAssertTrue(stations.allSatisfy { $0.english != nil })

        let runs = try XCTUnwrap(railways.metroRuns[Self.id])
        XCTAssertEqual(runs.stops, Self.stops)
        XCTAssertEqual(runs.runs.filter { !$0.positioning }.count, 108)
        XCTAssertEqual(runs.runs.filter(\.positioning).count, 0, "balanced timetable with no positioning runs")
        XCTAssertEqual(runs.overnight, ["博多": 1, "川內": 1, "熊本": 7, "鹿兒島中央": 4])
        XCTAssertEqual(runs.tracks["博多"], 6)
        XCTAssertEqual(runs.tracks["新鳥栖"], 4)
        XCTAssertEqual(runs.tracks["筑後船小屋"], 3)
        XCTAssertEqual(runs.tracks["熊本"], 4)
        XCTAssertEqual(runs.tracks["新水俁"], 3)
        XCTAssertEqual(runs.tracks["鹿兒島中央"], 4)

        XCTAssertEqual(TrackGauge.ofRealLine(Self.id), .shinkansen)
        // Decision 1279: and the Hakata General Depot, where Hakata's sets
        // stand overnight.
        XCTAssertEqual(RealLineDepotSite.sites(of: Self.id).map(\.chinese), ["熊本綜合車輛所", "川內留置線", "博多綜合車輛所"])
    }

    /// Decision 1781 (REAL-LINE-PLATFORM-LENGTH-TRUE-SCALE): with real car
    /// lengths every train type's platform holds its whole train (not only
    /// high-speed sets); without real car lengths every type keeps a car more
    /// than its trains at the standard 16 m car length.
    func testAHighSpeedPlatformIsAsLongAsItsTrain() {
        let car = Train.carLength
        for type in [TrainType?.none, .a, .b, .c] {
            XCTAssertEqual(RealBranchLine.platformLength(cars: 6, of: type, real: false), 7 * car, "\(String(describing: type)) false")
            XCTAssertEqual(
                RealBranchLine.platformLength(cars: 6, of: type, real: true),
                max(7 * car, 6 * Train.carPitch(of: type, real: true)),
                "\(String(describing: type)) true"
            )
        }
        XCTAssertEqual(RealBranchLine.platformLength(cars: 8, of: .highSpeed, real: false), 9 * car)
        XCTAssertEqual(RealBranchLine.platformLength(cars: 8, of: .highSpeed, real: true), 200 * WorldCoordinate.unitsPerMetre, "eight 25 m cars")
    }

    /// Decision 1767 (TOMIAI-LEAD-OVER-GRADE): the wye of the Kumamoto
    /// General Depot at Tomiai stands 2.2 km from its yard's platforms,
    /// beyond a depot's own 3 % (``RealLineDepotLayout/depotGradeReach``),
    /// so its arms keep the line's 25 ‰: the arm off the second track fell
    /// 28 ‰ (13.8 m to 10.9 m in 106 m, at 32.7165, 130.6742). The
    /// placement audit's R4 on the line bought alone finds nothing over.
    func testTheTomiaiWyeKeepsTheLinesGrade() throws {
        let session = try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: real)), session.message?.text ?? "")
        let world = session.world
        let depots = world.stations.filter(\.isDepot).map(\.name)
        XCTAssertTrue(depots.contains("熊本綜合車輛所"), "\(depots)")
        let steep = Map3DPlacementAuditTests.overGrade(world: world, snapshot: world.railwaySnapshot(), grades: [Self.id: real.rulingGrade])
        XCTAssertEqual(steep, [], "edges over the line's grade away from a depot")
    }

    /// Bought alone from a new game's four tiles round central Fukuoka:
    /// all twelve stations with their real platforms (Sendai at ground level,
    /// the other eleven on viaducts; 400 m at Hakata, 200 m elsewhere), the
    /// two real depots (Tomiai 10 sidings, Sendai Sidings 5 sidings), thirteen
    /// high-speed sets on Shinkansen track at 260 km/h, official fares, and a
    /// whole day with all 108 runs sent and zero deadlocks.
    func testTheLineIsBoughtAloneAndRunsItsDay() throws {
        let session = try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)
        let listing = try XCTUnwrap(session.realLineListings.first { $0.bundle.lines.contains { $0.id == Self.id } })
        XCTAssertEqual(listing.bundle.lines.map(\.id), [Self.id], "unified line sold by itself")
        XCTAssertTrue(listing.isBuyable)
        // Decision 1115: the map re-centred to take in Yamaguchi, so the
        // first land's four tiles lie anew round Fukuoka (decision 1070: 3,241 m).
        XCTAssertEqual(Double(listing.metres), 11_156, accuracy: 50, "Hakata, from the middle of the first land")
        XCTAssertEqual(session.world.mapExpansion?.owned.count, 4)

        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id })
        XCTAssertEqual(real.cars, 8, "the N700's eight")
        XCTAssertEqual(real.trainType, .highSpeed)
        let offer = session.realLineOffer(for: real)
        XCTAssertNil(offer.problem)
        let acquisition = try XCTUnwrap(offer.acquisition)
        XCTAssertEqual(acquisition.trains.count, 13)
        XCTAssertEqual(acquisition.cars, 8)
        XCTAssertEqual(acquisition.trainType, .highSpeed)
        let depots = ([acquisition.depot].compactMap { $0 }) + (acquisition.moreDepots ?? [])
        // Decision 1990: Kumamoto General's on its real tracks, laid as
        // Hakata General's is after the line's own yards (decision 1714).
        XCTAssertEqual(depots.map(\.name), ["川內留置線", "熊本綜合車輛所", "博多綜合車輛所"])
        XCTAssertEqual(depots.map(\.platforms.count), [5, 10, 5])
        // Decision 1279: the Hakata General Depot's sidings hold a 16-car
        // Sanyo Shinkansen set, twice the line's own.
        let eight = RealBranchLine.platformLength(cars: 8, of: .highSpeed, real: session.world.realCarLengths)
        let sixteen = RealBranchLine.platformLength(cars: 16, of: .highSpeed, real: session.world.realCarLengths)
        XCTAssertEqual(depots.map(\.length), [eight, eight, sixteen])
        XCTAssertTrue(session.acquireRealLine(offer), session.message?.text ?? "")

        let world = session.world
        let bought = try XCTUnwrap(world.acquisition(of: Self.id))
        let line = try XCTUnwrap(world.line(id: try XCTUnwrap(bought.line)))
        XCTAssertTrue(line.isHighSpeed, "high-speed fares and long trips (decision 168)")
        XCTAssertEqual(line.stops.compactMap { world.station(id: $0)?.name }.sorted(), Self.stops.sorted())
        XCTAssertEqual(line.trains.count, 13)
        XCTAssertEqual(line.runs.count, 108)
        XCTAssertEqual(line.depots.compactMap { world.station(id: $0)?.name }, ["川內留置線", "熊本綜合車輛所", "博多綜合車輛所"])
        for id in line.trains {
            let train = try XCTUnwrap(world.train(id: id))
            XCTAssertEqual(train.type, .highSpeed, train.name)
            XCTAssertEqual(train.cars, 8, train.name)
            XCTAssertEqual(train.performance.topSpeed, 260, train.name)
            XCTAssertTrue(train.performance.isHighSpeed, train.name)
        }
        let track = Set(try XCTUnwrap(bought.track))
        XCTAssertEqual(Set(world.network.edges.filter { track.contains($0.id) }.map(\.gauge)), [.shinkansen])

        // Eleven stations on viaducts and Sendai on the ground; 400 m at Hakata
        // (for 16-car Sanyo Shinkansen), 200 m at the other eleven.
        var tracks: [String: Int] = [:]
        for stop in line.stops {
            let name = try XCTUnwrap(world.station(id: stop)?.name)
            let platforms = world.network.platforms(of: stop)
            tracks[name] = platforms.count
            for platform in platforms {
                XCTAssertEqual(Double(platform.end - platform.start) / Self.metre, name == "博多" ? 400 : 200, accuracy: 0.5, name)
            }
            let over = SharedStationLayoutTests.overGround(stop, in: world)
            if name == "川內" {
                XCTAssertTrue(over.allSatisfy { $0 < 8 }, "\(name): ground station, \(over) m over the ground")
            } else {
                XCTAssertTrue(over.allSatisfy { $0 > 8 && $0 < 30 }, "\(name): on the viaduct, \(over) m over the ground")
            }
        }
        XCTAssertEqual(tracks, Self.real.mapValues(\.tracks))

        // Decision 995 & 1082: every station's real islands and side platforms drawn in 3D.
        let snapshot = world.railwaySnapshot()
        let shared = Map3DSharedBuild()
        for stop in line.stops {
            let station = try XCTUnwrap(world.station(id: stop))
            let frame = Map3DScene.frame(world: world, focus: (x: Double(station.location.x), y: Double(station.location.y)))
            var builder = Map3DScene.Builder(originX: frame.originX, originY: frame.originY, region: frame.region, world: world)
            builder.shared = shared
            builder.addPlatforms(snapshot, suppressed: [:])
            let laid = builder.state.platforms.laidPlatforms.filter { $0.station == stop }
            let drawn = (islands: laid.count { $0.island } / 2, sides: laid.count { !$0.island })
            let real = try XCTUnwrap(Self.real[station.name])
            XCTAssertEqual(laid.count, real.tracks, "\(station.name): a platform beside every track")
            XCTAssertTrue(drawn == (real.islands, real.sides), "\(station.name): \(drawn) drawn, \(real) real")
        }
        XCTAssertEqual(line.depots.map { world.network.platforms(of: $0).count }, [5, 10, 5])

        // All 66 station-pair official 2025-04-01 fares populated in GameWorld.
        XCTAssertEqual(world.accounts.highSpeedFares.count, 66)

        // Its day: every run sent, no minute with a train in a deadlock.
        var played = world
        var stuck = 0
        for _ in 0..<(24 * 60) {
            try played.advance(ticks: 1)
            if !played.deadlockedTrains().isEmpty { stuck += 1 }
        }
        XCTAssertEqual(stuck, 0, "minutes of the day with a deadlock")
        let after = try XCTUnwrap(played.line(id: line.id))
        XCTAssertEqual(zip(after.runs, after.runDays).filter { $0.1 != nil }.count, 108, "every run of the day sent")
    }
}
