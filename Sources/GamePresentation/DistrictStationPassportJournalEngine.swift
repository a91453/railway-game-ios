// Decision 2087: the arithmetic of the passport's district and local-food
// pages. Every function is pure and works on whole numbers alone, so it may
// be called from any thread. A finished line earns a badge and nothing else:
// no money and no game rule is touched here.
//
// Android has the same in `DistrictStationPassportJournalEngine.kt`: change
// the two together.

/// One ride to a station, as the caller watched it.
public struct RideLegQualification: Hashable, Sendable {
    /// The player looked out of the window or from the cab.
    public let isWindowOrCabView: Bool
    /// The ride began at the stop before this one, or earlier.
    public let boardedAtPreviousStop: Bool
    /// The player stayed on the train all the way.
    public let isContinuous: Bool
    /// The train stopped at this station and opened its doors.
    public let doorsOpenedOnArrival: Bool
    /// Between the two stops.
    public let distanceM: Int64
    public let elapsedSec: Int64

    public init(isWindowOrCabView: Bool, boardedAtPreviousStop: Bool, isContinuous: Bool, doorsOpenedOnArrival: Bool,
                distanceM: Int64, elapsedSec: Int64) {
        self.isWindowOrCabView = isWindowOrCabView
        self.boardedAtPreviousStop = boardedAtPreviousStop
        self.isContinuous = isContinuous
        self.doorsOpenedOnArrival = doorsOpenedOnArrival
        self.distanceM = distanceM
        self.elapsedSec = elapsedSec
    }

    /// Whether it is a whole ride, and not a jump into a train at the platform.
    public var isQualified: Bool {
        isWindowOrCabView && boardedAtPreviousStop && isContinuous && doorsOpenedOnArrival
            && (distanceM >= DistrictStationPassportJournalSpec.minimumRideDistanceM
                || elapsedSec >= DistrictStationPassportJournalSpec.minimumRideElapsedSec)
    }
}

/// A station the player's trains served, and when it was first known.
public struct PassportServiceStamp: Hashable, Sendable {
    public let region: PassportRegionCode
    /// ``StationStamp/key``.
    public let stationKey: String
    public let earnedAtEpochSec: Int64

    public init(region: PassportRegionCode, stationKey: String, earnedAtEpochSec: Int64) {
        self.region = region
        self.stationKey = stationKey
        self.earnedAtEpochSec = earnedAtEpochSec
    }
}

/// When each step of one page was first done.
public struct PassportJournalRecord: Hashable, Sendable, Codable {
    public let entryID: String
    public let openedAtEpochSec: Int64?
    public let foodAtEpochSec: Int64?
    public let colorAtEpochSec: Int64?

    public init(entryID: String, openedAtEpochSec: Int64?, foodAtEpochSec: Int64?, colorAtEpochSec: Int64?) {
        self.entryID = entryID
        self.openedAtEpochSec = openedAtEpochSec
        self.foodAtEpochSec = foodAtEpochSec
        self.colorAtEpochSec = colorAtEpochSec
    }

    var isEmpty: Bool { openedAtEpochSec == nil && foodAtEpochSec == nil && colorAtEpochSec == nil }

    /// The earlier of each time.
    func merged(with other: PassportJournalRecord) -> PassportJournalRecord {
        PassportJournalRecord(
            entryID: entryID,
            openedAtEpochSec: Self.earlier(openedAtEpochSec, other.openedAtEpochSec),
            foodAtEpochSec: Self.earlier(foodAtEpochSec, other.foodAtEpochSec),
            colorAtEpochSec: Self.earlier(colorAtEpochSec, other.colorAtEpochSec)
        )
    }

    private static func earlier(_ a: Int64?, _ b: Int64?) -> Int64? {
        guard let a else { return b }
        guard let b else { return a }
        return min(a, b)
    }
}

