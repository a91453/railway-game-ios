import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1384 (KANSAI-OSAKA-SHINOSAKA-STATION-ALIGNMENT): Shin-Osaka
/// Station (``Map3DShinOsakaStation``) keeps its Midosuji Line rails on the
/// Midosuji Line's viaduct once the two Shinkansen are bought over it
/// (``Map3DStationLandmark/maxRailAboveGround``; before, its 5.90 m rails
/// were put on the Shinkansen's 18 m viaduct and all of it under them
/// stood 3.75 times as tall), and how Osaka's and Shin-Osaka's own
/// platforms lie against the track the game draws through them
/// (``Map3DKansaiStationAlignment``): measured and printed (`KANSAI-ALIGN`),
/// and neither model turned half round nor mirrored.
@MainActor
final class KansaiStationTrackAlignmentTests: XCTestCase {
    typealias Alignment = Map3DKansaiStationAlignment

    static let jr = KansaiShinOsakaTests.jr, midosuji = KansaiShinOsakaTests.midosuji
    static let sanyo = KansaiShinOsakaTests.sanyo, tokaido = KansaiShinOsakaTests.tokaido
    static let loop = "jrwest:O"

    /// A game on Kansai's map with `order` bought, as
    /// `KansaiShinOsakaTests` buys the two Shinkansen beside the others.
    static func session(buying order: [String], flat: Bool = false) throws -> GameSession {
        let held = order.contains(sanyo) || order.contains(tokaido)
        let session = try KansaiRailwaysTests.kansai(flat: flat, held: held)
        if !order.isEmpty { _ = try SharedStationLayoutTests.buy(order, on: session) }
        return session
    }

    /// Each storey of `landmark` where it stands, printed: its platforms
    /// in the model, and how the track drawn at its height lies against
    /// them.
    @discardableResult
    static func report(_ landmark: Map3DLandmarkRegistration, levels: [Alignment.Level], _ said: String,
                       at place: Map3DScene.Builder.StationLandmarkPlace) -> [Alignment.Measure] {
        let measures = Alignment.measures(of: landmark.model(full: true), levels: levels, at: place)
        for measure in measures {
            let axis = measure.axis
            var line = "KANSAI-ALIGN \(landmark.id) [\(said)] \(measure.level.name): platforms bearing \(axis.bearing)°, "
                + "middle \(axis.centre.east) m east \(axis.centre.north) m north, \(axis.length) m by \(axis.width) m, "
                + "rails \(measure.rails) m over its ground"
            if let reading = measure.reading {
                line += "; track \(reading.height) m over its ground, turned \(reading.angle)°, \(reading.across) m across, "
                    + "\(reading.length) m read, ends \(Alignment.gap(reading, of: axis)) m off"
            } else {
                line += "; no track at that height"
            }
            print(line)
        }
        return measures
    }

    // MARK: - The rule

    /// Only Shin-Osaka and, since decision 2273, Shalun beside high-speed
    /// Tainan, since decision 2295 TRA's Wuri beside the MRT's viaduct, and
    /// since decision 2308 the MRT's Daqing beside TRA's, have a ceiling over their rails: every other station landmark reads
    /// the rails under it as it did.
    func testOnlyShinOsakaShalunWuriAndDaqingHaveACeiling() throws {
        XCTAssertEqual(Map3DShinOsakaStation.registration.station?.maxRailAboveGround, 15)
        XCTAssertEqual(Map3DShinOsakaStation.registration.station?.railHeight, 5.9)
        XCTAssertEqual(Map3DShinOsakaStation.registration.station?.keepsBelow, 1.2)
        XCTAssertNil(Map3DStationLandmark(railHeight: 7).maxRailAboveGround)
        let shalun = try XCTUnwrap(Map3DTainanHSRStation.shalun.station?.maxRailAboveGround)
        XCTAssertLessThan(shalun, try XCTUnwrap(Map3DTainanHSRStation.registration.station?.railHeight), "under the high-speed line's rails")
        let wuri = try XCTUnwrap(Map3DWuriTRAStation.registration.station?.maxRailAboveGround)
        XCTAssertLessThan(wuri, try XCTUnwrap(Map3DWuriMRTStation.registration.station?.railHeight), "under the MRT's rails")
        XCTAssertEqual(Map3DDaqingMRTStation.registration.station?.maxRailAboveGround, 14.1, "under Taiwan Railway's rails once its station is bought")
        let ceilings = [Map3DShinOsakaStation.registration.id, Map3DTainanHSRStation.shalun.id, Map3DWuriTRAStation.registration.id,
                        Map3DDaqingMRTStation.registration.id]
        for landmark in Map3DLandmarkRegistry.landmarks where !ceilings.contains(landmark.id) {
            XCTAssertNil(landmark.station?.maxRailAboveGround, landmark.id)
        }
    }

