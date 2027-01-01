import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 649: the lines for sale nearest the land owned first, and
/// those the land does not reach greyed out with how far they are.
@MainActor
final class RealLineListingTests: XCTestCase {
    // MARK: - Shared immutable data, parallel bundle offers, and teardown (decision 2538)

    private enum City: Hashable, Sendable {
        case kaohsiung
        case taipei

        var coordinates: (latitude: Double, longitude: Double) {
            switch self {
            case .kaohsiung: (22.6273, 120.3014)
            case .taipei: (25.047882, 121.517219)
            }
        }
    }

    private struct OfferKey: Hashable, Sendable {
        let city: City
        let bundleID: String
    }

    private static var cachedData: RealWorldData?
    private static var blankSessions: [City: GameSession] = [:]
    private static var checkedSessions: [City: GameSession] = [:]
    private static var singleLineProblems: [City: [String: String?]] = [:]
    private static let offers = TestBuildPool<OfferKey, String?>()

    override class func tearDown() {
        MainActor.assumeIsolated {
            offers.end()
            singleLineProblems = [:]
            checkedSessions = [:]
            blankSessions = [:]
            cachedData = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func realWorldData() -> RealWorldData {
        if let cachedData { return cachedData }
        let loaded = RealWorldData.load(pack: HongKongRailwaysTests.pack, file: RealWorldDataLoadTests.file)
        cachedData = loaded
        return loaded
    }

    private func game(for city: City) throws -> GameSession {
        if let blank = Self.blankSessions[city] {
            XCTAssertNotNil(blank.world.mapExpansion, "bought tile by tile")
            return blank.copy().kept()
        }
        let coords = city.coordinates
        let data = Self.realWorldData()
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: coords.latitude, longitudeDegrees: coords.longitude))
        let world = GameLauncher.newWorld(at: anchor, options: NewGameOptions(), data: GameLauncher.NewWorldData(
            population: data.population, places: data.places, water: data.water, coverage: data.coverage, heights: data.heights
        ))
        XCTAssertNotNil(world.mapExpansion, "bought tile by tile")
        let session = GameSession(world: world, language: .traditionalChinese)
        session.population = data.population
        session.places = data.places
        session.water = data.water
        session.heights = data.heights
        session.coverage = data.coverage
        session.railways = data.railways
        _ = session.realRailwayTraces
        _ = session.buyableRealLines
        let kept = session.kept()
        Self.blankSessions[city] = kept
        return kept.copy().kept()
    }

    private func checkedSession(for city: City) async throws -> GameSession {
        if let existing = Self.checkedSessions[city] {
            existing.refreshRealLineAvailability()
            await existing.realLineAvailabilityChecked()
            return existing
        }
        let session = try game(for: city)
        session.refreshRealLineAvailability()
        await session.realLineAvailabilityChecked()
        let kept = session.kept()
        Self.checkedSessions[city] = kept
        return kept
    }

    func testKaohsiungListsItsRedLineFirstAndBuyable() async throws {
        let session = try game(for: .kaohsiung)
        let listings = session.realLineListings
        XCTAssertGreaterThan(listings.count, 3)
        XCTAssertEqual(listings.map(\.metres), listings.map(\.metres).sorted(), "nearest first")
        let first = try XCTUnwrap(listings.first)
        XCTAssertEqual(first.line.network, "KR", "the Kaohsiung Metro Red Line, \(listings.prefix(3).map(\.line.id))")
        XCTAssertEqual(listings.prefix(4).map(\.line.id), ["krtc:KR", "krtc:KO", "tra:屏東線", "krtc:C"], "all three Kaohsiung metro lines and Pingtung Line nearest")
        XCTAssertTrue(listings.contains { $0.line.system == "tra_sched" })
        session.refreshRealLineAvailability()
        await session.realLineAvailabilityChecked()
        Self.checkedSessions[.kaohsiung] = session.kept()
        let after = session.realLineListings
        XCTAssertNil(after.first?.note, "buyable from the land owned")
        let far = try XCTUnwrap(after.last)
        XCTAssertNotNil(far.note, far.line.id)
        XCTAssertTrue(far.note?.text(in: .traditionalChinese).contains("公里") ?? false)
        XCTAssertTrue(far.note?.text(in: .english).contains("km") ?? false)
    }

