import Foundation

// Decision 1511 (JAPAN-CROSS-REGION-TRANSFER-TIMETABLE-SPEC): the transfer
// side of Japan's three big metropolitan areas (Tokyo, Nagoya, Kansai), as
// data. Nine interchange hubs and the walk between each pair of lines there
// (with a peak crowding penalty and a step-free extra), which trains may be
// held for a late connection and for how long, the transfer discounts and
// through-running deductions between operators, twelve real-world transfer
// scenarios and sixteen standard cases whose expected results are pinned
// character for character. ``JapanCrossRegionTransferEngine`` computes them;
// `tools/japan-corridor/cross_region_transfer_audit.py` re-derives every
// case from this file's literals and checks them against
// `docs/decisions/1511.md`.
//
// Whole numbers only: yen (JPY), seconds (s), metres (m) and per-mille.
// Every value is tagged in ``JapanCrossRegionTransferRegistry/provenance``
// as a public railway fact, exact maths or a game default; every game
// default is listed by the audit's `--pending`. Nothing here runs a train,
// sells a ticket, changes a save or touches GameCore; the distance fare
// tables stay with decision 1486, the timetables with decisions 1483/1484.

// MARK: - Areas, hubs and transfer types

/// The three metropolitan areas the hubs belong to.
enum JapanCrossRegionMetroArea: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case tokyo
    case nagoya
    case kansai
}

/// How a passenger gets from one line to the other at a hub.
enum JapanCrossRegionTransferType: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Inside one paid area, across a platform or to a neighbouring one
    /// (no ticket gate on the way).
    case sameOperatorCrossPlatform
    /// From the Shinkansen through its transfer gate to a conventional line
    /// of the same station.
    case shinkansenToConventionalGate
    /// Out of one operator's gates and into another's, mostly at street or
    /// concourse level.
    case differentOperatorWalk
    /// A long walk through an underground complex (stairs, passages).
    case undergroundComplexWalk
}

/// The range a link of a transfer type must keep, in seconds.
struct JapanCrossRegionTransferTypeBounds: Sendable, Equatable, Hashable, Codable {
    var type: JapanCrossRegionTransferType
    var minTransferFloorSec: Int
    var minTransferCeilingSec: Int
    var maxPeakPenaltySec: Int
    var minAccessibleExtraSec: Int
    var maxAccessibleExtraSec: Int
}

/// An interchange hub.
struct JapanCrossRegionHub: Sendable, Equatable, Hashable, Codable {
    var id: String
    var metroArea: JapanCrossRegionMetroArea
    var nameJa: String
    /// Whether the Tokaido or Sanyo Shinkansen stops here.
    var shinkansenHub: Bool
}

/// The walk between two lines at a hub; the same seconds both ways.
struct JapanCrossRegionTransferLink: Sendable, Equatable, Hashable, Codable {
    var id: String
    var hubID: String
    var fromLine: String
    var fromOperator: String
    var toLine: String
    var toOperator: String
    var type: JapanCrossRegionTransferType
    var minTransferSec: Int
    var peakPenaltySec: Int
    var accessibleExtraSec: Int
}

// MARK: - Holding a train for a connection

/// The kind of train a late passenger wants to catch, which decides
/// whether it may wait.
enum JapanCrossRegionHoldClass: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Tokaido and Sanyo Nozomi and Hikari: a dense timetable, never held.
    case highDensityShinkansen
    /// Yamanote, Osaka Loop and other high-frequency city loops: never held.
    case metropolitanLoop
    /// A private railway's or subway's ordinary commuter train: never held.
    case urbanCommuter
    /// A conventional-line limited express across regions.
    case crossRegionLimitedExpress
    /// A regional trunk line's local with a sparse timetable.
    case regionalTrunk
    /// The last train of the night.
    case lastTrain
}

/// How long a train of a class may be held; 0 means never.
struct JapanCrossRegionHoldRule: Sendable, Equatable, Hashable, Codable {
    var holdClass: JapanCrossRegionHoldClass
    var maxHoldSec: Int
}

// MARK: - Fares between operators

/// How a cross-region journey is fared.
enum JapanCrossRegionFareKind: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// One JR ticket over the through kilometres (any JR companies), with
    /// the Shinkansen and limited express charges, and any connecting
    /// non-JR leg added at its own fare.
    case jrThroughTicket
    /// An IC card over several operators: each operator's own fare, less
    /// the transfer discounts between them.
    case icMultiOperator
    /// A train that runs through from one operator's line onto another's:
    /// each operator's own fare, less the duplicated starting fare.
    case physicalThroughRunning
}

/// What a leg is in a fare.
enum JapanCrossRegionLegRole: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case jrConventional
    case jrLimitedExpress
    case jrShinkansen
    case otherOperator
}

/// One leg of a journey. `fareJPY` is the operator's own fare for the leg
/// (0 for a JR leg of a JR through ticket, which is fared as a whole).
struct JapanCrossRegionFareLeg: Sendable, Equatable, Hashable, Codable {
    var operatorID: String
    var lineID: String
    var role: JapanCrossRegionLegRole
    var distanceM: Int
    var fareJPY: Int
}

/// The transfer discount between two operators on an IC card (either way
/// round).
struct JapanCrossRegionTransferDiscountRule: Sendable, Equatable, Hashable, Codable {
    var operatorA: String
    var operatorB: String
    var discountJPY: Int
}

/// Two lines a train runs through between, and the duplicated starting
/// fare taken off a through journey (either way round).
struct JapanCrossRegionThroughRunningRule: Sendable, Equatable, Hashable, Codable {
    var id: String
    var lineA: String
    var operatorA: String
    var lineB: String
    var operatorB: String
    var duplicateBaseDeductionJPY: Int
}

// MARK: - Requests