    /// Three storeys of rails round one middle, as Shin-Osaka's: JR's on
    /// the ground, the Midosuji Line's 10 m up, the Shinkansen's 18 m up
    /// (0.35, 10.85 and 18.85 m over ground at 2 m). With no ceiling the
    /// highest is read, as before; under a ceiling 15 m over the ground
    /// the highest under it; and a storey over the ceiling alone is not
    /// read at all.
    func testACeilingLeavesOutTheStoreyOverIt() throws {
        let half = Map3DScene.Builder.stationCarHalf, above = Map3DTrainRoom.trackAbove
        let ground: Float = 2
        let jr = [Map3DPoint(-200, ground + 0.35, 30), Map3DPoint(200, ground + 0.35, 30)]
        let midosuji = [Map3DPoint(-40, ground + 10.85, -200), Map3DPoint(-40, ground + 10.85, 200)]
        let shinkansen = [Map3DPoint(-200, ground + 18.85, 0), Map3DPoint(200, ground + 18.85, 0)]
        func room(_ lines: [[Map3DPoint]]) -> Map3DTrainRoom {
            var made = Map3DTrainRoom()
            for line in lines { made.add(line: line, half: half, above: above, ground: 0, below: 0.3) }
            return made
        }
        let middle = Map3DPoint(0, 0, 0), ceiling = ground + 15
        let all = room([jr, midosuji, shinkansen])
        XCTAssertEqual(try XCTUnwrap(all.railHeight(near: middle, within: 227)), ground + 18.85, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(all.railHeight(near: middle, within: 227, below: nil)), ground + 18.85, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(all.railHeight(near: middle, within: 227, below: ceiling)), ground + 10.85, accuracy: 0.001)
        // The Midosuji Line's alone, and with JR's under it: as with no
        // ceiling.
        for lines in [[midosuji], [jr, midosuji]] {
            let under = room(lines)
            XCTAssertEqual(try XCTUnwrap(under.railHeight(near: middle, within: 227, below: ceiling)), ground + 10.85, accuracy: 0.001)
            XCTAssertEqual(under.railHeight(near: middle, within: 227, below: ceiling), under.railHeight(near: middle, within: 227))
        }
        // The Shinkansen's with no Midosuji Line: JR's on the ground are
        // what is left (under half the model's rails, so it stands on its
        // ground), and with the Shinkansen's alone nothing.
        XCTAssertEqual(try XCTUnwrap(room([jr, shinkansen]).railHeight(near: middle, within: 227, below: ceiling)), ground + 0.35, accuracy: 0.001)
        XCTAssertNil(room([shinkansen]).railHeight(near: middle, within: 227, below: ceiling))
        // Rails at the ceiling itself are under it.
        XCTAssertEqual(try XCTUnwrap(room([shinkansen]).railHeight(near: middle, within: 227, below: ground + 18.85)), ground + 18.85,
                       accuracy: 0.001)
    }