/// What is kept of the passport: one record a page, in the order of the
/// bytes of their IDs, whatever order they came in. Records of pages this
/// build does not know are kept too. A later save version may hold it as it is.
public struct PassportJournalSavePayload: Hashable, Sendable, Codable {
    public let schemaVersion: Int64
    public let records: [PassportJournalRecord]

    public init(records: [PassportJournalRecord] = [], schemaVersion: Int64 = DistrictStationPassportJournalSpec.currentSchemaVersion) {
        self.schemaVersion = schemaVersion
        self.records = Self.normalized(records)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schemaVersion = try container.decode(Int64.self, forKey: .schemaVersion)
        guard schemaVersion >= 1, schemaVersion <= DistrictStationPassportJournalSpec.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Unsupported passport journal schemaVersion \(schemaVersion); supported range is 1...\(DistrictStationPassportJournalSpec.currentSchemaVersion)."
            )
        }
        self.init(records: try container.decode([PassportJournalRecord].self, forKey: .records),
                  schemaVersion: schemaVersion)
    }

    private static func normalized(_ records: [PassportJournalRecord]) -> [PassportJournalRecord] {
        let sorted = records.filter { !$0.isEmpty }.sorted { $0.entryID.utf8.lexicographicallyPrecedes($1.entryID.utf8) }
        var result: [PassportJournalRecord] = []
        for record in sorted {
            if let last = result.last, last.entryID.utf8.elementsEqual(record.entryID.utf8) {
                result[result.count - 1] = last.merged(with: record)
            } else {
                result.append(record)
            }
        }
        return result
    }
}

/// A page of the passport as a screen shows it.
public struct PassportStationState: Hashable, Sendable, Identifiable {
    public let entry: PassportStationEntrySpec
    public let stage: PassportUnlockStage
    /// `nil` where nothing of it is collected.
    public let record: PassportJournalRecord?

    public var id: String { entry.id }
    /// The steps there are: 3 with an indoor walk, 2 without.
    public var totalSteps: Int { entry.hasIndoorWalk ? 3 : 2 }
    public var doneSteps: Int { stage.rawValue }
    public var isComplete: Bool { doneSteps == totalSteps }
}

/// A line's badge: all its active stations complete.
public struct PassportLineBadge: Hashable, Sendable, Identifiable {
    public let lineGroupID: String
    public let completed: Int
    public let total: Int

    public var id: String { lineGroupID }
    public var isEarned: Bool { completed == total }
}

public struct PassportJournal: Hashable, Sendable {
    /// Every active page of the regions asked for, and the retired ones the
    /// player has, in the catalogue's order.
    public let stations: [PassportStationState]
    /// Of the active pages.
    public let completedStations: Int
    public let totalStations: Int
    /// Every food the player has, each once, in the order of the bytes of
    /// their IDs; a retired page's too.
    public let collectedFoodIDs: [String]
    /// Of the foods of the active pages.
    public let completedFoods: Int
    public let totalFoods: Int
    /// The lines with an active page, in the catalogue's order.
    public let lineBadges: [PassportLineBadge]
}

public enum DistrictStationPassportJournalEngine {
    private typealias Spec = DistrictStationPassportJournalSpec

    // MARK: Collecting

    /// The two passports as one: the earlier of each page's three times. The
    /// order and the number of times they are merged make no difference.
    public static func merge(lhs: PassportJournalSavePayload, rhs: PassportJournalSavePayload) -> PassportJournalSavePayload {
        PassportJournalSavePayload(records: lhs.records + rhs.records, schemaVersion: max(lhs.schemaVersion, rhs.schemaVersion))
    }

    /// Opens the pages of the stations served. All the stamps there are may
    /// be given every time.
    public static func recordService(
        _ payload: PassportJournalSavePayload,
        stamps: [PassportServiceStamp],
        activeRegions: Set<PassportRegionCode> = PassportRegionCode.activeLaunchRegions,
        entries: [PassportStationEntrySpec] = DistrictStationPassportJournalSpec.stations
    ) -> PassportJournalSavePayload {
        var added: [PassportJournalRecord] = []
        for entry in entries where isCollectable(entry, in: activeRegions) {
            for stamp in stamps where stamp.region == entry.region && stamp.stationKey == entry.stationKey {
                added.append(PassportJournalRecord(entryID: entry.id, openedAtEpochSec: stamp.earnedAtEpochSec,
                                                   foodAtEpochSec: nil, colorAtEpochSec: nil))
            }
        }
        return adding(added, to: payload)
    }

