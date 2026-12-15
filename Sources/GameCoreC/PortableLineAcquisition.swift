import GameCore

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

// Decision 1379 (QUAD-TRACK-PHASE2B-D9-ANDROID-PORTABLE-PURCHASE): what an
// app that is not written in Swift needs before it can buy a real line
// outside Taiwan itself: which lines a map pack sells (by region, real
// line, track layout and map revision, with the sub-packs and sections
// the purchase lays on), what one costs, the purchase plan with its first
// day's timetable, and a replay digest both platforms reach byte for byte
// from the same inputs.
//
// Kept apart from the Taiwan build catalog (``rg_world_catalog_count``),
// which it does not read or change. Showing a line a save already bought
// and buying one here are two separate abilities
// (``PortableAvailability``): the first needs only the save, the second a
// version the catalog enables for native purchase. No built-in offer is
// enabled yet; laying the line is the purchase's own later step, so
// nothing here changes a world.
//
// Only GameCore and FoundationEssentials (decision 1117): no
// GamePresentation, no ICU. Every amount is whole numbers; every digest is
// FNV-1a 64-bit over a fixed byte layout, never over JSON, so key order
// and encoder settings do not move it.

// MARK: - Offers

/// How many main tracks a line sold lays.
public enum PortableTrackLayout: String, Hashable, Codable, CaseIterable, Sendable {
    /// Two main tracks, the layout every line sold so far has.
    case doubleTrack = "double"
    /// Four main tracks (decision 1307), as JR West's Kyoto and Kobe Lines.
    case quadTrack = "quad"

    /// Its main tracks.
    public var trackCount: Int64 {
        switch self {
        case .doubleTrack: 2
        case .quadTrack: 4
        }
    }
}

/// What the part of a line not on the ground is built as, priced at its
/// ``TrackStructure/costFactor``.
public enum PortableStructureKind: String, Hashable, Codable, CaseIterable, Sendable {
    case elevated, bridge, tunnel

    public var structure: TrackStructure {
        switch self {
        case .elevated: .elevated
        case .bridge: .bridge
        case .tunnel: .tunnel
        }
    }
}

/// What a client may do with an offer: show a line a save already bought,
/// and buy it anew itself. Never read one from the other.
public struct PortableAvailability: Hashable, Codable, Sendable {
    /// Whether a save that bought the line shows it.
    public var displaysOwnedSave: Bool
    /// Whether the client may buy it itself.
    public var nativePurchase: Bool

    public init(displaysOwnedSave: Bool, nativePurchase: Bool) {
        self.displaysOwnedSave = displaysOwnedSave
        self.nativePurchase = nativePurchase
    }
}

/// A line's first day of service, the same each way: a train leaves each
/// end every ``headway`` seconds from ``firstDeparture`` to
/// ``lastDeparture`` (seconds of the day) and takes ``runSeconds``.
public struct PortableTimetablePattern: Hashable, Codable, Sendable {
    public let firstDeparture: Int64
    public let lastDeparture: Int64
    public let headway: Int64
    public let runSeconds: Int64

    public init(firstDeparture: Int64, lastDeparture: Int64, headway: Int64, runSeconds: Int64) {
        self.firstDeparture = firstDeparture
        self.lastDeparture = lastDeparture
        self.headway = headway
        self.runSeconds = runSeconds
    }

    /// No train before ``LineAcquisition/sameDayCutoff`` (a line bought
    /// before it runs that day), none after the day, at least a minute
    /// apart.
    var isValid: Bool {
        firstDeparture >= LineAcquisition.sameDayCutoff && firstDeparture <= lastDeparture
            && lastDeparture < GameTime.secondsPerDay && (60...GameTime.secondsPerDay).contains(headway)
            && runSeconds > 0 && runSeconds < GameTime.secondsPerDay
    }
}

