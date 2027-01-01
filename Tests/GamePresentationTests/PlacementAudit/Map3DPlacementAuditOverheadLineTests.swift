import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// The placement audit of 2026-11-29 (the private assets repository's
/// `docs/audits/all-objects-height-placement-2026-11-29/`), ticket C,
/// OHL-MAST-ON-DECK: the overhead line's masts and wires on the lines a
/// player can buy, counted as the scene stands them.
///
/// - **O4**: masts whose footing reaches past the deck they stand on. The
///   audit counted 283 (the Danhai light rail 116, the South Island Line
///   147, the Kumamoto tram 20), every one 0.55 m past a 4.4 m deck's edge.
/// - **O5**: masts and wires through a road bridge over the track. The
///   audit counted 4 places on the Danhai light rail, the deepest 2.47 m.
///
/// Both are held at 0. The three lines the audit named are counted on every
/// pull request; `PLACEMENT_AUDIT_OHL=1` counts every line of all four maps
/// (some minutes) and prints each map's numbers:
///
///     PLACEMENT_AUDIT_OHL=1 swift test --skip-build --filter Map3DPlacementAuditOverheadLineTests/testReport
@MainActor
final class Map3DPlacementAuditOverheadLineTests: XCTestCase {
    /// O4 and O5: how many may be left.
    static let mastsOffTheDeckAllowed = 0
    static let throughRoadBridgesAllowed = 0
    /// Road bridges the map stands lower over the Danhai light rail's
    /// rails than a pantograph runs (4.5 m): the wire ends at their faces.
    /// (6 on 157228e, 7 on 16bf1e9, the lowest 2 m, through the train:
    /// first-level bridges under its viaduct taken as riding over it.
    /// Decision 375's later note, ROAD-OVER-TRACK-CLEARANCE: none.)
    static let danhaiBridgesTooLowAllowed = 0

    struct Counts: CustomStringConvertible {
        /// The masts stood, and those of them on a viaduct's or a bridge's
        /// deck (not on a platform).
        var masts = 0, onDeck = 0
        /// O4: those whose footing reaches past the deck's edge, the
        /// farthest past it, and how many did before the fix (a footing
        /// 0.6 m wide, 2.45 m from the rails' middle).
        var offDeck = 0, farthestOff: Float = 0, offDeckBefore = 0
        /// The road bridges over wired track lower than a mast's top, and
        /// those of them the wires ran through before the fix (lower than
        /// the messenger wire); those too low for a wire at all, where it
        /// ends at the bridge's faces.
        var lowBridges = 0, bridgesThroughWiresBefore = 0, bridgesTooLow = 0
        /// O5: masts whose top and wires that are in or over a road
        /// bridge's girder above them, and the deepest.
        var mastsThroughBridges = 0, wiresThroughBridges = 0, deepest: Float = 0
        var examples: [String] = []

        var description: String {
            "masts \(masts), on a deck \(onDeck); O4 off the deck \(offDeck) (farthest \(String(format: "%.2f", farthestOff)) m; before the fix \(offDeckBefore)); "
                + "road bridges lower than a mast's top \(lowBridges) (wires through them before the fix \(bridgesThroughWiresBefore), "
                + "too low for a wire \(bridgesTooLow)); O5 masts through a bridge \(mastsThroughBridges), wires \(wiresThroughBridges) "
                + "(deepest \(String(format: "%.2f", deepest)) m)"
        }

        static func += (a: inout Counts, b: Counts) {
            a.masts += b.masts; a.onDeck += b.onDeck
            a.offDeck += b.offDeck; a.farthestOff = max(a.farthestOff, b.farthestOff); a.offDeckBefore += b.offDeckBefore
            a.lowBridges += b.lowBridges; a.bridgesThroughWiresBefore += b.bridgesThroughWiresBefore; a.bridgesTooLow += b.bridgesTooLow
            a.mastsThroughBridges += b.mastsThroughBridges; a.wiresThroughBridges += b.wiresThroughBridges; a.deepest = max(a.deepest, b.deepest)
            a.examples += b.examples
        }
    }

