// Decision 1485 (SHINKANSEN-FLEET-DEPOT-OPERATIONS-SPEC): the Tokaido,
// Sanyo and Kyushu Shinkansen's formations, which section and which border
// portal each may run through, the depots along Tokyo–Hakata (and Kyushu's
// two) with their track groups, and the overnight stabling balance between
// the last trains in (23:00–24:00) and the first out (06:00–07:00).
//
// Data and checks only: nothing here lays track, sells a line, changes a
// timetable, a map pack, a save or GameCore. The wiring that does reads
// these tables; `ShinkansenFleetDepotTests` holds them to
// `tools/japan-corridor/shinkansen_fleet_depot_spec.json` row by row, and
// `tools/japan-corridor/shinkansen_fleet_depot_contracts.py --check` reads
// this file back against the same JSON.
//
// A track count with only one public source is `publicSingleSource`; one
// with none is `pending` and has no number. Neither is guessed: a group
// whose length or count is unknown takes no train in
// ``ShinkansenFleetDepotSpec/assignOvernightStabling(demands:depotID:)``.

import Foundation
import GameCore

/// The four Shinkansen sections the corridor joins, west of Tokyo.
enum ShinkansenCorridorSection: String, CaseIterable, Codable, Hashable, Sendable {
    case tokaido
    case sanyo
    case kyushu
    case nishiKyushu
}

/// How long a platform a formation of `cars` cars needs.
struct ShinkansenPlatformRequirement: Codable, Hashable, Sendable {
    var cars: Int
    var meters: Int

    init(_ cars: Int, _ meters: Int) {
        self.cars = cars
        self.meters = meters
    }
}

/// One section: the regions it runs through, its top speed, how many cars
/// its platforms take and which formation lengths may run on it.
struct ShinkansenSectionSpec: Codable, Hashable, Sendable {
    var id: ShinkansenCorridorSection
    var nameJA: String
    /// The game's system (``TrackGauge/ofRealLine(_:)``'s names).
    var systemID: String
    /// The network within `systemID`, where the system has more than one.
    var network: String?
    var endsJA: [String]
    var regions: [RegionID]
    var maxKmh: Int
    /// How many cars its platforms are built for.
    var platformCars: Int
    /// The formation lengths it may run; the Tokaido's only sixteen.
    var allowedCars: [Int]
    /// The ``BorderPortalCatalog`` portals on it.
    var portalIDs: [String]
}

/// A formation's top speed on one section.
struct ShinkansenSectionSpeed: Codable, Hashable, Sendable {
    var section: ShinkansenCorridorSection
    var kmh: Int

    init(_ section: ShinkansenCorridorSection, _ kmh: Int) {
        self.section = section
        self.kmh = kmh
    }
}

/// Which 3D model draws a formation: one the game has, or one still to be
/// made (with the model drawn for it until then, if any).
enum ShinkansenModelAssignment: Codable, Hashable, Sendable {
    case inGame(key: String)
    case pendingNewModel(proposedKey: String, standInKey: String?)

    /// The key the game draws it with today.
    var drawnKey: String? {
        switch self {
        case let .inGame(key): key
        case let .pendingNewModel(_, standInKey): standInKey
        }
    }
}

/// One formation of the corridor.
struct ShinkansenFormationSpec: Codable, Hashable, Sendable {
    var id: String
    var series: String
    var cars: Int
    /// From coupler to coupler, in tenths of a metre.
    var lengthDecimetres: Int
    var topKmh: Int
    /// The sections it may run on, each with its top speed there; any
    /// other section is closed to it.
    var speeds: [ShinkansenSectionSpeed]
    var services: [String]
    var operatorsJA: [String]
    var model: ShinkansenModelAssignment

    func speed(on section: ShinkansenCorridorSection) -> Int? {
        speeds.first { $0.section == section }?.kmh
    }
}

/// A border portal of ``BorderPortalCatalog`` as the corridor uses it.
struct ShinkansenPortalRule: Codable, Hashable, Sendable {
    var portalID: String
    var section: ShinkansenCorridorSection
    var fromRegion: RegionID
    var toRegion: RegionID
    var handoverKmh: Int
}

/// What a depot's track group is for.
enum ShinkansenTrackGroupKind: String, CaseIterable, Codable, Hashable, Sendable {
    case arrivalDeparture
    case stabling
    /// Inspection tracks: never counted for the night.
    case inspection
}

/// Where a track count comes from.
enum ShinkansenTrackCountSource: String, CaseIterable, Codable, Hashable, Sendable {
    case publicSingleSource = "public-single-source"
    case pending
}

/// A group of a depot's tracks of one length and use.
struct ShinkansenTrackGroup: Codable, Hashable, Sendable {
    var id: String
    var kind: ShinkansenTrackGroupKind
    /// The longest formation one track takes; `nil` while unknown.
    var maxCars: Int?
    /// How many tracks; `nil` while unknown.
    var tracks: Int?
    var trackNumbers: [Int]?
    var source: ShinkansenTrackCountSource

