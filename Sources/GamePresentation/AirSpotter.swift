import Foundation
import GameCore

// AIRPORT-TV-SPOTTER (pure Presentation / UI layer):
// - 7 original livery colourways matching ``Map3DAircraft/liveries`` (no real
//   airline names or trademarks).
// - Spotted livery collection (4 aircraft types × 7 original liveries = 28),
//   persisted in presentation-layer ``UserDefaults`` (GameCore and saves stay
//   untouched).
// - Unified ``AircraftFlightCard`` for 3D map aircraft taps and Airport TV
//   Spotter corner overlays.
// - Deterministic ``AirSpotterTV`` rotation state machine that reuses the
//   existing ``FollowAircraft`` camera to cycle through active landing,
//   taking-off and taxiing flights.

// MARK: - Original Livery Palette

/// One of the seven original aircraft liveries matching
/// ``Map3DAircraft/liveries``. Plain colourways with no airline marks.
public struct AirLivery: Hashable, Sendable, Identifiable {
    public let index: Int
    public let hexRGB: UInt32
    public var id: Int { index }

    /// Raw RGB values matching ``Map3DAircraft/liveries`` in the same order.
    public static let hexColors: [UInt32] = [
        0x5F8BC0, // 0: Sky Blue
        0x5E8F86, // 1: Seafoam Green
        0xC65A4E, // 2: Coral Red
        0x2F4470, // 3: Deep Navy (also ``Map3DAircraft/companyLivery``)
        0xE28A3A, // 4: Sunset Amber
        0x8A6FA8, // 5: Wisteria Violet
        0x3F9DB5, // 6: Lagoon Teal
    ]

    /// All seven original liveries, in index order.
    public static let all: [AirLivery] = hexColors.enumerated().map {
        AirLivery(index: $0.offset, hexRGB: $0.element)
    }

    /// Normalizes any livery index (wrapping negatives and out-of-range values)
    /// into one of the seven colourways.
    public static func from(index: Int) -> AirLivery {
        let count = all.count
        let normalized = ((index % count) + count) % count
        return all[normalized]
    }

    /// Player-facing name of the original colourway.
    public func name(in language: DisplayLanguage) -> String {
        switch index {
        case 0: language.text("Sky Blue", "晴空藍")
        case 1: language.text("Seafoam Green", "湖水綠")
        case 2: language.text("Coral Red", "珊瑚紅")
        case 3: language.text("Deep Navy", "深海藍")
        case 4: language.text("Sunset Amber", "夕陽橘")
        case 5: language.text("Wisteria Violet", "紫藤紫")
        default: language.text("Lagoon Teal", "碧波青")
        }
    }
}

// MARK: - Spotted Livery Collection (4 × 7 = 28)

/// One spotted pair of aircraft type and original livery colourway.
public struct AirSpottedLivery: Hashable, Sendable, Identifiable {
    public let kind: Map3DAircraft.Kind
    public let livery: Int

    public var id: String { "\(kind.rawValue).\(livery)" }

    public init(kind: Map3DAircraft.Kind, livery: Int) {
        self.kind = kind
        self.livery = AirLivery.from(index: livery).index
    }
}

/// Player's spotted aircraft livery collection across all 4 aircraft types and
/// 7 original colourways (28 combinations total).
public struct AirSpotterCollection: Equatable, Sendable {
    public private(set) var spotted: Set<AirSpottedLivery>

    /// Total collectible combinations: 4 aircraft types × 7 original liveries.
    public static let totalCombinations = Map3DAircraft.Kind.allCases.count * AirLivery.all.count

    public init(spotted: Set<AirSpottedLivery> = []) {
        self.spotted = spotted
    }

    public var count: Int { spotted.count }

    public var isComplete: Bool { spotted.count >= Self.totalCombinations }

    public var progressFraction: Double {
        guard Self.totalCombinations > 0 else { return 0 }
        return Double(min(count, Self.totalCombinations)) / Double(Self.totalCombinations)
    }

