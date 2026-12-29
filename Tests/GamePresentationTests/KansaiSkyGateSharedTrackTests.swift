import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2305: JR's Kansai Airport Line and Nankai's Airport Line on the
/// one pair of tracks of Sky Gate Bridge R, whichever company is bought
/// first: no second viaduct over the sea, each line at its own platforms at
/// both ends, the one bought second removed and bought again onto it, and a
/// train on its way over the turnouts waited for.
@MainActor
final class KansaiSkyGateSharedTrackTests: XCTestCase {
    private static let jr = ["jrwest:R", "jrwest:S"], nankai = ["nankai:NK", "nankai:NKA"]
    private static let both = ["jrwest:S", "nankai:NKA"]
    /// The kilometre of the bridge measured, and its middle.
    private static let reach = 500.0, middle = (latitude: 34.42608633, longitude: 135.27870967)

    /// The metres of track within ``reach`` of the bridge's middle, and the
    /// heights they lie at: two tracks are two kilometres.
    private static func overTheSea(_ world: GameWorld) throws -> (length: Double, heights: Set<Int64>) {
        let at = try XCTUnwrap(RealWorldFrame(world: world)).worldPosition(latitude: middle.latitude, longitude: middle.longitude)
        let metre = Double(WorldCoordinate.unitsPerMetre)
        var length = 0.0, heights: Set<Int64> = []
        for edge in world.network.edges {
            guard let geometry = world.trackGeometry(of: edge.id) else { continue }
            let step: Int64 = 5 * WorldCoordinate.unitsPerMetre
            for along in stride(from: step / 2, to: geometry.length, by: Int64.Stride(step)) {
                let point = geometry.location(at: along).position
                let east = Double(point.x) - at.x, south = Double(point.y) - at.y
                guard (east * east + south * south).squareRoot() < reach * metre else { continue }
                length += 5
                heights.insert(point.z)
            }
        }
        return (length, heights)
    }