    /// It may hold a train overnight at all.
    var holdsTrains: Bool { kind != .inspection }

    /// Its length and count are both known: trains can be placed on it.
    var isPlaceable: Bool { holdsTrains && maxCars != nil && tracks != nil }

    /// It takes `cars`-car sets but how many tracks it has is not known.
    func isPendingCapacity(for cars: Int) -> Bool {
        guard holdsTrains, let maxCars, tracks == nil else { return false }
        return cars <= maxCars
    }
}

/// One depot and its track groups.
struct ShinkansenDepotSpec: Codable, Hashable, Sendable {
    var id: String
    var nameJA: String
    var operatorJA: String
    var region: RegionID
    /// The sections its trains come from: a formation closed to all of
    /// them is never stabled here.
    var sections: [ShinkansenCorridorSection]
    var accessJA: String
    var trackGroups: [ShinkansenTrackGroup]
}

/// A number of sets of one formation.
struct ShinkansenStablingDemand: Codable, Hashable, Sendable {
    var formationID: String
    var sets: Int

    init(_ formationID: String, _ sets: Int) {
        self.formationID = formationID
        self.sets = sets
    }
}

/// Sets of one formation placed on one track group.
struct ShinkansenStablingAssignment: Codable, Hashable, Sendable {
    var formationID: String
    var trackGroupID: String
    var sets: Int
}

/// Where a depot's sets spend the night, in the order they were placed.
struct ShinkansenStablingPlan: Codable, Hashable, Sendable {
    var depotID: String
    var assignments: [ShinkansenStablingAssignment]
}

/// Why sets could not be placed.
enum ShinkansenStablingError: Error, Codable, Hashable, Sendable {
    case unknownDepot(depotID: String)
    case unknownFormation(formationID: String)
    case invalidDemand(formationID: String, sets: Int)
    case formationNotServed(formationID: String, depotID: String)
    /// Every known track that takes the formation is full.
    case insufficientCapacity(formationID: String, unplacedSets: Int)
    /// The known tracks are full, but a group that takes it has no count yet.
    case capacityPending(formationID: String, unplacedSets: Int)
}

/// Tracks a depot needs for sets of `cars` cars.
struct ShinkansenTrackNeed: Codable, Hashable, Sendable {
    var cars: Int
    var tracks: Int

    init(_ cars: Int, _ tracks: Int) {
        self.cars = cars
        self.tracks = tracks
    }
}

/// What the contract expects of a depot's night.
enum ShinkansenBalanceExpectation: String, Codable, Hashable, Sendable {
    case balanced
    case pending
}

/// The sets one depot takes in at the end of the day and sends out at its
/// start (the game's own baseline, not the real operating count).
struct ShinkansenOvernightBalance: Codable, Hashable, Sendable {
    var depotID: String
    var expected: ShinkansenBalanceExpectation
    var lastInbound: [ShinkansenStablingDemand]
    var firstOutbound: [ShinkansenStablingDemand]
}

/// What a depot's night comes to.
enum ShinkansenBalanceOutcome: Codable, Hashable, Sendable {
    case balanced(ShinkansenStablingPlan)
    /// Not decidable until the depot's track counts are known; it needs at
    /// least these tracks.
    case pending(requiredMinimumTracks: [ShinkansenTrackNeed])
    /// The sets in and the sets out differ for this formation.
    case notConserved(formationID: String)
    case failed(ShinkansenStablingError)
}

/// A window of the day, in minutes after midnight (`end` may be 1440).
struct ShinkansenServiceWindow: Codable, Hashable, Sendable {
    var startMinute: Int
    var endMinute: Int
}

/// Something the contract leaves open.
struct ShinkansenPendingItem: Codable, Hashable, Sendable {
    var id: String
    var scope: String
}

/// Decision 1485's contract: formations, sections, portals, depots and the
/// overnight balance, with the checks that hold them together.
struct ShinkansenFleetDepotSpec: Codable, Hashable, Sendable {
    var gaugeMillimetres: Int
    var platformRequirements: [ShinkansenPlatformRequirement]
    var tokaidoUniformCars: Int
    var sections: [ShinkansenSectionSpec]
    var formations: [ShinkansenFormationSpec]
    var portals: [ShinkansenPortalRule]
    var depots: [ShinkansenDepotSpec]
    var lastInboundWindow: ShinkansenServiceWindow
    var firstOutboundWindow: ShinkansenServiceWindow
    var overnight: [ShinkansenOvernightBalance]
    var pendingItems: [ShinkansenPendingItem]

    // MARK: - Lookups

    func section(_ id: ShinkansenCorridorSection) -> ShinkansenSectionSpec? {
        sections.first { $0.id == id }
    }

    func formation(id: String) -> ShinkansenFormationSpec? {
        formations.first { $0.id == id }
    }

    func depot(id: String) -> ShinkansenDepotSpec? {
        depots.first { $0.id == id }
    }