    /// Records a sighting of `(kind, livery)`. Returns `true` when newly spotted.
    @discardableResult
    public mutating func record(kind: Map3DAircraft.Kind, livery: Int) -> Bool {
        spotted.insert(AirSpottedLivery(kind: kind, livery: livery)).inserted
    }

    /// Records a sighting from an aircraft state; ignores festive sleigh flights.
    @discardableResult
    public mutating func record(_ state: Map3DAircraft.State) -> Bool {
        guard state.flight.santa == nil else { return false }
        return record(kind: state.kind, livery: state.livery)
    }

    public func isSpotted(kind: Map3DAircraft.Kind, livery: Int) -> Bool {
        spotted.contains(AirSpottedLivery(kind: kind, livery: livery))
    }

    public func spottedCount(for kind: Map3DAircraft.Kind) -> Int {
        AirLivery.all.filter { isSpotted(kind: kind, livery: $0.index) }.count
    }

    public func progressText(in language: DisplayLanguage) -> String {
        language.text(
            "Spotted \(count) / \(Self.totalCombinations) liveries",
            "已目擊 \(count) / \(Self.totalCombinations) 款塗裝"
        )
    }

    public func kindProgressText(for kind: Map3DAircraft.Kind, in language: DisplayLanguage) -> String {
        let found = spottedCount(for: kind)
        let total = AirLivery.all.count
        return language.text("\(found)/\(total) colours", "\(found)/\(total) 色")
    }
}

/// Presentation-layer ``UserDefaults`` persistence for ``AirSpotterCollection``.
/// Never touches ``GameCore`` or save files.
public enum AirSpotterStore {
    public static let defaultsKey = "airSpotter.spottedLiveries.v1"

    public static func load(from defaults: UserDefaults = .standard) -> AirSpotterCollection {
        guard let tokens = defaults.stringArray(forKey: defaultsKey) else {
            return AirSpotterCollection()
        }
        var set: Set<AirSpottedLivery> = []
        for token in tokens {
            let parts = token.split(separator: ".", maxSplits: 1)
            guard parts.count == 2,
                  let kind = Map3DAircraft.Kind(rawValue: String(parts[0])),
                  let index = Int(parts[1]),
                  (0..<AirLivery.all.count).contains(index) else {
                continue
            }
            set.insert(AirSpottedLivery(kind: kind, livery: index))
        }
        return AirSpotterCollection(spotted: set)
    }

    public static func save(_ collection: AirSpotterCollection, to defaults: UserDefaults = .standard) {
        let tokens = collection.spotted.map(\.id).sorted()
        defaults.set(tokens, forKey: defaultsKey)
    }

    /// Records a sighting from `state`, saving only when it is newly discovered.
    @discardableResult
    public static func record(
        _ state: Map3DAircraft.State,
        in defaults: UserDefaults = .standard
    ) -> (collection: AirSpotterCollection, isNew: Bool) {
        var collection = load(from: defaults)
        let isNew = collection.record(state)
        if isNew { save(collection, to: defaults) }
        return (collection, isNew)
    }

    public static func reset(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: defaultsKey)
    }
}

// MARK: - Unified Flight Card

extension Map3DAircraft.Phase {
    /// Concise phase label for flight card badges (e.g. Takeoff / Approach / Taxiing).
    public func shortBadgeText(in language: DisplayLanguage) -> String {
        switch self {
        case .approach: language.text("Approach", "進場")
        case .landingRoll: language.text("Landing", "落地")
        case .taxiIn, .taxiOut: language.text("Taxiing", "滑行")
        case .parked: language.text("At Stand", "機位")
        case .pushBack: language.text("Pushback", "後推")
        case .lineUp: language.text("Line Up", "跑道頭")
        case .takeOffRoll: language.text("Takeoff", "起飛")
        case .climb: language.text("Climbing", "爬升")
        }
    }
}

