import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1373 (QUAD-TRACK-PHASE2B-B6-INTERCHANGE-CLEARANCE): JR's
/// four-track Kyoto and Kobe Lines where they meet other lines, on fixed
/// made-up pieces of track (no map pack is read): the six pairs of its
/// own tracks, a flyover at 9 m and one at 7.99 m, the Shinkansen's
/// 3.25 m girder 8 m over a wired line and over the Midosuji Line's
/// third rail, a crossing at 26.9° measured over its whole skewed width,
/// Osaka beside the Loop Line bought either way round, Shin-Osaka's three
/// storeys, Kyoto beside the Tokaido Shinkansen's viaduct, and shared
/// track a four-track line may not run onto.
final class KansaiQuadInterchangeTests: XCTestCase {
    static let metre = RealLineAcquisition.metre
    static let jr = "jrwest:A", loop = "jrwest:O", midosuji = "osakametro:M", hankyu = "hankyu:HK"
    static let sanyo = "sanyoshinkansen:SYK", tokaido = "tokaidoshinkansen:TK"
    static let contractVersion = "quad-core-33-v1"
    static let checker = QuadInterchangeChecker.standard

    static func context(_ order: [String] = [KansaiQuadInterchangeTests.jr], line: String? = KansaiQuadInterchangeTests.jr) -> QuadInterchangeContext {
        QuadInterchangeContext(line: line, version: contractVersion, purchaseOrder: order)
    }

    /// A point `x` metres east and `y` south.
    static func at(_ x: Double, _ y: Double) -> WorldVector {
        WorldVector(x: x * metre, y: y * metre)
    }

    static func direction(_ degrees: Double) -> WorldVector {
        WorldVector(x: cos(degrees * .pi / 180), y: sin(degrees * .pi / 180))
    }

    /// A straight track through `through` along `degrees`, `half` metres
    /// either way, its rail top `height` metres there rising `grade` up
    /// its way.
    static func straight(
        _ line: String, _ name: String, through: WorldVector, degrees: Double = 0, half: Double = 200, height: Double, grade: Double = 0,
        structure: QuadInterchangeStructure, traction: QuadInterchangeTraction = .overhead, envelope: QuadInterchangeEnvelope = .conventional,
        nodes: [QuadInterchangeNode] = []
    ) -> QuadInterchangeTrack {
        let way = direction(degrees) * (half * metre)
        return QuadInterchangeTrack(
            line: line, track: name, points: [through - way, through + way], railTops: [height - grade * half, height + grade * half],
            structure: structure, traction: traction, envelope: envelope, nodes: nodes
        )
    }

    /// JR's four tracks along the x axis at `offsets` (metres south).
    static func quad(
        offsets: [Double] = [-16, -5, 0, 11], height: Double, structure: QuadInterchangeStructure, nodes: [String: [QuadInterchangeNode]] = [:]
    ) -> [QuadInterchangeTrack] {
        zip(["ED", "LD", "LU", "EU"], offsets).map { name, y in
            straight(jr, name, through: at(0, y), height: height, structure: structure, nodes: nodes[name] ?? [])
        }
    }

    static func platform(_ line: String, _ track: String, station: Int, number: Int?, y: Double, height: Double, degrees: Double = 0, centre: WorldVector? = nil) -> QuadInterchangePlatform {
        let middle = centre ?? at(0, y)
        let way = direction(degrees) * (100 * metre)
        return QuadInterchangePlatform(
            line: line, track: track, station: StationID(rawValue: station), number: number, from: middle - way, to: middle + way, width: 7.8, railTop: height
        )
    }

    // MARK: - Its own tracks

