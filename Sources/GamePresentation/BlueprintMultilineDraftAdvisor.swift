import GameCore

/// Decision 1627. Only the balance crosses into this scratchpad. The receipt
/// belongs to the frozen trial, even if the game clock has advanced since.
public struct BlueprintMultilineDraftAdvisor: Equatable, Sendable {
    private typealias Engine = BlueprintMultilineDraftEngine
    public static let initial = Self(scenarioID: "fullNetworkOnCredit")

    public struct Construction: Equatable, Sendable {
        public var tier: BlueprintMultilineDraftElevationTier
        public var water: BlueprintMultilineDraftWaterCrossing
        public var tracks: BlueprintMultilineDraftTrackCount
    }

    /// One editor per station pair, including when two lines share the track.
    public struct Stretch: Identifiable, Sendable {
        public let id: String
        public let lineID: String
        public let number: Int
        public let phase: BlueprintMultilineDraftPhase
        public let from: String
        public let to: String
        public let segment: BlueprintMultilineDraftSegment

        public var construction: Construction {
            Construction(tier: segment.tier, water: segment.water, tracks: segment.tracks)
        }

        public var trackCredits: Int { Engine.trackCredits(segment) }
        public var landCredits: Int { Engine.landCredits(segment) }
    }

    public let scenario: BlueprintMultilineDraftScenario
    public private(set) var draft: BlueprintMultilineDraft
    public private(set) var selection: BlueprintMultilineDraftSelection
    public var usesScenarioFunds = false {
        didSet { clearTrial() }
    }
    public private(set) var trial: BlueprintMultilineDraftVerdict?
    public private(set) var undoOutcome: BlueprintMultilineDraftUndoOutcome?

    public init?(scenarioID: String) {
        guard let scenario = BlueprintMultilineDraftSpec.scenarios.first(where: { $0.id == scenarioID }),
              let draft = Engine.blueprint(for: scenario) else { return nil }
        self.scenario = scenario
        self.draft = draft
        selection = scenario.selection
    }

    public mutating func selectScenario(_ id: String) {
        guard var next = Self(scenarioID: id) else { return }
        next.usesScenarioFunds = usesScenarioFunds
        self = next
    }

    public mutating func selectPhase(_ phase: BlueprintMultilineDraftSelection) {
        guard phase != selection else { return }
        selection = phase
        clearTrial()
    }

    public var stretches: [Stretch] {
        // Match 1577's first owner, so a shared segment never appears twice
        // or gets a second editor/price after its phase has been built.
        let charged = Set(Engine.chargedLines(draft, selection).map(\.id))
        var seen = Set<String>()
        var result: [Stretch] = []
        for phase in BlueprintMultilineDraftPhase.allCases {
            for line in draft.lines where line.phase == phase {
                for (index, segment) in line.segments.enumerated() {
                    let from = line.stationIDs[index]
                    let to = line.stationIDs[index + 1]
                    let key = Engine.pairKey(from, to)
                    guard seen.insert(key).inserted, charged.contains(line.id) else { continue }
                    result.append(Stretch(
                        id: key, lineID: line.id, number: index + 1, phase: phase,
                        from: from, to: to, segment: segment
                    ))
                }
            }
        }
        return result
    }

    /// 1577 validates the whole drawing even when only one phase is priced.
    public func hasHiddenConstructionIssue(_ result: BlueprintMultilineDraftVerdict) -> Bool {
        guard selection != .allPhases else { return false }
        return result.blockers.contains { issue in
            switch issue {
            case let .waterTier(line, _), let .crossoverSingle(line, _):
                !result.cost.lineIDs.contains(line)
            default:
                false
            }
        }
    }

    public mutating func revise(_ pair: String, to choice: Construction) {
        let lines = draft.lines.map { line in
            let segments = line.segments.enumerated().map { index, old in
                guard Engine.pairKey(line.stationIDs[index], line.stationIDs[index + 1]) == pair else { return old }
                return BlueprintMultilineDraftSegment(
                    meters: old.meters, tier: choice.tier, water: choice.water, tracks: choice.tracks,
                    land: old.land, demolishedBuildings: old.demolishedBuildings
                )
            }
            return BlueprintMultilineDraftLine(
                id: line.id, gaugeMm: line.gaugeMm, power: line.power, phase: line.phase,
                stationIDs: line.stationIDs, segments: segments, crossovers: line.crossovers
            )
        }
        draft = BlueprintMultilineDraft(stations: draft.stations, lines: lines)
        clearTrial()
    }

    /// One credit is one minor unit of Money. A company in debt has no
    /// spendable cash. Do not invent borrowing capacity or a reserve.
    public func ledger(balance: Money) -> BlueprintMultilineDraftLedger {
        if usesScenarioFunds { return scenario.ledger }
        return BlueprintMultilineDraftLedger(
            cashCredits: Int(clamping: max(0, balance.amount)), creditLimitCredits: 0,
            creditDrawnCredits: 0, reserveBufferCredits: 0
        )
    }

    public func quote(balance: Money) -> BlueprintMultilineDraftVerdict {
        Engine.commit(draft, ledger: ledger(balance: balance), selection: selection)
    }

    public mutating func simulate(balance: Money) {
        trial = quote(balance: balance)
        undoOutcome = nil
    }