/// A real line a map pack sells, in one layout and map revision.
public struct PortableLineOffer: Hashable, Codable, Sendable {
    public let regionID: RegionID
    /// The name GameCore records it by (``LineAcquisition/realLine``).
    public let realLineID: String
    public let layout: PortableTrackLayout
    public let layoutVersion: Int
    public let mapRevision: Int
    /// The sub-packs it is laid from, sorted, each once.
    public let requiredSubPacks: [String]
    /// The sections of the line it lays, sorted, each once.
    public let requiredSections: [String]
    public let tier: LineAcquisition.Tier
    /// Its stations' real riders a day, which its operating rights cost
    /// (``LineAcquisition/value(ofDailyRiders:tier:)``).
    public let dailyRiders: Int64
    public let stations: Int
    /// The length of its centre line, in world units (1/64 m).
    public let routeUnits: Int64
    /// How much of ``routeUnits`` is not on the ground.
    public let structureUnits: Int64
    public let structure: PortableStructureKind
    public let trainType: TrainType
    public let trains: Int
    public let carsPerTrain: Int
    public let monthlyFee: Money
    public let timetable: PortableTimetablePattern
    public let availability: PortableAvailability

    private enum CodingKeys: String, CodingKey {
        case regionID, realLineID, layout, layoutVersion, mapRevision, requiredSubPacks, requiredSections, tier, dailyRiders
        case stations, routeUnits, structureUnits, structure, trainType, trains, carsPerTrain, monthlyFee, timetable, availability
    }

    public init(
        regionID: RegionID, realLineID: String, layout: PortableTrackLayout, layoutVersion: Int, mapRevision: Int,
        requiredSubPacks: [String], requiredSections: [String], tier: LineAcquisition.Tier, dailyRiders: Int64, stations: Int,
        routeUnits: Int64, structureUnits: Int64, structure: PortableStructureKind, trainType: TrainType, trains: Int,
        carsPerTrain: Int, monthlyFee: Money = .zero, timetable: PortableTimetablePattern, availability: PortableAvailability
    ) {
        self.regionID = regionID
        self.realLineID = realLineID
        self.layout = layout
        self.layoutVersion = layoutVersion
        self.mapRevision = mapRevision
        self.requiredSubPacks = Array(Set(requiredSubPacks)).sorted()
        self.requiredSections = Array(Set(requiredSections)).sorted()
        self.tier = tier
        self.dailyRiders = dailyRiders
        self.stations = stations
        self.routeUnits = routeUnits
        self.structureUnits = structureUnits
        self.structure = structure
        self.trainType = trainType
        self.trains = trains
        self.carsPerTrain = carsPerTrain
        self.monthlyFee = monthlyFee
        self.timetable = timetable
        self.availability = availability
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            regionID: container.decode(RegionID.self, forKey: .regionID),
            realLineID: container.decode(String.self, forKey: .realLineID),
            layout: container.decode(PortableTrackLayout.self, forKey: .layout),
            layoutVersion: container.decode(Int.self, forKey: .layoutVersion),
            mapRevision: container.decode(Int.self, forKey: .mapRevision),
            requiredSubPacks: container.decode([String].self, forKey: .requiredSubPacks),
            requiredSections: container.decode([String].self, forKey: .requiredSections),
            tier: container.decode(LineAcquisition.Tier.self, forKey: .tier),
            dailyRiders: container.decode(Int64.self, forKey: .dailyRiders),
            stations: container.decode(Int.self, forKey: .stations),
            routeUnits: container.decode(Int64.self, forKey: .routeUnits),
            structureUnits: container.decode(Int64.self, forKey: .structureUnits),
            structure: container.decode(PortableStructureKind.self, forKey: .structure),
            trainType: container.decode(TrainType.self, forKey: .trainType),
            trains: container.decode(Int.self, forKey: .trains),
            carsPerTrain: container.decode(Int.self, forKey: .carsPerTrain),
            monthlyFee: container.decode(Money.self, forKey: .monthlyFee),
            timetable: container.decode(PortableTimetablePattern.self, forKey: .timetable),
            availability: container.decode(PortableAvailability.self, forKey: .availability)
        )
        guard isValid else {
            throw DecodingError.dataCorruptedError(forKey: .realLineID, in: container, debugDescription: "A line offered is well formed.")
        }
    }

    /// The key it is found and replayed by:
    /// `jp-kansai|jrwest:A|quad|v2|r2`.
    public var routeKey: String {
        "\(regionID.rawValue)|\(realLineID)|\(layout.rawValue)|v\(layoutVersion)|r\(mapRevision)"
    }

    /// Names, a name GameCore keeps, versions from 1, riders GameCore
    /// pays for, some track, trains and stations, a fee GameCore takes,
    /// and a day it can run.
    public var isValid: Bool {
        PortableDigest.isIdentifier(realLineID) && realLineID.count <= LineAcquisition.maximumNameLength
            && !requiredSubPacks.isEmpty && requiredSubPacks.allSatisfy(PortableDigest.isIdentifier)
            && !requiredSections.isEmpty && requiredSections.allSatisfy(PortableDigest.isIdentifier)
            && layoutVersion >= 1 && mapRevision >= 1
            && (0...LineAcquisition.maximumDailyRiders).contains(dailyRiders)
            && stations >= 2 && routeUnits > 0 && (0...routeUnits).contains(structureUnits)
            && trains >= 1 && (1...16).contains(carsPerTrain)
            && monthlyFee >= .zero && monthlyFee <= LineAcquisition.maximumMonthlyFee && monthlyFee.amount % 100 == 0
            && timetable.isValid
    }
}