    /// How tall it stands: Shin-Osaka's 5.90 m rails on the Midosuji
    /// Line's 10.85 m, its lowest 1.20 m kept, is 2.05 times; on the
    /// Shinkansen's 18.85 m it was 3.75 times. And where each of its
    /// storeys' rails stand then.
    func testHowTallItStandsOnTheDrawnRails() {
        XCTAssertEqual(Alignment.scale(model: 5.9, drawn: 10.85, keeps: 1.2), 2.053, accuracy: 0.001)
        XCTAssertEqual(Alignment.scale(model: 5.9, drawn: 18.85, keeps: 1.2), 3.755, accuracy: 0.001)
        XCTAssertEqual(Alignment.scale(model: 7, drawn: 10.55, keeps: 0), 1.507, accuracy: 0.001)
        let rails: (model: Float, drawn: Float) = (5.9, 10.85)
        XCTAssertEqual(Alignment.stood(0.05, rails: rails, keeps: 1.2), 0.05, accuracy: 0.001)
        XCTAssertEqual(Alignment.stood(1.2, rails: rails, keeps: 1.2), 1.2, accuracy: 0.001)
        XCTAssertEqual(Alignment.stood(5.9, rails: rails, keeps: 1.2), 10.85, accuracy: 0.001)
        XCTAssertEqual(Alignment.stood(12.35, rails: rails, keeps: 1.2), 17.3, accuracy: 0.001)
        XCTAssertEqual(Alignment.stood(12.35, rails: nil, keeps: 1.2), 12.35, accuracy: 0.001)
        // Squeezed (decision 1284): Hankyu's Osaka-umeda's 9.00 m deck on 6.58 m.
        XCTAssertEqual(Alignment.stood(4.5, rails: (9, 6.58), keeps: 0), 3.29, accuracy: 0.001)
        XCTAssertEqual(Alignment.stood(20, rails: (9, 6.58), keeps: 0), 17.58, accuracy: 0.001)
    }

    // MARK: - The models

