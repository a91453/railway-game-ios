import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// The height plan's phase 3 (`a91453/railway-assets-private-2`
/// `docs/audits/height-placement-2026-11-29/`, rules R1 and R2): a
/// platform stands on something and nothing lies over it. Its body was
/// 1.5 m deep whatever lay under it, so it hung 0.5 m over level ground
/// and up to 10 m over the foot of a bank, the low side of a slope or
/// the ground under a viaduct (68 stations); and a trench's slope rose
/// from 2.9 m out while a side platform reaches 4.8 m, the trench cut
/// only where the ground lay over the track's own middle (14 stations).
@MainActor
final class Map3DPlatformFootTests: XCTestCase {
    // MARK: - The rules

    /// A wall reaches ``Map3DScene/Builder/platformTuck`` under the
    /// ground at its edge, and is never shorter than the platform's own
    /// body.
    func testAWallHangsToUnderTheGround() {
        let depth = Map3DScene.Builder.platformHeight + Map3DScene.Builder.bedDrop
        // Over a bank's foot 6 m under its top: 6.3 m.
        XCTAssertEqual(Map3DScene.Builder.platformDrop(top: 30, ground: 24, depth: depth), 6.3, accuracy: 0.001)
        // On level ground (its top 2 m over it): 2.3 m, where it hung
        // 1.5 m and showed 0.5 m of air.
        XCTAssertEqual(Map3DScene.Builder.platformDrop(top: 22, ground: 20, depth: depth), 2.3, accuracy: 0.001)
        // Ground over its bed (a trench's rim, a hillside): its own body.
        XCTAssertEqual(Map3DScene.Builder.platformDrop(top: 22, ground: 25, depth: depth), depth, accuracy: 0.001)
    }

    /// Ground higher than 0.3 m under a platform's top would lie over
    /// it; lower ground only banks up against its wall.
    func testGroundNearItsTopBuriesAPlatform() {
        let rail: Float = 20.85, top = rail + Map3DScene.Builder.platformHeight
        XCTAssertTrue(Map3DTrenches.buriesPlatform(ground: top, rail: rail))
        XCTAssertTrue(Map3DTrenches.buriesPlatform(ground: top - 0.2, rail: rail))
        XCTAssertFalse(Map3DTrenches.buriesPlatform(ground: top - 0.4, rail: rail))
        // Lowered tram stops also trigger trench widening when hills come over their top.
        let tramTop = rail + Map3DTramStop.top
        XCTAssertTrue(Map3DTrenches.buriesPlatform(ground: tramTop, rail: rail, top: Map3DTramStop.top))
        XCTAssertTrue(Map3DTrenches.buriesPlatform(ground: tramTop - 0.2, rail: rail, top: Map3DTramStop.top))
        XCTAssertFalse(Map3DTrenches.buriesPlatform(ground: tramTop - 0.4, rail: rail, top: Map3DTramStop.top))
        // Level ground, 2 m under it.
        XCTAssertFalse(Map3DTrenches.buriesPlatform(ground: 20, rail: rail))
        // A side platform and the High Speed Rail's fit the wider floor.
        XCTAssertGreaterThanOrEqual(Map3DTrenches.platformReach, Map3DScene.Builder.highSpeedPlatformEdge + Map3DScene.Builder.platformWidth)
    }

    // MARK: - A hillside, a bank and a viaduct