// MARK: - Catalog

/// The lines map packs sell outside Taiwan, each by its ``PortableLineOffer/routeKey``.
public struct PortableMapPackCatalog: Hashable, Codable, Sendable {
    /// Sorted by route key, each key once.
    public let offers: [PortableLineOffer]

    private init(sorted offers: [PortableLineOffer]) {
        self.offers = offers
    }

    /// The catalog of `offers`, or `nil` when one is not well formed or two
    /// share a route key.
    public static func make(offers: [PortableLineOffer]) -> PortableMapPackCatalog? {
        guard offers.allSatisfy(\.isValid), Set(offers.map(\.routeKey)).count == offers.count else { return nil }
        return PortableMapPackCatalog(sorted: offers.sorted { $0.routeKey < $1.routeKey })
    }

    private enum CodingKeys: String, CodingKey {
        case offers
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let offers = try container.decode([PortableLineOffer].self, forKey: .offers)
        guard let made = Self.make(offers: offers) else {
            throw DecodingError.dataCorruptedError(forKey: .offers, in: container, debugDescription: "Each line offered is well formed and offered once.")
        }
        self = made
    }

    public func offer(routeKey: String) -> PortableLineOffer? {
        offers.first { $0.routeKey == routeKey }
    }

    /// It with offer `routeKey` open to native purchase: a version is
    /// enabled one at a time, once it has passed its checks. Unchanged when
    /// there is no such offer.
    public func enablingNativePurchase(routeKey: String) -> PortableMapPackCatalog {
        PortableMapPackCatalog(sorted: offers.map { offer in
            guard offer.routeKey == routeKey else { return offer }
            var availability = offer.availability
            availability.nativePurchase = true
            return PortableLineOffer(
                regionID: offer.regionID, realLineID: offer.realLineID, layout: offer.layout, layoutVersion: offer.layoutVersion,
                mapRevision: offer.mapRevision, requiredSubPacks: offer.requiredSubPacks, requiredSections: offer.requiredSections,
                tier: offer.tier, dailyRiders: offer.dailyRiders, stations: offer.stations, routeUnits: offer.routeUnits,
                structureUnits: offer.structureUnits, structure: offer.structure, trainType: offer.trainType, trains: offer.trains,
                carsPerTrain: offer.carsPerTrain, monthlyFee: offer.monthlyFee, timetable: offer.timetable, availability: availability
            )
        })
    }

    /// The offers of lines the world already bought that a save shows, in
    /// its region: only shown, never sold again.
    public func ownedDisplayOffers(for snapshot: PortableWorldSnapshot) -> [PortableLineOffer] {
        offers.filter { offer in
            offer.regionID == snapshot.regionID && offer.availability.displaysOwnedSave && snapshot.owns(offer.realLineID)
        }
    }

    /// The offers the client may buy itself in the world's region: enabled
    /// for native purchase, of a line the world has not bought.
    public func nativePurchaseOffers(for snapshot: PortableWorldSnapshot) -> [PortableLineOffer] {
        offers.filter { offer in
            offer.regionID == snapshot.regionID && offer.availability.nativePurchase && !snapshot.owns(offer.realLineID)
        }
    }

