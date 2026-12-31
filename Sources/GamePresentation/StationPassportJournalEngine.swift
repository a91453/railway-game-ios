// Decision 2066: the arithmetic of the station passport, over the values in
// `StationPassportJournalSpec`. Every function is pure, works on whole
// numbers alone and gives the same answer whatever order the stations come
// in. Android has the same in `StationPassportJournalEngine.kt`.

/// One station of a map, visited or not, as the caller counts it.
public struct StationPassportInput: Hashable, Sendable {
    /// What names the station for good: for a real one its
    /// `RealRailways.stationKey(_:)`, as decision 348's stamps do.
    public let id: String
    public let region: StationPassportRegion
    public let kind: StationPassportKind
    /// The stops passenger trains made here.
    public let stops: Int64
    /// The people who got on or off here.
    public let passengers: Int64
    /// Whether its stamp is already in decision 348's passport.
    public let isStamped: Bool

    public init(id: String, region: StationPassportRegion, kind: StationPassportKind = .ordinary,
                stops: Int64 = 0, passengers: Int64 = 0, isStamped: Bool = false) {
        self.id = id
        self.region = region
        self.kind = kind
        self.stops = stops
        self.passengers = passengers
        self.isStamped = isStamped
    }
}

/// How a station's stamp looks: the same for good, whatever its level.
public struct StationPassportDesign: Hashable, Sendable {
    public let frame: StationPassportFrame
    /// Which of the palette's eight inks, from 0.
    public let colorSlot: Int
    /// The motif in one number, 0 to 511: `rays`, `rings` and `glyph`.
    public let motif: Int
    /// The number on the stamp, 1 to 9,999.
    public let serial: Int

    /// The motif's rays, 3 to 10.
    public var rays: Int {
        StationPassportJournalSpec.minimumRays + motif % StationPassportJournalSpec.rayCount
    }

    /// The motif's rings, 1 to 4.
    public var rings: Int {
        StationPassportJournalSpec.minimumRings
            + motif / StationPassportJournalSpec.rayCount % StationPassportJournalSpec.ringCount
    }

    /// Which of the sixteen glyphs is in the middle, from 0.
    public var glyph: Int {
        motif / (StationPassportJournalSpec.rayCount * StationPassportJournalSpec.ringCount)
    }

    /// The number as printed, in four digits.
    public var serialText: String {
        let digits = String(serial)
        return String(repeating: "0", count: max(0, 4 - digits.count)) + digits
    }
}

/// One page's stamp.
public struct StationPassportStamp: Hashable, Sendable {
    public let id: String
    public let region: StationPassportRegion
    public let kind: StationPassportKind
    /// 0 or more.
    public let stops: Int64
    /// 0 or more.
    public let passengers: Int64
    public let level: StationPassportLevel
    public let design: StationPassportDesign
    /// The stops still to make for the next level; 0 at gold.
    public let stopsToNext: Int64
    /// The people still to carry for bronze, the other way to it; `nil`
    /// unless bronze is next.
    public let passengersToNext: Int64?
    /// How near the next level is, 0 to 999; 1,000 at gold.
    public let progressPermille: Int64

    public var isCollected: Bool { level != .uncollected }
}

/// How many stamps are at each level.
public struct StationPassportLevelCounts: Hashable, Sendable {
    public internal(set) var uncollected = 0
    public internal(set) var ink = 0
    public internal(set) var bronze = 0
    public internal(set) var silver = 0
    public internal(set) var gold = 0

    public var collected: Int { ink + bronze + silver + gold }
    public var total: Int { uncollected + collected }

    mutating func add(_ level: StationPassportLevel) {
        switch level {
        case .uncollected: uncollected += 1
        case .ink: ink += 1
        case .bronze: bronze += 1
        case .silver: silver += 1
        case .gold: gold += 1
        }
    }
}

/// One region's page.
public struct StationPassportRegionProgress: Hashable, Sendable {
    public let region: StationPassportRegion
    public let counts: StationPassportLevelCounts
    /// The share collected, rounded down; 0 for a region with no stations.
    public let collectedPermille: Int64
    public let badge: StationPassportBadge
    /// The stamps still to collect for the next badge; 0 with the last
    /// badge or no stations.
    public let stationsToNextBadge: Int
    /// The region's stops and people, at most `Int64.max`.
    public let stops: Int64
    public let passengers: Int64
}

