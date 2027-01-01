import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2426: where a station landmark's own platform is beside the
/// game's track, and where people can stand on it
/// (``Map3DStationDecks``): on platforms made up for it, and on every
/// station landmark that leaves the game's platforms out, printed a line a
/// station. The waiting crowds stand by it (decision 2438), and the strips to
/// the trains end at it (decision 2442).
@MainActor
final class Map3DStationDecksTests: XCTestCase {
    private typealias Decks = Map3DStationDecks
    private typealias Builder = Map3DScene.Builder

    // MARK: - Platforms made up for it

    /// Boxes beside a straight track 100 m long, its rails 5 m up, running
    /// north: metres along it, metres to its right (left below 0) and metres
    /// over the rails.
    private struct Boxes {
        var vertices: [Map3DVertex] = [], indices: [UInt32] = []

        mutating func add(_ along: ClosedRange<Float>, _ across: ClosedRange<Float>, _ up: ClosedRange<Float>, colour: UInt32 = 7) {
            let (x0, x1, y0, y1) = (across.lowerBound, across.upperBound, up.lowerBound + 5, up.upperBound + 5)
            let (z0, z1) = (-along.upperBound, -along.lowerBound)
            func face(_ corners: [(Float, Float, Float)], _ normal: (Float, Float, Float)) {
                let first = UInt32(vertices.count)
                vertices += corners.map { Map3DVertex(Map3DPoint($0.0, $0.1, $0.2), normal: Map3DPoint(normal.0, normal.1, normal.2), color: colour) }
                indices += [0, 1, 2, 0, 2, 3].map { first + $0 }
            }
            face([(x0, y1, z1), (x1, y1, z1), (x1, y1, z0), (x0, y1, z0)], (0, 1, 0))
            face([(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)], (0, -1, 0))
            face([(x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)], (-1, 0, 0))
            face([(x1, y0, z1), (x1, y0, z0), (x1, y1, z0), (x1, y1, z1)], (1, 0, 0))
            face([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], (0, 0, 1))
            face([(x1, y0, z0), (x0, y0, z0), (x0, y1, z0), (x1, y1, z0)], (0, 0, -1))
        }

        func reading(side: Float = 1, tracks: [Float] = []) throws -> Map3DStationDecks.Reading? {
            let path = try XCTUnwrap(Map3DStreetLife.Path([Map3DPoint(0, 5, 0), Map3DPoint(0, 5, -100)]))
            return Map3DStationDecks.reading(along: path, side: side, surfaces: Map3DDeckSurfaces(Map3DMesh(vertices: vertices, indices: indices), heights: 5...9),
                                             tracks: ([0] + tracks).map { (Map3DPoint($0, 5, 50), Map3DPoint($0, 5, -150)) })
        }
    }

    private func clear(_ reading: Map3DStationDecks.Reading, _ low: Float, _ high: Float, line: UInt = #line) throws {
        let clear = try XCTUnwrap(reading.clear, line: line)
        XCTAssertEqual(clear.lowerBound, low, accuracy: 0.1, line: line)
        XCTAssertEqual(clear.upperBound, high, accuracy: 0.1, line: line)
    }

    func testAProbeFindsTheDeckBesideTheRails() throws {
        var boxes = Boxes()
        boxes.add(0...100, 1.9...5.9, 0...1.15, colour: 42)
        let found = try XCTUnwrap(try boxes.reading())
        XCTAssertEqual(found.side, 1)
        XCTAssertEqual(found.top, 1.15, accuracy: 0.05)
        XCTAssertEqual(found.modelEdge.count, 51)
        for edge in found.modelEdge { XCTAssertEqual(try XCTUnwrap(edge), 1.9, accuracy: 0.01) }
        try clear(found, 2.5, 5.3)
        XCTAssertEqual(found.run, 0...100)
        XCTAssertEqual(found.colour, 42)
        XCTAssertNil(try Boxes().reading(), "nothing there")
    }