    func testFourTracksKeepTheSpacingInAllSixPairs() throws {
        let report = Self.checker.check(Self.quad(offsets: [-10, -5, 0, 5], height: 0, structure: .ground), context: Self.context())
        XCTAssertEqual(report.examined.count, 6)
        XCTAssertEqual(Set(report.examined.map { Set($0) }).count, 6)
        XCTAssertTrue(report.passes, "\(report.diagnostics)")
        // Exactly the spacing: kept.
        XCTAssertTrue(Self.checker.check(Self.quad(offsets: [-10, -5, 0, 4], height: 0, structure: .ground), context: Self.context()).passes)
        // 3.5 m: that pair alone refused.
        let tight = Self.checker.check(Self.quad(offsets: [-10, -5, 0, 3.5], height: 0, structure: .ground), context: Self.context())
        XCTAssertEqual(tight.diagnostics.map(\.issue), [.tooClose])
        let found = try XCTUnwrap(tight.diagnostics.first)
        XCTAssertEqual(found.tracks, ["jrwest:A/EU", "jrwest:A/LU"])
        XCTAssertEqual(found.measured, 3.5, accuracy: 1e-9)
        XCTAssertEqual(found.required, 4, accuracy: 1e-9)
        XCTAssertEqual(found.version, Self.contractVersion)
        XCTAssertEqual(found.purchaseOrder, [Self.jr])
        XCTAssertLessThan(found.margin, 0)
    }

    func testCrossoverOnOneLevelIsAJunction() {
        let x1 = QuadInterchangeNode(id: "x1", at: Self.at(-20, -5), exits: ["jrwest:A/X"])
        let x2 = QuadInterchangeNode(id: "x2", at: Self.at(20, 0))
        var tracks = Self.quad(offsets: [-10, -5, 0, 5], height: 0, structure: .ground, nodes: ["LD": [x1], "LU": [x2]])
        tracks.append(QuadInterchangeTrack(
            line: Self.jr, track: "X", points: [Self.at(-20, -5), Self.at(20, 0)], railTops: [0, 0], structure: .ground, nodes: [x1, x2]
        ))
        let report = Self.checker.check(tracks, context: Self.context())
        XCTAssertEqual(report.examined.count, 10)
        XCTAssertTrue(report.passes, "\(report.diagnostics)")
    }

    // MARK: - Over and under

    static func flyover(height: Double, nodes: [QuadInterchangeNode] = [], lowerNodes: [QuadInterchangeNode] = []) -> [QuadInterchangeTrack] {
        [
            straight(jr, "LD", through: at(0, 0), half: 300, height: 0, structure: .ground, nodes: lowerNodes),
            straight(jr, "EU", through: at(0, 0), degrees: 45, half: 300, height: height, structure: .viaduct(.railway), nodes: nodes),
        ]
    }

    func testFlyoverAtNineMetresPassesAndAtSevenNinetyNineIsRefused() throws {
        XCTAssertTrue(Self.checker.check(Self.flyover(height: 9), context: Self.context()).passes)
        // 8 m on an ordinary 1.8 m girder: 5.85 m under it, room for wires.
        XCTAssertTrue(Self.checker.check(Self.flyover(height: 8), context: Self.context()).passes)
        let low = Self.checker.check(Self.flyover(height: 7.99), context: Self.context())
        XCTAssertEqual(low.diagnostics.map(\.issue), [.railClearance])
        let found = try XCTUnwrap(low.diagnostics.first)
        XCTAssertEqual(found.measured, 7.99, accuracy: 1e-9)
        XCTAssertEqual(found.required, 8, accuracy: 1e-9)
        XCTAssertEqual(found.structure, "viaduct:railway")
        XCTAssertEqual(found.chainage.count, 2)
        XCTAssertEqual(try XCTUnwrap(found.point).length, 0, accuracy: 1)
        // At 9 m, but a node shared or an exit between the levels.
        let shared = QuadInterchangeNode(id: "n", at: Self.at(0, 0))
        XCTAssertEqual(
            Self.checker.check(Self.flyover(height: 9, nodes: [shared], lowerNodes: [shared]), context: Self.context()).diagnostics.map(\.issue),
            [.sharedNodeAcrossLevels]
        )
        let exit = QuadInterchangeNode(id: "e", at: Self.at(0, 0), exits: ["jrwest:A/EU"])
        XCTAssertEqual(
            Self.checker.check(Self.flyover(height: 9, lowerNodes: [exit]), context: Self.context()).diagnostics.map(\.issue),
            [.exitAcrossLevels]
        )
    }

