import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1937: the noise barriers along the viaducts, by decision 1530's
/// rules.
final class Map3DViaductBarriersTests: XCTestCase {
    private typealias Builder = Map3DScene.Builder
    private typealias Barrier = Map3DViaductBarrier

    private static let rails: Float = 12 + Map3DScene.railLift
    private static let middle = Int64(65_536)

    /// A builder in the middle of a small world with `land` of one use on
    /// the +z side of x-axis (`south`) and the -z side (`north`), as many
    /// `residents` in each cell; with `back`, only from the second row out.
    private func builder(south: LandUse? = nil, north: LandUse? = nil, residents: Int64 = Barrier.denseResidents, back: Bool = false) throws -> Builder {
        let row = Int(Self.middle / Land.cellLength), near = back ? 1 : 0
        var land: [LandCell] = []
        for (use, rows) in [(north, row - 3...row - 1 - near), (south, row + near...row + 2)] {
            guard let use else { continue }
            let (people, jobs): (Int64, Int64) = use == .park ? (0, 0) : (residents, 10)
            for r in rows { for column in 0..<Int(2 * Self.middle / Land.cellLength) { land.append(LandCell(row: r, column: column, use: use, residents: people, jobs: jobs)) } }
        }
        let bounds = try WorldBounds(width: 2 * Self.middle, height: 2 * Self.middle)
        let world = GameWorld.newGame(bounds: bounds, land: land)
        return Builder(originX: Double(Self.middle), originY: Double(Self.middle), region: WorldRegion(bounds: bounds), world: world)
    }

    private func line(_ z: Float = 0, from: Float = -160, to: Float = 160, y: Float = rails) -> [Map3DPoint] {
        stride(from: from, through: to, by: 16).map { Map3DPoint($0, y, z) }
    }

    /// The barriers of `viaduct` on `b` along x, by their side's sign.
    private func barriers(_ b: inout Builder, _ viaduct: Map3DViaduct) -> [Float: Set<Float>] {
        b.addTrackPiece(line(), kind: .viaduct, viaduct: viaduct)
        b.addViaducts()
        return Dictionary(grouping: b.state.elevated.barriers) { $0.offset > 0 ? 1 : -1 }.mapValues { Set($0.map(\.height)) }
    }

    /// By the kind of line and what stands beside it, each side by itself.
    func testEachSidesBarrierIsByItsLineAndItsLand() throws {
        for viaduct in [Map3DViaduct.railway, .metro] {
            var homes = try builder(south: .residential)
            XCTAssertEqual(barriers(&homes, viaduct), [1: [2.4], -1: [1.1]], "\(viaduct): a wall beside the homes, a parapet beside the fields")
            var school = try builder(north: .civic)
            XCTAssertEqual(barriers(&school, viaduct), [1: [1.1], -1: [2.4]], "\(viaduct)")
            var works = try builder(south: .industrial, north: .agricultural)
            XCTAssertEqual(barriers(&works, viaduct), [1: [1.1], -1: [1.1]], "\(viaduct)")
        }
        // As decision 1530's tables have them, up to the wall's height.
        for rule in Map3DViaductBarrierCatenaryRegistry.barrierMatrix {
            guard let viaduct = [Map3DViaduct.railway, .highSpeed, .metro].first(where: { $0.lineClass == rule.lineClass }) else { continue }
            let cm = Map3DViaductBarrierCatenaryRegistry.barrierRule(rule.barrier)?.heightCm ?? 0
            XCTAssertEqual(Barrier.height(viaduct, beside: rule.sensitivity), Float(min(cm, Barrier.highestDrawnCm)) / 100, accuracy: 0.001, "\(rule)")
        }
    }