    /// Opens a station's food page for a whole ride there; the page itself
    /// too, as a train that stops there serves it.
    public static func recordRide(
        _ payload: PassportJournalSavePayload,
        entryID: String,
        leg: RideLegQualification,
        atEpochSec: Int64,
        activeRegions: Set<PassportRegionCode> = PassportRegionCode.activeLaunchRegions,
        entries: [PassportStationEntrySpec] = DistrictStationPassportJournalSpec.stations
    ) -> PassportJournalSavePayload {
        guard leg.isQualified, let entry = entries.first(where: { $0.id == entryID }), isCollectable(entry, in: activeRegions) else { return payload }
        return adding([PassportJournalRecord(entryID: entry.id, openedAtEpochSec: atEpochSec, foodAtEpochSec: atEpochSec, colorAtEpochSec: nil)],
                      to: payload)
    }

    /// Colours a station's stamp at the desk inside. Before the ride there it
    /// is kept, and counts once the ride is done.
    public static func recordWalk(
        _ payload: PassportJournalSavePayload,
        entryID: String,
        atEpochSec: Int64,
        activeRegions: Set<PassportRegionCode> = PassportRegionCode.activeLaunchRegions,
        entries: [PassportStationEntrySpec] = DistrictStationPassportJournalSpec.stations
    ) -> PassportJournalSavePayload {
        guard let entry = entries.first(where: { $0.id == entryID }), entry.hasIndoorWalk, isCollectable(entry, in: activeRegions) else { return payload }
        return adding([PassportJournalRecord(entryID: entry.id, openedAtEpochSec: atEpochSec, foodAtEpochSec: nil, colorAtEpochSec: atEpochSec)],
                      to: payload)
    }

    private static func isCollectable(_ entry: PassportStationEntrySpec, in regions: Set<PassportRegionCode>) -> Bool {
        entry.lifecycle == .active && regions.contains(entry.region)
    }

    private static func adding(_ records: [PassportJournalRecord], to payload: PassportJournalSavePayload) -> PassportJournalSavePayload {
        PassportJournalSavePayload(records: payload.records + records, schemaVersion: payload.schemaVersion)
    }

    // MARK: Reading

    /// How far a page is open. The steps go in order: the colour waits for
    /// the ride, and there is none without an indoor walk.
    public static func stage(of record: PassportJournalRecord?, hasIndoorWalk: Bool) -> PassportUnlockStage {
        guard let record, !record.isEmpty else { return .locked }
        guard record.foodAtEpochSec != nil else { return .openedByService }
        return hasIndoorWalk && record.colorAtEpochSec != nil ? .colorByWalk : .foodByRide
    }

