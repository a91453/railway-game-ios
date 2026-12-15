import Foundation

/// Decision 1383. Phase 2B B8 in Swift: the connection and throat contract of
/// decision 1371 (`tools/kansai-map/quad_jrwest_a_connections.json`), checked
/// against the B1 layout (`quad_jrwest_a.json`) and the 150 B2 runs
/// (`quad_jrwest_a_daytime_runs.json`), and a table of where the JR-A core
/// meets other lines: a shared station with a transfer, or a track junction
/// a train runs through. Synthetic test data only; nothing here is bought,
/// laid, saved or shown, and no game state changes.
enum RealLineQuadConnections {
    /// The seven B8 hubs, in the contract's order (decision 1371's `HUBS`).
    static let hubCodes = ["JR-A38", "JR-A46", "JR-A47", "JR-A49", "JR-A54", "JR-A61", "JR-A63"]
    /// Transfer seconds per path (decision 1371): same island, cross island,
    /// change of level. A same-face pair uses the same-island 60.
    static let transferSeconds = ["sameIsland": 60, "crossIsland": 180, "changeLevel": 240]
    /// Resource kinds, in the contract's order.
    static let resourceKinds = ["section", "switch", "crossing", "face", "siding"]
    /// The end of the synthetic service day, 28:00 in JST seconds.
    static let serviceDayEnd = 100_800
    static let notice = "合成驗證例，核定前不冒稱實車還原"

    struct ContractError: Error, Equatable, Sendable, CustomStringConvertible {
        let message: String
        var description: String { "B8: " + message }
    }

    static func require(_ condition: Bool, _ message: @autoclosure () -> String) throws {
        if !condition {
            throw ContractError(message: message())
        }
    }

    /// The character at `index` as a one-letter string ("" past the end).
    static func letter(_ text: String, _ index: Int) -> String {
        String(text.dropFirst(index).prefix(1))
    }

    // MARK: - Inputs (only the fields B8 reads)

    struct Layout: Decodable, Sendable {
        struct Face: Decodable, Sendable {
            let faceID: String
            let trackKey: String
            let islandID: String?
            let boardRule: String
            let operational: Bool
            let daytimeEnabled: Bool
            let maxCars: Int
            let publicNumber: Int?
            let peakWindowOnly: Bool?
        }

        struct SpecialCase: Decodable, Sendable {
            let sharedWith: [String]?
        }

        struct Station: Decodable, Sendable {
            let code: String
            let zh: String
            let elevated: Bool
            let trackKeys: [String]
            let faces: [Face]
            let excludedPublicTracks: [Int]?
            let specialCase: SpecialCase?
        }

        struct Section: Decodable, Sendable {
            let fromCode: String
            let toCode: String
            let lengthKm: Double
            let maxSpeedKmh: [String: Int]
        }

        struct Services: Decodable, Sendable {
            struct MorningRapid: Decodable, Sendable {
                let peakOnlyOuterStops: [String]
            }
            let morningRapid: MorningRapid
        }

        let realLineID: String
        let layoutVersion: String
        let gaugeMm: Int
        let electrification: String
        let services: Services
        let stations: [Station]
        let sections: [Section]
    }

    struct Diagram: Decodable, Sendable {
        struct Call: Decodable, Sendable {
            let code: String
            let arrSec: Int
            let depSec: Int
            let trackKey: String
            let faceID: String?
            let publicNumber: Int?
        }

        struct Run: Decodable, Sendable {
            let id: String
            let service: String
            let direction: String
            let lane: String
            let cars: Int
            let origin: String
            let destination: String
            let calls: [Call]
        }

        let realLineID: String
        let layoutVersion: String
        let windowSec: [Int]
        let clearanceSec: Int
        let runs: [Run]
    }

    struct Spec: Decodable, Sendable {
        struct Resources: Decodable, Sendable {
            let kinds: [String]
            let blockMetres: Int
            let approachSec: Int
            let clearanceSec: Int
            let branchCrossing: [String]
            let turnMoveSec: Int
            let turnReadySec: Int
        }

        struct Hub: Decodable, Sendable {
            let name: String
            let tracks: [String: [String]]
            let excludedPublicTracks: [Int]?
            let path: String
            let match: String
            let pairs: [[String: String]]
        }

        struct Morning: Decodable, Sendable {
            let windowSec: [Int]
            let peakFaces: [String]
            let outerSpans: [String: [[String]]]
        }

        struct Overtake: Decodable, Sendable {
            struct Stop: Decodable, Sendable {
                let id: String
                let track: String
                let arrSec: Int
                let depSec: Int
            }

            struct Pass: Decodable, Sendable {
                let id: String
                let track: String
                let atSec: Int
            }

            let stop: Stop
            let pass: Pass
        }

        struct DepotRun: Decodable, Sendable {
            let id: String
            let from: String
            let depSec: Int
            let via: String
            let atSec: Int
            let to: String
            let arrSec: Int
            let tracks: [String]
        }

        let decision: Int
        let testDataOnly: Bool
        let realLineID: String
        let layoutVersion: String
        let notice: String
        let transferSec: [String: Int]
        let maxHoldSec: Int
        let rejectWaitCycles: Bool
        let resources: Resources
        let hubs: [String: Hub]
        let morning: Morning
        let ashiyaOvertake: Overtake
        let hyogo: DepotRun
    }

    // MARK: - Compiled runs and reservations

    struct Call: Hashable, Sendable {
        let code: String
        var arrSec: Int
        var depSec: Int
        var trackKey: String
        var faceID: String?
        /// The main line it comes in on, and leaves on ("LD", "EU").
        var entry: String
        var exit: String
    }

    struct Run: Hashable, Sendable {
        let id: String
        let service: String
        let direction: String
        let cars: Int
        let origin: String
        let destination: String
        var calls: [Call]

        func call(at code: String) throws -> Call {
            guard let call = calls.first(where: { $0.code == code }) else {
                throw ContractError(message: "\(id): no call at \(code)")
            }
            return call
        }
    }