    /// Shin-Osaka's three storeys in its model, by the yellow lines along
    /// their platforms: the JR Kyoto Line's on the ground on its east
    /// side, the Midosuji Line's island north and south on its west side,
    /// the Shinkansen's across its middle east-north-east; and Osaka's
    /// six islands under the Great Roof, the North Gate Building's tower
    /// to their north-west. The numbers are the meshes' own, read with
    /// the same rule outside the game.
    func testEachStoreysPlatformsInTheModels() throws {
        func check(_ axis: Alignment.Axis?, _ said: String, east: Float, north: Float, bearing: Float, length: Float, width: Float,
                   height: Float, area: Float, file: StaticString = #filePath, line: UInt = #line) throws {
            let axis = try XCTUnwrap(axis, said, file: file, line: line)
            XCTAssertEqual(axis.centre.east, east, accuracy: 0.5, "\(said): east", file: file, line: line)
            XCTAssertEqual(axis.centre.north, north, accuracy: 0.5, "\(said): north", file: file, line: line)
            XCTAssertEqual(Alignment.fold(axis.bearing - bearing), 0, accuracy: 0.3, "\(said): bearing \(axis.bearing)", file: file, line: line)
            XCTAssertEqual(axis.length, length, accuracy: 1, "\(said): length", file: file, line: line)
            XCTAssertEqual(axis.width, width, accuracy: 1, "\(said): width", file: file, line: line)
            XCTAssertEqual(axis.height, height, accuracy: 0.02, "\(said): height", file: file, line: line)
            XCTAssertEqual(axis.area, area, accuracy: area * 0.02, "\(said): area", file: file, line: line)
        }
        let shinOsaka = Map3DShinOsakaStation.registration.model(full: true)
        let levels = Alignment.shinOsakaLevels
        XCTAssertEqual(levels.map(\.name), ["JR", "Midosuji", "Shinkansen"])
        try check(Alignment.axis(of: shinOsaka, level: levels[0]), "Shin-Osaka JR", east: 162.04, north: 51.72, bearing: 14.47,
                  length: 309.06, width: 83.87, height: 1.1, area: 1487.1)
        try check(Alignment.axis(of: shinOsaka, level: levels[1]), "Shin-Osaka Midosuji", east: -147.27, north: -94.34, bearing: 179.76,
                  length: 210.17, width: 10.76, height: 7.0, area: 269.7)
        try check(Alignment.axis(of: shinOsaka, level: levels[2]), "Shin-Osaka Shinkansen", east: -4.07, north: -19.68, bearing: 68.18,
                  length: 423.80, width: 72.43, height: 13.6, area: 2587.6)
        // Turned half round its storeys change sides and keep their ways;
        // mirrored they change sides and ways both.
        try check(Alignment.axis(of: shinOsaka, level: levels[0], turn: .halfTurn), "Shin-Osaka JR turned", east: -162.04, north: -51.72,
                  bearing: 14.47, length: 309.06, width: 83.87, height: 1.1, area: 1487.1)
        try check(Alignment.axis(of: shinOsaka, level: levels[2], turn: .mirroredEastWest), "Shin-Osaka Shinkansen mirrored", east: 4.07,
                  north: -19.68, bearing: 111.82, length: 423.80, width: 72.43, height: 13.6, area: 2587.6)
        try check(Alignment.axis(of: shinOsaka, level: levels[1], turn: .mirroredNorthSouth), "Shin-Osaka Midosuji mirrored", east: -147.27,
                  north: 94.34, bearing: 0.24, length: 210.17, width: 10.76, height: 7.0, area: 269.7)

        let osaka = Map3DOsakaStation.registration.model(full: true)
        XCTAssertEqual(Alignment.osakaLevels.map(\.name), ["JR"])
        let platforms = Alignment.axis(of: osaka, level: Alignment.osakaLevels[0])
        try check(platforms, "Osaka JR", east: 7.50, north: -30.68, bearing: 59.90, length: 409.41, width: 99.92, height: 8.18, area: 1413.4)
        try check(Alignment.axis(of: osaka, level: Alignment.osakaLevels[0], turn: .mirroredEastWest), "Osaka JR mirrored", east: -7.50,
                  north: -30.68, bearing: 120.10, length: 409.41, width: 99.92, height: 8.18, area: 1413.4)
        // The North Gate Building's tower (all of the model over 125 m) is
        // to the left of the platforms' way east-north-east: north-west of
        // them, as it stands. Turned half round it would be to their right.
        let axis = try XCTUnwrap(platforms)
        let tower = osaka.vertices.filter { $0.z > 125 }
        XCTAssertFalse(tower.isEmpty)
        for vertex in tower {
            let across = (Alignment.Plan(east: vertex.x, north: vertex.y) - axis.centre).dot(axis.way.right)
            XCTAssertLessThan(across, -40, "the tower at \(vertex.x) m east, \(vertex.y) m north")
        }
        // A storey the model has no platforms of.
        XCTAssertNil(Alignment.axis(of: osaka, level: Alignment.Level(name: "none", rails: 40, edge: Map3DPalette.thirdRailCover)))
    }

    // MARK: - The measure

