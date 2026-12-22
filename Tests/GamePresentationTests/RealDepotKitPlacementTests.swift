import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1820: the depot kit's sheds (``Map3DRealDepotKit``) over the
/// real stabling tracks of three Taiwan metro depots: their models, the
/// table they stand by (``RealDepotKitSite``) against the tracks the game
/// lays (``RealLineDepotTrace``), and the scenes of the three depots.
@MainActor
final class RealDepotKitPlacementTests: XCTestCase {
    // MARK: The models

    /// Each shed is its GLB's triangles, its roof apart in a colour of its
    /// own, in ``Map3DPalette``'s colours only; a box far off.
    func testTheShedsAndTheirRoofs() throws {
        for (shed, triangles, roof) in [(Map3DRealDepotKit.Shed.twoTrack, 872, 24), (.fourTrack, 1_276, 48)] {
            let cladding = Map3DDepotFacilities.claddings[1], colours = Map3DRealDepotKit.palette(cladding: cladding)
            let model = try XCTUnwrap(Map3DRealDepotKit.model(shed, cladding: cladding), shed.rawValue)
            XCTAssertEqual((model.shell.vertices.count + model.roof.vertices.count) / 3, triangles)
            XCTAssertEqual(model.roof.vertices.count / 3, roof)
            XCTAssertEqual(Set(model.roof.vertices.map(\.color)), [colours[Map3DRealDepotKit.roofSlot]])
            XCTAssertEqual(Set(model.shell.vertices.map(\.color)), Set(colours).subtracting([colours[Map3DRealDepotKit.roofSlot]]))
            XCTAssertEqual(model.shell.maximum.x - model.shell.minimum.x, shed.length, accuracy: 0.02)
            XCTAssertEqual(model.shell.maximum.y - model.shell.minimum.y, shed.width, accuracy: 0.02)
            XCTAssertEqual(model.shell.maximum.z, shed.height, accuracy: 0.02)
            XCTAssertEqual(model.shell.minimum.z, -Map3DRealDepotKit.slab, accuracy: 0.01)
            XCTAssertGreaterThan(model.roof.minimum.z, shed.doorClear)
            let lamps = model.shell.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertEqual(Set(lamps.map(\.color)), [Map3DPalette.shopLight])
            XCTAssertLessThanOrEqual(Map3DRealDepotKit.far(shed, cladding: cladding).triangleCount, 24)
        }
        let palette = Set(Map3DPaletteGuardTests.paletteHexes(try Map3DPaletteGuardTests.sourceFiles()).map { Map3DColor.rgb(UInt32($0, radix: 16)!) })
        for cladding in Map3DDepotFacilities.claddings {
            let colours = Map3DRealDepotKit.palette(cladding: cladding)
            XCTAssertTrue(palette.isSuperset(of: colours))
            XCTAssertEqual(Set(colours).count, colours.count)
        }
    }

    /// A model whose roof's colour another slot has cannot be parted.
    func testARoofOfAnotherSlotsColourIsNotParted() throws {
        let cladding = Map3DDepotFacilities.claddings[0], colours = Map3DRealDepotKit.palette(cladding: cladding)
        let model = try XCTUnwrap(Map3DRealDepotKit.model(.twoTrack, cladding: cladding))
        XCTAssertNil(Map3DKitRoofSplit(model.shell, roofSlot: 0, palette: [colours[0], colours[0]]))
        XCTAssertNil(Map3DKitRoofSplit(model.shell, roofSlot: Map3DRealDepotKit.roofSlot, palette: colours), "no roof left in it")
        XCTAssertNil(Map3DKitRoofSplit(model.shell, roofSlot: colours.count, palette: colours))
    }

    /// High enough for a metro's trains, not for a light rail's wire nor a
    /// railway's.
    func testTheShedsAreAMetros() {
        for shed in Map3DRealDepotKit.Shed.allCases {
            XCTAssertTrue(Map3DRealDepotKit.fits(shed, .metro))
            XCTAssertFalse(Map3DRealDepotKit.fits(shed, .lightRail))
            XCTAssertFalse(Map3DRealDepotKit.fits(shed, .taiwanRail))
        }
    }