    /// The Shinkansen's 3.25 m girder 8 m over the line: 4.40 m under it,
    /// and 4.10 m for a contact wire hung 0.30 m below it, under the
    /// 4.20 m a pantograph works at.
    func testShinkansenGirderEightMetresOverWiresIsRefused() throws {
        let lower = Self.straight(Self.jr, "LD", through: Self.at(0, 0), half: 300, height: 0, structure: .ground)
        func over(_ structure: QuadInterchangeStructure) -> QuadInterchangeTrack {
            Self.straight(Self.sanyo, "20", through: Self.at(0, 0), degrees: 68, half: 300, height: 8, structure: structure, envelope: .shinkansen)
        }
        let report = Self.checker.check([lower, over(.viaduct(.highSpeed))], context: Self.context())
        XCTAssertEqual(report.diagnostics.map(\.issue), [.contactWire])
        let found = try XCTUnwrap(report.diagnostics.first)
        XCTAssertEqual(try XCTUnwrap(found.soffit), 4.40, accuracy: 1e-3)
        XCTAssertEqual(found.measured, 4.10, accuracy: 1e-3)
        XCTAssertEqual(found.required, 4.20, accuracy: 1e-3)
        XCTAssertEqual(found.structure, "viaduct:highSpeed")
        XCTAssertEqual(found.lines, [Self.jr, Self.sanyo])
        XCTAssertLessThan(found.margin, 0)
        // An ordinary railway girder at the same 8 m: 5.85 m, passes.
        XCTAssertTrue(Self.checker.check([lower, over(.viaduct(.railway))], context: Self.context()).passes)
        // The structure's sizes are the 3D map's.
        XCTAssertEqual(QuadInterchangeStructure.viaduct(.highSpeed).depthUnderRail, 3.60, accuracy: 1e-3)
        XCTAssertEqual(QuadInterchangeStructure.viaduct(.railway).depthUnderRail, 2.15, accuracy: 1e-3)
    }

    /// The Midosuji Line has no wires: 4.40 m under the Shinkansen's girder
    /// is room for its trains. Given wires, it would not be.
    func testThirdRailLineUnderShinkansenNeedsNoWires() {
        func check(_ traction: QuadInterchangeTraction) -> [QuadClearanceDiagnostic.Issue] {
            let metro = Self.straight(Self.midosuji, "1", through: Self.at(0, 0), half: 300, height: 10, structure: .viaduct(.metro), traction: traction, envelope: .metro)
            let shinkansen = Self.straight(Self.sanyo, "20", through: Self.at(0, 0), degrees: 68, half: 300, height: 18, structure: .viaduct(.highSpeed), envelope: .shinkansen)
            return Self.checker.check([metro, shinkansen], context: Self.context(line: nil)).diagnostics.map(\.issue)
        }
        XCTAssertEqual(check(.thirdRail), [])
        XCTAssertEqual(check(.overhead), [.contactWire])
    }

    /// Hankyu over the line at 26.9° (by Yamazaki), climbing 25‰: 8.15 m
    /// rail to rail where the two middles cross, but under 8 m at the
    /// near edge of the skewed strip where its deck is over the line's
    /// trains. Square across, the same climb keeps 8 m.
    func testShallowCrossingIsMeasuredOverItsWholeSkewedWidth() throws {
        let lower = Self.straight(Self.jr, "LD", through: Self.at(0, 0), half: 300, height: 0, structure: .ground)
        func over(_ degrees: Double) -> QuadInterchangeTrack {
            Self.straight(Self.hankyu, "1", through: Self.at(0, 0), degrees: degrees, height: 8.15, grade: 0.025, structure: .viaduct(.railway))
        }
        XCTAssertEqual(over(26.9).place(at: 200).railTop, 8.15, accuracy: 1e-9, "the middles alone would pass")
        XCTAssertTrue(Self.checker.check([lower, over(90)], context: Self.context()).passes)
        let skew = Self.checker.check([lower, over(26.9)], context: Self.context())
        XCTAssertEqual(skew.diagnostics.map(\.issue), [.railClearance])
        let found = try XCTUnwrap(skew.diagnostics.first)
        XCTAssertLessThan(found.measured, 8)
        XCTAssertGreaterThan(found.measured, 7.85)
        XCTAssertEqual(found.tracks, ["hankyu:HK/1", "jrwest:A/LD"])
    }

    // MARK: - Osaka

