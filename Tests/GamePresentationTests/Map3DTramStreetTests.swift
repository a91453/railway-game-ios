import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1055: a street tram's embedded track ran along inside a road
/// with its rails half a metre over the asphalt. The road's bed is filled
/// up to the rails where such track runs along in its lanes.
final class Map3DTramStreetTests: XCTestCase {
    private static let bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)

    private func road(_ points: [(Double, Double)], kind: Map3DBaseMap.RoadKind) -> Map3DBaseMap.Road {
        Map3DBaseMap.Road(kind: kind, isRamp: false, points: points.map { Map3DBaseMap.Point(x: $0.0, z: $0.1) }, bounds: Self.bounds)
    }

    /// A level world 1,024 m square with a straight track from 100 m to
    /// 500 m east at 512 m south, a train of `type` on its line, and
    /// `roads` laid as a real map's are.
    private func built(_ type: TrainType, roads: [Map3DBaseMap.Road]) throws -> Map3DScene.Builder {
        var world = GameWorld(bounds: try WorldBounds(width: 65_536, height: 65_536), economy: GameEconomy(balance: 100_000_000, costs: testCosts),
                              clock: GameClock(now: GameTime(minutes: 600), speed: .paused))
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 6_400, y: 32_768))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 32_000, y: 32_768))
        let edge = try world.buildTrackEdge(from: a, to: b)
        let west = try world.buildStation(named: "West", at: PlanPoint(x: 8_000, y: 33_280)).id
        let east = try world.buildStation(named: "East", at: PlanPoint(x: 30_000, y: 33_280)).id
        try world.addTrackPlatform(west, on: edge, from: 1_024, to: 1_024 + 24 * 64)
        try world.addTrackPlatform(east, on: edge, from: 22_000, to: 22_000 + 24 * 64)
        let line = try world.createLine(named: "Line", stops: [west, east]).id
        try world.assignTrain(try world.purchaseTrain(named: "One", as: type).id, to: line)
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        let map = Map3DBaseMap(roads: roads)
        builder.state.roadGrade = builder.gradeMotorways(of: map)
        builder.addGround()
        _ = builder.addBaseMap(map)
        return builder
    }

    /// The road's surface at (`x`, `z`), running east.
    private func top(_ builder: inout Map3DScene.Builder, _ x: Double, _ z: Double, kind: Map3DBaseMap.RoadKind, along: (x: Double, z: Double) = (1, 0)) -> Float {
        builder.roadSurface(at: Map3DBaseMap.Point(x: x, z: z), along: along, onDeck: false).height + Map3DScene.Builder.lift(of: kind)
    }

    /// The street the tram runs in is level with its rails all along it,
    /// and comes down to its own ground past the track's end.
    func testTheStreetIsLevelWithTheTramsRails() throws {
        var builder = try built(.c, roads: [road([(40, 512), (900, 512)], kind: .primary)])
        let rail = Map3DScene.railLift
        let ground = builder.drawnGround(x: 300, z: 512)
        XCTAssertEqual(ground, 0, accuracy: 0.001)
        for x in stride(from: 110.0, through: 490, by: 20) {
            XCTAssertEqual(top(&builder, x, 512, kind: .primary), rail, accuracy: 0.01, "at \(x) m")
            // Level across: at the kerb too.
            XCTAssertEqual(top(&builder, x, 516, kind: .primary), rail, accuracy: 0.01, "at \(x) m, its kerb")
        }
        // Down at the street's ramp (3 %): on its own ground within 20 m.
        let own = Map3DScene.Builder.lift(of: .primary)
        XCTAssertEqual(top(&builder, 520, 512, kind: .primary), own, accuracy: 0.01)
        XCTAssertEqual(top(&builder, 800, 512, kind: .primary), own, accuracy: 0.01)
        XCTAssertEqual(top(&builder, 80, 512, kind: .primary), own, accuracy: 0.01)
        XCTAssertGreaterThan(top(&builder, 502, 512, kind: .primary), own + 0.05, "a ramp, not a step")
        XCTAssertGreaterThanOrEqual(builder.state.crossings.count(.tramOnRoad), 1)
    }

    /// A street meeting the tram's is held up to it where they meet; a
    /// road away from the track is where it was.
    func testTheStreetsThatMeetItAreHeldUpToIt() throws {
        var builder = try built(.c, roads: [road([(40, 512), (900, 512)], kind: .primary), road([(300, 512), (300, 900)], kind: .minor),
                                            road([(40, 700), (900, 700)], kind: .primary)])
        let rail = Map3DScene.railLift
        let street = rail - Map3DScene.Builder.lift(of: .primary)
        XCTAssertEqual(top(&builder, 300, 514, kind: .minor, along: (0, 1)) - Map3DScene.Builder.lift(of: .minor), street, accuracy: 0.01)
        XCTAssertEqual(top(&builder, 300, 600, kind: .minor, along: (0, 1)), Map3DScene.Builder.lift(of: .minor), accuracy: 0.01)
        XCTAssertEqual(top(&builder, 300, 700, kind: .primary), Map3DScene.Builder.lift(of: .primary), accuracy: 0.01)
    }

    /// A road beside the track but clear of it, a road crossing it, and a
    /// road under a railway's ballasted track are not filled.
    func testOnlyTheRoadTheRailsRunInIsFilled() throws {
        var beside = try built(.c, roads: [road([(40, 530), (900, 530)], kind: .primary)])
        XCTAssertEqual(top(&beside, 300, 530, kind: .primary), Map3DScene.Builder.lift(of: .primary), accuracy: 0.01)
        XCTAssertEqual(beside.state.crossings.count(.tramOnRoad), 0)
        var across = try built(.c, roads: [road([(300, 300), (300, 480)], kind: .primary)])
        XCTAssertEqual(top(&across, 300, 400, kind: .primary, along: (0, 1)), Map3DScene.Builder.lift(of: .primary), accuracy: 0.01)
        var railway = try built(.emu3000, roads: [road([(40, 512), (900, 512)], kind: .primary)])
        XCTAssertEqual(top(&railway, 300, 512, kind: .primary), Map3DScene.Builder.lift(of: .primary), accuracy: 0.01)
        XCTAssertEqual(railway.state.crossings.count(.tramOnRoad), 0)
    }

    /// Rails an embankment over the road are a profile to mend, not a
    /// street: the road is left. Rails under the road too (a bed is only
    /// filled).
    func testRailsFarOverOrUnderTheRoadLeaveIt() throws {
        let builder = try built(.c, roads: [])
        let p = Map3DBaseMap.Point(x: 300, z: 512)
        let rail = Map3DScene.railLift
        XCTAssertEqual(builder.streetRail(at: p, along: (1, 0), within: 5), rail)
        XCTAssertNil(builder.streetRail(at: p, along: (0, 1), within: 5), "across it")
        XCTAssertNil(builder.streetRail(at: Map3DBaseMap.Point(x: 300, z: 520), along: (1, 0), within: 5), "8 m off")
        XCTAssertNil(builder.streetRail(at: Map3DBaseMap.Point(x: 600, z: 512), along: (1, 0), within: 5), "past its end")
        XCTAssertEqual(builder.streetRailBed(at: p, along: (1, 0), within: 5, lift: 0.32, own: 0) ?? .nan, rail - 0.32, accuracy: 0.001)
        XCTAssertNil(builder.streetRailBed(at: p, along: (1, 0), within: 5, lift: 0.32, own: rail - 0.32), "level with it already")
        XCTAssertNil(builder.streetRailBed(at: p, along: (1, 0), within: 5, lift: 0.32, own: 1), "the road over the rails")
        XCTAssertNil(builder.streetRailBed(at: p, along: (1, 0), within: 5, lift: 0.32, own: rail - Map3DScene.Builder.bedDrop - 1.2), "an embankment")
    }

    /// The surface a street tram not yet bought is drawn at: the road's,
    /// in its lanes only.
    func testTheSurfaceOfTheRoadARealTramRunsIn() throws {
        var builder = try built(.emu3000, roads: [road([(40, 700), (900, 700)], kind: .secondary)])
        let top = builder.streetTop(at: Map3DBaseMap.Point(x: 300, z: 701), along: (1, 0))
        XCTAssertEqual(top ?? .nan, Map3DScene.Builder.lift(of: .secondary), accuracy: 0.01)
        XCTAssertNil(builder.streetTop(at: Map3DBaseMap.Point(x: 300, z: 705.5), along: (1, 0)), "on its pavement")
        XCTAssertNil(builder.streetTop(at: Map3DBaseMap.Point(x: 300, z: 701), along: (0, 1)), "across it")
        XCTAssertNil(builder.streetTop(at: Map3DBaseMap.Point(x: 300, z: 600), along: (1, 0)), "off every road")
    }

    /// A station whose platforms are all street tram stops draws no
    /// building; one with an ordinary platform does, as before.
    func testAStreetTramsStopHasNoStationBuilding() {
        func footprints(tramStops: [Bool]) -> Int {
            var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(minX: -100_000, minY: -100_000, maxX: 100_000, maxY: 100_000),
                                             world: GameWorld.newGame())
            let line = [Map3DPoint(-30, 1, 0), Map3DPoint(30, 1, 0)]
            builder.state.platforms.laidPlatforms = tramStops.enumerated().map { number, stop in
                Map3DScene.Builder.LaidPlatform(station: StationID(rawValue: 7), line: line.map { $0 + Map3DPoint(0, 0, Float(number) * 8) }, offset: 3.5,
                                                width: 3.2, structure: .surface, tramStop: stop)
            }
            builder.state.track.trackLines = [(line, TrackSectionKind.surface)]
            _ = builder.addStations(GameWorld.newGame().railwaySnapshot(), frame: nil)
            return builder.state.stations.houseFootprints.count
        }
        XCTAssertGreaterThan(footprints(tramStops: [false]), 0)
        XCTAssertEqual(footprints(tramStops: [true]), 0)
        XCTAssertEqual(footprints(tramStops: [true, true]), 0)
        XCTAssertGreaterThan(footprints(tramStops: [true, false]), 0, "a station with a platform of its own keeps its building")
    }
}
