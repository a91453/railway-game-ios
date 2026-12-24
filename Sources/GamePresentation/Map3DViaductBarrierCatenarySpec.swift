// MAP3D-VIADUCT-BARRIER-CATENARY-SPEC (decision 1530): which noise barrier
// each side of a viaduct carries, how long a tunnel portal's micro-pressure
// wave hood is and where it must stop short of a turnout throat or a
// platform end, and how far apart the overhead catenary masts stand on a
// straight and on a curve.
//
// Rules and data only, in whole numbers: metres (`m`), centimetres (`cm`),
// curve radius in metres and speed in km/h. Nothing here draws a mesh or
// adds a model. Decision 1937: the viaducts draw the barrier matrix's
// barriers up to 2.4 m (Map3DViaductBarriers.swift) and the overhead line's
// masts stand `baseSpanM` apart (Map3DOverheadLine.swift); the tunnel
// portals (Map3DTunnels.swift) do not read the hoods yet.
// The engine is Map3DViaductBarrierCatenaryEngine.swift;
// tools/map3d-preview/viaduct_barrier_catenary_audit.py recomputes the
// sixteen standard cases from this file with the same integer formulas.
//
// Every value carries where it comes from: `exactMath` (a unit or a value
// of geometry), `contractRule` (a hard rule this contract sets, not a value
// to tune) or `gameDefault` (a representative value no measurement has
// tuned yet; the audit's `--pending` lists every one).

import Foundation

/// Where a value comes from (decision 1530).
enum VBCValueSource: String, Sendable, Equatable, Codable, CaseIterable {
    /// A unit or a value of geometry.
    case exactMath
    /// A hard rule of this contract.
    case contractRule
    /// A representative value still to be tuned.
    case gameDefault
}

/// A named whole-number constant of the rules.
struct VBCConstant: Sendable, Equatable, Codable {
    let name: String
    let value: Int
    let unit: String
    let source: VBCValueSource
}

/// The kind of elevated line, which sets the barrier matrix's row, the
/// straight-track mast span and the deck clearance.
enum VBCLineClass: String, Sendable, Equatable, Codable, CaseIterable {
    /// 市區在來線: an urban conventional line.
    case urbanConventional
    /// 高架幹線: a conventional trunk line on a viaduct.
    case elevatedTrunk
    /// 新幹線／高鐵: a high-speed line.
    case highSpeed
}

/// How a line draws its power.
enum VBCTraction: String, Sendable, Equatable, Codable, CaseIterable {
    /// Overhead catenary and a pantograph.
    case overheadCatenary
    /// A third rail beside the track: no catenary mast may ever stand.
    case thirdRail
}

/// How sensitive the buildings beside one side of the viaduct are.
enum VBCSensitivity: String, Sendable, Equatable, Codable, CaseIterable {
    /// 工業空曠: industry, fields, open ground.
    case industrialOpen
    /// 一般住宅: ordinary housing.
    case generalResidential
    /// 醫院學校密集區: hospitals, schools.
    case hospitalSchoolDense
}

/// What the deck is built as.
enum VBCDeckStructure: String, Sendable, Equatable, Codable, CaseIterable {
    /// A concrete viaduct or box girder.
    case concreteViaduct
    /// A steel truss over a river: nothing may hang outward from its sides.
    case steelTrussBridge
}

/// The five noise barriers, lowest first.
enum VBCBarrierType: String, Sendable, Equatable, Codable, CaseIterable {
    case none
    case lowParapet110cm
    case absorptiveWall240cm
    case semiEnclosedHood360cm
    case fullAcousticTube
}

/// A barrier's height, rank and the extra deck width its outward hood
/// takes.
struct VBCBarrierRule: Sendable, Equatable, Codable {
    let type: VBCBarrierType
    /// 0 (none) to 4 (full tube): stepping down means a lower rank.
    let rank: Int
    /// Top of the barrier over the rail, cm.
    let heightCm: Int
    /// Width added to the deck clearance on its side, cm.
    let extraClearanceCm: Int
    /// Whether it hangs outward over the deck edge (forbidden on a truss).
    let outwardHood: Bool
    let source: VBCValueSource
}

/// One cell of the line class × sensitivity matrix.
struct VBCBarrierMatrixRow: Sendable, Equatable, Codable {
    let lineClass: VBCLineClass
    let sensitivity: VBCSensitivity
    let barrier: VBCBarrierType
    let source: VBCValueSource
}