    /// A model of two storeys, a platform's line on each, stood on a room
    /// of two tracks a few metres off them and a third over both: each
    /// storey is read against its own track only, the angle and the
    /// distance across are what was laid, and of the four ways the mesh
    /// could have come only the one it was built is near the track.
    func testAModelIsReadAgainstTheTrackOfEachStorey() throws {
        let yellow = Map3DPalette.hallWalls[4]
        var model = LandmarkMesh(full: true)
        // On the ground on its east side, north and south: 200 m by 4 m.
        model.quad((148, -100, 1.1), (152, -100, 1.1), (152, 100, 1.1), (148, 100, 1.1), yellow, LandmarkMesh.plain)
        // 5.90 m up on its south side, east and west: 200 m by 4 m.
        model.quad((-120, -52, 7.0), (80, -52, 7.0), (80, -48, 7.0), (-120, -48, 7.0), yellow, LandmarkMesh.plain)
        // Not platforms: the same colour looking down, another colour
        // looking up, and a wall.
        model.quad((148, 100, 1.0), (152, 100, 1.0), (152, -100, 1.0), (148, -100, 1.0), yellow, LandmarkMesh.plain)
        model.quad((-200, -200, 7.0), (200, -200, 7.0), (200, 200, 7.0), (-200, 200, 7.0), Map3DPalette.concrete, LandmarkMesh.plain)
        model.quad((-120, -52, 6.6), (80, -52, 6.6), (80, -52, 7.4), (-120, -52, 7.4), yellow, LandmarkMesh.plain)
        let levels = [Alignment.Level(name: "ground", rails: 0.05, edge: yellow), Alignment.Level(name: "viaduct", rails: 5.9, edge: yellow)]

        let low = try XCTUnwrap(Alignment.axis(of: model, level: levels[0]))
        XCTAssertEqual(low.centre.east, 150, accuracy: 0.01)
        XCTAssertEqual(low.centre.north, 0, accuracy: 0.01)
        XCTAssertEqual(Alignment.fold(low.bearing), 0, accuracy: 0.01)
        XCTAssertEqual(low.length, 200, accuracy: 0.01)
        XCTAssertEqual(low.width, 4, accuracy: 0.01)
        XCTAssertEqual(low.area, 800, accuracy: 0.5)
        XCTAssertEqual(low.height, 1.1, accuracy: 0.001)
        let high = try XCTUnwrap(Alignment.axis(of: model, level: levels[1]))
        XCTAssertEqual(high.centre.east, -20, accuracy: 0.01)
        XCTAssertEqual(high.centre.north, -50, accuracy: 0.01)
        XCTAssertEqual(high.bearing, 90, accuracy: 0.01)
        XCTAssertEqual(high.along.lowerBound, -100, accuracy: 0.01)
        XCTAssertEqual(high.along.upperBound, 100, accuracy: 0.01)

        // Lines against the upper platform, 0.3 m over the model's ground
        // at 0: one 5 m to its south (its right, going east), one through
        // its middle turned 10° anticlockwise, one at another height.
        let south = Alignment.segments(of: [[Map3DPoint(-200, 0.3, 55), Map3DPoint(200, 0.3, 55)]], round: Map3DPoint(0, 0, 0), ground: 0)
        XCTAssertEqual(south, [Alignment.Segment(a: Alignment.Plan(east: -200, north: -55), b: Alignment.Plan(east: 200, north: -55), height: 0.3)])
        let beside = try XCTUnwrap(Alignment.reading(of: high, against: south, heights: 0...1))
        XCTAssertEqual(beside.angle, 0, accuracy: 0.001)
        XCTAssertEqual(beside.across, 5, accuracy: 0.001)
        XCTAssertEqual(beside.along, 0, accuracy: 0.01)
        XCTAssertEqual(beside.length, 200, accuracy: 0.01)
        XCTAssertEqual(beside.height, 0.3, accuracy: 0.001)
        XCTAssertEqual(Alignment.gap(beside, of: high), 5, accuracy: 0.001)
        // All of it read, its middle is 20 m along from the platform's.
        let whole = try XCTUnwrap(Alignment.reading(of: high, against: south, heights: 0...1, beside: false))
        XCTAssertEqual(whole.along, 20, accuracy: 0.01)
        XCTAssertEqual(whole.length, 400, accuracy: 0.01)
        XCTAssertNil(Alignment.reading(of: high, against: south, heights: 5...9))
        let turn = Float(10) * .pi / 180
        let skew = [Alignment.Segment(a: Alignment.Plan(east: -20 - 80 * cos(turn), north: -50 - 80 * sin(turn)),
                                      b: Alignment.Plan(east: -20 + 80 * cos(turn), north: -50 + 80 * sin(turn)), height: 0.3)]
        let turned = try XCTUnwrap(Alignment.reading(of: high, against: skew, heights: 0...1, beside: false))
        XCTAssertEqual(turned.angle, -10, accuracy: 0.01)
        XCTAssertEqual(turned.across, 0, accuracy: 0.01)
        XCTAssertEqual(turned.length, 160, accuracy: 0.01)
        XCTAssertEqual(Alignment.gap(turned, of: high), 100 * sin(turn), accuracy: 0.05)
        XCTAssertEqual(Alignment.fold(170), -10, accuracy: 0.001)
        XCTAssertEqual(Alignment.fold(-100), 80, accuracy: 0.001)
        XCTAssertEqual(Alignment.fold(90), 90, accuracy: 0.001)

        // Stood at (500, −300) on ground at 2 m, its 5.90 m rails on rails
        // 10.85 m over that, its lowest 1.20 m kept: the track of the
        // ground storey 3 m east of its platform, the viaduct's 1 m north
        // of its, and a third 18.85 m up across both.
        let centre = Map3DPoint(500, 0, -300), ground: Float = 2
        var room = Map3DTrainRoom()
        let half = Map3DScene.Builder.stationCarHalf, above = Map3DTrainRoom.trackAbove
        room.add(line: [Map3DPoint(653, ground + 0.35, -150), Map3DPoint(653, ground + 0.35, -450)], half: half, above: above, ground: 0, below: 0.3)
        room.add(line: [Map3DPoint(350, ground + 10.85, -251), Map3DPoint(650, ground + 10.85, -251)], half: half, above: above, ground: 0, below: 0.3)
        room.add(line: [Map3DPoint(300, ground + 18.85, -100), Map3DPoint(700, ground + 18.85, -500)], half: half, above: above, ground: 0, below: 0.3)
        // A platform's room is not rails.
        room.add(line: [Map3DPoint(300, ground + 10.85, -300), Map3DPoint(700, ground + 10.85, -300)], half: 6, above: 5, ground: 0, below: 0.3)
        XCTAssertEqual(Alignment.segments(of: room, round: centre, ground: ground).count, 3)
        let place = Map3DScene.Builder.StationLandmarkPlace(
            centre: centre, ground: ground, plinths: [], rails: (model: 5.9, drawn: 10.85), keeps: 1.2, room: room, intrusion: 0, share: 0,
            plan: LandmarkPlan(model.placed(origin: centre, ground: ground, rotation: 0)))
        XCTAssertEqual(place.verticalScale, 2.053, accuracy: 0.001)
        let measures = Alignment.measures(of: model, levels: levels, at: place)
        XCTAssertEqual(measures.map(\.level.name), ["ground", "viaduct"])
        XCTAssertEqual(measures[0].rails, 0.05, accuracy: 0.001)
        XCTAssertEqual(measures[1].rails, 10.85, accuracy: 0.001)
        let onGround = try XCTUnwrap(measures[0].reading), onViaduct = try XCTUnwrap(measures[1].reading)
        XCTAssertEqual(onGround.angle, 0, accuracy: 0.01)
        XCTAssertEqual(abs(onGround.across), 3, accuracy: 0.01)
        XCTAssertEqual(onGround.height, 0.35, accuracy: 0.001)
        XCTAssertEqual(onGround.length, 200, accuracy: 0.01)
        XCTAssertEqual(onViaduct.angle, 0, accuracy: 0.01)
        XCTAssertEqual(onViaduct.across, -1, accuracy: 0.01)
        XCTAssertEqual(onViaduct.height, 10.85, accuracy: 0.001)
        XCTAssertEqual(onViaduct.length, 200, accuracy: 0.01)

        let misfits = Alignment.misfits(of: model, levels: levels, at: place)
        XCTAssertEqual(misfits.map { $0.turn }, Alignment.Turn.allCases)
        XCTAssertTrue(misfits.allSatisfy { $0.levels == 2 })
        let asBuilt = try XCTUnwrap(misfits.first { $0.turn == .asBuilt })
        XCTAssertEqual(asBuilt.gap, 4, accuracy: 0.05)
        for other in misfits where other.turn != .asBuilt {
            XCTAssertGreaterThan(other.gap, 100, other.turn.rawValue)
        }
        // With no rails to stand on it is as it was built.
        let onItsGround = Map3DScene.Builder.StationLandmarkPlace(
            centre: centre, ground: ground, plinths: [], rails: nil, keeps: 1.2, room: room, intrusion: 0, share: 0, plan: place.plan)
        XCTAssertEqual(onItsGround.verticalScale, 1)
        XCTAssertNil(Alignment.measures(of: model, levels: levels, at: onItsGround)[1].reading, "its 5.90 m rails, the track 10.85 m up")
    }