/// A connection at a hub: the arriving train's times, the train the
/// passenger wants and the one after it.
struct JapanCrossRegionConnectionRequest: Sendable, Equatable, Hashable, Codable {
    var hubID: String
    var linkID: String
    var scheduledArrivalSec: Int
    var actualArrivalSec: Int
    var scheduledDepartureSec: Int
    /// The next departure of the same service; `nil` after the last train.
    var nextDepartureSec: Int?
    var outboundClass: JapanCrossRegionHoldClass
    var peak: Bool
    var accessible: Bool
}

/// A journey to fare and settle between operators.
struct JapanCrossRegionFareRequest: Sendable, Equatable, Hashable, Codable {
    var hubID: String
    var kind: JapanCrossRegionFareKind
    var legs: [JapanCrossRegionFareLeg]
    /// The JR base fare over the through kilometres (JR through ticket only).
    var baseFareJPY: Int
    var shinkansenExpressJPY: Int
    var conventionalExpressJPY: Int
    /// The passenger changes from the Shinkansen to the limited express on
    /// the same day (the connection discount's condition).
    var sameDayTransfer: Bool
}

/// One standard case's input.
enum JapanCrossRegionCaseInput: Sendable, Equatable, Hashable, Codable {
    case connection(JapanCrossRegionConnectionRequest)
    case fare(JapanCrossRegionFareRequest)
}

/// A standard case: its input and its expected result's signature
/// (``JapanCrossRegionTransferEngine/signature(of:)``), character for
/// character.
struct JapanCrossRegionStandardCase: Sendable, Equatable, Hashable, Codable {
    var id: String
    var scenarioID: String
    var input: JapanCrossRegionCaseInput
    var expected: String
}

/// A real-world transfer scenario and the cases that play it.
struct JapanCrossRegionScenario: Sendable, Equatable, Hashable, Codable {
    var id: String
    var titleJa: String
    var hubIDs: [String]
    var caseIDs: [String]
}

// MARK: - Provenance

/// Where a value comes from.
enum JapanCrossRegionProvenance: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// A published rule or fact of Japan's railways.
    case publicRailwayFact
    /// Exact integer arithmetic.
    case exactMath
    /// The game's own simplification, still to be checked against a source.
    case gameDefault
}

struct JapanCrossRegionProvenanceItem: Sendable, Equatable, Hashable, Codable {
    var key: String
    var provenance: JapanCrossRegionProvenance
    var note: String
}

// MARK: - Constants

enum JapanCrossRegionTransferConstants {
    /// A connection with at least this margin is comfortable.
    static let comfortableMarginSec = 180
    /// The longest a train may be held, whatever its class.
    static let maxHoldCapSec = 300
    /// Times are seconds after the operating day's midnight, up to 48 hours.
    static let maxTimeSec = 172_800
    /// JR ticket fares and charges are in units of 10 yen.
    static let yenRoundingUnit = 10
    /// The limited express charge's connection discount, per mille.
    static let connectionDiscountPermille = 500
    static let permilleDenominator = 1_000
    /// No transfer discount between two operators exceeds this.
    static let maxTransferDiscountJPY = 100
    /// Any single amount of a request.
    static let maxAmountJPY = 1_000_000
    /// Any single leg.
    static let maxLegDistanceM = 2_000_000
    static let maxLegs = 8
}

// MARK: - Registry

enum JapanCrossRegionTransferRegistry {
    static let typeBounds: [JapanCrossRegionTransferTypeBounds] = [
        JapanCrossRegionTransferTypeBounds(type: .sameOperatorCrossPlatform, minTransferFloorSec: 60, minTransferCeilingSec: 240, maxPeakPenaltySec: 120, minAccessibleExtraSec: 60, maxAccessibleExtraSec: 240),
        JapanCrossRegionTransferTypeBounds(type: .shinkansenToConventionalGate, minTransferFloorSec: 240, minTransferCeilingSec: 600, maxPeakPenaltySec: 180, minAccessibleExtraSec: 120, maxAccessibleExtraSec: 360),
        JapanCrossRegionTransferTypeBounds(type: .differentOperatorWalk, minTransferFloorSec: 180, minTransferCeilingSec: 600, maxPeakPenaltySec: 240, minAccessibleExtraSec: 120, maxAccessibleExtraSec: 360),
        JapanCrossRegionTransferTypeBounds(type: .undergroundComplexWalk, minTransferFloorSec: 300, minTransferCeilingSec: 900, maxPeakPenaltySec: 240, minAccessibleExtraSec: 180, maxAccessibleExtraSec: 480),
    ]

    static let hubs: [JapanCrossRegionHub] = [
        JapanCrossRegionHub(id: "tokyo", metroArea: .tokyo, nameJa: "東京", shinkansenHub: true),
        JapanCrossRegionHub(id: "shinagawa", metroArea: .tokyo, nameJa: "品川", shinkansenHub: true),
        JapanCrossRegionHub(id: "shin-yokohama", metroArea: .tokyo, nameJa: "新横浜", shinkansenHub: true),
        JapanCrossRegionHub(id: "nagoya", metroArea: .nagoya, nameJa: "名古屋", shinkansenHub: true),
        JapanCrossRegionHub(id: "kyoto", metroArea: .kansai, nameJa: "京都", shinkansenHub: true),
        JapanCrossRegionHub(id: "shin-osaka", metroArea: .kansai, nameJa: "新大阪", shinkansenHub: true),
        JapanCrossRegionHub(id: "osaka-umeda", metroArea: .kansai, nameJa: "大阪・梅田", shinkansenHub: false),
        JapanCrossRegionHub(id: "osaka-namba", metroArea: .kansai, nameJa: "大阪難波", shinkansenHub: false),
        JapanCrossRegionHub(id: "tennoji", metroArea: .kansai, nameJa: "天王寺", shinkansenHub: false),
    ]

