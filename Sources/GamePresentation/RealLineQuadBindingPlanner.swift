import Foundation

// QUAD-TRACK-PHASE2B-A5-BINDING-PLANNER (decision 1390): which of a
// four-track corridor's tracks is which, stretch by stretch and station
// by station, as one plain value a later save can carry and check.
//
// Decision 1358 wrote JR West's Kyoto–Kobe core (33 stations, 32
// stretches) into `tools/kansai-map/quad_jrwest_a.json`; decisions 1307
// and 1334 say how four tracks stand (``QuadTrackOrder``). This file reads
// that table into a ``QuadBindingPlan``: each stretch's slots (their
// index across the way, role, way of running, range along the corridor
// and the group they share a side with), each station's own tracks (the
// six of Takatsuki and Ashiya, the five of Koshien-guchi and Kobe), and
// each platform face with the rule for boarding at it. A validator
// (``QuadBindingPlanValidator``) refuses a plan whose slots, ranges, faces
// or groups contradict one another, and ``QuadBindingPlan/planDigest``
// (FNV-1a, 64 bits, over the plan's fields in a fixed order) gives the
// same number for the same plan on every platform, whatever order a
// JSON file kept its keys in.
//
// Everything is an integer: places along the corridor in millimetres
// (the table's kilometres have four decimals, so a tenth of a metre is
// exact), slot indices and car counts. Nothing here is reached by a line
// sold: no real line declares four tracks (``QuadTrackSpec/declared`` is
// empty). GameCore's own saved binding, `QuadTrackBinding` (decision 1368,
// save version 130), is not fed from this plan yet: decision 1390 maps the
// two field by field and leaves the wiring to the next ticket.
//
// Neither reference plans four tracks: native.

/// A four-track corridor's binding plan (decision 1390).
struct QuadBindingPlan: Codable, Hashable, Sendable {
    /// The plan's own format, part of its digest.
    static let formatVersion = 1

    /// World units in a metre: GameCore's `WorldCoordinate.unitsPerMetre`,
    /// kept here so the plan names no GameCore type (a test holds the two
    /// equal).
    static let unitsPerMetre: Int64 = 64

    /// The lane a slot's trains keep to. The raw values are GameCore's
    /// `RunLane`'s (a test holds them equal).
    enum Lane: String, Codable, Hashable, Sendable {
        case local, express
    }

    /// How the four tracks are shared out (``TrackArrangement``).
    enum Arrangement: String, Codable, Hashable, Sendable {
        case directional, byLine
    }

    /// Which pair the fast trains run on (``ExpressSide``).
    enum ExpressSide: String, Codable, Hashable, Sendable {
        case outer, inner
    }

    /// What a track is for.
    enum SlotKind: String, Codable, Hashable, Sendable {
        case main, stoppingBranch, passingLoop, turnback, depotLead
    }

    /// A track by the station table's key (`trackRoles`).
    enum SlotRole: String, Codable, Hashable, Sendable, CaseIterable {
        case ed = "ED", ld = "LD", lu = "LU", eu = "EU"
        case edStop = "ED_STOP", euStop = "EU_STOP"
        case ldLoop = "LD_LOOP", luLoop = "LU_LOOP", edLoop = "ED_LOOP", euLoop = "EU_LOOP"
        case turnbackU = "TURNBACK_U", turnbackD = "TURNBACK_D"
        case depotL = "DEPOT_L"

        /// The main track it leaves and rejoins (itself for a main track).
        var main: SlotRole {
            switch self {
            case .ed, .edStop, .edLoop: return .ed
            case .eu, .euStop, .euLoop: return .eu
            case .ld, .ldLoop, .turnbackD, .depotL: return .ld
            case .lu, .luLoop, .turnbackU: return .lu
            }
        }

        var lane: Lane { main == .ed || main == .eu ? .express : .local }

        /// Whether its trains run up the corridor (toward its last
        /// station, Kobe): the table's direction `D`.
        var up: Bool { main == .ed || main == .ld }

        var kind: SlotKind {
            switch self {
            case .ed, .ld, .lu, .eu: return .main
            case .edStop, .euStop: return .stoppingBranch
            case .ldLoop, .luLoop, .edLoop, .euLoop: return .passingLoop
            case .turnbackU, .turnbackD: return .turnback
            case .depotL: return .depotLead
            }
        }