    struct Resource: Hashable, Sendable {
        let station: String
        let kind: String
        let key: String
    }

    /// One reservation of one resource, half open: [start, end).
    struct Lock: Hashable, Sendable {
        let station: String
        let kind: String
        let key: String
        let start: Int
        let end: Int
        let train: String

        var resource: Resource { Resource(station: station, kind: kind, key: key) }

        func overlaps(_ other: Lock) -> Bool { start < other.end && other.start < end }
    }

    struct Conflict: Hashable, Sendable {
        let first: Lock
        let second: Lock
    }

    /// A planned connection: the feeder's passengers board the receiver.
    struct Pair: Hashable, Sendable {
        let code: String
        let feeder: String
        let receiver: String
        let path: String
        let seconds: Int
    }

    enum Miss: Hashable, Sendable {
        case sameFaceNotClear
        case waitCycle
        case overHoldCap(Int)
        case occupied(String)
        case pastServiceDay
        case breaksAccepted

        /// The reason as decision 1371's report writes it.
        var reason: String {
            switch self {
            case .sameFaceNotClear: "同面未清空"
            case .waitCycle: "循環等待"
            case .overHoldCap(let cap): "超過\(cap)秒"
            case .occupied(let kind): "占用衝突/" + kind
            case .pastServiceDay: "超出營業日"
            case .breaksAccepted: "破壞既有接續"
            }
        }
    }

    struct Outcome: Hashable, Sendable {
        let pair: Pair
        /// Seconds the receiver would have to wait (0 when it already fits).
        let wait: Int
        let miss: Miss?
    }

    struct HubSummary: Hashable, Sendable {
        let code: String
        let name: String
        let planned: Int
        let achieved: Int
        let missed: Int
        /// Reservations at the station by kind, in `resourceKinds` order.
        let counts: [Int]
        /// Switch and crossing seconds summed, parallel resources apart.
        let throatSeconds: Int
    }

    struct Report: Sendable {
        let runs: [Run]
        let locks: [Lock]
        let outcomes: [Outcome]
        let conflicts: [Conflict]
        let hubNames: [String: String]

        var achieved: Int { outcomes.filter { $0.miss == nil }.count }
        var missed: Int { outcomes.count - achieved }
        var heldAndAchieved: Int { outcomes.filter { $0.miss == nil && $0.wait > 0 }.count }

        var missReasons: [String: Int] {
            var out: [String: Int] = [:]
            for outcome in outcomes {
                if let miss = outcome.miss {
                    out[miss.reason, default: 0] += 1
                }
            }
            return out
        }

        /// Every run's planned connections, as feeder or receiver: the
        /// index between the 192 pairs and the 150 B2 runs.
        var pairsByRun: [String: [Pair]] {
            var out: [String: [Pair]] = [:]
            for outcome in outcomes {
                out[outcome.pair.feeder, default: []].append(outcome.pair)
                if outcome.pair.receiver != outcome.pair.feeder {
                    out[outcome.pair.receiver, default: []].append(outcome.pair)
                }
            }
            return out
        }

        func summary(of code: String) -> HubSummary {
            let group = outcomes.filter { $0.pair.code == code }
            let missed = group.filter { $0.miss != nil }.count
            let local = locks.filter { $0.station == code }
            let counts = RealLineQuadConnections.resourceKinds.map { kind in local.filter { $0.kind == kind }.count }
            let throat = local.filter { $0.kind == "switch" || $0.kind == "crossing" }.reduce(0) { $0 + $1.end - $1.start }
            return HubSummary(
                code: code, name: hubNames[code] ?? code, planned: group.count, achieved: group.count - missed,
                missed: missed, counts: counts, throatSeconds: throat
            )
        }

        /// A readable report: one line per hub, the reasons and totals.
        var diagnostics: String {
            var lines = [RealLineQuadConnections.notice, "樞紐 預定 達成 失接 有向區間 道岔 交叉區 月台股 引上線 咽喉占用秒"]
            for code in RealLineQuadConnections.hubCodes {
                let s = summary(of: code)
                let counts = s.counts.map(String.init).joined(separator: " ")
                lines.append("\(s.name) \(s.planned) \(s.achieved) \(s.missed) \(counts) \(s.throatSeconds)")
            }
            let reasons = missReasons.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
            lines.append("失接原因 " + (reasons.isEmpty ? "無" : reasons.joined(separator: " ")))
            lines.append(
                "路徑 \(runs.count) 預定 \(outcomes.count) 達成 \(achieved) 失接 \(missed) 加等達成 \(heldAndAchieved) 衝突 \(conflicts.count)"
            )
            for conflict in conflicts {
                let a = conflict.first, b = conflict.second
                lines.append("衝突 \(a.station)/\(a.kind)/\(a.key) \(a.train) \(b.train) \(max(a.start, b.start)) \(min(a.end, b.end))")
            }
            return lines.joined(separator: "\n")
        }
    }
}

// MARK: - Cross-system links

extension RealLineQuadConnections {
    enum Level: String, Hashable, Sendable {
        case ground, elevated, underground
    }

    enum Power: String, Hashable, Sendable {
        case dc1500Overhead = "DC 1500 V overhead"
        case dc750ThirdRail = "DC 750 V third rail"
        case ac25kOverhead = "AC 25 kV overhead"
    }

    enum LinkKind: String, Hashable, Sendable {
        /// A shared station: passengers change trains, no track joins.
        case transfer
        /// A track junction trains run through.
        case throughRunning
    }

    /// Where the JR-A core meets another line.
    struct Link: Hashable, Sendable {
        let stationCode: String
        /// The other line's real line ID (`osakametro:M`); `jrwest:A` for
        /// the main line's own continuation past the core's end.
        let target: String
        let kind: LinkKind
        /// The level of the other line's platforms or junction; `nil` is
        /// undeclared and refused.
        let level: Level?
        let gaugeMm: Int
        let power: Power
        /// The B2 run terminal it carries (`A49/Takarazuka`), through only.
        let branch: String?
        /// The core's station tracks the junction joins; empty for a transfer.
        let tracks: [String]
    }