    static let links: [JapanCrossRegionTransferLink] = [
        JapanCrossRegionTransferLink(id: "tokyo:sk-jy", hubID: "tokyo", fromLine: "tokaido-shinkansen", fromOperator: "jrcentral", toLine: "yamanote", toOperator: "jreast", type: .shinkansenToConventionalGate, minTransferSec: 300, peakPenaltySec: 120, accessibleExtraSec: 180),
        JapanCrossRegionTransferLink(id: "tokyo:sk-jc", hubID: "tokyo", fromLine: "tokaido-shinkansen", fromOperator: "jrcentral", toLine: "chuo-rapid", toOperator: "jreast", type: .shinkansenToConventionalGate, minTransferSec: 360, peakPenaltySec: 120, accessibleExtraSec: 240),
        JapanCrossRegionTransferLink(id: "tokyo:sk-je", hubID: "tokyo", fromLine: "tokaido-shinkansen", fromOperator: "jrcentral", toLine: "keiyo", toOperator: "jreast", type: .shinkansenToConventionalGate, minTransferSec: 540, peakPenaltySec: 120, accessibleExtraSec: 300),
        JapanCrossRegionTransferLink(id: "tokyo:jy-jk", hubID: "tokyo", fromLine: "yamanote", fromOperator: "jreast", toLine: "keihin-tohoku", toOperator: "jreast", type: .sameOperatorCrossPlatform, minTransferSec: 60, peakPenaltySec: 30, accessibleExtraSec: 120),
        JapanCrossRegionTransferLink(id: "shinagawa:sk-jy", hubID: "shinagawa", fromLine: "tokaido-shinkansen", fromOperator: "jrcentral", toLine: "yamanote", toOperator: "jreast", type: .shinkansenToConventionalGate, minTransferSec: 300, peakPenaltySec: 90, accessibleExtraSec: 180),
        JapanCrossRegionTransferLink(id: "shinagawa:sk-kk", hubID: "shinagawa", fromLine: "tokaido-shinkansen", fromOperator: "jrcentral", toLine: "keikyu-main", toOperator: "keikyu", type: .differentOperatorWalk, minTransferSec: 360, peakPenaltySec: 120, accessibleExtraSec: 240),
        JapanCrossRegionTransferLink(id: "shin-yokohama:sk-jh", hubID: "shin-yokohama", fromLine: "tokaido-shinkansen", fromOperator: "jrcentral", toLine: "yokohama", toOperator: "jreast", type: .shinkansenToConventionalGate, minTransferSec: 300, peakPenaltySec: 90, accessibleExtraSec: 180),
        JapanCrossRegionTransferLink(id: "shin-yokohama:sk-st", hubID: "shin-yokohama", fromLine: "tokaido-shinkansen", fromOperator: "jrcentral", toLine: "sotetsu-tokyu-shin-yokohama", toOperator: "sotetsu-tokyu", type: .undergroundComplexWalk, minTransferSec: 420, peakPenaltySec: 120, accessibleExtraSec: 240),
        JapanCrossRegionTransferLink(id: "nagoya:sk-cj", hubID: "nagoya", fromLine: "tokaido-shinkansen", fromOperator: "jrcentral", toLine: "jr-central-conventional", toOperator: "jrcentral", type: .shinkansenToConventionalGate, minTransferSec: 300, peakPenaltySec: 90, accessibleExtraSec: 180),
        JapanCrossRegionTransferLink(id: "nagoya:sk-mt", hubID: "nagoya", fromLine: "tokaido-shinkansen", fromOperator: "jrcentral", toLine: "meitetsu-nagoya-main", toOperator: "meitetsu", type: .differentOperatorWalk, minTransferSec: 480, peakPenaltySec: 120, accessibleExtraSec: 240),
        JapanCrossRegionTransferLink(id: "nagoya:sk-kt", hubID: "nagoya", fromLine: "tokaido-shinkansen", fromOperator: "jrcentral", toLine: "kintetsu-nagoya", toOperator: "kintetsu", type: .differentOperatorWalk, minTransferSec: 480, peakPenaltySec: 120, accessibleExtraSec: 240),
        JapanCrossRegionTransferLink(id: "nagoya:sk-hs", hubID: "nagoya", fromLine: "tokaido-shinkansen", fromOperator: "jrcentral", toLine: "higashiyama-sakura-dori", toOperator: "nagoya-subway", type: .undergroundComplexWalk, minTransferSec: 420, peakPenaltySec: 120, accessibleExtraSec: 240),
        JapanCrossRegionTransferLink(id: "nagoya:sk-an", hubID: "nagoya", fromLine: "tokaido-shinkansen", fromOperator: "jrcentral", toLine: "aonami", toOperator: "nagoya-rinkai", type: .differentOperatorWalk, minTransferSec: 420, peakPenaltySec: 120, accessibleExtraSec: 240),
        JapanCrossRegionTransferLink(id: "kyoto:sk-jw", hubID: "kyoto", fromLine: "tokaido-shinkansen", fromOperator: "jrcentral", toLine: "jr-west-biwako-nara", toOperator: "jrwest", type: .shinkansenToConventionalGate, minTransferSec: 300, peakPenaltySec: 90, accessibleExtraSec: 180),
        JapanCrossRegionTransferLink(id: "kyoto:sk-kt", hubID: "kyoto", fromLine: "tokaido-shinkansen", fromOperator: "jrcentral", toLine: "kintetsu-kyoto", toOperator: "kintetsu", type: .differentOperatorWalk, minTransferSec: 360, peakPenaltySec: 120, accessibleExtraSec: 240),
        JapanCrossRegionTransferLink(id: "kyoto:sk-ks", hubID: "kyoto", fromLine: "tokaido-shinkansen", fromOperator: "jrcentral", toLine: "karasuma", toOperator: "kyoto-subway", type: .undergroundComplexWalk, minTransferSec: 420, peakPenaltySec: 120, accessibleExtraSec: 240),
        JapanCrossRegionTransferLink(id: "shin-osaka:sk-sk", hubID: "shin-osaka", fromLine: "tokaido-shinkansen", fromOperator: "jrcentral", toLine: "sanyo-shinkansen", toOperator: "jrwest", type: .sameOperatorCrossPlatform, minTransferSec: 240, peakPenaltySec: 60, accessibleExtraSec: 120),
        JapanCrossRegionTransferLink(id: "shin-osaka:sk-ja", hubID: "shin-osaka", fromLine: "tokaido-shinkansen", fromOperator: "jrcentral", toLine: "jr-kyoto-line", toOperator: "jrwest", type: .shinkansenToConventionalGate, minTransferSec: 300, peakPenaltySec: 90, accessibleExtraSec: 180),
        JapanCrossRegionTransferLink(id: "shin-osaka:sk-m", hubID: "shin-osaka", fromLine: "tokaido-shinkansen", fromOperator: "jrcentral", toLine: "midosuji", toOperator: "osakametro", type: .differentOperatorWalk, minTransferSec: 420, peakPenaltySec: 120, accessibleExtraSec: 240),
        JapanCrossRegionTransferLink(id: "osaka-umeda:jr-hk", hubID: "osaka-umeda", fromLine: "jr-osaka", fromOperator: "jrwest", toLine: "hankyu-umeda", toOperator: "hankyu", type: .differentOperatorWalk, minTransferSec: 540, peakPenaltySec: 180, accessibleExtraSec: 240),
        JapanCrossRegionTransferLink(id: "osaka-umeda:jr-hs", hubID: "osaka-umeda", fromLine: "jr-osaka", fromOperator: "jrwest", toLine: "hanshin-main", toOperator: "hanshin", type: .undergroundComplexWalk, minTransferSec: 420, peakPenaltySec: 180, accessibleExtraSec: 240),
        JapanCrossRegionTransferLink(id: "osaka-umeda:jr-m", hubID: "osaka-umeda", fromLine: "jr-osaka", fromOperator: "jrwest", toLine: "midosuji", toOperator: "osakametro", type: .undergroundComplexWalk, minTransferSec: 480, peakPenaltySec: 180, accessibleExtraSec: 240),
        JapanCrossRegionTransferLink(id: "osaka-namba:kt-hs", hubID: "osaka-namba", fromLine: "kintetsu-nara-namba", fromOperator: "kintetsu", toLine: "hanshin-namba", toOperator: "hanshin", type: .differentOperatorWalk, minTransferSec: 180, peakPenaltySec: 60, accessibleExtraSec: 120),
        JapanCrossRegionTransferLink(id: "osaka-namba:kt-m", hubID: "osaka-namba", fromLine: "kintetsu-nara-namba", fromOperator: "kintetsu", toLine: "midosuji", toOperator: "osakametro", type: .undergroundComplexWalk, minTransferSec: 420, peakPenaltySec: 180, accessibleExtraSec: 240),
        JapanCrossRegionTransferLink(id: "tennoji:jr-m", hubID: "tennoji", fromLine: "osaka-loop", fromOperator: "jrwest", toLine: "midosuji", toOperator: "osakametro", type: .undergroundComplexWalk, minTransferSec: 360, peakPenaltySec: 120, accessibleExtraSec: 240),
        JapanCrossRegionTransferLink(id: "tennoji:jr-t", hubID: "tennoji", fromLine: "osaka-loop", fromOperator: "jrwest", toLine: "tanimachi", toOperator: "osakametro", type: .undergroundComplexWalk, minTransferSec: 420, peakPenaltySec: 120, accessibleExtraSec: 240),
        JapanCrossRegionTransferLink(id: "tennoji:jr-kt", hubID: "tennoji", fromLine: "osaka-loop", fromOperator: "jrwest", toLine: "kintetsu-minami-osaka", toOperator: "kintetsu", type: .differentOperatorWalk, minTransferSec: 300, peakPenaltySec: 120, accessibleExtraSec: 240),
        JapanCrossRegionTransferLink(id: "tennoji:loop-hanwa", hubID: "tennoji", fromLine: "osaka-loop", fromOperator: "jrwest", toLine: "hanwa", toOperator: "jrwest", type: .sameOperatorCrossPlatform, minTransferSec: 180, peakPenaltySec: 60, accessibleExtraSec: 120),
    ]