    /// The overhead line over all of `session`'s track, built as the scene
    /// builds it (the ground levelled, the base map's road beds and
    /// bridges, the track, the platforms, the real lines) in squares
    /// `block` metres a side, and counted.
    ///
    /// The first square is built alone, for the whole network's track cover;
    /// the rest side by side with it, and added up in their order (decision
    /// 2521).
    static func audit(_ session: GameSession, block: Double = 2_500) throws -> Counts {
        let world = session.world
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre), side = block * metre
        let snapshot = world.railwaySnapshot()
        let nodes = Dictionary(uniqueKeysWithValues: world.network.nodes.map { ($0.id, (x: Double($0.position.x), y: Double($0.position.y))) })
        guard let minX = nodes.values.map(\.x).min(), let maxX = nodes.values.map(\.x).max(),
              let minY = nodes.values.map(\.y).min(), let maxY = nodes.values.map(\.y).max() else { return Counts() }
        let originX = ((minX + maxX) / 2).rounded(), originY = ((minY + maxY) / 2).rounded()
        // The squares the track runs in: each edge's ends and its chord
        // every 250 m, and the squares within 400 m of those (a curve
        // strays from its chord).
        struct Square: Hashable { let column: Int, row: Int }
        var squares = Set<Square>()
        for edge in world.network.edges {
            guard let a = nodes[edge.from], let b = nodes[edge.to] else { continue }
            let length = ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot()
            let steps = max(1, Int((length / (250 * metre)).rounded(.up)))
            for step in 0...steps {
                let t = Double(step) / Double(steps), x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t
                for dx in [-400.0, 0, 400] {
                    for dy in [-400.0, 0, 400] {
                        squares.insert(Square(column: Int(((x + dx * metre) / side).rounded(.down)), row: Int(((y + dy * metre) / side).rounded(.down))))
                    }
                }
            }
        }
        let files = try files()
        let ground = files.grounds.first { $0.holds(world) }, tiles = files.tiles
        let heights = try session.heights ?? ground?.heights ?? HeightGrid(data: RealWorldDataLoadTests.file("taiwan_heights", "dat"))
        let railways = session.railways