    /// People stand no wider than a metre either side of their line.
    func testTheCrowdIsNoWiderThanTheGames() {
        func deck(_ clear: ClosedRange<Float>?, side: Float = -1, edges: [Float?] = [1.9]) -> StationDeck {
            StationDeck(station: StationID(rawValue: 1), edge: .edge(1), landmark: "", side: side, top: 1.15, modelEdge: edges,
                        clear: clear, run: 0...20, colour: 0)
        }
        XCTAssertEqual(deck(2.5...5.3).crowd?.offset ?? 0, -3.9, accuracy: 0.001)
        XCTAssertEqual(deck(2.5...5.3).crowd?.half ?? 0, 1.0, accuracy: 0.001)
        XCTAssertEqual(deck(2.5...3.1).crowd?.half ?? 0, 0.3, accuracy: 0.001)
        XCTAssertNil(deck(nil).crowd)
        XCTAssertNil(deck(2.5...3.1).refusal)
        XCTAssertEqual(deck(nil).refusal, .noRoom)
        XCTAssertEqual(deck(nil, edges: [nil, 5.2]).refusal, .tooFar)
    }

    /// A row of columns down the middle: people stand between it and the
    /// track, half a person and 0.6 m short of it.
    func testColumnsNarrowTheClearBand() throws {
        var boxes = Boxes()
        boxes.add(0...100, 1.9...7.9, 0...1.15)
        for at in stride(from: Float(5), to: 100, by: 9) { boxes.add(at...(at + 0.4), 4.7...5.1, 1.15...4) }
        let found = try XCTUnwrap(try boxes.reading())
        try clear(found, 2.5, 4.7 - 0.3 - 0.6)
        XCTAssertEqual(found.run, 0...100)
    }

    func testAWallLeavesNoCrowd() throws {
        var boxes = Boxes()
        boxes.add(0...100, 1.9...7.9, 0...1.15)
        boxes.add(0...100, 2.9...3.1, 1.15...4)
        let found = try XCTUnwrap(try boxes.reading())
        XCTAssertNil(found.clear, "the people behind the wall")
        XCTAssertEqual(try XCTUnwrap(found.modelEdge[20]), 1.9, accuracy: 0.01)
    }

    /// People wait behind the doors along the edge, and under a roof.
    func testDoorsAtTheEdgeAndARoofLeaveTheRoom() throws {
        var boxes = Boxes()
        boxes.add(0...100, 1.9...5.9, 0...1.15)
        boxes.add(0...100, 1.95...2.1, 1.15...2.5)
        boxes.add(0...100, 1.9...5.9, 3.3...3.5)
        try clear(try XCTUnwrap(try boxes.reading()), 2.5, 5.3)
        boxes.add(0...100, 2.2...2.4, 1.15...2.5)
        try clear(try XCTUnwrap(try boxes.reading()), 2.7, 5.3)
    }

    func testTheDeckOnTheOtherSideIsFound() throws {
        var boxes = Boxes()
        boxes.add(0...100, -5.9 ... -1.9, 0...1.15)
        let found = try XCTUnwrap(try boxes.reading(side: 1))
        XCTAssertEqual(found.side, -1)
        XCTAssertEqual(try XCTUnwrap(found.modelEdge[0]), 1.9, accuracy: 0.01)
        // One past the next track is not this one's while there is one here.
        boxes.add(0...100, 5.9...7.9, 0...1.15)
        XCTAssertEqual(try XCTUnwrap(try boxes.reading(side: 1)).side, -1)
        // With one on each side, the game's.
        boxes.add(0...100, 1.9...4.9, 0...1.15)
        XCTAssertEqual(try XCTUnwrap(try boxes.reading(side: 1)).side, 1)
        XCTAssertEqual(try XCTUnwrap(try boxes.reading(side: -1)).side, -1)
    }