    // MARK: - On the map

    /// Shin-Osaka with all four of its lines bought (JR's on the ground,
    /// the Midosuji Line's viaduct 10 m over its ground, the two
    /// Shinkansen's 18 m over it): its rails stay on the Midosuji Line's,
    /// what is under them no more than 2.3 times as tall (2.05; 3.75 on
    /// the Shinkansen's before), it stands, and its floor is not under the
    /// ground. Its three storeys against the track are printed, and the
    /// model as built is nearer the track than turned or mirrored.
    func testShinOsakaKeepsToTheMidosujiLineUnderTheShinkansen() throws {
        let landmark = Map3DShinOsakaStation.registration
        let order = [Self.jr, Self.midosuji, Self.sanyo, Self.tokaido]
        let said = order.joined(separator: ", ")
        let session = try Self.session(buying: order)
        let m = try Map3DKansaiStationsTests.measure(landmark, in: session)
        Map3DKansaiStationsTests.report(landmark, said, m)
        print("KANSAI-ALIGN \(landmark.id) [\(said)]: \(m.place.verticalScale) times as tall under its rails")
        let ceiling = try XCTUnwrap(landmark.station?.maxRailAboveGround)
        // The Shinkansen's rails are over it, and over the ceiling.
        XCTAssertGreaterThan(try XCTUnwrap(m.drawn) - m.place.ground, ceiling, "the Shinkansen's rails over Shin-Osaka")
        let rails = try XCTUnwrap(m.place.rails, "on the Midosuji Line's rails")
        XCTAssertEqual(rails.model, 5.9)
        XCTAssertLessThanOrEqual(rails.drawn, ceiling)
        XCTAssertGreaterThanOrEqual(rails.drawn, 5.9 * Map3DScene.Builder.stationRailsShare)
        XCTAssertLessThanOrEqual(m.place.verticalScale, 2.3, "what is under its rails, \(rails.model) m on \(rails.drawn) m")
        XCTAssertTrue(m.place.stands, "\(landmark.id) [\(said)] stands (share \(m.place.share))")
        XCTAssertTrue(m.built, "\(landmark.id) [\(said)] built")
        XCTAssertLessThan(m.sunk, Map3DLandmarkGroundTests.sunk, "\(landmark.id) [\(said)]: the ground over its floor")

        let levels = Alignment.shinOsakaLevels
        let measures = Self.report(landmark, levels: levels, said, at: m.place)
        XCTAssertEqual(measures.map(\.level.name), levels.map(\.name))
        // The storey it stands on has its track: the rails it was put on.
        let midosuji = try XCTUnwrap(measures.first { $0.level.name == "Midosuji" })
        XCTAssertEqual(midosuji.rails, rails.drawn, accuracy: 0.01)
        XCTAssertNotNil(midosuji.reading, "the Midosuji Line's track beside its platform")
        // Its stops' platforms as the game lays them, against each storey's.
        let world = session.world
        let stop = try XCTUnwrap(world.stations.first { $0.name == "新大阪" }?.id)
        let laid = Alignment.segments(of: m.builder.stationPlatformLines(of: stop, in: world.railwaySnapshot()), round: m.place.centre,
                                      ground: m.place.ground)
        for measure in measures {
            guard let reading = Alignment.reading(of: measure.axis, against: laid, heights: (measure.rails - 3)...(measure.rails + 3),
                                                  beside: false) else { continue }
            print("KANSAI-ALIGN \(landmark.id) [\(said)] \(measure.level.name): the game's platforms \(reading.height) m over its ground, "
                  + "turned \(reading.angle)°, \(reading.across) m across, \(reading.along) m along, \(reading.length) m of them")
        }
        try neitherTurnedNorMirrored(landmark, levels: levels, said, at: m.place, turns: Alignment.Turn.allCases)
    }

