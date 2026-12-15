import Foundation
import GameCore
import GameCoreC
import XCTest

/// Decision 1379 (QUAD-TRACK-PHASE2B-D9-ANDROID-PORTABLE-PURCHASE): the
/// portable quote, purchase plan and replay digest of a real line outside
/// Taiwan, which GameCoreC gives the Android app and iOS alike.
final class PortableLineAcquisitionTests: XCTestCase {
    private static let quad = "jp-kansai|jrwest:A|quad|v2|r2"
    private static let double = "jp-kansai|jrwest:A|double|v1|r1"
    private static let loop = "jp-kansai|jrwest:O|double|v1|r1"
    private static let costs = ConstructionCosts(
        track: Money(480_000), station: Money(60_000_000), train: Money(45_000_000), car: Money(12_000_000)
    )
    /// The Taiwan build catalog's keys (``rg_world_catalog_count``).
    private static let taiwanKeys: Set<String> = [
        "tymc:A", "trtc:BL", "trtc:R", "trtc:G", "trtc:BR", "trtc:Y", "ntdlrt:V", "ntalrt:K", "sanying:LB",
    ]

    /// A Kansai map at `seconds`, with `balance`.
    private func kansaiWorld(
        balance: Int64 = 5_000_000_000_000, seconds: Int64 = 10 * 3_600, rollingStockEconomics: Bool = false
    ) throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 4_194_304, height: 4_194_304),
            economy: GameEconomy(balance: Money(balance), costs: Self.costs),
            clock: GameClock(now: GameTime(seconds: seconds))
        )
        try world.setGeoAnchor(XCTUnwrap(GeoAnchor(latitude: 347_024_000, longitude: 1_354_959_000)))
        world.setRollingStockEconomics(rollingStockEconomics)
        return world
    }

    /// Every sub-pack and section the preview names.
    private var everything: PortableInstalledContent {
        let offers = PortableMapPackCatalog.kansaiPreview.offers
        return PortableInstalledContent(subPacks: offers.flatMap(\.requiredSubPacks), sections: offers.flatMap(\.requiredSections))
    }

    private var enabled: PortableMapPackCatalog {
        PortableMapPackCatalog.kansaiPreview.enablingNativePurchase(routeKey: Self.quad).enablingNativePurchase(routeKey: Self.double)
    }

    private func plan(
        _ key: String, in world: GameWorld, catalog: PortableMapPackCatalog? = nil, installed: PortableInstalledContent? = nil
    ) -> Result<PortableAcquisitionPlan, PortableAcquisitionRefusal> {
        PortableAcquisitionValidator.validate(routeKey: key, catalog: catalog ?? enabled, installed: installed ?? everything, world: world)
    }

    // MARK: - Taiwan

    func testTheTaiwanCatalogIsUntouched() throws {
        let handle = try XCTUnwrap(worldCreateTaiwanNew(0))
        defer { worldFree(handle) }
        let before = worldCatalogCount(handle)
        XCTAssertGreaterThan(before, 0)

        let catalog = PortableMapPackCatalog.kansaiPreview
        XCTAssertTrue(catalog.offers.allSatisfy { $0.regionID == .jpKansai })
        XCTAssertTrue(catalog.offers.allSatisfy { !Self.taiwanKeys.contains($0.realLineID) })
        let taiwan = try JSONDecoder().decode(SavedGame.self, from: Data(contentsOf: fixture())).world
        XCTAssertEqual(PortableWorldSnapshot(world: taiwan).regionID, .taiwan)
        XCTAssertTrue(enabled.nativePurchaseOffers(for: PortableWorldSnapshot(world: taiwan)).isEmpty)
        XCTAssertEqual(plan(Self.quad, in: taiwan), .failure(.wrongRegion(expected: .jpKansai, found: .taiwan)))
        XCTAssertEqual(worldCatalogCount(handle), before, "the portable catalog adds nothing to Taiwan's")
    }

    // MARK: - Quote

    func testAKansaiQuoteIsWhatGameCorePays() throws {
        for economics in [false, true] {
            let world = try kansaiWorld(rollingStockEconomics: economics)
            let offer = try XCTUnwrap(enabled.offer(routeKey: Self.quad))
            let quad = try plan(Self.quad, in: world).get()
            let quote = quad.quote
            XCTAssertEqual(quote.operatingRights, LineAcquisition.value(ofDailyRiders: offer.dailyRiders, tier: .metro))
            XCTAssertEqual(quote.fleetUnit, world.purchaseCost(of: offer.trainType, cars: offer.carsPerTrain))
            XCTAssertEqual(quote.fleet, Money(quote.fleetUnit.amount * Int64(offer.trains)))
            XCTAssertEqual(quote.total, quote.engineering + quote.operatingRights + quote.fleet)
            XCTAssertEqual(quote.engineering, quote.track + quote.stations)
            XCTAssertEqual(quote.laidTrackUnits, 4 * offer.routeUnits)
            XCTAssertEqual(quote.dailyFee, LineAcquisition(realLine: "jrwest:A", line: LineID(rawValue: 1), day: 0, value: .zero).dailyFee)
            XCTAssertEqual(quad.firstServiceDay, LineAcquisition.firstServiceDay(at: world.clock.now))
            XCTAssertEqual(quad.worldDigest, PortableWorldSnapshot(world: world).worldDigest)

            // Kyoto–Kobe, 75.9 km of which 20 km raised, on four tracks:
            // 13,975 lengths on the ground and 5,000 raised at 3 times.
            XCTAssertEqual(quote.surfacePricingLengths, 13_975)
            XCTAssertEqual(quote.structurePricingLengths, 5_000)
            XCTAssertEqual(quote.track, Money((5_000 * TrackStructure.elevated.costFactor + 13_975) * 480_000))

            let double = try plan(Self.double, in: world).get().quote
            XCTAssertEqual(quote.stations, Money(2 * double.stations.amount), "a four-track station has two islands")
            XCTAssertEqual(quote.operatingRights, double.operatingRights, "the same line's riders")
            XCTAssertEqual(double.laidTrackUnits * 2, quote.laidTrackUnits)
        }
    }

    /// Decision 1597 (REVIEW-L55 P3-1): a track length whose tracks fit in
    /// 64 bits but whose rounding up to whole pricing lengths would not has
    /// no quote, rather than trapping; one just below still rounds up.
    func testAQuoteNearTheLimitIsRefusedRatherThanTrapping() throws {
        let snapshot = try PortableWorldSnapshot(world: kansaiWorld())
        let loop = try XCTUnwrap(enabled.offer(routeKey: Self.loop))
        let length = ConstructionCosts.trackPricingLength
        func offer(routeUnits: Int64, structureUnits: Int64) -> PortableLineOffer {
            PortableLineOffer(
                regionID: loop.regionID, realLineID: loop.realLineID, layout: .doubleTrack, layoutVersion: loop.layoutVersion,
                mapRevision: loop.mapRevision, requiredSubPacks: loop.requiredSubPacks, requiredSections: loop.requiredSections,
                tier: loop.tier, dailyRiders: loop.dailyRiders, stations: loop.stations, routeUnits: routeUnits,
                structureUnits: structureUnits, structure: loop.structure, trainType: loop.trainType, trains: loop.trains,
                carsPerTrain: loop.carsPerTrain, timetable: loop.timetable, availability: loop.availability
            )
        }
        // Two tracks of `Int64.max / 2` is `Int64.max - 1`: the product
        // fits, adding `length - 1` to round up does not.
        let half = Int64.max / 2
        XCTAssertNil(PortableAcquisitionQuote.make(offer: offer(routeUnits: half, structureUnits: 0), snapshot: snapshot),
                     "on the ground")
        XCTAssertNil(PortableAcquisitionQuote.make(offer: offer(routeUnits: half, structureUnits: half), snapshot: snapshot),
                     "raised")

        // Lengths that still round up within 64 bits give the same counts
        // as before: one unit over a whole length is one length more.
        let small = PortableAcquisitionQuote.make(offer: offer(routeUnits: length / 2 + 1, structureUnits: 0), snapshot: snapshot)
        XCTAssertEqual(small?.surfacePricingLengths, 2, "two tracks of half a length and a unit round up to two")
        XCTAssertEqual(small?.structurePricingLengths, 0)
    }

    // MARK: - Codable and the replay digest

    func testThePlanRoundTripsWithItsReplayDigest() throws {
        let made = try plan(Self.quad, in: kansaiWorld()).get()
        // Pinned from the byte layout alone, so another platform's port
        // reaches the same bytes.
        XCTAssertEqual(made.worldDigest, "f6738a466c52c90c")
        XCTAssertEqual(made.replayDigest, "2b3622feccd56a1c")
        XCTAssertEqual(made.quote.total, Money(69_948_000_000))
        XCTAssertEqual(made.firstDaySchedule.count, 446)

        let sorted = JSONEncoder()
        sorted.outputFormatting = [.sortedKeys]
        let plain = JSONEncoder()
        plain.outputFormatting = [.prettyPrinted]
        for encoder in [sorted, plain] {
            let decoded = try JSONDecoder().decode(PortableAcquisitionPlan.self, from: encoder.encode(made))
            XCTAssertEqual(decoded, made)
            XCTAssertEqual(decoded.replayDigest, made.replayDigest)
        }
        XCTAssertEqual(try sorted.encode(made), try sorted.encode(made), "the same bytes each time")

        // A plan whose numbers were changed no longer carries its digest.
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: sorted.encode(made)) as? [String: Any])
        object["firstServiceDay"] = Int(made.firstServiceDay) + 1
        XCTAssertThrowsError(try JSONDecoder().decode(PortableAcquisitionPlan.self, from: JSONSerialization.data(withJSONObject: object)))

        // An offer's lists are kept sorted, so their order does not move a digest.
        let offer = try XCTUnwrap(enabled.offer(routeKey: Self.quad))
        let shuffled = PortableLineOffer(
            regionID: offer.regionID, realLineID: offer.realLineID, layout: offer.layout, layoutVersion: offer.layoutVersion,
            mapRevision: offer.mapRevision, requiredSubPacks: Array(offer.requiredSubPacks.reversed()),
            requiredSections: Array(offer.requiredSections.reversed()) + [offer.requiredSections[0]], tier: offer.tier,
            dailyRiders: offer.dailyRiders, stations: offer.stations, routeUnits: offer.routeUnits, structureUnits: offer.structureUnits,
            structure: offer.structure, trainType: offer.trainType, trains: offer.trains, carsPerTrain: offer.carsPerTrain,
            monthlyFee: offer.monthlyFee, timetable: offer.timetable, availability: offer.availability
        )
        XCTAssertEqual(shuffled, offer)
        let catalog = try XCTUnwrap(PortableMapPackCatalog.make(offers: [shuffled]))
        XCTAssertEqual(try plan(Self.quad, in: kansaiWorld(), catalog: catalog).get().replayDigest, made.replayDigest)

        // The catalog round-trips, and one with two offers of one key or a
        // bad offer is refused.
        XCTAssertEqual(PortableMapPackCatalog.make(offers: PortableMapPackCatalog.kansaiPreview.offers), .kansaiPreview)
        XCTAssertEqual(try JSONDecoder().decode(PortableMapPackCatalog.self, from: sorted.encode(enabled)), enabled)
        XCTAssertNil(PortableMapPackCatalog.make(offers: [offer, shuffled]))
        var catalogObject = try XCTUnwrap(JSONSerialization.jsonObject(with: sorted.encode(enabled)) as? [String: Any])
        var offers = try XCTUnwrap(catalogObject["offers"] as? [[String: Any]])
        offers[0]["requiredSubPacks"] = [String]()
        catalogObject["offers"] = offers
        XCTAssertThrowsError(try JSONDecoder().decode(PortableMapPackCatalog.self, from: JSONSerialization.data(withJSONObject: catalogObject)))
    }

    // MARK: - Refusals

    func testMissingContentIsRefusedByName() throws {
        let world = try kansaiWorld()
        let before = world
        let installed = PortableInstalledContent(
            subPacks: ["jp-kansai.base", "jp-kansai.jrwest"],
            sections: ["A31-A38", "A38-A46", "A47-A49", "A49-A54", "A54-A61", "A31-A63"]
        )
        XCTAssertEqual(
            plan(Self.quad, in: world, installed: installed),
            .failure(.missingContent(subPacks: ["jp-kansai.jrwest-a-quad"], sections: ["A46-A47", "A61-A63"]))
        )
        XCTAssertNoThrow(try plan(Self.double, in: world, installed: installed).get(), "the two-track version needs none of them")
        XCTAssertEqual(
            plan(Self.loop, in: world, catalog: enabled.enablingNativePurchase(routeKey: Self.loop), installed: installed),
            .failure(.missingContent(subPacks: [], sections: ["O01-O19"]))
        )
        XCTAssertEqual(world, before)
    }

    func testTheSameLineIsNotBoughtTwice() throws {
        let world = try kansaiWorld()
        let fresh = PortableWorldSnapshot(world: world)
        let owning = PortableWorldSnapshot(
            regionID: fresh.regionID, nowSeconds: fresh.nowSeconds, balance: fresh.balance, unlimitedFunds: fresh.unlimitedFunds,
            costs: fresh.costs, rollingStockEconomics: fresh.rollingStockEconomics, ownedRealLines: ["jrwest:A"]
        )
        for key in [Self.quad, Self.double] {
            XCTAssertEqual(
                PortableAcquisitionValidator.validate(routeKey: key, catalog: enabled, installed: everything, snapshot: owning),
                .failure(.alreadyOwned(realLineID: "jrwest:A")), "bought in one layout, not again in another"
            )
        }

        // A save's own purchase is found from the world.
        let taiwan = try JSONDecoder().decode(SavedGame.self, from: Data(contentsOf: fixture())).world
        let before = taiwan
        XCTAssertNotNil(taiwan.acquisition(of: "tymc:A"))
        let airport = try XCTUnwrap(enabled.offer(routeKey: Self.loop))
        let offer = PortableLineOffer(
            regionID: .taiwan, realLineID: "tymc:A", layout: .doubleTrack, layoutVersion: 1, mapRevision: 1,
            requiredSubPacks: ["taiwan.base"], requiredSections: ["A01-A21"], tier: .metro, dailyRiders: 80_000, stations: 21,
            routeUnits: airport.routeUnits, structureUnits: 0, structure: .elevated, trainType: .b, trains: 4, carsPerTrain: 4,
            timetable: airport.timetable, availability: PortableAvailability(displaysOwnedSave: true, nativePurchase: true)
        )
        let catalog = try XCTUnwrap(PortableMapPackCatalog.make(offers: [offer]))
        XCTAssertEqual(
            PortableAcquisitionValidator.validate(
                routeKey: offer.routeKey, catalog: catalog,
                installed: PortableInstalledContent(subPacks: ["taiwan.base"], sections: ["A01-A21"]), world: taiwan
            ),
            .failure(.alreadyOwned(realLineID: "tymc:A"))
        )
        XCTAssertEqual(taiwan, before)
    }

    func testRefusalsLeaveTheWorldAsItWas() throws {
        let poor = try kansaiWorld(balance: 1_000)
        let before = poor
        let total = try plan(Self.quad, in: kansaiWorld()).get().quote.total
        XCTAssertEqual(plan(Self.quad, in: poor), .failure(.insufficientFunds(required: total, available: Money(1_000))))
        XCTAssertEqual(plan("jp-kansai|jrwest:A|quad|v3|r2", in: poor), .failure(.unknownOffer(routeKey: "jp-kansai|jrwest:A|quad|v3|r2")))
        XCTAssertEqual(
            plan(Self.quad, in: poor, catalog: .kansaiPreview),
            .failure(.versionNotEnabled(routeKey: Self.quad)), "no built-in version is sold natively yet"
        )
        XCTAssertEqual(poor, before)

        var unlimited = poor
        unlimited.setUnlimitedFunds(true)
        XCTAssertNoThrow(try plan(Self.quad, in: unlimited).get())
    }

    // MARK: - Shown and sold

    func testShowingABoughtLineIsNotSellingIt() throws {
        let fresh = try PortableWorldSnapshot(world: kansaiWorld())
        let owning = PortableWorldSnapshot(
            regionID: fresh.regionID, nowSeconds: fresh.nowSeconds, balance: fresh.balance, unlimitedFunds: fresh.unlimitedFunds,
            costs: fresh.costs, rollingStockEconomics: fresh.rollingStockEconomics, ownedRealLines: ["jrwest:A"]
        )
        let preview = PortableMapPackCatalog.kansaiPreview
        XCTAssertTrue(preview.offers.allSatisfy { $0.availability.displaysOwnedSave && !$0.availability.nativePurchase })
        XCTAssertEqual(preview.ownedDisplayOffers(for: owning).map(\.routeKey), [Self.double, Self.quad])
        XCTAssertTrue(preview.nativePurchaseOffers(for: owning).isEmpty)
        XCTAssertTrue(preview.ownedDisplayOffers(for: fresh).isEmpty)
        XCTAssertTrue(preview.nativePurchaseOffers(for: fresh).isEmpty, "shown is not sold")

        let quadOnly = preview.enablingNativePurchase(routeKey: Self.quad)
        XCTAssertEqual(quadOnly.nativePurchaseOffers(for: fresh).map(\.routeKey), [Self.quad])
        XCTAssertTrue(quadOnly.nativePurchaseOffers(for: owning).isEmpty, "a line bought is shown, not sold again")
        XCTAssertEqual(
            PortableAcquisitionValidator.validate(routeKey: Self.double, catalog: quadOnly, installed: everything, snapshot: fresh),
            .failure(.versionNotEnabled(routeKey: Self.double))
        )
        XCTAssertEqual(quadOnly.enablingNativePurchase(routeKey: "nothing"), quadOnly)
    }

    // MARK: - Two builds, one answer

    func testTwoIndependentBuildsReachTheSamePlan() throws {
        let world = try kansaiWorld()
        let first = try plan(Self.quad, in: world).get()
        // Built again another way: its time in minutes, its settings in
        // another order; and the first read back from its save.
        var other = try GameWorld(
            bounds: WorldBounds(width: 4_194_304, height: 4_194_304),
            economy: GameEconomy(balance: Money(5_000_000_000_000), costs: Self.costs),
            clock: GameClock(now: GameTime(minutes: 600))
        )
        other.setRollingStockEconomics(true)
        try other.setGeoAnchor(XCTUnwrap(GeoAnchor(latitude: 347_024_000, longitude: 1_354_959_000)))
        other.setRollingStockEconomics(false)
        let reloaded = try JSONDecoder().decode(SavedGame.self, from: JSONEncoder().encode(SavedGame(world: world))).world
        XCTAssertEqual(try plan(Self.quad, in: reloaded).get(), first)
        let second = try PortableAcquisitionValidator.validate(
            routeKey: Self.quad,
            catalog: XCTUnwrap(PortableMapPackCatalog.make(offers: Array(enabled.offers.reversed()))),
            installed: PortableInstalledContent(
                subPacks: Array(everything.subPacks.reversed()), sections: Array(everything.sections.reversed())
            ),
            world: other
        ).get()
        XCTAssertEqual(second.worldDigest, first.worldDigest)
        XCTAssertEqual(second.routeKey, first.routeKey)
        XCTAssertEqual(second.firstDaySchedule, first.firstDaySchedule)
        XCTAssertEqual(second.replayDigest, first.replayDigest)
        XCTAssertEqual(second, first)

        // Bought at 10:00 it runs from the next day's 05:00; at 03:00, that day's.
        XCTAssertEqual(first.boughtDay, 0)
        XCTAssertEqual(first.firstServiceDay, 1)
        XCTAssertEqual(first.firstDaySchedule.first, PortableDeparture(direction: .down, departs: 86_400 + 18_000, arrives: 86_400 + 22_500))
        XCTAssertEqual(first.firstDaySchedule.last?.departs, 86_400 + 84_600)
        let early = try plan(Self.quad, in: kansaiWorld(seconds: 3 * 3_600)).get()
        XCTAssertEqual(early.firstServiceDay, 0)
        XCTAssertEqual(early.firstDaySchedule.first?.departs, 18_000)
        XCTAssertNotEqual(early.replayDigest, first.replayDigest)
    }

    private func fixture() -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("SaveFixtures/v107-terminal-platform-wait.json")
    }
}
