// Decision 1575 (NAGOYA-WAVE2-NETWORK-GAUGE-SPEC): the deterministic rules
// over ``NagoyaWave2NetworkGaugeSpec``'s tables.
//
// - Line codes: `operator:code`; the Nagoya Municipal Subway's class is read
//   from its code (H, M, E: 1,435 mm on a 600 V third rail; S, T, K: 1,067 mm
//   under a 1,500 V wire), never from the operator alone.
// - Dispatch: a train may run on a line only when four things agree: gauge,
//   traction (volts and how the current is collected; fuel burnt on board is
//   refused in a subway tunnel; an electric train is refused where there is
//   no wire), the car width against the line's structure gauge, and the
//   formation against both the line and the train.
// - Through running: every pair of consecutive lines must meet at a
//   junction of the table, and every line must take the train.
// - Twelve scenarios, sixteen standard cases and a 64-bit FNV-1a digest of
//   the canonical text, which `nagoya_wave2_network_gauge_audit.py --check`
//   pins to the same value from its own copy of the tables.
//
// Integers only, no shared state: the same inputs give the same results on
// every platform.

import Foundation

/// A line id split into its operator and its code.
public struct NagoyaWave2LineCode: Hashable, Sendable {
    public let operatorKey: String
    public let code: String

    /// `operator:code`, or `nil` when the id is not of that form.
    public static func parse(_ lineID: String) -> NagoyaWave2LineCode? {
        let parts = lineID.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        return NagoyaWave2LineCode(operatorKey: String(parts[0]), code: String(parts[1]))
    }
}

/// One reason a train may not run on a line.
public enum NagoyaWave2DispatchBlocker: Hashable, Sendable {
    case gauge(trainMm: Int, lineMm: Int)
    /// Fuel burnt on board in a subway tunnel.
    case combustionInSubway
    /// An electric train where there is no wire.
    case noWire
    case volts(train: Int, line: Int)
    case collection(train: NagoyaWave2Collection, line: NagoyaWave2Collection)
    /// The car is wider than the structure gauge by this many millimetres.
    case width(overMm: Int)
    case formationNotOnLine(cars: Int)
    case formationNotBuilt(cars: Int)

    public var code: String {
        switch self {
        case .gauge: "gauge"
        case .combustionInSubway: "traction:combustion"
        case .noWire: "traction:noWire"
        case .volts: "traction:volts"
        case .collection: "traction:collection"
        case .width(let overMm): "width:" + String(overMm)
        case .formationNotOnLine(let cars): "formationLine:" + String(cars)
        case .formationNotBuilt(let cars): "formationTrain:" + String(cars)
        }
    }
}

/// One reason a route is refused, with the line it is on where it has one.
public enum NagoyaWave2RouteBlocker: Hashable, Sendable {
    case onLine(String, NagoyaWave2DispatchBlocker)
    case noJunction(from: String, to: String)
    case unknownLine(String)
    case unknownTrain(String)
    case noLegs

    public var code: String {
        switch self {
        case .onLine(let lineID, let blocker): lineID + "/" + blocker.code
        case .noJunction(let from, let to): "junction:" + from + "~" + to
        case .unknownLine(let lineID): "unknownLine:" + lineID
        case .unknownTrain(let key): "unknownTrain:" + key
        case .noLegs: "noLegs"
        }
    }
}

/// The engine's answer for a route.
public struct NagoyaWave2DispatchVerdict: Hashable, Sendable {
    public let blockers: [NagoyaWave2RouteBlocker]

    public var accepted: Bool { blockers.isEmpty }

    /// `accepted`, or `rejected:` and the blockers' codes joined by `;`.
    public var code: String {
        accepted ? "accepted" : "rejected:" + blockers.map { blocker in blocker.code }.joined(separator: ";")
    }
}

/// One standard case: a value computed from the tables.
public struct NagoyaWave2StandardCase: Hashable, Sendable {
    public let id: String
    public let value: Int
}

/// Decision 1575's rules.
public enum NagoyaWave2NetworkGaugeEngine {
    /// The canonical text's FNV-1a 64; the audit pins the same value.
    public static let canonicalDigest: UInt64 = 0xD8CC_3142_00AC_3303

    // MARK: - Line codes, gauge and supply

    /// The subway's class for a line code, `nil` for a code it does not run.
    public static func subwayTraction(forCode code: String) -> NagoyaWave2TractionClass? {
        NagoyaWave2NetworkGaugeSpec.subwayCodeTraction[code]
    }

