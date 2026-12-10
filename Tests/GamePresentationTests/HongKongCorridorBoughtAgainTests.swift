import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1289 (CORRIDOR-REMOVE-REBUY, AEL-CORRIDOR-ON): Hong Kong's
/// Airport Express laid onto the Tung Chung Line's track (decision 1281),
/// as the game now lays it, and the two removed and bought again.
@MainActor
final class HongKongCorridorBoughtAgainTests: XCTestCase {
    static let express = "hkmtr:AEL", local = "hkmtr:TCL"

    static func say(_ text: String) { FileHandle.standardError.write(Data("REBUY \(text)\n".utf8)) }

    /// Whether the Airport Express's trains run over the Tung Chung
    /// Line's track in `world`.
    private func shares(in world: GameWorld) throws -> Bool {
        let local = try XCTUnwrap(world.acquisition(of: Self.local)?.line)
        let express = try XCTUnwrap(world.acquisition(of: Self.express)?.line)
        return RealLineLaying.lineRunning(onTrackOf: local, in: world)?.id == express
    }

    /// The two bought as they are sold, on a game as the launcher starts
    /// it (the session's own setting, on since decision 1289).
    private func bought(flat: Bool) throws -> GameSession {
        let session = try RealLineDualGroundTests.game(.hongKong, flat: flat, everything: true)
        XCTAssertTrue(session.sharesCorridors, "on in the game")
        try TimetableCheckupAllBoughtTests.buyAsSold([Self.local, Self.express], in: session)
        XCTAssertTrue(try shares(in: session.world), "the Airport Express is laid onto the Tung Chung Line's track")
        return session
    }

    /// Removes `id`'s line in its panel; `false` where it stays.
    private func remove(_ id: String, in session: GameSession) throws -> Bool {
        let line = try XCTUnwrap(session.world.acquisition(of: id)?.line, id)
        session.selectLine(line)
        session.removeSelectedLine()
        return session.world.line(id: line) == nil
    }

    /// The Tung Chung Line is not removed while the Airport Express's
    /// trains run on its track, which stop at none of its platforms
    /// (decision 885's refusal, in its words); the Airport Express
    /// removed, it is.
    func testTheTungChungLineStaysUnderTheAirportExpress() throws {
        let session = try bought(flat: true)
        let local = try XCTUnwrap(session.world.acquisition(of: Self.local)?.line)
        let express = try XCTUnwrap(session.world.acquisition(of: Self.express)?.line)
        let name = try XCTUnwrap(session.world.line(id: express)?.name)
        let refusal = try XCTUnwrap(session.lineRemovalRefusal(local))
        XCTAssertEqual(refusal, "\(name)的列車行駛在這條線的軌道上，請先刪除\(name)。")
        XCTAssertEqual(session.lineRemovalText(local), refusal, "the confirmation says so, and offers no Remove")
        XCTAssertNil(session.lineRemovalRefusal(express))
        XCTAssertFalse(try remove(Self.local, in: session))
        XCTAssertEqual(session.message?.text, refusal)
        XCTAssertEqual(session.message?.kind, .failure)
        XCTAssertTrue(try remove(Self.express, in: session), session.message?.text ?? "")
        XCTAssertNil(session.lineRemovalRefusal(local))
        XCTAssertTrue(try remove(Self.local, in: session), session.message?.text ?? "")
    }