    /// Decision 2283, for every kind of line since decision 2389: a wall
    /// stands beside dense homes, a school or a hospital only; the trains
    /// look out over everything else, a country town's few houses and a
    /// village a row of cells back too.
    func testEveryLinesWallIsBesideDenseHomesOnly() throws {
        let dense = Barrier.denseResidents
        for viaduct in [Map3DViaduct.highSpeed, .railway, .metro] {
            for use in [nil, LandUse.agricultural, .industrial, .park] {
                var open = try builder(south: use, north: use, residents: 2 * dense)
                XCTAssertEqual(barriers(&open, viaduct), [1: [1.1], -1: [1.1]], "\(viaduct), \(String(describing: use))")
            }
            for use in [LandUse.residential, .commercial, .office, .leisure] {
                for residents in [1, dense - 1] {
                    var village = try builder(south: use, north: use, residents: residents)
                    XCTAssertEqual(barriers(&village, viaduct), [1: [1.1], -1: [1.1]], "\(viaduct), \(use): \(residents) a cell")
                }
                var town = try builder(south: use, residents: dense)
                XCTAssertEqual(barriers(&town, viaduct), [1: [2.4], -1: [1.1]], "\(viaduct), \(use): dense, on its own side")
            }
            var school = try builder(south: .civic, north: .civic, residents: 0)
            XCTAssertEqual(barriers(&school, viaduct), [1: [2.4], -1: [2.4]], "\(viaduct): a school's day pupils live elsewhere")
            // A dense town or a hospital a row of cells back does not wall
            // the line in.
            var back = try builder(south: .residential, north: .civic, residents: 2 * dense, back: true)
            XCTAssertEqual(barriers(&back, viaduct), [1: [1.1], -1: [1.1]], "\(viaduct): back from the line")
            XCTAssertEqual(Barrier.landOut(viaduct), [24], "\(viaduct)")
        }
        // The land, not the line, says how sensitive a side is.
        for cell in [nil, LandCell(row: 0, column: 0, use: .residential, residents: dense - 1, jobs: 10),
                     LandCell(row: 0, column: 0, use: .residential, residents: dense, jobs: 10),
                     LandCell(row: 0, column: 0, use: .civic, residents: 0, jobs: 10)] {
            let each = Set([Map3DViaduct.highSpeed, .railway, .metro].map { VBCSensitivity(cell, beside: $0) })
            XCTAssertEqual(each.count, 1, "\(String(describing: cell))")
        }
    }

    /// Decision 2283, on the real map: the High Speed Rail's viaducts as an
    /// unbought line's are laid, with the land the game reads beside them.
    /// The plain of Shanhua, Xinshi and Xinhua is open on both sides, the
    /// blocks of Banqiao and Zuoying have the wall, and the whole line has
    /// it on a small share of its length.
    func testTheRealHighSpeedLineLooksOutOverThePlains() throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Resources")
        let data = RealWorldData.load(pack: { _ in nil }) { name, ext in
            let file = "\(name).\(ext)", railways = resources.appendingPathComponent("RealRailways/\(file)")
            return try Data(contentsOf: FileManager.default.fileExists(atPath: railways.path) ? railways : resources.appendingPathComponent("RealWorld/\(file)"))
        }
        let tracks = try XCTUnwrap(data.railways?.tracks), system = "thsr_sched"
        var world = GameWorld.newWholeTaiwanGame()
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let beside = tracks.tracks.filter { $0.system == system && $0.kind == .bridge }.flatMap { track in
            zip(track.points, track.points.dropFirst()).flatMap { a, b -> [PlanPoint] in
                let from = frame.worldPosition(latitude: a.latitude, longitude: a.longitude), to = frame.worldPosition(latitude: b.latitude, longitude: b.longitude)
                let steps = max(1, Int((hypot(to.x - from.x, to.y - from.y) / (200 * metre)).rounded(.up)))
                return (0...steps).map { step in
                    let share = Double(step) / Double(steps)
                    return PlanPoint(x: Int64(from.x + (to.x - from.x) * share), y: Int64(from.y + (to.y - from.y) * share))
                }
            }
        }
        GameSession.readLand(within: 300 * WorldCoordinate.unitsPerMetre, of: beside, in: &world, population: data.population, places: data.places, water: data.water)