    /// Every line this decision knows, Wave 2 first, as the dispatch check
    /// reads them.
    public static var envelopes: [NagoyaWave2LineEnvelope] {
        NagoyaWave2NetworkGaugeSpec.lines.map { line in line.envelope } + NagoyaWave2NetworkGaugeSpec.neighbours.map { line in line.envelope }
    }

    public static func envelope(_ lineID: String) -> NagoyaWave2LineEnvelope? {
        envelopes.first { item in item.id == lineID }
    }

    public static func train(_ key: String) -> NagoyaWave2RollingStock? {
        NagoyaWave2NetworkGaugeSpec.rollingStock.first { item in item.key == key }
    }

    /// A line's class: for the subway, by its code; otherwise from the tables.
    public static func traction(ofLine lineID: String) -> NagoyaWave2TractionClass? {
        guard let parsed = NagoyaWave2LineCode.parse(lineID) else { return nil }
        if parsed.operatorKey == NagoyaWave2NetworkGaugeSpec.subwayOperator {
            return subwayTraction(forCode: parsed.code)
        }
        return envelope(lineID)?.traction
    }

    /// The gauges an operator's known lines use, smallest first.
    public static func gauges(ofOperator operatorKey: String) -> [Int] {
        let found = envelopes.compactMap { item -> Int? in
            guard let parsed = NagoyaWave2LineCode.parse(item.id), parsed.operatorKey == operatorKey else { return nil }
            return item.traction.gaugeMm
        }
        return Array(Set(found)).sorted()
    }

    // MARK: - Integer arithmetic

    /// The headway in tenths of a minute, 600 / tph rounded half up.
    public static func headwayTenthMin(tph: Int) -> Int {
        precondition(tph > 0, "a headway needs at least one train an hour")
        return (1_200 + tph) / (2 * tph)
    }

    /// Average distance between stations in metres, rounded down.
    public static func averageSpacingMetres(lengthTenthKm: Int, stations: Int) -> Int {
        precondition(stations > 1, "a spacing needs two stations")
        return lengthTenthKm * 100 / (stations - 1)
    }

    // MARK: - Dispatch

    /// Everything that keeps `train` in a formation of `cars` off `line`;
    /// empty when it may run there.
    public static func dispatchBlockers(train: NagoyaWave2RollingStock, line: NagoyaWave2LineEnvelope, cars: Int) -> [NagoyaWave2DispatchBlocker] {
        var found: [NagoyaWave2DispatchBlocker] = []
        let traction = line.traction
        if train.gaugeMm != traction.gaugeMm {
            found.append(.gauge(trainMm: train.gaugeMm, lineMm: traction.gaugeMm))
        }
        if train.propulsion.burnsFuel {
            if line.combustionBan { found.append(.combustionInSubway) }
        } else if traction.collection == .none {
            found.append(.noWire)
        } else {
            if train.propulsion.volts != traction.volts {
                found.append(.volts(train: train.propulsion.volts, line: traction.volts))
            }
            if train.propulsion.collection != traction.collection {
                found.append(.collection(train: train.propulsion.collection, line: traction.collection))
            }
        }
        if train.widthMm > line.maxCarWidthMm {
            found.append(.width(overMm: train.widthMm - line.maxCarWidthMm))
        }
        if !line.allowedCars.contains(cars) { found.append(.formationNotOnLine(cars: cars)) }
        if !train.formations.contains(cars) { found.append(.formationNotBuilt(cars: cars)) }
        return found
    }

    public static func hasJunction(_ first: String, _ second: String) -> Bool {
        NagoyaWave2NetworkGaugeSpec.junctions.contains { junction in junction.joins(first, second) }
    }

    /// The verdict for a train of `trainKey` in `cars` cars over `legs`, in order.
    public static func throughVerdict(legs: [String], trainKey: String, cars: Int) -> NagoyaWave2DispatchVerdict {
        var found: [NagoyaWave2RouteBlocker] = []
        let stock = train(trainKey)
        if stock == nil { found.append(.unknownTrain(trainKey)) }
        for (index, leg) in legs.enumerated() {
            if index > 0, !hasJunction(legs[index - 1], leg) {
                found.append(.noJunction(from: legs[index - 1], to: leg))
            }
            guard let line = envelope(leg) else {
                found.append(.unknownLine(leg))
                continue
            }
            if let stock {
                found += dispatchBlockers(train: stock, line: line, cars: cars).map { blocker in NagoyaWave2RouteBlocker.onLine(leg, blocker) }
            }
        }
        if legs.isEmpty { found.append(.noLegs) }
        return NagoyaWave2DispatchVerdict(blockers: found)
    }