    /// The Kansai preview: JR West's Kyoto and Kobe Lines (`jrwest:A`,
    /// Kyoto to Kobe, 33 stations) on two tracks and on four, and the Osaka
    /// Loop Line (`jrwest:O`). Its riders, lengths and fleets are preview
    /// inputs of this contract until the four-track purchase supplies the
    /// laid plan; saves show what they bought, and nothing is sold natively.
    public static let kansaiPreview = PortableMapPackCatalog(sorted: [
        kansaiOffer(layout: .doubleTrack, version: 1, revision: 1, subPacks: [], sections: ["A31-A63"], trains: 24, cars: 8, headway: 600),
        kansaiOffer(
            layout: .quadTrack, version: 2, revision: 2, subPacks: ["jp-kansai.jrwest-a-quad"],
            sections: ["A31-A38", "A38-A46", "A46-A47", "A47-A49", "A49-A54", "A54-A61", "A61-A63"],
            trains: 40, cars: 12, headway: 300
        ),
        PortableLineOffer(
            regionID: .jpKansai, realLineID: "jrwest:O", layout: .doubleTrack, layoutVersion: 1, mapRevision: 1,
            requiredSubPacks: ["jp-kansai.base", "jp-kansai.jrwest"], requiredSections: ["O01-O19"], tier: .metro,
            dailyRiders: 900_000, stations: 19, routeUnits: 21_700 * WorldCoordinate.unitsPerMetre,
            structureUnits: 17_000 * WorldCoordinate.unitsPerMetre, structure: .elevated, trainType: .b, trains: 20,
            carsPerTrain: 8,
            timetable: PortableTimetablePattern(firstDeparture: 5 * 3_600, lastDeparture: 23 * 3_600 + 30 * 60, headway: 300, runSeconds: 2_520),
            availability: PortableAvailability(displaysOwnedSave: true, nativePurchase: false)
        ),
    ].sorted { $0.routeKey < $1.routeKey })

    private static func kansaiOffer(
        layout: PortableTrackLayout, version: Int, revision: Int, subPacks: [String], sections: [String], trains: Int, cars: Int,
        headway: Int64
    ) -> PortableLineOffer {
        PortableLineOffer(
            regionID: .jpKansai, realLineID: "jrwest:A", layout: layout, layoutVersion: version, mapRevision: revision,
            requiredSubPacks: ["jp-kansai.base", "jp-kansai.jrwest"] + subPacks, requiredSections: sections, tier: .metro,
            dailyRiders: 1_500_000, stations: 33, routeUnits: 75_900 * WorldCoordinate.unitsPerMetre,
            structureUnits: 20_000 * WorldCoordinate.unitsPerMetre, structure: .elevated, trainType: .b, trains: trains,
            carsPerTrain: cars,
            timetable: PortableTimetablePattern(firstDeparture: 5 * 3_600, lastDeparture: 23 * 3_600 + 30 * 60, headway: headway, runSeconds: 4_500),
            availability: PortableAvailability(displaysOwnedSave: true, nativePurchase: false)
        )
    }
}

// MARK: - World snapshot

/// What of a world a quote and a plan read: taken once, so a plan is
/// decided against one state and the world itself is never touched.
public struct PortableWorldSnapshot: Hashable, Codable, Sendable {
    public let regionID: RegionID?
    public let nowSeconds: Int64
    public let balance: Money
    public let unlimitedFunds: Bool
    public let costs: ConstructionCosts
    public let rollingStockEconomics: Bool
    /// The real lines and bus routes it bought, sorted, each once.
    public let ownedRealLines: [String]

    public init(
        regionID: RegionID?, nowSeconds: Int64, balance: Money, unlimitedFunds: Bool, costs: ConstructionCosts,
        rollingStockEconomics: Bool, ownedRealLines: [String]
    ) {
        self.regionID = regionID
        self.nowSeconds = nowSeconds
        self.balance = balance
        self.unlimitedFunds = unlimitedFunds
        self.costs = costs
        self.rollingStockEconomics = rollingStockEconomics
        self.ownedRealLines = Array(Set(ownedRealLines)).sorted()
    }

    /// `world`'s, its region where its map lies (``rg_world_region``).
    public init(world: GameWorld) {
        self.init(
            regionID: RegionLocator.region(of: world), nowSeconds: world.clock.now.seconds, balance: world.economy.balance,
            unlimitedFunds: world.economy.unlimitedFunds, costs: world.economy.costs,
            rollingStockEconomics: world.rollingStockEconomics, ownedRealLines: world.acquisitions.map(\.realLine)
        )
    }

    public func owns(_ realLine: String) -> Bool {
        ownedRealLines.contains(realLine)
    }