/// Compact flight card displayed both when tapping an aircraft on the 3D map
/// (with a one-tap follow button) and in the screen corner during Airport TV
/// Spotter mode.
public struct AircraftFlightCard: Equatable, Sendable {
    public let state: Map3DAircraft.State
    public let aircraftName: String
    public let livery: AirLivery?
    public let liveryName: String?
    public let phaseText: String
    public let shortPhaseText: String
    public let airportName: String
    public let movementText: String
    public let isNewSighting: Bool
    public let spottedCount: Int
    public let totalLiveries: Int

    public static func make(
        from state: Map3DAircraft.State,
        in world: GameWorld,
        language: DisplayLanguage,
        isNewSighting: Bool = false,
        spottedCount: Int = 0
    ) -> AircraftFlightCard {
        if state.flight.santa != nil {
            let facts = SantaFlight.followFacts(of: state, in: language, speed: nil)
            return AircraftFlightCard(
                state: state,
                aircraftName: facts.name,
                livery: nil,
                liveryName: nil,
                phaseText: facts.stopText,
                shortPhaseText: state.flight.landing ? language.text("Landing", "降落") : language.text("Flying", "飛行中"),
                airportName: language.text("Rovaniemi Airport", "羅瓦涅米機場"),
                movementText: facts.directionText,
                isNewSighting: false,
                spottedCount: spottedCount,
                totalLiveries: AirSpotterCollection.totalCombinations
            )
        }

        let livery = AirLivery.from(index: state.livery)
        let baseLiveryName = livery.name(in: language)
        let liveryName: String
        let airportName: String

        if let leg = state.flight.leg, let window = AirFlightWindow.make(leg, in: world, language: language) {
            liveryName = language.text("Company · \(baseLiveryName)", "公司塗裝 · \(baseLiveryName)")
            airportName = "\(window.fromText) → \(window.toText)"
        } else {
            liveryName = baseLiveryName
            if let index = state.airport, world.airports.indices.contains(index) {
                airportName = world.airports[index].title(in: language)
            } else {
                airportName = language.text("Airport", "機場")
            }
        }

        let movementText = state.flight.landing
            ? language.text("Arrival", "進場降落")
            : language.text("Departure", "起飛離場")

        return AircraftFlightCard(
            state: state,
            aircraftName: state.kind.text(in: language),
            livery: livery,
            liveryName: liveryName,
            phaseText: state.phase.text(in: language),
            shortPhaseText: state.phase.shortBadgeText(in: language),
            airportName: airportName,
            movementText: movementText,
            isNewSighting: isNewSighting,
            spottedCount: spottedCount,
            totalLiveries: AirSpotterCollection.totalCombinations
        )
    }
}

// MARK: - Airport TV Spotter Mode

/// Deterministic rotation state machine for Airport TV Spotter mode.
/// Reuses ``FollowAircraft`` camera poses and automatically switches between
/// active landing, taking-off and taxiing flights.
public struct AirSpotterTV: Equatable, Sendable {
    public enum SwitchDecision: Equatable, Sendable {
        /// TV mode is turned off.
        case inactive
        /// Stay on the current flight (its live state may have updated phase).
        case stay(Map3DAircraft.State)
        /// Lock the follow camera onto this newly selected flight.
        case switchTo(Map3DAircraft.State)
        /// TV mode is on, waiting for an active flight to appear.
        case waiting
    }

    /// Default seconds to stay on one flight before auto-rotating to another.
    public static let defaultDwellSeconds: Double = 18
    /// Maximum recent flight IDs remembered so rotation cycles evenly.
    public static let maxRecentHistory = 8

    public private(set) var isActive: Bool
    public var dwellSeconds: Double
    public private(set) var currentFlight: Map3DAircraft.FlightID?
    public private(set) var elapsedOnCurrent: Double
    public private(set) var recentFlights: [Map3DAircraft.FlightID]
    public var airportFilter: Int?

    public init(
        isActive: Bool = false,
        dwellSeconds: Double = defaultDwellSeconds,
        airportFilter: Int? = nil
    ) {
        self.isActive = isActive
        self.dwellSeconds = max(1, dwellSeconds)
        self.currentFlight = nil
        self.elapsedOnCurrent = 0
        self.recentFlights = []
        self.airportFilter = airportFilter
    }