    /// The track group named `id` and its depot.
    func trackGroup(id: String) -> (depot: ShinkansenDepotSpec, group: ShinkansenTrackGroup)? {
        for depot in depots {
            if let group = depot.trackGroups.first(where: { $0.id == id }) { return (depot, group) }
        }
        return nil
    }

    // MARK: - Running

    /// The formation may run on `section`: the section is listed for it and
    /// takes its length.
    func canOperate(formationID: String, onSection section: ShinkansenCorridorSection) -> Bool {
        guard let formation = self.formation(id: formationID), let spec = self.section(section),
              formation.speed(on: section) != nil
        else { return false }
        return spec.allowedCars.contains(formation.cars) && formation.cars <= spec.platformCars
    }

    /// The formation may run somewhere in `region`.
    func canOperate(formationID: String, in region: RegionID) -> Bool {
        maxSpeedKmh(formationID: formationID, in: region) != nil
    }

    /// Its top speed in `region`: the fastest of the sections there it may
    /// run on, `nil` when it may run on none.
    func maxSpeedKmh(formationID: String, in region: RegionID) -> Int? {
        guard let formation = self.formation(id: formationID) else { return nil }
        return sections
            .filter { $0.regions.contains(region) && canOperate(formationID: formationID, onSection: $0.id) }
            .compactMap { formation.speed(on: $0.id) }
            .max()
    }

    /// The formation may pass the ``BorderPortalCatalog`` portal `portalID`.
    func canCross(formationID: String, portalID: String) -> Bool {
        handoverSpeedKmh(formationID: formationID, portalID: portalID) != nil
    }

    /// How fast it passes the portal: its own top speed on the portal's
    /// section, no faster than the portal's handover limit; `nil` when it
    /// may not pass.
    func handoverSpeedKmh(formationID: String, portalID: String) -> Int? {
        guard let portal = BorderPortalCatalog.portal(id: portalID),
              let rule = portals.first(where: { $0.portalID == portalID }),
              let section = self.section(rule.section),
              portal.systemIDs.contains(section.systemID),
              section.regions.contains(portal.fromRegion), section.regions.contains(portal.toRegion),
              canOperate(formationID: formationID, onSection: rule.section),
              let kmh = self.formation(id: formationID)?.speed(on: rule.section)
        else { return nil }
        return min(kmh, Int(portal.handoverSpeedLimitKmh))
    }

    // MARK: - Stabling

    /// The depot takes the formation at all: it runs on one of the
    /// depot's sections.
    func serves(_ depot: ShinkansenDepotSpec, formationID: String) -> Bool {
        depot.sections.contains { canOperate(formationID: formationID, onSection: $0) }
    }

    /// The formation may spend the night on the track group `groupID`: the
    /// group holds trains, its length is known and long enough, and its
    /// depot serves the formation.
    func canStable(formationID: String, inTrackGroup groupID: String) -> Bool {
        guard let formation = self.formation(id: formationID), let found = trackGroup(id: groupID),
              found.group.holdsTrains, let maxCars = found.group.maxCars
        else { return false }
        return formation.cars <= maxCars && serves(found.depot, formationID: formationID)
    }

    /// Places the sets on the depot's tracks, one set a track: the longest
    /// formations first; each set on the shortest group that takes it
    /// (eight-car sets on eight-car tracks before borrowing sixteen-car
    /// ones), groups of one length in their order. A set never goes on a
    /// shorter track, on an inspection track or on a group whose length or
    /// count is unknown.
    func assignOvernightStabling(
        demands: [ShinkansenStablingDemand], depotID: String
    ) -> Result<ShinkansenStablingPlan, ShinkansenStablingError> {
        guard let depot = self.depot(id: depotID) else { return .failure(.unknownDepot(depotID: depotID)) }
        var sized: [(demand: ShinkansenStablingDemand, cars: Int)] = []
        for demand in demands {
            guard let formation = self.formation(id: demand.formationID) else {
                return .failure(.unknownFormation(formationID: demand.formationID))
            }
            guard demand.sets >= 0 else {
                return .failure(.invalidDemand(formationID: demand.formationID, sets: demand.sets))
            }
            guard serves(depot, formationID: demand.formationID) else {
                return .failure(.formationNotServed(formationID: demand.formationID, depotID: depotID))
            }
            sized.append((demand, formation.cars))
        }
        // A stable sort: longest first, the given order within one length.
        let ordered = sized.enumerated()
            .sorted { $0.element.cars != $1.element.cars ? $0.element.cars > $1.element.cars : $0.offset < $1.offset }
            .map(\.element)
        let placeable = depot.trackGroups.enumerated()
            .filter { $0.element.isPlaceable }
            .sorted { ($0.element.maxCars ?? 0, $0.offset) < ($1.element.maxCars ?? 0, $1.offset) }
            .map(\.element)
        var free = placeable.map { $0.tracks ?? 0 }
        var assignments: [ShinkansenStablingAssignment] = []
        for (demand, cars) in ordered {
            var remaining = demand.sets
            for (index, group) in placeable.enumerated() where remaining > 0 && cars <= (group.maxCars ?? 0) {
                let taken = min(remaining, free[index])
                guard taken > 0 else { continue }
                free[index] -= taken
                remaining -= taken
                assignments.append(.init(formationID: demand.formationID, trackGroupID: group.id, sets: taken))
            }
            if remaining > 0 {
                let pending = depot.trackGroups.contains { $0.isPendingCapacity(for: cars) }
                return .failure(pending
                    ? .capacityPending(formationID: demand.formationID, unplacedSets: remaining)
                    : .insufficientCapacity(formationID: demand.formationID, unplacedSets: remaining))
            }
        }
        return .success(ShinkansenStablingPlan(depotID: depotID, assignments: assignments))
    }