        /// The orders the four main tracks may stand in, from the left of
        /// the corridor's way (slot 0) to its right, as ``QuadTrackOrder``
        /// lists them.
        static func lineOrders(_ arrangement: Arrangement, _ express: ExpressSide) -> [[SlotRole]] {
            switch (arrangement, express) {
            case (.directional, .outer): return [[.ed, .ld, .lu, .eu]]
            case (.directional, .inner): return [[.ld, .ed, .eu, .lu]]
            case (.byLine, _): return [[.ed, .eu, .ld, .lu], [.ld, .lu, .ed, .eu]]
            }
        }

        /// The group of tracks it shares a side of the way with: by
        /// direction on a directional line, by line on one by line.
        func supportGroup(_ arrangement: Arrangement) -> String {
            switch arrangement {
            case .directional: return up ? "D" : "U"
            case .byLine: return lane == .express ? "E" : "L"
            }
        }
    }

    /// Whether passengers board at a face.
    enum BoardRule: String, Codable, Hashable, Sendable {
        /// All day.
        case open
        /// Never: no platform, a fence, or a use not yet verified.
        case closed
        /// At the peaks only, never as the daytime rule.
        case peakOnly

        /// The station table's `boardRule`: `unverified` boards no one
        /// until it is checked (decision 1358).
        init?(table: String) {
            switch table {
            case "open": self = .open
            case "peak_only": self = .peakOnly
            case "closed", "unverified": self = .closed
            default: return nil
            }
        }
    }

    /// A stretch of the corridor, in millimetres from its first station.
    struct CorridorRange: Codable, Hashable, Sendable {
        var startMillimetres: Int64
        var endMillimetres: Int64

        /// `start` in world units, rounded down; `nil` past `Int64`.
        var startWorldUnits: Int64? { CorridorRange.worldUnits(millimetres: startMillimetres) }
        var endWorldUnits: Int64? { CorridorRange.worldUnits(millimetres: endMillimetres) }

        static func worldUnits(millimetres: Int64) -> Int64? {
            let (product, overflow) = millimetres.multipliedReportingOverflow(by: QuadBindingPlan.unitsPerMetre)
            guard !overflow else { return nil }
            let (quotient, remainder) = product.quotientAndRemainder(dividingBy: 1_000)
            return remainder < 0 ? quotient - 1 : quotient
        }

        /// Whether `other` lies within it.
        func contains(_ other: CorridorRange) -> Bool {
            startMillimetres <= other.startMillimetres && other.endMillimetres <= endMillimetres
        }
    }

    /// One track of a stretch.
    struct SlotPlan: Codable, Hashable, Sendable {
        /// Its place across the way, from the left (0).
        var slotIndex: Int
        var role: SlotRole
        /// Whether its trains run against the corridor's way (toward its
        /// first station).
        var reversed: Bool
        var corridorRange: CorridorRange
        var supportGroup: String
    }

    /// The tracks between two neighbouring stations.
    struct SegmentPlan: Codable, Hashable, Sendable {
        var segmentID: String
        var fromCode: String
        var toCode: String
        var arrangement: Arrangement
        var expressSide: ExpressSide
        var corridorGroup: String
        var corridorRange: CorridorRange
        var slotCount: Int
        var slots: [SlotPlan]
    }

    /// One track at a station.
    struct StationSlotPlan: Codable, Hashable, Sendable {
        var slotIndex: Int
        var role: SlotRole
        var reversed: Bool
        var supportGroup: String
        /// The slot of the stretches' main track it leaves and rejoins.
        var lineSlot: Int
        /// A main track the stopping trains leave for a branch of their
        /// own (Ashiya's ED and EU): it has no platform.
        var throughOnly: Bool
    }

    /// A station's tracks.
    struct StationPlan: Codable, Hashable, Sendable {
        var code: String
        var stationName: String
        var positionMillimetres: Int64
        var sectionCode: String
        var slotCount: Int
        var slots: [StationSlotPlan]
    }

    /// A platform face, by its station's name and the station slot it
    /// stands beside.
    struct FacePlan: Codable, Hashable, Sendable {
        var stationName: String
        var faceID: String
        var slotIndex: Int
        var boardRule: BoardRule
        var islandID: String
        var maxCars: Int
        /// Whether it is a stop of the daytime timetable.
        var daytimeBoarding: Bool
    }