    // MARK: The table

    /// Every shed of the table stands clear on the tracks the game lays,
    /// read every metre.
    func testEveryPlacementIsClear() {
        XCTAssertEqual(RealDepotKitSite.all.map(\.chinese), ["大寮機廠", "北屯機廠", "高雄捷運南機廠"])
        XCTAssertEqual(RealDepotKitSite.all.map { $0.placements.map(\.shed) },
                       [[.fourTrack], [.twoTrack, .twoTrack], [.twoTrack, .twoTrack, .twoTrack]])
        for site in RealDepotKitSite.all {
            XCTAssertEqual(RealLineDepotSite.onRealTracks.filter { $0.line == site.line && $0.chinese == site.chinese }.count, 1, site.chinese)
            for (index, placement) in site.placements.enumerated() {
                XCTAssertEqual(Self.faults(placement, of: site), [], "\(site.chinese) \(index)")
            }
        }
    }

    /// One moved a metre across, turned three degrees or moved off the
    /// depot's land is found.
    func testAMovedOrTurnedShedIsFound() {
        for site in RealDepotKitSite.all {
            for placement in site.placements {
                let across = (placement.bearing + 90) * .pi / 180, along = placement.bearing * .pi / 180
                func moved(_ metres: Double, _ way: Double, turned: Double = 0) -> RealDepotKitSite.Placement {
                    .init(shed: placement.shed, latitude: placement.latitude + metres * cos(way) / Self.degree,
                          longitude: placement.longitude + metres * sin(way) / (Self.degree * cos(placement.latitude * .pi / 180)),
                          bearing: placement.bearing + turned, ways: placement.ways, clearance: placement.clearance)
                }
                XCTAssertEqual(Self.faults(moved(0, 0), of: site), [])
                XCTAssertFalse(Self.faults(moved(1, across), of: site).isEmpty, site.chinese)
                XCTAssertFalse(Self.faults(moved(-1, across), of: site).isEmpty, site.chinese)
                XCTAssertFalse(Self.faults(moved(0, 0, turned: 3), of: site).isEmpty, site.chinese)
                XCTAssertTrue(Self.faults(moved(1_000, along), of: site).contains("a corner outside the land"), site.chinese)
            }
        }
    }

    static let degree = 111_320.0

    /// What is wrong with `placement` on the tracks of `site`'s trace.
    static func faults(_ placement: RealDepotKitSite.Placement, of site: RealDepotKitSite) -> [String] {
        let east = degree * cos(placement.latitude * .pi / 180), b = placement.bearing * .pi / 180
        // Along the shed and to its right, metres.
        func local(_ latitude: Double, _ longitude: Double) -> (x: Double, y: Double) {
            let e = (longitude - placement.longitude) * east, n = (latitude - placement.latitude) * degree
            return (e * sin(b) + n * cos(b), e * cos(b) - n * sin(b))
        }
        var found: [String] = []
        let half = Double(placement.shed.length) / 2, side = Double(placement.shed.width) / 2
        if placement.ways.count != placement.shed.tracks { found.append("\(placement.ways.count) tracks") }
        for berth in site.trace.berths {
            let line = berth.nodes.map { local(site.trace.nodes[$0].latitude, site.trace.nodes[$0].longitude) }
            let slot = placement.ways.firstIndex(of: berth.way).map { Double(placement.shed.slots[$0]) }
            var within = 0
            for (p, q) in zip(line, line.dropFirst()) {
                let length = hypot(q.x - p.x, q.y - p.y), count = max(1, Int(length.rounded(.up)))
                for step in 0...count {
                    let t = Double(step) / Double(count), x = p.x + (q.x - p.x) * t, y = p.y + (q.y - p.y) * t
                    if let slot {
                        // Its lead may turn back past the shed far off.
                        guard abs(x) <= half, abs(y) <= side + placement.clearance else { continue }
                        within += 1
                        if abs(y - slot) > Double(Map3DRealDepotKit.stray) + 0.005 { found.append("way \(berth.way) \(y - slot) m off its slot") }
                        if length > 5, abs(atan2(q.y - p.y, q.x - p.x)) > .pi / 180 { found.append("way \(berth.way) turned") }
                    } else if hypot(max(0, abs(x) - half), max(0, abs(y) - side)) < placement.clearance - 0.005 {
                        found.append("way \(berth.way) at its wall")
                    }
                }
            }
            if slot != nil, within < Int(2 * half) { found.append("way \(berth.way) runs \(within) m of it") }
            if slot != nil, berth.nodes.last.map({ site.trace.nodes[$0].level }) != .surface { found.append("way \(berth.way) not on the ground") }
        }
        if placement.clearance < Double(Map3DRealDepotKit.carClear) - 0.001 { found.append("clearance \(placement.clearance)") }
        let ring = site.land.map { local($0.latitude, $0.longitude) }
        for corner in [(half, side), (half, -side), (-half, side), (-half, -side)] {
            var inside = false
            for (a, c) in zip(ring, ring.dropFirst() + ring.prefix(1)) where (a.y > corner.1) != (c.y > corner.1) {
                if corner.0 < (c.x - a.x) * (corner.1 - a.y) / (c.y - a.y) + a.x { inside.toggle() }
            }
            if !inside { found.append("a corner outside the land") }
        }
        if !Map3DRealDepotKit.fits(placement.shed, .metro) { found.append("too low") }
        return found
    }