    static let holdRules: [JapanCrossRegionHoldRule] = [
        JapanCrossRegionHoldRule(holdClass: .highDensityShinkansen, maxHoldSec: 0),
        JapanCrossRegionHoldRule(holdClass: .metropolitanLoop, maxHoldSec: 0),
        JapanCrossRegionHoldRule(holdClass: .urbanCommuter, maxHoldSec: 0),
        JapanCrossRegionHoldRule(holdClass: .crossRegionLimitedExpress, maxHoldSec: 180),
        JapanCrossRegionHoldRule(holdClass: .regionalTrunk, maxHoldSec: 120),
        JapanCrossRegionHoldRule(holdClass: .lastTrain, maxHoldSec: 300),
    ]

    static let transferDiscountRules: [JapanCrossRegionTransferDiscountRule] = [
        JapanCrossRegionTransferDiscountRule(operatorA: "jrcentral", operatorB: "keikyu", discountJPY: 20),
        JapanCrossRegionTransferDiscountRule(operatorA: "jrcentral", operatorB: "meitetsu", discountJPY: 20),
        JapanCrossRegionTransferDiscountRule(operatorA: "jrcentral", operatorB: "nagoya-rinkai", discountJPY: 30),
        JapanCrossRegionTransferDiscountRule(operatorA: "jrwest", operatorB: "hankyu", discountJPY: 50),
        JapanCrossRegionTransferDiscountRule(operatorA: "jrwest", operatorB: "hanshin", discountJPY: 50),
        JapanCrossRegionTransferDiscountRule(operatorA: "kintetsu", operatorB: "osakametro", discountJPY: 40),
    ]