    /// With the two Shinkansen alone (on flat ground, where they are bought
    /// first) there are no rails under the ceiling but theirs over it:
    /// Shin-Osaka's 5.90 m rails are put on nothing, and it stands on its
    /// ground as it was built rather than 3.75 times as tall.
    func testShinOsakaStandsOnItsGroundUnderTheShinkansenAlone() throws {
        let landmark = Map3DShinOsakaStation.registration
        let order = [Self.sanyo, Self.tokaido]
        let said = order.joined(separator: ", ") + ", flat"
        let m = try Map3DKansaiStationsTests.measure(landmark, in: try Self.session(buying: order, flat: true))
        Map3DKansaiStationsTests.report(landmark, said, m)
        let ceiling = try XCTUnwrap(landmark.station?.maxRailAboveGround)
        XCTAssertGreaterThan(try XCTUnwrap(m.drawn) - m.place.ground, ceiling, "the Shinkansen's rails over Shin-Osaka")
        XCTAssertNil(m.place.rails, "no rails of its own storey under it")
        XCTAssertEqual(m.place.verticalScale, 1)
        XCTAssertTrue(m.place.stands, "\(landmark.id) [\(said)] stands (share \(m.place.share))")
        XCTAssertTrue(m.built, "\(landmark.id) [\(said)] built")
        XCTAssertLessThan(m.sunk, Map3DLandmarkGroundTests.sunk, "\(landmark.id) [\(said)]: the ground over its floor")
        Self.report(landmark, levels: Alignment.shinOsakaLevels, said, at: m.place)
    }