/// A line class's straight-track mast span and deck clearance.
struct VBCLineClassRule: Sendable, Equatable, Codable {
    let lineClass: VBCLineClass
    /// Longest mast span on straight track, m.
    let baseSpanM: Int
    /// Track centre to the inner face of a barrier, cm.
    let deckClearanceCm: Int
    let source: VBCValueSource
}

/// One row of the micro-pressure wave hood table: the first row whose
/// speed and tunnel length are both reached gives the hood.
struct VBCHoodRow: Sendable, Equatable, Codable {
    let minSpeedKmh: Int
    let minTunnelM: Int
    let hoodM: Int
    let source: VBCValueSource
}

/// The track bed inside the tunnel.
enum VBCTrackBed: String, Sendable, Equatable, Codable, CaseIterable {
    /// 板式軌道: the wave front steepens, the full hood is needed.
    case slab
    /// 道碴軌道: the ballast damps the wave, one step shorter.
    case ballast
}

/// The viaduct a scenario runs on.
struct VBCViaductInput: Sendable, Equatable, Codable {
    let structure: VBCDeckStructure
    let left: VBCSensitivity
    let right: VBCSensitivity
    /// An airport approach's height limit over the rail, cm; nil when none.
    let airportHeightCapCm: Int?
}

/// The tunnel portal a scenario enters.
struct VBCTunnelInput: Sendable, Equatable, Codable {
    let tunnelLengthM: Int
    let trackBed: VBCTrackBed
    /// From the portal outward to the first turnout's throat, m; nil when
    /// none is near.
    let turnoutThroatDistanceM: Int?
    /// From the portal outward to the nearest platform end, m; nil when
    /// none is near.
    let platformEndDistanceM: Int?
}

/// A neutral section, metres from the start of the laid section.
struct VBCNeutralSection: Sendable, Equatable, Codable {
    let startM: Int
    let endM: Int
}

/// A placement scenario: one stretch of line with what stands on it.
struct VBCScenario: Sendable, Equatable, Codable {
    let id: String
    let title: String
    let lineClass: VBCLineClass
    let traction: VBCTraction
    let tracks: Int
    let designSpeedKmh: Int
    let viaduct: VBCViaductInput?
    let tunnel: VBCTunnelInput?
    /// 0 on straight track.
    let curveRadiusM: Int
    /// The length the masts are laid over, m.
    let sectionLengthM: Int
    let neutralSection: VBCNeutralSection?
}

/// A standard case: a scenario, optionally with one input changed, and its
/// expected output word for word.
struct VBCStandardCase: Sendable, Equatable, Codable {
    let id: String
    let scenario: String
    let speedOverrideKmh: Int?
    let radiusOverrideM: Int?
    let turnoutOverrideM: Int?
    let heightCapOverrideCm: Int?
    let expected: String
}

/// Decision 1530's tables.
enum Map3DViaductBarrierCatenaryRegistry {
    static let decision = 1530
    static let contractName = "MAP3D-VIADUCT-BARRIER-CATENARY-SPEC"

    static let constants: [VBCConstant] = [
        VBCConstant(name: "maxStaggerDevCm", value: 30, unit: "cm", source: .contractRule),
        VBCConstant(name: "cmPerMetre", value: 100, unit: "cm", source: .exactMath),
        VBCConstant(name: "sagittaDivisor", value: 8, unit: "ratio", source: .exactMath),
        VBCConstant(name: "portalMinTracks", value: 2, unit: "tracks", source: .contractRule),
        VBCConstant(name: "maxTracks", value: 4, unit: "tracks", source: .contractRule),
        VBCConstant(name: "conventionalMaxKmh", value: 130, unit: "kmh", source: .gameDefault),
        VBCConstant(name: "fullTubeMinSpeedKmh", value: 300, unit: "kmh", source: .gameDefault),
        VBCConstant(name: "hoodTurnoutClearM", value: 20, unit: "m", source: .gameDefault),
        VBCConstant(name: "hoodPlatformClearM", value: 10, unit: "m", source: .gameDefault),
    ]

    static let lineClassRules: [VBCLineClassRule] = [
        VBCLineClassRule(lineClass: .urbanConventional, baseSpanM: 50, deckClearanceCm: 250, source: .gameDefault),
        VBCLineClassRule(lineClass: .elevatedTrunk, baseSpanM: 50, deckClearanceCm: 280, source: .gameDefault),
        VBCLineClassRule(lineClass: .highSpeed, baseSpanM: 55, deckClearanceCm: 330, source: .gameDefault),
    ]