    /// What a train of `type` with `cars` cars costs, as
    /// ``GameWorld/purchaseCost(of:cars:)`` prices it.
    public func fleetUnitPrice(of type: TrainType, cars: Int) -> Money {
        guard !rollingStockEconomics else { return RollingStock.price(of: type, cars: cars) }
        return Money(costs.train.amount + costs.car.amount * Int64(max(0, cars - 1)))
    }

    /// Whether it can pay `amount`, as ``GameEconomy/canAfford(_:)`` says.
    public func canAfford(_ amount: Money) -> Bool {
        unlimitedFunds || amount <= .zero || amount <= balance
    }

    /// The world summary both platforms reach from the same world: 16
    /// lowercase hexadecimal digits.
    public var worldDigest: String {
        var digest = PortableDigest()
        digest.add("rg.portable-world.v1")
        digest.add(regionID?.rawValue ?? "")
        digest.add(nowSeconds)
        digest.add(balance.amount)
        digest.add(unlimitedFunds)
        digest.add(costs.track.amount)
        digest.add(costs.station.amount)
        digest.add(costs.train.amount)
        digest.add(costs.car.amount)
        digest.add(rollingStockEconomics)
        digest.add(Int64(ownedRealLines.count))
        ownedRealLines.forEach { digest.add($0) }
        return digest.hex
    }
}

// MARK: - Quote

/// What a line offered costs, in whole amounts.
public struct PortableAcquisitionQuote: Hashable, Codable, Sendable {
    /// Its main tracks' length together, in world units.
    public let laidTrackUnits: Int64
    /// ``ConstructionCosts/trackPricingLength``s, or parts of one, on the ground.
    public let surfacePricingLengths: Int64
    /// Those not on the ground, at their structure's cost factor.
    public let structurePricingLengths: Int64
    public let track: Money
    /// A station each; a four-track station has two islands and costs two.
    public let stations: Money
    /// ``track`` and ``stations``.
    public let engineering: Money
    /// ``LineAcquisition/value(ofDailyRiders:tier:)`` of its riders.
    public let operatingRights: Money
    public let fleetUnit: Money
    public let fleet: Money
    /// What buying it spends.
    public let total: Money
    public let monthlyFee: Money
    /// ``LineAcquisition/dailyFee`` of ``monthlyFee``.
    public let dailyFee: Money

    /// `offer`'s against `snapshot`, or `nil` when an amount would not fit
    /// in 64 bits.
    public static func make(offer: PortableLineOffer, snapshot: PortableWorldSnapshot) -> PortableAcquisitionQuote? {
        let tracks = offer.layout.trackCount
        let length = ConstructionCosts.trackPricingLength
        guard let laid = multiplied(offer.routeUnits, tracks),
              let surfaceUnits = multiplied(offer.routeUnits - offer.structureUnits, tracks),
              let structureUnits = multiplied(offer.structureUnits, tracks),
              // Decision 1597 (REVIEW-L55 P3-1): rounded up without
              // trapping; an offer near `Int64.max` has no quote.
              let surfaceLengths = added(surfaceUnits, length - 1).map({ $0 / length }),
              let structureLengths = added(structureUnits, length - 1).map({ $0 / length }) else { return nil }
        guard let weighted = multiplied(structureLengths, offer.structure.structure.costFactor).flatMap({ added($0, surfaceLengths) }),
              let track = multiplied(weighted, snapshot.costs.track.amount),
              let stations = multiplied(Int64(offer.stations), tracks / 2).flatMap({ multiplied($0, snapshot.costs.station.amount) }),
              let engineering = added(track, stations) else { return nil }
        let rights = LineAcquisition.value(ofDailyRiders: offer.dailyRiders, tier: offer.tier)
        let unit = snapshot.fleetUnitPrice(of: offer.trainType, cars: offer.carsPerTrain)
        guard let fleet = multiplied(unit.amount, Int64(offer.trains)),
              let total = added(engineering, rights.amount).flatMap({ added($0, fleet) }) else { return nil }
        let fee = LineAcquisition(realLine: offer.realLineID, line: LineID(rawValue: 0), day: 0, value: .zero, monthlyFee: offer.monthlyFee)
        return PortableAcquisitionQuote(
            laidTrackUnits: laid, surfacePricingLengths: surfaceLengths, structurePricingLengths: structureLengths,
            track: Money(track), stations: Money(stations), engineering: Money(engineering), operatingRights: rights,
            fleetUnit: unit, fleet: Money(fleet), total: Money(total), monthlyFee: offer.monthlyFee, dailyFee: fee.dailyFee
        )
    }