    /// Each scenario's id and the verdict the engine gives it.
    public static func scenarioVerdicts() -> [(id: String, verdict: NagoyaWave2DispatchVerdict)] {
        NagoyaWave2NetworkGaugeSpec.scenarios.map { scenario in
            (id: scenario.id, verdict: throughVerdict(legs: scenario.legs, trainKey: scenario.trainKey, cars: scenario.cars))
        }
    }

    // MARK: - Standard cases

    private static func line(_ id: String) -> NagoyaWave2Line {
        guard let found = NagoyaWave2NetworkGaugeSpec.lines.first(where: { item in item.id == id }) else {
            preconditionFailure("decision 1575 has no line " + id)
        }
        return found
    }

    private static func stock(_ key: String) -> NagoyaWave2RollingStock {
        guard let found = train(key) else { preconditionFailure("decision 1575 has no train " + key) }
        return found
    }

    /// The sixteen standard cases, computed from the tables.
    public static func standardCases() -> [NagoyaWave2StandardCase] {
        let s = line("nagoyasubway:S")
        let t = line("nagoyasubway:T")
        let k = line("nagoyasubway:K")
        let nh = line("meitetsu:NH")
        let iy = line("meitetsu:IY")
        let cj = line("jrcentral:CJ")
        let cg = line("jrcentral:CG")
        let s6000 = stock("nagoyasubway-6000")
        let n3000 = stock("nagoyasubway-n3000")
        let jr313 = stock("jrcentral-313")
        let sOffpeak = s.offpeakTph ?? 0
        let sStations = s.stationCount ?? 0
        let tStations = t.stationCount ?? 0
        let sCars = s.peak[0].cars ?? 0
        let n3000Length = n3000.lengthMm ?? 0
        return [
            NagoyaWave2StandardCase(id: "sPeakHeadwayTenthMin", value: headwayTenthMin(tph: s.peak[0].tph)),
            NagoyaWave2StandardCase(id: "tPeakHeadwayTenthMin", value: headwayTenthMin(tph: t.peak[0].tph)),
            NagoyaWave2StandardCase(id: "kPeakHeadwayTenthMin", value: headwayTenthMin(tph: k.peak[0].tph)),
            NagoyaWave2StandardCase(id: "sOffpeakHeadwayTenthMin", value: headwayTenthMin(tph: sOffpeak)),
            NagoyaWave2StandardCase(id: "nhEastPeakHeadwayTenthMin", value: headwayTenthMin(tph: nh.peak[0].tph)),
            NagoyaWave2StandardCase(id: "nhWestPeakHeadwayTenthMin", value: headwayTenthMin(tph: nh.peak[1].tph)),
            NagoyaWave2StandardCase(id: "iyPeakHeadwayTenthMin", value: headwayTenthMin(tph: iy.peak[0].tph)),
            NagoyaWave2StandardCase(id: "cjPeakHeadwayTenthMin", value: headwayTenthMin(tph: cj.peak[0].tph)),
            NagoyaWave2StandardCase(id: "cgLocalHeadwayTenthMin", value: headwayTenthMin(tph: cg.peak[0].tph)),
            NagoyaWave2StandardCase(id: "jr313SubwayOverrunMm", value: jr313.widthMm - t.maxCarWidthMm),
            NagoyaWave2StandardCase(id: "subway6000MarginMm", value: s.maxCarWidthMm - s6000.widthMm),
            NagoyaWave2StandardCase(id: "sAverageSpacingM", value: averageSpacingMetres(lengthTenthKm: s.lengthTenthKm, stations: sStations)),
            NagoyaWave2StandardCase(id: "tAverageSpacingM", value: averageSpacingMetres(lengthTenthKm: t.lengthTenthKm, stations: tStations)),
            NagoyaWave2StandardCase(id: "sPeakCarsPerHour", value: s.peak[0].tph * sCars),
            NagoyaWave2StandardCase(id: "tConsistLengthMm", value: n3000Length * t.allowedCars[0]),
            NagoyaWave2StandardCase(id: "wave2RouteTenthKm", value: NagoyaWave2NetworkGaugeSpec.lines.reduce(0) { total, item in total + item.lengthTenthKm }),
        ]
    }