    static let barrierRules: [VBCBarrierRule] = [
        VBCBarrierRule(type: .none, rank: 0, heightCm: 0, extraClearanceCm: 0, outwardHood: false, source: .exactMath),
        VBCBarrierRule(type: .lowParapet110cm, rank: 1, heightCm: 110, extraClearanceCm: 0, outwardHood: false, source: .gameDefault),
        VBCBarrierRule(type: .absorptiveWall240cm, rank: 2, heightCm: 240, extraClearanceCm: 0, outwardHood: false, source: .gameDefault),
        VBCBarrierRule(type: .semiEnclosedHood360cm, rank: 3, heightCm: 360, extraClearanceCm: 120, outwardHood: true, source: .gameDefault),
        VBCBarrierRule(type: .fullAcousticTube, rank: 4, heightCm: 820, extraClearanceCm: 200, outwardHood: true, source: .gameDefault),
    ]

    static let barrierMatrix: [VBCBarrierMatrixRow] = [
        VBCBarrierMatrixRow(lineClass: .urbanConventional, sensitivity: .industrialOpen, barrier: .lowParapet110cm, source: .gameDefault),
        VBCBarrierMatrixRow(lineClass: .urbanConventional, sensitivity: .generalResidential, barrier: .absorptiveWall240cm, source: .gameDefault),
        VBCBarrierMatrixRow(lineClass: .urbanConventional, sensitivity: .hospitalSchoolDense, barrier: .absorptiveWall240cm, source: .gameDefault),
        VBCBarrierMatrixRow(lineClass: .elevatedTrunk, sensitivity: .industrialOpen, barrier: .lowParapet110cm, source: .gameDefault),
        VBCBarrierMatrixRow(lineClass: .elevatedTrunk, sensitivity: .generalResidential, barrier: .absorptiveWall240cm, source: .gameDefault),
        VBCBarrierMatrixRow(lineClass: .elevatedTrunk, sensitivity: .hospitalSchoolDense, barrier: .semiEnclosedHood360cm, source: .gameDefault),
        VBCBarrierMatrixRow(lineClass: .highSpeed, sensitivity: .industrialOpen, barrier: .absorptiveWall240cm, source: .gameDefault),
        VBCBarrierMatrixRow(lineClass: .highSpeed, sensitivity: .generalResidential, barrier: .absorptiveWall240cm, source: .gameDefault),
        VBCBarrierMatrixRow(lineClass: .highSpeed, sensitivity: .hospitalSchoolDense, barrier: .semiEnclosedHood360cm, source: .gameDefault),
    ]

    /// Longest hood first; the first row both reached gives the hood.
    static let hoodRows: [VBCHoodRow] = [
        VBCHoodRow(minSpeedKmh: 260, minTunnelM: 5_000, hoodM: 34, source: .gameDefault),
        VBCHoodRow(minSpeedKmh: 260, minTunnelM: 1_000, hoodM: 22, source: .gameDefault),
        VBCHoodRow(minSpeedKmh: 260, minTunnelM: 300, hoodM: 12, source: .gameDefault),
        VBCHoodRow(minSpeedKmh: 200, minTunnelM: 5_000, hoodM: 22, source: .gameDefault),
        VBCHoodRow(minSpeedKmh: 200, minTunnelM: 1_000, hoodM: 12, source: .gameDefault),
    ]

    /// The hood lengths a portal can have, longest first; a hood that does
    /// not fit steps down this ladder.
    static let hoodLadderM: [Int] = [34, 22, 12, 0]

    /// The mast spans a line can use, longest first; a line uses those no
    /// longer than its base span, and a curve the longest whose sagitta
    /// stays within `maxStaggerDevCm`.
    static let spanLadderM: [Int] = [55, 50, 40, 35, 30, 25]

