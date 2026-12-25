@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1905: the light rails' stops are the studio's model, near and
/// far, its two platforms each beside its own track.
@MainActor
final class Map3DLightRailStationTests: XCTestCase {
    private typealias Stop = Map3DLightRailStation
    private typealias Bounds = (low: SIMD3<Float>, high: SIMD3<Float>)

    private func bounds(_ mesh: LandmarkMesh) -> Bounds {
        mesh.vertices.reduce((SIMD3(repeating: .infinity), SIMD3(repeating: -.infinity))) { sum, vertex in
            let at = SIMD3(vertex.x, vertex.y, vertex.z)
            return (pointwiseMin(sum.0, at), pointwiseMax(sum.1, at))
        }
    }

    /// Decision 2070: a platform of no point or of one tells no way along,
    /// and leaves the way the trains stand at the one across open instead
    /// of stopping the app; two points or more, as before.
    func testAPlatformOfFewerThanTwoPointsTellsNoWay() throws {
        XCTAssertNil(Stop.along([]))
        XCTAssertNil(Stop.along([Map3DPoint(1, 0, 2)]))
        XCTAssertEqual(Stop.along([Map3DPoint(1, 0, 2), Map3DPoint(5, 0, 2)]), Map3DPoint(4, 0, 0))
        XCTAssertEqual(Stop.along([Map3DPoint(1, 0, 2), Map3DPoint(5, 0, 2), Map3DPoint(9, 1, 4)]), Map3DPoint(8, 1, 2))
        let east = Map3DPoint(1, 0, 0), west = Map3DPoint(-1, 0, 0)
        for tram in [Map3DPlatformProps.Stands.forward, .backward] {
            XCTAssertEqual(Stop.stands(along: nil, across: east, tram: tram), [])
            XCTAssertEqual(Stop.stands(along: east, across: nil, tram: tram), [])
            XCTAssertEqual(Stop.stands(along: Stop.along([]), across: Stop.along([east]), tram: tram), [])
        }
        // Running the other way, the trains stand the same way; the same
        // way, the other.
        XCTAssertEqual(Stop.stands(along: west, across: east, tram: .forward), .forward)
        XCTAssertEqual(Stop.stands(along: west, across: east, tram: .backward), .backward)
        XCTAssertEqual(Stop.stands(along: east, across: east, tram: .forward), .backward)
        XCTAssertEqual(Stop.stands(along: east, across: east, tram: .backward), .forward)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/GamePresentation/Map3DLightRailStation.swift"), encoding: .utf8)
        XCTAssertFalse(source.contains("points.last!"))
        XCTAssertFalse(source.contains(".points[0]"))
    }

    /// Both models have their faces, the far one fewer.
    func testBothModelsAreThere() {
        XCTAssertNotNil(Stop.encoded["tw-kit-light-rail-station"])
        XCTAssertNotNil(Stop.encoded["tw-kit-light-rail-station-far"])
        let near = Stop.model(full: true), far = Stop.model(full: false)
        // Read back, each face has its own three corners (the files' 2,070
        // and 932 shared ones).
        XCTAssertEqual(near.vertices.count, 9_396)
        XCTAssertEqual(near.indices.count / 3, 3_132)
        XCTAssertEqual(far.vertices.count, 4_152)
        XCTAssertEqual(far.indices.count / 3, 1_384)
        XCTAssertLessThan(far.indices.count, near.indices.count)
    }

    /// 38 m by 16.6 m, founded 0.25 m into the ground, the platforms' top
    /// 0.35 m over it; only the game's colours.
    func testItsSizeAndColours() {
        for full in [true, false] {
            let model = Stop.model(full: full), box = bounds(model)
            XCTAssertEqual(box.high.x - box.low.x, Stop.length, accuracy: 0.05)
            XCTAssertEqual(box.high.y - box.low.y, Stop.width, accuracy: 0.05)
            XCTAssertEqual(box.low.z, -Stop.sink, accuracy: 0.011)
            let colours = Set(model.vertices.map(\.color))
            XCTAssertTrue(colours.isSubset(of: Set(Stop.palette)))
            // The yellow line is on the platform: its top is the platform's.
            let strip = model.vertices.filter { $0.color == Map3DPalette.hallWalls[4] }
            XCTAssertFalse(strip.isEmpty)
            XCTAssertEqual(strip.map(\.z).max() ?? 0, Stop.top, accuracy: 0.03)
            XCTAssertTrue(strip.allSatisfy { $0.layer == Map3DVertex.nightLit }, "lit after dark (decision 721)")
        }
    }

    /// Nothing over the two tracks, at any height: 3.65 m each side of the
    /// middle, and the platforms' edges 3.90 m from it.
    func testTheTracksAreClear() {
        for full in [true, false] {
            let model = Stop.model(full: full)
            for at in stride(from: 0, to: model.indices.count, by: 3) {
                let ys = model.indices[at..<at + 3].map { model.vertices[Int($0)].y }
                XCTAssertTrue(ys.allSatisfy { $0 >= Stop.clear - 0.011 } || ys.allSatisfy { $0 <= -Stop.clear + 0.011 }, "a face over the tracks: \(ys)")
            }
            let low = model.vertices.filter { $0.z <= Stop.top + 0.02 }.map { abs($0.y) }.min() ?? 0
            XCTAssertEqual(low, Stop.edge, accuracy: 0.03, "the platforms' edges")
        }
    }

