import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2612: bought with the JR Kyoto Line of four tracks the company's,
/// Haruka runs on that line's fast pair from past Kyoto to past Suita, and on
/// two tracks of its own, the Umeda Freight Line's, from there to Shin-Osaka,
/// Osaka's underground platforms and Tennoji.
@MainActor
final class KansaiHarukaFastPairTests: XCTestCase {
    private static let kyoto = "jrwest:A", haruka = "jrwest:HRK", bundle = ["jrwest:R", "jrwest:S", "jrwest:HRK"]

    private static func bought(_ bundles: [[String]]) throws -> GameSession {
        let session = try KansaiRailwaysTests.kansai(rules: .realistic)
        for ids in bundles { try TimetableCheckupAllBoughtTests.buyAsSold(ids, in: session) }
        return session
    }

    private static func line(_ id: String, in world: GameWorld) throws -> ServiceLine {
        try XCTUnwrap(world.acquisition(of: id)?.line.flatMap { world.line(id: $0) }, id)
    }

    private static func track(_ id: String, in world: GameWorld) throws -> Set<TrackEdgeID> {
        Set(try XCTUnwrap(world.acquisition(of: id)?.track, id))
    }

    /// How many tracks of `id` pass the Kyoto Line's station `name`, within
    /// 60 m of the middle of one of its platforms.
    static func tracks(of id: String, abreastOf name: String, in world: GameWorld) throws -> Int {
        let metre = RealLineAcquisition.metre, own = try track(kyoto, in: world), line = try line(kyoto, in: world)
        let stop = try XCTUnwrap(line.stops.first { world.station(id: $0)?.name == name }, name)
        let platform = try XCTUnwrap(world.network.platforms(of: stop).first { own.contains($0.edge) }, name)
        let on = try XCTUnwrap(world.trackGeometry(of: platform.edge)).location(at: (platform.start + platform.end) / 2)
        let at = WorldVector(on.position.plan), way = WorldVector(x: Double(on.direction.dx), y: Double(on.direction.dy)).unit
        return RealLineLaying.TrackSamples(try track(id, in: world), in: world).abreast(of: at, way: way, reach: 60 * metre).count
    }

    /// The way Haruka's trains take between Kyoto and Shin-Osaka, each way.
    static func ways(in world: GameWorld) throws -> [[TrackTraversal]] {
        let line = try line(haruka, in: world)
        func stop(_ name: String) throws -> Int { try XCTUnwrap(line.stops.firstIndex { world.station(id: $0)?.name == name }, name) }
        let a = try stop("京都"), b = try stop("新大阪"), length = try XCTUnwrap(line.assignedTrains.first.flatMap { world.train(id: $0)?.length })
        return try [(a, b), (b, a)].map { from, to in
            let route = try XCTUnwrap(line.routePreferences.first { $0.from == from && $0.to == to }, "\(from) to \(to)")
            let paths = world.berths(of: line.stops[from], length: length).compactMap {
                world.preferredPath(from: .onEdge($0.traversal, offset: $0.offset), preference: route, length: length)
            }
            return try XCTUnwrap(paths.min { $0.distance < $1.distance }, "a way from \(from) to \(to)").traversals
        }
    }

    private static func checkShared(_ world: GameWorld, _ label: String, file: StaticString = #filePath, line number: UInt = #line) throws {
        for name in ["西大路", "桂川", "向日町", "山崎", "高槻", "茨木", "千里丘", "岸邊", "吹田"] {
            XCTAssertEqual(try tracks(of: kyoto, abreastOf: name, in: world), 4, "\(label): \(name)", file: file, line: number)
            XCTAssertEqual(try tracks(of: haruka, abreastOf: name, in: world), 0, "\(label): \(name)", file: file, line: number)
        }
        // The Umeda Freight Line's two beside them, turning off.
        XCTAssertEqual(try tracks(of: haruka, abreastOf: "東淀川", in: world), 2, label, file: file, line: number)
        let own = try track(haruka, in: world), theirs = try track(kyoto, in: world), line = try line(kyoto, in: world)
        // The stopping trains' platforms it never runs along, and over 30 km
        // on the other line's track each way.
        let stopping = Set(line.routePreferences.filter { $0.lane != .express }.map(\.platform.edge))
        for way in try ways(in: world) {
            let edges = way.map(\.edge)
            XCTAssertTrue(Set(edges).isSubset(of: own.union(theirs)), label, file: file, line: number)
            XCTAssertTrue(stopping.isDisjoint(with: edges), label, file: file, line: number)
            let shared = edges.filter(theirs.contains).compactMap { world.trackGeometry(of: $0)?.length }.reduce(0, +)
            XCTAssertGreaterThan(Double(shared) / RealLineAcquisition.metre, 30_000, label, file: file, line: number)
        }
        for id in [kyoto] + bundle { try KansaiCorridorChainTests.checkRuns(id, in: world, label, file: file, line: number) }
    }