    private static func offer(_ id: String, on session: GameSession) throws -> RealLineOffer {
        session.realLineOffer(for: try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, id))
    }

    /// Both lines run over the one pair, their trains sent to no platform but
    /// their own company's.
    private func checkShared(_ session: GameSession, _ label: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let world = session.world, sea = try Self.overTheSea(world)
        XCTAssertEqual(sea.length, 4 * Self.reach, accuracy: 30, "\(label): one pair of tracks", file: file, line: line)
        XCTAssertEqual(sea.heights, [Int64((Map3DSkyGateBridge.trackLevel * Double(WorldCoordinate.unitsPerMetre)).rounded())], label, file: file, line: line)
        XCTAssertTrue(world.deadlockedTrains().isEmpty, label, file: file, line: line)
        for id in Self.both {
            let acquisition = try XCTUnwrap(world.acquisition(of: id), "\(label) \(id)", file: file, line: line)
            let bought = try XCTUnwrap(acquisition.line.flatMap { world.line(id: $0) }, "\(label) \(id)", file: file, line: line)
            XCTAssertNotNil(world.lineJourney(bought.id), "\(label) \(id): from end to end", file: file, line: line)
            let own = Set(acquisition.track ?? [])
            var ends = 0
            for preference in bought.routePreferences {
                let name = world.station(id: bought.stops[preference.to])?.name ?? ""
                guard ["臨空城", "關西機場"].contains(name) else { continue }
                ends += 1
                let platforms = [preference.platform] + preference.alternates
                XCTAssertEqual(platforms.count, 2, "\(label) \(id): both its platforms at \(name)", file: file, line: line)
                XCTAssertTrue(platforms.allSatisfy { own.contains($0.edge) }, "\(label) \(id): its own at \(name)", file: file, line: line)
            }
            XCTAssertEqual(ends, 3, "\(label) \(id)", file: file, line: line)
        }
    }

    func testEitherCompanyFirstRunsOnTheOnePair() throws {
        for rules in [NewGameRules.realistic, .simple] {
            for order in [Self.jr + Self.nankai, Self.nankai + Self.jr] {
                let session = try KansaiRailwaysTests.kansai(rules: rules)
                _ = try SharedStationLayoutTests.buy(order, on: session)
                try checkShared(session, "\(rules) \(order)")
            }
        }
    }

    /// The line bought second runs on the first's track, so it is the one that
    /// can be removed; bought again it takes up what it left and is back on
    /// the bridge, and the other's track lies as it did.
    /// Under either rules neither company's line holds the other's as well:
    /// Nankai's, laid first, was once found on JR's track (its shortest way to
    /// any platform at Kansai Airport), and neither could be removed.
    func testTheSecondIsRemovedAndBoughtAgainOntoIt() throws {
        for (rules, order) in [
            (NewGameRules.realistic, Self.jr + Self.nankai), (.realistic, Self.nankai + Self.jr), (.simple, Self.nankai + Self.jr),
        ] {
            let session = try KansaiRailwaysTests.kansai(rules: rules)
            _ = try SharedStationLayoutTests.buy(order, on: session)
            let second = order[3], first = order[1], label = "\(rules) \(order)"
            let host = try XCTUnwrap(session.world.acquisition(of: first)?.line)
            XCTAssertNotNil(session.lineRemovalRefusal(host), "\(label): the other's trains run on it")
            let guest = try XCTUnwrap(session.world.acquisition(of: second)?.line)
            XCTAssertNil(session.lineRemovalRefusal(guest), label)
            session.selectLine(guest)
            session.removeSelectedLine()
            XCTAssertNil(session.world.acquisition(of: second), "\(label): \(session.message?.text ?? "")")
            XCTAssertNil(session.lineRemovalRefusal(host), "\(label): nothing runs on it now")
            let track = session.world.acquisition(of: first)?.track ?? []
            func laid() -> [WorldCoordinate?] { track.map { session.world.trackGeometry(of: $0)?.location(at: 0).position } }
            let before = laid()
            _ = try SharedStationLayoutTests.buy([second], on: session)
            XCTAssertEqual(laid(), before, label)
            try checkShared(session, "\(label) \(second) again")
        }
    }

    /// While a train is on its way over where the turnouts would go the line
    /// is not sold a viaduct of its own beside the bridge: the player is told
    /// to wait, and minutes later it is sold onto it.
    func testATrainOnItsWayIsWaitedFor() throws {
        let session = try KansaiRailwaysTests.kansai(rules: .realistic)
        _ = try SharedStationLayoutTests.buy(Self.nankai + ["jrwest:R"], on: session)
        while session.world.clock.now.seconds < 5 * 3_600 + 40 * 60 { try session.world.advance(ticks: 1) }
        var sold = 0, waited = 0
        for _ in 0..<16 where sold == 0 || waited == 0 {
            let offer = try Self.offer("jrwest:S", on: session)
            if let acquisition = offer.acquisition {
                XCTAssertTrue(acquisition.pieces.contains { $0.gaps != nil }, "onto Nankai's track")
                sold += 1
            } else {
                XCTAssertEqual(offer.problem, GameError.trackReserved(TrainID(rawValue: 1)).playerMessage(in: .traditionalChinese))
                waited += 1
            }
            let next = session.world.clock.now.seconds + 60
            while session.world.clock.now.seconds < next { try session.world.advance(ticks: 1) }
        }
        XCTAssertGreaterThan(sold, 0)
        XCTAssertGreaterThan(waited, 0)
    }

    /// Decision 2386: both companies' lines and Haruka together. The airport
    /// lines' trains stand on the loops at Hineno and Izumisano: from either
    /// loop they go out along the track of their own way, not the one the
    /// trains from the airport come in on, where every hour from six three of
    /// Nankai's stood against each other, and later one of them ran off up the
    /// Main Line. None does through the first two hours of trains.
    func testTheAirportTrainsKeepToTheirOwnTrackAndMeetNobody() throws {
        let session = try KansaiRailwaysTests.kansai(rules: .realistic)
        _ = try SharedStationLayoutTests.buy(Self.nankai + Self.jr + ["jrwest:HRK"], on: session)
        var world = session.world
        for id in Self.both {
            let line = try XCTUnwrap(world.acquisition(of: id)?.line.flatMap { world.line(id: $0) }, id)
            let end = line.stops.count - 1
            let into = try XCTUnwrap(line.routePreferences.first { $0.from == end - 1 && $0.to == end }, id)
            let out = try XCTUnwrap(line.routePreferences.first { $0.from == end && $0.to == end - 1 }, id)
            let back = try XCTUnwrap(line.routePreferences.first { $0.from == end - 2 && $0.to == end - 1 }, id)
            XCTAssertNotEqual(out.platform, back.platform, "\(id): a track each way")
            // The outer loop first: farther from the main line's own platforms.
            let host = try XCTUnwrap(RealBranchLine.partingLines.first { $0.line == id }?.host)
            let theirs = try XCTUnwrap(world.acquisition(of: host)?.line.flatMap { world.line(id: $0) }, host).routePreferences.map(\.platform).filter { $0.station == line.stops[end] }
            func middle(_ platform: TrackPlatform) throws -> WorldVector {
                WorldVector(try XCTUnwrap(world.trackGeometry(of: platform.edge)).location(at: (platform.start + platform.end) / 2).position.plan)
            }
            func aside(_ platform: TrackPlatform) throws -> Double { try theirs.map { try (middle($0) - middle(platform)).length }.min() ?? 0 }
            XCTAssertEqual(into.alternates.count, 1, id)
            for inner in into.alternates { XCTAssertGreaterThan(try aside(into.platform), try aside(inner), id) }
            let length = try XCTUnwrap(line.assignedTrains.first.flatMap { world.train(id: $0)?.length }, id)
            for loop in [into.platform] + into.alternates {
                let ways = world.berths(of: line.stops[end], length: length).filter { $0.traversal.edge == loop.edge }.compactMap { berth in
                    world.preferredPath(from: .onEdge(berth.traversal, offset: berth.offset), preference: out.toPlatformAlone(out.platform), length: length)
                }
                XCTAssertFalse(ways.isEmpty, "\(id): from its loop \(loop.edge) out along its own track")
            }
        }
        while world.clock.now.seconds < 7 * 3_600 + 5 * 60 {
            try world.advance(ticks: 1)
            guard world.clock.now.seconds >= 5 * 3_600 + 30 * 60 else { continue }
            XCTAssertEqual(world.deadlockedTrains(), [], "\(world.clock.now.minuteOfDay / 60):\(world.clock.now.minuteOfDay % 60)")
        }
    }

    /// Where the second cannot come onto the first's track at all, it is still
    /// sold, on a way of its own beside it, whichever it is.
    func testLaidBesideItWhereItCannotShare() throws {
        for order in [Self.jr + Self.nankai, Self.nankai + Self.jr] {
            let session = try KansaiRailwaysTests.kansai(rules: .realistic)
            _ = try SharedStationLayoutTests.buy(Array(order.prefix(3)), on: session)
            var laying = session.realLineLaying
            laying.sharesCorridors = false
            if let beside = RealLineLaying.corridorSpecs(of: order[3]).compactMap(\.besideHost).first { laying.lanes[order[3]] = [beside] }
            let offer = laying.offer(for: try XCTUnwrap(session.buyableRealLines.first { $0.id == order[3] }))
            XCTAssertTrue(session.acquireRealLine(offer), "\(order): \(offer.problem ?? session.message?.text ?? "")")
            XCTAssertEqual(try Self.overTheSea(session.world).length, 8 * Self.reach, accuracy: 60, "\(order)")
        }
    }
}