/// The whole passport.
public struct StationPassportJournal: Hashable, Sendable {
    /// Each station once: by region, then by the bytes of its ID.
    public let stamps: [StationPassportStamp]
    /// All five regions, in the passport's order.
    public let regions: [StationPassportRegionProgress]
    public let counts: StationPassportLevelCounts
    public let collectedPermille: Int64
    /// The five badges' worth, 0 to 20.
    public let points: Int
    public let rank: StationPassportRank
    /// The points still to earn for the next rank; 0 at the last.
    public let pointsToNextRank: Int
}

public enum StationPassportJournalEngine {
    private typealias Spec = StationPassportJournalSpec

    // MARK: One stamp

    /// The level `stops` and `passengers` earn. Someone who got on or off
    /// did so from a train that stopped, and a stamp once collected is never
    /// taken back, so either is ink at least.
    public static func level(stops: Int64, passengers: Int64, isStamped: Bool) -> StationPassportLevel {
        if stops >= StationPassportLevel.gold.requiredStops { return .gold }
        if stops >= StationPassportLevel.silver.requiredStops { return .silver }
        if stops >= StationPassportLevel.bronze.requiredStops || passengers >= Spec.bronzePassengers { return .bronze }
        if stops >= StationPassportLevel.ink.requiredStops || passengers > 0 || isStamped { return .ink }
        return .uncollected
    }

    /// FNV-1a over the ID, a separator and the region's name, in UTF-8.
    public static func stableHash(id: String, region: StationPassportRegion) -> UInt64 {
        var hash = Spec.fnvOffsetBasis
        func add(_ byte: UInt8) { hash = (hash ^ UInt64(byte)) &* Spec.fnvPrime }
        id.utf8.forEach(add)
        add(Spec.hashSeparator)
        region.rawValue.utf8.forEach(add)
        return hash
    }

    /// The stamp's look. The number, the motif, the colour and the frame are
    /// each read from what the one before left of the hash, so two stations
    /// look the same only where all of it agrees. `kind` chooses among
    /// frames and nothing else: a station that becomes a hub keeps its
    /// number.
    public static func design(id: String, region: StationPassportRegion, kind: StationPassportKind) -> StationPassportDesign {
        var rest = stableHash(id: id, region: region)
        func take(_ count: UInt64) -> Int {
            let digit = Int(rest % count)
            rest /= count
            return digit
        }
        let serial = take(Spec.serialCount) + 1
        let motif = take(Spec.motifCount)
        let colorSlot = take(Spec.colorSlotCount)
        let frames = Spec.frames(region: region, kind: kind)
        let frame = frames[take(UInt64(frames.count))]
        return StationPassportDesign(frame: frame, colorSlot: colorSlot, motif: motif, serial: serial)
    }

    /// One station's stamp. Counts below 0 are 0.
    public static func stamp(_ input: StationPassportInput) -> StationPassportStamp {
        let stops = max(0, input.stops)
        let passengers = max(0, input.passengers)
        let level = level(stops: stops, passengers: passengers, isStamped: input.isStamped)
        var stopsToNext: Int64 = 0
        var passengersToNext: Int64?
        var progress = Spec.permilleScale
        if let next = level.next {
            // Below the next level the counts are below its numbers, so
            // nothing here can overflow.
            stopsToNext = next.requiredStops - stops
            progress = stops * Spec.permilleScale / next.requiredStops
            if next == .bronze {
                passengersToNext = Spec.bronzePassengers - passengers
                progress = max(progress, passengers * Spec.permilleScale / Spec.bronzePassengers)
            }
        }
        return StationPassportStamp(
            id: input.id, region: input.region, kind: input.kind, stops: stops, passengers: passengers, level: level,
            design: design(id: input.id, region: input.region, kind: input.kind),
            stopsToNext: stopsToNext, passengersToNext: passengersToNext, progressPermille: progress
        )
    }

    // MARK: The passport

    /// The passport of `stations`: every station there is to collect, the
    /// ones never visited too, since they are what a region's share is of.
    ///
    /// A station without an ID is left out. One given twice in a region is
    /// one station: its larger counts, its higher kind, and stamped if
    /// either is.
    public static func journal(of stations: [StationPassportInput]) -> StationPassportJournal {
        let stamps = merged(stations).map(stamp)
        let regions = StationPassportRegion.allCases.map { region in
            progress(of: region, stamps: stamps.filter { $0.region == region })
        }
        var counts = StationPassportLevelCounts()
        for stamp in stamps { counts.add(stamp.level) }
        let points = regions.reduce(0) { $0 + $1.badge.rawValue }
        let rank = rank(points: points)
        return StationPassportJournal(
            stamps: stamps, regions: regions, counts: counts,
            collectedPermille: permille(counts.collected, of: counts.total),
            points: points, rank: rank, pointsToNextRank: rank.next.map { $0.requiredPoints - points } ?? 0
        )
    }