    static let throughRunningRules: [JapanCrossRegionThroughRunningRule] = [
        JapanCrossRegionThroughRunningRule(id: "kintetsu-hanshin-namba", lineA: "kintetsu-nara-namba", operatorA: "kintetsu", lineB: "hanshin-namba", operatorB: "hanshin", duplicateBaseDeductionJPY: 80),
        JapanCrossRegionThroughRunningRule(id: "midosuji-kitakyu", lineA: "midosuji", operatorA: "osakametro", lineB: "kitakyu-namboku", operatorB: "kitakyu", duplicateBaseDeductionJPY: 60),
        JapanCrossRegionThroughRunningRule(id: "karasuma-kintetsu-kyoto", lineA: "karasuma", operatorA: "kyoto-subway", lineB: "kintetsu-kyoto", operatorB: "kintetsu", duplicateBaseDeductionJPY: 60),
        JapanCrossRegionThroughRunningRule(id: "yamanote-keihin-tohoku", lineA: "yamanote", operatorA: "jreast", lineB: "keihin-tohoku", operatorB: "jreast", duplicateBaseDeductionJPY: 150),
    ]

    static let scenarios: [JapanCrossRegionScenario] = [
        JapanCrossRegionScenario(id: "S01-tokyo-shinkansen-yamanote", titleJa: "東京：新幹線轉山手線（平常與尖峰）", hubIDs: ["tokyo"], caseIDs: ["K01", "K02"]),
        JapanCrossRegionScenario(id: "S02-tokyo-shinkansen-keiyo", titleJa: "東京：新幹線轉京葉線長步行誤接改班", hubIDs: ["tokyo"], caseIDs: ["K03"]),
        JapanCrossRegionScenario(id: "S03-ic-cross-operator", titleJa: "品川新幹線轉京急、大阪 JR 轉阪急的 IC 連乘", hubIDs: ["shinagawa", "osaka-umeda"], caseIDs: ["K04", "K14"]),
        JapanCrossRegionScenario(id: "S04-nagoya-shinkansen-meitetsu", titleJa: "名古屋：新幹線轉名鐵", hubIDs: ["nagoya"], caseIDs: ["K05"]),
        JapanCrossRegionScenario(id: "S05-nagoya-shinkansen-aonami", titleJa: "名古屋：新幹線轉あおなみ線（尖峰）", hubIDs: ["nagoya"], caseIDs: ["K06"]),
        JapanCrossRegionScenario(id: "S06-shin-osaka-hold", titleJa: "新大阪：新幹線延誤 120 秒，在來線特急保底等候", hubIDs: ["shin-osaka"], caseIDs: ["K07"]),
        JapanCrossRegionScenario(id: "S07-shin-osaka-nozomi-rebook", titleJa: "新大阪：新幹線延誤 240 秒，のぞみ不等改搭下一班", hubIDs: ["shin-osaka"], caseIDs: ["K08"]),
        JapanCrossRegionScenario(id: "S08-kyoto-connection-discount", titleJa: "京都：新幹線＋在來線特急乘繼折扣", hubIDs: ["kyoto"], caseIDs: ["K09"]),
        JapanCrossRegionScenario(id: "S09-namba-kintetsu-hanshin", titleJa: "大阪難波：近鐵＋阪神直通零重複起跳分帳", hubIDs: ["osaka-namba"], caseIDs: ["K10"]),
        JapanCrossRegionScenario(id: "S10-three-way-through", titleJa: "山手線→東海道新幹線→御堂筋線三方分帳", hubIDs: ["tokyo", "shin-osaka"], caseIDs: ["K11"]),
        JapanCrossRegionScenario(id: "S11-accessible-mode", titleJa: "無障礙模式加時：天王寺終電、新橫濱尖峰", hubIDs: ["tennoji", "shin-yokohama"], caseIDs: ["K12", "K13"]),
        JapanCrossRegionScenario(id: "S12-invalid-input", titleJa: "非法負數票價與無效樞紐拒絕", hubIDs: ["shin-osaka"], caseIDs: ["K15", "K16"]),
    ]