    /// The JR-A core's links. Shared stations from `quad_jrwest_a.json`'s
    /// `specialCase.sharedWith`, levels from its notes (Kyoto's elevated
    /// Tokaido Shinkansen, Shin-Osaka's elevated subway and Shinkansen, Osaka's
    /// Loop Line at the same height on its own tracks), junctions from the B2
    /// terminals beyond the core. Gauges follow `TrackGauge.ofRealLine`
    /// (decisions 970 and 1265); power is each operator's published system.
    static let jrwestALinks: [Link] = [
        Link(stationCode: "JR-A31", target: "tokaidoshinkansen:TK", kind: .transfer, level: .elevated,
             gaugeMm: 1_435, power: .ac25kOverhead, branch: nil, tracks: []),
        Link(stationCode: "JR-A46", target: "osakametro:M", kind: .transfer, level: .elevated,
             gaugeMm: 1_435, power: .dc750ThirdRail, branch: nil, tracks: []),
        Link(stationCode: "JR-A46", target: "sanyoshinkansen:SYK", kind: .transfer, level: .elevated,
             gaugeMm: 1_435, power: .ac25kOverhead, branch: nil, tracks: []),
        Link(stationCode: "JR-A46", target: "tokaidoshinkansen:TK", kind: .transfer, level: .elevated,
             gaugeMm: 1_435, power: .ac25kOverhead, branch: nil, tracks: []),
        Link(stationCode: "JR-A47", target: "jrwest:O", kind: .transfer, level: .elevated,
             gaugeMm: 1_067, power: .dc1500Overhead, branch: nil, tracks: []),
        Link(stationCode: "JR-A49", target: "jrwest:G", kind: .throughRunning, level: .ground,
             gaugeMm: 1_067, power: .dc1500Overhead, branch: "A49/Takarazuka", tracks: ["LD", "LU"]),
        Link(stationCode: "JR-A49", target: "jrwest:H", kind: .throughRunning, level: .ground,
             gaugeMm: 1_067, power: .dc1500Overhead, branch: "A49/Tozai", tracks: ["LD", "LU"]),
        Link(stationCode: "JR-A63", target: "jrwest:A", kind: .throughRunning, level: .ground,
             gaugeMm: 1_067, power: .dc1500Overhead, branch: "A63/Suma", tracks: ["LD", "LU"]),
        Link(stationCode: "JR-A63", target: "jrwest:A", kind: .throughRunning, level: .ground,
             gaugeMm: 1_067, power: .dc1500Overhead, branch: "A63/NishiAkashi", tracks: ["LD", "LU"]),
    ]

    /// The station a B2 terminal belongs to: `A49/Tozai` is at `JR-A49`.
    static func station(ofBranch branch: String) -> String? {
        guard let head = branch.split(separator: "/", maxSplits: 1).first, branch.contains("/") else { return nil }
        return "JR-" + head
    }

    /// A terminal beyond the core names another line (`A49/Takarazuka`),
    /// a core one a station track (`A49/L_TURN`, `A31/E`).
    static func isBeyondCore(_ branch: String) -> Bool {
        guard let name = branch.split(separator: "/", maxSplits: 1).dropFirst().first else { return false }
        return name.contains { $0.isLowercase }
    }

    struct LinkProblem: Hashable, Sendable, CustomStringConvertible {
        enum Kind: String, Hashable, Sendable {
            case missingHub, missingLink, unknownHub, unknownTransfer, unknownBranch, duplicate
            case gaugeMismatchThrough, powerMismatchThrough, undeclaredLevel, gradeSeparatedThrough
            case unknownTrack, unknownPower
        }

        let kind: Kind
        let stationCode: String
        let target: String
        let detail: String

        var description: String { "[\(stationCode)] \(target)：\(detail)" }
    }
}

// MARK: - The validator

enum QuadConnectionValidator {
    typealias C = RealLineQuadConnections

    // MARK: B8 contract and schedule (decision 1371, ported)

    /// Reads the three files and runs the B8 check. Throws on a contract
    /// error; conflicts and missed connections are in the report.
    static func evaluate(layout: Data, diagram: Data, spec: Data) throws -> C.Report {
        let decoder = JSONDecoder()
        return try evaluate(
            layout: decoder.decode(C.Layout.self, from: layout),
            diagram: decoder.decode(C.Diagram.self, from: diagram),
            spec: decoder.decode(C.Spec.self, from: spec)
        )
    }

    static func evaluate(layout: C.Layout, diagram: C.Diagram, spec: C.Spec) throws -> C.Report {
        try C.require(layout.realLineID == diagram.realLineID && layout.layoutVersion == diagram.layoutVersion,
                      "B1 and B2 disagree")
        var stations: [String: C.Layout.Station] = [:]
        for station in layout.stations {
            try C.require(stations.updateValue(station, forKey: station.code) == nil, "\(station.code): duplicate station")
        }
        var sections: [String: C.Layout.Section] = [:]
        for section in layout.sections {
            sections[sectionKey(section.fromCode, section.toCode)] = section
        }
        try validate(spec: spec, layout: layout, diagram: diagram, stations: stations)
        let runs = try diagram.runs.map { try compile($0, stations: stations, morning: spec.morning) }
        let overtake = spec.ashiyaOvertake
        let names = runs.map(\.id) + [overtake.stop.id, overtake.pass.id, spec.hyogo.id]
        try C.require(Set(names).count == names.count, "duplicate train ID")
        let fixed = try turnLocks(runs, policy: spec.resources) + exampleLocks(spec, stations: stations)
        let pairs = try requests(runs, spec: spec, window: diagram.windowSec)
        try C.require(Set(pairs).count == pairs.count, "duplicate connection")
        return try schedule(runs, pairs: pairs, sections: sections, spec: spec, fixed: fixed,
                            hubNames: spec.hubs.mapValues(\.name))
    }