    static func osaka(
        loopHeight: Double = 10.2, loopOffset: Double = 22, loopNumber: Int = 1, loopStation: Int = 47, umeda: Int = 48,
        crossover: Bool = false
    ) -> QuadInterchangeStation {
        let cross = QuadInterchangeNode(id: "c1", at: at(50, 0), exits: ["jrwest:O/1"])
        let tracks = quad(height: 10, structure: .viaduct(.railway), nodes: crossover ? ["LU": [cross]] : [:]) + [
            straight(loop, "1", through: at(0, loopOffset), height: loopHeight, structure: .viaduct(.railway)),
            straight(loop, "2", through: at(0, loopOffset + 11), height: loopHeight, structure: .viaduct(.railway)),
        ]
        let platforms = [("ED", 5, -10.5), ("LD", 6, -10.5), ("LU", 7, 5.5), ("EU", 8, 5.5)].map { track, number, y in
            platform(jr, track, station: 47, number: number, y: y, height: 10)
        } + [
            platform(loop, "1", station: loopStation, number: loopNumber, y: 27.5, height: loopHeight),
            platform(loop, "2", station: loopStation, number: 2, y: 27.5, height: loopHeight),
        ]
        let stops = [
            QuadInterchangeStation.Stop(line: jr, name: "大阪", station: StationID(rawValue: 47)),
            QuadInterchangeStation.Stop(line: loop, name: "大阪", station: StationID(rawValue: loopStation)),
            QuadInterchangeStation.Stop(line: midosuji, name: "梅田", station: StationID(rawValue: umeda)),
            QuadInterchangeStation.Stop(line: hankyu, name: "大阪梅田", station: StationID(rawValue: 49)),
        ]
        return QuadInterchangeStation(stops: stops, tracks: tracks, platforms: platforms)
    }

    /// Bought either way round, the same answer.
    func bothOrders(_ station: QuadInterchangeStation, file: StaticString = #filePath, line: UInt = #line) -> [QuadClearanceDiagnostic] {
        let first = Self.checker.osaka(station, context: Self.context([Self.jr, Self.loop]))
        let second = Self.checker.osaka(QuadInterchangeStation(stops: station.stops.reversed(), tracks: station.tracks.reversed(), platforms: station.platforms.reversed()), context: Self.context([Self.loop, Self.jr]))
        XCTAssertEqual(first.map(\.placeKey).sorted(), second.map(\.placeKey).sorted(), file: file, line: line)
        XCTAssertTrue(first.allSatisfy { $0.purchaseOrder == [Self.jr, Self.loop] }, file: file, line: line)
        XCTAssertTrue(second.allSatisfy { $0.purchaseOrder == [Self.loop, Self.jr] }, file: file, line: line)
        return first
    }

    func testOsakaStandsBesideTheLoopLineOnOneLevelEitherOrder() {
        XCTAssertEqual(bothOrders(Self.osaka()), [])
        XCTAssertEqual(RealTrackLevel.declared(line: Self.jr, station: "大阪")?.level, RealTrackLevel.declared(line: Self.loop, station: "大阪")?.level)
    }

    func testOsakaRefusesAnotherLevelOverlapsCrossoversAndMergedStations() {
        XCTAssertEqual(bothOrders(Self.osaka(loopHeight: 11)).map(\.issue), [.levelMismatch])
        XCTAssertEqual(bothOrders(Self.osaka(loopNumber: 8)).map(\.issue), [.overlappingPlatform])
        XCTAssertEqual(bothOrders(Self.osaka(crossover: true)).map(\.issue), [.crossLineCrossover])
        XCTAssertEqual(bothOrders(Self.osaka(umeda: 47)).map(\.issue), [.mergedStations])
        XCTAssertEqual(bothOrders(Self.osaka(loopStation: 50)).map(\.issue), [.splitStation])
        let tight = bothOrders(Self.osaka(loopOffset: 14))
        XCTAssertEqual(tight.map(\.issue), [.tooClose])
        XCTAssertEqual(tight.first?.tracks, ["jrwest:A/EU", "jrwest:O/1"])
    }

    // MARK: - Shin-Osaka

    static let shinOsakaGround = 5.0