        let regions = squares.sorted(by: { ($0.row, $0.column) < ($1.row, $1.column) }).map { square in
            WorldRegion(minX: Double(square.column) * side, minY: Double(square.row) * side,
                        maxX: Double(square.column + 1) * side, maxY: Double(square.row + 1) * side)
        }
        let build: @Sendable (WorldRegion, Map3DTrackCover?) -> (counts: Counts, cover: Map3DTrackCover) = { region, cover in
            var builder = Map3DScene.Builder(originX: originX, originY: originY, region: region, world: world, heights: heights)
            if let cover { builder.shared = cover.shared }
            builder.levelGround(under: snapshot)
            let map = Map3DBaseMap(tiles: tiles, frame: frame, region: region, originX: originX, originY: originY)
                .leavingOut(builder.landmarkDecks(frame: frame))
            builder.state.roadGrade = builder.gradeMotorways(of: map)
            builder.trackCover = cover ?? Map3DTrackCover(snapshot, builder: &builder)
            let cover = builder.trackCover
            builder.state.roadBed = builder.roadBed(of: map)
            builder.state.roadBridges = builder.bridgeDecks(of: map, frame: frame)
            _ = builder.addTrack(snapshot)
            builder.addPlatforms(snapshot)
            if let railways { builder.addRealLines(railways, frame: frame) }
            builder.addOverheadLine()
            return (count(&builder, in: region, originX: originX, originY: originY, frame: frame), cover)
        }
        guard let first = regions.first else { return Counts() }
        let crew = Map3DFarViewTests.Crew()
        defer { crew.end() }
        var (counts, cover) = try crew.job { _ in build(first, nil) }.get()
        for job in regions.dropFirst().map({ region in crew.job { [cover] _ in build(region, cover).counts } }) { counts += try job.get() }
        return counts
    }

    /// The maps' grounds and the base map the audit reads, read once for the
    /// class and let go of with it.
    private static var opened: (grounds: [OverseasGround], tiles: BaseMapTiles)?

    private static func files() throws -> (grounds: [OverseasGround], tiles: BaseMapTiles) {
        if let opened { return opened }
        // What the app reads (`Map3DMapLoadReportTests`), from the same files.
        let base = Map3DRealTrainsTests.resources.appendingPathComponent("BaseMap")
        let grounds = OverseasMap.allCases.compactMap { city in HongKongRailwaysTests.pack(city).flatMap { try? OverseasGround(city: city, pack: $0) } }
        let files = (grounds, try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped),
                                               cities: grounds.compactMap(\.baseMap)))
        opened = files
        return files
    }

    override class func tearDown() {
        MainActor.assumeIsolated {
            opened = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    /// What `builder`'s overhead line stood in `region` (a mast or a wire
    /// belongs to the square the middle of it is in).
    nonisolated static func count(_ builder: inout Map3DScene.Builder, in region: WorldRegion, originX: Double, originY: Double, frame: RealWorldFrame) -> Counts {
        typealias Builder = Map3DScene.Builder
        let metre = Double(WorldCoordinate.unitsPerMetre)
        func inside(_ p: Map3DPoint) -> Bool {
            let x = originX + Double(p.x) * metre, y = originY + Double(p.z) * metre
            return x >= region.minX && x < region.maxX && y >= region.minY && y < region.maxY
        }
        func place(_ p: Map3DPoint) -> String {
            let at = frame.coordinate(worldX: originX + Double(p.x) * metre, worldY: originY + Double(p.z) * metre)
            return String(format: "(%.5f, %.5f)", at.latitude, at.longitude)
        }
        var counts = Counts()
        // A scene's metres are `Float`s from its origin: on a map 400 km
        // long, a centimetre or two.
        let slack: Float = 0.02
        for mast in builder.state.overhead.masts where inside(mast.rails) {
            counts.masts += 1
            if let deck = mast.deck {
                counts.onDeck += 1
                if Builder.mastOffset + Builder.mastFooting / 2 > deck + slack { counts.offDeckBefore += 1 }
                if mast.reach > deck + slack {
                    counts.offDeck += 1
                    counts.farthestOff = max(counts.farthestOff, mast.reach - deck)
                    if counts.examples.count < 8 { counts.examples.append("mast \(mast.reach - deck) m off its deck at \(place(mast.foot))") }
                }
            }
            if let soffit = builder.roadSoffit(over: mast.foot), mast.top > soffit + slack {
                counts.mastsThroughBridges += 1
                counts.deepest = max(counts.deepest, mast.top - soffit)
                if counts.examples.count < 8 { counts.examples.append("mast \(mast.top - soffit) m into a road bridge at \(place(mast.foot))") }
            }
        }
        for wire in builder.state.overhead.wires where inside((wire.from + wire.to) * 0.5) {
            let length = (wire.to - wire.from).length
            var deepest: Float = 0
            for step in 0...max(1, Int((length / 0.5).rounded(.up))) {
                let p = wire.from + (wire.to - wire.from) * (Float(step) / Float(max(1, Int((length / 0.5).rounded(.up)))))
                if let soffit = builder.roadSoffit(over: p) { deepest = max(deepest, p.y + Builder.wireThickness / 2 - soffit) }
            }
            if deepest > slack {
                counts.wiresThroughBridges += 1
                counts.deepest = max(counts.deepest, deepest)
                if counts.examples.count < 8 { counts.examples.append("wire \(deepest) m into a road bridge near \(place((wire.from + wire.to) * 0.5))") }
            }
        }
        // The bridges over the track that runs under a wire.
        let wired = Set(builder.state.overhead.wires.map { [Int(($0.from.x / 8).rounded()), Int(($0.from.z / 8).rounded())] })
        for (index, line) in builder.state.track.trackLines.enumerated()
        where line.kind != .tunnel && !builder.state.track.guidedTrackLines.contains(index) {
            guard let path = Map3DStreetLife.Path(line.points) else { continue }
            for bridge in builder.lowBridges(over: path) {
                let middle = path.at((bridge.from + bridge.to) / 2).point
                // Under a wire: one of its ends within 60 m.
                let key = [Int((middle.x / 8).rounded()), Int((middle.z / 8).rounded())]
                guard inside(middle), (-8...8).contains(where: { dx in (-8...8).contains { dz in wired.contains([key[0] + dx, key[1] + dz]) } }) else { continue }
                counts.lowBridges += 1
                if bridge.room < Builder.messengerHeight + Builder.wireThickness / 2 { counts.bridgesThroughWiresBefore += 1 }
                if !bridge.passes { counts.bridgesTooLow += 1 }
                if counts.examples.count < 12 {
                    counts.examples.append("a road bridge \(bridge.room) m over the rails, "
                        + (bridge.passes ? "the wires hang under it" : "too low for a wire") + ", at \(place(middle))")
                }
            }
        }
        return counts
    }

    private func check(_ counts: Counts, _ name: String, deckMasts: Int, file: StaticString = #filePath, line: UInt = #line) {
        print("PLACEMENT-AUDIT-OHL \(name): \(counts)")
        for example in counts.examples { print("PLACEMENT-AUDIT-OHL   \(example)") }
        XCTAssertGreaterThanOrEqual(counts.onDeck, deckMasts, "\(name): its viaducts' masts are counted", file: file, line: line)
        XCTAssertGreaterThanOrEqual(counts.offDeckBefore, deckMasts, "\(name): they hung off the deck before", file: file, line: line)
        XCTAssertLessThanOrEqual(counts.offDeck, Self.mastsOffTheDeckAllowed, "\(name) O4: \(counts.examples)", file: file, line: line)
        XCTAssertLessThanOrEqual(counts.mastsThroughBridges + counts.wiresThroughBridges, Self.throughRoadBridgesAllowed,
                                 "\(name) O5: \(counts.examples)", file: file, line: line)
    }

    /// O4 and O5 on the Danhai light rail (淡海輕軌綠山線): 116 masts hung
    /// 0.55 m off its viaduct, 25 m over the ground, and its wires and
    /// masts ran through 4 road bridges.
    func testTheDanhaiLightRailsMastsStandOnItsViaduct() throws {
        let session = try RealLineAcquisitionTests.game(round: "ntdlrt:V", balance: Money(100_000_000_000), side: 1 << 21, heights: true)
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == "ntdlrt:V" })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        let counts = try Self.audit(session)
        check(counts, "ntdlrt:V", deckMasts: 100)
        XCTAssertLessThanOrEqual(counts.bridgesTooLow, Self.danhaiBridgesTooLowAllowed, "road bridges too low over the rails for a wire")
    }

    /// O4 on the South Island Line (南港島綫): 147 masts off its viaduct.
    func testTheSouthIslandLinesMastsStandOnItsViaduct() throws {
        let session = try HongKongMapTests.hongKong()
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == "hkmtr:SIL" })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        check(try Self.audit(session), "hkmtr:SIL", deckMasts: 100)
    }

    /// O4 on the Kumamoto City Tram (熊本市電): the audit counted 20 masts
    /// off its viaduct; on `main` of 2026-11-29 it has 2 on one.
    func testTheKumamotoTramsMastsStandOnItsViaduct() throws {
        let session = try FukuokaRailwaysTests.fukuoka(start: 2)
        try TimetableCheckupAllBoughtTests.buyTogether(["kumamotocity:A", "kumamotocity:B"], in: session)
        check(try Self.audit(session), "kumamotocity", deckMasts: 1)
    }

    /// `PLACEMENT_AUDIT_OHL=1`: every line of the four maps bought, and
    /// each map's numbers; O4 and O5 held on all of them.
    func testReport() throws {
        guard ProcessInfo.processInfo.environment["PLACEMENT_AUDIT_OHL"] != nil else {
            throw XCTSkip("Set PLACEMENT_AUDIT_OHL=1 to count the overhead line's masts and wires on every line of the four maps.")
        }
        let only = ProcessInfo.processInfo.environment["PLACEMENT_AUDIT_OHL"].flatMap { $0 == "1" ? nil : $0.split(separator: ",").map(String.init) }
        let maps: [(String, () throws -> GameSession)] = [
            ("taiwan", { try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic) }),
            ("hongkong", { try TimetableCheckupAllBoughtTests.hongKong(rules: .realistic) }),
            ("rovaniemi", { try TimetableCheckupAllBoughtTests.rovaniemi(rules: .realistic) }),
            ("fukuoka", { try FukuokaRailwaysTests.fukuoka(balance: Money(1_000_000_000_000)) }),
        ]
        for (name, make) in maps where only?.contains(name) ?? true {
            let session = try make()
            var bought = 0
            var refused: Set<String> = []
            while let next = session.buyableRealLines.sorted(by: { $0.id < $1.id }).first(where: { !refused.contains($0.id) }) {
                if session.acquireRealLine(session.realLineOffer(for: next)) { bought += 1 } else { refused.insert(next.id) }
            }
            let counts = try Self.audit(session)
            print("PLACEMENT-AUDIT-OHL \(name), \(bought) lines bought" + (refused.isEmpty ? "" : " (refused \(refused.sorted().joined(separator: " ")))") + ": \(counts)")
            for example in counts.examples { print("PLACEMENT-AUDIT-OHL   \(example)") }
            XCTAssertLessThanOrEqual(counts.offDeck, Self.mastsOffTheDeckAllowed, "\(name) O4: \(counts.examples)")
            XCTAssertLessThanOrEqual(counts.mastsThroughBridges + counts.wiresThroughBridges, Self.throughRoadBridgesAllowed, "\(name) O5: \(counts.examples)")
        }
    }
}