    static func sectionKey(_ a: String, _ b: String) -> String { a < b ? a + "|" + b : b + "|" + a }

    static func validate(spec: C.Spec, layout: C.Layout, diagram: C.Diagram,
                         stations: [String: C.Layout.Station]) throws {
        let missing = C.hubCodes.filter { spec.hubs[$0] == nil }
        let extra = spec.hubs.keys.filter { !C.hubCodes.contains($0) }.sorted()
        try C.require(missing.isEmpty && extra.isEmpty,
                      "缺樞紐 \(missing.joined(separator: ",")) 多餘樞紐 \(extra.joined(separator: ","))")
        try C.require(spec.decision == 1371 && spec.testDataOnly && spec.realLineID == layout.realLineID
                      && spec.layoutVersion == layout.layoutVersion && spec.notice.contains(C.notice),
                      "invalid B8 header or hubs")
        try C.require(spec.transferSec == C.transferSeconds && spec.maxHoldSec == 120 && spec.rejectWaitCycles,
                      "invalid transfer policy")
        let policy = spec.resources
        try C.require(policy.kinds == C.resourceKinds && policy.clearanceSec == diagram.clearanceSec
                      && policy.blockMetres == 500 && policy.approachSec == 10
                      && policy.turnMoveSec == 60 && policy.turnReadySec == 360
                      && Set(policy.branchCrossing) == ["A49/Takarazuka", "A49/Tozai", "A49/L_TURN"],
                      "invalid resource policy")
        let morning = spec.morning
        let morningRuns = Set(diagram.runs.filter { $0.service == "Rm" }.map(\.id))
        try C.require(morning.windowSec == [21_600, 32_400]
                      && morning.peakFaces == layout.services.morningRapid.peakOnlyOuterStops
                      && Set(morning.outerSpans.keys) == morningRuns,
                      "invalid morning authorization")
        try C.require(diagram.windowSec.count == 2, "invalid B2 window")
        for code in C.hubCodes {
            guard let hub = spec.hubs[code], let station = stations[code] else {
                throw C.ContractError(message: "\(code): unknown hub station")
            }
            try C.require((hub.excludedPublicTracks ?? []) == (station.excludedPublicTracks ?? []),
                          "\(code): excluded tracks disagree")
            let path = hub.path
            try C.require((C.transferSeconds[path] != nil || path == "sameFace")
                          && (hub.match == "nearest" || hub.match == "next") && !hub.pairs.isEmpty,
                          "\(code): invalid connection rule")
            if code == "JR-A49" {
                try C.require(path == "crossIsland" || path == "changeLevel", "JR-A49: island not confirmed")
            }
            let faces = Dictionary(station.faces.map { ($0.trackKey, $0) }, uniquingKeysWith: { _, last in last })
            for direction in ["D", "U"] {
                guard let pair = hub.tracks[direction], pair.count == 2,
                      let x = faces[pair[0]], let y = faces[pair[1]] else {
                    throw C.ContractError(message: "\(code): invalid face pair")
                }
                try C.require((pair[0] == pair[1]) == (path == "sameFace"), "\(code): invalid face pair")
                if path == "sameIsland" {
                    let island = x.islandID ?? ""
                    try C.require(!island.isEmpty && island == y.islandID, "\(code): not on same island")
                }
                for rule in hub.pairs {
                    try C.require(["R>P", "P>R", "S>P", "P>S"].contains(rule[direction] ?? ""), "\(code): invalid pair")
                }
            }
        }
    }

    /// What `checkFace` needs of a call and of its train.
    struct Visit: Sendable {
        let trackKey: String
        let arrSec: Int
        let depSec: Int
        let faceID: String?
        let publicNumber: Int?
    }

    struct Train: Sendable {
        let id: String
        let service: String
        let direction: String
        let cars: Int
    }

    static func checkFace(_ station: C.Layout.Station, _ call: Visit, _ run: Train, _ morning: C.Spec.Morning) throws {
        let code = station.code, track = call.trackKey
        try C.require(station.trackKeys.contains(track) && C.letter(track, 1) == run.direction,
                      "\(code): wrong track \(track)")
        guard let faceID = call.faceID else {
            try C.require(call.arrSec == call.depSec && !track.hasSuffix("_STOP") && call.publicNumber == nil,
                          "\(code): invalid pass")
            return
        }
        guard let face = station.faces.first(where: { $0.faceID == faceID }), face.trackKey == track else {
            throw C.ContractError(message: "\(code): mismatched face \(track)")
        }
        let number = face.publicNumber
        let excluded = number.map { (station.excludedPublicTracks ?? []).contains($0) } ?? false
        try C.require(!excluded && (call.publicNumber ?? number) == number, "\(code): excluded or mismatched public track")
        try C.require(run.cars > 0 && run.cars <= face.maxCars && call.arrSec < call.depSec, "\(code): length or dwell")
        if face.boardRule == "peak_only" {
            guard morning.windowSec.count == 2 else { throw C.ContractError(message: "invalid morning window") }
            let start = morning.windowSec[0], end = morning.windowSec[1]
            try C.require(run.service == "Rm" && morning.outerSpans[run.id] != nil && morning.peakFaces.contains(code)
                          && face.peakWindowOnly == true && !face.daytimeEnabled
                          && start <= call.arrSec && call.arrSec < call.depSec && call.depSec < end,
                          "\(code): unauthorized peak stop")
        } else {
            try C.require(face.boardRule == "open" && face.operational && face.daytimeEnabled, "\(code): closed face")
        }
    }