    /// From past Kyoto to Suita there are the Kyoto Line's four tracks and no
    /// more, and Haruka's trains run on the fast two; its own two go on past
    /// Suita. Removed and bought again they stand where they did.
    func testHarukaRunsOnTheKyotoLinesFastPair() throws {
        let session = try Self.bought([[Self.kyoto], Self.bundle])
        try Self.checkShared(session.world, "bought after")
        // The Kyoto Line stays while Haruka runs on it.
        let host = try Self.line(Self.kyoto, in: session.world).id, guest = try Self.line(Self.haruka, in: session.world)
        XCTAssertEqual(session.lineRemovalRefusal(host), "\(guest.name)的列車行駛在這條線的軌道上，請先刪除\(guest.name)。")
        session.selectLine(guest.id)
        session.removeSelectedLine()
        XCTAssertNil(session.world.line(id: guest.id), session.message?.text ?? "")
        XCTAssertNil(session.lineRemovalRefusal(host))
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.haruka })
        let offer = session.realLineOffer(for: real)
        XCTAssertTrue(session.acquireRealLine(offer), offer.problem ?? session.message?.text ?? "")
        try Self.checkShared(session.world, "bought again")
    }

    /// With the Kyoto Line's trains running, one may hold a place Haruka would
    /// come onto its track at: then the purchase waits for it, and does not lay
    /// Haruka two tracks of its own for good.
    func testBoughtWhileTheKyotoLinesTrainsRun() throws {
        let session = try Self.bought([[Self.kyoto]])
        try session.world.advance(ticks: 8 * 60 + 7)
        let bundle = try XCTUnwrap(session.realLineBundles.first { $0.lines.map(\.id) == Self.bundle })
        var offer = session.realLineBundleOffer(for: bundle), waited = 0
        while let problem = offer.problemText(in: .traditionalChinese), waited < 30 {
            XCTAssertTrue(problem.contains("請等它通過"), problem)
            try session.world.advance(ticks: 1)
            waited += 1
            offer = session.realLineBundleOffer(for: bundle)
        }
        FileHandle.standardError.write(Data("HARUKA_WAITS: \(waited) minutes\n".utf8))
        XCTAssertLessThan(waited, 30)
        XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")
        try Self.checkShared(session.world, "in the morning")
    }

    /// A Haruka on its own two tracks beside the four, as a game saved before
    /// the decision has it, runs on as it was; removed and bought again it is
    /// on the fast pair and the track it left is gone.
    func testAHarukaOfBeforeIsMovedByBuyingItAgain() throws {
        let session = try Self.bought([Self.bundle, [Self.kyoto]])
        session.selectLine(try Self.line(Self.haruka, in: session.world).id)
        session.removeSelectedLine()
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.haruka })
        let offer = session.realLineOffer(for: real)
        XCTAssertTrue(session.acquireRealLine(offer), offer.problem ?? session.message?.text ?? "")
        try Self.checkShared(session.world, "moved")
        XCTAssertEqual(session.world.trackLeft(by: Self.haruka), [])
    }

    /// Beside a Kyoto Line on two tracks, as one bought before decision 2549
    /// is, and where it is bought first, Haruka has its own two, as before.
    func testHarukaKeepsItsOwnTracksWhereThereIsNoFastPair() throws {
        let two = try KansaiRailwaysTests.kansai(rules: .realistic)
        try QuadTrackSpec.$injected.withValue([]) { try TimetableCheckupAllBoughtTests.buyAsSold([Self.kyoto], in: two) }
        try TimetableCheckupAllBoughtTests.buyAsSold(Self.bundle, in: two)
        let before = try Self.bought([Self.bundle, [Self.kyoto]])
        for (session, tracks) in [(two, 2), (before, 4)] {
            let world = session.world
            XCTAssertEqual(try Self.tracks(of: Self.kyoto, abreastOf: "高槻", in: world), tracks)
            XCTAssertEqual(try Self.tracks(of: Self.haruka, abreastOf: "高槻", in: world), 2)
            XCTAssertNil(session.lineRemovalRefusal(try Self.line(Self.kyoto, in: world).id))
            for id in [Self.kyoto] + Self.bundle { try KansaiCorridorChainTests.checkRuns(id, in: world, "\(tracks) tracks") }
        }
    }
}

/// Decision 2612: the Kyoto Line's special rapids and Haruka on one pair of
/// tracks through the morning, in a class of its own for the CI shards.
@MainActor
final class KansaiHarukaFastPairDayTests: XCTestCase {
    /// To one in the afternoon. A whole day was run once, on 2027-01-03, with
    /// Haruka on the pair and on tracks of its own: the same trips, the same
    /// late ones (the table in decision 2612).
    func testAMorningOnOnePairOfTracks() throws {
        let session = try KansaiRailwaysTests.kansai(rules: .realistic), lines = ["jrwest:A", "jrwest:R", "jrwest:S", "jrwest:HRK"]
        try TimetableCheckupAllBoughtTests.buyAsSold(lines, in: session)
        XCTAssertEqual(try KansaiHarukaFastPairTests.tracks(of: "jrwest:HRK", abreastOf: "高槻", in: session.world), 0)
        var world = session.world
        for _ in 0..<(13 * 60) { try world.advance(ticks: 1) }
        XCTAssertEqual(world.deadlockedTrains(), [])
        for (id, least) in [("jrwest:A", 150), ("jrwest:HRK", 25)] {
            let line = try XCTUnwrap(world.acquisition(of: id)?.line)
            let trips = world.tripLog.filter { $0.line == line && !$0.isDeadhead && !$0.isInterrupted && $0.arrival != nil }
            let late = trips.filter { ($0.delay ?? 0) > 2 * GameTime.secondsPerMinute }
            FileHandle.standardError.write(Data("HARUKA_DAY: \(id) late \(late.count) of \(trips.count), worst \(trips.compactMap(\.delay).max() ?? 0) s\n".utf8))
            XCTAssertGreaterThan(trips.count, least, id)
            XCTAssertEqual(late.count, 0, id)
        }
    }
}