    static let cases: [JapanCrossRegionStandardCase] = [
        JapanCrossRegionStandardCase(
            id: "K01", scenarioID: "S01-tokyo-shinkansen-yamanote",
            input: .connection(JapanCrossRegionConnectionRequest(hubID: "tokyo", linkID: "tokyo:sk-jy", scheduledArrivalSec: 36000, actualArrivalSec: 36000, scheduledDepartureSec: 36600, nextDepartureSec: 36900, outboundClass: .metropolitanLoop, peak: false, accessible: false)),
            expected: "comfortableConnection|available=600|required=300|margin=300|hold=0|departure=36600|wait=600|delay=0"),
        JapanCrossRegionStandardCase(
            id: "K02", scenarioID: "S01-tokyo-shinkansen-yamanote",
            input: .connection(JapanCrossRegionConnectionRequest(hubID: "tokyo", linkID: "tokyo:sk-jy", scheduledArrivalSec: 28800, actualArrivalSec: 28800, scheduledDepartureSec: 29280, nextDepartureSec: 29430, outboundClass: .metropolitanLoop, peak: true, accessible: false)),
            expected: "tightConnection|available=480|required=420|margin=60|hold=0|departure=29280|wait=480|delay=0"),
        JapanCrossRegionStandardCase(
            id: "K03", scenarioID: "S02-tokyo-shinkansen-keiyo",
            input: .connection(JapanCrossRegionConnectionRequest(hubID: "tokyo", linkID: "tokyo:sk-je", scheduledArrivalSec: 39600, actualArrivalSec: 39780, scheduledDepartureSec: 40200, nextDepartureSec: 40800, outboundClass: .urbanCommuter, peak: false, accessible: false)),
            expected: "missedRebookNext|available=420|required=540|margin=-120|hold=0|departure=40800|wait=1020|delay=600"),
        JapanCrossRegionStandardCase(
            id: "K04", scenarioID: "S03-ic-cross-operator",
            input: .fare(JapanCrossRegionFareRequest(hubID: "shinagawa", kind: .icMultiOperator, legs: [
                JapanCrossRegionFareLeg(operatorID: "jrcentral", lineID: "tokaido-shinkansen", role: .jrShinkansen, distanceM: 77100, fareJPY: 3280),
                JapanCrossRegionFareLeg(operatorID: "keikyu", lineID: "keikyu-main", role: .otherOperator, distanceM: 14500, fareJPY: 330),
            ], baseFareJPY: 0, shinkansenExpressJPY: 0, conventionalExpressJPY: 0, sameDayTransfer: false)),
            expected: "fare|net=3590|discount=20|jrcentral=3262|keikyu=328"),
        JapanCrossRegionStandardCase(
            id: "K05", scenarioID: "S04-nagoya-shinkansen-meitetsu",
            input: .connection(JapanCrossRegionConnectionRequest(hubID: "nagoya", linkID: "nagoya:sk-mt", scheduledArrivalSec: 43200, actualArrivalSec: 43200, scheduledDepartureSec: 43920, nextDepartureSec: 44520, outboundClass: .urbanCommuter, peak: false, accessible: false)),
            expected: "comfortableConnection|available=720|required=480|margin=240|hold=0|departure=43920|wait=720|delay=0"),
        JapanCrossRegionStandardCase(
            id: "K06", scenarioID: "S05-nagoya-shinkansen-aonami",
            input: .connection(JapanCrossRegionConnectionRequest(hubID: "nagoya", linkID: "nagoya:sk-an", scheduledArrivalSec: 27000, actualArrivalSec: 27060, scheduledDepartureSec: 27660, nextDepartureSec: 28260, outboundClass: .urbanCommuter, peak: true, accessible: false)),
            expected: "tightConnection|available=600|required=540|margin=60|hold=0|departure=27660|wait=600|delay=0"),
        JapanCrossRegionStandardCase(
            id: "K07", scenarioID: "S06-shin-osaka-hold",
            input: .connection(JapanCrossRegionConnectionRequest(hubID: "shin-osaka", linkID: "shin-osaka:sk-ja", scheduledArrivalSec: 50400, actualArrivalSec: 50520, scheduledDepartureSec: 50760, nextDepartureSec: 52560, outboundClass: .crossRegionLimitedExpress, peak: false, accessible: false)),
            expected: "holdTriggered|available=240|required=300|margin=-60|hold=60|departure=50820|wait=300|delay=60"),
        JapanCrossRegionStandardCase(
            id: "K08", scenarioID: "S07-shin-osaka-nozomi-rebook",
            input: .connection(JapanCrossRegionConnectionRequest(hubID: "shin-osaka", linkID: "shin-osaka:sk-sk", scheduledArrivalSec: 54000, actualArrivalSec: 54240, scheduledDepartureSec: 54420, nextDepartureSec: 55020, outboundClass: .highDensityShinkansen, peak: false, accessible: false)),
            expected: "missedRebookNext|available=180|required=240|margin=-60|hold=0|departure=55020|wait=780|delay=600"),
        JapanCrossRegionStandardCase(
            id: "K09", scenarioID: "S08-kyoto-connection-discount",
            input: .fare(JapanCrossRegionFareRequest(hubID: "kyoto", kind: .jrThroughTicket, legs: [
                JapanCrossRegionFareLeg(operatorID: "jrcentral", lineID: "tokaido-shinkansen", role: .jrShinkansen, distanceM: 134700, fareJPY: 0),
                JapanCrossRegionFareLeg(operatorID: "jrwest", lineID: "sanin", role: .jrLimitedExpress, distanceM: 88000, fareJPY: 0),
            ], baseFareJPY: 4070, shinkansenExpressJPY: 2900, conventionalExpressJPY: 1730, sameDayTransfer: true)),
            expected: "fare|net=7830|discount=870|jrcentral=5362|jrwest=2468"),
        JapanCrossRegionStandardCase(
            id: "K10", scenarioID: "S09-namba-kintetsu-hanshin",
            input: .fare(JapanCrossRegionFareRequest(hubID: "osaka-namba", kind: .physicalThroughRunning, legs: [
                JapanCrossRegionFareLeg(operatorID: "kintetsu", lineID: "kintetsu-nara-namba", role: .otherOperator, distanceM: 32800, fareJPY: 680),
                JapanCrossRegionFareLeg(operatorID: "hanshin", lineID: "hanshin-namba", role: .otherOperator, distanceM: 32100, fareJPY: 450),
            ], baseFareJPY: 0, shinkansenExpressJPY: 0, conventionalExpressJPY: 0, sameDayTransfer: false)),
            expected: "fare|net=1050|discount=80|kintetsu=632|hanshin=418"),
        JapanCrossRegionStandardCase(
            id: "K11", scenarioID: "S10-three-way-through",
            input: .fare(JapanCrossRegionFareRequest(hubID: "shin-osaka", kind: .jrThroughTicket, legs: [
                JapanCrossRegionFareLeg(operatorID: "jreast", lineID: "yamanote", role: .jrConventional, distanceM: 1300, fareJPY: 0),
                JapanCrossRegionFareLeg(operatorID: "jrcentral", lineID: "tokaido-shinkansen", role: .jrShinkansen, distanceM: 552600, fareJPY: 0),
                JapanCrossRegionFareLeg(operatorID: "osakametro", lineID: "midosuji", role: .otherOperator, distanceM: 8800, fareJPY: 290),
            ], baseFareJPY: 8910, shinkansenExpressJPY: 5810, conventionalExpressJPY: 0, sameDayTransfer: true)),
            expected: "fare|net=15010|discount=0|jreast=20|jrcentral=14700|osakametro=290"),
        JapanCrossRegionStandardCase(
            id: "K12", scenarioID: "S11-accessible-mode",
            input: .connection(JapanCrossRegionConnectionRequest(hubID: "tennoji", linkID: "tennoji:jr-kt", scheduledArrivalSec: 84600, actualArrivalSec: 84780, scheduledDepartureSec: 85200, nextDepartureSec: nil, outboundClass: .lastTrain, peak: false, accessible: true)),
            expected: "holdTriggered|available=420|required=540|margin=-120|hold=120|departure=85320|wait=540|delay=120"),
        JapanCrossRegionStandardCase(
            id: "K13", scenarioID: "S11-accessible-mode",
            input: .connection(JapanCrossRegionConnectionRequest(hubID: "shin-yokohama", linkID: "shin-yokohama:sk-st", scheduledArrivalSec: 64800, actualArrivalSec: 64860, scheduledDepartureSec: 65400, nextDepartureSec: 65700, outboundClass: .urbanCommuter, peak: true, accessible: true)),
            expected: "missedRebookNext|available=540|required=780|margin=-240|hold=0|departure=65700|wait=840|delay=300"),
        JapanCrossRegionStandardCase(
            id: "K14", scenarioID: "S03-ic-cross-operator",
            input: .fare(JapanCrossRegionFareRequest(hubID: "osaka-umeda", kind: .icMultiOperator, legs: [
                JapanCrossRegionFareLeg(operatorID: "jrwest", lineID: "jr-kobe-line", role: .jrConventional, distanceM: 30600, fareJPY: 420),
                JapanCrossRegionFareLeg(operatorID: "hankyu", lineID: "hankyu-kyoto", role: .otherOperator, distanceM: 47700, fareJPY: 410),
            ], baseFareJPY: 0, shinkansenExpressJPY: 0, conventionalExpressJPY: 0, sameDayTransfer: false)),
            expected: "fare|net=780|discount=50|jrwest=394|hankyu=386"),
        JapanCrossRegionStandardCase(
            id: "K15", scenarioID: "S12-invalid-input",
            input: .fare(JapanCrossRegionFareRequest(hubID: "shin-osaka", kind: .physicalThroughRunning, legs: [
                JapanCrossRegionFareLeg(operatorID: "osakametro", lineID: "midosuji", role: .otherOperator, distanceM: 8800, fareJPY: 290),
                JapanCrossRegionFareLeg(operatorID: "kitakyu", lineID: "kitakyu-namboku", role: .otherOperator, distanceM: 5900, fareJPY: -10),
            ], baseFareJPY: 0, shinkansenExpressJPY: 0, conventionalExpressJPY: 0, sameDayTransfer: false)),
            expected: "reject|negativeAmount"),
        JapanCrossRegionStandardCase(
            id: "K16", scenarioID: "S12-invalid-input",
            input: .connection(JapanCrossRegionConnectionRequest(hubID: "osaka-kitashinchi", linkID: "osaka-umeda:jr-hk", scheduledArrivalSec: 36000, actualArrivalSec: 36000, scheduledDepartureSec: 36600, nextDepartureSec: 37200, outboundClass: .urbanCommuter, peak: false, accessible: false)),
            expected: "reject|unknownHub"),
    ]