    /// Lays only the named morning spans on the outer pair; keeps every pass
    /// and both adjacent main lines of each call.
    static func compile(_ run: C.Diagram.Run, stations: [String: C.Layout.Station],
                        morning: C.Spec.Morning) throws -> C.Run {
        let calls = run.calls
        let direction = run.direction
        var lines = Array(repeating: (run.lane == "express" ? "E" : "L") + direction, count: max(0, calls.count - 1))
        var faces = calls.map(\.faceID)
        var tracks = calls.map(\.trackKey)
        if run.service == "Rm" {
            let codes = calls.map(\.code)
            for span in morning.outerSpans[run.id] ?? [] {
                guard span.count == 2, let i = codes.firstIndex(of: span[0]), let j = codes.firstIndex(of: span[1]) else {
                    throw C.ContractError(message: "invalid morning span")
                }
                let ends = Set(span)
                try C.require((ends == ["JR-A38", "JR-A54"] || ends == ["JR-A58", "JR-A61"])
                              && i < j && lines[i..<j].allSatisfy { $0.hasPrefix("L") },
                              "invalid morning span")
                for k in i..<j {
                    lines[k] = "E" + direction
                }
                for k in i...j {
                    let code = codes[k]
                    let track = "E" + direction + (code == "JR-A54" ? "_STOP" : "")
                    tracks[k] = track
                    if faces[k] != nil {
                        guard let face = stations[code]?.faces.first(where: { $0.trackKey == track }) else {
                            throw C.ContractError(message: "\(code): missing morning face")
                        }
                        faces[k] = face.faceID
                    }
                }
            }
            let used = Set(codes.indices.filter { tracks[$0].hasPrefix("E") && morning.peakFaces.contains(codes[$0]) }
                .map { codes[$0] })
            try C.require(used == Set(morning.peakFaces), "\(run.id): incomplete morning route")
        }
        let train = Train(id: run.id, service: run.service, direction: direction, cars: run.cars)
        var out: [C.Call] = []
        for (i, call) in calls.enumerated() {
            guard let station = stations[call.code] else {
                throw C.ContractError(message: "\(run.id): unknown station \(call.code)")
            }
            let visit = Visit(trackKey: tracks[i], arrSec: call.arrSec, depSec: call.depSec,
                              faceID: faces[i], publicNumber: call.publicNumber)
            try checkFace(station, visit, train, morning)
            let own = String(tracks[i].prefix(2))
            out.append(C.Call(
                code: call.code, arrSec: call.arrSec, depSec: call.depSec, trackKey: tracks[i], faceID: faces[i],
                entry: i > 0 ? lines[i - 1] : own, exit: i < lines.count ? lines[i] : own
            ))
        }
        return C.Run(id: run.id, service: run.service, direction: direction, cars: run.cars,
                     origin: run.origin, destination: run.destination, calls: out)
    }

    /// The station track covers passes too. A diverging route locks both
    /// switch legs and the crossing on its side.
    static func stationLocks(_ code: String, train: String, arr: Int, dep: Int, track: String, entry: String,
                             exit: String, policy: C.Spec.Resources, turnSide: String? = nil) -> [C.Lock] {
        let margin = policy.clearanceSec, lead = policy.approachSec
        var out = [C.Lock(station: code, kind: "face", key: track, start: arr, end: dep + margin, train: train)]
        if !(C.hubCodes.contains(code) || code == "JR-A58") && entry == exit && exit == track {
            return out
        }
        let own = String(track.prefix(2))
        for (side, line, event) in [("in", entry, arr), ("out", exit, dep)] {
            var start = event - lead, end = event + margin
            if side == turnSide {
                if side == "in" {
                    start -= policy.turnMoveSec
                } else {
                    end += policy.turnMoveSec
                }
            }
            // At Ashiya the platform branch and the platformless through
            // line share each end independently.
            for leg in Set([line, own]).sorted() {
                out.append(C.Lock(station: code, kind: "switch", key: side + "-" + leg, start: start, end: end, train: train))
            }
            if line != own {
                out.append(C.Lock(station: code, kind: "crossing", key: side + "-" + C.letter(line, 1),
                                  start: start, end: end, train: train))
            }
        }
        return out
    }

    static func runLocks(_ run: C.Run, sections: [String: C.Layout.Section], policy: C.Spec.Resources) throws -> [C.Lock] {
        let calls = run.calls, name = run.id, margin = policy.clearanceSec
        var out: [C.Lock] = []
        for (index, c) in calls.enumerated() {
            var turn: String?
            if index == 0 && run.origin == "A49/L_TURN" {
                turn = "in"
            }
            if index == calls.count - 1 && run.destination == "A49/L_TURN" {
                turn = "out"
            }
            out += stationLocks(c.code, train: name, arr: c.arrSec, dep: c.depSec, track: c.trackKey,
                                entry: c.entry, exit: c.exit, policy: policy, turnSide: turn)
        }
        for (a, b) in zip(calls, calls.dropFirst()) {
            let line = a.exit
            guard let section = sections[sectionKey(a.code, b.code)],
                  let speed = section.maxSpeedKmh[C.letter(line, 0)] else {
                throw C.ContractError(message: "\(name): no section \(a.code)-\(b.code)")
            }
            let dep = a.depSec, duration = b.arrSec - a.depSec
            try C.require(line == b.entry && Double(duration * speed) >= section.lengthKm * 3_600,
                          "\(name): disconnected or too fast at \(a.code)")
            // Synthetic equal-distance blocks allow following without passing.
            let n = Int((section.lengthKm * 1_000 / Double(policy.blockMetres)).rounded(.up))
            for i in 0..<max(0, n) {
                out.append(C.Lock(station: a.code, kind: "section", key: "\(line)>\(b.code)/\(i)",
                                  start: dep + duration * i / n, end: dep + duration * (i + 1) / n + margin, train: name))
            }
        }
        if let first = calls.first, let last = calls.last {
            for (branch, t, origin) in [(run.origin, first.arrSec, true), (run.destination, last.depSec, false)]
            where policy.branchCrossing.contains(branch) {
                let move = branch == "A49/L_TURN" ? policy.turnMoveSec : 0
                let start = (origin ? t - move : t) - policy.approachSec
                let end = (origin ? t : t + move) + margin
                out.append(C.Lock(station: "JR-A49", kind: "crossing", key: "branches", start: start, end: end, train: name))
                out.append(C.Lock(station: "JR-A49", kind: "switch", key: branch, start: start, end: end, train: name))
            }
        }
        return out
    }