    static func shinOsaka(
        metroHeight: Double = 15, metroTraction: QuadInterchangeTraction = .thirdRail, shinkansenHeight: Double = 23,
        jrNumbers: [Int] = [5, 6, 7, 8], jrHeights: [Double] = [5, 5, 5, 5], jrStation: Int = 46, jrExit: String? = nil
    ) -> QuadInterchangeStation {
        let way = direction(54), across = way.normal
        let exit = jrExit.map { QuadInterchangeNode(id: "j", at: at(-150, 0), exits: [$0]) }
        var tracks = quad(height: 5, structure: .ground, nodes: exit.map { ["LU": [$0]] } ?? [:])
        let shinkansen: [(String, String, Double)] = [(sanyo, "20", 0), (sanyo, "21", 5), (tokaido, "22", 16), (tokaido, "23", 21)]
        for (line, name, offset) in shinkansen {
            tracks.append(straight(line, name, through: across * (offset * metre), degrees: 54, half: 300, height: shinkansenHeight, structure: .viaduct(.highSpeed), envelope: .shinkansen))
        }
        let metroCentre = way * (150 * metre) + across * (10 * metre), metroAcross = direction(122).normal
        for (name, offset) in [("1", 0.0), ("2", 5.0)] {
            tracks.append(straight(midosuji, name, through: metroCentre + metroAcross * (offset * metre), degrees: 122, half: 100, height: metroHeight, structure: .viaduct(.metro), traction: metroTraction, envelope: .metro))
        }
        var platforms = zip(zip(["ED", "LD", "LU", "EU"], jrNumbers), jrHeights).map { pair, height in
            platform(jr, pair.0, station: jrStation, number: pair.1, y: 0, height: height)
        }
        platforms += [("1", 0.0), ("2", 5.0)].map { name, offset in
            platform(midosuji, name, station: 46, number: nil, y: 0, height: metroHeight, degrees: 122, centre: metroCentre + metroAcross * (offset * metre))
        }
        platforms += shinkansen.map { line, name, offset in
            platform(line, name, station: 46, number: Int(name), y: 0, height: shinkansenHeight, degrees: 54, centre: across * (offset * metre))
        }
        let stops = [(jr, jrStation), (midosuji, 46), (sanyo, 46), (tokaido, 46)].map {
            QuadInterchangeStation.Stop(line: $0.0, name: "新大阪", station: StationID(rawValue: $0.1))
        }
        return QuadInterchangeStation(stops: stops, tracks: tracks, platforms: platforms, ground: shinOsakaGround, sidings: [sanyo: ["P1"]])
    }

    func testShinOsakaIsOneStationOfThreeStoreys() {
        XCTAssertEqual(Self.checker.viaductStorey, 10, accuracy: 1e-9)
        XCTAssertEqual(Self.checker.upperStorey, 18, accuracy: 1e-9)
        let found = Self.checker.shinOsaka(Self.shinOsaka(), context: Self.context([Self.jr, Self.midosuji, Self.sanyo, Self.tokaido]))
        XCTAssertEqual(found, [])
        XCTAssertEqual(RealTrackLevel.declared(line: Self.jr, station: "新大阪")?.level, .ground)
        XCTAssertEqual(RealTrackLevel.declared(line: Self.midosuji, station: "新大阪")?.level, .elevated)
    }