    /// The tracks `demands` need, by length, longest first.
    func requiredMinimumTracks(_ demands: [ShinkansenStablingDemand]) -> [ShinkansenTrackNeed] {
        var byCars: [Int: Int] = [:]
        for demand in demands {
            guard let cars = self.formation(id: demand.formationID)?.cars else { continue }
            byCars[cars, default: 0] += demand.sets
        }
        return byCars.keys.sorted(by: >).compactMap { cars in
            let tracks = byCars[cars] ?? 0
            return tracks > 0 ? ShinkansenTrackNeed(cars, tracks) : nil
        }
    }

    /// The depot's night: every formation's sets in equal its sets out,
    /// and the morning's sets fit its tracks.
    func balance(of night: ShinkansenOvernightBalance) -> ShinkansenBalanceOutcome {
        func totals(_ demands: [ShinkansenStablingDemand]) -> [String: Int] {
            demands.reduce(into: [:]) { $0[$1.formationID, default: 0] += $1.sets }
        }
        let inbound = totals(night.lastInbound), outbound = totals(night.firstOutbound)
        let ids = (night.lastInbound + night.firstOutbound).map(\.formationID)
        for id in ids where inbound[id, default: 0] != outbound[id, default: 0] {
            return .notConserved(formationID: id)
        }
        switch assignOvernightStabling(demands: night.firstOutbound, depotID: night.depotID) {
        case let .success(plan): return .balanced(plan)
        case .failure(.capacityPending): return .pending(requiredMinimumTracks: requiredMinimumTracks(night.firstOutbound))
        case let .failure(error): return .failed(error)
        }
    }

    // MARK: - Invariants

    /// Every 3D model key the contract may name as drawn today.
    static let knownModelKeys: Set<String> = [
        Map3DN700S.key, Map3DKyushuN700.key, Map3DShinkansen500.key, Map3DN700SKamome.key,
        Map3DKyushu800.key, Map3DSeries700.key,
    ]

    /// The regions of the corridor.
    static let corridorRegions: [RegionID] = [.jpTokyo, .jpNagoya, .jpKansai, .jpSanyo, .fukuoka]