    static func turnLocks(_ runs: [C.Run], policy: C.Spec.Resources) throws -> [C.Lock] {
        let moves = runs.filter { $0.destination == "A49/L_TURN" }
            .compactMap { run in run.calls.last.map { ($0.depSec, run.id) } }
            .sorted { $0 < $1 }
        let returns = runs.filter { $0.origin == "A49/L_TURN" }.compactMap { $0.calls.first?.arrSec }.sorted()
        try C.require(moves.count == 2 && returns.count == 2, "unbalanced turnbacks")
        var out: [C.Lock] = []
        for (move, end) in zip(moves, returns) {
            try C.require(move.0 + policy.turnReadySec <= end - policy.turnMoveSec, "turnback not ready")
            out.append(C.Lock(station: "JR-A49", kind: "siding", key: "L_TURN", start: move.0,
                              end: end + policy.clearanceSec, train: move.1))
        }
        return out
    }

    /// Ashiya's outer overtake and the Hyogo depot run: checked and
    /// reserved, not added to the B2 runs or stock.
    static func exampleLocks(_ spec: C.Spec, stations: [String: C.Layout.Station]) throws -> [C.Lock] {
        let policy = spec.resources
        let stop = spec.ashiyaOvertake.stop, through = spec.ashiyaOvertake.pass
        try C.require(stop.track == "ED_STOP" && through.track == "ED"
                      && stop.arrSec < through.atSec && through.atSec < stop.depSec, "invalid Ashiya overtake")
        guard let ashiya = stations["JR-A54"] else { throw C.ContractError(message: "no JR-A54") }
        let trial = Train(id: "", service: "", direction: "D", cars: 12)
        var out: [C.Lock] = []
        let visits: [(String, String, Int, Int, String?)] = [
            (stop.id, stop.track, stop.arrSec, stop.depSec, "A54-ED_STOP"),
            (through.id, through.track, through.atSec, through.atSec, nil),
        ]
        for (id, track, arr, dep, face) in visits {
            try checkFace(ashiya, Visit(trackKey: track, arrSec: arr, depSec: dep, faceID: face, publicNumber: nil),
                          trial, spec.morning)
            out += stationLocks("JR-A54", train: id, arr: arr, dep: dep, track: track, entry: "ED", exit: "ED", policy: policy)
        }
        let h = spec.hyogo
        let a = h.depSec, b = h.atSec, c = h.arrSec
        try C.require(h.from == "JR-A63" && h.via == "JR-A64" && h.to == "depot" && h.tracks == ["ED", "LD"]
                      && 23 * 3_600 <= a && a < 86_400 && 86_400 <= b && b < c && c < C.serviceDayEnd,
                      "invalid Hyogo depot route")
        guard let from = stations[h.from] else { throw C.ContractError(message: "no \(h.from)") }
        let margin = policy.clearanceSec
        let entry = h.tracks[0], onward = h.tracks[1]
        try checkFace(from, Visit(trackKey: entry, arrSec: a - 30, depSec: a, faceID: "A63-ED", publicNumber: nil),
                      trial, spec.morning)
        out += stationLocks(h.from, train: h.id, arr: a - 30, dep: a, track: entry, entry: entry, exit: entry, policy: policy)
        out.append(C.Lock(station: h.from, kind: "section", key: entry + ">" + h.via, start: a, end: b + margin, train: h.id))
        out += stationLocks(h.via, train: h.id, arr: b, dep: b, track: entry, entry: entry, exit: onward, policy: policy)
        out.append(C.Lock(station: h.via, kind: "section", key: onward + ">" + h.to, start: b, end: c + margin, train: h.id))
        out.append(C.Lock(station: "depot", kind: "siding", key: "L", start: c, end: C.serviceDayEnd, train: h.id))
        return out
    }

    /// Binds each pair once against the timetable; a miss never shops for a
    /// later train.
    static func requests(_ runs: [C.Run], spec: C.Spec, window: [Int]) throws -> [C.Pair] {
        guard window.count == 2 else { throw C.ContractError(message: "invalid B2 window") }
        var pairs: [C.Pair] = []
        for code in C.hubCodes {
            guard let hub = spec.hubs[code] else { throw C.ContractError(message: "缺樞紐 \(code)") }
            let stops: [(C.Run, C.Call)] = runs.flatMap { run in run.calls.filter { $0.code == code && $0.faceID != nil }.map { (run, $0) } }
            for direction in ["D", "U"] {
                guard let tracks = hub.tracks[direction], tracks.count == 2 else {
                    throw C.ContractError(message: "\(code): invalid face pair")
                }
                let fast = tracks[0], local = tracks[1]
                for rule in hub.pairs {
                    let services = (rule[direction] ?? "").split(separator: ">").map(String.init)
                    guard services.count == 2, let branch = rule["branch"] else {
                        throw C.ContractError(message: "\(code): invalid pair")
                    }
                    let source = services[0], target = services[1]
                    var candidates: [String: [(String, C.Call)]] = [:]
                    for (run, call) in stops {
                        if run.direction != direction || (run.service != source && run.service != target) {
                            continue
                        }
                        if run.service == "P" && branch != run.origin && branch != run.destination {
                            continue
                        }
                        try C.require(call.trackKey == (run.service == "P" ? local : fast),
                                      "\(code): wrong transfer face on \(run.id)")
                        candidates[run.service, default: []].append((run.id, call))
                    }
                    let feeders = (candidates[source] ?? []).filter { window[0] <= $0.1.arrSec && $0.1.arrSec < window[1] }
                    try C.require(feeders.count == 8, "\(code): missing feeder cycles for \(rule)")
                    for (name, call) in feeders {
                        let arrival = call.arrSec
                        let options = (candidates[target] ?? [])
                            .filter { hub.match == "nearest" || $0.1.arrSec >= arrival }
                            .map { (abs($0.1.depSec - arrival), $0.1.depSec, $0.0) }
                        guard let best = options.min(by: { $0 < $1 }) else {
                            throw C.ContractError(message: "\(code): no receiver for \(name)")
                        }
                        let seconds = spec.transferSec[hub.path] ?? C.transferSeconds["sameIsland"] ?? 60
                        pairs.append(C.Pair(code: code, feeder: name, receiver: best.2, path: hub.path, seconds: seconds))
                    }
                }
            }
        }
        return pairs
    }

