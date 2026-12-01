import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1067 (HAKOZAKI-THROUGH): the Hakozaki Line joins the Kuko Line's
/// track at Nakasu-Kawabata and runs through to Meinohama (decision 885's
/// mechanism, extended to left-hand traffic and a parallel lead past the
/// junction).
@MainActor
final class HakozakiThroughTests: XCTestCase {
    func testHakozakiLineRunsThroughOntoKukoLineToMeinohama() throws {
        let session = try FukuokaRailwaysTests.fukuoka()
        let group = try XCTUnwrap(session.realLineBundles.first { $0.lines.map(\.id) == ["fksubway:K", "fksubway:H"] })
        let offer = session.realLineBundleOffer(for: group)
        XCTAssertNotNil(offer.acquisitions?.last?.joins, "the Hakozaki Line joins the Kuko Line's track at Nakasu-Kawabata")
        XCTAssertTrue(session.acquireRealLines(offer), offer.problemText(in: .traditionalChinese) ?? session.message?.text ?? "")
        let world = session.world

        // Nakasu-Kawabata keeps the Kuko Line's two platform tracks; the
        // Hakozaki Line lays none of its own there.
        let nk = try XCTUnwrap(world.stations.first { $0.name == "中洲川端" }?.id)
        let nkPlatforms = world.network.platforms(of: nk)
        XCTAssertEqual(nkPlatforms.count, 2, "Nakasu-Kawabata keeps the Kuko Line's 2 platform tracks")
        let kukoTrack = Set(try XCTUnwrap(world.acquisition(of: "fksubway:K")?.track))
        XCTAssertTrue(nkPlatforms.allSatisfy { kukoTrack.contains($0.edge) }, "both platforms at Nakasu-Kawabata belong to the Kuko Line")

        // The Hakozaki Line calls at all 15 stations from Kaizuka to Meinohama.
        let hakozaki = try XCTUnwrap(world.acquisition(of: "fksubway:H")?.line.flatMap { world.line(id: $0) })
        let names = hakozaki.stops.compactMap { world.station(id: $0)?.name }
        XCTAssertEqual(names.first, "貝塚")
        XCTAssertEqual(names.last, "姪濱", "runs through to Meinohama")
        XCTAssertEqual(names.count, 15)
        XCTAssertEqual(Set(names).count, 15)

        // Left-hand traffic at Nakasu-Kawabata: outbound (Meinohama -> Kaizuka)
        // and inbound (Kaizuka -> Meinohama) stop on opposite platform faces.
        let atNK = try XCTUnwrap(hakozaki.stops.firstIndex(of: nk))
        let outbound = try XCTUnwrap(hakozaki.routePreferences.first { $0.from == atNK + 1 && $0.to == atNK }?.platform)
        let inbound = try XCTUnwrap(hakozaki.routePreferences.first { $0.from == atNK - 1 && $0.to == atNK }?.platform)
        XCTAssertNotEqual(outbound.edge, inbound.edge, "one platform face each way at Nakasu-Kawabata")

        // One flat diamond crossing just northeast of Nakasu-Kawabata.
        let diamonds = world.network.nodes.filter { NetworkDiamond.isDiamond($0.id, in: world) }
        XCTAssertEqual(diamonds.count, 1, "one flat diamond northeast of Nakasu-Kawabata")
        if let diamond = diamonds.first, let nkStation = world.station(id: nk) {
            XCTAssertLessThan((WorldVector(diamond.position.plan) - WorldVector(nkStation.location)).length, 200 * RealLineAcquisition.metre)
        }

        // Meinohama holds 7 tracks (4 Kuko + 2 Hakozaki overnight + 1 spare),
        // and Hakozaki's remaining 2 trains stand at Kaizuka.
        let meinohama = try XCTUnwrap(world.stations.first { $0.name == "姪濱" && !$0.isDepot })
        XCTAssertEqual(world.network.platforms(of: meinohama.id).count, 7, "Meinohama's 7 tracks for Kuko + Hakozaki overnight + 1 spare")
        let own = Set(world.network.edges.map(\.id)).subtracting(kukoTrack)
        var atMeinohama: [TrackEdgeID] = []
        for train in hakozaki.assignedTrains {
            guard case .onEdge(let traversal, _)? = world.train(id: train)?.position else { return XCTFail("\(train) placed") }
            if own.contains(traversal.edge) { continue }
            XCTAssertTrue(world.network.platforms(of: meinohama.id).contains { $0.edge == traversal.edge }, "\(train) at Meinohama")
            atMeinohama.append(traversal.edge)
        }
        XCTAssertEqual(Set(atMeinohama).count, 2, "two Hakozaki trains overnight at Meinohama")
        XCTAssertEqual(hakozaki.assignedTrains.count, 4)

        // Removing Kuko Line is blocked while Hakozaki Line runs on its track.
        let kukoLineID = try XCTUnwrap(world.acquisition(of: "fksubway:K")?.line)
        XCTAssertEqual(RealLineLaying.lineRunning(onTrackOf: kukoLineID, in: world)?.id, hakozaki.id)

        // Advance past morning startup (00:00 -> 07:00) to confirm both lines
        // depart cleanly with zero deadlocks (including Kuko's overnight train
        // lifted and restored at Nakasu-Kawabata).
        var played = world
        try played.advance(ticks: 7 * 60)
        let kLine = try XCTUnwrap(played.line(id: kukoLineID))
        let hLine = try XCTUnwrap(played.line(id: hakozaki.id))
        let kRan = zip(kLine.runs, kLine.runDays).filter { $0.1 != nil }.count
        let hRan = zip(hLine.runs, hLine.runDays).filter { $0.1 != nil }.count
        XCTAssertEqual(played.deadlockedTrains(), [], "no deadlock by 07:00")
        XCTAssertGreaterThan(kRan, 10, "Kuko Line should be running by 07:00")
        XCTAssertGreaterThan(hRan, 3, "Hakozaki Line should be running by 07:00")
    }
}