    /// Priority rank of an aircraft phase (smaller is higher priority for TV).
    /// Runway rolls come first, followed by approach/line-up, then taxi/pushback,
    /// then climb-out, and parked last.
    public static func phasePriority(_ phase: Map3DAircraft.Phase) -> Int {
        switch phase {
        case .takeOffRoll, .landingRoll: 0
        case .approach, .lineUp: 1
        case .taxiOut, .taxiIn, .pushBack: 2
        case .climb: 3
        case .parked: 4
        }
    }

    /// Starts TV Spotter mode and selects the best initial candidate if available.
    @discardableResult
    public mutating func start(candidates: [Map3DAircraft.State]) -> Map3DAircraft.State? {
        isActive = true
        currentFlight = nil
        elapsedOnCurrent = 0
        recentFlights = []
        guard let picked = pickNext(from: filtered(candidates), excluding: nil) else {
            return nil
        }
        select(picked.flight)
        return picked
    }

    /// Stops TV Spotter mode and clears tracking state.
    public mutating func stop() {
        isActive = false
        currentFlight = nil
        elapsedOnCurrent = 0
        recentFlights = []
    }

    /// Advances the rotation clock by `deltaSeconds` given the active followable
    /// aircraft `candidates`. Switches immediately if the current aircraft left
    /// the scene (parked or climbed out), or rotates after `dwellSeconds`.
    public mutating func step(
        by deltaSeconds: Double,
        candidates: [Map3DAircraft.State]
    ) -> SwitchDecision {
        guard isActive else { return .inactive }
        let pool = filtered(candidates)
        guard !pool.isEmpty else {
            currentFlight = nil
            elapsedOnCurrent = 0
            return .waiting
        }

        if let current = currentFlight, let live = pool.first(where: { $0.flight == current }) {
            elapsedOnCurrent += max(0, deltaSeconds)
            if elapsedOnCurrent >= dwellSeconds {
                if pool.count > 1, let next = pickNext(from: pool, excluding: current) {
                    select(next.flight)
                    return .switchTo(next)
                }
                elapsedOnCurrent = 0
            }
            return .stay(live)
        }

        guard let next = pickNext(from: pool, excluding: currentFlight) else {
            currentFlight = nil
            elapsedOnCurrent = 0
            return .waiting
        }
        select(next.flight)
        return .switchTo(next)
    }

    /// Immediately switches to the next active flight (manual "Next" button).
    @discardableResult
    public mutating func nextFlight(candidates: [Map3DAircraft.State]) -> Map3DAircraft.State? {
        guard isActive else { return nil }
        let pool = filtered(candidates)
        guard !pool.isEmpty else {
            currentFlight = nil
            elapsedOnCurrent = 0
            return nil
        }
        guard let next = pickNext(from: pool, excluding: currentFlight) else { return nil }
        select(next.flight)
        return next
    }

    /// Picks the best next candidate from `candidates`:
    /// 1. Prefers candidates not in `recentFlights` and not equal to `current`.
    /// 2. If all candidates were recently visited, prefers any candidate other
    ///    than `current` before falling back to `current`.
    /// 3. Breaks ties by ``phasePriority(_:)`` then deterministic flight ID order.
    public func pickNext(
        from candidates: [Map3DAircraft.State],
        excluding current: Map3DAircraft.FlightID?
    ) -> Map3DAircraft.State? {
        guard !candidates.isEmpty else { return nil }
        let recent = Set(recentFlights)
        let fresh = candidates.filter { $0.flight != current && !recent.contains($0.flight) }
        let pool: [Map3DAircraft.State]
        if !fresh.isEmpty {
            pool = fresh
        } else {
            let others = candidates.filter { $0.flight != current }
            pool = others.isEmpty ? candidates : others
        }
        return pool.min(by: Self.isHigherPriority)
    }

    // MARK: - Copy Helpers

    public static func title(in language: DisplayLanguage) -> String {
        language.text("Spotter TV", "賞機 TV")
    }