    /// Every intersecting pair of reservations of one resource by two
    /// trains, nested ones included.
    static func conflicts(_ locks: [C.Lock]) throws -> [C.Conflict] {
        var groups: [C.Resource: [C.Lock]] = [:]
        for lock in locks {
            try C.require(lock.start < lock.end, "empty interval \(lock)")
            groups[lock.resource, default: []].append(lock)
        }
        var out: [C.Conflict] = []
        for resource in groups.keys.sorted(by: { ($0.station, $0.kind, $0.key) < ($1.station, $1.kind, $1.key) }) {
            var active: [C.Lock] = []
            for b in (groups[resource] ?? []).sorted(by: { ($0.start, $0.end, $0.train) < ($1.start, $1.end, $1.train) }) {
                active.removeAll { $0.end <= b.start }
                for a in active where a.train != b.train {
                    out.append(C.Conflict(first: a, second: b))
                }
                active.append(b)
            }
        }
        return out
    }

    /// Every positive wait edge whose receiver is reachable from its feeder.
    static func waitCycles(_ edges: [C.Pair]) -> Set<C.Pair> {
        var graph: [String: Set<String>] = [:]
        for pair in edges {
            graph[pair.receiver, default: []].insert(pair.feeder)
        }
        var out = Set<C.Pair>()
        for pair in edges {
            var todo = [pair.feeder], seen = Set<String>()
            while let node = todo.popLast() {
                if node == pair.receiver {
                    out.insert(pair)
                    break
                }
                if seen.insert(node).inserted {
                    todo += graph[node] ?? []
                }
            }
        }
        return out
    }

    /// The run held `seconds` at `code`: that departure and everything after.
    static func delayed(_ run: C.Run, at code: String, by seconds: Int) -> C.Run {
        var out = run
        var shift = 0
        for i in out.calls.indices {
            out.calls[i].arrSec += shift
            if out.calls[i].code == code {
                shift = seconds
            }
            out.calls[i].depSec += shift
        }
        return out
    }

    /// Keeps the baseline paths; admits a hold only when its whole suffix fits.
    static func schedule(_ runs: [C.Run], pairs: [C.Pair], sections: [String: C.Layout.Section], spec: C.Spec,
                         fixed: [C.Lock], hubNames: [String: String]) throws -> C.Report {
        let policy = spec.resources, cap = spec.maxHoldSec
        let order = runs.map(\.id)
        var trains: [String: C.Run] = [:]
        var locks: [String: [C.Lock]] = [:]
        for run in runs {
            trains[run.id] = run
            locks[run.id] = try runLocks(run, sections: sections, policy: policy)
        }
        func all() -> [C.Lock] { fixed + order.flatMap { locks[$0] ?? [] } }
        func train(_ name: String) throws -> C.Run {
            guard let run = trains[name] else { throw C.ContractError(message: "unknown train \(name)") }
            return run
        }
        let initial = all()
        let collisions = try conflicts(initial)
        if !collisions.isEmpty {
            return C.Report(runs: runs, locks: initial, outcomes: [], conflicts: collisions, hubNames: hubNames)
        }
        var occupied: [C.Resource: Set<C.Lock>] = [:]
        for lock in initial {
            occupied[lock.resource, default: []].insert(lock)
        }
        func gap(_ p: C.Pair) throws -> Int {
            try train(p.feeder).call(at: p.code).arrSec + p.seconds - train(p.receiver).call(at: p.code).depSec
        }
        var positive: [C.Pair] = []
        var keyed: [(Int, String, String, String, C.Pair)] = []
        for p in pairs {
            let g = try gap(p)
            if g > 0 && g <= cap {
                positive.append(p)
            }
            try keyed.append((train(p.receiver).call(at: p.code).depSec, p.code, p.receiver, p.feeder, p))
        }
        let cycles = waitCycles(positive)
        keyed.sort { ($0.0, $0.1, $0.2, $0.3) < ($1.0, $1.1, $1.2, $1.3) }
        var held: [String: Int] = [:]
        var outcomes: [C.Outcome] = []
        var accepted: [C.Pair] = []
        for entry in keyed {
            let p = entry.4, name = p.receiver
            let wait = try max(0, gap(p))
            let a = try train(p.feeder).call(at: p.code), b = try train(name).call(at: p.code)
            let heldKey = name + "|" + p.code
            var miss: C.Miss?
            if p.path == "sameFace" && a.depSec + policy.clearanceSec > b.arrSec {
                miss = .sameFaceNotClear
            } else if cycles.contains(p) {
                miss = .waitCycle
            } else if (held[heldKey] ?? 0) + wait > cap {
                miss = .overHoldCap(cap)
            } else if wait > 0 {
                let trial = delayed(try train(name), at: p.code, by: wait)
                let proposed = try runLocks(trial, sections: sections, policy: policy)
                let blocked = proposed.first { w in
                    (occupied[w.resource] ?? []).contains { $0.train != name && $0.overlaps(w) }
                }
                var breaks = false
                for q in accepted where q.feeder == name {
                    if try trial.call(at: q.code).arrSec + q.seconds > train(q.receiver).call(at: q.code).depSec {
                        breaks = true
                        break
                    }
                }
                if let blocked {
                    miss = .occupied(blocked.kind)
                } else if (trial.calls.last?.depSec ?? 0) >= C.serviceDayEnd {
                    miss = .pastServiceDay
                } else if breaks {
                    miss = .breaksAccepted
                } else {
                    for w in locks[name] ?? [] {
                        occupied[w.resource]?.remove(w)
                    }
                    for w in proposed {
                        occupied[w.resource, default: []].insert(w)
                    }
                    trains[name] = trial
                    locks[name] = proposed
                    held[heldKey, default: 0] += wait
                }
            }
            if miss == nil {
                accepted.append(p)
            }
            outcomes.append(C.Outcome(pair: p, wait: wait, miss: miss))
        }
        let final = all()
        return try C.Report(runs: order.compactMap { trains[$0] }, locks: final, outcomes: outcomes,
                            conflicts: conflicts(final), hubNames: hubNames)
    }