    /// The Airport Express removed: none of the track it left counts as
    /// the Tung Chung Line's, though its junctions join the two; bought
    /// again it takes all of it up and is laid onto the Tung Chung Line's
    /// track again, at the nodes its junctions left there. The Tung Chung
    /// Line's track and platforms stay.
    private func expressIsBoughtAgain(flat: Bool, file: StaticString = #filePath, line: UInt = #line) throws {
        let session = try bought(flat: flat)
        let theirs = Set(session.world.acquisition(of: Self.local)?.track ?? [])
        func theirPlatforms() -> [String] {
            session.world.network.platforms.filter { theirs.contains($0.edge) }.map { "\($0.station) \($0.edge) \($0.start)" }
        }
        let platforms = theirPlatforms()
        let stations = session.world.stations.count, trains = session.world.trains.count
        /// Where the two lines' tracks meet: the four ends of the junctions.
        func meeting(in world: GameWorld) -> [WorldCoordinate] {
            let express = Set(world.acquisition(of: Self.express)?.track ?? [])
            return world.network.nodes.filter { node in
                node.ends.contains { express.contains($0.edge) } && node.ends.contains { theirs.contains($0.edge) }
            }.map(\.position)
        }
        let joints = Set(meeting(in: session.world))
        XCTAssertEqual(joints.count, 4, file: file, line: line)

        XCTAssertTrue(try remove(Self.express, in: session), session.message?.text ?? "", file: file, line: line)
        let left = Set(session.world.trackLeft(by: Self.express))
        XCTAssertFalse(left.isEmpty, "its track stays", file: file, line: line)
        XCTAssertTrue(left.isDisjoint(with: theirs), file: file, line: line)
        let used = RealLineClearing.edgesInUse(in: session.world)
        XCTAssertTrue(left.isDisjoint(with: used), "\(left.intersection(used).count) of the \(left.count) pieces it left count as in use", file: file, line: line)
        XCTAssertTrue(
            theirs.isSubset(of: used.union(theirs.filter { session.world.network.platforms(on: $0).isEmpty })),
            "the Tung Chung Line's platforms are in use", file: file, line: line
        )

        let listed = try XCTUnwrap(session.realLineBundles.first { $0.lines.contains { $0.id == Self.express } }, "on sale again", file: file, line: line)
        XCTAssertEqual(listed.lines.map(\.id), [Self.express], file: file, line: line)
        let offer = session.realLineBundleOffer(for: listed)
        XCTAssertNil(offer.problemText(in: .traditionalChinese), offer.problemText(in: .traditionalChinese) ?? "", file: file, line: line)
        let again = try XCTUnwrap(offer.acquisitions?.first, file: file, line: line)
        XCTAssertEqual(Set(try XCTUnwrap(again.clearing, file: file, line: line).edges.map(TrackEdgeID.edge)), left, "all it left, and only that", file: file, line: line)
        XCTAssertEqual(again.pieces.prefix(2).compactMap { $0.gaps?.first }.count, 2, "onto the Tung Chung Line's track again", file: file, line: line)
        XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "", file: file, line: line)