    /// Osaka with the JR Kyoto and Kobe Lines and the Osaka Loop Line
    /// bought, side by side on one viaduct: its platforms against their
    /// track are printed, and its model is not mirrored (the track would
    /// cross its platforms at 60°). Whether it is turned half round the
    /// track cannot say as surely (its platforms' middle is 32 m from the
    /// model's): the tower north-west of them does
    /// (``testEachStoreysPlatformsInTheModels()``), and the two gaps are
    /// printed.
    func testOsakaIsNotMirroredOnItsViaduct() throws {
        let landmark = Map3DOsakaStation.registration
        for order in [[Self.jr], [Self.jr, Self.loop]] {
            let said = order.joined(separator: ", ")
            let m = try Map3DKansaiStationsTests.measure(landmark, in: try Self.session(buying: order))
            Map3DKansaiStationsTests.report(landmark, said, m)
            print("KANSAI-ALIGN \(landmark.id) [\(said)]: \(m.place.verticalScale) times as tall under its rails")
            let rails = try XCTUnwrap(m.place.rails, "\(said): on the viaduct's rails")
            let measures = Self.report(landmark, levels: Alignment.osakaLevels, said, at: m.place)
            let platforms = try XCTUnwrap(measures.first)
            XCTAssertEqual(platforms.rails, rails.drawn, accuracy: 0.01, said)
            XCTAssertNotNil(platforms.reading, "\(said): the viaduct's track beside its platforms")
            try neitherTurnedNorMirrored(landmark, levels: Alignment.osakaLevels, said, at: m.place,
                                         turns: [.asBuilt, .mirroredEastWest, .mirroredNorthSouth])
        }
    }

    /// `landmark`'s model as built is nearer the track drawn through it
    /// than any other of `turns`; every turn's gap is printed.
    func neitherTurnedNorMirrored(_ landmark: Map3DLandmarkRegistration, levels: [Alignment.Level], _ said: String,
                                  at place: Map3DScene.Builder.StationLandmarkPlace, turns: [Alignment.Turn],
                                  file: StaticString = #filePath, line: UInt = #line) throws {
        let misfits = Alignment.misfits(of: landmark.model(full: true), levels: levels, at: place)
        for misfit in misfits {
            print("KANSAI-ALIGN \(landmark.id) [\(said)] \(misfit.turn.rawValue): platforms' ends \(misfit.gap) m off the track "
                  + "over \(misfit.levels) storeys")
        }
        let asBuilt = try XCTUnwrap(misfits.first { $0.turn == .asBuilt }, file: file, line: line)
        XCTAssertGreaterThan(asBuilt.levels, 0, "\(landmark.id) [\(said)]: track at a storey of its", file: file, line: line)
        for other in misfits where other.turn != .asBuilt && turns.contains(other.turn) {
            XCTAssertLessThan(asBuilt.gap, other.gap, "\(landmark.id) [\(said)]: as built against \(other.turn.rawValue)", file: file, line: line)
        }
    }
}