    // MARK: Cross-system links (decision 1383)

    /// The core's own gauge and power, from `quad_jrwest_a.json`.
    static func hostPower(_ layout: C.Layout) -> C.Power? { C.Power(rawValue: layout.electrification) }

    /// Checks a link table against the layout, the B2 runs and the B8 rules:
    /// every shared station and every terminal beyond the core has its link,
    /// a through junction joins tracks of the same gauge and power at the
    /// core's own level, and every level is declared. Empty when it passes.
    static func linkProblems(_ links: [C.Link], layout: C.Layout, runs: [C.Diagram.Run],
                             hubRules: [String: C.Spec.Hub] = [:]) -> [C.LinkProblem] {
        typealias P = C.LinkProblem
        var out: [P] = []
        let stations = Dictionary(layout.stations.map { ($0.code, $0) }, uniquingKeysWith: { first, _ in first })
        guard let power = hostPower(layout) else {
            return [P(kind: .unknownPower, stationCode: "*", target: layout.realLineID,
                      detail: "本線供電「\(layout.electrification)」不明")]
        }
        var shared: Set<String> = []
        for station in layout.stations {
            for target in station.specialCase?.sharedWith ?? [] {
                shared.insert(station.code + "|" + target)
            }
        }
        var branches = Set(runs.flatMap { [$0.origin, $0.destination] }.filter(C.isBeyondCore))
        for hub in hubRules.values {
            for rule in hub.pairs {
                if let branch = rule["branch"], C.isBeyondCore(branch) {
                    branches.insert(branch)
                }
            }
        }
        let required = Set(shared.compactMap { $0.split(separator: "|").first.map(String.init) })
            .union(branches.compactMap(C.station(ofBranch:)))
        let present = Set(links.map(\.stationCode))
        for code in required.subtracting(present).sorted() {
            out.append(P(kind: .missingHub, stationCode: code, target: "*",
                         detail: "缺樞紐：\(stations[code]?.zh ?? code) 沒有任何接續"))
        }
        var seen: Set<String> = []
        for link in links {
            let code = link.stationCode, target = link.target
            func problem(_ kind: P.Kind, _ detail: String) {
                out.append(P(kind: kind, stationCode: code, target: target, detail: detail))
            }
            guard let station = stations[code] else {
                problem(.unknownHub, "不在本線的站")
                continue
            }
            if !required.contains(code) {
                problem(.unknownHub, "\(station.zh) 沒有共站或界外接軌")
            }
            if !seen.insert(code + "|" + target + "|" + (link.branch ?? "")).inserted {
                problem(.duplicate, "重複宣告")
            }
            let hostLevel: C.Level = station.elevated ? .elevated : .ground
            guard let level = link.level else {
                problem(.undeclaredLevel, "未宣告層級，不得匯入或轉乘")
                continue
            }
            switch link.kind {
            case .transfer:
                if !shared.contains(code + "|" + target) {
                    problem(.unknownTransfer, "\(station.zh) 的共站清單沒有此線")
                }
                if link.branch != nil || !link.tracks.isEmpty {
                    problem(.unknownTrack, "轉乘不接股道")
                }
            case .throughRunning:
                if link.gaugeMm != layout.gaugeMm {
                    problem(.gaugeMismatchThrough, "異軌距（\(link.gaugeMm) mm 對 \(layout.gaugeMm) mm）不得實體直通，只能轉乘")
                }
                if link.power != power {
                    problem(.powerMismatchThrough, "異供電（\(link.power.rawValue) 對 \(power.rawValue)）不得實體直通，只能轉乘")
                }
                if level != hostLevel {
                    problem(.gradeSeparatedThrough, "立體交差匯入（\(level.rawValue) 對本線 \(hostLevel.rawValue)）未宣告引道")
                }
                let known = link.branch.map { branches.contains($0) && C.station(ofBranch: $0) == code } ?? false
                if !known {
                    problem(.unknownBranch, "直通未對應 B2 界外端點")
                }
                if link.tracks.isEmpty || !link.tracks.allSatisfy({ station.trackKeys.contains($0) }) {
                    problem(.unknownTrack, "接軌股道 \(link.tracks) 不在站內")
                }
            }
        }
        for key in shared.sorted() {
            let parts = key.split(separator: "|").map(String.init)
            guard parts.count == 2, present.contains(parts[0]) else { continue }
            if !links.contains(where: { $0.stationCode == parts[0] && $0.target == parts[1] }) {
                out.append(P(kind: .missingLink, stationCode: parts[0], target: parts[1], detail: "共站未宣告接續"))
            }
        }
        for branch in branches.sorted() {
            guard let code = C.station(ofBranch: branch), present.contains(code) else { continue }
            if !links.contains(where: { $0.branch == branch && $0.kind == .throughRunning }) {
                out.append(P(kind: .missingLink, stationCode: code, target: branch, detail: "界外端點未宣告直通"))
            }
        }
        return out
    }

    /// The problems as a readable report, one per line.
    static func diagnostics(_ problems: [C.LinkProblem]) -> String {
        problems.isEmpty ? "接續 0 問題" : problems.map(\.description).joined(separator: "\n")
    }
}