    // MARK: On the player's own track

    /// Stood on the track as laid: not where a slot has none, one stops
    /// short, one crosses it, one runs too near its wall, or the rails lie
    /// at two heights; whatever passes high over it or deep under it does
    /// not matter.
    func testAShedStandsOnlyOnTracksThatFitIt() throws {
        func track(_ z: Float, from: Float = -60, to: Float = 60, y: Float = 10) -> [Map3DPoint] { [Map3DPoint(from, y, z), Map3DPoint(to, y, z)] }
        func place(_ tracks: [[Map3DPoint]]) -> Map3DRealDepotKit.Place? {
            Map3DRealDepotKit.place(.twoTrack, over: .zero, forward: Map3DPoint(1, 0, 0), tracks: tracks, clearance: Map3DRealDepotKit.carClear)
        }
        let own = [track(-2.6), track(2.6)]
        let stood = try XCTUnwrap(place(own))
        XCTAssertEqual(stood.origin.y, 10 - Map3DRealDepotKit.railTop, accuracy: 0.001)
        XCTAssertNotNil(place([track(-2.95), track(2.95)]))
        XCTAssertNil(place([track(-3.1), track(3.1)]))
        XCTAssertNil(place([track(-2.6)]))
        XCTAssertNil(place([track(-2.6), track(2.6, to: 20)]))
        XCTAssertNil(place([track(-2.6), track(2.6, y: 10.3)]))
        XCTAssertNotNil(place(own + [track(9.1)]))
        XCTAssertNil(place(own + [track(8.9)]))
        XCTAssertNil(place(own + [[Map3DPoint(0, 10, -40), Map3DPoint(0, 10, 40)]]))
        XCTAssertNotNil(place(own + [[Map3DPoint(0, 30, -40), Map3DPoint(0, 30, 40)], [Map3DPoint(0, -5, -40), Map3DPoint(0, -5, 40)]]))
    }

    // MARK: The scenes

    func testDaliaoHasItsFourTrackShed() throws {
        try assertItsSheds("daliao", [.fourTrack])
    }

    func testBeitunHasItsTwoSheds() throws {
        try assertItsSheds("beitun", [.twoTrack, .twoTrack])
    }

    func testKaohsiungSouthHasItsThreeSheds() throws {
        try assertItsSheds("kaohsiungSouth", [.twoTrack, .twoTrack, .twoTrack])
    }