    /// What each standard case must give.
    public static let expectedStandardCases: [NagoyaWave2StandardCase] = [
        NagoyaWave2StandardCase(id: "sPeakHeadwayTenthMin", value: 46),
        NagoyaWave2StandardCase(id: "tPeakHeadwayTenthMin", value: 46),
        NagoyaWave2StandardCase(id: "kPeakHeadwayTenthMin", value: 86),
        NagoyaWave2StandardCase(id: "sOffpeakHeadwayTenthMin", value: 100),
        NagoyaWave2StandardCase(id: "nhEastPeakHeadwayTenthMin", value: 18),
        NagoyaWave2StandardCase(id: "nhWestPeakHeadwayTenthMin", value: 21),
        NagoyaWave2StandardCase(id: "iyPeakHeadwayTenthMin", value: 55),
        NagoyaWave2StandardCase(id: "cjPeakHeadwayTenthMin", value: 86),
        NagoyaWave2StandardCase(id: "cgLocalHeadwayTenthMin", value: 300),
        NagoyaWave2StandardCase(id: "jr313SubwayOverrunMm", value: 228),
        NagoyaWave2StandardCase(id: "subway6000MarginMm", value: 4),
        NagoyaWave2StandardCase(id: "sAverageSpacingM", value: 955),
        NagoyaWave2StandardCase(id: "tAverageSpacingM", value: 1_073),
        NagoyaWave2StandardCase(id: "sPeakCarsPerHour", value: 65),
        NagoyaWave2StandardCase(id: "tConsistLengthMm", value: 120_000),
        NagoyaWave2StandardCase(id: "wave2RouteTenthKm", value: 4_160),
    ]

    // MARK: - Canonical text and digest

    private static func optional(_ value: Int?) -> String {
        guard let value else { return "-" }
        return String(value)
    }

    private static func list(_ values: [Int]) -> String {
        values.map { value in String(value) }.joined(separator: ",")
    }

    private static func flag(_ value: Bool) -> String { value ? "1" : "0" }

    /// The canonical text, one row a line, the audit's `canonical_lines`.
    public static func canonicalLines() -> [String] {
        let spec = NagoyaWave2NetworkGaugeSpec.self
        var out = ["decision|" + String(spec.decision) + "|" + spec.task]
        for item in spec.lines {
            let peak = item.peak.map { segment in segment.label + ":" + String(segment.tph) + ":" + optional(segment.cars) }.joined(separator: ",")
            let fields: [String] = [
                "line", item.id, item.traction.rawValue, String(item.traction.gaugeMm), String(item.traction.volts),
                String(item.lengthTenthKm), optional(item.stationCount), peak, optional(item.offpeakTph), optional(item.maxKmh),
                String(item.maxCarWidthMm), list(item.allowedCars), flag(item.combustionBan),
            ]
            out.append(fields.joined(separator: "|"))
        }
        for item in spec.neighbours {
            let fields: [String] = ["neighbour", item.id, item.traction.rawValue, String(item.maxCarWidthMm), list(item.allowedCars), flag(item.combustionBan)]
            out.append(fields.joined(separator: "|"))
        }
        for item in spec.rollingStock {
            let fields: [String] = [
                "train", item.key, String(item.gaugeMm), item.propulsion.rawValue, optional(item.lengthMm), String(item.widthMm),
                optional(item.heightMm), optional(item.doors), list(item.formations), optional(item.pantographs),
            ]
            out.append(fields.joined(separator: "|"))
        }
        for item in spec.junctions {
            out.append(["junction", item.station, item.lineA, item.lineB].joined(separator: "|"))
        }
        out.append("constant|hidaDailyRoundTrips|" + String(spec.hidaDailyRoundTrips))
        for code in spec.subwayCodeTraction.keys.sorted() {
            if let traction = spec.subwayCodeTraction[code] {
                out.append("subwayCode|" + code + "|" + traction.rawValue)
            }
        }
        for row in scenarioVerdicts() {
            out.append("scenario|" + row.id + "|" + row.verdict.code)
        }
        for item in standardCases() {
            out.append("case|" + item.id + "|" + String(item.value))
        }
        for item in spec.facts {
            out.append("fact|" + item.key + "|" + item.evidence.rawValue)
        }
        return out
    }

    /// FNV-1a 64 over UTF-8 bytes.
    public static func fnv1a64(_ text: String) -> UInt64 {
        var value: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            value ^= UInt64(byte)
            value = value &* 0x0000_0100_0000_01B3
        }
        return value
    }

    /// The digest of the canonical text.
    public static func digest() -> UInt64 {
        fnv1a64(canonicalLines().joined(separator: "\n"))
    }

    /// The digest as sixteen upper-case hex digits.
    public static func hex(_ value: UInt64) -> String {
        let digits = String(value, radix: 16, uppercase: true)
        return String(repeating: "0", count: max(0, 16 - digits.count)) + digits
    }
}