    var realLineID: String
    var layoutVersion: String
    var arrangement: Arrangement
    var expressSide: ExpressSide
    /// The four main tracks between stations, slot 0 first.
    var lineOrder: [SlotRole]
    var segments: [SegmentPlan]
    var stations: [StationPlan]
    var faces: [FacePlan]

    /// The longest train a face may take.
    static let maximumCars = 16

    /// The plan read back from `data` and checked: thrown
    /// ``QuadBindingPlanValidator/Failure`` when anything is wrong.
    static func decodedValidated(from data: Data) throws -> QuadBindingPlan {
        let plan = try JSONDecoder().decode(QuadBindingPlan.self, from: data)
        try QuadBindingPlanValidator.validate(plan)
        return plan
    }

    // MARK: - Digest

    /// FNV-1a, 64 bits, over every field in a fixed order with each
    /// string's length before it: the same plan gives the same number on
    /// every platform and run, whatever its JSON's key order.
    var planDigest: UInt64 {
        var hash = QuadPlanHasher()
        hash.string("QuadBindingPlan")
        hash.int(Self.formatVersion)
        hash.string(realLineID)
        hash.string(layoutVersion)
        hash.string(arrangement.rawValue)
        hash.string(expressSide.rawValue)
        hash.int(lineOrder.count)
        for role in lineOrder { hash.string(role.rawValue) }
        hash.int(segments.count)
        for segment in segments {
            hash.string(segment.segmentID)
            hash.string(segment.fromCode)
            hash.string(segment.toCode)
            hash.string(segment.arrangement.rawValue)
            hash.string(segment.expressSide.rawValue)
            hash.string(segment.corridorGroup)
            hash.range(segment.corridorRange)
            hash.int(segment.slotCount)
            hash.int(segment.slots.count)
            for slot in segment.slots {
                hash.int(slot.slotIndex)
                hash.string(slot.role.rawValue)
                hash.bool(slot.reversed)
                hash.range(slot.corridorRange)
                hash.string(slot.supportGroup)
            }
        }
        hash.int(stations.count)
        for station in stations {
            hash.string(station.code)
            hash.string(station.stationName)
            hash.int(station.positionMillimetres)
            hash.string(station.sectionCode)
            hash.int(station.slotCount)
            hash.int(station.slots.count)
            for slot in station.slots {
                hash.int(slot.slotIndex)
                hash.string(slot.role.rawValue)
                hash.bool(slot.reversed)
                hash.string(slot.supportGroup)
                hash.int(slot.lineSlot)
                hash.bool(slot.throughOnly)
            }
        }
        hash.int(faces.count)
        for face in faces {
            hash.string(face.stationName)
            hash.string(face.faceID)
            hash.int(face.slotIndex)
            hash.string(face.boardRule.rawValue)
            hash.string(face.islandID)
            hash.int(face.maxCars)
            hash.bool(face.daytimeBoarding)
        }
        return hash.value
    }

    /// ``planDigest`` as sixteen hexadecimal digits.
    var planDigestHex: String {
        let digits = String(planDigest, radix: 16)
        return String(repeating: "0", count: max(0, 16 - digits.count)) + digits
    }
}

/// FNV-1a, 64 bits, fed little-endian integers and length-prefixed UTF-8.
struct QuadPlanHasher: Sendable {
    private(set) var value: UInt64 = 0xcbf2_9ce4_8422_2325
    private static let prime: UInt64 = 0x0000_0100_0000_01b3

    mutating func byte(_ byte: UInt8) {
        value ^= UInt64(byte)
        value = value &* Self.prime
    }

    mutating func int(_ number: Int64) {
        var bits = UInt64(bitPattern: number)
        for _ in 0..<8 {
            byte(UInt8(truncatingIfNeeded: bits))
            bits >>= 8
        }
    }

    mutating func int(_ number: Int) { int(Int64(number)) }

    mutating func bool(_ flag: Bool) { byte(flag ? 1 : 0) }

    mutating func string(_ text: String) {
        let bytes = Array(text.utf8)
        int(bytes.count)
        for each in bytes { byte(each) }
    }

    mutating func range(_ range: QuadBindingPlan.CorridorRange) {
        int(range.startMillimetres)
        int(range.endMillimetres)
    }
}

// MARK: - The station table

