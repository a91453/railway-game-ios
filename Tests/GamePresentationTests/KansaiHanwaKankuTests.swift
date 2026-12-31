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
        let simple = try KansaiRailwaysTests.kansai(flat: false, rules: .simple)
        let simpleIds = simple.buyableRealLines.map(\.id)
        XCTAssertTrue(simpleIds.contains("jrwest:R"))
        XCTAssertTrue(simpleIds.contains("jrwest:S"))
        XCTAssertFalse(simpleIds.contains("jrwest:HRK"))
        let simpleOffer = try XCTUnwrap(simple.realLineBundles.first { $0.lines.contains { $0.id == "jrwest:R" } })
        XCTAssertEqual(simpleOffer.lines.map(\.id), ["jrwest:R", "jrwest:S"])

        for flat in [false, true] {
            let session = try KansaiRailwaysTests.kansai(flat: flat, rules: .realistic)
            let realisticBundle = try XCTUnwrap(session.realLineBundles.first { $0.lines.contains { $0.id == "jrwest:R" } })
            XCTAssertEqual(realisticBundle.lines.map(\.id), Self.bundle)

            let offers = Self.bundle.map { id -> RealLineOffer in
                let line = session.buyableRealLines.first { $0.id == id }!
                let offer = session.realLineOffer(for: line)
                XCTAssertNil(offer.problem, "flat=\(flat) \(id)")
                XCTAssertTrue(session.acquireRealLine(offer), "flat=\(flat) \(id): \(session.message?.text ?? "")")
                return offer
            }
            let world = session.world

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
        try RealLineBoughtAgainTests.boughtAgain(Self.bundle, removing: ["jrwest:HRK"]) {
            try KansaiRailwaysTests.kansai(rules: .realistic)
        }
        try Self.allBoughtAgain(Self.bundle)
    }

    /// `bundle`, each line but the last under the next one's trains, taken
    /// up from the last to the first and bought again together: every
    /// platform stands where it stood.
    static func allBoughtAgain(_ bundle: [String]) throws {
        let session = try KansaiRailwaysTests.kansai(rules: .realistic)
        try TimetableCheckupAllBoughtTests.buyAsSold(bundle, in: session)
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
        let offer = session.realLineBundleOffer(for: listed)
        XCTAssertNil(offer.problemText(in: .traditionalChinese), offer.problemText(in: .traditionalChinese) ?? "")
        XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")
        XCTAssertEqual(session.world.network.platforms.count, stood.count)
        XCTAssertEqual(RealLineBoughtAgainTests.moved(RealLineBoughtAgainTests.standing(in: session.world), from: stood), [])
    }

    /// Decision 2416: the Hanwa Line and the Kansai Airport Line both taken
    /// up and bought again under the simple rules too, Hineno Depot is laid
    /// again on its real tracks.
    func testHinenoDepotIsLaidAgainWithBothLines() throws {
        let session = try KansaiRailwaysTests.kansai(rules: .simple)
        let lines = Array(Self.bundle.prefix(2))
        func sidings() -> Int {
            session.world.stations.filter { $0.isDepot && $0.name == "日根野支所" }.reduce(0) { $0 + session.world.network.platforms(of: $1.id).count }
        }
        for time in ["first", "again"] {
            try TimetableCheckupAllBoughtTests.buyAsSold(lines, in: session)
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
        let session = try KansaiRailwaysTests.kansai(rules: .realistic)
        _ = try SharedStationLayoutTests.buy(Array(Self.bundle.prefix(2)), on: session)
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
    /// Tennoji sits 5.0 m above the cutting for Hanwa while Loop and Haruka
    /// stay in the cutting, and Kansai Airport stands cleanly with zero
    /// platform intrusion; Oyamazaki keeps Haruka clear of Hankyu.
    func testTennojiLevelsKansaiAirportAndOyamazakiClearance() throws {
        let session = try KansaiRailwaysTests.kansai(flat: false, rules: .realistic)
        _ = try SharedStationLayoutTests.buy(["osakametro:M", "jrwest:A", "jrwest:O", "hankyu:HK"] + KansaiHanwaKankuTests.bundle, on: session)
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

        // Oyamazaki (~34.892°N): Haruka runs SE of JR Kyoto (-20 m) and clears
        // Hankyu Kyoto Line grade-separated where they cross (3D clearance).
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
        let hrkPts = try edgesNearOyamazaki("jrwest:HRK")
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
        let kixSession = try Map3DKansaiStationsTests.session(start: Map3DKansaiStationsTests.southAirportStart, buying: KansaiHanwaKankuTests.bundle)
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