    static let scenarios: [VBCScenario] = [
        VBCScenario(
            id: "S01", title: "東海道新幹線市區高架緊鄰學校", lineClass: .highSpeed, traction: .overheadCatenary,
            tracks: 2, designSpeedKmh: 285,
            viaduct: VBCViaductInput(structure: .concreteViaduct, left: .hospitalSchoolDense, right: .generalResidential, airportHeightCapCm: nil),
            tunnel: nil, curveRadiusM: 0, sectionLengthM: 1_100, neutralSection: nil),
        VBCScenario(
            id: "S02", title: "高鐵 300 km/h 進長隧道", lineClass: .highSpeed, traction: .overheadCatenary,
            tracks: 2, designSpeedKmh: 300,
            viaduct: VBCViaductInput(structure: .concreteViaduct, left: .industrialOpen, right: .industrialOpen, airportHeightCapCm: nil),
            tunnel: VBCTunnelInput(tunnelLengthM: 7_360, trackBed: .slab, turnoutThroatDistanceM: nil, platformEndDistanceM: nil),
            curveRadiusM: 0, sectionLengthM: 550, neutralSection: nil),
        VBCScenario(
            id: "S03", title: "東京地下鐵銀座線第三軌", lineClass: .urbanConventional, traction: .thirdRail,
            tracks: 2, designSpeedKmh: 65, viaduct: nil,
            tunnel: VBCTunnelInput(tunnelLengthM: 2_000, trackBed: .slab, turnoutThroatDistanceM: nil, platformEndDistanceM: nil),
            curveRadiusM: 0, sectionLengthM: 800, neutralSection: VBCNeutralSection(startM: 390, endM: 410)),
        VBCScenario(
            id: "S04", title: "台灣東部在來線半徑 300 m 單線急彎", lineClass: .elevatedTrunk, traction: .overheadCatenary,
            tracks: 1, designSpeedKmh: 110, viaduct: nil,
            tunnel: VBCTunnelInput(tunnelLengthM: 1_200, trackBed: .ballast, turnoutThroatDistanceM: nil, platformEndDistanceM: nil),
            curveRadiusM: 300, sectionLengthM: 300, neutralSection: nil),
        VBCScenario(
            id: "S05", title: "高架跨河鋼桁橋降為低胸牆", lineClass: .elevatedTrunk, traction: .overheadCatenary,
            tracks: 2, designSpeedKmh: 130,
            viaduct: VBCViaductInput(structure: .steelTrussBridge, left: .hospitalSchoolDense, right: .generalResidential, airportHeightCapCm: nil),
            tunnel: nil, curveRadiusM: 0, sectionLengthM: 400, neutralSection: nil),
        VBCScenario(
            id: "S06", title: "道岔咽喉緊貼隧道口", lineClass: .highSpeed, traction: .overheadCatenary,
            tracks: 2, designSpeedKmh: 300, viaduct: nil,
            tunnel: VBCTunnelInput(tunnelLengthM: 3_000, trackBed: .slab, turnoutThroatDistanceM: 30, platformEndDistanceM: nil),
            curveRadiusM: 0, sectionLengthM: 330, neutralSection: nil),
        VBCScenario(
            id: "S07", title: "機場進近限高區高架", lineClass: .elevatedTrunk, traction: .overheadCatenary,
            tracks: 2, designSpeedKmh: 130,
            viaduct: VBCViaductInput(structure: .concreteViaduct, left: .hospitalSchoolDense, right: .generalResidential, airportHeightCapCm: 300),
            tunnel: nil, curveRadiusM: 0, sectionLengthM: 500, neutralSection: nil),
        VBCScenario(
            id: "S08", title: "在來線中和區間錨定終端門柱", lineClass: .elevatedTrunk, traction: .overheadCatenary,
            tracks: 2, designSpeedKmh: 130, viaduct: nil, tunnel: nil,
            curveRadiusM: 0, sectionLengthM: 1_000, neutralSection: VBCNeutralSection(startM: 480, endM: 520)),
        VBCScenario(
            id: "S09", title: "高鐵醫院學校夾道彎道全罩", lineClass: .highSpeed, traction: .overheadCatenary,
            tracks: 2, designSpeedKmh: 300,
            viaduct: VBCViaductInput(structure: .concreteViaduct, left: .hospitalSchoolDense, right: .hospitalSchoolDense, airportHeightCapCm: nil),
            tunnel: nil, curveRadiusM: 1_200, sectionLengthM: 600, neutralSection: nil),
        VBCScenario(
            id: "S10", title: "都市在來線四股高架彎道", lineClass: .urbanConventional, traction: .overheadCatenary,
            tracks: 4, designSpeedKmh: 100,
            viaduct: VBCViaductInput(structure: .concreteViaduct, left: .generalResidential, right: .generalResidential, airportHeightCapCm: nil),
            tunnel: nil, curveRadiusM: 600, sectionLengthM: 700, neutralSection: nil),
        VBCScenario(
            id: "S11", title: "單線懸臂極小半徑彎道", lineClass: .elevatedTrunk, traction: .overheadCatenary,
            tracks: 1, designSpeedKmh: 85, viaduct: nil, tunnel: nil,
            curveRadiusM: 250, sectionLengthM: 200, neutralSection: nil),
        VBCScenario(
            id: "S12", title: "高速線道碴隧道緊鄰月台端", lineClass: .highSpeed, traction: .overheadCatenary,
            tracks: 2, designSpeedKmh: 260, viaduct: nil,
            tunnel: VBCTunnelInput(tunnelLengthM: 6_000, trackBed: .ballast, turnoutThroatDistanceM: nil, platformEndDistanceM: 30),
            curveRadiusM: 0, sectionLengthM: 220, neutralSection: nil),
    ]