/// The part of a four-track station table (`tools/kansai-map/quad_jrwest_a.json`,
/// decision 1358) the planner reads; its other keys are left alone.
struct QuadCorridorSource: Decodable, Sendable {
    struct Role: Decodable, Hashable, Sendable {
        var lane: String
        var direction: String
        var up: Bool
        var kind: String
    }

    struct Face: Decodable, Hashable, Sendable {
        var faceID: String
        var trackKey: String
        var islandID: String
        var boardRule: String
        var daytimeEnabled: Bool
        var maxCars: Int
    }

    struct Station: Decodable, Hashable, Sendable {
        var code: String
        var zh: String
        var dKm: Double
        var sectionCode: String
        var trackKeys: [String]
        var faces: [Face]
    }

    struct Section: Decodable, Hashable, Sendable {
        var fromCode: String
        var toCode: String
        var lengthKm: Double
        var arrangement: String
        var expressSide: String
        var slotOrder: [String]
        var corridorGroup: String
    }

    var realLineID: String
    var layoutVersion: String
    var arrangement: String
    var expressSide: String
    var defaultSlotOrder: [String]
    var trackRoles: [String: Role]
    var orderedStopCodes: [String]
    var stations: [Station]
    var sections: [Section]

    static func decode(_ data: Data) throws -> QuadCorridorSource {
        try JSONDecoder().decode(QuadCorridorSource.self, from: data)
    }
}

// MARK: - Planner

/// Turns a station table into a ``QuadBindingPlan`` (decision 1390):
/// the same table always gives the same plan.
enum QuadBindingPlanner {
    enum Failure: Error, Hashable, Sendable {
        case unknownArrangement(String)
        case unknownExpressSide(String)
        case unknownTrackKey(owner: String, key: String)
        case roleDisagrees(String)
        case lineOrderNotMains
        case stationOrder
        case invalidDistance(String)
        case missingMainTrack(station: String, key: String)
        case faceTrackMissing(String)
        case unknownBoardRule(face: String, rule: String)
        case sectionChain(Int)
        case sectionLength(Int)
    }

    /// The table's kilometres in whole millimetres: `nil` when not a
    /// distance a corridor can have.
    static func millimetres(kilometres: Double) -> Int64? {
        guard kilometres.isFinite, kilometres >= 0, kilometres < 100_000 else { return nil }
        return Int64(exactly: (kilometres * 1_000_000).rounded())
    }

    static func parseArrangement(_ name: String) throws -> QuadBindingPlan.Arrangement {
        switch name {
        case "directional": return .directional
        case "byLine", "by_line": return .byLine
        default: throw Failure.unknownArrangement(name)
        }
    }

    static func parseExpressSide(_ name: String) throws -> QuadBindingPlan.ExpressSide {
        guard let side = QuadBindingPlan.ExpressSide(rawValue: name) else { throw Failure.unknownExpressSide(name) }
        return side
    }

    static func parseKind(_ name: String) -> QuadBindingPlan.SlotKind? {
        switch name {
        case "main": return .main
        case "stopping_branch": return .stoppingBranch
        case "passing_loop": return .passingLoop
        case "turnback": return .turnback
        case "depot_lead": return .depotLead
        default: return nil
        }
    }

    static func slotRole(_ key: String, owner: String) throws -> QuadBindingPlan.SlotRole {
        guard let role = QuadBindingPlan.SlotRole(rawValue: key) else { throw Failure.unknownTrackKey(owner: owner, key: key) }
        return role
    }