    public mutating func previewUndo() {
        guard let trial, let receipt = trial.receipt else { return }
        undoOutcome = Engine.undo(receipt, current: trial.ledgerAfter)
    }

    private mutating func clearTrial() {
        trial = nil
        undoOutcome = nil
    }
}

extension BlueprintMultilineDraftAdvisor {
    public static func title(in language: DisplayLanguage) -> String {
        language.text("Multi-line blueprint planner", "多線藍圖規劃試算器")
    }

    public static func scenarioTitle(_ id: String, in language: DisplayLanguage) -> String {
        switch id {
        case "phase1Core": language.text("Core lines", "核心路網")
        case "fullNetworkOnCredit": language.text("Six-line network", "六線路網")
        case "phase2AfterPhase1": language.text("Network expansion", "路網擴建")
        case "airportExpress": language.text("Airport express", "機場快線")
        case "shortOfFunds": language.text("Limited budget", "預算有限")
        case "reserveBreached": language.text("Operating reserve", "營運準備金")
        case "isolatedHalt": language.text("Unserved station", "孤立車站")
        case "gaugeClash": language.text("Conflicting gauges", "軌距衝突")
        case "powerClash": language.text("Conflicting power systems", "供電衝突")
        case "duplicateStation": language.text("Repeated station", "重複車站")
        case "seaBridgeAtGrade": language.text("Sea bridge at grade", "平面跨海橋")
        case "crossoverOnSingle": language.text("Single-track crossover", "單線渡線")
        default: language.text("Custom blueprint", "自訂藍圖")
        }
    }

    public static func phaseTitle(_ phase: BlueprintMultilineDraftSelection, in language: DisplayLanguage) -> String {
        switch phase {
        case .phase1Only: language.text("Phase 1", "第一期")
        case .phase2AfterPhase1: language.text("Phase 2", "第二期")
        case .allPhases: language.text("All phases", "全部")
        }
    }

    public static func tierTitle(_ tier: BlueprintMultilineDraftElevationTier, in language: DisplayLanguage) -> String {
        switch tier {
        case .deepTunnel: language.text("Deep tunnel (−3)", "深潛隧道（−3）")
        case .cutAndCover: language.text("Cut-and-cover tunnel (−2)", "淺埋明挖（−2）")
        case .cutting: language.text("Cutting (−1)", "路塹（−1）")
        case .atGrade: language.text("At grade (0)", "平面（0）")
        case .embankment: language.text("Embankment (+1)", "路堤（+1）")
        case .viaduct: language.text("Viaduct (+2)", "標準高架（+2）")
        case .highViaduct: language.text("High viaduct (+3)", "超高層立交（+3）")
        }
    }

    public static func waterTitle(_ water: BlueprintMultilineDraftWaterCrossing, in language: DisplayLanguage) -> String {
        switch water {
        case .none: language.text("No water", "無水")
        case .riverBridge: language.text("River bridge", "河渠橋")
        case .baySeaBridge: language.text("Sea bridge", "跨海橋")
        case .underwaterShieldTunnel: language.text("Underwater shield tunnel", "水底盾構隧道")
        }
    }

    public static func trackTitle(_ tracks: BlueprintMultilineDraftTrackCount, in language: DisplayLanguage) -> String {
        switch tracks {
        case .single: language.text("Single track", "單線")
        case .double: language.text("Double track", "複線")
        case .quadruple: language.text("Quadruple track", "四軌複複線")
        }
    }

    public static func reason(_ issue: BlueprintMultilineDraftIssue, in language: DisplayLanguage) -> String {
        switch issue {
        case let .insufficientFunds(gap):
            let amount = Money(Int64(gap)).centsText
            return language.text("Short by \(amount).", "資金還差 \(amount)。")
        case let .reserveBreached(gap):
            let amount = Money(Int64(gap)).centsText
            return language.text("This would use \(amount) of the operating reserve.", "將動用 \(amount) 的營運準備金。")
        case .emptySelection:
            return language.text("No lines in this phase. Choose another phase.", "這一期沒有路線，請改選其他分期。")
        case let .isolatedStation(station):
            return language.text("No line serves \(station).", "沒有路線停靠 \(station)。")
        case let .duplicateStation(station):
            return language.text("Station \(station) appears twice.", "車站 \(station) 重複了。")
        case let .gaugeMix(pair):
            return language.text("Track gauges differ on \(pair).", "\(pair) 的軌距不一致。")
        case let .powerMix(pair):
            return language.text("Power systems differ on \(pair).", "\(pair) 的供電方式不一致。")
        case let .waterTier(line, index):
            return language.text("Change the crossing or elevation on \(line), section \(index + 1).", "請調整 \(line) 第 \(index + 1) 段的水域工法或高程。")
        case let .crossoverSingle(line, index):
            return language.text("The crossover on \(line), section \(index + 1) needs at least two tracks.", "\(line) 第 \(index + 1) 段有渡線，至少需要複線。")
        case .duplicateLine, .illegalGauge, .tooFewStations, .segmentCount, .unknownStation, .repeatStation,
             .segmentLength, .crossoverSegment, .sharedSegment, .unanchored:
            // These cannot be produced by the catalogue or its construction pickers.
            return language.text("Check the route and station layout.", "請檢查路線與車站配置。")
        }
    }
}