    /// What is wrong with the contract; empty when nothing is.
    func validateAllInvariants() -> [String] {
        var problems: [String] = []
        func unique(_ names: [String], _ what: String) {
            var seen: Set<String> = []
            for name in names {
                if !seen.insert(name).inserted { problems.append("\(what) \(name) appears twice") }
            }
        }
        unique(sections.map(\.id.rawValue), "section")
        unique(formations.map(\.id), "formation")
        unique(depots.map(\.id), "depot")
        unique(depots.flatMap(\.trackGroups).map(\.id), "track group")
        unique(portals.map(\.portalID), "portal")
        unique(pendingItems.map(\.id), "pending item")
        if gaugeMillimetres != 1435 { problems.append("gauge \(gaugeMillimetres) is not 1435") }

        // Sections.
        for id in ShinkansenCorridorSection.allCases where self.section(id) == nil {
            problems.append("section \(id.rawValue) is missing")
        }
        for section in sections {
            if section.regions.isEmpty { problems.append("\(section.id.rawValue) has no region") }
            if let wrong = section.allowedCars.first(where: { $0 > section.platformCars }) {
                problems.append("\(section.id.rawValue) allows \(wrong) cars on \(section.platformCars)-car platforms")
            }
            if !platformRequirements.contains(where: { $0.cars == section.platformCars }) {
                problems.append("\(section.id.rawValue): no platform length for \(section.platformCars) cars")
            }
            for portalID in section.portalIDs where !portals.contains(where: { $0.portalID == portalID && $0.section == section.id }) {
                problems.append("\(section.id.rawValue) lists \(portalID) without a rule")
            }
        }
        if let tokaido = self.section(.tokaido), tokaido.allowedCars != [tokaidoUniformCars] {
            problems.append("tokaido must run only \(tokaidoUniformCars)-car sets, allows \(tokaido.allowedCars)")
        }

        // Formations.
        for formation in formations {
            let name = formation.id
            if let requirement = platformRequirements.first(where: { $0.cars == formation.cars }) {
                if formation.lengthDecimetres > requirement.meters * 10 {
                    problems.append("\(name) is longer than its \(requirement.meters) m platform")
                }
            } else {
                problems.append("\(name): no platform length for \(formation.cars) cars")
            }
            if formation.speeds.isEmpty { problems.append("\(name) runs on no section") }
            unique(formation.speeds.map { "\(name)/\($0.section.rawValue)" }, "speed")
            for speed in formation.speeds {
                guard let section = self.section(speed.section) else { continue }
                if speed.kmh > formation.topKmh { problems.append("\(name) over its top speed on \(speed.section.rawValue)") }
                if speed.kmh > section.maxKmh { problems.append("\(name) over \(speed.section.rawValue)'s \(section.maxKmh) km/h") }
                if !canOperate(formationID: name, onSection: speed.section) {
                    problems.append("\(name) is listed on \(speed.section.rawValue) but does not fit it")
                }
            }
            switch formation.model {
            case let .inGame(key):
                if !Self.knownModelKeys.contains(key) { problems.append("\(name): no model \(key)") }
            case let .pendingNewModel(proposed, standIn):
                if Self.knownModelKeys.contains(proposed) { problems.append("\(name): \(proposed) already exists") }
                if let standIn, !Self.knownModelKeys.contains(standIn) { problems.append("\(name): no stand-in \(standIn)") }
                if !pendingItems.contains(where: { $0.scope == name }) { problems.append("\(name): model not in pendingItems") }
            }
            if formation.cars != tokaidoUniformCars, canOperate(formationID: name, onSection: .tokaido) {
                problems.append("\(name) (\(formation.cars) cars) may run on the Tokaido")
            }
            if !depots.contains(where: { depot in depot.trackGroups.contains { canStable(formationID: name, inTrackGroup: $0.id) } }) {
                problems.append("\(name) has no depot track that takes it")
            }
        }

        // Portals, against GameCore's catalog.
        for rule in portals {
            guard let portal = BorderPortalCatalog.portal(id: rule.portalID) else {
                problems.append("\(rule.portalID) is not in BorderPortalCatalog")
                continue
            }
            if portal.fromRegion != rule.fromRegion || portal.toRegion != rule.toRegion {
                problems.append("\(rule.portalID) joins other regions in BorderPortalCatalog")
            }
            if Int(portal.handoverSpeedLimitKmh) != rule.handoverKmh {
                problems.append("\(rule.portalID) hands over at \(portal.handoverSpeedLimitKmh) km/h in BorderPortalCatalog")
            }
            if let section = self.section(rule.section) {
                if !portal.systemIDs.contains(section.systemID) { problems.append("\(rule.portalID) is not on \(section.systemID)") }
                if !section.regions.contains(rule.fromRegion) || !section.regions.contains(rule.toRegion) {
                    problems.append("\(rule.portalID) leaves \(rule.section.rawValue)'s regions")
                }
                if !section.portalIDs.contains(rule.portalID) { problems.append("\(rule.section.rawValue) does not list \(rule.portalID)") }
            }
        }
        let systems = Set(sections.map(\.systemID))
        for portal in BorderPortalCatalog.all
        where !Set(portal.systemIDs).isDisjoint(with: systems) && !portals.contains(where: { $0.portalID == portal.id }) {
            problems.append("\(portal.id) has no rule")
        }

        // Depots.
        let regions = Set(Self.corridorRegions)
        for region in Self.corridorRegions where !depots.contains(where: { $0.region == region }) {
            problems.append("\(region.rawValue) has no depot")
        }
        for depot in depots {
            if !regions.contains(depot.region) { problems.append("\(depot.id) is outside the corridor") }
            if !depot.sections.contains(where: { self.section($0)?.regions.contains(depot.region) == true }) {
                problems.append("\(depot.id) is in \(depot.region.rawValue), off its sections")
            }
            let longest = depot.sections.compactMap { self.section($0)?.platformCars }.max() ?? 0
            for group in depot.trackGroups {
                if let maxCars = group.maxCars, maxCars > longest {
                    problems.append("\(group.id) takes \(maxCars) cars, longer than its sections run")
                }
                if let numbers = group.trackNumbers, numbers.count != group.tracks {
                    problems.append("\(group.id) numbers \(numbers.count) tracks, counts \(group.tracks.map { String($0) } ?? "none")")
                }
                if (group.tracks == nil) != (group.source == .pending) {
                    problems.append("\(group.id): a count must be pending exactly when it is unknown")
                }
                if group.holdsTrains, group.maxCars == nil || group.tracks == nil,
                   !pendingItems.contains(where: { $0.scope == group.id }) {
                    problems.append("\(group.id) is unknown but not in pendingItems")
                }
            }
        }

        // The night.
        if !(0...1440).contains(lastInboundWindow.startMinute) || lastInboundWindow.endMinute > 1440
            || lastInboundWindow.startMinute >= lastInboundWindow.endMinute
            || firstOutboundWindow.startMinute >= firstOutboundWindow.endMinute
            || firstOutboundWindow.endMinute > lastInboundWindow.startMinute {
            problems.append("the last-in and first-out windows are out of order")
        }
        unique(overnight.map(\.depotID), "overnight depot")
        for night in overnight {
            guard self.depot(id: night.depotID) != nil else {
                problems.append("overnight names no depot \(night.depotID)")
                continue
            }
            switch (balance(of: night), night.expected) {
            case (.balanced, .balanced), (.pending, .pending): break
            case let (outcome, expected): problems.append("\(night.depotID) is \(outcome), expected \(expected.rawValue)")
            }
        }
        return problems
    }
}

