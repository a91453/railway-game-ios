import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 847 續: the screen doors the player chooses on the station page
/// of one of their own metro stations (``Map3DScreenDoors/PlayerDoors``).
final class Map3DPlayerScreenDoorsTests: XCTestCase {
    private typealias PlayerDoors = Map3DScreenDoors.PlayerDoors
    private typealias Builder = Map3DScene.Builder
    private static let unit = WorldCoordinate.unitsPerMetre

    /// A world with station S on a platform track running east, and line
    /// L from a far station to S, run by one train of `type`.
    private static func world(train type: TrainType? = .c) throws -> (world: GameWorld, s: StationID, platform: TrackPlatform) {
        var world = try GameWorld(
            bounds: WorldBounds(width: 200_704, height: 16_384), economy: GameEconomy(balance: 100_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 6 * 60), speed: .normal)
        )
        let from = try world.buildTrackNode(at: WorldCoordinate(x: 40_960, y: 8_192, z: 0))
        let to = try world.buildTrackNode(at: WorldCoordinate(x: 61_440, y: 8_192, z: 0))
        let edge = try world.buildTrackEdge(from: from, to: to, structure: .surface)
        let s = try world.buildStation(named: "S", at: PlanPoint(x: 51_200, y: 8_192)).id
        try world.addTrackPlatform(s, on: edge, from: 2_048, to: 12_288)
        let far = try world.buildStation(named: "Far", at: PlanPoint(x: 8_192, y: 14_000)).id
        let line = try world.createLine(named: "L", stops: [far, s]).id
        if let type {
            try world.assignTrain(try world.purchaseTrain(named: "One", as: type).id, to: line)
        } else {
            try world.assignTrain(try world.purchaseTrain(named: "One").id, to: line)
        }
        return (world, s, try XCTUnwrap(world.trackPlatforms(of: s).first))
    }

    func testAChoiceIsKeptForTheStationWhereItStandsAndNoneLeavesNothing() throws {
        let scene = try Self.world()
        let station = try XCTUnwrap(scene.world.station(id: scene.s))
        XCTAssertEqual(PlayerDoors.choice(for: station, in: ""), .none)
        let full = PlayerDoors.setting(.full, for: station, in: "")
        XCTAssertEqual(PlayerDoors.choice(for: station, in: full), .full)
        let gate = PlayerDoors.setting(.gate, for: station, in: full)
        XCTAssertEqual(PlayerDoors.choice(for: station, in: gate), .gate)
        XCTAssertEqual(gate.split(separator: ";").count, 1, "one entry a station")
        XCTAssertEqual(PlayerDoors.setting(.none, for: station, in: gate), "")
        // Another game's station of the same number, elsewhere: not this one's.
        let other = "\(station.id.rawValue)@1,2=full"
        XCTAssertEqual(PlayerDoors.choice(for: station, in: other), .none)
        XCTAssertTrue(PlayerDoors.doors(world: scene.world, chosen: other).isEmpty)
        // Text it cannot read is left out.
        XCTAssertEqual(PlayerDoors.choice(for: station, in: "junk;=;\(PlayerDoors.name(of: station))=tall"), .none)
        // Only the newest are kept.
        var many = ""
        for index in 0..<(PlayerDoors.kept + 5) { many += "\(index)@0,0=full;" }
        XCTAssertEqual(PlayerDoors.setting(.full, for: station, in: many).split(separator: ";").count, PlayerDoors.kept)
    }

    @MainActor
    func testOnlyThePlayersOwnMetroStationsOfferTheChoice() throws {
        let metro = try Self.world(train: .c)
        XCTAssertTrue(PlayerDoors.choosable(world: metro.world, station: metro.s))
        let railway = try Self.world(train: .emu3000)
        XCTAssertFalse(PlayerDoors.choosable(world: railway.world, station: railway.s), "a railway train calls there")
        let standard = try Self.world(train: nil)
        XCTAssertFalse(PlayerDoors.choosable(world: standard.world, station: standard.s))
        let far = try XCTUnwrap(metro.world.stations.first { $0.name == "Far" }).id
        XCTAssertFalse(PlayerDoors.choosable(world: metro.world, station: far), "no platform")
        // A bought real line's platforms have the real ones' doors.
        let bought = try DepotReturnReportTests.bought("trtc:BR")
        let station = try XCTUnwrap(bought.stations.first { !$0.isDepot && !bought.trackPlatforms(of: $0.id).isEmpty }).id
        XCTAssertFalse(PlayerDoors.choosable(world: bought, station: station))
    }

    func testTheChosenDoorsStandAlongThePlatformOnTheMap() throws {
        let scene = try Self.world()
        let station = try XCTUnwrap(scene.world.station(id: scene.s))
        func glass(_ chosen: String) -> [Map3DVertex] {
            // The scene reads the device's choices. Linux's Foundation does not
            // post `UserDefaults.didChangeNotification`, so the kept settings
            // are forgotten here by hand (decision 1166).
            UserDefaults.standard.set(chosen, forKey: PlayerDoors.key)
            SettingsCache.shared.forget()
            defer {
                UserDefaults.standard.removeObject(forKey: PlayerDoors.key)
                SettingsCache.shared.forget()
            }
            var builder = Builder(originX: 0, originY: 0, region: WorldRegion(minX: -64_000, minY: -64_000, maxX: 64_000, maxY: 64_000),
                                  world: scene.world)
            let line = stride(from: Float(-75), through: 75, by: 15).map { Map3DPoint($0, Map3DScene.railLift, 0) }
            builder.state.platforms.laidPlatforms = [Builder.LaidPlatform(station: scene.s, line: line, offset: 1.6 + 2, width: 4,
                                                                          structure: .surface, edge: scene.platform.edge)]
            builder.addPlatformProps()
            return builder.closeMeshes.values.flatMap(\.vertices).filter { $0.color == StationKitBuilder.glass }
        }
        XCTAssertTrue(glass("").isEmpty, "none unless chosen")
        let top = Map3DScene.railLift + Builder.platformHeight
        let full = glass(PlayerDoors.setting(.full, for: station, in: ""))
        XCTAssertFalse(full.isEmpty)
        XCTAssertEqual(full.map(\.y).max() ?? 0, top + 2.5 - Builder.doorHeader, accuracy: 0.001)
        let gate = glass(PlayerDoors.setting(.gate, for: station, in: ""))
        XCTAssertEqual(gate.map(\.y).max() ?? 0, top + Map3DScreenDoors.otherGate.height - Builder.gateRail, accuracy: 0.001)
        let plan = Map3DScreenDoors.Plan(world: scene.world, chosen: PlayerDoors.setting(.full, for: station, in: ""))
        XCTAssertEqual(plan.doors(edge: scene.platform.edge, station: scene.s, underground: true), .full, "the X-ray's too")
    }
}
