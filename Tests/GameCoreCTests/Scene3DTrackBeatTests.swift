import Foundation
@testable import GameCore
@testable import GameCoreC
import GamePresentation
import XCTest

/// Decision 1982: a track bed's top tells the Android map's shader what
/// repeats along it (`meta` byte 2) and how far along the track it is (`u`),
/// with no vertex more and nothing else changed.
final class Scene3DTrackBeatTests: XCTestCase {
    private static let unit = Int64(WorldCoordinate.unitsPerMetre)

    /// The top of a stretch of bed: its four corners in the order the mesh
    /// lays them, left and right at its start, right and left at its end.
    private struct BedTop {
        let corners: [RGVertex3D]
        var start: (x: Float, z: Float) { ((corners[0].x + corners[1].x) / 2, (corners[0].z + corners[1].z) / 2) }
        var end: (x: Float, z: Float) { ((corners[2].x + corners[3].x) / 2, (corners[2].z + corners[3].z) / 2) }
        var length: Float { hypotf(end.x - start.x, end.z - start.z) }
        var width: Float { hypotf(corners[1].x - corners[0].x, corners[1].z - corners[0].z) }
    }

    private func beat(_ vertex: RGVertex3D) -> UInt8 { UInt8(truncatingIfNeeded: vertex.meta >> 16) }

    private func bedTops(of mesh: Scene3DMesh) -> [BedTop] {
        let marked = mesh.vertices.filter { beat($0) != 0 }
        XCTAssertEqual(marked.count % 4, 0)
        return stride(from: 0, to: marked.count, by: 4).map { BedTop(corners: Array(marked[$0..<$0 + 4])) }
    }

    /// Each top runs its own length on, from where the one before it on the
    /// same track ended.
    private func checkMetres(_ tops: [BedTop], file: StaticString = #filePath, line: UInt = #line) {
        var before: BedTop?
        var joined = 0
        for top in tops {
            let c = top.corners
            XCTAssertEqual(Set(c.map(beat)).count, 1, file: file, line: line)
            XCTAssertEqual(c[0].u, c[1].u, file: file, line: line)
            XCTAssertEqual(c[2].u, c[3].u, file: file, line: line)
            XCTAssertGreaterThan(c[2].u, c[0].u, "along the track, only on", file: file, line: line)
            XCTAssertEqual(c[2].u - c[0].u, top.length, accuracy: 0.02, file: file, line: line)
            XCTAssertEqual(c[0].v, -c[1].v, accuracy: 1e-4, file: file, line: line)
            XCTAssertEqual(c[1].v - c[0].v, top.width, accuracy: 0.01, file: file, line: line)
            if let before, abs(before.end.x - top.start.x) + abs(before.end.z - top.start.z) < 0.01, c[0].u != 0 {
                XCTAssertEqual(c[0].u, before.corners[2].u, accuracy: 0.02, "on from the last", file: file, line: line)
                joined += 1
            }
            before = top
        }
        XCTAssertGreaterThan(joined, 0, file: file, line: line)
    }