    func testTaipeiGreysOutTheLinesItsLandDoesNotReach() async throws {
        let session = try await checkedSession(for: .taipei)
        let sorted = session.realLineListings
        XCTAssertEqual(sorted.map(\.metres), sorted.map(\.metres).sorted())
        session.refreshRealLineAvailability()
        await session.realLineAvailabilityChecked()
        let listings = session.realLineListings
        let jiji = try XCTUnwrap(listings.first { $0.line.network == "JIJI" })
        XCTAssertFalse(jiji.isBuyable)
        // The same answer as the purchase card's.
        XCTAssertEqual(session.realLineOffer(for: jiji.line).problem, GameSession.landProblem(in: .traditionalChinese))
        for listing in listings.filter(\.isBuyable).prefix(1) {
            let problem: String?
            if let cached = Self.singleLineProblems[.taipei]?[listing.line.id] {
                problem = cached
            } else {
                problem = session.realLineOffer(for: listing.line).problem
            }
            XCTAssertNotEqual(problem, GameSession.landProblem(in: .traditionalChinese), listing.line.id)
        }
        XCTAssertLessThan(try XCTUnwrap(listings.firstIndex { $0.isBuyable } ?? 0), try XCTUnwrap(listings.firstIndex { !$0.isBuyable }),
                          "the buyable ones come first here")
    }

    /// Review L14-5: with the panel open, the map expanded is checked again
    /// at once, not only when the panel is opened again; with it closed,
    /// nothing is worked out.
    func testTheListShowingIsCheckedAgainWhenTheLandGrows() async throws {
        let session = try game(for: .kaohsiung)
        session.showRealLineList(true)
        await session.realLineAvailabilityChecked()
        let checked = try XCTUnwrap(session.realLineAvailabilityKey)
        let owned = try XCTUnwrap(session.world.mapExpansion?.owned)
        let tile = try XCTUnwrap(session.world.mapTilesForSale().sorted().first)
        XCTAssertTrue(session.perform { (world: inout GameWorld) throws(GameError) -> String in
            world.setUnlimitedFunds(true)
            try world.buyMapTile(tile, passingMilestone: true)
            return ""
        })
        XCTAssertEqual(session.world.mapExpansion?.owned.count, owned.count + 1)
        XCTAssertNotEqual(session.realLineAvailabilityKey, checked, "checked again on the land bought")
        XCTAssertEqual(session.realLineCheckedLand, session.world.mapExpansion?.owned)
        await session.realLineAvailabilityChecked()
        XCTAssertNil(session.realLineAvailabilityTask)

        // Closed, a tile bought is checked only once the panel opens.
        session.showRealLineList(false)
        let closed = session.realLineAvailabilityKey
        let next = try XCTUnwrap(session.world.mapTilesForSale().sorted().first)
        XCTAssertTrue(session.perform { (world: inout GameWorld) throws(GameError) -> String in
            world.setUnlimitedFunds(true)
            try world.buyMapTile(next, passingMilestone: true)
            return ""
        })
        XCTAssertEqual(session.realLineAvailabilityKey, closed)
        session.showRealLineList(true)
        XCTAssertNotEqual(session.realLineAvailabilityKey, closed)
        await session.realLineAvailabilityChecked()
        _ = session.kept()
    }

    /// Review L14-4: the list's land check stops before the tiles the track
    /// reaches between its samples (32 m apart) are added; each of those
    /// touches a tile the check already has, so the purchase never refuses
    /// a line the list offers for its land. Every buyable line in the list
    /// round Kaohsiung and Taipei, bought in full.
    func testNoLineTheListOffersIsRefusedForItsLand() async throws {
        let cities: [City] = [.kaohsiung, .taipei]
        var sessions: [(city: City, session: GameSession)] = []
        for city in cities {
            if let existing = Self.checkedSessions[city] {
                existing.refreshRealLineAvailability()
                sessions.append((city, existing))
            } else {
                let session = try game(for: city)
                session.refreshRealLineAvailability()
                sessions.append((city, session))
            }
        }
        for entry in sessions {
            await entry.session.realLineAvailabilityChecked()
            Self.checkedSessions[entry.city] = entry.session.kept()
        }

        var cityBuyables: [(city: City, laying: RealLineLaying, buyable: [RealLineListing])] = []
        var work: [(key: OfferKey, laying: RealLineLaying, bundle: RealLineBundle, weight: Int)] = []
        for (city, session) in sessions {
            let buyable = session.realLineListings.filter(\.isBuyable)
            XCTAssertFalse(buyable.isEmpty)
            let laying = session.realLineLaying
            cityBuyables.append((city, laying, buyable))
            for listing in buyable {
                let bundle = listing.bundle
                let stopWeight = bundle.lines.reduce(0) { $0 + $1.stops.count }
                let thsrBoost = bundle.lines.contains { $0.id == RealBranchLine.taiwanHighSpeedRail } ? 1_000 : 0
                let traBoost = bundle.lines.contains { $0.id.hasPrefix("tra:") } ? 200 : 0
                let weight = thsrBoost + traBoost + bundle.lines.count * 20 + stopWeight
                work.append((OfferKey(city: city, bundleID: bundle.id), laying, bundle, weight))
            }
        }

        // Longest-processing-time first so heavy national lines run alongside shorter urban bundles.
        for item in work.sorted(by: { ($0.weight, $0.key.bundleID) > ($1.weight, $1.key.bundleID) }) {
            let laying = item.laying
            let bundle = item.bundle
            Self.offers.start(item.key) { isCancelled in
                if isCancelled() { throw CancellationError() }
                return laying.offer(for: bundle).problem
            }
        }

        let landProblem = GameSession.landProblem(in: .traditionalChinese)
        // Decision 862: lines that share a station are one row, bought
        // from the land that reaches any of them.
        for entry in cityBuyables {
            for listing in entry.buyable {
                let key = OfferKey(city: entry.city, bundleID: listing.bundle.id)
                let problem = try Self.offers.take(key)
                if listing.bundle.lines.count == 1 {
                    Self.singleLineProblems[entry.city, default: [:]][listing.line.id] = problem
                }
                XCTAssertNotEqual(problem, landProblem, listing.bundle.id)
            }
        }
    }

