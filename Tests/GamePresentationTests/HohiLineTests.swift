import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1144 (HOHI-LINE): JR Kyushu's Hohi Line from Kumamoto over Aso
/// to Oita, the second conventional JR line on Japan's map, in the
/// Relay Kamome's system (`jrkyushu`) but sold by itself: single track,
/// wired only from Kumamoto to Higo-Ozu, run by the KiHa 185 and the
/// ASO BOY! (decision 1152, continued) to JR
/// Kyushu's timetable of its limited expresses. Its day's
/// lateness is the checkup's (`TimetableCheckupAllBoughtTests.testHohiLine`).
@MainActor
final class HohiLineTests: XCTestCase {
    static let id = "jrkyushu:HH"
    static let stops = ["熊本", "新水前寺", "肥後大津", "瀨田", "立野", "阿蘇", "宮地", "波野", "豐後荻", "豐後竹田", "緒方", "三重町", "大分"]
    /// The loops where the limited expresses meet, which none calls at.
    static let passed: Set = ["瀨田", "波野"]

    /// Its thirteen stations with their English names, on 1,067 mm track;
    /// the Kyushu Odan Express three times each way from end to end, the
    /// ASO BOY! twice each way from Kumamoto to Miyaji, at the timetable's
    /// times, every train passing Seta and Namino.
    func testThePackHasTheLine() throws {
        XCTAssertEqual(FukuokaRailwaysTests.open.issues, [])
        let railways = try FukuokaRailwaysTests.railways()
        let lines = railways.lines.filter { $0.lineKey == "jrkyushu|HH" }
        XCTAssertFalse(lines.isEmpty)
        XCTAssertTrue(lines.allSatisfy { $0.system.id == "jrkyushu" })
        let stations = railways.stations.filter { $0.system.id == "jrkyushu" && Self.stops.contains($0.chinese) }
        XCTAssertEqual(stations.map(\.chinese).sorted(), Self.stops.sorted())
        XCTAssertEqual(stations.first { $0.chinese == "豐後竹田" }?.english, "Bungo-Taketa")
        XCTAssertEqual(stations.first { $0.chinese == "豐後竹田" }?.japanese, "豊後竹田")
        XCTAssertEqual(stations.first { $0.chinese == "肥後大津" }?.english, "Higo-Ozu")
        XCTAssertEqual(stations.first { $0.chinese == "波野" }?.english, "Namino")

        let runs = try XCTUnwrap(railways.metroRuns[Self.id])
        XCTAssertEqual(runs.stops, Self.stops)
        let real = runs.runs.filter { !$0.positioning }
        XCTAssertEqual(real.count, 10)
        let whole = real.filter { $0.calls.count == Self.stops.count }
        XCTAssertEqual(whole.count, 6, "the Kyushu Odan Express, three each way")
        let miyaji = real.filter { [$0.calls.first?.station, $0.calls.last?.station].contains("宮地") }
        XCTAssertEqual(miyaji.count, 4, "the ASO BOY!, two each way")
        XCTAssertTrue(miyaji.allSatisfy { [$0.calls.first?.station, $0.calls.last?.station].contains("熊本") })
        // Every train passes Seta and Namino but where it waits there for
        // one the other way: the ASO BOY! 1, the Odan 3 and the Odan 6.
        XCTAssertTrue(real.allSatisfy { Set($0.passes).isSubset(of: Self.passed) })
        let waits = real.flatMap { run in run.calls.map(\.station).filter { Self.passed.contains($0) && !run.passes.contains($0) } }
        XCTAssertEqual(waits.sorted(), ["波野", "波野", "瀨田"])
        // The Kyushu Odan 1 leaves Kumamoto at 8:25 and reaches Oita at
        // 11:49 (the 2026-03-14 timetable).
        let first = try XCTUnwrap(whole.first { $0.calls.first?.station == "熊本" && $0.calls.first?.departure == 8 * 3600 + 25 * 60 })
        XCTAssertEqual(first.calls.last?.arrival, 11 * 3600 + 49 * 60)

        XCTAssertEqual(TrackGauge.ofRealLine(Self.id), .cape)
        XCTAssertTrue(RealBranchLine.singleTrackUrban.contains(Self.id))
        let bundles = try FukuokaRailwaysTests.fukuoka().realLineListings.map { $0.bundle.lines.map(\.id) }
            .filter { $0.contains(Self.id) }
        XCTAssertEqual(bundles, [[Self.id]], "sold by itself")
    }

    /// Bought alone from a new game begun round Kumamoto: sets of four cars on 1,067 mm
    /// track, its thirteen stations, and a whole day with every train sent and
    /// none in a deadlock.
    func testTheLineIsBoughtAloneAndRunsItsDay() throws {
        let session = try FukuokaRailwaysTests.fukuoka(start: 2, balance: RelayKamomeTests.everyLine)
        let listing = try XCTUnwrap(session.realLineListings.first { $0.bundle.lines.map(\.id) == [Self.id] }, "sold by itself")
        XCTAssertTrue(listing.isBuyable)

        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id })
        XCTAssertEqual(real.cars, 4, "the ASO BOY!'s four")
        let offer = session.realLineOffer(for: real)
        XCTAssertNil(offer.problem)
        let acquisition = try XCTUnwrap(offer.acquisition)
        XCTAssertEqual(acquisition.cars, 4)
        XCTAssertTrue(session.acquireRealLine(offer), session.message?.text ?? "")

        let world = session.world
        let bought = try XCTUnwrap(world.acquisition(of: Self.id))
        let line = try XCTUnwrap(world.line(id: try XCTUnwrap(bought.line)))
        XCTAssertFalse(line.isHighSpeed)
        XCTAssertEqual(line.stops.compactMap { world.station(id: $0)?.name }.sorted(), Self.stops.sorted())
        XCTAssertEqual(line.runs.count, 10)
        for id in line.trains {
            XCTAssertEqual(try XCTUnwrap(world.train(id: id)).cars, 4)
        }
        let track = Set(try XCTUnwrap(bought.track))
        XCTAssertEqual(Set(world.network.edges.filter { track.contains($0.id) }.map(\.gauge)), [.cape])

        var played = world
        var stuck = 0
        var drawn = Set<String>()
        for _ in 0..<(24 * 60) {
            try played.advance(ticks: 1)
            if !played.deadlockedTrains().isEmpty { stuck += 1 }
            drawn.formUnion(RealLineStock.setKeys(in: played).values)
        }
        XCTAssertEqual(stuck, 0, "minutes of the day with a deadlock")
        // Decision 1152 (continued): drawn as the Kyushu Odan's KiHa 185,
        // and on the ASO BOY!'s runs as the ASO BOY!.
        XCTAssertEqual(drawn, [Map3DKyushuKiha185.key, Map3DKyushuAsoboy.key])
        let after = try XCTUnwrap(played.line(id: line.id))
        XCTAssertEqual(zip(after.runs, after.runDays).filter { $0.1 != nil }.count, 10, "every run of the day sent")
    }

    /// A game on the map laid before decision 1115, whose east edge is at
    /// 131.33° E, does not hold Bungo-Taketa or Oita: the line is not
    /// offered there.
    func testAnOldMapIsNotOfferedTheLine() throws {
        let session = try KyushuShinkansenOldMapTests.oldFukuoka()
        let listing = session.realLineListings.first { $0.bundle.lines.contains { $0.id == Self.id } }
        XCTAssertFalse(listing?.isBuyable ?? false)
    }
}