    func testTheDemoSavesBedsAloneAreMarked() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("SaveFixtures").appendingPathComponent(GameCoreCTests.save))
        let world = try JSONDecoder().decode(SavedGame.self, from: data).world
        let mesh = Scene3DBuilder.build(world: world, centerX: 0, centerZ: 0, radiusMetres: 6_000)
        // Decision 2349: ballast banked up under a curve's outer rail lies on
        // one side of the track; its `v` is still the metres to the right of
        // the track's middle, and it runs only on as the bed under it does.
        let tops = bedTops(of: mesh), banked = tops.filter { $0.corners[0].v != -$0.corners[1].v }
        for top in banked {
            XCTAssertLessThan(top.corners[0].v, top.corners[1].v)
            XCTAssertTrue(top.corners.allSatisfy { abs($0.v) <= 1.9 })
            XCTAssertGreaterThan(top.corners[2].u, top.corners[0].u)
            // Along the track's middle, so an edge to the curve's outside is longer.
            XCTAssertEqual(top.corners[2].u - top.corners[0].u, top.length, accuracy: 0.02 + top.length * 0.06)
        }
        checkMetres(tops.filter { $0.corners[0].v == -$0.corners[1].v })
        // Every bed's top, and nothing else: not the rails, not a platform's yellow edge.
        for vertex in mesh.vertices { XCTAssertEqual(beat(vertex) != 0, vertex.color == Scene3DPalette.ballast) }
        XCTAssertTrue(mesh.vertices.contains { $0.color == Scene3DPalette.railTop && $0.surface == .nightLit })
        XCTAssertTrue(mesh.vertices.contains { $0.color == Scene3DPalette.platformEdge && $0.surface == .nightLit })
        // No surface code more, and none folded at the shader's 7,488 m.
        XCTAssertTrue(mesh.vertices.allSatisfy { $0.surface != nil })
        XCTAssertNil(RGVertexSurface(rawValue: 18))
    }

    func testGroundTrackHasSleepersAndAViaductJoints() throws {
        var world = try emptyWorld(widthMetres: 9_000)
        for (y, z, structure) in [(Int64(150), Int64(0), TrackStructure.surface), (250, 12, .elevated)] {
            let a = try world.buildTrackNode(at: WorldCoordinate(x: 100 * Self.unit, y: y * Self.unit, z: z * Self.unit))
            let b = try world.buildTrackNode(at: WorldCoordinate(x: 8_700 * Self.unit, y: y * Self.unit, z: z * Self.unit))
            _ = try world.buildTrackEdge(from: a, to: b, structure: structure, gauge: .cape)
        }
        let tops = bedTops(of: Scene3DBuilder.build(world: world, centerX: 0, centerZ: 0, radiusMetres: 12_000))
        XCTAssertEqual(Set(tops.map { beat($0.corners[0]) }), [RGTrackBeat.sleepers.rawValue, RGTrackBeat.slabs.rawValue])
        for kind in [RGTrackBeat.sleepers, .slabs] {
            let own = tops.filter { beat($0.corners[0]) == kind.rawValue }
            XCTAssertEqual(own.map { $0.length }.reduce(0, +), 8_600, accuracy: 1)
            XCTAssertEqual(try XCTUnwrap(own.last).corners[2].u, 8_600, accuracy: 1, "the metres go on past 7,488")
        }
    }

    func testAQuadTracksBedSaysWhetherItIsASlab() throws {
        for slab in [false, true] {
            var world = try emptyWorld(widthMetres: 1_800)
            let offsets = Map3DTrackLayout.quad(.through).centres
            var slots: [QuadSceneLayoutSpec.TrackSlot] = []
            for (role, offset) in zip(QuadTrackOrder.directional(.outer).slots, offsets) {
                let y = Int64((220 + offset) * Double(Self.unit))
                let a = try world.buildTrackNode(at: WorldCoordinate(x: 100 * Self.unit, y: y, z: 12 * Self.unit))
                let b = try world.buildTrackNode(at: WorldCoordinate(x: 460 * Self.unit, y: y, z: 12 * Self.unit))
                slots.append(.init(track: role, edges: [try world.buildTrackEdge(from: a, to: b, structure: .elevated, gauge: .cape)]))
            }
            let spec = QuadSceneLayoutSpec(
                id: "beat-\(slab)", order: .directional(.outer), section: .through, gauge: .cape, barrier: .parapet, tracks: slots, slabTrack: slab
            )
            let mesh = QuadSceneLayoutRegistry.$injected.withValue([spec]) {
                Scene3DBuilder.build(world: world, centerX: 0, centerZ: 0, radiusMetres: 2_000)
            }
            let tops = bedTops(of: mesh)
            XCTAssertEqual(tops.map { $0.length }.reduce(0, +), 4 * 360, accuracy: 1)
            for top in tops {
                XCTAssertEqual(beat(top.corners[0]), (slab ? RGTrackBeat.slabs : .sleepers).rawValue)
                XCTAssertEqual(top.corners[0].surface, slab ? .concrete : .nightLit)
                XCTAssertEqual(top.corners[2].u - top.corners[0].u, top.length, accuracy: 0.02)
            }
        }
    }

    /// The mark changes a top's `u`, `v` and beat, and nothing else.
    func testAMarkAddsNoVertex() {
        var plain = Scene3DMesh(), marked = Scene3DMesh()
        plain.addBeam(ax: 3, az: 4, ayTop: 1, ayBot: 0, bx: 33, bz: 44, byTop: 2, byBot: 1, halfWidth: 2.5, topColor: 1, sideColor: 2, topSurface: .nightLit)
        marked.addBeam(ax: 3, az: 4, ayTop: 1, ayBot: 0, bx: 33, bz: 44, byTop: 2, byBot: 1, halfWidth: 2.5, topColor: 1, sideColor: 2, topSurface: .nightLit,
                       topBeat: .slabs, along: 100)
        let line = [QuadSceneVec3(0, 5, 0), QuadSceneVec3(12, 5, 0), QuadSceneVec3(20, 5, 6)]
        plain.addPolylineRibbon(along: line, width: 3, topLift: 0, bottomLift: -1, topColor: 1, sideColor: 2, topSurface: .nightLit, capStart: true)
        marked.addPolylineRibbon(along: line, width: 3, topLift: 0, bottomLift: -1, topColor: 1, sideColor: 2, topSurface: .nightLit, topBeat: .sleepers, capStart: true)
        XCTAssertEqual(plain.indices, marked.indices)
        XCTAssertEqual(plain.vertices.count, marked.vertices.count)
        for (before, after) in zip(plain.vertices, marked.vertices) {
            var back = after
            if after.color == 1 {
                XCTAssertNotEqual(beat(after), 0)
                (back.u, back.v, back.meta) = (before.u, before.v, after.meta & 0xFF00_FFFF)
            }
            XCTAssertEqual(before, back)
        }
        let tops = bedTops(of: marked)
        XCTAssertEqual(tops.map { $0.corners[0].u }, [100, 0, 12])
        XCTAssertEqual(tops.map { $0.corners[2].u }, [150, 12, 22])
        XCTAssertEqual(tops[0].corners.map(\.v), [-2.5, 2.5, 2.5, -2.5])
    }

    /// The numbers `SpeedSense3DTest` holds the Android app to are iOS's.
    func testTheAndroidShuttersTableIsIOSs() {
        let table: [(kmh: Float, shares: [Float])] = [
            (0, [1, 1, 1]), (30, [0.85051, 0.99775, 0.99843]), (65, [0, 0.98944, 0.99266]),
            (120, [0, 0.96429, 0.97512]), (300, [0, 0.78915, 0.85051]),
        ]
        for row in table {
            for (beat, share) in zip(Map3DSpeedSense.TrackBeat.allCases, row.shares) {
                XCTAssertEqual(Map3DSpeedSense.shutterShare(speed: row.kmh / 3.6, period: beat.rawValue), share, accuracy: 2e-5, "\(row.kmh) \(beat)")
            }
        }
    }

    private func emptyWorld(widthMetres: Int64) throws -> GameWorld {
        try GameWorld(
            bounds: WorldBounds(width: widthMetres * Self.unit, height: 500 * Self.unit),
            economy: GameEconomy(balance: 1_000_000_000_000, costs: ConstructionCosts(track: 0, station: 0, train: 0)),
            clock: GameClock(speed: .paused)
        )
    }
}