    func testShinOsakaRefusesWiresUnderTheGirderLowStoreysAndBorrowedTracks() {
        let context = Self.context([Self.sanyo, Self.jr])
        // Given wires, the Midosuji Line would have 4.10 m for them.
        let wired = Self.checker.shinOsaka(Self.shinOsaka(metroTraction: .overhead), context: context)
        XCTAssertFalse(wired.isEmpty)
        XCTAssertTrue(wired.allSatisfy { $0.issue == .contactWire && abs($0.measured - 4.10) < 1e-3 }, "\(wired.map(\.issue))")
        XCTAssertEqual(Set(wired.flatMap(\.lines)), [Self.midosuji, Self.sanyo, Self.tokaido])
        // The Shinkansen 7.9 m over the Midosuji Line.
        let low = Self.checker.shinOsaka(Self.shinOsaka(shinkansenHeight: 22.9), context: context)
        XCTAssertFalse(low.isEmpty)
        XCTAssertTrue(low.allSatisfy { $0.issue == .railClearance && abs($0.measured - 7.9) < 1e-9 }, "\(low.map(\.issue))")
        // The Midosuji Line's storey 11 m up.
        XCTAssertTrue(Self.checker.shinOsaka(Self.shinOsaka(metroHeight: 16), context: context).contains { $0.issue == .storeyOutOfBand && $0.lines == [Self.midosuji] })
        // JR's platforms not level.
        XCTAssertTrue(Self.checker.shinOsaka(Self.shinOsaka(jrHeights: [5, 5, 5, 5.8]), context: context).contains { $0.issue == .unevenPlatforms })
        // Not the Shinkansen's platforms, sidings or tracks.
        let numbered = Self.checker.shinOsaka(Self.shinOsaka(jrNumbers: [5, 6, 7, 22]), context: context)
        XCTAssertEqual(numbered.map(\.issue), [.borrowedTrack])
        XCTAssertEqual(Self.checker.shinOsaka(Self.shinOsaka(jrExit: "tokaidoshinkansen:TK/22"), context: context).map(\.issue), [.borrowedTrack])
        XCTAssertEqual(Self.checker.shinOsaka(Self.shinOsaka(jrExit: "sanyoshinkansen:SYK/P1"), context: context).map(\.issue), [.borrowedTrack])
        // One station.
        XCTAssertEqual(Self.checker.shinOsaka(Self.shinOsaka(jrStation: 99), context: context).map(\.issue), [.splitStation])
    }

    // MARK: - Kyoto

    static let kyotoGround = 30.0

    static func kyoto(tokaidoY: Double = 66, tokaidoHeight: Double = 41.5, jrHeight: Double = 30, tokaidoExit: Bool = false) -> QuadInterchangeStation {
        let exit = QuadInterchangeNode(id: "k", at: at(80, tokaidoY), exits: ["jrwest:A/EU"])
        let tracks = quad(height: jrHeight, structure: .ground) + [
            straight(tokaido, "11", through: at(0, tokaidoY), height: tokaidoHeight, structure: .viaduct(.highSpeed), envelope: .shinkansen, nodes: tokaidoExit ? [exit] : []),
            straight(tokaido, "12", through: at(0, tokaidoY + 5), height: tokaidoHeight, structure: .viaduct(.highSpeed), envelope: .shinkansen),
        ]
        let platforms = [("ED", -10.5), ("LD", -10.5), ("LU", 5.5), ("EU", 5.5)].map { track, y in
            platform(jr, track, station: 31, number: nil, y: y, height: jrHeight)
        }
        let stops = [jr, tokaido].map { QuadInterchangeStation.Stop(line: $0, name: "京都", station: StationID(rawValue: 31)) }
        return QuadInterchangeStation(stops: stops, tracks: tracks, platforms: platforms, ground: kyotoGround)
    }

    func testKyotoOnTheGroundBesideTheViaductMeasuredByItsTracks() throws {
        let context = Self.context([Self.tokaido, Self.jr])
        XCTAssertEqual(Self.checker.kyoto(Self.kyoto(), context: context), [])
        // The viaduct 2 m off JR's outer track and 6 m over it: refused,
        // though the two are on levels of different names.
        let near = Self.checker.kyoto(Self.kyoto(tokaidoY: 13, tokaidoHeight: 36), context: context)
        XCTAssertEqual(near.map(\.issue), [.railClearance])
        let found = try XCTUnwrap(near.first)
        XCTAssertEqual(found.tracks, ["jrwest:A/EU", "tokaidoshinkansen:TK/11"])
        XCTAssertEqual(found.measured, 6, accuracy: 1e-9)
        // 12 m over it: the girder clears its wires.
        XCTAssertEqual(Self.checker.kyoto(Self.kyoto(tokaidoY: 13, tokaidoHeight: 42), context: context), [])
        // A crossover between the two, and JR off the ground.
        XCTAssertEqual(Self.checker.kyoto(Self.kyoto(tokaidoExit: true), context: context).map(\.issue), [.crossLineCrossover])
        XCTAssertEqual(Self.checker.kyoto(Self.kyoto(jrHeight: 31), context: context).map(\.issue), [.storeyOutOfBand])
    }

    // MARK: - Shared track