    static let provenance: [JapanCrossRegionProvenanceItem] = [
        JapanCrossRegionProvenanceItem(key: "fact.shinkansenTransferGate", provenance: .publicRailwayFact, note: "同站新幹線與在來線之間轉乘經新幹線乗換改札"),
        JapanCrossRegionProvenanceItem(key: "fact.jrTicketTenYenUnit", provenance: .publicRailwayFact, note: "JR 紙本車票的運賃與料金以 10 日圓為單位"),
        JapanCrossRegionProvenanceItem(key: "fact.icOneYenUnit", provenance: .publicRailwayFact, note: "首都圈部分社局的 IC 運賃以 1 日圓為單位"),
        JapanCrossRegionProvenanceItem(key: "fact.jrThroughKilometres", provenance: .publicRailwayFact, note: "跨 JR 各社的一張車票以通算營業キロ計一次基本運賃，新幹線與並行在來線視為同一線"),
        JapanCrossRegionProvenanceItem(key: "fact.jrCompanyBoundary", provenance: .publicRailwayFact, note: "東海道新幹線東京至新大阪屬 JR 東海；東京站在來線屬 JR 東日本；新大阪、京都在來線與山陽新幹線屬 JR 西日本"),
        JapanCrossRegionProvenanceItem(key: "fact.separateOperatorFares", provenance: .publicRailwayFact, note: "JR 與私鐵、地下鐵各自收取自己的運賃"),
        JapanCrossRegionProvenanceItem(key: "fact.kintetsuHanshinThrough", provenance: .publicRailwayFact, note: "2009 年阪神なんば線通車後近鐵與阪神經大阪難波直通運轉"),
        JapanCrossRegionProvenanceItem(key: "fact.midosujiKitakyuThrough", provenance: .publicRailwayFact, note: "大阪 Metro 御堂筋線與北大阪急行直通運轉"),
        JapanCrossRegionProvenanceItem(key: "fact.karasumaKintetsuThrough", provenance: .publicRailwayFact, note: "京都市營地下鐵烏丸線與近鐵京都線直通運轉"),
        JapanCrossRegionProvenanceItem(key: "fact.yamanoteKeihinTohokuPlatform", provenance: .publicRailwayFact, note: "田町至田端間山手線與京濱東北線並行、多站同月台轉乘"),
        JapanCrossRegionProvenanceItem(key: "fact.sotetsuTokyuShinYokohama", provenance: .publicRailwayFact, note: "2023 年 3 月相鐵・東急新橫濱線開業，新橫濱站在地下"),
        JapanCrossRegionProvenanceItem(key: "fact.shinOsakaTokaidoSanyo", provenance: .publicRailwayFact, note: "新大阪是東海道與山陽新幹線的分界，兩者在同一新幹線付費區內"),
        JapanCrossRegionProvenanceItem(key: "fact.connectionDiscountHistory", provenance: .publicRailwayFact, note: "JR 曾有新幹線與在來線特急同日乘繼時特急料金半價的乗継割引，2024 年 3 月起大幅廢止"),
        JapanCrossRegionProvenanceItem(key: "math.availableSec", provenance: .exactMath, note: "availableSec = scheduledDepartureSec - actualArrivalSec"),
        JapanCrossRegionProvenanceItem(key: "math.requiredSec", provenance: .exactMath, note: "requiredSec = minTransferSec + 尖峰 peakPenaltySec + 無障礙 accessibleExtraSec"),
        JapanCrossRegionProvenanceItem(key: "math.roundDown10", provenance: .exactMath, note: "roundDown10JPY(x) = x - x % 10（x >= 0）"),
        JapanCrossRegionProvenanceItem(key: "math.zeroLeakSplit", provenance: .exactMath, note: "share = total * weight / sum（整數除法），餘數全數給主運程社局，sum(shares) == total"),
        JapanCrossRegionProvenanceItem(key: "default.comfortableMarginSec", provenance: .gameDefault, note: "餘裕 180 秒以上為從容轉乘"),
        JapanCrossRegionProvenanceItem(key: "default.typeBounds", provenance: .gameDefault, note: "四種轉乘型態的秒數上下限"),
        JapanCrossRegionProvenanceItem(key: "default.linkSeconds.tokyo", provenance: .gameDefault, note: "東京站各組轉乘秒數（京葉線 540 秒）"),
        JapanCrossRegionProvenanceItem(key: "default.linkSeconds.shinagawa", provenance: .gameDefault, note: "品川站各組轉乘秒數"),
        JapanCrossRegionProvenanceItem(key: "default.linkSeconds.shin-yokohama", provenance: .gameDefault, note: "新橫濱站各組轉乘秒數"),
        JapanCrossRegionProvenanceItem(key: "default.linkSeconds.nagoya", provenance: .gameDefault, note: "名古屋站各組轉乘秒數"),
        JapanCrossRegionProvenanceItem(key: "default.linkSeconds.kyoto", provenance: .gameDefault, note: "京都站各組轉乘秒數"),
        JapanCrossRegionProvenanceItem(key: "default.linkSeconds.shin-osaka", provenance: .gameDefault, note: "新大阪站各組轉乘秒數"),
        JapanCrossRegionProvenanceItem(key: "default.linkSeconds.osaka-umeda", provenance: .gameDefault, note: "大阪・梅田各組轉乘秒數"),
        JapanCrossRegionProvenanceItem(key: "default.linkSeconds.osaka-namba", provenance: .gameDefault, note: "大阪難波各組轉乘秒數"),
        JapanCrossRegionProvenanceItem(key: "default.linkSeconds.tennoji", provenance: .gameDefault, note: "天王寺各組轉乘秒數"),
        JapanCrossRegionProvenanceItem(key: "default.holdRules", provenance: .gameDefault, note: "六種列車的最長保底等候秒數（高密新幹線、都會環狀、通勤 0 秒）"),
        JapanCrossRegionProvenanceItem(key: "default.maxHoldCapSec", provenance: .gameDefault, note: "任何列車最多等 300 秒"),
        JapanCrossRegionProvenanceItem(key: "default.connectionDiscountPermille", provenance: .gameDefault, note: "遊戲沿用乘繼折扣：在來線特急料金 500‰ 折扣"),
        JapanCrossRegionProvenanceItem(key: "default.roundDownDirection", provenance: .gameDefault, note: "折扣後的料金 10 日圓以下捨去"),
        JapanCrossRegionProvenanceItem(key: "default.transferDiscountRules", provenance: .gameDefault, note: "IC 連乘社局間轉乘優惠 20 至 100 日圓"),
        JapanCrossRegionProvenanceItem(key: "default.throughDeductionRules", provenance: .gameDefault, note: "直通運轉扣除的重複起跳費"),
        JapanCrossRegionProvenanceItem(key: "default.discountBorneByConnectingOperator", provenance: .gameDefault, note: "JR 通票接非 JR 段時轉乘優惠由非 JR 段負擔"),
        JapanCrossRegionProvenanceItem(key: "default.primaryOperatorRule", provenance: .gameDefault, note: "主運程社局＝距離最長的段，同長取先出現者"),
        JapanCrossRegionProvenanceItem(key: "default.sampleFaresAndDistances", provenance: .gameDefault, note: "16 個案的票價、距離、時刻是遊戲樣本值，不是官方運賃表"),
        JapanCrossRegionProvenanceItem(key: "default.inputLimits", provenance: .gameDefault, note: "時間 0 至 172800 秒、單筆金額 1000000 日圓、單段 2000000 公尺、最多 8 段"),
    ]

    /// The provenance items still to be checked against a source.
    static var pending: [JapanCrossRegionProvenanceItem] {
        provenance.filter { $0.provenance == .gameDefault }
    }

    static func hub(_ id: String) -> JapanCrossRegionHub? {
        hubs.first { $0.id == id }
    }

    static func link(_ id: String) -> JapanCrossRegionTransferLink? {
        links.first { $0.id == id }
    }

    static func bounds(_ type: JapanCrossRegionTransferType) -> JapanCrossRegionTransferTypeBounds? {
        typeBounds.first { $0.type == type }
    }

    static func maxHoldSec(_ holdClass: JapanCrossRegionHoldClass) -> Int {
        holdRules.first { $0.holdClass == holdClass }?.maxHoldSec ?? 0
    }
}