    /// The passport as a screen shows it. Nothing of a region outside
    /// `activeRegions` is in it, whatever the payload has.
    public static func journal(
        _ payload: PassportJournalSavePayload,
        activeRegions: Set<PassportRegionCode> = PassportRegionCode.activeLaunchRegions,
        entries: [PassportStationEntrySpec] = DistrictStationPassportJournalSpec.stations
    ) -> PassportJournal {
        let records = Dictionary(payload.records.map { ($0.entryID, $0) }, uniquingKeysWith: { first, _ in first })
        var stations: [PassportStationState] = []
        for entry in entries where activeRegions.contains(entry.region) {
            let record = records[entry.id]
            let stage = Self.stage(of: record, hasIndoorWalk: entry.hasIndoorWalk)
            guard entry.lifecycle == .active || stage > .locked else { continue }
            stations.append(PassportStationState(entry: entry, stage: stage, record: record))
        }
        let active = stations.filter { $0.entry.lifecycle == .active }
        let collected = Set(stations.filter { $0.stage >= .foodByRide }.map(\.entry.foodItemID))
        let foods = Set(active.map(\.entry.foodItemID))
        var lines: [String] = []
        for state in active where !lines.contains(state.entry.lineGroupID) { lines.append(state.entry.lineGroupID) }
        return PassportJournal(
            stations: stations,
            completedStations: active.count { $0.isComplete },
            totalStations: active.count,
            collectedFoodIDs: collected.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) },
            completedFoods: foods.intersection(collected).count,
            totalFoods: foods.count,
            lineBadges: lines.map { line in
                let onLine = active.filter { $0.entry.lineGroupID == line }
                return PassportLineBadge(lineGroupID: line, completed: onLine.count { $0.isComplete }, total: onLine.count)
            }
        )
    }

    // MARK: The worked cases

    /// `v1{id=opened/food/color;…}`, with `-` for a time there is none of.
    public static func line(of payload: PassportJournalSavePayload) -> String {
        func text(_ time: Int64?) -> String { time.map { "\($0)" } ?? "-" }
        let records = payload.records.map {
            "\($0.entryID)=\(text($0.openedAtEpochSec))/\(text($0.foodAtEpochSec))/\(text($0.colorAtEpochSec))"
        }
        return "v\(payload.schemaVersion){\(records.joined(separator: ";"))}"
    }

    /// The pages with something on them (`+` complete, `~` retired), the
    /// counts, the foods and the line badges (`+` earned).
    public static func line(of journal: PassportJournal) -> String {
        let open = journal.stations.filter { $0.stage > .locked }.map {
            "\($0.id)=\($0.doneSteps)/\($0.totalSteps)\($0.isComplete ? "+" : "")\($0.entry.lifecycle == .retired ? "~" : "")"
        }
        let lines = journal.lineBadges.map { "\($0.lineGroupID)=\($0.completed)/\($0.total)\($0.isEarned ? "+" : "")" }
        return "shown=\(journal.stations.count) open=[\(open.joined(separator: " "))]"
            + " done=\(journal.completedStations)/\(journal.totalStations)"
            + " food=\(journal.completedFoods)/\(journal.totalFoods)[\(journal.collectedFoodIDs.joined(separator: " "))]"
            + " lines=[\(lines.joined(separator: " "))]"
    }

    /// The answer to one of the worked cases.
    public static func answer(to question: PassportStandardCase) -> String {
        let entries = question.usesCatalogue ? Spec.stations : Spec.caseStations
        let regions = question.activeRegions
        let payloads = question.payloads.map { PassportJournalSavePayload(records: $0) }
        let empty = PassportJournalSavePayload()
        var payload = payloads.reduce(empty) { merge(lhs: $0, rhs: $1) }
        // The same passports the other way round, grouped from the right, and
        // each merged twice.
        let commutes = payloads.reduce(empty) { merge(lhs: $1, rhs: $0) } == payload
        let associates = payloads.reversed().reduce(empty) { merge(lhs: $1, rhs: $0) } == payload
        let idempotent = merge(lhs: payload, rhs: payload) == payload && payloads.reduce(payload) { merge(lhs: $0, rhs: $1) } == payload
        for event in question.events {
            switch event {
            case .service(let region, let key, let time):
                payload = recordService(payload, stamps: [PassportServiceStamp(region: region, stationKey: key, earnedAtEpochSec: time)],
                                        activeRegions: regions, entries: entries)
            case .ride(let id, let leg, let time):
                payload = recordRide(payload, entryID: id, leg: leg, atEpochSec: time, activeRegions: regions, entries: entries)
            case .walk(let id, let time):
                payload = recordWalk(payload, entryID: id, atEpochSec: time, activeRegions: regions, entries: entries)
            }
        }
        return "\(question.id) \(line(of: payload)) \(line(of: journal(payload, activeRegions: regions, entries: entries)))"
            + " merge=\(commutes),\(associates),\(idempotent)"
    }
}