    /// The Red Line bought with the game's own yards keeps the yard kit's
    /// shed at both.
    func testAYardOfTheGamesOwnKeepsItsShed() throws {
        let entry = try XCTUnwrap(RealDepotOSMAlignmentTests.sites["kaohsiungSouth"])
        let bought = try RealDepotOSMAlignmentTests.bought(entry, onRealTracks: false)
        let builder = Self.scene(bought)
        XCTAssertEqual(builder.realDepotKitPlaces(bought.depot, system: .metro).count, 0)
        let shed = try XCTUnwrap(builder.state.stations.depotSheds[bought.depot]).corners
        XCTAssertEqual((shed[0] - shed[3]).length.truncatingRemainder(dividingBy: 12), 0, accuracy: 0.05)
    }

    /// The scene round the depot, as the game builds it.
    static func scene(_ bought: RealDepotOSMAlignmentTests.Bought) -> Map3DScene.Builder {
        let world = bought.world, depot = world.station(id: bought.depot)!
        let reach = 1_200 * Double(WorldCoordinate.unitsPerMetre), x = Double(depot.location.x), y = Double(depot.location.y)
        let region = WorldRegion(minX: x - reach, minY: y - reach, maxX: x + reach, maxY: y + reach)
        var builder = Map3DScene.Builder(originX: x, originY: y, region: region, world: world, heights: bought.session.heights)
        let snapshot = world.railwaySnapshot()
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        _ = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot)
        _ = builder.addStations(snapshot, frame: RealWorldFrame(world: world))
        return builder
    }

    /// The depot `name`, its line bought on its real tracks: the kit's
    /// `sheds` stand in its scene and the yard kit's does not, and no
    /// train on any track meets a wall, a column or a beam of theirs.
    private func assertItsSheds(_ name: String, _ sheds: [Map3DRealDepotKit.Shed], file: StaticString = #filePath, line: UInt = #line) throws {
        let bought = try RealDepotOSMAlignmentTests.bought(name)
        var builder = Self.scene(bought)
        let stations = builder.state.stations
        let types = bought.world.lines.filter { $0.depots.contains(bought.depot) }.flatMap(\.trains).map { bought.world.train(id: $0)?.type }
        let system = Map3DDepotFacilities.system(for: types)
        XCTAssertEqual(system, .metro, file: file, line: line)
        let places = builder.realDepotKitPlaces(bought.depot, system: system)
        XCTAssertEqual(places.map(\.shed), sheds, file: file, line: line)
        // In place of the yard kit's shed.
        let own = try XCTUnwrap(stations.depotSheds[bought.depot], file: file, line: line)
        XCTAssertEqual(own.corners, places.first?.corners, file: file, line: line)
        let yard = Set((2...4).map { Map3DDepotYardKit.part(.shedHead, system: system, tracks: $0).width })
        for corners in stations.houseFootprints where !places.contains(where: { $0.corners == corners }) {
            let long = (corners[0] - corners[3]).length, wide = (corners[1] - corners[0]).length
            let bays = (long / 12).rounded()
            XCTAssertFalse(bays >= 3 && abs(long - bays * 12) < 0.05 && yard.contains { abs($0 - wide) < 0.05 }, "the yard kit's shed", file: file, line: line)
        }
        let cladding = Map3DDepotFacilities.cladding(for: bought.depot)
        let near = Set(builder.nearMeshes.values.flatMap(\.vertices).map { Self.rounded($0.position) })
        for place in places {
            XCTAssertTrue(stations.houseFootprints.contains(place.corners), file: file, line: line)
            let model = try XCTUnwrap(Map3DRealDepotKit.model(place.shed, cladding: cladding), file: file, line: line)
            // Drawn, walls and roof.
            for part in [model.shell, model.roof] {
                let drawn = part.vertices.filter { near.contains(Self.rounded(place.origin + place.forward * $0.x + place.left * $0.y + Map3DPoint.up * $0.z)) }
                XCTAssertGreaterThan(drawn.count, part.vertices.count * 9 / 10, "\(part.name) is drawn", file: file, line: line)
            }
            // No platform's canopy stands through it, near or far.
            for (mesh, name) in builder.nearMeshes.values.map({ ($0, "near") }) + builder.farMeshes.values.map({ ($0, "far") }) {
                let blue = stride(from: 0, to: mesh.indices.count - 2, by: 3).filter { start in
                    let c = (0..<3).map { mesh.vertices[Int(mesh.indices[start + $0])] }
                    guard c[0].color == Map3DPalette.canopy, c[0].position != c[1].position else { return false }
                    return c.contains { let p = place.local($0.position); return abs(p.x) < place.shed.length / 2 && abs(p.y) < place.shed.width / 2 }
                }
                XCTAssertEqual(blue.count, 0, "canopies in it, \(name)", file: file, line: line)
            }
            let found = Self.met(place, model.shell, by: builder)
            XCTAssertEqual(found.hits, [], file: file, line: line)
            XCTAssertGreaterThan(found.samples, place.shed.tracks * Int(place.shed.length), file: file, line: line)
            // The same a metre to the side is found.
            let beside = Map3DRealDepotKit.Place(shed: place.shed, origin: place.origin + place.left, forward: place.forward)
            XCTAssertFalse(Self.met(beside, model.shell, by: builder).hits.isEmpty, file: file, line: line)
            // Its floor lies under the rails, over the ground.
            let ground = Map3DDepotFacilities.samples(place.corners).map { builder.drawnGround(x: $0.x, z: $0.z) }
            print("REAL_DEPOT_KIT", name, place.shed.rawValue, "strays", String(format: "%.2f", found.stray), "rails over floor",
                  String(format: "%.2f–%.2f", found.low, found.high), "ground under floor",
                  String(format: "%.2f–%.2f", place.origin.y - ground.max()!, place.origin.y - ground.min()!), "samples", found.samples)
        }
    }

    private static func rounded(_ p: Map3DPoint) -> [Int] { [p.x, p.y, p.z].map { Int(($0 * 50).rounded()) } }

    /// Where a train on the drawn track (every metre of it by `place`)
    /// meets a face of its walls: within ``Map3DRealDepotKit/carClear`` of
    /// the track's middle, from the rails to 4.5 m over them.
    private static func met(_ place: Map3DRealDepotKit.Place, _ shell: Map3DModelPack.Model, by builder: Map3DScene.Builder)
        -> (hits: [String], samples: Int, stray: Float, low: Float, high: Float) {
        let boxes = stride(from: 0, to: shell.vertices.count, by: 3).map { start -> (low: Map3DPoint, high: Map3DPoint) in
            let c = shell.vertices[start..<start + 3].map(\.position)
            return (Map3DPoint(c.map(\.x).min()!, c.map(\.y).min()!, c.map(\.z).min()!), Map3DPoint(c.map(\.x).max()!, c.map(\.y).max()!, c.map(\.z).max()!))
        }
        var hits: [String] = [], samples = 0, stray: Float = 0, low = Float.infinity, high = -Float.infinity
        let half = place.shed.length / 2, clear = Map3DRealDepotKit.carClear - 0.01
        for line in builder.state.track.trackLines where line.kind != .tunnel {
            for (a, b) in zip(line.points, line.points.dropFirst()) {
                let p = place.local(a), q = place.local(b), count = max(1, Int((q - p).length.rounded(.up)))
                guard max(p.x, q.x) >= -half - 1, min(p.x, q.x) <= half + 1 else { continue }
                for step in 0...count {
                    let at = p + (q - p) * (Float(step) / Float(count))
                    guard abs(at.x) <= half + 1, abs(at.y) <= place.shed.width / 2 + clear else { continue }
                    samples += 1
                    stray = max(stray, place.shed.slots.map { abs(at.y - $0) }.min()!)
                    (low, high) = (min(low, at.z), max(high, at.z))
                    if boxes.contains(where: { $0.low.x < at.x + 0.5 && $0.high.x > at.x - 0.5 && $0.low.y < at.y + clear && $0.high.y > at.y - clear
                        && $0.low.z < at.z + 4.5 && $0.high.z > at.z }) {
                        hits.append(String(format: "%.1f, %.2f", at.x, at.y))
                    }
                }
            }
        }
        return (hits, samples, stray, low, high)
    }
}