    public static func waitingText(in language: DisplayLanguage) -> String {
        language.text("Waiting for next takeoff or landing…", "等候下一班起降或滑行航班…")
    }

    public static func nextButtonTitle(in language: DisplayLanguage) -> String {
        language.text("Next", "換一班")
    }

    public static func followButtonTitle(in language: DisplayLanguage) -> String {
        language.text("Follow", "跟機")
    }

    // MARK: - Private

    private func filtered(_ candidates: [Map3DAircraft.State]) -> [Map3DAircraft.State] {
        let active = candidates.filter { $0.phase != .parked }
        guard let airportFilter else { return active }
        let matching = active.filter { $0.airport == airportFilter }
        return matching.isEmpty ? active : matching
    }

    private mutating func select(_ flight: Map3DAircraft.FlightID) {
        currentFlight = flight
        elapsedOnCurrent = 0
        recentFlights.removeAll { $0 == flight }
        recentFlights.append(flight)
        if recentFlights.count > Self.maxRecentHistory {
            recentFlights.removeFirst(recentFlights.count - Self.maxRecentHistory)
        }
    }

    static func isHigherPriority(_ lhs: Map3DAircraft.State, _ rhs: Map3DAircraft.State) -> Bool {
        let lp = phasePriority(lhs.phase)
        let rp = phasePriority(rhs.phase)
        if lp != rp { return lp < rp }
        return compareFlightID(lhs.flight, rhs.flight)
    }

    static func compareFlightID(_ lhs: Map3DAircraft.FlightID, _ rhs: Map3DAircraft.FlightID) -> Bool {
        if lhs.field != rhs.field { return lhs.field < rhs.field }
        if lhs.hours != rhs.hours { return lhs.hours < rhs.hours }
        if lhs.landing != rhs.landing { return lhs.landing && !rhs.landing }
        if lhs.index != rhs.index { return lhs.index < rhs.index }
        let lLeg = lhs.leg?.route.rawValue ?? -1
        let rLeg = rhs.leg?.route.rawValue ?? -1
        if lLeg != rLeg { return lLeg < rLeg }
        let lSanta = lhs.santa ?? -1
        let rSanta = rhs.santa ?? -1
        return lSanta < rSanta
    }
}

// MARK: - Active Followable Aircraft Listing

extension Map3DAircraft.Laid {
    /// All followable aircraft currently landing, taking off or taxiing over
    /// the map at `second`, sorted deterministically by TV Spotter priority.
    /// Returns empty when `still` (Reduce Motion) or `traffic == nil`.
    public func followableAircraft(
        second: Double,
        traffic: Map3DAircraft.Traffic?,
        still: Bool = false
    ) -> [Map3DAircraft.Followed] {
        guard !still, traffic != nil else { return [] }
        let items: [Map3DAircraft.Followed] = aircraft(second: second, traffic: traffic, still: false)
            .compactMap { drawn in
                guard Map3DAircraft.canFollow(drawn), isOverMap(drawn.ground), let flight = drawn.flight else {
                    return nil
                }
                return Map3DAircraft.Followed(flight: flight, drawn: drawn, airport: airport(of: flight))
            }
        return items.sorted { AirSpotterTV.isHigherPriority($0.state, $1.state) }
    }
}

// MARK: - AirCollection Copy for Spotted Liveries

extension AirCollection {
    /// Section header for the spotted liveries matrix on the aircraft collection page.
    public static func spottedLiveriesTitle(in language: DisplayLanguage) -> String {
        language.text("Spotted Liveries", "目擊塗裝收集")
    }

    /// Helper footer note for the spotted liveries matrix (no airline names).
    public static func spottedLiveriesNote(in language: DisplayLanguage) -> String {
        language.text(
            "Tap planes on the 3D map or turn on Spotter TV to collect all 4 types across 7 original colourways.",
            "在 3D 地圖點選飛機或開啟賞機 TV，就能收集 4 種機型 × 7 款原創塗裝。"
        )
    }
}
