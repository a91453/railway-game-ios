import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1281 (SHARED-CORRIDOR-AEL-WIRING): Hong Kong's Airport Express
/// on the Tung Chung Line's track from west of Tsing Yi to where it turns
/// off for the airport, where the session lays lines so
/// (``GameSession/sharesCorridors``, on in the game since decision 1289).
/// Decision 1286: empty runs keep to their own line's platforms and
/// running direction there.
@MainActor
final class HongKongSharedCorridorTests: XCTestCase {
    static let express = "hkmtr:AEL", local = "hkmtr:TCL"

    static func say(_ text: String) { FileHandle.standardError.write(Data("CORRIDOR \(text)\n".utf8)) }

    /// Hong Kong's whole map with unlimited funds, lines laid onto the
    /// track they run on.
    private static func game(flat: Bool, rules: NewGameRules = .realistic) throws -> GameSession {
        let session = try RealLineDualGroundTests.game(.hongKong, flat: flat, rules: rules, everything: true)
        session.sharesCorridors = true
        return session
    }

    private func expressOffer(in session: GameSession) throws -> RealLineOffer {
        session.realLineOffer(for: try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.express }, "the Airport Express on sale"))
    }

    /// Bought after the Tung Chung Line: its two tracks stop at a junction
    /// past Tsing Yi and start again where the lines part, four pieces
    /// join them to the Tung Chung Line's two, and each line keeps to its
    /// own platforms at the stations they share.
    private func joins(flat: Bool, file: StaticString = #filePath, line: UInt = #line) throws {
        let session = try Self.game(flat: flat)
        try RealLineDualGroundTests.buy([Self.local], in: session)
        let before = Set(session.world.network.edges.map(\.id))
        let offer = try expressOffer(in: session)
        XCTAssertNil(offer.problem, offer.problem ?? "", file: file, line: line)
        let laid = try XCTUnwrap(offer.acquisition, file: file, line: line)
        let gaps = laid.pieces.prefix(2).compactMap { $0.gaps?.first }
        XCTAssertEqual(gaps.count, 2, "both of its tracks stop for the shared stretch", file: file, line: line)
        // Each junction: the track further off onto the near track, the
        // nearer one over both and onto the far one.
        let joining = laid.pieces.filter { $0.crossings != nil && $0.start != nil && !$0.together }.suffix(4)
        XCTAssertEqual(joining.count, 4, file: file, line: line)
        for piece in joining {
            XCTAssertEqual(piece.crossings, [piece.nodes.count - 1], "it ends on the Tung Chung Line's track", file: file, line: line)
        }
        // The further track's piece first, on the level; then the
        // nearer one's, over both tracks and down beyond them, in more
        // strides (the core refuses a crossing with less than its
        // clearance, so the purchase below is the proof it clears them).
        let pairs = Array(joining)
        for junction in [0, 2] {
            XCTAssertGreaterThan(pairs[junction + 1].nodes.count, pairs[junction].nodes.count + 3, file: file, line: line)
        }
        XCTAssertTrue(session.acquireRealLine(offer), session.message?.text ?? "", file: file, line: line)

        let world = session.world
        let express = try XCTUnwrap(world.acquisition(of: Self.express), file: file, line: line)
        let local = try XCTUnwrap(world.acquisition(of: Self.local), file: file, line: line)
        // The Tung Chung Line's track was cut, not rebuilt: every edge of
        // before is still there or is two.
        XCTAssertGreaterThanOrEqual(world.network.edges.filter { !Set(express.track ?? []).contains($0.id) }.count, before.count, file: file, line: line)
        for id in [express.line, local.line] {
            let service = try XCTUnwrap(id.flatMap { world.line(id: $0) }, file: file, line: line)
            XCTAssertFalse(service.trains.isEmpty, file: file, line: line)
            // (At Hong Kong, the end of both, each has one platform named
            // and no list; its track reaches no other.)
            for name in ["九龍", "青衣"] {
                let stop = try XCTUnwrap(service.stops.firstIndex { world.station(id: $0)?.name == name }, "\(service.name) calls at \(name)", file: file, line: line)
                let into = service.routePreferences.filter { $0.to == stop }
                XCTAssertFalse(into.isEmpty, file: file, line: line)
                XCTAssertTrue(into.allSatisfy { !$0.alternates.isEmpty }, "\(service.name) into \(name) keeps to its own platforms", file: file, line: line)
            }
        }
        // A way from the Airport Express's Tsing Yi to its Airport, over
        // the Tung Chung Line's track.
        let service = try XCTUnwrap(express.line.flatMap { world.line(id: $0) }, file: file, line: line)
        let journey = try XCTUnwrap(world.lineJourney(service.id), "its trains have a way over the junctions", file: file, line: line)
        XCTAssertEqual(journey.legs.count, 2 * (service.stops.count - 1), file: file, line: line)
    }

    func testAirportExpressJoinsTheTungChungLineTrackOnRealGround() throws {
        try joins(flat: false)
    }

    func testAirportExpressJoinsTheTungChungLineTrackOnFlatGround() throws {
        try joins(flat: true)
    }

    /// AEL-CORRIDOR-ON (decision 1289): the game lays lines so. On a
    /// session as the launcher makes it, bought after the Tung Chung Line,
    /// the Airport Express's two tracks stop for the shared stretch; with
    /// the setting off, it has all its own track, as before the decision.
    func testOnInTheGame() throws {
        let session = try RealLineDualGroundTests.game(.hongKong, flat: true, everything: true)
        XCTAssertTrue(session.sharesCorridors)
        try RealLineDualGroundTests.buy([Self.local], in: session)
        let laid = try XCTUnwrap(try expressOffer(in: session).acquisition)
        XCTAssertEqual(laid.pieces.prefix(2).compactMap { $0.gaps?.first }.count, 2)
        session.sharesCorridors = false
        let apart = try XCTUnwrap(try expressOffer(in: session).acquisition)
        XCTAssertTrue(apart.pieces.allSatisfy { $0.gaps == nil })
    }

    /// Alone, before the Tung Chung Line, or without block sections (the
    /// simple rules), it is laid on a way of its own as before, and the
    /// Tung Chung Line after it too.
    func testAloneFirstOrWithoutBlockSectionsItHasItsOwnTrack() throws {
        let first = try Self.game(flat: true)
        let alone = try XCTUnwrap(try expressOffer(in: first).acquisition)
        XCTAssertTrue(alone.pieces.allSatisfy { $0.gaps == nil })
        try RealLineDualGroundTests.buy([Self.express], in: first)
        let after = first.realLineOffer(for: try XCTUnwrap(first.buyableRealLines.first { $0.id == Self.local }))
        XCTAssertTrue(try XCTUnwrap(after.acquisition).pieces.allSatisfy { $0.gaps == nil })
        XCTAssertTrue(first.acquireRealLine(after), first.message?.text ?? "")

        let simple = try Self.game(flat: true, rules: .simple)
        try RealLineDualGroundTests.buy([Self.local], in: simple)
        let laid = try XCTUnwrap(try expressOffer(in: simple).acquisition)
        XCTAssertTrue(laid.pieces.allSatisfy { $0.gaps == nil })
    }

    /// Bought together, the Tung Chung Line is laid first and the Airport
    /// Express onto its track.
    func testBoughtTogetherTheTungChungLineIsLaidFirst() throws {
        let session = try Self.game(flat: true)
        let bundle = try XCTUnwrap(session.realLineBundles.first { $0.lines.contains { $0.id == Self.express } })
        XCTAssertTrue(bundle.lines.contains { $0.id == Self.local })
        let offer = session.realLineBundleOffer(for: bundle)
        XCTAssertNil(offer.problem, offer.problemText(in: .traditionalChinese) ?? "")
        let order = offer.offers.map(\.line.id)
        XCTAssertLessThan(try XCTUnwrap(order.firstIndex(of: Self.local)), try XCTUnwrap(order.firstIndex(of: Self.express)))
        let express = try XCTUnwrap(offer.offers.first { $0.line.id == Self.express }?.acquisition)
        XCTAssertEqual(express.pieces.prefix(2).compactMap(\.gaps).count, 2)
        XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")
        XCTAssertNotNil(session.world.acquisition(of: Self.express))
        XCTAssertNotNil(session.world.acquisition(of: Self.local))
    }

    /// The morning to nine on real ground, both lines' trains on the
    /// shared track: no train deadlocked, the Airport Express's trains
    /// seen on the Tung Chung Line's track, and none of the Tung Chung
    /// Line's in service off its own.
    ///
    /// Decision 1286: nor does any train of either line, in service or
    /// empty, stop at a platform of the other (the empty trains out of
    /// Siu Ho Wan for the runs from Hong Kong took the Airport Express's
    /// platforms there, at Kowloon and at Tsing Yi), and no empty train
    /// of the Tung Chung Line bound for Hong Kong runs on track its line
    /// takes only the other way (the shortest way from the depot to its
    /// own platforms there is the westbound track, where the Airport
    /// Express's trains came at it).
    func testMorningOnTheSharedTrackHasNoDeadlock() throws {
        let session = try Self.game(flat: false)
        try RealLineDualGroundTests.buy([Self.local, Self.express], in: session)
        var world = session.world
        world.setSpeed(.normal)
        let hostTrack = Set(world.acquisition(of: Self.local)?.track ?? [])
        let expressLine = try XCTUnwrap(world.acquisition(of: Self.express)?.line)
        let localLine = try XCTUnwrap(world.acquisition(of: Self.local)?.line)
        let expressTrack = Set(world.acquisition(of: Self.express)?.track ?? [])
        let against = world.oneWayAgainst(try XCTUnwrap(world.line(id: localLine)), length: try XCTUnwrap(world.trains.first).length)
        var shared: Set<TrainID> = [], strayed: Set<String> = [], deadlocked = 0
        var guests: Set<String> = [], wrongWay: Set<String> = [], emptyRuns: Set<TrainID> = []
        while world.clock.now.minute < 9 * 60 {
            try world.advance(ticks: 1)
            if !world.deadlockedTrains().isEmpty { deadlocked += 1 }
            for train in world.trains {
                guard case .onEdge(let traversal, _)? = train.position else { continue }
                let ofLocal = world.line(id: localLine)?.trains.contains(train.id) == true
                // Stopped at a platform that is only the other line's.
                if case .travellingToStop? = train.execution {} else if !world.network.platforms(on: traversal.edge).isEmpty {
                    let (own, other) = ofLocal ? (hostTrack, expressTrack) : (expressTrack, hostTrack)
                    if other.contains(traversal.edge), !own.contains(traversal.edge) { guests.insert(train.name) }
                }
                // Empty to Hong Kong, where the line keeps to its own
                // platforms (Tung Chung has no others to keep off).
                if ofLocal, train.isDeadheading, train.execution != nil, train.timetable.last.map({ world.station(id: $0.station)?.name }) == "香港" {
                    emptyRuns.insert(train.id)
                    if against.contains(traversal) { wrongWay.insert(train.name) }
                }
                if world.line(id: expressLine)?.trains.contains(train.id) == true, hostTrack.contains(traversal.edge) { shared.insert(train.id) }
                if world.line(id: localLine)?.trains.contains(train.id) == true, !hostTrack.contains(traversal.edge), !train.isDeadheading, train.execution != nil {
                    strayed.insert(train.name)
                }
            }
        }
        XCTAssertEqual(deadlocked, 0, "minutes with a deadlock")
        XCTAssertGreaterThanOrEqual(shared.count, 4, "Airport Express trains on the Tung Chung Line's track")
        XCTAssertEqual(strayed, [], "Tung Chung Line trains in service on the Airport Express's track")
        XCTAssertEqual(guests, [], "trains stopped at the other line's platforms")
        XCTAssertGreaterThanOrEqual(emptyRuns.count, 4, "empty trains of the Tung Chung Line out of Siu Ho Wan for Hong Kong")
        XCTAssertEqual(wrongWay, [], "empty Tung Chung Line trains on track the line takes only the other way")
    }
}