// MARK: - The contract

extension ShinkansenFleetDepotSpec {
    /// Decision 1485's contract, as `tools/japan-corridor/shinkansen_fleet_depot_spec.json` has it.
    static let standard = ShinkansenFleetDepotSpec(
        gaugeMillimetres: 1435,
        platformRequirements: [.init(6, 160), .init(8, 210), .init(16, 410)],
        tokaidoUniformCars: 16,
        sections: [
            ShinkansenSectionSpec(
                id: .tokaido, nameJA: "東海道新幹線", systemID: "tokaidoshinkansen", network: nil, endsJA: ["東京", "新大阪"],
                regions: [.jpTokyo, .jpNagoya, .jpKansai], maxKmh: 285, platformCars: 16, allowedCars: [16],
                portalIDs: ["portal-tokaido-east", "portal-tokaido-central"]
            ),
            ShinkansenSectionSpec(
                id: .sanyo, nameJA: "山陽新幹線", systemID: "sanyoshinkansen", network: nil, endsJA: ["新大阪", "博多"],
                regions: [.jpKansai, .jpSanyo, .fukuoka], maxKmh: 300, platformCars: 16, allowedCars: [8, 16],
                portalIDs: ["portal-sanyo-kansai", "portal-kanmon"]
            ),
            ShinkansenSectionSpec(
                id: .kyushu, nameJA: "九州新幹線（鹿児島ルート）", systemID: "kyushushinkansen", network: "KS", endsJA: ["博多", "鹿児島中央"],
                regions: [.fukuoka], maxKmh: 260, platformCars: 8, allowedCars: [6, 8],
                portalIDs: []
            ),
            ShinkansenSectionSpec(
                id: .nishiKyushu, nameJA: "西九州新幹線", systemID: "kyushushinkansen", network: "NK", endsJA: ["武雄温泉", "長崎"],
                regions: [.fukuoka], maxKmh: 260, platformCars: 6, allowedCars: [6],
                portalIDs: []
            ),
        ],
        formations: [
            ShinkansenFormationSpec(
                id: "n700s-16", series: "N700S", cars: 16, lengthDecimetres: 4047, topKmh: 300,
                speeds: [.init(.tokaido, 285), .init(.sanyo, 300)],
                services: ["のぞみ", "ひかり", "こだま"], operatorsJA: ["JR東海", "JR西日本"],
                model: .inGame(key: "n700s")
            ),
            ShinkansenFormationSpec(
                id: "n700a-16", series: "N700A", cars: 16, lengthDecimetres: 4047, topKmh: 300,
                speeds: [.init(.tokaido, 285), .init(.sanyo, 300)],
                services: ["のぞみ", "ひかり", "こだま"], operatorsJA: ["JR東海", "JR西日本"],
                model: .pendingNewModel(proposedKey: "n700a", standInKey: "n700s")
            ),
            ShinkansenFormationSpec(
                id: "n700-7000-8000", series: "N700 7000/8000", cars: 8, lengthDecimetres: 2047, topKmh: 300,
                speeds: [.init(.sanyo, 300), .init(.kyushu, 260)],
                services: ["みずほ", "さくら", "つばめ"], operatorsJA: ["JR西日本", "JR九州"],
                model: .inGame(key: "kyushuN700")
            ),
            ShinkansenFormationSpec(
                id: "700-7000", series: "700 7000", cars: 8, lengthDecimetres: 2047, topKmh: 285,
                speeds: [.init(.sanyo, 285)],
                services: ["ひかりレールスター", "こだま"], operatorsJA: ["JR西日本"],
                model: .pendingNewModel(proposedKey: "series700RailStar", standInKey: "series700")
            ),
            ShinkansenFormationSpec(
                id: "500-v", series: "500 V", cars: 8, lengthDecimetres: 2040, topKmh: 285,
                speeds: [.init(.sanyo, 285)],
                services: ["こだま"], operatorsJA: ["JR西日本"],
                model: .inGame(key: "shinkansen500")
            ),
            ShinkansenFormationSpec(
                id: "n700s-8000-kamome", series: "N700S 8000", cars: 6, lengthDecimetres: 1547, topKmh: 260,
                speeds: [.init(.nishiKyushu, 260)],
                services: ["かもめ"], operatorsJA: ["JR九州"],
                model: .inGame(key: "n700sKamome")
            ),
            ShinkansenFormationSpec(
                id: "800-6", series: "800", cars: 6, lengthDecimetres: 1547, topKmh: 260,
                speeds: [.init(.kyushu, 260)],
                services: ["つばめ"], operatorsJA: ["JR九州"],
                model: .inGame(key: "kyushu800")
            ),
        ],
        portals: [
            ShinkansenPortalRule(portalID: "portal-tokaido-east", section: .tokaido, fromRegion: .jpNagoya, toRegion: .jpTokyo, handoverKmh: 285),
            ShinkansenPortalRule(portalID: "portal-tokaido-central", section: .tokaido, fromRegion: .jpKansai, toRegion: .jpNagoya, handoverKmh: 285),
            ShinkansenPortalRule(portalID: "portal-sanyo-kansai", section: .sanyo, fromRegion: .jpSanyo, toRegion: .jpKansai, handoverKmh: 275),
            ShinkansenPortalRule(portalID: "portal-kanmon", section: .sanyo, fromRegion: .fukuoka, toRegion: .jpSanyo, handoverKmh: 300),
        ],
        depots: [
            ShinkansenDepotSpec(
                id: "oi", nameJA: "東京仕業検査車両所（大井車両基地）", operatorJA: "JR東海", region: .jpTokyo, sections: [.tokaido],
                accessJA: "品川以南自本線分岐的回送線",
                trackGroups: [
                    ShinkansenTrackGroup(id: "oi-stabling", kind: .stabling, maxCars: 16, tracks: nil, trackNumbers: nil, source: .pending),
                ]
            ),
            ShinkansenDepotSpec(
                id: "nagoya-hibitsu", nameJA: "名古屋車両所（日比津）", operatorJA: "JR東海", region: .jpNagoya, sections: [.tokaido],
                accessJA: "名古屋駅西側的回送線",
                trackGroups: [
                    ShinkansenTrackGroup(id: "nagoya-hibitsu-arrival", kind: .arrivalDeparture, maxCars: 16, tracks: nil, trackNumbers: nil, source: .pending),
                ]
            ),
            ShinkansenDepotSpec(
                id: "torikai", nameJA: "鳥飼車両基地（大阪仕業検査車両所）", operatorJA: "JR東海", region: .jpKansai, sections: [.tokaido],
                accessJA: "新大阪駅東側的回送線",
                trackGroups: [
                    ShinkansenTrackGroup(id: "torikai-arrival", kind: .arrivalDeparture, maxCars: 16, tracks: nil, trackNumbers: nil, source: .pending),
                    ShinkansenTrackGroup(id: "torikai-stabling", kind: .stabling, maxCars: 16, tracks: nil, trackNumbers: nil, source: .pending),
                ]
            ),
            ShinkansenDepotSpec(
                id: "okayama", nameJA: "博多総合車両所 岡山支所", operatorJA: "JR西日本", region: .jpSanyo, sections: [.sanyo],
                accessJA: "岡山駅西側（北長瀬）",
                trackGroups: [
                    ShinkansenTrackGroup(id: "okayama-stabling", kind: .stabling, maxCars: nil, tracks: 14, trackNumbers: nil, source: .publicSingleSource),
                    ShinkansenTrackGroup(id: "okayama-inspection", kind: .inspection, maxCars: nil, tracks: 2, trackNumbers: nil, source: .publicSingleSource),
                ]
            ),
            ShinkansenDepotSpec(
                id: "hiroshima", nameJA: "博多総合車両所 広島支所", operatorJA: "JR西日本", region: .jpSanyo, sections: [.sanyo],
                accessJA: "広島駅東側（矢賀）分岐的單線入出庫線",
                trackGroups: [
                    ShinkansenTrackGroup(id: "hiroshima-arrival-8", kind: .arrivalDeparture, maxCars: 8, tracks: 6, trackNumbers: [12, 13, 14, 15, 16, 17], source: .publicSingleSource),
                    ShinkansenTrackGroup(id: "hiroshima-arrival-16", kind: .arrivalDeparture, maxCars: 16, tracks: 3, trackNumbers: [18, 19, 20], source: .publicSingleSource),
                    ShinkansenTrackGroup(id: "hiroshima-stabling", kind: .stabling, maxCars: nil, tracks: 8, trackNumbers: nil, source: .publicSingleSource),
                    ShinkansenTrackGroup(id: "hiroshima-inspection", kind: .inspection, maxCars: nil, tracks: 2, trackNumbers: nil, source: .publicSingleSource),
                ]
            ),
            ShinkansenDepotSpec(
                id: "hakata", nameJA: "博多総合車両所（本所）", operatorJA: "JR西日本", region: .fukuoka, sections: [.sanyo],
                accessJA: "博多南線（博多駅經回送線，所內設博多南駅）",
                trackGroups: [
                    ShinkansenTrackGroup(id: "hakata-arrival", kind: .arrivalDeparture, maxCars: 16, tracks: nil, trackNumbers: nil, source: .pending),
                ]
            ),
            ShinkansenDepotSpec(
                id: "kumamoto", nameJA: "熊本総合車両所", operatorJA: "JR九州", region: .fukuoka, sections: [.kyushu],
                accessJA: "熊本駅以南",
                trackGroups: [
                    ShinkansenTrackGroup(id: "kumamoto-stabling", kind: .stabling, maxCars: 8, tracks: nil, trackNumbers: nil, source: .pending),
                ]
            ),
            ShinkansenDepotSpec(
                id: "omura", nameJA: "大村車両基地", operatorJA: "JR九州", region: .fukuoka, sections: [.nishiKyushu],
                accessJA: "新大村駅附近",
                trackGroups: [
                    ShinkansenTrackGroup(id: "omura-stabling", kind: .stabling, maxCars: 6, tracks: nil, trackNumbers: nil, source: .pending),
                ]
            ),
        ],
        lastInboundWindow: ShinkansenServiceWindow(startMinute: 1380, endMinute: 1440),
        firstOutboundWindow: ShinkansenServiceWindow(startMinute: 360, endMinute: 420),
        overnight: [
            ShinkansenOvernightBalance(
                depotID: "oi", expected: .pending,
                lastInbound: [.init("n700s-16", 4), .init("n700a-16", 2)],
                firstOutbound: [.init("n700s-16", 4), .init("n700a-16", 2)]
            ),
            ShinkansenOvernightBalance(
                depotID: "nagoya-hibitsu", expected: .pending,
                lastInbound: [.init("n700s-16", 1), .init("n700a-16", 1)],
                firstOutbound: [.init("n700s-16", 1), .init("n700a-16", 1)]
            ),
            ShinkansenOvernightBalance(
                depotID: "torikai", expected: .pending,
                lastInbound: [.init("n700s-16", 2), .init("n700a-16", 1)],
                firstOutbound: [.init("n700s-16", 2), .init("n700a-16", 1)]
            ),
            ShinkansenOvernightBalance(
                depotID: "hiroshima", expected: .balanced,
                lastInbound: [.init("n700s-16", 1), .init("n700a-16", 1), .init("n700-7000-8000", 2), .init("700-7000", 3), .init("500-v", 2)],
                firstOutbound: [.init("n700s-16", 1), .init("n700a-16", 1), .init("n700-7000-8000", 2), .init("700-7000", 3), .init("500-v", 2)]
            ),
            ShinkansenOvernightBalance(
                depotID: "hakata", expected: .pending,
                lastInbound: [.init("n700s-16", 2), .init("n700-7000-8000", 3)],
                firstOutbound: [.init("n700s-16", 2), .init("n700-7000-8000", 3)]
            ),
            ShinkansenOvernightBalance(
                depotID: "kumamoto", expected: .pending,
                lastInbound: [.init("n700-7000-8000", 2), .init("800-6", 2)],
                firstOutbound: [.init("n700-7000-8000", 2), .init("800-6", 2)]
            ),
            ShinkansenOvernightBalance(
                depotID: "omura", expected: .pending,
                lastInbound: [.init("n700s-8000-kamome", 2)],
                firstOutbound: [.init("n700s-8000-kamome", 2)]
            ),
        ],
        pendingItems: [
            ShinkansenPendingItem(id: "depot-oi-tracks", scope: "oi-stabling"),
            ShinkansenPendingItem(id: "depot-nagoya-hibitsu-tracks", scope: "nagoya-hibitsu-arrival"),
            ShinkansenPendingItem(id: "depot-torikai-tracks", scope: "torikai-arrival"),
            ShinkansenPendingItem(id: "depot-torikai-stabling-tracks", scope: "torikai-stabling"),
            ShinkansenPendingItem(id: "depot-hakata-tracks", scope: "hakata-arrival"),
            ShinkansenPendingItem(id: "depot-kumamoto-tracks", scope: "kumamoto-stabling"),
            ShinkansenPendingItem(id: "depot-omura-tracks", scope: "omura-stabling"),
            ShinkansenPendingItem(id: "depot-okayama-length-split", scope: "okayama-stabling"),
            ShinkansenPendingItem(id: "depot-okayama-second-source", scope: "okayama"),
            ShinkansenPendingItem(id: "depot-hiroshima-second-source", scope: "hiroshima"),
            ShinkansenPendingItem(id: "depot-hiroshima-stabling-length", scope: "hiroshima-stabling"),
            ShinkansenPendingItem(id: "shin-osaka-jr-west-overnight", scope: "jp-kansai"),
            ShinkansenPendingItem(id: "nishi-kyushu-platform-length", scope: "nishiKyushu"),
            ShinkansenPendingItem(id: "model-n700a", scope: "n700a-16"),
            ShinkansenPendingItem(id: "model-700-7000", scope: "700-7000"),
            ShinkansenPendingItem(id: "overnight-baseline", scope: "overnight"),
            ShinkansenPendingItem(id: "regions-not-open", scope: "jp-tokyo jp-nagoya jp-kansai jp-sanyo"),
        ]
    )
}
