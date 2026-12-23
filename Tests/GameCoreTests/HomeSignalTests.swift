import Foundation
@testable import GameCore
import XCTest

/// Decision 849: under traffic control without block sections, a service of
/// a line with runs holds its route only as far as just short of the first
/// junction or crossing within 1 km of its stop (the station's throat)
/// until it is within 1 km of it; a train that needs that junction
/// meanwhile crosses it.
///
///                                                   ┌── Zb (B's start)
///   P ──e0 (9 km)───────────────────────────────── J ──e1 (500 m)── Z (A's end)
///                                                   └──e3── Y (B's end)
///
/// `e2` runs from Zb to J and `e3` on from J to Y, straight across J; A runs
/// P → Z from 10:00 to 10:07, B Zb → Y from 10:01 to 10:04.
final class HomeSignalTests: XCTestCase {
    private struct Scene {
        var world: GameWorld
        let z: StationID
        let y: StationID
        let a: TrainID
        let b: TrainID
        let j: TrackNodeID
    }

    private func at(_ minute: Int64) -> LineRunTime {
        LineRunTime(arrival: minute * 60, departure: minute * 60)
    }

    private func makeScene(blockSections: Bool = false, legToJ: Int64 = 576_000, rate: Int64 = 4_096) throws -> Scene {
        var world = try GameWorld(
            bounds: WorldBounds(width: 1_024_000, height: 16_384), economy: GameEconomy(balance: 1_000_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 595), speed: .normal)
        )
        let p = try world.buildTrackNode(at: WorldCoordinate(x: 577_024 - legToJ, y: 8_192))
        let j = try world.buildTrackNode(at: WorldCoordinate(x: 577_024, y: 8_192))
        let z = try world.buildTrackNode(at: WorldCoordinate(x: 609_024, y: 8_192))
        let zb = try world.buildTrackNode(at: WorldCoordinate(x: 609_024, y: 12_288))
        let y = try world.buildTrackNode(at: WorldCoordinate(x: 545_024, y: 4_096))
        try world.buildTrackEdge(from: p, to: j)   // e0
        try world.buildTrackEdge(from: j, to: z)   // e1
        try world.buildTrackEdge(from: zb, to: j)  // e2
        try world.buildTrackEdge(from: j, to: y)   // e3
        let pStation = try world.buildStation(named: "P", at: PlanPoint(x: 577_024 - legToJ + 3_072, y: 10_240)).id
        let zStation = try world.buildStation(named: "Z", at: PlanPoint(x: 605_000, y: 4_096)).id
        let zbStation = try world.buildStation(named: "Zb", at: PlanPoint(x: 605_000, y: 14_336)).id
        let yStation = try world.buildStation(named: "Y", at: PlanPoint(x: 548_000, y: 2_048)).id
        try world.addTrackPlatform(pStation, on: .edge(1), from: 2_048, to: 10_240)
        try world.addTrackPlatform(zbStation, on: .edge(3), from: 2_048, to: 10_240)
        for (station, edge) in [(zStation, 2), (yStation, 4)] {
            let length = try XCTUnwrap(world.trackEdge(.edge(edge))?.length)
            try world.addTrackPlatform(station, on: .edge(edge), from: length - 10_240, to: length - 2_048)
        }
        let lineA = try world.createLine(named: "A", stops: [pStation, zStation]).id
        let lineB = try world.createLine(named: "B", stops: [zbStation, yStation]).id
        try world.setLineRuns(lineA, to: [LineRun(from: 0, to: 1, times: [at(600), at(607)])])
        try world.setLineRuns(lineB, to: [LineRun(from: 0, to: 1, times: [at(601), at(604)])])
        func train(_ name: String, on edge: Int, line: LineID) throws -> TrainID {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: .edge(edge), direction: .forward), offset: 10_240))
            try world.setTrainContinuation(id, along: [], stoppingAt: 10_240)
            try world.setTrainMovementRate(id, to: rate)
            try world.assignTrain(id, to: line)
            return id
        }
        let a = try train("A", on: 1, line: lineA)
        let b = try train("B", on: 3, line: lineB)
        try world.setTrafficControl(true)
        world.setBlockSections(blockSections)
        return Scene(world: world, z: zStation, y: yStation, a: a, b: b, j: j)
    }

    /// B crosses J and reaches Y while A is still far off, and A still
    /// reaches Z on time. On `main` A held J from 10:00 and B reached Y
    /// only after A had passed it.
    func testATrainFarOffLeavesTheThroatAtItsEndFree() throws {
        var scene = try makeScene()
        var bAtY: GameTime?, aAtZ: GameTime?
        for _ in 595..<615 {
            try scene.world.advance(ticks: 1)
            if bAtY == nil, scene.world.stationsStoppedAt(by: scene.b).contains(scene.y) { bAtY = scene.world.clock.now }
            if aAtZ == nil, scene.world.stationsStoppedAt(by: scene.a).contains(scene.z) { aAtZ = scene.world.clock.now }
        }
        let b = try XCTUnwrap(bAtY, "B reached Y")
        let a = try XCTUnwrap(aAtZ, "A reached Z")
        XCTAssertLessThanOrEqual(b.minute, 605, "B reached Y at minute \(b.minute), A at Z at \(a.minute)")
        XCTAssertLessThanOrEqual(a.minute, 607, "A reached Z at minute \(a.minute)")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// A holds its route only to short of J while it is farther than 1 km
    /// from J, and never J itself, then all of it.
    func testItTakesTheThroatOnlyNearIt() throws {
        var scene = try makeScene()
        try scene.world.advance(ticks: 6)
        let a = try XCTUnwrap(scene.world.train(id: scene.a))
        XCTAssertNotNil(a.execution, "A has set off")
        let held = try XCTUnwrap(scene.world.authorityLeft(of: a), "A holds its route only part of the way")
        let toJ = scene.world.routeLength(of: a) - 30_000
        XCTAssertLessThan(held, toJ, "A stops short of J")
        XCTAssertGreaterThan(toJ, GameWorld.homeReach)
        XCTAssertFalse(scene.world.reservedResources(of: scene.a).contains(.node(scene.j)), "A does not hold J")
        for _ in 0..<6 { try scene.world.advance(ticks: 1) }
        let near = try XCTUnwrap(scene.world.train(id: scene.a))
        XCTAssertNil(scene.world.authorityLeft(of: near), "near J A holds all its route")
    }

    /// Decision 1129: on a leg whose throat is less than 1 km from where the
    /// train leaves (here 940 m, as from the station before a terminus on
    /// the Fukuoka subway), A still stops short of J until it has come two
    /// thirds of the way, instead of holding J from the moment it leaves.
    func testOnAShortLegItTakesTheThroatOnlyNearItToo() throws {
        var scene = try makeScene(legToJ: 60_160, rate: 128)
        let toJ: Int64 = 60_160 - RailwayNetwork.junctionZone
        XCTAssertLessThan(toJ, GameWorld.homeReach)
        var heldShort = 0, aAtZ: GameTime?
        for _ in 0..<120 where aAtZ == nil {
            try scene.world.advance(ticks: 1)
            let a = try XCTUnwrap(scene.world.train(id: scene.a))
            if scene.world.stationsStoppedAt(by: scene.a).contains(scene.z) { aAtZ = scene.world.clock.now }
            guard a.execution != nil, let held = scene.world.authorityLeft(of: a) else { continue }
            heldShort += 1
            XCTAssertFalse(scene.world.reservedResources(of: scene.a).contains(.node(scene.j)), "A does not hold J")
            XCTAssertGreaterThan(held, GameWorld.homeReach(over: toJ), "A takes J once within a third of the leg of it")
        }
        XCTAssertGreaterThan(heldShort, 0, "A left holding its route only to short of J")
        XCTAssertNotNil(aAtZ, "A reached Z")
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// Decision 1129: the reach is a third of the way from where the train
    /// left to its home signal, 1 km at most; a leg shorter than
    /// ``GameWorld/shortestHomeLeg`` (a tram's stop spacing) has none.
    func testTheReachIsAThirdOfTheLegAndAKilometreAtMost() {
        XCTAssertEqual(GameWorld.homeReach(over: 576_000), 64_000)
        XCTAssertEqual(GameWorld.homeReach(over: 192_000), 64_000)
        XCTAssertEqual(GameWorld.homeReach(over: 68_800), 22_933)
        XCTAssertEqual(GameWorld.shortestHomeLeg, 48_000)
    }

    /// With block sections the same (decision 849, later): a leg of 14 km
    /// or less, which decision 294 left taken whole, is held to short of J
    /// too, and B crosses J meanwhile.
    func testWithBlockSectionsTheThroatIsLeftFreeToo() throws {
        var scene = try makeScene(blockSections: true)
        try scene.world.advance(ticks: 6)
        let a = try XCTUnwrap(scene.world.train(id: scene.a))
        XCTAssertNotNil(a.execution, "A has set off")
        let held = try XCTUnwrap(scene.world.authorityLeft(of: a), "A holds its route only part of the way")
        XCTAssertLessThan(held, scene.world.routeLength(of: a) - 30_000, "A stops short of J")
        XCTAssertFalse(scene.world.reservedResources(of: scene.a).contains(.node(scene.j)), "A does not hold J")
        var bAtY: GameTime?, aAtZ: GameTime?
        for _ in 0..<14 {
            try scene.world.advance(ticks: 1)
            if bAtY == nil, scene.world.stationsStoppedAt(by: scene.b).contains(scene.y) { bAtY = scene.world.clock.now }
            if aAtZ == nil, scene.world.stationsStoppedAt(by: scene.a).contains(scene.z) { aAtZ = scene.world.clock.now }
        }
        XCTAssertLessThanOrEqual(try XCTUnwrap(bAtY, "B reached Y").minute, 605)
        XCTAssertLessThanOrEqual(try XCTUnwrap(aAtZ, "A reached Z").minute, 607)
        XCTAssertEqual(WorldInvariants.violations(in: scene.world), [])
    }

    /// Decision 1064: with block sections, a train that sets off following
    /// another toward a stop within ``GameWorld/approachReach`` still stops
    /// at the station's home signal (short of J) instead of extending past
    /// it into J once the leading train clears, and reaches Z on time.
    func testWithBlockSectionsAFollowingTrainStopsAtItsHomeSignalToo() throws {
        var world = try GameWorld(
            bounds: WorldBounds(width: 1_024_000, height: 16_384), economy: GameEconomy(balance: 1_000_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 595), speed: .normal)
        )
        let p = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let j = try world.buildTrackNode(at: WorldCoordinate(x: 577_024, y: 8_192))
        let z1 = try world.buildTrackNode(at: WorldCoordinate(x: 609_024, y: 8_192))
        let z2 = try world.buildTrackNode(at: WorldCoordinate(x: 609_024, y: 9_216))
        let p2 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 9_216))
        let m = try world.buildTrackNode(at: WorldCoordinate(x: 33_024, y: 8_192))
        try world.buildTrackEdge(from: p, to: m)    // e1 (P platform 1)
        try world.buildTrackEdge(from: p2, to: m)   // e2 (P platform 2)
        try world.buildTrackEdge(from: m, to: j)    // e3 (8.5 km plain line)
        try world.buildTrackEdge(from: j, to: z1)   // e4 (Z1)
        try world.buildTrackEdge(from: j, to: z2)   // e5 (Z2)
        let pStation = try world.buildStation(named: "P", at: PlanPoint(x: 4_096, y: 8_704)).id
        let z1Station = try world.buildStation(named: "Z1", at: PlanPoint(x: 605_000, y: 6_144)).id
        let z2Station = try world.buildStation(named: "Z2", at: PlanPoint(x: 605_000, y: 11_264)).id
        try world.addTrackPlatform(pStation, on: .edge(1), from: 2_048, to: 10_240)
        try world.addTrackPlatform(pStation, on: .edge(2), from: 2_048, to: 10_240)
        for (station, edge) in [(z1Station, 4), (z2Station, 5)] {
            let length = try XCTUnwrap(world.trackEdge(.edge(edge))?.length)
            try world.addTrackPlatform(station, on: .edge(edge), from: length - 10_240, to: length - 2_048)
        }
        let lineA1 = try world.createLine(named: "A1", stops: [pStation, z1Station]).id
        let lineA2 = try world.createLine(named: "A2", stops: [pStation, z2Station]).id
        try world.setLineRuns(lineA1, to: [LineRun(from: 0, to: 1, times: [at(600), at(606)])])
        try world.setLineRuns(lineA2, to: [LineRun(from: 0, to: 1, times: [at(602), at(608)])])
        func train(_ name: String, on edge: Int, line: LineID) throws -> TrainID {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: .edge(edge), direction: .forward), offset: 10_240))
            try world.setTrainContinuation(id, along: [], stoppingAt: 10_240)
            try world.setTrainMovementRate(id, to: 4_096)
            try world.assignTrain(id, to: line)
            return id
        }
        let a1 = try train("A1", on: 1, line: lineA1)
        let a2 = try train("A2", on: 2, line: lineA2)
        try world.setTrafficControl(true)
        world.setBlockSections(true)

        var single = world, batched = world
        var a1AtZ: GameTime?, a2AtZ: GameTime?, sawA2HeldShortOfJ = false
        for _ in 595..<615 {
            try single.advance(ticks: 1)
            if a1AtZ == nil, single.stationsStoppedAt(by: a1).contains(z1Station) { a1AtZ = single.clock.now }
            if a2AtZ == nil, single.stationsStoppedAt(by: a2).contains(z2Station) { a2AtZ = single.clock.now }
            if let t2 = single.train(id: a2), case .travellingToStop? = t2.execution,
               single.routeLength(of: t2) > GameWorld.homeReach + GameWorld.throatReach {
                let env = single.authorityEnvelopes(of: t2)
                let hl = single.homeLimit(of: t2, env)
                XCTAssertFalse(single.reservedResources(of: a2).contains(.node(j)),
                               "following train A2 must not reserve throat J while far from it (minute \(single.clock.now.minute), routeLen=\(single.routeLength(of: t2)), authLeft=\(String(describing: single.authorityLeft(of: t2))), homeLimit=\(String(describing: hl)))")
                sawA2HeldShortOfJ = true
            }
        }
        XCTAssertTrue(sawA2HeldShortOfJ, "A2 ran far from J")
        XCTAssertNotNil(a1AtZ, "A1 reached Z1")
        XCTAssertLessThanOrEqual(try XCTUnwrap(a2AtZ, "A2 reached Z2").minute, 610)
        XCTAssertEqual(WorldInvariants.violations(in: single), [])
        try batched.advance(ticks: 20)
        XCTAssertEqual(batched, single)
    }

    /// Decision 1071: without block sections, a deadhead train following a
    /// service back into a depot trims its claim short of the depot throat
    /// while farther than ``GameWorld/homeReach`` away, so a train leaving the
    /// terminus across that throat is not held kilometres ahead.
    func testWithoutBlockSectionsAFollowingDeadheadIntoADepotLeavesTheThroatFree() throws {
        var world = try GameWorld(
            bounds: WorldBounds(width: 1_024_000, height: 16_384), economy: GameEconomy(balance: 1_000_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 595), speed: .normal)
        )
        let p = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let p2 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 9_216))
        let m = try world.buildTrackNode(at: WorldCoordinate(x: 33_024, y: 8_192))
        let j = try world.buildTrackNode(at: WorldCoordinate(x: 577_024, y: 8_192))
        let z = try world.buildTrackNode(at: WorldCoordinate(x: 609_024, y: 8_192))
        let d = try world.buildTrackNode(at: WorldCoordinate(x: 609_024, y: 9_216))
        let zb = try world.buildTrackNode(at: WorldCoordinate(x: 609_024, y: 12_288))
        let y = try world.buildTrackNode(at: WorldCoordinate(x: 545_024, y: 4_096))
        try world.buildTrackEdge(from: p, to: m)    // e1 (P platform 1)
        try world.buildTrackEdge(from: p2, to: m)   // e2 (P platform 2)
        try world.buildTrackEdge(from: m, to: j)    // e3 (8.5 km plain line)
        try world.buildTrackEdge(from: j, to: z)    // e4 (Z)
        try world.buildTrackEdge(from: j, to: d)    // e5 (Depot D)
        try world.buildTrackEdge(from: zb, to: j)   // e6 (Zb)
        try world.buildTrackEdge(from: j, to: y)    // e7 (Y)
        let pStation = try world.buildStation(named: "P", at: PlanPoint(x: 4_096, y: 8_704)).id
        let zStation = try world.buildStation(named: "Z", at: PlanPoint(x: 605_000, y: 6_144)).id
        let dStation = try world.buildStation(named: "D", at: PlanPoint(x: 605_000, y: 10_240)).id
        let zbStation = try world.buildStation(named: "Zb", at: PlanPoint(x: 605_000, y: 14_336)).id
        let yStation = try world.buildStation(named: "Y", at: PlanPoint(x: 548_000, y: 2_048)).id
        try world.setStationDepot(dStation, to: true)
        try world.addTrackPlatform(pStation, on: .edge(1), from: 2_048, to: 10_240)
        try world.addTrackPlatform(pStation, on: .edge(2), from: 2_048, to: 10_240)
        try world.addTrackPlatform(zbStation, on: .edge(6), from: 2_048, to: 10_240)
        for (station, edge) in [(zStation, 4), (dStation, 5), (yStation, 7)] {
            let length = try XCTUnwrap(world.trackEdge(.edge(edge))?.length)
            // The depot's siding holds one of these trains (decision 1725: one
            // long enough for two would have room behind the first).
            try world.addTrackPlatform(station, on: .edge(edge), from: length - (station == dStation ? 4_096 : 10_240), to: length - 2_048)
        }
        let lineA = try world.createLine(named: "A", stops: [pStation, zStation]).id
        let lineB = try world.createLine(named: "B", stops: [zbStation, yStation]).id
        try world.setLineDepots(lineA, to: [dStation])
        // Only one run from P at 10:00, so the second train at P goes deadhead into depot D behind it.
        try world.setLineRuns(lineA, to: [LineRun(from: 0, to: 1, times: [at(600), at(608)])])
        try world.setLineRuns(lineB, to: [LineRun(from: 0, to: 1, times: [at(602), at(605)])])
        func train(_ name: String, on edge: Int, line: LineID) throws -> TrainID {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: .edge(edge), direction: .forward), offset: 10_240))
            try world.setTrainContinuation(id, along: [], stoppingAt: 10_240)
            try world.setTrainMovementRate(id, to: 4_096)
            try world.assignTrain(id, to: line)
            return id
        }
        let a1 = try train("A1", on: 1, line: lineA)
        let dead = try train("Dead", on: 2, line: lineA)
        // Unassign dead until A1 is already travelling on e3 so dead follows A1
        // into depot D rather than leaving ahead of A1 at minute 595.
        try world.unassignTrain(dead)
        let b = try train("B", on: 6, line: lineB)
        try world.setTrafficControl(true)
        world.setBlockSections(false)
        // Run to 10:01 (minute 601): A1 has left P and is travelling along e3.
        try world.advance(ticks: 6)
        try world.assignTrain(dead, to: lineA)

        var single = world, batched = world
        var bAtY: GameTime?, deadAtD: GameTime?, sawDeadTrimmedClaim = false
        for _ in 601..<621 {
            try single.advance(ticks: 1)
            if bAtY == nil, single.stationsStoppedAt(by: b).contains(yStation) { bAtY = single.clock.now }
            if deadAtD == nil, single.stationsStoppedAt(by: dead).contains(dStation) { deadAtD = single.clock.now }
            if let td = single.train(id: dead), td.isDeadheading, case .travellingToStop? = td.execution,
               let auth = single.authority(of: td),
               single.routeLength(of: td) > GameWorld.homeReach + GameWorld.throatReach {
                var paths = GameWorld.PathMemo()
                let claim: GameWorld.TrackCover? = single.claimCover(of: td, auth, memo: &paths) ?? single.envelopeCover(of: td)
                XCTAssertFalse(claim?.contains(.node(j)) == true, "following deadhead must not claim depot throat J while far off")
                sawDeadTrimmedClaim = true
            }
        }
        XCTAssertTrue(sawDeadTrimmedClaim, "deadhead followed A1 far from J")
        XCTAssertTrue(single.stationsStoppedAt(by: a1).contains(zStation))
        XCTAssertLessThanOrEqual(try XCTUnwrap(bAtY, "B crossed J to Y").minute, 606)
        XCTAssertNotNil(deadAtD, "Dead reached depot D")
        XCTAssertEqual(WorldInvariants.violations(in: single), [])
        try batched.advance(ticks: 20)
        XCTAssertEqual(batched, single)
    }

    /// Decision 1156: on a line with a run that passes a station
    /// (``GameWorld/runsPassStations(on:)``) the same deadhead train keeps
    /// its claim of the depot throat from wherever it is, as before
    /// decision 1071: the scene of the test above with a stop between P
    /// and Z that the line's one run passes.
    func testOnALineWithRunsThatPassStationsADeadheadIntoADepotKeepsTheThroat() throws {
        var world = try GameWorld(
            bounds: WorldBounds(width: 1_024_000, height: 16_384), economy: GameEconomy(balance: 1_000_000_000, costs: testCosts),
            clock: GameClock(now: GameTime(minutes: 595), speed: .normal)
        )
        let p = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 8_192))
        let p2 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 9_216))
        let m = try world.buildTrackNode(at: WorldCoordinate(x: 33_024, y: 8_192))
        let j = try world.buildTrackNode(at: WorldCoordinate(x: 577_024, y: 8_192))
        let z = try world.buildTrackNode(at: WorldCoordinate(x: 609_024, y: 8_192))
        let d = try world.buildTrackNode(at: WorldCoordinate(x: 609_024, y: 9_216))
        let zb = try world.buildTrackNode(at: WorldCoordinate(x: 609_024, y: 12_288))
        let y = try world.buildTrackNode(at: WorldCoordinate(x: 545_024, y: 4_096))
        try world.buildTrackEdge(from: p, to: m)    // e1 (P platform 1)
        try world.buildTrackEdge(from: p2, to: m)   // e2 (P platform 2)
        try world.buildTrackEdge(from: m, to: j)    // e3 (8.5 km plain line)
        try world.buildTrackEdge(from: j, to: z)    // e4 (Z)
        try world.buildTrackEdge(from: j, to: d)    // e5 (Depot D)
        try world.buildTrackEdge(from: zb, to: j)   // e6 (Zb)
        try world.buildTrackEdge(from: j, to: y)    // e7 (Y)
        let pStation = try world.buildStation(named: "P", at: PlanPoint(x: 4_096, y: 8_704)).id
        let zStation = try world.buildStation(named: "Z", at: PlanPoint(x: 605_000, y: 6_144)).id
        let dStation = try world.buildStation(named: "D", at: PlanPoint(x: 605_000, y: 10_240)).id
        let zbStation = try world.buildStation(named: "Zb", at: PlanPoint(x: 605_000, y: 14_336)).id
        let yStation = try world.buildStation(named: "Y", at: PlanPoint(x: 548_000, y: 2_048)).id
        let midStation = try world.buildStation(named: "Mid", at: PlanPoint(x: 300_000, y: 6_144)).id
        try world.addTrackPlatform(midStation, on: .edge(3), from: 260_000, to: 268_192)
        try world.setStationDepot(dStation, to: true)
        try world.addTrackPlatform(pStation, on: .edge(1), from: 2_048, to: 10_240)
        try world.addTrackPlatform(pStation, on: .edge(2), from: 2_048, to: 10_240)
        try world.addTrackPlatform(zbStation, on: .edge(6), from: 2_048, to: 10_240)
        for (station, edge) in [(zStation, 4), (dStation, 5), (yStation, 7)] {
            let length = try XCTUnwrap(world.trackEdge(.edge(edge))?.length)
            // The depot's siding holds one of these trains (decision 1725: one
            // long enough for two would have room behind the first).
            try world.addTrackPlatform(station, on: .edge(edge), from: length - (station == dStation ? 4_096 : 10_240), to: length - 2_048)
        }
        let lineA = try world.createLine(named: "A", stops: [pStation, midStation, zStation]).id
        let lineB = try world.createLine(named: "B", stops: [zbStation, yStation]).id
        try world.setLineDepots(lineA, to: [dStation])
        // Only one run from P at 10:00, so the second train at P goes deadhead into depot D behind it.
        try world.setLineRuns(lineA, to: [LineRun(from: 0, to: 2, times: [at(600), at(608)], passes: [1])])
        try world.setLineRuns(lineB, to: [LineRun(from: 0, to: 1, times: [at(602), at(605)])])
        func train(_ name: String, on edge: Int, line: LineID) throws -> TrainID {
            let id = try world.purchaseTrain(named: name).id
            try world.setTrainCars(id, to: 2)
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: .edge(edge), direction: .forward), offset: 10_240))
            try world.setTrainContinuation(id, along: [], stoppingAt: 10_240)
            try world.setTrainMovementRate(id, to: 4_096)
            try world.assignTrain(id, to: line)
            return id
        }
        let a1 = try train("A1", on: 1, line: lineA)
        let dead = try train("Dead", on: 2, line: lineA)
        // Unassign dead until A1 is already travelling on e3 so dead follows A1
        // into depot D rather than leaving ahead of A1 at minute 595.
        try world.unassignTrain(dead)
        let b = try train("B", on: 6, line: lineB)
        try world.setTrafficControl(true)
        world.setBlockSections(false)
        // Run to 10:01 (minute 601): A1 has left P and is travelling along e3.
        try world.advance(ticks: 6)
        try world.assignTrain(dead, to: lineA)

        var single = world, batched = world
        var deadAtD: GameTime?, sawDeadWholeClaim = false
        for _ in 601..<621 {
            try single.advance(ticks: 1)
            if deadAtD == nil, single.stationsStoppedAt(by: dead).contains(dStation) { deadAtD = single.clock.now }
            if let td = single.train(id: dead), td.isDeadheading, case .travellingToStop? = td.execution,
               let auth = single.authority(of: td),
               single.routeLength(of: td) > GameWorld.homeReach + GameWorld.throatReach {
                var paths = GameWorld.PathMemo()
                let claim: GameWorld.TrackCover? = single.claimCover(of: td, auth, memo: &paths) ?? single.envelopeCover(of: td)
                XCTAssertTrue(claim?.contains(.node(j)) == true, "on a line with a passing run the deadhead claims depot throat J from far off")
                sawDeadWholeClaim = true
            }
        }
        XCTAssertTrue(sawDeadWholeClaim, "deadhead followed A1 far from J")
        XCTAssertTrue(single.runsPassStations(on: try XCTUnwrap(single.train(id: dead))))
        XCTAssertFalse(single.runsPassStations(on: try XCTUnwrap(single.train(id: b))))
        XCTAssertTrue(single.stationsStoppedAt(by: a1).contains(zStation))
        XCTAssertNotNil(deadAtD, "Dead reached depot D")
        XCTAssertEqual(WorldInvariants.violations(in: single), [])
        try batched.advance(ticks: 20)
        XCTAssertEqual(batched, single)
    }

    /// The same, a minute at a time and at once.
    func testABatchMatchesMinutes() throws {
        let scene = try makeScene()
        var single = scene.world, batched = scene.world
        for _ in 0..<15 { try single.advance(ticks: 1) }
        try batched.advance(ticks: 15)
        XCTAssertEqual(batched, single)
    }
}