    /// Decision 1403: the Airport Express's row (alone or sold with the
    /// Tung Chung Line) says in all three languages that it shares the
    /// Tung Chung Line's track west of Tsing Yi under signalling rules;
    /// the Tung Chung Line's and the Island Line's rows by themselves, and
    /// a Taiwan line's, say nothing of it.
    func testOnlyTheAirportExpressRowCarriesTheSharedTrackNote() throws {
        let ael = RealBranchLine(network: "AEL", english: "Airport Express", chinese: "機場快綫",
                                 stops: ["香港", "九龍", "青衣", "機場", "博覽館"], system: "hkmtr")
        let tcl = RealBranchLine(network: "TCL", english: "Tung Chung Line", chinese: "東涌綫",
                                 stops: ["香港", "九龍", "奧運", "南昌", "荔景", "青衣", "欣澳", "東涌"], system: "hkmtr")
        let isl = RealBranchLine(network: "ISL", english: "Island Line", chinese: "港島綫",
                                 stops: ["堅尼地城", "香港大學", "西營盤", "上環", "中環", "金鐘", "柴灣"], system: "hkmtr")
        let pingxi = RealBranchLine(network: "PINGXI", english: "Pingxi Line", chinese: "平溪線", stops: ["瑞芳", "十分", "菁桐"])
        func row(_ lines: [RealBranchLine]) -> RealLineListing {
            RealLineListing(bundle: RealLineBundle(lines), metres: 1_200, note: nil)
        }

        for listing in [row([ael]), row([tcl, ael])] {
            let chinese = try XCTUnwrap(listing.sharedTrackNote(in: .traditionalChinese), listing.bundle.id)
            let english = try XCTUnwrap(listing.sharedTrackNote(in: .english), listing.bundle.id)
            let japanese = try XCTUnwrap(listing.sharedTrackNote(in: .japanese), listing.bundle.id)
            XCTAssertEqual(chinese, "號誌規則下青衣以西與東涌綫共軌")
            XCTAssertEqual(english, "Shares tracks with the Tung Chung Line west of Tsing Yi under signalling rules")
            XCTAssertEqual(japanese, "信号ルールでは青衣より西で東涌線と線路を共用")
            XCTAssertEqual(Set([chinese, english, japanese]).count, 3, "three languages, none falling back to English")
            // Its own line, not the card's longer note or the bundle's.
            XCTAssertNotEqual(chinese, listing.bundle.corridorNoteText(blockSections: true, in: .traditionalChinese))
            XCTAssertNotEqual(chinese, listing.bundle.corridorNoteText(blockSections: false, in: .traditionalChinese))
            XCTAssertNotEqual(chinese, listing.bundle.togetherText(in: .traditionalChinese))
            XCTAssertEqual(listing.sharedTrackNote(in: .english), listing.bundle.sharedTrackNote(in: .english))
            XCTAssertTrue(listing.isBuyable)
        }
        // Said whether or not the land reaches it, beside the land note.
        let far = RealLineListing(bundle: RealLineBundle([ael]), metres: 40_000, note: RealLineLandNote(metres: 40_000))
        XCTAssertFalse(far.isBuyable)
        XCTAssertEqual(far.sharedTrackNote(in: .traditionalChinese), "號誌規則下青衣以西與東涌綫共軌")

        for listing in [row([tcl]), row([isl]), row([pingxi]), row([tcl, isl])] {
            for language in [DisplayLanguage.traditionalChinese, .english, .japanese] {
                XCTAssertNil(listing.sharedTrackNote(in: language), "\(listing.bundle.id) \(language)")
            }
        }
    }
}