    static func plan(_ source: QuadCorridorSource) throws -> QuadBindingPlan {
        typealias Plan = QuadBindingPlan
        let arrangement = try parseArrangement(source.arrangement)
        let express = try parseExpressSide(source.expressSide)
        let lineOrder = try source.defaultSlotOrder.map { try slotRole($0, owner: "defaultSlotOrder") }
        guard lineOrder.count == 4, Set(lineOrder) == Set(Plan.SlotRole.allCases.filter { $0.kind == .main }) else {
            throw Failure.lineOrderNotMains
        }
        // The table's roles must say what the planner's do.
        for key in source.trackRoles.keys.sorted() {
            guard let entry = source.trackRoles[key] else { continue }
            let role = try slotRole(key, owner: "trackRoles")
            guard entry.lane == role.lane.rawValue, entry.up == role.up, entry.direction == (role.up ? "D" : "U"),
                  parseKind(entry.kind) == role.kind else { throw Failure.roleDisagrees(key) }
        }
        guard source.orderedStopCodes == source.stations.map(\.code) else { throw Failure.stationOrder }

        var stations: [Plan.StationPlan] = []
        var faces: [Plan.FacePlan] = []
        for station in source.stations {
            guard let position = millimetres(kilometres: station.dKm) else { throw Failure.invalidDistance(station.code) }
            let roles = try station.trackKeys.map { try slotRole($0, owner: station.code) }
            var slots: [Plan.StationSlotPlan] = []
            for (index, role) in roles.enumerated() {
                guard let lineSlot = lineOrder.firstIndex(of: role.main) else {
                    throw Failure.missingMainTrack(station: station.code, key: role.rawValue)
                }
                let branched = roles.contains { $0.kind == .stoppingBranch && $0.main == role }
                slots.append(Plan.StationSlotPlan(
                    slotIndex: index, role: role, reversed: !role.up, supportGroup: role.supportGroup(arrangement), lineSlot: lineSlot,
                    throughOnly: role.kind == .main && branched
                ))
            }
            stations.append(Plan.StationPlan(
                code: station.code, stationName: station.zh, positionMillimetres: position, sectionCode: station.sectionCode,
                slotCount: slots.count, slots: slots
            ))
            for face in station.faces {
                guard let slot = station.trackKeys.firstIndex(of: face.trackKey) else { throw Failure.faceTrackMissing(face.faceID) }
                guard let rule = Plan.BoardRule(table: face.boardRule) else {
                    throw Failure.unknownBoardRule(face: face.faceID, rule: face.boardRule)
                }
                faces.append(Plan.FacePlan(
                    stationName: station.zh, faceID: face.faceID, slotIndex: slot, boardRule: rule, islandID: face.islandID,
                    maxCars: face.maxCars, daytimeBoarding: face.daytimeEnabled
                ))
            }
        }

        guard source.sections.count + 1 == stations.count else { throw Failure.sectionChain(source.sections.count) }
        var segments: [Plan.SegmentPlan] = []
        for (index, section) in source.sections.enumerated() {
            let from = stations[index], to = stations[index + 1]
            guard section.fromCode == from.code, section.toCode == to.code else { throw Failure.sectionChain(index) }
            guard let length = millimetres(kilometres: section.lengthKm),
                  to.positionMillimetres - from.positionMillimetres == length else { throw Failure.sectionLength(index) }
            let segmentArrangement = try parseArrangement(section.arrangement)
            let segmentExpress = try parseExpressSide(section.expressSide)
            let range = Plan.CorridorRange(startMillimetres: from.positionMillimetres, endMillimetres: to.positionMillimetres)
            let id = "\(from.code)/\(to.code)"
            let slots = try section.slotOrder.enumerated().map { index, key in
                let role = try slotRole(key, owner: id)
                return Plan.SlotPlan(
                    slotIndex: index, role: role, reversed: !role.up, corridorRange: range, supportGroup: role.supportGroup(segmentArrangement)
                )
            }
            segments.append(Plan.SegmentPlan(
                segmentID: id, fromCode: from.code, toCode: to.code, arrangement: segmentArrangement, expressSide: segmentExpress,
                corridorGroup: section.corridorGroup, corridorRange: range, slotCount: slots.count, slots: slots
            ))
        }
        return Plan(
            realLineID: source.realLineID, layoutVersion: source.layoutVersion, arrangement: arrangement, expressSide: express,
            lineOrder: lineOrder, segments: segments, stations: stations, faces: faces
        )
    }
}

// MARK: - Validator

/// What is wrong with a ``QuadBindingPlan`` (decision 1390); a plan the
/// planner made from a sound table has nothing.
enum QuadBindingPlanValidator {
    enum Issue: Hashable, Sendable, CustomStringConvertible {
        case lineOrder
        case duplicateStation(String)
        case stationsOutOfOrder(String)
        case stationMainOrder(String)
        case lineSlotMismatch(owner: String, slot: Int)
        case throughOnlyMismatch(owner: String, slot: Int)
        case duplicateSegment(String)
        case segmentsNotContiguous(String)
        case segmentOffStation(String)
        case slotOrder(String)
        case slotCountMismatch(owner: String, declared: Int, actual: Int)
        case slotOutOfRange(owner: String, slot: Int)
        case duplicateSlot(owner: String, slot: Int)
        case duplicateRole(owner: String, role: QuadBindingPlan.SlotRole)
        case reversedMismatch(owner: String, slot: Int)
        case supportGroupMismatch(owner: String, slot: Int)
        case crossGroupSameSide(owner: String, first: String, second: String)
        case invertedRange(owner: String, slot: Int?)
        case emptyRange(owner: String, slot: Int?)
        case rangeOutsideSegment(owner: String, slot: Int)
        case duplicateFace(String)
        case unknownStation(face: String, station: String)
        case faceSlotOutOfRange(face: String, slot: Int)
        case slotHasTwoFaces(station: String, slot: Int)
        case faceOnThroughOnlySlot(String)
        case closedFaceBoards(String)
        case peakOnlyFaceBoardsAllDay(String)
        case openFaceNotBoarding(String)
        case carsOutOfRange(face: String, cars: Int)
        case islandOverfull(station: String, island: String)
        case islandNotBetweenNeighbours(station: String, island: String)