        /// The metres of barrier of each height within `reach` metres.
        func metres(_ latitude: Double, _ longitude: Double, reach: Double) -> [Float: Float] {
            let place = frame.worldPosition(latitude: latitude, longitude: longitude), far = reach * metre
            let region = WorldRegion(minX: place.x - far, minY: place.y - far, maxX: place.x + far, maxY: place.y + far)
            var b = Builder(originX: place.x.rounded(), originY: place.y.rounded(), region: region, world: world)
            let laid = b.realTracks(tracks, systems: [system], frame: frame, clearOf: Map3DRealTrains.PlayerTrack([]))
            // As the scene does: none between two tracks far apart.
            b.state.realTrains.realTrackLines = laid.segments[system]?.values.joined().map { [$0.a, $0.b] } ?? []
            b.addViaducts()
            return b.state.elevated.barriers.reduce(into: [:]) { sums, run in
                XCTAssertEqual(run.viaduct, .highSpeed)
                sums[run.height, default: 0] += zip(run.line, run.line.dropFirst()).reduce(0) { $0 + ($1.1 - $1.0).length }
            }
        }
        for (name, latitude, longitude) in [("Shanhua", 23.130, 120.277), ("Xinshi", 23.077, 120.287), ("Xinhua", 23.030, 120.289)] {
            let plain = metres(latitude, longitude, reach: 2_500)
            XCTAssertEqual(Set(plain.keys), [1.1], "\(name): \(plain)")
            XCTAssertGreaterThan(plain[1.1] ?? 0, 8_000, name)
        }
        for (name, latitude, longitude) in [("Banqiao and Shulin", 25.000, 121.445), ("Zuoying", 22.7075, 120.333)] {
            XCTAssertGreaterThan(metres(latitude, longitude, reach: 700)[2.4] ?? 0, 500, name)
        }
        let whole = metres(23.85, 120.9, reach: 200_000), walls = (whole[2.4] ?? 0) / whole.values.reduce(0, +)
        print("HSR_BARRIERS \(whole) metres by height, \(walls) of them walls")
        XCTAssertTrue((0.01...0.05).contains(walls), "\(whole)")
    }

    /// Decision 2389, on the real map: the TRA's and the metros' viaducts as
    /// unbought lines' are laid, with the land the game reads beside them.
    /// Dajia's river bridges' approaches and Houli's viaduct through the
    /// fields have only the parapet; Taichung's raised line through the
    /// city, Neihu's metro and most of the Taichung metro have the wall, and
    /// the Airport MRT through Dayuan's farms has it on a small share.
    func testTheRealRailwayLooksOutOverTheCountryTowns() throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Resources")
        let data = RealWorldData.load(pack: { _ in nil }) { name, ext in
            let file = "\(name).\(ext)", railways = resources.appendingPathComponent("RealRailways/\(file)")
            return try Data(contentsOf: FileManager.default.fileExists(atPath: railways.path) ? railways : resources.appendingPathComponent("RealWorld/\(file)"))
        }
        let tracks = try XCTUnwrap(data.railways?.tracks)
        var world = GameWorld.newWholeTaiwanGame()
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let sites: [(name: String, system: String, latitude: Double, longitude: Double, reach: Double)] = [
            ("Dajia", "tra_sched", 24.3446, 120.6225, 5_000), ("Houli", "tra_sched", 24.31, 120.74, 4_000),
            ("Taichung", "tra_sched", 24.137, 120.687, 3_000), ("Neihu", "mrt", 25.083, 121.575, 2_000),
            ("Taichung MRT", "tmrt", 24.16, 120.65, 3_000), ("Dayuan", "tymc", 25.06, 121.24, 4_000),
        ]
        let places = sites.map { frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude) }
        let systems = Set(sites.map(\.system))
        let beside = tracks.tracks.filter { systems.contains($0.system) && $0.kind == .bridge }.flatMap { track in
            zip(track.points, track.points.dropFirst()).flatMap { a, b -> [PlanPoint] in
                let from = frame.worldPosition(latitude: a.latitude, longitude: a.longitude), to = frame.worldPosition(latitude: b.latitude, longitude: b.longitude)
                guard zip(places, sites).contains(where: { hypot(from.x - $0.x, from.y - $0.y) < ($1.reach + 2_000) * metre }) else { return [] }
                let steps = max(1, Int((hypot(to.x - from.x, to.y - from.y) / (200 * metre)).rounded(.up)))
                return (0...steps).map { step in
                    let share = Double(step) / Double(steps)
                    return PlanPoint(x: Int64(from.x + (to.x - from.x) * share), y: Int64(from.y + (to.y - from.y) * share))
                }
            }
        }
        GameSession.readLand(within: 300 * WorldCoordinate.unitsPerMetre, of: beside, in: &world, population: data.population, places: data.places, water: data.water)

        var metres: [String: [Float: Float]] = [:]
        for (site, place) in zip(sites, places) {
            let far = site.reach * metre
            let region = WorldRegion(minX: place.x - far, minY: place.y - far, maxX: place.x + far, maxY: place.y + far)
            var b = Builder(originX: place.x.rounded(), originY: place.y.rounded(), region: region, world: world)
            let laid = b.realTracks(tracks, systems: [site.system], frame: frame, clearOf: Map3DRealTrains.PlayerTrack([]))
            b.state.realTrains.realTrackLines = laid.segments[site.system]?.values.joined().map { [$0.a, $0.b] } ?? []
            b.addViaducts()
            metres[site.name] = b.state.elevated.barriers.reduce(into: [:]) { sums, run in
                XCTAssertEqual(run.viaduct, site.system == "tra_sched" ? .railway : .metro, site.name)
                sums[run.height, default: 0] += zip(run.line, run.line.dropFirst()).reduce(0) { $0 + ($1.1 - $1.0).length }
            }
        }
        print("RAIL_BARRIERS \(metres) metres by height")
        for (name, least) in [("Dajia", Float(3_000)), ("Houli", 10_000)] {
            XCTAssertEqual(Set(metres[name]?.keys ?? [:].keys), [1.1], "\(name): \(String(describing: metres[name]))")
            XCTAssertGreaterThan(metres[name]?[1.1] ?? 0, least, name)
        }
        for (name, least) in [("Taichung", Float(12_000)), ("Neihu", 10_000), ("Taichung MRT", 15_000)] {
            XCTAssertGreaterThan(metres[name]?[2.4] ?? 0, least, name)
        }
        let dayuan = metres["Dayuan"] ?? [:], walls = (dayuan[2.4] ?? 0) / max(dayuan.values.reduce(0, +), 1)
        XCTAssertLessThan(walls, 0.3, "Dayuan: \(dayuan)")
        XCTAssertGreaterThan(dayuan[1.1] ?? 0, 15_000, "Dayuan")
    }

    /// In the drawn mesh: a panel to 2.4 m over the rails in the parapet's
    /// line, close up only, nothing past the deck's edge.
    func testTheWallStandsOnTheDecksEdgeCloseUpOnly() throws {
        for viaduct in [Map3DViaduct.railway, .metro, .highSpeed] {
            var b = try builder(south: .residential, north: .residential)
            _ = barriers(&b, viaduct)
            let half = viaduct.look().deckWidth / 2
            let close = b.closeMeshes.values.flatMap(\.vertices)
            let panel = close.filter { $0.color == Barrier.panel }
            XCTAssertFalse(panel.isEmpty)
            XCTAssertEqual(panel.map(\.y).max() ?? 0, Self.rails + 2.4, accuracy: 0.001)
            XCTAssertEqual(close.map(\.y).max() ?? 0, Self.rails + 2.4 + Barrier.postCap, accuracy: 0.001, "the posts' caps")
            XCTAssertLessThanOrEqual(close.map { abs($0.z) }.max() ?? .infinity, half + 0.001, "\(viaduct): on the deck")
            XCTAssertGreaterThanOrEqual(close.map { abs($0.z) }.min() ?? 0, half - Map3DViaduct.parapetWidth - 0.001, "\(viaduct): no nearer the train than the parapet")
            for meshes in [b.meshes, b.nearMeshes, b.farMeshes] {
                XCTAssertFalse(meshes.values.contains { $0.vertices.contains { $0.color == Barrier.panel } }, "close up only")
            }
        }
    }

    /// Clear of a passing train's side: half the widest car of each kind of
    /// line, and of the platform's edge and the cars' tops.
    func testABarrierIsClearOfTheTrainsOnItsTrack() {
        for (viaduct, car) in [(Map3DViaduct.railway, Float(2.9)), (.metro, 3.2), (.highSpeed, 3.4)] {
            let inner = viaduct.look().deckWidth / 2 - Map3DViaduct.parapetWidth
            XCTAssertGreaterThan(inner, car / 2 + 0.2, "\(viaduct)")
        }
        XCTAssertLessThan(2.4 + Barrier.postCap, Map3DOverheadLook.steel.contact - 0.4, "under a mast's brace")
    }

    /// By a platform the parapet is as it was, and none stands higher.
    func testNoneByAPlatform() throws {
        var b = try builder(south: .residential, north: .residential)
        b.state.platforms.platformLines = [line(from: -48, to: 48)]
        _ = barriers(&b, .metro)
        XCTAssertFalse(b.state.elevated.barriers.isEmpty)
        for run in b.state.elevated.barriers {
            XCTAssertTrue(run.line.allSatisfy { abs($0.x) >= 48 + Barrier.platformReach }, "\(run.line.map(\.x))")
        }
        let by = b.closeMeshes.values.flatMap(\.vertices).filter { abs($0.x) < 48 }
        XCTAssertFalse(by.isEmpty, "the parapet still stands")
        XCTAssertLessThanOrEqual(by.map(\.y).max() ?? .infinity, Self.rails - Builder.bedDrop + Map3DViaduct.parapetHeight + 0.001)
        // One on the ground under the viaduct is none of its business.
        var under = try builder(south: .residential, north: .residential)
        under.state.platforms.platformLines = [line(y: Map3DScene.railLift)]
        XCTAssertEqual(barriers(&under, .metro), [1: [2.4], -1: [2.4]])
    }

    /// None between two tracks side by side, nor where another track
    /// passes over the deck's edge.
    func testNoneWhereAnotherTrackRuns() throws {
        var pair = try builder(south: .residential, north: .residential)
        pair.addTrackPiece(line(), kind: .viaduct, viaduct: .railway)
        pair.addTrackPiece(line(4), kind: .viaduct, viaduct: .railway)
        pair.addViaducts()
        XCTAssertEqual(Set(pair.state.elevated.barriers.map { $0.line[0].z + $0.offset }), [-2.325, 4 + 2.325], "outside the two")

        // A throat's tracks 8 m apart: none between them, though neither is
        // beside the other's deck; two viaducts 20 m apart each have theirs.
        var throat = try builder(south: .residential, north: .residential)
        throat.state.track.trackLines = [(line(), .viaduct), (line(8), .viaduct)]
        throat.addTrackPiece(line(), kind: .viaduct, viaduct: .railway)
        throat.addTrackPiece(line(8), kind: .viaduct, viaduct: .railway)
        throat.addViaducts()
        XCTAssertEqual(Set(throat.state.elevated.barriers.map { $0.line[0].z + $0.offset }), [-2.325, 8 + 2.325], "outside the two")
        var apart = try builder(south: .residential, north: .residential)
        apart.state.track.trackLines = [(line(), .viaduct), (line(20), .viaduct)]
        apart.addTrackPiece(line(), kind: .viaduct, viaduct: .railway)
        apart.addTrackPiece(line(20), kind: .viaduct, viaduct: .railway)
        apart.addViaducts()
        XCTAssertEqual(apart.state.elevated.barriers.count, 4)

        var crossed = try builder(south: .residential, north: .residential)
        crossed.state.track.trackLines = [(stride(from: Float(-80), through: 80, by: 16).map { Map3DPoint(8, Self.rails, $0) }, .viaduct)]
        _ = barriers(&crossed, .railway)
        XCTAssertFalse(crossed.state.elevated.barriers.isEmpty)
        for run in crossed.state.elevated.barriers {
            for (a, c) in zip(run.line, run.line.dropFirst()) { XCTAssertFalse(min(a.x, c.x) < 8 && max(a.x, c.x) > 8, "through the crossing track") }
        }
    }

    /// A railway's truss has its own sides; a metro's bridge its barriers.
    func testNoneOnATruss() throws {
        var truss = try builder(south: .residential, north: .residential)
        truss.addTrackPiece(line(), kind: .bridge, viaduct: .railway)
        truss.addViaducts()
        XCTAssertTrue(truss.state.elevated.barriers.isEmpty)
        var metro = try builder(south: .residential, north: .residential)
        metro.addTrackPiece(line(), kind: .bridge, viaduct: .metro)
        metro.addViaducts()
        XCTAssertEqual(Set(metro.state.elevated.barriers.map(\.height)), [2.4])
    }

    /// On a curve a metro's barriers, 2.025 m from its track's middle, run
    /// on unbroken: its own track is not another's, however its line's
    /// points fall.
    func testABarrierRunsOnUnbrokenRoundACurve() throws {
        var b = try builder(south: .residential, north: .residential)
        let arc = stride(from: Float(-0.5), through: 0.5, by: 0.05).map { Map3DPoint(300 * sin($0), Self.rails, 300 * cos($0) - 300) }
        let chords = stride(from: Float(-0.48), through: 0.5, by: 0.05).map { Map3DPoint(300 * sin($0), Self.rails, 300 * cos($0) - 300) }
        b.state.track.trackLines = [(chords, .viaduct)]
        b.addTrackPiece(arc, kind: .viaduct, viaduct: .metro)
        b.addViaducts()
        XCTAssertEqual(b.state.elevated.barriers.count, 2, "one run a side")
        XCTAssertTrue(b.state.elevated.barriers.allSatisfy { $0.line.count == arc.count })
    }

    /// Two barriers never lie on one line: a turnout's branch leaves the
    /// main line's alone until it has left its rails.
    func testABranchOnTheMainLinesRailsHasNone() throws {
        var b = try builder(south: .residential, north: .residential)
        b.addTrackPiece(line(), kind: .viaduct, viaduct: .railway)
        b.addTrackPiece(line(0.1, from: -96, to: 96), kind: .viaduct, viaduct: .railway)
        b.addViaducts()
        XCTAssertTrue(b.state.elevated.barriers.allSatisfy { $0.line.allSatisfy { $0.z == 0 } })
    }

    /// No face lies in another's plane: the panel within the parapet and
    /// the posts, the posts proud of the panel, a mast's of neither.
    func testNoTwoFacesShareAPlane() {
        XCTAssertLessThan(Barrier.panelWidth, Barrier.postWidth - 0.05)
        XCTAssertLessThan(Barrier.postWidth, Map3DViaduct.parapetWidth - 0.1)
        XCTAssertGreaterThan(Barrier.panelSink, 0.05)
        XCTAssertGreaterThan(Barrier.postCap, 0.02)
        for mast in [Float(0.22), Map3DOverheadLook.poleRadius * 2, Builder.mastPlinthWidth] {
            for wide in [Barrier.panelWidth, Barrier.postWidth, Map3DViaduct.parapetWidth] { XCTAssertGreaterThan(abs(mast - wide), 0.015) }
        }
        // The plinth's top is under the parapet's.
        XCTAssertLessThan(Map3DViaduct.parapetHeight + Builder.mastPlinthCap, Builder.bedDrop + Barrier.parapetTop)
        // And in the mesh: no two triangles facing one way in one plane
        // over each other, across the wall.
        var mesh = Map3DMesh()
        mesh.addViaductBarrier(along: line(), offset: 2, height: 2.4, deck: Builder.bedDrop, drop: 0, concrete: Map3DPalette.concrete)
        let sides = Dictionary(grouping: mesh.vertices.filter { abs($0.nz) > 0.9 }) { ($0.z * 1_000).rounded() }
        for vertices in sides.values { XCTAssertEqual(Set(vertices.map(\.color)).count, 1, "one part in each plane") }
        XCTAssertEqual(sides.count, 6, "the parapet's, the panel's and the posts' two sides each")
    }

    /// Both ends of a run are closed: seen from its ends, the parapet and
    /// the panel have faces.
    func testARunsEndsAreClosed() {
        var mesh = Map3DMesh()
        mesh.addViaductBarrier(along: line(from: 0, to: 32), offset: 2, height: 2.4, deck: Builder.bedDrop, drop: 0, concrete: Map3DPalette.concrete)
        for (x, nx) in [(Float(0), Float(-1)), (32, 1)] {
            let end = mesh.vertices.filter { abs($0.x - x) < 0.001 && $0.nx * nx > 0.9 }
            XCTAssertEqual(end.count, 8, "two quads facing out at \(x)")
            XCTAssertEqual(end.map(\.y).max() ?? 0, Self.rails + 2.4, accuracy: 0.001)
            XCTAssertEqual(end.map(\.y).min() ?? 0, Self.rails - Builder.bedDrop, accuracy: 0.001)
        }
    }

    /// What it adds: under 3,000 triangles a kilometre, both sides, and
    /// nothing from afar.
    func testTheTrianglesItAdds() throws {
        for viaduct in [Map3DViaduct.railway, .metro, .highSpeed] {
            var b = try builder(south: .residential, north: .residential)
            _ = barriers(&b, viaduct)
            let added = b.state.elevated.barriers.reduce(0) { $0 + $1.triangles }
            XCTAssertGreaterThan(added, 0)
            XCTAssertLessThanOrEqual(Float(added) / 0.32, 3_000, "\(viaduct): \(added) over 320 m")
        }
    }
}