    private static func multiplied(_ a: Int64, _ b: Int64) -> Int64? {
        let (value, overflow) = a.multipliedReportingOverflow(by: b)
        return overflow ? nil : value
    }

    private static func added(_ a: Int64, _ b: Int64) -> Int64? {
        let (value, overflow) = a.addingReportingOverflow(b)
        return overflow ? nil : value
    }
}

// MARK: - Plan

/// A train of a line's first day of service.
public struct PortableDeparture: Hashable, Codable, Sendable {
    public enum Direction: String, Hashable, Codable, Sendable {
        /// From its first station.
        case down
        /// From its last.
        case up
    }

    public let direction: Direction
    /// Game seconds since the game's first midnight.
    public let departs: Int64
    public let arrives: Int64

    public init(direction: Direction, departs: Int64, arrives: Int64) {
        self.direction = direction
        self.departs = departs
        self.arrives = arrives
    }
}

/// A purchase decided: what was offered, what it costs, when it runs from
/// and its first day's trains, the world it was decided against, and the
/// replay digest of it all.
public struct PortableAcquisitionPlan: Hashable, Codable, Sendable {
    public let routeKey: String
    public let regionID: RegionID
    public let realLineID: String
    public let layout: PortableTrackLayout
    public let layoutVersion: Int
    public let mapRevision: Int
    public let requiredSubPacks: [String]
    public let requiredSections: [String]
    public let tier: LineAcquisition.Tier
    public let quote: PortableAcquisitionQuote
    /// The game second it was decided at.
    public let decidedAt: Int64
    /// The day it is bought on.
    public let boughtDay: Int64
    /// ``LineAcquisition/firstServiceDay(at:)`` of ``decidedAt``.
    public let firstServiceDay: Int64
    /// That day's trains, by when they leave, down before up.
    public let firstDaySchedule: [PortableDeparture]
    /// ``PortableWorldSnapshot/worldDigest`` of the world it was decided against.
    public let worldDigest: String
    /// FNV-1a 64-bit of everything above, 16 lowercase hexadecimal digits.
    public private(set) var replayDigest: String

    private enum CodingKeys: String, CodingKey {
        case routeKey, regionID, realLineID, layout, layoutVersion, mapRevision, requiredSubPacks, requiredSections, tier, quote
        case decidedAt, boughtDay, firstServiceDay, firstDaySchedule, worldDigest, replayDigest
    }

    init(offer: PortableLineOffer, quote: PortableAcquisitionQuote, snapshot: PortableWorldSnapshot, schedule: [PortableDeparture]) {
        routeKey = offer.routeKey
        regionID = offer.regionID
        realLineID = offer.realLineID
        layout = offer.layout
        layoutVersion = offer.layoutVersion
        mapRevision = offer.mapRevision
        requiredSubPacks = offer.requiredSubPacks
        requiredSections = offer.requiredSections
        tier = offer.tier
        self.quote = quote
        decidedAt = snapshot.nowSeconds
        boughtDay = PortableSchedule.day(of: snapshot.nowSeconds)
        firstServiceDay = LineAcquisition.firstServiceDay(at: GameTime(seconds: snapshot.nowSeconds))
        firstDaySchedule = schedule
        worldDigest = snapshot.worldDigest
        replayDigest = ""
        replayDigest = computedReplayDigest
    }