    func testNoDeclaredSharedCorridorTouchesTheLine() {
        XCTAssertEqual(
            QuadInterchangeChecker.validateSharedCorridorExclusion(line: Self.jr, stations: ["京都", "新大阪", "大阪", "神戸"], context: Self.context()), []
        )
    }

    func testSharedCorridorWithoutItsHostingIsRefused() throws {
        let onto = SharedCorridorSpec(line: "test:X", host: Self.jr, merge: .past("新大阪"), diverge: .before("大阪"), calls: ["新大阪"])
        let stations = ["京都", "新大阪", "大阪"]
        let refused = QuadInterchangeChecker.validateSharedCorridorExclusion(line: Self.jr, stations: stations, context: Self.context(), corridors: [onto])
        XCTAssertEqual(refused.map(\.issue), [.sharedCorridor(missing: ["hostLane", "direction", "merge"])])
        let found = try XCTUnwrap(refused.first)
        XCTAssertEqual(found.lines, [Self.jr, "test:X"])
        XCTAssertEqual(found.stations, ["新大阪", "大阪"])
        // Named in part: what is missing.
        let part = QuadInterchangeHosting(line: Self.jr, host: "test:X", hostLane: nil, up: true, merge: "新大阪")
        XCTAssertEqual(
            QuadInterchangeChecker.validateSharedCorridorExclusion(line: Self.jr, stations: stations, context: Self.context(), corridors: [onto], hosting: [part]).map(\.issue),
            [.sharedCorridor(missing: ["hostLane"])]
        )
        // Named in full: a later stage's.
        let full = QuadInterchangeHosting(line: Self.jr, host: "test:X", hostLane: .local, up: true, merge: "新大阪")
        XCTAssertEqual(QuadInterchangeChecker.validateSharedCorridorExclusion(line: Self.jr, stations: stations, context: Self.context(), corridors: [onto], hosting: [full]), [])
        // The line onto the Loop Line's track.
        let onLoop = SharedCorridorSpec(line: Self.jr, host: Self.loop, merge: .past("大阪"), diverge: .lineEnd)
        let runs = QuadInterchangeChecker.validateSharedCorridorExclusion(line: Self.jr, stations: stations, context: Self.context(), corridors: [onLoop])
        XCTAssertEqual(runs.map(\.issue), [.sharedCorridor(missing: ["hostLane", "direction", "merge"])])
        XCTAssertEqual(runs.first?.lines, [Self.jr, Self.loop])
    }

    func testSharedCorridorFoundByItsWayIsRefused() throws {
        let spec = QuadTrackSpec(
            line: Self.jr, express: .outer, from: "甲", to: "乙",
            stations: [QuadStationSpec(name: "甲", form: .twinIslands), QuadStationSpec(name: "乙", form: .through)]
        )
        let drawn = DrawnLine(path: WorldPath([Self.at(0, 0), Self.at(2_000, 0)]), stops: [("甲", Self.at(500, 0)), ("乙", Self.at(1_500, 0))])
        let corridor = SharedCorridorSpec.airportExpressOnTungChung
        let near = QuadInterchangeChecker.validateSharedCorridorExclusion(
            spec, context: Self.context(), corridors: [corridor], drawn: drawn, stretches: [corridor: WorldPath([Self.at(1_000, 30), Self.at(1_800, 30)])]
        )
        XCTAssertEqual(near.map(\.issue), [.sharedCorridor(missing: ["hostLane", "direction", "merge"])])
        let found = try XCTUnwrap(near.first)
        XCTAssertEqual(found.lines, [Self.jr, corridor.host])
        XCTAssertEqual(found.stations, ["乙"])
        // 800 m of stretch, and √(60² − 30²) ≈ 52 m past either end of it
        // still within reach.
        XCTAssertEqual(found.measured, 900, accuracy: 10)
        XCTAssertEqual(try XCTUnwrap(found.chainage.first), 950, accuracy: 10)
        // Far off: nothing.
        XCTAssertEqual(QuadInterchangeChecker.validateSharedCorridorExclusion(
            spec, context: Self.context(), corridors: [corridor], drawn: drawn, stretches: [corridor: WorldPath([Self.at(1_000, 300), Self.at(1_800, 300)])]
        ), [])
    }
}