    /// Its halves are its two platforms, no face lost.
    func testItsHalvesAreItsPlatforms() {
        for full in [true, false] {
            let left = Stop.platform(full: full, left: true), right = Stop.platform(full: full, left: false)
            XCTAssertEqual(left.indices.count + right.indices.count, Stop.model(full: full).indices.count)
            XCTAssertGreaterThan(bounds(left).low.y, 0)
            XCTAssertLessThan(bounds(right).high.y, 0)
        }
    }

    /// The kit's light-rail station is the model alone: the old slab and
    /// single track are gone from between its platforms.
    func testTheKitsStationIsTheModel() {
        for far in [false, true] {
            var kit = StationKitBuilder()
            kit.lightRailStation(far: far)
            XCTAssertEqual(kit.mesh.indices.count, Stop.model(full: !far).indices.count)
            // x front, y up, z right.
            XCTAssertGreaterThanOrEqual(kit.mesh.vertices.map { abs($0.z) }.min() ?? 0, Stop.clear - 0.011)
        }
    }

    func testWhereItStands() {
        XCTAssertTrue(Stop.stands(length: 48, island: false, room: .infinity))
        XCTAssertFalse(Stop.stands(length: 48, island: true, room: .infinity), "half an island")
        XCTAssertFalse(Stop.stands(length: 30, island: false, room: .infinity), "too short")
        XCTAssertFalse(Stop.stands(length: 48, island: false, room: 5), "a track behind it")
        XCTAssertEqual(Stop.shift(length: 48, stands: .forward), 5, accuracy: 0.001)
        XCTAssertEqual(Stop.shift(length: 48, stands: .backward), -5, accuracy: 0.001)
        XCTAssertEqual(Stop.shift(length: 38, stands: .forward), 0, accuracy: 0.001)
        // 48 m of a 200 m radius curve turning right as it runs: its right
        // is the inside, 19 m from the middle 1 m nearer the rails.
        let curve = (0...24).map { index -> Map3DPoint in
            let angle = Float(index - 12) * 2 / 200
            return Map3DPoint(200 * cos(angle), 0, 200 * sin(angle))
        }
        let path = Map3DStreetLife.Path(curve)!
        XCTAssertEqual(Stop.standBack(track: path, at: 24, side: 1), 1, accuracy: 0.05)
        XCTAssertEqual(Stop.standBack(track: path, at: 24, side: -1), 0, accuracy: 0.02)
    }

    /// A viaduct's parapet, 0.2 m higher than the platform's top, stops
    /// beside it, on its side only.
    func testTheParapetStopsAtThePlatform() {
        let line = stride(from: Float(-60), through: 60, by: 40).map { Map3DPoint($0, 9, 0) }
        // Running east, its right is south (+z).
        let opening = Stop.Opening(at: Map3DPoint(5, 9, 0), along: Map3DPoint(1, 0, 0), out: Map3DPoint(0, 0, 1), half: 19.2)
        let cut = Stop.cut(line, side: 1, at: [opening])
        XCTAssertEqual(cut.count, 2)
        XCTAssertEqual(cut.first?.last?.x ?? 0, -14.2, accuracy: 0.01)
        XCTAssertEqual(cut.last?.first?.x ?? 0, 24.2, accuracy: 0.01)
        XCTAssertEqual(cut.flatMap { $0 }.map(\.x).max(), 60)
        for whole in [Stop.cut(line, side: -1, at: [opening]), Stop.cut(line.reversed(), side: 1, at: [opening]), Stop.cut(line, side: 1, at: [])] {
            XCTAssertEqual(whole.count, 1)
            XCTAssertEqual(whole.first?.count, line.count)
        }
        XCTAssertEqual(Stop.cut(line.reversed(), side: -1, at: [opening]).count, 2)
        XCTAssertEqual(Stop.cut(line.map { $0 + Map3DPoint(0, 6, 0) }, side: 1, at: [opening]).count, 1, "a viaduct over it")
    }

    // MARK: On the real lines

    // C11 真愛碼頭 owns its own elevated station landmark (decision 1902),
    // leaving 37 standard light-rail kit stops on krtc:C.
    func testKaohsiung() throws { try check("krtc:C", ["krtc:C"], stops: 37, others: []) }
    func testDanhai() throws { try check("ntdlrt:V", ["ntdlrt:V", "ntdlrt:VB"], stops: 11, others: ["紅樹林", "崁頂", "淡水漁人碼頭"]) }
    func testAnkeng() throws { try check("ntalrt:K", ["ntalrt:K"], stops: 8, others: ["雙城"]) }

