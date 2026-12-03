import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// REVIEW-L42 P3-1 (KS-OLD-SAVE-SOUTH): a game begun on Japan's map before
/// decision 1070 moved its south edge to Cape Sata stays on its own map
/// (decision 1070 §1: old saves are not moved), whose south edge is at
/// 32.09° N, between Shin-Minamata and Izumi. Decision 1082 sold the Kyushu
/// Shinkansen as one line of twelve stations to Kagoshima-Chuo, which such a
/// map holds only part of, and retired Kumamoto to Shin-Minamata (`KS2`,
/// decision 1030): an old game could buy none of it, and one that had
/// Hakata–Kumamoto could not buy the rest. On such a map the line is sold
/// as it was before decision 1082: Hakata to Kumamoto with its yard past
/// Kumamoto, and Kumamoto to Shin-Minamata with the Tomiai depot, together;
/// a game that has Hakata–Kumamoto is sold the rest by itself.
@MainActor
final class KyushuShinkansenOldMapTests: XCTestCase {
    static let south = "kyushushinkansen:KS2"
    static let northStops = ["博多", "新鳥栖", "久留米", "筑後船小屋", "新大牟田", "新玉名", "熊本"]
    static let southStops = ["熊本", "新八代", "新水俁"]

    /// A game on the four prefectures' map (decision 997's extent, Japan's
    /// map from 2026-11-27 to decision 1070), as a save of then loads: its
    /// world over that extent and round its middle, the whole map open.
    /// It is the third of the older layouts (decision 1115 added the five
    /// prefectures' after it).
    static func oldFukuoka(balance: Money = RelayKamomeTests.everyLine) throws -> GameSession {
        let ground = try FukuokaRailwaysTests.ground()
        let four = ground.layout.older[2]
        XCTAssertEqual(four, MapPack.Layout(extent: MapPack.Extent(north: 34.03, south: 32.09, west: 129.34, east: 131.33), earlier: []))
        var world = GameWorld.newGame(anchor: four.anchor, bounds: four.bounds, balance: balance, land: [])
        world.setLandOnDemand()
        world.setFarDemand(true)
        try world.openWholeMap()
        try world.mapGround()
        XCTAssertEqual(ground.layout.layout(holding: world), four)
        XCTAssertNil(ground.grown(world), "an old game stays on its own map")
        let session = GameSession(world: world, language: .traditionalChinese)
        session.railways = try FukuokaRailwaysTests.railways()
        session.population = ground.population
        session.water = ground.water
        session.heights = ground.heights
        return session
    }

    /// The old map holds the line only as far as Shin-Minamata: the
    /// twelve-station line is not wholly on it.
    func testTheOldMapEndsBeforeIzumi() throws {
        let session = try Self.oldFukuoka()
        let railways = try FukuokaRailwaysTests.railways()
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        func onTheMap(_ name: String) -> Bool {
            RealLineLaying.realPoint(of: name, system: "kyushushinkansen", railways: railways, frame: frame)
                .map { session.world.bounds.contains($0.plan) } ?? false
        }
        XCTAssertTrue(onTheMap("新水俁"))
        XCTAssertFalse(onTheMap("出水"))
        XCTAssertFalse(onTheMap("鹿兒島中央"))
    }

    /// An old game that bought neither is sold the two as before decision
    /// 1082, together, Hakata–Kumamoto first; and a whole day with every
    /// run of both sent and no train in a deadlock.
    func testAnOldGameBuysTheLineAsFarAsShinMinamata() throws {
        let session = try Self.oldFukuoka()
        let listing = try XCTUnwrap(
            session.realLineListings.first { $0.bundle.lines.contains { $0.id == KyushuShinkansenTests.id } },
            "the Kyushu Shinkansen is on sale on the old map"
        )
        XCTAssertEqual(listing.bundle.lines.map(\.id), [KyushuShinkansenTests.id, Self.south])
        XCTAssertEqual(listing.bundle.lines.map(\.stops), [Self.northStops, Self.southStops])
        XCTAssertTrue(listing.isBuyable)
        let offer = session.realLineBundleOffer(for: listing.bundle)
        XCTAssertNil(offer.problem)
        let acquisitions = try XCTUnwrap(offer.acquisitions)
        XCTAssertEqual(acquisitions.map(\.realLine), [KyushuShinkansenTests.id, Self.south])
        XCTAssertEqual(acquisitions[0].depot?.name, "熊本車輛基地")
        XCTAssertEqual(acquisitions[1].depot?.name, "熊本綜合車輛所")
        XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")
        XCTAssertTrue(session.buyableRealLines.allSatisfy { $0.system != "kyushushinkansen" || $0.network == "NK" }, "nothing more of it on sale")
        try Self.checkTheLines(in: session.world)
        try Self.playTheDay(session.world)
    }