        var description: String {
            switch self {
            case .lineOrder: return "the main tracks do not stand in an order their arrangement allows"
            case .duplicateStation(let name): return "\(name) is listed twice"
            case .stationsOutOfOrder(let name): return "\(name) does not stand beyond the station before it"
            case .stationMainOrder(let code): return "\(code)'s main tracks do not stand in the line's order"
            case .lineSlotMismatch(let owner, let slot): return "\(owner) slot \(slot) names the wrong main track"
            case .throughOnlyMismatch(let owner, let slot): return "\(owner) slot \(slot) is marked through-only wrongly"
            case .duplicateSegment(let id): return "\(id) is listed twice"
            case .segmentsNotContiguous(let id): return "\(id) does not start where the stretch before it ends"
            case .segmentOffStation(let id): return "\(id) does not run from its first station to its last"
            case .slotOrder(let id): return "\(id)'s tracks do not stand in an order its arrangement allows"
            case .slotCountMismatch(let owner, let declared, let actual): return "\(owner) declares \(declared) slots and has \(actual)"
            case .slotOutOfRange(let owner, let slot): return "\(owner) has slot \(slot) outside its slots"
            case .duplicateSlot(let owner, let slot): return "\(owner) has slot \(slot) twice"
            case .duplicateRole(let owner, let role): return "\(owner) has \(role.rawValue) twice"
            case .reversedMismatch(let owner, let slot): return "\(owner) slot \(slot) runs the wrong way for its role"
            case .supportGroupMismatch(let owner, let slot): return "\(owner) slot \(slot) is in the wrong group"
            case .crossGroupSameSide(let owner, let first, let second): return "\(owner): groups \(first) and \(second) share a side"
            case .invertedRange(let owner, let slot): return "\(owner)\(slot.map { " slot \($0)" } ?? "") ends before it starts"
            case .emptyRange(let owner, let slot): return "\(owner)\(slot.map { " slot \($0)" } ?? "") has no length"
            case .rangeOutsideSegment(let owner, let slot): return "\(owner) slot \(slot) runs beyond its stretch"
            case .duplicateFace(let id): return "face \(id) is listed twice"
            case .unknownStation(let face, let station): return "face \(face) names \(station), not a station of the plan"
            case .faceSlotOutOfRange(let face, let slot): return "face \(face) stands at slot \(slot), not a track of its station"
            case .slotHasTwoFaces(let station, let slot): return "\(station) slot \(slot) has two faces"
            case .faceOnThroughOnlySlot(let id): return "face \(id) boards on a through-only track"
            case .closedFaceBoards(let id): return "closed face \(id) takes passengers"
            case .peakOnlyFaceBoardsAllDay(let id): return "peak-only face \(id) boards all day"
            case .openFaceNotBoarding(let id): return "open face \(id) is not a daytime stop"
            case .carsOutOfRange(let face, let cars): return "face \(face) takes \(cars) cars"
            case .islandOverfull(let station, let island): return "\(station) island \(island) has more than two faces"
            case .islandNotBetweenNeighbours(let station, let island): return "\(station) island \(island) does not stand between neighbouring tracks"
            }
        }
    }

    struct Failure: Error, Hashable, Sendable {
        let issues: [Issue]
    }

    static func validate(_ plan: QuadBindingPlan) throws {
        let found = issues(in: plan)
        guard found.isEmpty else { throw Failure(issues: found) }
    }