    /// Buys `lines` and looks at each station: `stops` or more have the
    /// model at both platforms, `others` (islands) keep the game's own
    /// platforms, and no part of a model reaches into any track.
    private func check(_ round: String, _ lines: [String], stops: Int, others: Set<String>) throws {
        let session = try RealLineAcquisitionTests.game(round: round, side: 1 << 21, heights: true, rules: .simple)
        for id in lines {
            let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id })
            XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        }
        let world = session.world, snapshot = world.railwaySnapshot(), metre = Double(WorldCoordinate.unitsPerMetre)
        var built = 0, masts = 0, walls = 0
        for station in world.stations where !station.isDepot && !station.isSignal {
            let x = Double(station.location.x), y = Double(station.location.y), reach = 150 * metre
            var builder = Map3DScene.Builder(originX: x, originY: y, region: WorldRegion(minX: x - reach, minY: y - reach, maxX: x + reach, maxY: y + reach),
                                             world: world, heights: session.heights)
            builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
            builder.addGround()
            _ = builder.addTrack(snapshot)
            builder.addTrenches()
            let before = builder.ownColourNear.mapValues(\.vertices.count)
            builder.addPlatforms(snapshot)
            let laid = builder.state.platforms.laidPlatforms.filter { $0.station == station.id }
            guard !laid.isEmpty else { continue }
            if others.contains(station.name) {
                XCTAssertFalse(laid.contains(where: \.tramStop), station.name)
                continue
            }
            XCTAssertTrue(laid.allSatisfy(\.tramStop), "\(station.name): \(laid.map(\.tramStop))")
            built += laid.allSatisfy(\.tramStop) ? 1 : 0
            XCTAssertFalse(builder.ownColourFar.isEmpty, "\(station.name): the far model")
            // The base under it reaches the ground, and says so: what is
            // laid carries the wall that is drawn.
            let faults = Map3DPlacementAuditTests.platformFaults(&builder, snapshot: snapshot)
            XCTAssertFalse(faults.floating.contains(station.id), "\(station.name): over the ground")
            XCTAssertFalse(faults.buried.contains(station.id), "\(station.name): in the ground")
            let drawn = builder.meshes.values.flatMap { $0.vertices }
            for platform in laid {
                guard let drops = platform.drops else { continue }
                walls += 1
                let out: Float = platform.offset > 0 ? 1 : -1, hang = out > 0 ? drops.right : drops.left
                for end in [0, platform.line.count - 1] {
                    let at = platform.line[end], foot: Float = at.y + Map3DScene.Builder.platformHeight - hang[end]
                    let found = drawn.contains { vertex in abs(vertex.y - foot) < 0.01 && hypotf(vertex.x - at.x, vertex.z - at.z) < 8 }
                    XCTAssertTrue(found, "\(station.name): no wall drawn down to \(foot)")
                }
            }

            // Every track near it, as short pieces.
            let tracks = builder.state.track.trackLines.filter { $0.kind != .tunnel }.flatMap { zip($0.points, $0.points.dropFirst()) }
                .filter { min($0.0.length, $0.1.length) < 200 }
            var worst: Float = .infinity
            for (key, mesh) in builder.ownColourNear {
                for vertex in mesh.vertices[(before[key] ?? 0)...] {
                    for (a, b) in tracks {
                        let along = b - a, flat = along.x * along.x + along.z * along.z
                        guard flat > 0 else { continue }
                        let t = min(max(((vertex.x - a.x) * along.x + (vertex.z - a.z) * along.z) / flat, 0), 1)
                        let up = vertex.y - (a.y + along.y * t)
                        // Over the cars' roofs only the canopy's edge, 0.25 m
                        // nearer; a track well over or under is another's.
                        guard up > -1, up < 6 else { continue }
                        let away = hypotf(vertex.x - a.x - along.x * t, vertex.z - a.z - along.z * t)
                        worst = min(worst, away + (up > 3.7 ? 0.25 : 0))
                    }
                }
            }
            XCTAssertGreaterThan(worst, Stop.trackEdge - 0.06, "\(station.name): nearest a track's middle")

            // The overhead line's masts stand behind the platforms' level
            // part and ramps, not on them.
            builder.addOverheadLine()
            masts += builder.state.overhead.masts.count
            for platform in laid {
                guard let path = Map3DStreetLife.Path(platform.line) else { continue }
                let middle = path.at(path.length / 2), side: Float = platform.offset > 0 ? 1 : -1
                let face = abs(platform.offset) - platform.width / 2
                for foot in builder.state.overhead.masts.map(\.foot) where abs(foot.y - middle.point.y) < 3 {
                    let away = Map3DPoint(foot.x - middle.point.x, 0, foot.z - middle.point.z), out = away.dot(middle.right) * side - face
                    XCTAssertFalse(abs(away.dot(middle.along)) < Stop.length / 2 && out > 0 && out < Stop.platformDepth, "\(station.name): a mast \(out) m in")
                }
            }
        }
        XCTAssertGreaterThanOrEqual(built, stops, round)
        XCTAssertGreaterThan(walls, 0, "\(round): some stand on a base")
        FileHandle.standardError.write(Data("LIGHT-RAIL \(round): \(built) stations, \(masts) masts, \(walls) walls\n".utf8))
    }
}