    /// Steps up from a table 0.1 m over the rails to the platform, and a
    /// centimetre's sliver at the cut: none of them is its edge.
    func testStepsAndLowTablesAreNotADeck() throws {
        var low = Boxes()
        low.add(0...100, 1.9...7.9, 0...0.1)
        XCTAssertNil(try low.reading())
        low.add(0...40, 1.9...5.9, 0...1.15)
        for step in 0..<6 { low.add((40 + Float(step) * 0.3)...(40.3 + Float(step) * 0.3), 1.9...5.9, 0...(1.0 - Float(step) * 0.15)) }
        low.add(50...100, 1.7...1.71, 0...1.15)
        let found = try XCTUnwrap(try low.reading())
        XCTAssertEqual(found.top, 1.15, accuracy: 0.05)
        XCTAssertTrue(found.modelEdge[0...20].allSatisfy { $0 != nil })
        XCTAssertTrue(found.modelEdge[21...].allSatisfy { $0 == nil }, "\(found.modelEdge)")
        XCTAssertLessThanOrEqual(found.run.upperBound, 40)
    }

    /// Three stretches between walls right across: one place to stand, the
    /// longest.
    func testOnlyTheLongestStretchIsTaken() throws {
        var boxes = Boxes()
        boxes.add(0...100, 1.9...5.9, 0...1.15)
        for wall: Float in [25, 71] { boxes.add(wall...(wall + 0.4), 1.9...5.9, 1.15...4) }
        let found = try XCTUnwrap(try boxes.reading())
        XCTAssertEqual(found.run, 28...68)
        // And none where the longest is under 20 m.
        for wall: Float in [15, 41, 55, 85] { boxes.add(wall...(wall + 0.4), 1.9...5.9, 1.15...4) }
        XCTAssertNil(try XCTUnwrap(try boxes.reading()).clear)
    }

    /// A station bought by itself, its platforms along track beds with no
    /// track: nobody waits there.
    func testNobodyStandsBesideAnEmptyTrackBed() throws {
        var boxes = Boxes()
        boxes.add(0...100, 5.3...9, 0...1.15)
        let found = try XCTUnwrap(try boxes.reading())
        XCTAssertNil(found.clear)
        XCTAssertEqual(try XCTUnwrap(found.modelEdge[0]), 5.3, accuracy: 0.01)
    }

    /// An island is shared down the middle, and no one is within 2.2 m of
    /// either track.
    func testAnIslandIsSharedDownTheMiddle() throws {
        var boxes = Boxes()
        boxes.add(0...100, 1.6...7.4, 0...1.15)
        try clear(try XCTUnwrap(try boxes.reading(tracks: [9])), 2.2, 4.5)
        try clear(try XCTUnwrap(try boxes.reading()), 2.2, 6.8)
    }

    // MARK: - The station landmarks

    /// The kinds of the crowd's plan: whether every platform of the game's
    /// or only the raised are left out, and whether the model's own are kept
    /// whole; the last is a forecourt.
    private static func kind(_ landmark: Map3DLandmarkRegistration) -> String {
        guard let station = landmark.station, !landmark.id.hasSuffix("-grounds") else { return "戊" }
        return switch (station.suppressesPlatforms, station.ownsPlatforms) {
        case (.all, true): "甲"
        case (.elevated, true): "乙"
        case (.all, false): "丙"
        default: "丁"
        }
    }

    private static var landmarks: [Map3DLandmarkRegistration] {
        Map3DLandmarkRegistry.landmarks.filter { ($0.station?.suppressesPlatforms ?? .none) != .none }
    }