    /// A level track 600 m along x at y 512 m with a station's platform
    /// at its middle, its rails `over` metres above ground that rises
    /// `slope` metres each 64 m towards +y (20 m at the track).
    private func world(slope: Int, over: Int64 = 0, structure: TrackStructure = .surface) throws -> (world: GameWorld, station: StationID) {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        var heights = [Int16](repeating: 20, count: side * side)
        for row in 0..<side {
            for column in 0..<side { heights[row * side + column] = Int16(20 + slope * (row - 8)) }
        }
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: heights))])
        let nodes = try [Int64(200), 800].map { x in
            try world.buildTrackNode(at: WorldCoordinate(x: x * 64, y: 512 * 64, z: (20 + over) * 64))
        }
        let edge = try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: structure)
        let station = try world.buildStation(named: "坡", at: PlanPoint(x: 500 * 64, y: 512 * 64)).id
        try world.addTrackPlatform(station, on: edge, from: 220 * 64, to: 380 * 64)
        return (world, station)
    }

    /// A platform across a slope of 1 in 2: on the high side the ground
    /// is cut back behind it (it lay 0.4 m over its outer edge), on the
    /// low side its wall goes down to the ground (it hung 2.4 m over it);
    /// the track itself, level with the ground at its middle, is in no
    /// trench of its own.
    func testAPlatformAcrossASlopeIsCutIntoItAndWalledDownIt() throws {
        var sides: Set<Bool> = []
        for slope in [32, -32] {
            let made = try world(slope: slope)
            let found = try XCTUnwrap(Self.measure(world: made.world, heights: nil, station: made.station).first, "a platform")
            sides.insert(found.uphill)
            XCTAssertEqual(found.kind, "walls")
            XCTAssertLessThanOrEqual(found.float, 0.01, "\(found)")
            XCTAssertLessThanOrEqual(found.over, 0.05, "\(found)")
            if found.uphill {
                // Its trench's floor reaches behind it, on its side only.
                XCTAssertEqual(found.floors.max() ?? 0, Map3DTrenches.platformReach, accuracy: 0.001, "\(found)")
                XCTAssertEqual(found.floors.min() ?? -1, 0, accuracy: 0.001, "none on the low side: \(found)")
                // Its floor is what is drawn under the platform now.
                XCTAssertEqual(found.over, -(Map3DScene.Builder.platformHeight + Map3DScene.Builder.bedDrop + Map3DTrenches.floorDrop), accuracy: 0.05, "\(found)")
            } else {
                // No trench; a wall 2.4 m + its body + the tuck.
                XCTAssertTrue(found.floors.isEmpty, "\(found)")
                XCTAssertEqual(found.tallest, 4.8 / 2 + 2 + Map3DScene.Builder.platformTuck, accuracy: 0.2, "\(found)")
            }
        }
        XCTAssertEqual(sides, [true, false], "the platform on the high side of one slope and the low side of the other")
    }

    /// On level ground nothing is cut, and the wall closes the 0.5 m
    /// that showed under every platform.
    func testOnLevelGroundNothingIsCut() throws {
        let made = try world(slope: 0)
        let found = try XCTUnwrap(Self.measure(world: made.world, heights: nil, station: made.station).first, "a platform")
        XCTAssertTrue(found.floors.isEmpty, "\(found)")
        XCTAssertEqual(found.tallest, 2 + Map3DScene.Builder.platformTuck, accuracy: 0.01, "\(found)")
        XCTAssertLessThanOrEqual(found.float, 0.01, "\(found)")
        XCTAssertLessThanOrEqual(found.over, 0.05, "\(found)")
    }

    /// On track 3 m over the ground (a bank) its walls reach the ground.
    func testOnABankItsWallsReachTheGround() throws {
        let made = try world(slope: 0, over: 3, structure: .automatic)
        let found = try XCTUnwrap(Self.measure(world: made.world, heights: nil, station: made.station).first, "a platform")
        XCTAssertEqual(found.structure, .surface)
        XCTAssertEqual(found.kind, "walls")
        XCTAssertEqual(found.tallest, 5 + Map3DScene.Builder.platformTuck, accuracy: 0.01, "\(found)")
        XCTAssertLessThanOrEqual(found.float, 0.01, "\(found)")
    }

    /// On a viaduct the deck is widened under it, out to its outer edge.
    func testOnAViaductItRestsOnTheDeck() throws {
        let made = try world(slope: 0, over: 10, structure: .elevated)
        let found = try XCTUnwrap(Self.measure(world: made.world, heights: nil, station: made.station).first, "a platform")
        XCTAssertEqual(found.kind, "deck")
        XCTAssertEqual(found.deckUnder, 0, accuracy: 0.02, "the deck's top at its foot: \(found)")
    }

    /// Its two ends are closed: four triangles more than its top, its
    /// two walls and its edge line.
    func testItsEndsAreClosed() {
        let line = [Map3DPoint(0, 5, 0), Map3DPoint(10, 5, 0), Map3DPoint(20, 5, 0)]
        var mesh = Map3DMesh()
        let drops: (left: [Float], right: [Float]) = ([2, 3, 4], [2, 2, 2])
        Map3DScene.Builder.addPlatformEnds(along: line, shifts: [3, 3, 3], halves: [1.6, 1.6, 1.6], depth: 1.5, drops: drops, into: &mesh)
        XCTAssertEqual(mesh.triangleCount, 4)
        let top = 5 + Map3DScene.Builder.platformHeight
        XCTAssertEqual(mesh.vertices.map(\.y).max() ?? 0, top, accuracy: 0.001)
        // Down as far as the longer wall at the last end.
        XCTAssertEqual(mesh.vertices.map(\.y).min() ?? 0, top - 4, accuracy: 0.001)
    }

    // MARK: - The stations the audit named

    private func session(_ network: String) throws -> GameSession {
        let session = try RealLineAcquisitionTests.game(round: network, side: 1 << 21, heights: true)
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.network == network || $0.id == network }, "\(network) on sale")
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        return session
    }

    /// Every platform of `name` stands on the ground or a deck and has
    /// no ground over it.
    private func found(_ name: String, in session: GameSession, file: StaticString = #filePath, line: UInt = #line) throws -> [Measured] {
        let station = try XCTUnwrap(session.world.stations.first { $0.name == name }, name, file: file, line: line)
        let found = try Self.measure(world: session.world, heights: session.heights, station: station.id)
        XCTAssertFalse(found.isEmpty, "\(name)'s platforms", file: file, line: line)
        for platform in found {
            XCTAssertLessThanOrEqual(platform.float, 0.05, "\(platform)", file: file, line: line)
            XCTAssertLessThanOrEqual(platform.over, 0.05, "\(platform)", file: file, line: line)
        }
        return found
    }

    /// The Shen'ao Line: Badouzi's platform across the slope over the
    /// sea (the audit: 4.05 m over the ground at its outer edge) and
    /// Haikeguan's in a cutting (its slope 0.10 m over its outer edge).
    func testBadouziAndHaikeguan() throws {
        let session = try session("SHENAO")
        let badouzi = try found("八斗子", in: session)
        XCTAssertGreaterThan(badouzi.map(\.tallest).max() ?? 0, 3, "a retaining wall: \(badouzi)")
        let haikeguan = try found("海科館", in: session)
        XCTAssertTrue(haikeguan.contains { $0.floors.contains { abs($0 - Map3DTrenches.platformReach) < 0.001 } }, "its trench widened: \(haikeguan)")
    }

    /// The Neiwan Line's Fugui, high over the valley's side (the audit:
    /// 8.55 m over the ground): on a viaduct's deck, or on a bank with
    /// its walls down to the ground.
    func testFugui() throws {
        let fugui = try found("富貴", in: try session("NEIWAN"))
        XCTAssertTrue(fugui.allSatisfy { $0.kind == "deck" || $0.tallest > 5 }, "\(fugui)")
    }

    /// The Ankeng light rail's Shuangcheng, its islands in a cutting.
    func testShuangcheng() throws {
        _ = try found("雙城", in: try session("ntalrt:K"))
    }

    /// The Pingxi Line's Sandiaoling and Shifen, their islands in a
    /// cutting.
    func testSandiaolingAndShifen() throws {
        let session = try session("PINGXI")
        _ = try found("三貂嶺", in: session)
        _ = try found("十分", in: session)
    }

    // MARK: - The measure

    struct Measured: CustomStringConvertible {
        let name: String
        let structure: TrackStructure
        /// `deck` (on a viaduct's deck, widened), `walls` (on the ground,
        /// its walls down to it) or `none` (a guideway's, a truss's, a
        /// tram stop).
        let kind: String
        /// How far its walls' feet stand over the open ground under its
        /// two edges, at each point of its line and three between each
        /// two, at the most, metres (0 on a deck).
        let float: Float
        /// How far the drawn ground (the land and what lies on it, a
        /// trench's floor and slopes) lies over its top, inside its
        /// edges, at the most; `-infinity` with none drawn under it.
        let over: Float
        /// Its tallest wall.
        let tallest: Float
        /// How far the deck's top lies under its foot at its outer edge.
        let deckUnder: Float
        /// Whether the ground behind it is higher than under its track.
        let uphill: Bool
        /// The floors' reaches each side of the trench sections beside it.
        let floors: [Float]

        var description: String {
            func f(_ value: Float) -> String { String(format: "%.2f", value) }
            return "\(name) \(structure) \(kind): foot over ground \(f(float)), ground over top \(f(over)), tallest wall \(f(tallest)), "
                + "floors \(Set(floors.map { f($0) }).sorted())"
        }
    }

    /// The platforms of `station` in a scene 500 m round it, laid as the
    /// game lays them (the ground, the trenches, the track, the
    /// platforms).
    static func measure(world: GameWorld, heights: HeightGrid?, station id: StationID) throws -> [Measured] {
        let station = try XCTUnwrap(world.station(id: id))
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = 500 * metre
        let x = Double(station.location.x), y = Double(station.location.y)
        let region = WorldRegion(minX: x - reach, minY: y - reach, maxX: x + reach, maxY: y + reach)
        var builder = Map3DScene.Builder(originX: x, originY: y, region: region, world: world, heights: heights)
        let snapshot = world.railwaySnapshot()
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround()
        _ = builder.addTrack(snapshot)
        builder.addTrenches()
        builder.addPlatforms(snapshot)
        let all = (Array(builder.meshes.values) + Array(builder.nearMeshes.values)).flatMap { mesh in
            stride(from: 0, to: mesh.indices.count - 2, by: 3).map { index in (0..<3).map { mesh.vertices[Int(mesh.indices[index + $0])] } }
        }
        let groundColours = Map3DTrenchTests.groundColours.union([Map3DPalette.embankment])
        let sections = builder.trackCover.trenches.runs.flatMap { $0 }
        var found: [Measured] = []
        for platform in builder.state.platforms.laidPlatforms where platform.station == id {
            let line = platform.line, across = Map3DMesh.acrossDirections(line)
            let sign: Float = platform.offset >= 0 ? 1 : -1
            let edges = [platform.offset - platform.width / 2, platform.offset + platform.width / 2]
            let minX = line.map(\.x).min()! - 12, maxX = line.map(\.x).max()! + 12
            let minZ = line.map(\.z).min()! - 12, maxZ = line.map(\.z).max()! + 12
            let near = all.filter { triangle in
                triangle.contains { $0.x > minX && $0.x < maxX && $0.z > minZ && $0.z < maxZ }
            }
            let ground = near.filter { groundColours.contains($0[0].color) }
            var float: Float = -.infinity, over: Float = -.infinity, tallest: Float = 0, deckUnder: Float = .infinity
            for index in line.indices {
                let top = line[index].y + Map3DScene.Builder.platformHeight
                // Its walls' feet against the open ground, here and
                // between this point and the next.
                if let drops = platform.drops {
                    for (slot, lateral) in edges.enumerated() {
                        let hangs = slot == 0 ? drops.left : drops.right
                        tallest = max(tallest, hangs[index])
                        for share: Float in index + 1 < line.count ? [0, 0.25, 0.5, 0.75] : [0] {
                            let next = min(index + 1, line.count - 1)
                            let a = line[index] + across[index] * lateral, b = line[next] + across[next] * lateral
                            let p = a + (b - a) * share
                            let foot = (top - hangs[index]) + ((line[next].y + Map3DScene.Builder.platformHeight - hangs[next]) - (top - hangs[index])) * share
                            float = max(float, foot - builder.openGround(x: p.x, z: p.z))
                        }
                    }
                } else if platform.onDeck {
                    float = max(float, 0)
                    // The deck under its outer edge.
                    let p = line[index] + across[index] * (platform.offset + sign * (platform.width / 2 - 0.3))
                    let foot = line[index].y - Map3DScene.Builder.bedDrop
                    let decks = Map3DTrenchTests.heights(over: p.x, p.z, in: near, colours: [Map3DPalette.concrete]).filter { $0 <= foot + 0.05 }
                    deckUnder = min(deckUnder, decks.max().map { foot - $0 } ?? .infinity)
                } else {
                    float = max(float, line[index].y - Map3DScene.Builder.bedDrop - builder.drawnGround(x: line[index].x, z: line[index].z))
                }
                // The drawn ground over it, inside its edges.
                for lateral in [edges[0] + 0.3, platform.offset, edges[1] - 0.3] {
                    let p = line[index] + across[index] * lateral
                    for height in Map3DTrenchTests.heights(over: p.x, p.z, in: ground, colours: groundColours) { over = max(over, height - top) }
                }
            }
            let middle = line[line.count / 2], side = across[line.count / 2]
            let behind = middle + side * (platform.offset + sign * platform.width / 2)
            let beside = sections.filter { section in line.contains { Map3DPoint($0.x - section.rail.x, 0, $0.z - section.rail.z).length < 6 } }
            found.append(Measured(
                name: station.name, structure: platform.structure, kind: platform.onDeck ? "deck" : platform.drops != nil ? "walls" : "none",
                float: float, over: over, tallest: tallest, deckUnder: deckUnder,
                uphill: builder.drawnGround(x: behind.x, z: behind.z) > builder.drawnGround(x: middle.x, z: middle.z),
                floors: beside.flatMap { [$0.floor.minus, $0.floor.plus] }
            ))
        }
        return found
    }

    /// Decision 1247: an embedded street-tram stop on a gentler hillside (over
    /// ``Map3DTramStop/top`` - ``Map3DTrenches/platformBury`` yet well below
    /// ``Map3DScene/Builder/platformHeight`` - ``Map3DTrenches/platformBury``)
    /// still widens its trench to ``Map3DTrenches/platformReach`` so the slope
    /// never buries the stop's outer edge.
    func testEmbeddedTramStopAcrossGentlerSlopeIsCutCleanly() throws {
        var widened = false
        for slope in [12, -12] {
            var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                      economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
            let side = GroundBlock.side
            var heights = [Int16](repeating: 20, count: side * side)
            for row in 0..<side {
                for column in 0..<side { heights[row * side + column] = Int16(20 + slope * (row - 8)) }
            }
            try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: heights))])
            let nodes = try [Int64(200), 800].map { x in
                try world.buildTrackNode(at: WorldCoordinate(x: x * 64, y: 512 * 64, z: 20 * 64))
            }
            let edge = try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .surface)
            let west = try world.buildStation(named: "西", at: PlanPoint(x: 300 * 64, y: 512 * 64)).id
            let east = try world.buildStation(named: "東", at: PlanPoint(x: 700 * 64, y: 512 * 64)).id
            try world.addTrackPlatform(west, on: edge, from: 88 * 64, to: 112 * 64)
            try world.addTrackPlatform(east, on: edge, from: 488 * 64, to: 512 * 64)
            let line = try world.createLine(named: "市電", stops: [west, east]).id
            try world.assignTrain(try world.purchaseTrain(named: "One", as: .c).id, to: line)
            let snapshot = world.railwaySnapshot()
            let (region, originX, originY) = Map3DScene.frame(world: world, focus: nil)
            var builder = Map3DScene.Builder(originX: originX, originY: originY, region: region, world: world)
            builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
            _ = builder.addTrack(snapshot)
            builder.addTrenches()
            builder.addPlatforms(snapshot)
            let faults = Map3DPlacementAuditTests.platformFaults(&builder, snapshot: snapshot)
            XCTAssertTrue(faults.buried.isEmpty, "embedded tram stops should not be buried (slope \(slope)): \(faults)")
            XCTAssertEqual(builder.state.platforms.laidPlatforms.map(\.tramStop), [true, true])
            let maxFloor = builder.trackCover.trenches.runs.flatMap { $0 }.map { max($0.floor.minus, $0.floor.plus) }.max() ?? 0
            if maxFloor >= Map3DTrenches.platformReach - 0.001 { widened = true }
        }
        XCTAssertTrue(widened, "uphill tram stop should widen trench floor to platformReach")
    }

    /// Decision 1247: two tracks sharing a cutting along a bend keep an overlap
    /// margin on their cutout rim past `shared / 2` without drawing an interior
    /// slope wall, closing any terrain sliver along the midline.
    func testSharedCurvedTrenchClosesMidlineWithoutSlopeWall() throws {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: [Int16](repeating: 35, count: side * side)))])
        let (_, originX, originY) = Map3DScene.frame(world: world, focus: nil)
        var builder = Map3DScene.Builder(originX: originX, originY: originY, region: WorldRegion(bounds: world.bounds), world: world)
        let inner: [Map3DPoint] = stride(from: -0.4 as Float, through: 0.4, by: 0.16).map { a in
            Map3DPoint(50 * sin(a), 29.35, 50 * cos(a) - 50)
        }
        let outer: [Map3DPoint] = stride(from: -0.4 as Float, through: 0.4, by: 0.16).map { a in
            Map3DPoint(57.2 * sin(a), 29.35, 57.2 * cos(a) - 50)
        }
        let innerRight = (outer[2] - inner[2]).dot(Map3DMesh.acrossDirections(inner)[2]) > 0
        let outerRight = (inner[2] - outer[2]).dot(Map3DMesh.acrossDirections(outer)[2]) > 0
        let platforms = [
            Array(repeating: (minus: !innerRight, plus: innerRight), count: inner.count),
            Array(repeating: (minus: !outerRight, plus: outerRight), count: outer.count),
        ]
        let trenches = Map3DTrackCover.trenches([
            (inner, [0...5], (false, false), platforms[0], false),
            (outer, [0...5], (false, false), platforms[1], false),
        ], builder: &builder)
        // Midpoints slightly past 3.6 m toward each track must remain inside at least one trench ring.
        for x: Float in [-12, -6, 0, 6, 12] {
            let z = sqrt(53.6 * 53.6 - x * x) - 50
            XCTAssertNotNil(trenches.piece(at: Map3DBaseMap.Point(x: Double(x), z: Double(z))), "uncut midline sliver at x=\(x)")
        }
        let mid = trenches.runs[0][2]
        let floor = innerRight ? mid.floor.plus : mid.floor.minus
        let rim = innerRight ? mid.rim.plus : mid.rim.minus
        let shared = innerRight ? mid.shared.plus : mid.shared.minus
        XCTAssertGreaterThan(rim, floor)
        XCTAssertTrue(shared)
    }

    // MARK: - The report

    /// The audit's two rules over every platform of the lines
    /// `PLATFORM_FOOT_REPORT` names (their networks, with commas:
    /// `PINGXI,SHENAO,ntalrt:K`), printed; a report, not a check.
    func testReport() throws {
        guard let wanted = ProcessInfo.processInfo.environment["PLATFORM_FOOT_REPORT"] else { throw XCTSkip("set PLATFORM_FOOT_REPORT") }
        for network in wanted.split(separator: ",").map(String.init) {
            let session = try session(network)
            var floating = 0, buried = 0, count = 0
            for station in session.world.stations where !station.isDepot {
                for platform in try Self.measure(world: session.world, heights: session.heights, station: station.id) {
                    count += 1
                    if platform.float > 0.65 { floating += 1 }
                    if platform.over > 0.05 { buried += 1 }
                    print("PLATFORM-FOOT \(network) \(platform)")
                }
            }
            print("PLATFORM-FOOT == \(network): \(count) platforms, \(floating) over the ground by more than 0.65 m, \(buried) under it by more than 0.05 m")
        }
    }
}