    /// Every issue, in the plan's order.
    static func issues(in plan: QuadBindingPlan) -> [Issue] {
        var issues: [Issue] = []
        if !QuadBindingPlan.SlotRole.lineOrders(plan.arrangement, plan.expressSide).contains(plan.lineOrder) { issues.append(.lineOrder) }
        issues += stationIssues(plan)
        issues += segmentIssues(plan)
        issues += faceIssues(plan)
        return issues
    }

    private typealias Slot = (index: Int, role: QuadBindingPlan.SlotRole, reversed: Bool, group: String)

    /// What is wrong with one stretch's or station's slots.
    private static func slotIssues(owner: String, declared: Int, slots: [Slot], arrangement: QuadBindingPlan.Arrangement) -> [Issue] {
        var issues: [Issue] = []
        if declared != slots.count { issues.append(.slotCountMismatch(owner: owner, declared: declared, actual: slots.count)) }
        var seen = Set<Int>(), roles = Set<QuadBindingPlan.SlotRole>()
        var spans: [String: (low: Int, high: Int, count: Int)] = [:]
        for slot in slots {
            guard slot.index >= 0, slot.index < declared else {
                issues.append(.slotOutOfRange(owner: owner, slot: slot.index))
                continue
            }
            if !seen.insert(slot.index).inserted { issues.append(.duplicateSlot(owner: owner, slot: slot.index)) }
            if !roles.insert(slot.role).inserted { issues.append(.duplicateRole(owner: owner, role: slot.role)) }
            if slot.reversed == slot.role.up { issues.append(.reversedMismatch(owner: owner, slot: slot.index)) }
            if slot.group != slot.role.supportGroup(arrangement) { issues.append(.supportGroupMismatch(owner: owner, slot: slot.index)) }
            let span = spans[slot.group] ?? (slot.index, slot.index, 0)
            spans[slot.group] = (min(span.low, slot.index), max(span.high, slot.index), span.count + 1)
        }
        // Each group keeps to one side of the way: no two groups' spans
        // meet or cross.
        let groups = spans.keys.sorted()
        for (a, first) in groups.enumerated() {
            for second in groups.dropFirst(a + 1) {
                guard let one = spans[first], let other = spans[second] else { continue }
                if one.low <= other.high, other.low <= one.high {
                    issues.append(.crossGroupSameSide(owner: owner, first: first, second: second))
                }
            }
        }
        return issues
    }

    private static func stationIssues(_ plan: QuadBindingPlan) -> [Issue] {
        var issues: [Issue] = []
        var names = Set<String>(), codes = Set<String>()
        var previous: Int64?
        for station in plan.stations {
            if !names.insert(station.stationName).inserted || !codes.insert(station.code).inserted {
                issues.append(.duplicateStation(station.stationName))
            }
            if let previous, station.positionMillimetres <= previous { issues.append(.stationsOutOfOrder(station.stationName)) }
            previous = station.positionMillimetres
            issues += slotIssues(
                owner: station.code, declared: station.slotCount,
                slots: station.slots.map { ($0.slotIndex, $0.role, $0.reversed, $0.supportGroup) }, arrangement: plan.arrangement
            )
            for slot in station.slots {
                if slot.lineSlot < 0 || slot.lineSlot >= plan.lineOrder.count || plan.lineOrder[slot.lineSlot] != slot.role.main {
                    issues.append(.lineSlotMismatch(owner: station.code, slot: slot.slotIndex))
                }
                let branched = station.slots.contains { $0.role.kind == .stoppingBranch && $0.role.main == slot.role }
                if slot.throughOnly != (slot.role.kind == .main && branched) {
                    issues.append(.throughOnlyMismatch(owner: station.code, slot: slot.slotIndex))
                }
            }
            let mains = station.slots.sorted { $0.slotIndex < $1.slotIndex }.map(\.role).filter { $0.kind == .main }
            if mains != plan.lineOrder { issues.append(.stationMainOrder(station.code)) }
        }
        return issues
    }

