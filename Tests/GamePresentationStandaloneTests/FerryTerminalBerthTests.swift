import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2445: the author, 2026-12-30: at Cijin the ferry lay off the
/// corner of the terminal instead of at its boarding decks. At a terminal
/// with a model of its own the boats berth end on to its boarding face, and
/// neither they nor the floating pier cut into it.
final class FerryTerminalBerthTests: XCTestCase {
    private typealias P2 = SIMD2<Float>

    private struct Laid {
        let world: GameWorld
        let line: Map3DFerries.Line
        /// Each terminal's middle in the scene.
        let middles: [Map3DPoint]
        let drawn: Map3DScene.DrawnWater
    }

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let water = Result {
        try WaterGrid(data: Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/RealWorld/taiwan_water.json")))
    }
    /// Gushan's terminal and Cijin's, as ``RealFerry/gushanCijin``'s piers.
    private static let terminals = ["tw-gushan-ferry", "tw-cijin-ferry"].compactMap { id in Map3DFerryTerminal.all.first { $0.landmark.id == id } }

    /// The real crossing on the real map, laid once.
    private static let laid: Result<Laid, Error> = Result {
        let resources = root.appendingPathComponent("RailwayGameApp/Resources/BaseMap")
        let tiles = try BaseMapTiles(data: Data(contentsOf: resources.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped))
        let footprints = try FootprintTiles(data: Data(contentsOf: resources.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped))
        let world = ScreenshotScene.gushanFerry.make(in: .traditionalChinese, water: try water.get())
        let route = try XCTUnwrap(world.ferryRoutes.first), frame = try XCTUnwrap(RealWorldFrame(world: world))
        let focus = (Double(route.piers[0].middle.x + route.piers[1].middle.x) / 2, Double(route.piers[0].middle.y + route.piers[1].middle.y) / 2)
        let scene = Map3DScene(world: world, focus: focus, baseMap: tiles, cityTiles: CityTileArea.areas(in: resources.appendingPathComponent("city")),
                               footprints: footprints)
        let line = try XCTUnwrap(Map3DFerries(world: world, scene: scene).lines.first)
        let middles = terminals.map { terminal in
            let at = frame.worldPosition(latitude: terminal.landmark.latitude, longitude: terminal.landmark.longitude)
            return scene.point(worldX: at.x, worldY: at.y, height: 0)
        }
        let between = (line.piers[0].berth + line.piers[1].berth) * 0.5
        return Laid(world: world, line: line, middles: middles, drawn: scene.drawnWater(round: between, radius: 800))
    }

    /// The triangles of a model with +x along `forward`, +y left of it, on
    /// the ground plane (x east, z south).
    private func placed(_ model: Map3DModelPack.Model, at: Map3DPoint, forward: Map3DPoint) -> [[P2]] {
        stride(from: 0, to: model.vertices.count, by: 3).map { k in
            (0..<3).map { corner in
                let v = model.vertices[k + corner]
                return P2(at.x + forward.x * v.x + forward.z * v.y, at.z + forward.z * v.x - forward.x * v.y)
            }
        }
    }

    private func placed(_ terminal: Map3DFerryTerminal, full: Bool, at middle: Map3DPoint) -> [[P2]] {
        let model = terminal.landmark.model(full: full)
        return stride(from: 0, to: model.indices.count, by: 3).map { k in
            (0..<3).map { let v = model.vertices[Int(model.indices[k + $0])]; return P2(middle.x + v.x, middle.z - v.y) }
        }
    }

    /// Whether `triangle` reaches into the box `length` by `width` round
    /// `middle`, its length along `forward`, seen from above.
    private func meets(_ triangle: [P2], middle: Map3DPoint, forward: Map3DPoint, length: Float, width: Float) -> Bool {
        var ring = triangle.map { p -> P2 in
            let d = P2(p.x - middle.x, p.y - middle.z)
            return P2(d.x * forward.x + d.y * forward.z, d.y * forward.x - d.x * forward.z)
        }
        for (axis, limit) in [(0, length / 2), (1, width / 2)] {
            for sign: Float in [1, -1] {
                var kept: [P2] = []
                for (a, b) in zip(ring, ring.dropFirst() + ring.prefix(1)) {
                    let from = limit - sign * a[axis], to = limit - sign * b[axis]
                    if from >= 0 { kept.append(a) }
                    if from * to < 0 { kept.append(a + (b - a) * (from / (from - to))) }
                }
                ring = kept
                if ring.isEmpty { return false }
            }
        }
        return true
    }

    /// The boats lie square to the boarding face, a metre off the deck
    /// (Cijin) or off the floating pier before the quay (Gushan), and come
    /// in and leave that way.
    func testTheBoatsBerthEndOnToTheBoardingFace() throws {
        let laid = try Self.laid.get(), line = laid.line
        XCTAssertEqual(Self.terminals.count, 2)
        XCTAssertEqual(line.boat, .cijin)
        for (index, terminal) in Self.terminals.enumerated() {
            let pier = line.piers[index], middle = laid.middles[index], name = terminal.landmark.id
            XCTAssertTrue(pier.isTerminal, name)
            XCTAssertEqual(pier.isDrawn, !terminal.hasDeck, name)
            let face = Map3DPoint(middle.x + terminal.face.east, pier.berth.y, middle.z - terminal.face.north)
            let out = Map3DPoint(terminal.out.east, 0, -terminal.out.north), off = pier.berth - face
            XCTAssertEqual(out.length, 1, accuracy: 0.001, name)
            XCTAssertEqual(off.x * out.z - off.z * out.x, 0, accuracy: 0.05, "\(name): beside the face's middle")
            let gap = off.dot(out) - line.boat.length / 2
            print("DECISION-2445 \(name): the boat's end \(gap) m off the face, its middle \((pier.berth - middle).length) m from the terminal's")
            XCTAssertEqual(gap, Map3DFerries.berthGap + (terminal.hasDeck ? 0 : Map3DFerryTerminal.pierOffshore + Map3DFerry.pontoonReach), accuracy: 0.05, name)
            for share in [0.0, 0.5, 1] {
                // At the first pier on the way back, at the last on the way out.
                let bow = Map3DFerries.place(.docked(pier: index, share: share, outbound: index == 1), on: line).forward
                XCTAssertGreaterThan(abs(bow.dot(out)), 0.999, "\(name): end on")
            }
        }
    }

    /// Seen from above, no part of a terminal's model, near or far, is
    /// under or over a boat lying there or on its first and last
    /// ``Map3DFerries/clearWay`` metres, nor Gushan's floating pier in its
    /// terminal.
    func testNothingCutsIntoATerminal() throws {
        let laid = try Self.laid.get(), line = laid.line, boat = line.boat
        let length = (line.piers[1].berth - line.piers[0].berth).length
        for (index, terminal) in Self.terminals.enumerated() {
            let pier = line.piers[index], name = terminal.landmark.id
            for full in [true, false] {
                let model = placed(terminal, full: full, at: laid.middles[index])
                XCTAssertGreaterThan(model.count, 1_000, name)
                var t: Float = 0, cuts = 0
                while true {
                    let at = index == 0 ? t : 1 - t
                    let point = Map3DFerries.point(line, leg: 0, at: at)
                    guard (point - pier.berth).length <= Map3DFerries.clearWay else { break }
                    let way = Map3DFerries.way(line, leg: 0, at: at)
                    cuts += model.filter { meets($0, middle: point, forward: way, length: boat.length, width: boat.beam) }.count
                    t += 2 / length
                }
                XCTAssertGreaterThan(t, 0)
                XCTAssertEqual(cuts, 0, "\(name) \(full): a boat in the terminal")
                guard pier.isDrawn else { continue }
                // All of the terminal on one side of a line, the pier on the other.
                func out(_ p: P2) -> Float { (p.x - pier.origin.x) * pier.out.x + (p.y - pier.origin.z) * pier.out.z }
                let floating = placed(Map3DFerry.pier(far: !full), at: pier.origin, forward: pier.out).joined().map(out).min() ?? 0
                let standing = model.joined().map(out).max() ?? 0
                print("DECISION-2445 \(name) \(full ? "near" : "far"): the floating pier \(floating - standing) m clear of the terminal")
                XCTAssertGreaterThan(floating, standing, "\(name) \(full): the floating pier in the terminal")
            }
        }
    }

    /// The whole outline of a boat on open water, clear of every building,
    /// at both berths and all the way over.
    func testTheCrossingIsOpenWater() throws {
        let laid = try Self.laid.get(), line = laid.line, boat = line.boat
        let course = try XCTUnwrap(line.courses[0])
        let length = (line.piers[1].berth - line.piers[0].berth).length
        print("DECISION-2445 the crossing: berths \(length) m apart, pulled \((course.0 - line.piers[0].berth).length) m out of Gushan and \((course.1 - line.piers[1].berth).length) m out of Cijin")
        for s in stride(from: Float(0), through: 1, by: 2 / length) {
            let point = Map3DFerries.point(line, leg: 0, at: s), way = Map3DFerries.way(line, leg: 0, at: s)
            for along: Float in [-0.5, -0.25, 0, 0.25, 0.5] {
                for aside: Float in [-0.5, 0, 0.5] {
                    let p = point + way * (along * boat.length) + Map3DPoint(-way.z, 0, way.x) * (aside * boat.beam)
                    XCTAssertTrue(laid.drawn.isOpenWater(x: p.x, z: p.z), "\(s) of the way, \(along) \(aside)")
                }
            }
        }
        // The boats waiting beside Gushan's berth too.
        for slot in 1...Map3DFerries.mostIdle {
            let idle = Map3DFerries.idle(slot, on: line)
            for along: Float in [-0.5, 0, 0.5] {
                let p = idle.point + idle.forward * (along * boat.length)
                XCTAssertTrue(laid.drawn.isOpenWater(x: p.x, z: p.z), "waiting boat \(slot), \(along)")
            }
        }
    }

    /// A tap on either terminal's building or a boat lying at it opens the
    /// crossing.
    func testATapOnTheTerminalOrItsBerthFindsTheFerry() throws {
        let laid = try Self.laid.get(), frame = try XCTUnwrap(RealWorldFrame(world: laid.world))
        for (index, terminal) in Self.terminals.enumerated() {
            let middle = frame.worldPosition(latitude: terminal.landmark.latitude, longitude: terminal.landmark.longitude)
            let off = laid.line.piers[index].berth - laid.middles[index], metre = Double(WorldCoordinate.unitsPerMetre)
            for (x, y) in [(middle.x, middle.y), (middle.x + Double(off.x) * metre, middle.y + Double(off.z) * metre)] {
                let found = try XCTUnwrap(RealFerry.station(near: PlanPoint(x: Int64(x), y: Int64(y)), in: laid.world), terminal.landmark.id)
                XCTAssertEqual(found.ferry, .gushanCijin)
                XCTAssertEqual(found.pier.name, RealFerry.gushanCijin.piers[index].name)
            }
        }
    }

    /// A pier the player lays by a terminal is that terminal's too; one
    /// away from both, and Tamsui's and Bali's, are looked for along the
    /// shore as before.
    func testOnlyPiersByATerminalTakeItsBerth() throws {
        let world = try Self.laid.get().world, route = try XCTUnwrap(world.ferryRoutes.first)
        XCTAssertEqual(Map3DFerryTerminal.terminals(of: route, in: world).mapValues(\.terminal.landmark.id), [0: "tw-gushan-ferry", 1: "tw-cijin-ferry"])
        // The same piers with another length: no real crossing's.
        let own = FerryRoute(id: route.id, piers: route.piers, legMetres: [route.legMetres[0] + 1], service: route.service, boats: 1)
        XCTAssertNil(RealFerry.matching(own, in: world))
        XCTAssertEqual(Map3DFerryTerminal.terminals(of: own, in: world)[1]?.terminal.landmark.id, "tw-cijin-ferry")
        let far = FerryRoute(id: route.id, piers: route.piers.map { CellPosition(row: $0.row + 8, column: $0.column + 8) },
                             legMetres: own.legMetres, service: route.service, boats: 1)
        XCTAssertTrue(Map3DFerryTerminal.terminals(of: far, in: world).isEmpty)
        let tamsui = ScreenshotScene.tamsuiFerry.make(in: .traditionalChinese, water: try Self.water.get())
        XCTAssertTrue(Map3DFerryTerminal.terminals(of: try XCTUnwrap(tamsui.ferryRoutes.first), in: tamsui).isEmpty)
    }
}