    /// Refuses a plan whose replay digest is not its own.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        routeKey = try container.decode(String.self, forKey: .routeKey)
        regionID = try container.decode(RegionID.self, forKey: .regionID)
        realLineID = try container.decode(String.self, forKey: .realLineID)
        layout = try container.decode(PortableTrackLayout.self, forKey: .layout)
        layoutVersion = try container.decode(Int.self, forKey: .layoutVersion)
        mapRevision = try container.decode(Int.self, forKey: .mapRevision)
        requiredSubPacks = try container.decode([String].self, forKey: .requiredSubPacks)
        requiredSections = try container.decode([String].self, forKey: .requiredSections)
        tier = try container.decode(LineAcquisition.Tier.self, forKey: .tier)
        quote = try container.decode(PortableAcquisitionQuote.self, forKey: .quote)
        decidedAt = try container.decode(Int64.self, forKey: .decidedAt)
        boughtDay = try container.decode(Int64.self, forKey: .boughtDay)
        firstServiceDay = try container.decode(Int64.self, forKey: .firstServiceDay)
        firstDaySchedule = try container.decode([PortableDeparture].self, forKey: .firstDaySchedule)
        worldDigest = try container.decode(String.self, forKey: .worldDigest)
        let stored = try container.decode(String.self, forKey: .replayDigest)
        replayDigest = stored
        guard stored == computedReplayDigest else {
            throw DecodingError.dataCorruptedError(forKey: .replayDigest, in: container, debugDescription: "A purchase plan carries its own replay digest.")
        }
    }

    private var computedReplayDigest: String {
        var digest = PortableDigest()
        digest.add("rg.portable-plan.v1")
        digest.add(routeKey)
        digest.add(regionID.rawValue)
        digest.add(realLineID)
        digest.add(layout.rawValue)
        digest.add(Int64(layoutVersion))
        digest.add(Int64(mapRevision))
        digest.add(Int64(requiredSubPacks.count))
        requiredSubPacks.forEach { digest.add($0) }
        digest.add(Int64(requiredSections.count))
        requiredSections.forEach { digest.add($0) }
        digest.add(tier.rawValue)
        for amount in [
            quote.laidTrackUnits, quote.surfacePricingLengths, quote.structurePricingLengths, quote.track.amount,
            quote.stations.amount, quote.engineering.amount, quote.operatingRights.amount, quote.fleetUnit.amount,
            quote.fleet.amount, quote.total.amount, quote.monthlyFee.amount, quote.dailyFee.amount,
        ] {
            digest.add(amount)
        }
        digest.add(decidedAt)
        digest.add(boughtDay)
        digest.add(firstServiceDay)
        digest.add(Int64(firstDaySchedule.count))
        for departure in firstDaySchedule {
            digest.add(departure.direction.rawValue)
            digest.add(departure.departs)
            digest.add(departure.arrives)
        }
        digest.add(worldDigest)
        return digest.hex
    }
}

enum PortableSchedule {
    /// The day game second `seconds` falls in, rounded down.
    static func day(of seconds: Int64) -> Int64 {
        let day = seconds / GameTime.secondsPerDay
        return seconds % GameTime.secondsPerDay < 0 ? day - 1 : day
    }

    /// `pattern`'s trains on `day`, by when they leave, down before up;
    /// `nil` when a time would not fit in 64 bits.
    static func departures(of pattern: PortableTimetablePattern, on day: Int64) -> [PortableDeparture]? {
        let (midnight, overflow) = day.multipliedReportingOverflow(by: GameTime.secondsPerDay)
        guard !overflow, midnight <= Int64.max - 2 * GameTime.secondsPerDay else { return nil }
        var trains: [PortableDeparture] = []
        for second in stride(from: pattern.firstDeparture, through: pattern.lastDeparture, by: Int(pattern.headway)) {
            let departs = midnight + second
            let arrives = departs + pattern.runSeconds
            trains.append(PortableDeparture(direction: .down, departs: departs, arrives: arrives))
            trains.append(PortableDeparture(direction: .up, departs: departs, arrives: arrives))
        }
        return trains
    }
}

// MARK: - Validation

/// What a client has installed of the map packs.
public struct PortableInstalledContent: Hashable, Codable, Sendable {
    /// Sorted, each once.
    public let subPacks: [String]
    /// Sorted, each once.
    public let sections: [String]

    public init(subPacks: [String], sections: [String]) {
        self.subPacks = Array(Set(subPacks)).sorted()
        self.sections = Array(Set(sections)).sorted()
    }
}

/// Why a line offered cannot be bought.
public enum PortableAcquisitionRefusal: Error, Hashable, Codable, Sendable {
    /// No offer has the route key.
    case unknownOffer(routeKey: String)
    /// The world's map is not the offer's region.
    case wrongRegion(expected: RegionID, found: RegionID?)
    /// The world already bought the real line, in this layout or another.
    case alreadyOwned(realLineID: String)
    /// The offer's version is not open to native purchase.
    case versionNotEnabled(routeKey: String)
    /// Sub-packs or sections the purchase lays on are not installed,
    /// sorted.
    case missingContent(subPacks: [String], sections: [String])
    case insufficientFunds(required: Money, available: Money)
    /// An amount or a time would not fit in 64 bits.
    case invalidOffer(routeKey: String)
}