    /// An old game that has Hakata–Kumamoto (as one bought before decision
    /// 1030, or before Shin-Minamata was on its map) keeps it as it is and
    /// is sold Kumamoto to Shin-Minamata by itself, sharing its Kumamoto.
    func testAnOldGameWithHakataKumamotoIsSoldTheRest() throws {
        let session = try Self.oldFukuoka()
        let first = try XCTUnwrap(session.buyableRealLines.first { $0.id == KyushuShinkansenTests.id })
        XCTAssertEqual(first.stops, Self.northStops)
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: first)), session.message?.text ?? "")
        let before = session.world
        let kumamoto = try XCTUnwrap(before.stations.first { $0.name == "熊本" && !before.network.platforms(of: $0.id).isEmpty })
        let tracks = before.network.platforms(of: kumamoto.id).map(\.edge)

        let listing = try XCTUnwrap(
            session.realLineListings.first { $0.bundle.lines.contains { $0.id == Self.south } },
            "Kumamoto to Shin-Minamata on sale beside the Hakata–Kumamoto bought"
        )
        XCTAssertEqual(listing.bundle.lines.map(\.id), [Self.south], "the rest of the group, by itself")
        let offer = session.realLineBundleOffer(for: listing.bundle)
        XCTAssertNil(offer.problem)
        XCTAssertTrue(session.acquireRealLines(offer), session.message?.text ?? "")

        let world = session.world
        let south = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: Self.south)?.line)))
        XCTAssertTrue(south.stops.contains(kumamoto.id), "Kumamoto shared")
        XCTAssertTrue(Set(world.network.platforms(of: kumamoto.id).map(\.edge)).isSuperset(of: tracks), "Hakata–Kumamoto's platforms kept")
        let north = try XCTUnwrap(world.line(id: try XCTUnwrap(world.acquisition(of: KyushuShinkansenTests.id)?.line)))
        XCTAssertEqual(north, try XCTUnwrap(before.line(id: north.id)), "Hakata–Kumamoto unchanged")
        try Self.checkTheLines(in: world)
        try Self.playTheDay(world)
    }

    /// On today's map neither the old Hakata–Kumamoto nor Kumamoto to
    /// Shin-Minamata is sold: the whole line is.
    func testTodaysMapSellsTheWholeLineOnly() throws {
        let session = try FukuokaRailwaysTests.fukuoka(balance: RelayKamomeTests.everyLine)
        let lines = session.buyableRealLines.filter { $0.system == "kyushushinkansen" && $0.network != "NK" }
        XCTAssertEqual(lines.map(\.id), [KyushuShinkansenTests.id])
        XCTAssertEqual(lines.first?.stops.count, 12)
        XCTAssertEqual(lines.first?.stops.last, "鹿兒島中央")
    }

    /// The two lines as bought on the old map: high-speed, on Shinkansen
    /// track, their stations on the viaduct, Hakata–Kumamoto's eight sets
    /// in its yard past Kumamoto and the line south's three at Tomiai.
    static func checkTheLines(in world: GameWorld) throws {
        for (id, stops, sets, depot) in [
            (KyushuShinkansenTests.id, northStops, 8, "熊本車輛基地"), (south, southStops, 3, "熊本綜合車輛所"),
        ] {
            let bought = try XCTUnwrap(world.acquisition(of: id))
            let line = try XCTUnwrap(world.line(id: try XCTUnwrap(bought.line)))
            XCTAssertTrue(line.isHighSpeed, id)
            XCTAssertEqual(Set(line.stops.compactMap { world.station(id: $0)?.name }), Set(stops), id)
            XCTAssertEqual(line.trains.count, sets, id)
            XCTAssertEqual(line.depots.compactMap { world.station(id: $0)?.name }, [depot], id)
            let track = Set(try XCTUnwrap(bought.track))
            XCTAssertEqual(Set(world.network.edges.filter { track.contains($0.id) }.map(\.gauge)), [.shinkansen], id)
        }
    }

    /// A whole day: every run of both lines sent, no minute with a train
    /// in a deadlock.
    static func playTheDay(_ world: GameWorld) throws {
        var played = world
        var stuck = 0
        for _ in 0..<(24 * 60) {
            try played.advance(ticks: 1)
            if !played.deadlockedTrains().isEmpty { stuck += 1 }
        }
        XCTAssertEqual(stuck, 0, "minutes of the day with a deadlock")
        for (id, runs) in [(KyushuShinkansenTests.id, 86), (south, 42)] {
            let line = try XCTUnwrap(played.line(id: try XCTUnwrap(played.acquisition(of: id)?.line)))
            XCTAssertEqual(zip(line.runs, line.runDays).filter { $0.1 != nil }.count, runs, "\(id): every run of the day sent")
        }
    }
}