    /// The highest rank `points` reach.
    public static func rank(points: Int) -> StationPassportRank {
        StationPassportRank.allCases.last { points >= $0.requiredPoints } ?? .newcomer
    }

    /// The stations nearest their next level, at most `limit`, in `region`
    /// or in all: the furthest along first, then the fewest stops to go,
    /// then the passport's order. One at gold has nothing left to reach.
    public static func recommendations(
        in journal: StationPassportJournal, region: StationPassportRegion? = nil,
        limit: Int = StationPassportJournalSpec.defaultRecommendations
    ) -> [StationPassportStamp] {
        let open = journal.stamps.filter { $0.level != .gold && (region == nil || $0.region == region) }
        let ordered = open.sorted { lhs, rhs in
            if lhs.progressPermille != rhs.progressPermille { return lhs.progressPermille > rhs.progressPermille }
            if lhs.stopsToNext != rhs.stopsToNext { return lhs.stopsToNext < rhs.stopsToNext }
            return precedes((lhs.region, lhs.id), (rhs.region, rhs.id))
        }
        return Array(ordered.prefix(max(0, limit)))
    }

    // MARK: Parts

    private static func progress(of region: StationPassportRegion, stamps: [StationPassportStamp]) -> StationPassportRegionProgress {
        var counts = StationPassportLevelCounts()
        var stops: Int64 = 0
        var passengers: Int64 = 0
        for stamp in stamps {
            counts.add(stamp.level)
            stops = saturatingSum(stops, stamp.stops)
            passengers = saturatingSum(passengers, stamp.passengers)
        }
        let share = permille(counts.collected, of: counts.total)
        let badge = StationPassportBadge.allCases.last { share >= $0.requiredPermille } ?? .locked
        var toNext = 0
        if let next = badge.next {
            // Rounded up: the first count whose share is enough; 0 of none.
            let needed = (Int64(counts.total) * next.requiredPermille + Spec.permilleScale - 1) / Spec.permilleScale
            toNext = Int(needed) - counts.collected
        }
        return StationPassportRegionProgress(
            region: region, counts: counts, collectedPermille: share, badge: badge,
            stationsToNextBadge: toNext, stops: stops, passengers: passengers
        )
    }

    /// Numbers of stations in memory, so a thousand times one fits.
    private static func permille(_ part: Int, of whole: Int) -> Int64 {
        whole > 0 ? Int64(part) * Spec.permilleScale / Int64(whole) : 0
    }

    /// The sum of two numbers 0 or more, at most `Int64.max`.
    private static func saturatingSum(_ a: Int64, _ b: Int64) -> Int64 {
        a > Int64.max - b ? Int64.max : a + b
    }

    /// The passport's order. By bytes, not by `String`'s own order, which is
    /// not Kotlin's; two spellings `String` calls equal are two stations.
    private static func precedes(_ lhs: (StationPassportRegion, String), _ rhs: (StationPassportRegion, String)) -> Bool {
        if lhs.0 != rhs.0 { return lhs.0.order < rhs.0.order }
        return lhs.1.utf8.lexicographicallyPrecedes(rhs.1.utf8)
    }

    /// `stations` in the passport's order, each once.
    private static func merged(_ stations: [StationPassportInput]) -> [StationPassportInput] {
        let ordered = stations.filter { !$0.id.isEmpty }.sorted { precedes(($0.region, $0.id), ($1.region, $1.id)) }
        var result: [StationPassportInput] = []
        for station in ordered {
            if let last = result.last, last.region == station.region, last.id.utf8.elementsEqual(station.id.utf8) {
                result[result.count - 1] = StationPassportInput(
                    id: last.id, region: last.region,
                    kind: last.kind.rawValue >= station.kind.rawValue ? last.kind : station.kind,
                    stops: max(last.stops, station.stops), passengers: max(last.passengers, station.passengers),
                    isStamped: last.isStamped || station.isStamped
                )
            } else {
                result.append(station)
            }
        }
        return result
    }
}