    /// The track and platforms round `landmark`, as the scene lays them;
    /// `region`: of the chunks' block, in metres from it.
    static func built(_ landmark: Map3DLandmarkRegistration, in session: GameSession,
                              region: (west: Double, north: Double, east: Double, south: Double) = (-500, -500, 500, 500)) throws -> (Map3DScene.Builder, RailwaySnapshot, RealWorldFrame) {
        let world = session.world, frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude), metre = Double(WorldCoordinate.unitsPerMetre)
        var builder = Builder(originX: at.x.rounded(), originY: at.y.rounded(),
                              region: WorldRegion(minX: at.x + region.west * metre, minY: at.y + region.north * metre,
                                                  maxX: at.x + region.east * metre, maxY: at.y + region.south * metre),
                              world: world, heights: session.heights)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround(water: true)
        _ = builder.addTrack(snapshot)
        builder.state.realTrains.realTrackLines = Map3DScene.realTrains(world: world, railways: session.railways, snapshot: snapshot, builder: &builder)?.shownLanes ?? []
        builder.addPlatforms(snapshot, frame: frame)
        return (builder, snapshot, frame)
    }

    private static func text(_ range: ClosedRange<Float>?) -> String {
        range.map { String(format: "%.2f–%.2f", $0.lowerBound, $0.upperBound) } ?? "—"
    }

    /// Wuri's two stations, one line's over the other's, each bought by
    /// itself: every platform is read off its own railway's model, and a
    /// block of chunks that holds half of them reads each as the whole does.
    func testChunksReadTheSameDecks() throws {
        let session = try Self.taiwan()
        for system in ["tra_sched", "tmrt"] { try Self.buyAlone("烏日", system, in: session) }
        func read(_ region: (west: Double, north: Double, east: Double, south: Double)) throws -> [TrackPlatform: StationDeck?] {
            var (builder, snapshot, frame) = try Self.built(Map3DWuriTRAStation.registration, in: session, region: region), decks = Decks()
            return Dictionary(uniqueKeysWithValues: builder.stationDecks(snapshot, frame: frame, decks: &decks).map { ($0.platform.platform, $0.deck) })
        }
        let whole = try read((-500, -500, 500, 500))
        XCTAssertEqual(Set(whole.values.compactMap { $0?.landmark }), [Map3DWuriTRAStation.registration.id, Map3DWuriMRTStation.registration.id])
        var met: Set<TrackPlatform> = []
        for block in [(-500, -500, 0, 0), (0, -500, 500, 0), (-500, 0, 0, 500), (0, 0, 500, 500)] as [(Double, Double, Double, Double)] {
            for (platform, deck) in try read(block) {
                XCTAssertEqual(deck, try XCTUnwrap(whole[platform]), "\(platform)")
                met.insert(platform)
            }
        }
        XCTAssertEqual(met, Set(whole.keys))
    }

    /// What is read of every platform the landmarks `ids` leave out, with
    /// `alone` (stations bought by themselves, by their system and name) and
    /// then `lines` bought, as they are sold. Printed: the numbers are in
    /// decision 2426. Skipped without `STATION_DECKS_REPORT=1`, as buying
    /// the lines takes minutes:
    ///
    ///     STATION_DECKS_REPORT=1 swift test --skip-build --filter Map3DStationDecksTests/testReport
    ///
    /// Decision 2438: and the people waiting on each; decision 2442: and the
    /// strips to the trains.
    private func report(_ ids: [String], alone: [(system: String, name: String)] = [], lines: [String] = [], in open: () throws -> GameSession) throws {
        guard ProcessInfo.processInfo.environment["STATION_DECKS_REPORT"] != nil else { throw XCTSkip("Set STATION_DECKS_REPORT=1.") }
        let session = try open()
        for (system, name) in alone { try Self.buyAlone(name, system, in: session) }
        for id in lines where session.world.acquisition(of: id) == nil {
            let bundle = try XCTUnwrap(session.realLineBundles.first { $0.lines.contains { $0.id == id } }, id)
            try TimetableCheckupAllBoughtTests.buyTogether(bundle.lines.map(\.id), in: session)
        }
        for id in ids { try read(try XCTUnwrap(Map3DLandmarkRegistry.registration(id), id), in: session) }
    }

    private func read(_ landmark: Map3DLandmarkRegistration, in session: GameSession) throws {
        let id = landmark.id
        var decks = Decks(), whole = Decks()
        var (builder, snapshot, frame) = try Self.built(landmark, in: session)
        let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
        let start = Date()
        let found = builder.stationDecks(snapshot, frame: frame, decks: &decks)
        let took = Date().timeIntervalSince(start) * 1000
        let before = builder.stationDecks(snapshot, frame: frame, decks: &whole, whole: true)
        let rows = zip(found, before).filter { item, _ in
            item.deck.map { $0.landmark == id } ?? item.platform.points.contains { place.plan.covers(builder.point($0)) }
        }
        // The game's own that stay, on a level the model leaves alone.
        let middles = snapshot.platforms.filter { $0.points.count > 1 && $0.structure != .tunnel }.filter { platform in
            guard !found.contains(where: { $0.platform.platform == platform.platform }), let path = Map3DStreetLife.Path(platform.points.map { builder.point($0) }) else { return false }
            return place.plan.covers(path.at(path.length / 2).point)
        }
        print(String(format: "DECISION-2426 %@｜%@｜stands %@｜rails %@｜%d platforms, %d here, \(middles.count) of the game's kept｜%.0f ms", id, Self.kind(landmark), place.stands ? "yes" : "no",
                     place.rails.map { String(format: "%.2f of %.2f", $0.drawn, $0.model) } ?? "none", found.count, rows.count, took))
        func text(_ deck: StationDeck?) -> String {
            guard let deck else { return "none" }
            return String(format: "%.2f｜%@ (%d/%d)｜%@｜%.0f m｜%@", deck.top, Self.text(deck.edges), deck.modelEdge.compactMap { $0 }.count, deck.modelEdge.count,
                          Self.text(deck.clear), deck.run.upperBound - deck.run.lowerBound, deck.refusal?.rawValue ?? "people")
        }
        for ((platform, _, deck), (_, _, uncut)) in rows {
            let name = session.world.station(id: platform.platform.station)?.name ?? ""
            let path = Map3DStreetLife.Path(platform.points.map { builder.point($0) }), length = path?.length ?? 0
            let over = path.map { place.plan.covers($0.at(length / 2).point) } ?? false
            print("DECISION-2426   \(id)｜\(name) \(platform.structure) \(Int(length)) m\(over ? "" : ", its middle off the model")｜\(text(deck))｜before the cut \(text(uncut))")
            guard let deck else { continue }
            XCTAssertTrue(Decks.heights.contains(deck.top), id)
            guard let clear = deck.clear else { continue }
            XCTAssertGreaterThanOrEqual(clear.lowerBound, Decks.trackClear, id)
            XCTAssertGreaterThanOrEqual(deck.run.upperBound - deck.run.lowerBound, Decks.shortestRun, id)
        }
        for (deck, met) in try Map3DStationWaitingCrowdsTests.check(builder, found: found, snapshot: snapshot, frame: frame, id) where deck.landmark == id {
            let half = deck.crowd?.half ?? 0, long = deck.run.upperBound - deck.run.lowerBound
            print(String(format: "DECISION-2438 %@｜half %.2f｜%.0f m｜top %.2f｜track %.2f｜thing %.2f｜floor %.3f｜touching %d", id, half, long, deck.top,
                         met.track, met.thing, met.floor, met.touching))
        }
        guard landmark.station?.ownsPlatforms == true else { return }
        let strips = try Map3DStationPlatformGapFillTests.check(builder, landmark, snapshot: snapshot, frame: frame)
        for met in strips where met.strips > 0 {
            print(String(format: "DECISION-2442 %@｜%d strips｜%.0f m｜out to %.2f｜track %.2f｜doors over it %.3f m2", id, met.strips, met.long, met.outer, met.track, met.under))
        }
        let filled = strips.filter { $0.strips > 0 }.count, expected = Map3DStationPlatformGapFillTests.filled[id]
        print("DECISION-2442 \(id)｜\(filled) filled, \(strips.count - filled) not")
        XCTAssertEqual(filled, expected?.strips, id)
        XCTAssertEqual(strips.count - filled, expected?.none, id)
    }

    static func buyAlone(_ name: String, _ system: String, in session: GameSession) throws {
        session.selectTool(.network)
        session.setNetworkMode(.platform)
        let real = try XCTUnwrap(session.railways?.stations.first { $0.system.id == system && $0.name(in: .traditionalChinese) == name }, name)
        let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)), name)
        XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: system)), "\(name): \(session.message?.text ?? "")")
    }

    static func taiwan() throws -> GameSession { try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic) }

    private static func kyushu(_ start: Int, round landmark: Map3DLandmarkRegistration) throws -> GameSession {
        try Map3DStationLandmarksTests.fukuokaSessionBuying(start: start, round: landmark, coverTiles: true, bundles: [])
    }

    private static func kansai() throws -> GameSession { try KansaiRailwaysTests.kansai(balance: Money(4_000_000_000_000)) }

    func testReportTaiwanHighSpeed() throws {
        try report(["tw-station-hsr-hsinchu", "tw-station-hsr-miaoli", "tw-station-hsr-taichung", "tw-station-hsr-changhua", "tw-station-hsr-yunlin", "tw-station-hsr-chiayi",
                    "tw-station-hsr-tainan", "tw-station-hsr-zuoying"], lines: [RealBranchLine.taiwanHighSpeedRail], in: Self.taiwan)
    }

    /// Taiwan Railway's, whose line is not on sale, and the metro's, each
    /// without the other.
    func testReportTaichungsTRA() throws {
        try report(["tw-station-tra-daqing", "tw-station-tra-songzhu", "tw-station-tra-tanzi", "tw-station-tra-lilin", "tw-station-tra-taichung", "tw-station-tra-wuri",
                    "tw-station-tra-fengyuan", "tw-station-tra-wuquan", "tw-station-tra-toujiacuo"],
                   alone: ["大慶", "松竹", "潭子", "栗林", "臺中", "烏日", "豐原", "五權", "頭家厝"].map { ("tra_sched", $0) }, in: Self.taiwan)
    }

    /// Decision 2446: Liujia by itself, and with its line.
    func testReportLiujia() throws {
        try report(["tw-station-tra-liujia"], alone: [("tra_sched", "六家")], in: Self.taiwan)
        try report(["tw-station-tra-liujia"], lines: ["tra:LIUJIA"], in: Self.taiwan)
    }

    func testReportTaichungsMetro() throws {
        try report(["tw-station-tmrt-daqing", "tw-station-tmrt-songzhu", "tw-station-tmrt-taichung-city-hall", "tw-station-tmrt-wuri",
                    "tw-station-tmrt-beitun-main", "tw-station-tmrt-wenxin-zhongqing", "tw-station-tmrt-fengle-park",
                    "tw-station-tmrt-siwei-elementary-school", "tw-station-tmrt-nantun", "tw-station-tmrt-jiushe",
                    "tw-station-tmrt-wenxin-chongde", "tw-station-tmrt-jiuzhangli", "tw-station-tmrt-wenhua-senior-high", "tw-station-tmrt-wenxin-yinghua",
                    "tw-station-tmrt-shuian-temple", "tw-station-tmrt-wenxin-forest-park",
                    "tw-station-tmrt-jiude"], lines: ["tmrt:TG"], in: Self.taiwan)
    }

    func testReportTaiwansOthers() throws {
        try report(["tw-station-kaohsiung-c11-love-pier", "tw-station-a18-taoyuan-hsr", "tw-station-shalun", "tw-station-tra-taitung"],
                   lines: ["krtc:C", "tymc:A", "tra:SHALUN", RealBranchLine.taitungLine], in: Self.taiwan)
    }

    func testReportKyushuShinkansen() throws {
        try report(["jp-station-kokura", "jp-station-tokuyama", "jp-station-izumi", "jp-station-sendai", "jp-station-kagoshima-chuo"],
                   lines: [KyushuShinkansenTests.id, SanyoShinkansenTests.id]) { try FukuokaRailwaysTests.fukuoka(balance: Money(4 * RelayKamomeTests.everyLine.amount)) }
    }

    func testReportNagasaki() throws {
        try report(["jp-station-tosu", "jp-station-saga", "jp-station-nagasaki"],
                   lines: [RelayKamomeTests.id, NishiKyushuShinkansenTests.id]) { try FukuokaRailwaysTests.fukuoka(balance: Money(4 * RelayKamomeTests.everyLine.amount)) }
    }

    func testReportOita() throws {
        try report(["jp-station-beppu", "jp-station-oita", "jp-station-nobeoka-encross", "jp-station-hyugashi", "jp-station-miyazaki"],
                   lines: [NippoLineTests.north]) { try FukuokaRailwaysTests.fukuoka(start: NippoLineTests.oita, balance: Money(4 * RelayKamomeTests.everyLine.amount)) }
    }

    /// The Hohi Line as it is sold goes through Shin-Suizenji without a stop.
    func testReportKumamoto() throws {
        try report(["jp-station-aso"], lines: [HohiLineTests.id]) { try Self.kyushu(2, round: Map3DAsoStation.registration) }
        try report(["jp-station-shin-suizenji"], alone: [("jrkyushu", "新水前寺")]) { try Self.kyushu(2, round: Map3DShinSuizenjiStation.registration) }
    }

    /// No line on sale stops at either: a track laid where the real one is
    /// (metres east and south of the model), its platform 120 m at most.
    func testReportSaseboAndYufuin() throws {
        try report(["jp-station-sasebo"], in: Self.sasebo)
        try report(["jp-station-yufuin"]) { try Self.laid(round: Map3DYufuinStation.registration, from: (-35.4, -37.9), to: (21.5, 48.8), up: 0) }
    }

    static func sasebo() throws -> GameSession {
        try laid(round: Map3DSaseboStation.registration, from: (-54.20, -32.55), to: (99.09, 96.38), up: 9)
    }

    private static func laid(round landmark: Map3DLandmarkRegistration, from: (x: Double, y: Double), to: (x: Double, y: Double), up: Int64) throws -> GameSession {
        let session = try Map3DStationLandmarksTests.fukuokaSessionBuying(start: 3, round: landmark, coverTiles: true, bundles: [])
        var world = session.world
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let ends = [from, to].map { PlanPoint(x: Int64((at.x + $0.x * metre).rounded()), y: Int64((at.y + $0.y * metre).rounded())) }
        let middle = PlanPoint(x: (ends[0].x + ends[1].x) / 2, y: (ends[0].y + ends[1].y) / 2)
        try world.setGround(try XCTUnwrap(session.heights).ground(of: world.missingGroundBlocks(under: ends + [middle]), frame: frame))
        let height = try XCTUnwrap((ends + [middle]).compactMap { world.groundHeight(at: $0) }.max()) + up * Int64(metre)
        let stop = try world.buildStation(named: landmark.id, at: middle).id
        let nodes = try ends.map { try world.buildTrackNode(at: WorldCoordinate(x: $0.x, y: $0.y, z: height)) }
        let edge = try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: up > 0 ? .elevated : .surface)
        let length = try XCTUnwrap(world.trackGeometry(of: edge)).length, half = min(length / 2 - Int64(metre), 60 * Int64(metre))
        try world.addTrackPlatform(stop, on: edge, from: length / 2 - half, to: length / 2 + half)
        let made = GameSession(world: world, language: .traditionalChinese)
        (made.railways, made.heights) = (session.railways, session.heights)
        return made
    }

    func testReportKansaiShinkansen() throws {
        try report(["jp-station-maibara", "jp-station-kyoto", "jp-station-shin-osaka", "jp-station-osaka"],
                   lines: ["sanyoshinkansen:SYK", "tokaidoshinkansen:TK", "jrwest:A", "osakametro:M"], in: Self.kansai)
    }

    func testReportOsakasPrivateRailways() throws {
        try report(["jp-station-hankyu-osaka-umeda", "jp-station-nankai-namba"], lines: ["hankyu:HK", "nankai:NK"], in: Self.kansai)
    }

    func testReportOsakasJR() throws {
        try report(["jp-station-shin-imamiya", "jp-station-tennoji", "jp-station-kansai-airport"], lines: ["jrwest:O", "jrwest:R", "jrwest:S"], in: Self.kansai)
    }

    /// A station landmark that leaves platforms out and is in no group above
    /// turns this red.
    func testEveryDedicatedStationIsInTheReport() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath), encoding: .utf8)
        for landmark in Self.landmarks where Self.kind(landmark) != "戊" {
            XCTAssertTrue(source.contains("\"\(landmark.id)\""), "\(landmark.id) is in no group of the report")
        }
        print("DECISION-2426 kinds \(Dictionary(grouping: Self.landmarks, by: Self.kind).mapValues(\.count))")
    }
}