        let world = session.world
        XCTAssertTrue(try shares(in: world), file: file, line: line)
        XCTAssertEqual(world.trackLeft(by: Self.express), [], file: file, line: line)
        XCTAssertEqual(world.stations.count, stations, file: file, line: line)
        XCTAssertEqual(world.trains.count, trains, file: file, line: line)
        // At the nodes the first junctions left: the Tung Chung Line's
        // track stays and is not cut a second time.
        XCTAssertEqual(Set(world.acquisition(of: Self.local)?.track ?? []), theirs, "the Tung Chung Line's track, edge for edge", file: file, line: line)
        XCTAssertTrue(theirs.allSatisfy { world.network.edge($0) != nil }, file: file, line: line)
        XCTAssertEqual(Set(meeting(in: world)), joints, "joined where the first purchase joined them", file: file, line: line)
        XCTAssertEqual(theirPlatforms(), platforms, file: file, line: line)
        let service = try XCTUnwrap(world.acquisition(of: Self.express)?.line.flatMap { world.line(id: $0) }, file: file, line: line)
        XCTAssertFalse(service.assignedTrains.isEmpty, file: file, line: line)
        XCTAssertNotNil(world.lineJourney(service.id), "its trains have a way over the junctions", file: file, line: line)
    }

    func testTheAirportExpressIsBoughtAgainOnFlatGround() throws {
        try expressIsBoughtAgain(flat: true)
    }

    func testTheAirportExpressIsBoughtAgainOnRealGround() throws {
        try expressIsBoughtAgain(flat: false)
    }

    /// A game of before the decision, or one that bought the Airport
    /// Express first: each line on its own track. The Tung Chung Line is
    /// removed while the Airport Express runs (nothing of it is on the
    /// Tung Chung Line's track) and bought again where it stood; the
    /// Airport Express, removed and bought again after it, is laid onto
    /// the Tung Chung Line's track as a new purchase is.
    func testBoughtApartEachIsBoughtAgain() throws {
        let session = try RealLineDualGroundTests.game(.hongKong, flat: true, everything: true)
        session.sharesCorridors = false
        try TimetableCheckupAllBoughtTests.buyAsSold([Self.local, Self.express], in: session)
        session.sharesCorridors = true
        XCTAssertFalse(try shares(in: session.world))
        let stations = session.world.stations.count, trains = session.world.trains.count
        for id in [Self.local, Self.express] {
            XCTAssertNil(session.lineRemovalRefusal(try XCTUnwrap(session.world.acquisition(of: id)?.line)), id)
            XCTAssertTrue(try remove(id, in: session), "\(id): \(session.message?.text ?? "")")
            let left = Set(session.world.trackLeft(by: id))
            let listed = try XCTUnwrap(session.realLineBundles.first { $0.lines.contains { $0.id == id } }, "\(id) on sale again")
            XCTAssertEqual(listed.lines.map(\.id), [id])
            let offer = session.realLineBundleOffer(for: listed)
            XCTAssertNil(offer.problemText(in: .traditionalChinese), "\(id): \(offer.problemText(in: .traditionalChinese) ?? "")")
            let clearing = try XCTUnwrap(offer.acquisitions?.first?.clearing, id)
            XCTAssertEqual(Set(clearing.edges.map(TrackEdgeID.edge)), left, "\(id): all it left, and only that")
            XCTAssertNil(clearing.shared, id)
            XCTAssertTrue(session.acquireRealLines(offer), "\(id): \(session.message?.text ?? "")")
            XCTAssertEqual(session.world.stations.count, stations, id)
            XCTAssertEqual(session.world.trains.count, trains, id)
            XCTAssertEqual(try shares(in: session.world), id == Self.express, id)
        }
    }

    /// Both removed (the Airport Express first, as the Tung Chung Line
    /// asks), they are on sale together again and bought: the Tung Chung
    /// Line where it stood, taking up with its own track the junctions
    /// the Airport Express left on it, and the Airport Express onto its
    /// track again.
    func testBothRemovedAreBoughtAgainTogether() throws {
        let session = try bought(flat: true)
        let stations = session.world.stations.count, trains = session.world.trains.count
        XCTAssertTrue(try remove(Self.express, in: session), session.message?.text ?? "")
        XCTAssertTrue(try remove(Self.local, in: session), session.message?.text ?? "")
        let left = Set(session.world.trackLeft(by: Self.local) + session.world.trackLeft(by: Self.express))
        let listed = try XCTUnwrap(session.realLineBundles.first { $0.lines.contains { $0.id == Self.local } })
        XCTAssertEqual(Set(listed.lines.map(\.id)), [Self.local, Self.express])
        let offer = session.realLineBundleOffer(for: listed)
        XCTAssertNil(offer.problemText(in: .traditionalChinese), offer.problemText(in: .traditionalChinese) ?? "")
        // The Tung Chung Line's purchase takes up both lines' track: the
        // Airport Express's hangs on it. The card says whose it was.
        let clearing = try XCTUnwrap(offer.acquisitions?.first { $0.realLine == Self.local }?.clearing)
        XCTAssertEqual(Set(clearing.edges.map(TrackEdgeID.edge)), left)
        XCTAssertEqual(clearing.shared, true)
        XCTAssertNil(offer.acquisitions?.first { $0.realLine == Self.express }?.clearing)
        XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")
        let world = session.world
        XCTAssertTrue(try shares(in: world))
        XCTAssertEqual(world.trackLeft(by: Self.express), [])
        XCTAssertEqual(world.trackLeft(by: Self.local), [])
        XCTAssertEqual(world.stations.count, stations)
        XCTAssertEqual(world.trains.count, trains)
        for id in [Self.local, Self.express] {
            let service = try XCTUnwrap(world.acquisition(of: id)?.line.flatMap { world.line(id: $0) }, id)
            XCTAssertFalse(service.assignedTrains.isEmpty, id)
            XCTAssertNotNil(world.lineJourney(service.id), id)
        }
    }
}