/// Decides a purchase without touching the world: a plan, or the first
/// reason it is refused, checked in the order of
/// ``PortableAcquisitionRefusal``'s cases.
public enum PortableAcquisitionValidator {
    public static func validate(
        routeKey: String, catalog: PortableMapPackCatalog, installed: PortableInstalledContent, snapshot: PortableWorldSnapshot
    ) -> Result<PortableAcquisitionPlan, PortableAcquisitionRefusal> {
        guard let offer = catalog.offer(routeKey: routeKey) else { return .failure(.unknownOffer(routeKey: routeKey)) }
        guard snapshot.regionID == offer.regionID else {
            return .failure(.wrongRegion(expected: offer.regionID, found: snapshot.regionID))
        }
        guard !snapshot.owns(offer.realLineID) else { return .failure(.alreadyOwned(realLineID: offer.realLineID)) }
        guard offer.availability.nativePurchase else { return .failure(.versionNotEnabled(routeKey: routeKey)) }
        let packs = Set(installed.subPacks), sections = Set(installed.sections)
        let missingPacks = offer.requiredSubPacks.filter { !packs.contains($0) }
        let missingSections = offer.requiredSections.filter { !sections.contains($0) }
        guard missingPacks.isEmpty, missingSections.isEmpty else {
            return .failure(.missingContent(subPacks: missingPacks, sections: missingSections))
        }
        let firstDay = LineAcquisition.firstServiceDay(at: GameTime(seconds: snapshot.nowSeconds))
        guard let quote = PortableAcquisitionQuote.make(offer: offer, snapshot: snapshot),
              let schedule = PortableSchedule.departures(of: offer.timetable, on: firstDay) else {
            return .failure(.invalidOffer(routeKey: routeKey))
        }
        guard snapshot.canAfford(quote.total) else {
            return .failure(.insufficientFunds(required: quote.total, available: snapshot.balance))
        }
        return .success(PortableAcquisitionPlan(offer: offer, quote: quote, snapshot: snapshot, schedule: schedule))
    }

    /// ``validate(routeKey:catalog:installed:snapshot:)`` against `world`
    /// as it is now; `world` is only read.
    public static func validate(
        routeKey: String, catalog: PortableMapPackCatalog, installed: PortableInstalledContent, world: GameWorld
    ) -> Result<PortableAcquisitionPlan, PortableAcquisitionRefusal> {
        validate(routeKey: routeKey, catalog: catalog, installed: installed, snapshot: PortableWorldSnapshot(world: world))
    }
}

// MARK: - Digest

/// FNV-1a 64-bit over a fixed layout: whole numbers as 8 bytes, least
/// significant first; a flag as one byte; text as its UTF-8 length then
/// its bytes.
struct PortableDigest {
    private(set) var value: UInt64 = 0xcbf2_9ce4_8422_2325

    mutating func add(byte: UInt8) {
        value ^= UInt64(byte)
        value &*= 0x0000_0100_0000_01b3
    }

    mutating func add(_ number: Int64) {
        var bits = UInt64(bitPattern: number)
        for _ in 0..<8 {
            add(byte: UInt8(truncatingIfNeeded: bits))
            bits >>= 8
        }
    }

    mutating func add(_ flag: Bool) {
        add(byte: flag ? 1 : 0)
    }

    mutating func add(_ text: String) {
        let bytes = Array(text.utf8)
        add(Int64(bytes.count))
        bytes.forEach { add(byte: $0) }
    }

    /// 16 lowercase hexadecimal digits.
    var hex: String {
        let digits = String(value, radix: 16)
        return String(repeating: "0", count: 16 - digits.count) + digits
    }

    /// Whether `text` is a name both platforms spell with the same bytes:
    /// printable ASCII without spaces, 1 to 128 of them.
    static func isIdentifier(_ text: String) -> Bool {
        !text.isEmpty && text.utf8.count <= 128 && text.utf8.allSatisfy { (0x21...0x7e).contains($0) }
    }
}