    private static func segmentIssues(_ plan: QuadBindingPlan) -> [Issue] {
        var issues: [Issue] = []
        var positions: [String: Int64] = [:]
        for station in plan.stations where positions[station.code] == nil { positions[station.code] = station.positionMillimetres }
        var ids = Set<String>()
        var previous: QuadBindingPlan.SegmentPlan?
        for segment in plan.segments {
            let id = segment.segmentID
            if !ids.insert(id).inserted { issues.append(.duplicateSegment(id)) }
            let range = segment.corridorRange
            if range.startMillimetres > range.endMillimetres {
                issues.append(.invertedRange(owner: id, slot: nil))
            } else if range.startMillimetres == range.endMillimetres {
                issues.append(.emptyRange(owner: id, slot: nil))
            }
            if positions[segment.fromCode] != range.startMillimetres || positions[segment.toCode] != range.endMillimetres {
                issues.append(.segmentOffStation(id))
            }
            if let previous, previous.toCode != segment.fromCode || previous.corridorRange.endMillimetres != range.startMillimetres {
                issues.append(.segmentsNotContiguous(id))
            }
            previous = segment
            let roles = segment.slots.sorted { $0.slotIndex < $1.slotIndex }.map(\.role)
            if !QuadBindingPlan.SlotRole.lineOrders(segment.arrangement, segment.expressSide).contains(roles) { issues.append(.slotOrder(id)) }
            issues += slotIssues(
                owner: id, declared: segment.slotCount, slots: segment.slots.map { ($0.slotIndex, $0.role, $0.reversed, $0.supportGroup) },
                arrangement: segment.arrangement
            )
            for slot in segment.slots {
                let own = slot.corridorRange
                if own.startMillimetres > own.endMillimetres {
                    issues.append(.invertedRange(owner: id, slot: slot.slotIndex))
                } else if own.startMillimetres == own.endMillimetres {
                    issues.append(.emptyRange(owner: id, slot: slot.slotIndex))
                } else if !range.contains(own) {
                    issues.append(.rangeOutsideSegment(owner: id, slot: slot.slotIndex))
                }
            }
        }
        return issues
    }

    private static func faceIssues(_ plan: QuadBindingPlan) -> [Issue] {
        var issues: [Issue] = []
        var stations: [String: QuadBindingPlan.StationPlan] = [:]
        for station in plan.stations where stations[station.stationName] == nil { stations[station.stationName] = station }
        var ids = Set<String>()
        var taken = Set<String>()
        var islands: [String: [Int]] = [:]
        var islandOrder: [(station: String, island: String)] = []
        for face in plan.faces {
            if !ids.insert(face.faceID).inserted { issues.append(.duplicateFace(face.faceID)) }
            switch face.boardRule {
            case .closed:
                if face.daytimeBoarding || face.maxCars != 0 { issues.append(.closedFaceBoards(face.faceID)) }
            case .peakOnly:
                if face.daytimeBoarding { issues.append(.peakOnlyFaceBoardsAllDay(face.faceID)) }
                if face.maxCars < 1 || face.maxCars > QuadBindingPlan.maximumCars { issues.append(.carsOutOfRange(face: face.faceID, cars: face.maxCars)) }
            case .open:
                if !face.daytimeBoarding { issues.append(.openFaceNotBoarding(face.faceID)) }
                if face.maxCars < 1 || face.maxCars > QuadBindingPlan.maximumCars { issues.append(.carsOutOfRange(face: face.faceID, cars: face.maxCars)) }
            }
            guard let station = stations[face.stationName] else {
                issues.append(.unknownStation(face: face.faceID, station: face.stationName))
                continue
            }
            guard let slot = station.slots.first(where: { $0.slotIndex == face.slotIndex }),
                  face.slotIndex >= 0, face.slotIndex < station.slotCount else {
                issues.append(.faceSlotOutOfRange(face: face.faceID, slot: face.slotIndex))
                continue
            }
            if !taken.insert("\(station.code)#\(face.slotIndex)").inserted {
                issues.append(.slotHasTwoFaces(station: face.stationName, slot: face.slotIndex))
            }
            if slot.throughOnly, face.boardRule != .closed { issues.append(.faceOnThroughOnlySlot(face.faceID)) }
            let key = "\(station.code)#\(face.islandID)"
            if islands[key] == nil { islandOrder.append((face.stationName, face.islandID)) }
            islands[key, default: []].append(face.slotIndex)
        }
        for (name, island) in islandOrder {
            guard let station = stations[name], let slots = islands["\(station.code)#\(island)"] else { continue }
            if slots.count > 2 {
                issues.append(.islandOverfull(station: name, island: island))
            } else if slots.count == 2, abs(slots[0] - slots[1]) != 1 {
                issues.append(.islandNotBetweenNeighbours(station: name, island: island))
            }
        }
        return issues
    }
}