    static let standardCases: [VBCStandardCase] = [
        VBCStandardCase(id: "C01", scenario: "S01", speedOverrideKmh: nil, radiusOverrideM: nil, turnoutOverrideM: nil, heightCapOverrideCm: nil,
                        expected: "barrier(L=semiEnclosedHood360cm@360cm/clr450/matrix,R=absorptiveWall240cm@240cm/clr330/matrix) ; hood(n/a) ; catenary(portalGantry,span=55m,sag=0cm,masts=21,posts=42,anchors=none)"),
        VBCStandardCase(id: "C02", scenario: "S02", speedOverrideKmh: nil, radiusOverrideM: nil, turnoutOverrideM: nil, heightCapOverrideCm: nil,
                        expected: "barrier(L=absorptiveWall240cm@240cm/clr330/matrix,R=absorptiveWall240cm@240cm/clr330/matrix) ; hood(len=34m,table=34m,want=34m,why=fit) ; catenary(portalGantry,span=55m,sag=0cm,masts=11,posts=22,anchors=none)"),
        VBCStandardCase(id: "C03", scenario: "S03", speedOverrideKmh: nil, radiusOverrideM: nil, turnoutOverrideM: nil, heightCapOverrideCm: nil,
                        expected: "barrier(n/a) ; hood(len=0m,table=0m,want=0m,why=notRequired) ; catenary(thirdRail,masts=0,posts=0,anchors=none)"),
        VBCStandardCase(id: "C04", scenario: "S04", speedOverrideKmh: nil, radiusOverrideM: nil, turnoutOverrideM: nil, heightCapOverrideCm: nil,
                        expected: "barrier(n/a) ; hood(len=0m,table=0m,want=0m,why=notRequired) ; catenary(cantileverSingle,span=25m,sag=27cm,masts=13,posts=13,anchors=none)"),
        VBCStandardCase(id: "C05", scenario: "S05", speedOverrideKmh: nil, radiusOverrideM: nil, turnoutOverrideM: nil, heightCapOverrideCm: nil,
                        expected: "barrier(L=lowParapet110cm@110cm/clr280/matrix+steelTruss,R=lowParapet110cm@110cm/clr280/matrix+steelTruss) ; hood(n/a) ; catenary(portalGantry,span=50m,sag=0cm,masts=9,posts=18,anchors=none)"),
        VBCStandardCase(id: "C06", scenario: "S06", speedOverrideKmh: nil, radiusOverrideM: nil, turnoutOverrideM: nil, heightCapOverrideCm: nil,
                        expected: "barrier(n/a) ; hood(len=0m,table=22m,want=22m,why=turnoutThroat) ; catenary(portalGantry,span=55m,sag=0cm,masts=7,posts=14,anchors=none)"),
        VBCStandardCase(id: "C07", scenario: "S06", speedOverrideKmh: nil, radiusOverrideM: nil, turnoutOverrideM: 32, heightCapOverrideCm: nil,
                        expected: "barrier(n/a) ; hood(len=12m,table=22m,want=22m,why=turnoutThroat) ; catenary(portalGantry,span=55m,sag=0cm,masts=7,posts=14,anchors=none)"),
        VBCStandardCase(id: "C08", scenario: "S07", speedOverrideKmh: nil, radiusOverrideM: nil, turnoutOverrideM: nil, heightCapOverrideCm: nil,
                        expected: "barrier(L=absorptiveWall240cm@240cm/clr280/matrix+airportCap,R=absorptiveWall240cm@240cm/clr280/matrix) ; hood(n/a) ; catenary(portalGantry,span=50m,sag=0cm,masts=11,posts=22,anchors=none)"),
        VBCStandardCase(id: "C09", scenario: "S07", speedOverrideKmh: nil, radiusOverrideM: nil, turnoutOverrideM: nil, heightCapOverrideCm: 100,
                        expected: "barrier(L=none@0cm/clr280/matrix+airportCap,R=none@0cm/clr280/matrix+airportCap) ; hood(n/a) ; catenary(portalGantry,span=50m,sag=0cm,masts=11,posts=22,anchors=none)"),
        VBCStandardCase(id: "C10", scenario: "S08", speedOverrideKmh: nil, radiusOverrideM: nil, turnoutOverrideM: nil, heightCapOverrideCm: nil,
                        expected: "barrier(n/a) ; hood(n/a) ; catenary(portalGantry,span=50m,sag=0cm,masts=22,posts=44,anchors=480m/520m)"),
        VBCStandardCase(id: "C11", scenario: "S09", speedOverrideKmh: nil, radiusOverrideM: nil, turnoutOverrideM: nil, heightCapOverrideCm: nil,
                        expected: "barrier(L=fullAcousticTube@820cm/clr530/fullTube,R=fullAcousticTube@820cm/clr530/fullTube) ; hood(n/a) ; catenary(portalGantry,span=50m,sag=27cm,masts=13,posts=26,anchors=none)"),
        VBCStandardCase(id: "C12", scenario: "S10", speedOverrideKmh: nil, radiusOverrideM: nil, turnoutOverrideM: nil, heightCapOverrideCm: nil,
                        expected: "barrier(L=absorptiveWall240cm@240cm/clr250/matrix,R=absorptiveWall240cm@240cm/clr250/matrix) ; hood(n/a) ; catenary(portalGantry,span=35m,sag=26cm,masts=21,posts=42,anchors=none)"),
        VBCStandardCase(id: "C13", scenario: "S11", speedOverrideKmh: nil, radiusOverrideM: nil, turnoutOverrideM: nil, heightCapOverrideCm: nil,
                        expected: "barrier(n/a) ; hood(n/a) ; catenary(radiusTooTight,R=250m,sag25=32cm,masts=0)"),
        VBCStandardCase(id: "C14", scenario: "S11", speedOverrideKmh: nil, radiusOverrideM: 261, turnoutOverrideM: nil, heightCapOverrideCm: nil,
                        expected: "barrier(n/a) ; hood(n/a) ; catenary(cantileverSingle,span=25m,sag=30cm,masts=9,posts=9,anchors=none)"),
        VBCStandardCase(id: "C15", scenario: "S02", speedOverrideKmh: 250, radiusOverrideM: nil, turnoutOverrideM: nil, heightCapOverrideCm: nil,
                        expected: "barrier(L=absorptiveWall240cm@240cm/clr330/matrix,R=absorptiveWall240cm@240cm/clr330/matrix) ; hood(len=22m,table=22m,want=22m,why=fit) ; catenary(portalGantry,span=55m,sag=0cm,masts=11,posts=22,anchors=none)"),
        VBCStandardCase(id: "C16", scenario: "S12", speedOverrideKmh: nil, radiusOverrideM: nil, turnoutOverrideM: nil, heightCapOverrideCm: nil,
                        expected: "barrier(n/a) ; hood(len=12m,table=34m,want=22m,why=platformEnd) ; catenary(portalGantry,span=55m,sag=0cm,masts=5,posts=10,anchors=none)"),
    ]

    /// A constant by name; 0 when it is missing (the tests and the audit
    /// require every one).
    static func constant(_ name: String) -> Int {
        constants.first { $0.name == name }?.value ?? 0
    }

    static func lineClassRule(_ lineClass: VBCLineClass) -> VBCLineClassRule? {
        lineClassRules.first { $0.lineClass == lineClass }
    }

    static func barrierRule(_ type: VBCBarrierType) -> VBCBarrierRule? {
        barrierRules.first { $0.type == type }
    }

    static func matrixBarrier(_ lineClass: VBCLineClass, _ sensitivity: VBCSensitivity) -> VBCBarrierType {
        barrierMatrix.first { $0.lineClass == lineClass && $0.sensitivity == sensitivity }?.barrier ?? .none
    }

    static func scenario(_ id: String) -> VBCScenario? {
        scenarios.first { $0.id == id }
    }
}
