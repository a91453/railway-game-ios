import Foundation

// Decision 2064: pure-presentation passenger window-seat picker and car-body
// coordinate contract (PASSENGER-WINDOW-SEAT-ENGINE).
//
// Only values: the constants, exact fixed-point trig tables, the twelve
// real-world situations of Taiwan, Japan and Hong Kong, and the sixteen
// worked cases with their exact output lines. The arithmetic lives in
// `Map3DPassengerWindowSeatEngine`.
//
// Every core quantity is a 64-bit integer: lengths and coordinates in
// millimetres (`Mm`), bearings and headings in tenths of a degree (`Decideg`,
// headings in `0 ..< 3_600` clockwise from north, signed relative bearings in
// `-1_799 ... 1_800`), ratios in thousandths (`Permille`), and unit vectors
// scaled by `1_000_000`. Neither `GameCore`, `SavedGame`, nor `Map3DFollow`
// is modified; the resulting window pose maps directly onto
// `Map3DFollow.Pose.Window(across:height:lookDown:ahead:)` and
// `Map3DTrains.Head.carSegments`.

/// The three passenger car interior seating layouts.
public enum Map3DPassengerSeatLayout: String, CaseIterable, Sendable, Equatable, Codable {
    /// Commuter, metro and light-rail longitudinal wall benches.
    case commuterLongitudinal
    /// Regional transverse box or flip-back 2+2 seating.
    case regionalTransverse
    /// Intercity express (2+2) and wide-body high-speed (3+2) rotating cross-seats.
    case expressReserved
}

/// Which lateral wall of a car or window view is chosen.
public enum Map3DWindowSide: String, CaseIterable, Sendable, Equatable, Codable {
    case left
    case right

    public var opposite: Map3DWindowSide {
        self == .left ? .right : .left
    }
}

/// Concrete row-and-column numbering format derived from layout and car width.
public enum Map3DSeatRowFormat: String, CaseIterable, Sendable, Equatable, Codable {
    /// Longitudinal window bays numbered `L1...Ln` / `R1...Rn`.
    case longitudinalBench
    /// Regional 2+2 window columns `A` (left) and `D` (right).
    case transverse2x2
    /// Standard-body express 2+2 window columns `A` (left) and `D` (right).
    case reserved2x2
    /// Wide-body high-speed 3+2 window columns `A` (left) and `E` (right).
    case reserved3x2
}

/// Passenger seat orientation relative to current train travel direction.
public enum Map3DSeatFacing: String, CaseIterable, Sendable, Equatable, Codable {
    case forwardFacing
    case backwardFacing
    case sideFacing
}

/// Scenic highlight computed for a window side along the upcoming run.
public enum Map3DScenicWindowHint: String, CaseIterable, Sendable, Equatable, Codable {
    case none
    case ocean
    case sunset
    case oceanAndSunset
}

/// Whether world coordinates came from a curved per-car segment or fallback spine.
public enum Map3DSeatPoseSource: String, CaseIterable, Sendable, Equatable, Codable {
    case carSegment
    case trainMiddleFallback
}

/// Where a registry constant comes from.
public enum Map3DSeatContractProvenance: String, CaseIterable, Sendable, Equatable, Codable {
    /// Derived from geometry or arithmetic definitions; not to be tuned.
    case exactMath
    /// Project default to be calibrated against on-device visuals.
    case gameDefault
}

/// Unit of a named registry constant.
public enum Map3DSeatContractUnit: String, CaseIterable, Sendable, Equatable, Codable {
    case mm
    case decideg
    case permille
    case count
    case score
}

/// Which rule family a scenario or worked case exercises.
public enum Map3DSeatCaseFocus: String, CaseIterable, Sendable, Equatable, Codable {
    case seatLayout
    case occupancy
    case scenicHint
    case seatPose
}

/// Region represented by a real-world scenario.
public enum Map3DSeatScenarioRegion: String, CaseIterable, Sendable, Equatable, Codable {
    case taiwan
    case japan
    case hongKong
}

/// Supported locales for pure-function accessibility and hint summaries.
public enum Map3DSeatTextLocale: String, CaseIterable, Sendable, Equatable, Codable {
    case zhHant
    case en
    case ja
}

/// One named integer constant of the contract.
public struct Map3DSeatContractConstant: Sendable, Equatable, Codable {
    public let name: String
    public let value: Int
    public let unit: Map3DSeatContractUnit
    public let provenance: Map3DSeatContractProvenance

    public init(name: String, value: Int, unit: Map3DSeatContractUnit, provenance: Map3DSeatContractProvenance) {
        self.name = name
        self.value = value
        self.unit = unit
        self.provenance = provenance
    }
}

/// One real-world railway situation and the worked cases that pin it.
public struct Map3DSeatScenario: Sendable, Equatable, Codable {
    public let id: String
    public let region: Map3DSeatScenarioRegion
    public let titleZh: String
    public let titleEn: String
    public let layout: Map3DPassengerSeatLayout
    public let focus: Map3DSeatCaseFocus
    public let caseIDs: [String]

    public init(id: String, region: Map3DSeatScenarioRegion, titleZh: String, titleEn: String,
                layout: Map3DPassengerSeatLayout, focus: Map3DSeatCaseFocus, caseIDs: [String]) {
        self.id = id
        self.region = region
        self.titleZh = titleZh
        self.titleEn = titleEn
        self.layout = layout
        self.focus = focus
        self.caseIDs = caseIDs
    }
}

/// A 3D scene point in millimetres (east `+x`, up `+y`, south `+z`, north `-z`).
public struct Map3DPointMm: Hashable, Sendable, Equatable, Codable {
    public let xMm: Int
    public let yMm: Int
    public let zMm: Int

    public init(xMm: Int, yMm: Int, zMm: Int) {
        self.xMm = xMm
        self.yMm = yMm
        self.zMm = zMm
    }
}

/// A point in a car's physical local frame in millimetres (`+longitudinal` toward
/// car #1 end, `+lateral` toward physical car-left wall, `+vertical` above rail).
public struct Map3DCarLocalPointMm: Hashable, Sendable, Equatable, Codable {
    public let longitudinalMm: Int
    public let lateralMm: Int
    public let verticalMm: Int

    public init(longitudinalMm: Int, lateralMm: Int, verticalMm: Int) {
        self.longitudinalMm = longitudinalMm
        self.lateralMm = lateralMm
        self.verticalMm = verticalMm
    }
}

/// One car's 3D rail segment in millimetres, mirroring `Map3DTrains.Head.Segment`.
public struct Map3DCarSegmentMm: Hashable, Sendable, Equatable, Codable {
    public let frontXMm: Int
    public let frontYMm: Int
    public let frontZMm: Int
    public let backXMm: Int
    public let backYMm: Int
    public let backZMm: Int
    public let inTunnel: Bool

    public init(frontXMm: Int, frontYMm: Int, frontZMm: Int,
                backXMm: Int, backYMm: Int, backZMm: Int, inTunnel: Bool) {
        self.frontXMm = frontXMm
        self.frontYMm = frontYMm
        self.frontZMm = frontZMm
        self.backXMm = backXMm
        self.backYMm = backYMm
        self.backZMm = backZMm
        self.inTunnel = inTunnel
    }
}

/// A player's chosen window seat in physical car coordinates.
public struct Map3DPassengerWindowSeatSelection: Hashable, Sendable, Equatable, Codable {
    /// 0-based physical car index (`0` = Car 1, `carCount - 1` = Car N).
    public let carIndex: Int
    /// 0-based window bay or row index along the car (`0` near car #1 end).
    public let bayIndex: Int
    /// Physical left or right wall of the car.
    public let side: Map3DWindowSide

    public init(carIndex: Int, bayIndex: Int, side: Map3DWindowSide) {
        self.carIndex = carIndex
        self.bayIndex = bayIndex
        self.side = side
    }
}

/// Rule 1 input: derive legal window-seat layout geometry from a train consist.
public struct Map3DSeatLayoutInput: Sendable, Equatable, Codable {
    public let layout: Map3DPassengerSeatLayout
    public let carCount: Int
    public let carLengthMm: Int
    public let carWidthMm: Int
    public let carGapMm: Int
    public let isReversed: Bool
    public let seatsAlignedToTravel: Bool

    public init(layout: Map3DPassengerSeatLayout, carCount: Int, carLengthMm: Int, carWidthMm: Int,
                carGapMm: Int, isReversed: Bool, seatsAlignedToTravel: Bool) {
        self.layout = layout
        self.carCount = carCount
        self.carLengthMm = carLengthMm
        self.carWidthMm = carWidthMm
        self.carGapMm = carGapMm
        self.isReversed = isReversed
        self.seatsAlignedToTravel = seatsAlignedToTravel
    }
}

/// Rule 2 input: deterministic per-car window-seat occupancy at a stop sequence.
public struct Map3DSeatOccupancyInput: Sendable, Equatable, Codable {
    public let trainSeed: UInt64
    public let stopSequenceIndex: Int
    public let layout: Map3DPassengerSeatLayout
    public let carCount: Int
    public let carIndex: Int
    public let carLengthMm: Int
    public let carWidthMm: Int
    public let loadPermille: Int
    public let isReversed: Bool
    public let seatsAlignedToTravel: Bool

    public init(trainSeed: UInt64, stopSequenceIndex: Int, layout: Map3DPassengerSeatLayout, carCount: Int,
                carIndex: Int, carLengthMm: Int, carWidthMm: Int, loadPermille: Int,
                isReversed: Bool, seatsAlignedToTravel: Bool) {
        self.trainSeed = trainSeed
        self.stopSequenceIndex = stopSequenceIndex
        self.layout = layout
        self.carCount = carCount
        self.carIndex = carIndex
        self.carLengthMm = carLengthMm
        self.carWidthMm = carWidthMm
        self.loadPermille = loadPermille
        self.isReversed = isReversed
        self.seatsAlignedToTravel = seatsAlignedToTravel
    }
}

/// Rule 3 input: ocean and sunset scenic window hint evaluation.
public struct Map3DScenicHintInput: Sendable, Equatable, Codable {
    public let leftWaterSharePermille: Int
    public let rightWaterSharePermille: Int
    public let sunElevationDecideg: Int?
    public let sunRelativeBearingDecideg: Int?
    public let isReversed: Bool

    public init(leftWaterSharePermille: Int, rightWaterSharePermille: Int,
                sunElevationDecideg: Int?, sunRelativeBearingDecideg: Int?, isReversed: Bool) {
        self.leftWaterSharePermille = leftWaterSharePermille
        self.rightWaterSharePermille = rightWaterSharePermille
        self.sunElevationDecideg = sunElevationDecideg
        self.sunRelativeBearingDecideg = sunRelativeBearingDecideg
        self.isReversed = isReversed
    }
}

/// Rule 4 input: full end-to-end seat resolution, occupancy, scenic hints and 3D world pose.
public struct Map3DPassengerWindowSeatInput: Sendable, Equatable, Codable {
    public let trainSeed: UInt64
    public let stopSequenceIndex: Int
    public let carCount: Int
    public let layout: Map3DPassengerSeatLayout
    public let carLengthMm: Int
    public let carWidthMm: Int
    public let carGapMm: Int
    public let loadPermille: Int
    public let isReversed: Bool
    public let seatsAlignedToTravel: Bool
    public let leftWaterSharePermille: Int
    public let rightWaterSharePermille: Int
    public let sunElevationDecideg: Int?
    public let sunRelativeBearingDecideg: Int?
    public let selection: Map3DPassengerWindowSeatSelection
    public let carSegments: [Map3DCarSegmentMm]
    public let fallbackTrainMiddleMm: Map3DPointMm
    public let fallbackHeadingDecideg: Int
    public let fallbackInTunnel: Bool

    public init(trainSeed: UInt64, stopSequenceIndex: Int, carCount: Int, layout: Map3DPassengerSeatLayout,
                carLengthMm: Int, carWidthMm: Int, carGapMm: Int, loadPermille: Int,
                isReversed: Bool, seatsAlignedToTravel: Bool,
                leftWaterSharePermille: Int, rightWaterSharePermille: Int,
                sunElevationDecideg: Int?, sunRelativeBearingDecideg: Int?,
                selection: Map3DPassengerWindowSeatSelection, carSegments: [Map3DCarSegmentMm],
                fallbackTrainMiddleMm: Map3DPointMm, fallbackHeadingDecideg: Int, fallbackInTunnel: Bool) {
        self.trainSeed = trainSeed
        self.stopSequenceIndex = stopSequenceIndex
        self.carCount = carCount
        self.layout = layout
        self.carLengthMm = carLengthMm
        self.carWidthMm = carWidthMm
        self.carGapMm = carGapMm
        self.loadPermille = loadPermille
        self.isReversed = isReversed
        self.seatsAlignedToTravel = seatsAlignedToTravel
        self.leftWaterSharePermille = leftWaterSharePermille
        self.rightWaterSharePermille = rightWaterSharePermille
        self.sunElevationDecideg = sunElevationDecideg
        self.sunRelativeBearingDecideg = sunRelativeBearingDecideg
        self.selection = selection
        self.carSegments = carSegments
        self.fallbackTrainMiddleMm = fallbackTrainMiddleMm
        self.fallbackHeadingDecideg = fallbackHeadingDecideg
        self.fallbackInTunnel = fallbackInTunnel
    }
}

/// Which rule a worked case runs, with its exact input.
public enum Map3DPassengerWindowSeatCaseInput: Sendable, Equatable, Codable {
    case layout(Map3DSeatLayoutInput)
    case occupancy(Map3DSeatOccupancyInput)
    case scenic(Map3DScenicHintInput)
    case pose(Map3DPassengerWindowSeatInput)

    public var focus: Map3DSeatCaseFocus {
        switch self {
        case .layout: .seatLayout
        case .occupancy: .occupancy
        case .scenic: .scenicHint
        case .pose: .seatPose
        }
    }
}

/// One worked case and its exact canonical output line.
public struct Map3DPassengerWindowSeatCase: Sendable, Equatable, Codable {
    public let id: String
    public let scenarioID: String
    public let input: Map3DPassengerWindowSeatCaseInput
    public let expectedLine: String

    public init(id: String, scenarioID: String, input: Map3DPassengerWindowSeatCaseInput, expectedLine: String) {
        self.id = id
        self.scenarioID = scenarioID
        self.input = input
        self.expectedLine = expectedLine
    }
}

/// Decision 2064's registry: the constants, fixed-point trig tables, twelve situations and sixteen worked cases.
public enum Map3DPassengerWindowSeatRegistry {
    // MARK: Consist & car body bounds (aligned with Map3DTrains & Map3DFollow)

    public static let minCarCount = 1
    public static let maxCarCount = 16
    public static let defaultCarLengthMm = 20_000
    public static let highSpeedCarLengthMm = 25_000
    public static let minCarLengthMm = 8_000
    public static let maxCarLengthMm = 30_000
    public static let defaultCarWidthMm = 2_900
    public static let wideBodyWidthThresholdMm = 3_200
    public static let minCarWidthMm = 2_200
    public static let maxCarWidthMm = 3_600
    public static let defaultCarGapMm = 600
    public static let minCarGapMm = 0
    public static let maxCarGapMm = 2_000

    // MARK: Window eye & interior geometry

    /// Matches `Map3DFollow.windowEyeAcross` clearance over `carWidth / 2`: 40 mm stripe + 100 mm near-plane offset.
    public static let windowBodyClearanceMm = 140
    /// `defaultCarWidthMm / 2 + windowBodyClearanceMm` = 1,590 mm (1.59 m).
    public static let defaultWindowEyeAcrossMm = 1_590
    /// Matches `Map3DFollow.windowEyeHeight` (2.0 m over rail).
    public static let defaultWindowEyeHeightMm = 2_000
    /// Matches `Map3DFollow.windowLookDown` (2.0° below level).
    public static let defaultWindowLookDownDecideg = 20
    /// Floor (1,100 mm) plus seated torso reference (450 mm).
    public static let seatInteriorHeightMm = 1_550
    /// Window seat centreline inset from exterior body wall.
    public static let seatWallInsetMm = 420
    /// Minimum longitudinal margin from car and train end walls.
    public static let endClearanceGuardMm = 1_500

    // MARK: Three car seat layouts

    public static let commuterEndVestibuleMm = 2_000
    public static let commuterBayPitchMm = 4_000
    public static let commuterMinBaysPerSide = 2
    public static let commuterMaxBaysPerSide = 6

    public static let regionalEndVestibuleMm = 2_500
    public static let regionalBayPitchMm = 1_500
    public static let regionalMinBaysPerSide = 4
    public static let regionalMaxBaysPerSide = 14

    public static let expressEndVestibuleMm = 2_600
    public static let expressBayPitchMm = 1_050
    public static let expressMinBaysPerSide = 6
    public static let expressMaxBaysPerSide = 16

    // MARK: Occupancy cap & guaranteed vacancy floor

    /// High-load passenger occupancy caps strictly at 90% (900‰).
    public static let maxOccupancyPermille = 900
    /// Every car keeps at least one vacant window seat on each side.
    public static let minVacantSeatsPerSide = 1

    // MARK: Scenic window hints

    public static let oceanMinWaterSharePermille = 600
    public static let oceanMaxOppositeWaterSharePermille = 399
    public static let oceanMinLeadPermille = 200
    public static let sunsetMinElevationDecideg = 0
    public static let sunsetMaxElevationDecideg = 180
    public static let sunsetMinAbsBearingDecideg = 450
    public static let sunsetMaxAbsBearingDecideg = 1_350

    // MARK: Vacant seat recommendation score weights

    public static let oceanBonusScore = 400
    public static let sunsetBonusScore = 300
    public static let forwardFacingBonusScore = 200
    public static let sideFacingBonusScore = 100
    public static let backwardFacingBonusScore = 0
    public static let midCarMaxBonusScore = 50
    public static let midCarDecayStepScore = 5

    // MARK: Units & integer geometry bounds

    public static let permilleScale = 1_000
    public static let mmPerMetre = 1_000
    public static let fixedUnitScale = 1_000_000
    public static let fullCircleDecideg = 3_600
    public static let halfCircleDecideg = 1_800
    public static let quarterCircleDecideg = 900
    public static let minValidSegmentLengthMm = 1_000
    public static let maxValidSegmentLengthMm = 100_000
    public static let maxWorldCoordMm = 10_000_000_000

    /// `round(sin(deg * pi / 180) * 1_000_000)` for `deg` in `0 ... 90`.
    public static let sinMillionths: [Int] = [
        0, 17_452, 34_899, 52_336, 69_756, 87_156, 104_528, 121_869, 139_173, 156_434,
        173_648, 190_809, 207_912, 224_951, 241_922, 258_819, 275_637, 292_372, 309_017, 325_568,
        342_020, 358_368, 374_607, 390_731, 406_737, 422_618, 438_371, 453_990, 469_472, 484_810,
        500_000, 515_038, 529_919, 544_639, 559_193, 573_576, 587_785, 601_815, 615_661, 629_320,
        642_788, 656_059, 669_131, 681_998, 694_658, 707_107, 719_340, 731_354, 743_145, 754_710,
        766_044, 777_146, 788_011, 798_636, 809_017, 819_152, 829_038, 838_671, 848_048, 857_167,
        866_025, 874_620, 882_948, 891_007, 898_794, 906_308, 913_545, 920_505, 927_184, 933_580,
        939_693, 945_519, 951_057, 956_305, 961_262, 965_926, 970_296, 974_370, 978_148, 981_627,
        984_808, 987_688, 990_268, 992_546, 994_522, 996_195, 997_564, 998_630, 999_391, 999_848,
        1_000_000,
    ]

    /// `round(tan(deg * pi / 180) * 1_000_000)` for `deg` in `0 ... 45`.
    public static let tanMillionths: [Int] = [
        0, 17_455, 34_921, 52_408, 69_927, 87_489, 105_104, 122_785, 140_541, 158_384,
        176_327, 194_380, 212_557, 230_868, 249_328, 267_949, 286_745, 305_731, 324_920, 344_328,
        363_970, 383_864, 404_026, 424_475, 445_229, 466_308, 487_733, 509_525, 531_709, 554_309,
        577_350, 600_861, 624_869, 649_408, 674_509, 700_208, 726_543, 753_554, 781_286, 809_784,
        839_100, 869_287, 900_404, 932_515, 965_689, 1_000_000,
    ]

    public static func endVestibuleMm(for layout: Map3DPassengerSeatLayout) -> Int {
        switch layout {
        case .commuterLongitudinal: commuterEndVestibuleMm
        case .regionalTransverse: regionalEndVestibuleMm
        case .expressReserved: expressEndVestibuleMm
        }
    }

    public static func bayPitchMm(for layout: Map3DPassengerSeatLayout) -> Int {
        switch layout {
        case .commuterLongitudinal: commuterBayPitchMm
        case .regionalTransverse: regionalBayPitchMm
        case .expressReserved: expressBayPitchMm
        }
    }

    public static func minBaysPerSide(for layout: Map3DPassengerSeatLayout) -> Int {
        switch layout {
        case .commuterLongitudinal: commuterMinBaysPerSide
        case .regionalTransverse: regionalMinBaysPerSide
        case .expressReserved: expressMinBaysPerSide
        }
    }

    public static func maxBaysPerSide(for layout: Map3DPassengerSeatLayout) -> Int {
        switch layout {
        case .commuterLongitudinal: commuterMaxBaysPerSide
        case .regionalTransverse: regionalMaxBaysPerSide
        case .expressReserved: expressMaxBaysPerSide
        }
    }

    /// Every named constant, its unit and provenance.
    public static let constants: [Map3DSeatContractConstant] = [
        .init(name: "minCarCount", value: minCarCount, unit: .count, provenance: .exactMath),
        .init(name: "maxCarCount", value: maxCarCount, unit: .count, provenance: .gameDefault),
        .init(name: "defaultCarLengthMm", value: defaultCarLengthMm, unit: .mm, provenance: .gameDefault),
        .init(name: "highSpeedCarLengthMm", value: highSpeedCarLengthMm, unit: .mm, provenance: .gameDefault),
        .init(name: "minCarLengthMm", value: minCarLengthMm, unit: .mm, provenance: .gameDefault),
        .init(name: "maxCarLengthMm", value: maxCarLengthMm, unit: .mm, provenance: .gameDefault),
        .init(name: "defaultCarWidthMm", value: defaultCarWidthMm, unit: .mm, provenance: .gameDefault),
        .init(name: "wideBodyWidthThresholdMm", value: wideBodyWidthThresholdMm, unit: .mm, provenance: .gameDefault),
        .init(name: "minCarWidthMm", value: minCarWidthMm, unit: .mm, provenance: .gameDefault),
        .init(name: "maxCarWidthMm", value: maxCarWidthMm, unit: .mm, provenance: .gameDefault),
        .init(name: "defaultCarGapMm", value: defaultCarGapMm, unit: .mm, provenance: .gameDefault),
        .init(name: "minCarGapMm", value: minCarGapMm, unit: .mm, provenance: .exactMath),
        .init(name: "maxCarGapMm", value: maxCarGapMm, unit: .mm, provenance: .gameDefault),
        .init(name: "windowBodyClearanceMm", value: windowBodyClearanceMm, unit: .mm, provenance: .gameDefault),
        .init(name: "defaultWindowEyeAcrossMm", value: defaultWindowEyeAcrossMm, unit: .mm, provenance: .exactMath),
        .init(name: "defaultWindowEyeHeightMm", value: defaultWindowEyeHeightMm, unit: .mm, provenance: .gameDefault),
        .init(name: "defaultWindowLookDownDecideg", value: defaultWindowLookDownDecideg, unit: .decideg, provenance: .gameDefault),
        .init(name: "seatInteriorHeightMm", value: seatInteriorHeightMm, unit: .mm, provenance: .gameDefault),
        .init(name: "seatWallInsetMm", value: seatWallInsetMm, unit: .mm, provenance: .gameDefault),
        .init(name: "endClearanceGuardMm", value: endClearanceGuardMm, unit: .mm, provenance: .gameDefault),
        .init(name: "commuterEndVestibuleMm", value: commuterEndVestibuleMm, unit: .mm, provenance: .gameDefault),
        .init(name: "commuterBayPitchMm", value: commuterBayPitchMm, unit: .mm, provenance: .gameDefault),
        .init(name: "commuterMinBaysPerSide", value: commuterMinBaysPerSide, unit: .count, provenance: .gameDefault),
        .init(name: "commuterMaxBaysPerSide", value: commuterMaxBaysPerSide, unit: .count, provenance: .gameDefault),
        .init(name: "regionalEndVestibuleMm", value: regionalEndVestibuleMm, unit: .mm, provenance: .gameDefault),
        .init(name: "regionalBayPitchMm", value: regionalBayPitchMm, unit: .mm, provenance: .gameDefault),
        .init(name: "regionalMinBaysPerSide", value: regionalMinBaysPerSide, unit: .count, provenance: .gameDefault),
        .init(name: "regionalMaxBaysPerSide", value: regionalMaxBaysPerSide, unit: .count, provenance: .gameDefault),
        .init(name: "expressEndVestibuleMm", value: expressEndVestibuleMm, unit: .mm, provenance: .gameDefault),
        .init(name: "expressBayPitchMm", value: expressBayPitchMm, unit: .mm, provenance: .gameDefault),
        .init(name: "expressMinBaysPerSide", value: expressMinBaysPerSide, unit: .count, provenance: .gameDefault),
        .init(name: "expressMaxBaysPerSide", value: expressMaxBaysPerSide, unit: .count, provenance: .gameDefault),
        .init(name: "maxOccupancyPermille", value: maxOccupancyPermille, unit: .permille, provenance: .gameDefault),
        .init(name: "minVacantSeatsPerSide", value: minVacantSeatsPerSide, unit: .count, provenance: .exactMath),
        .init(name: "oceanMinWaterSharePermille", value: oceanMinWaterSharePermille, unit: .permille, provenance: .gameDefault),
        .init(name: "oceanMaxOppositeWaterSharePermille", value: oceanMaxOppositeWaterSharePermille, unit: .permille, provenance: .gameDefault),
        .init(name: "oceanMinLeadPermille", value: oceanMinLeadPermille, unit: .permille, provenance: .gameDefault),
        .init(name: "sunsetMinElevationDecideg", value: sunsetMinElevationDecideg, unit: .decideg, provenance: .exactMath),
        .init(name: "sunsetMaxElevationDecideg", value: sunsetMaxElevationDecideg, unit: .decideg, provenance: .gameDefault),
        .init(name: "sunsetMinAbsBearingDecideg", value: sunsetMinAbsBearingDecideg, unit: .decideg, provenance: .gameDefault),
        .init(name: "sunsetMaxAbsBearingDecideg", value: sunsetMaxAbsBearingDecideg, unit: .decideg, provenance: .gameDefault),
        .init(name: "oceanBonusScore", value: oceanBonusScore, unit: .score, provenance: .gameDefault),
        .init(name: "sunsetBonusScore", value: sunsetBonusScore, unit: .score, provenance: .gameDefault),
        .init(name: "forwardFacingBonusScore", value: forwardFacingBonusScore, unit: .score, provenance: .gameDefault),
        .init(name: "sideFacingBonusScore", value: sideFacingBonusScore, unit: .score, provenance: .gameDefault),
        .init(name: "backwardFacingBonusScore", value: backwardFacingBonusScore, unit: .score, provenance: .exactMath),
        .init(name: "midCarMaxBonusScore", value: midCarMaxBonusScore, unit: .score, provenance: .gameDefault),
        .init(name: "midCarDecayStepScore", value: midCarDecayStepScore, unit: .score, provenance: .gameDefault),
        .init(name: "permilleScale", value: permilleScale, unit: .permille, provenance: .exactMath),
        .init(name: "mmPerMetre", value: mmPerMetre, unit: .mm, provenance: .exactMath),
        .init(name: "fixedUnitScale", value: fixedUnitScale, unit: .count, provenance: .exactMath),
        .init(name: "fullCircleDecideg", value: fullCircleDecideg, unit: .decideg, provenance: .exactMath),
        .init(name: "halfCircleDecideg", value: halfCircleDecideg, unit: .decideg, provenance: .exactMath),
        .init(name: "quarterCircleDecideg", value: quarterCircleDecideg, unit: .decideg, provenance: .exactMath),
        .init(name: "minValidSegmentLengthMm", value: minValidSegmentLengthMm, unit: .mm, provenance: .gameDefault),
        .init(name: "maxValidSegmentLengthMm", value: maxValidSegmentLengthMm, unit: .mm, provenance: .gameDefault),
        .init(name: "maxWorldCoordMm", value: maxWorldCoordMm, unit: .mm, provenance: .gameDefault),
    ]

    /// The constants still to be verified visually on a device.
    public static var pendingConstants: [Map3DSeatContractConstant] {
        constants.filter { $0.provenance == .gameDefault }
    }

    // MARK: The twelve situations

    public static let scenarios: [Map3DSeatScenario] = [
        .init(id: "S01", region: .taiwan, titleZh: "台北都會區通勤電聯車縱向長條窗位",
              titleEn: "Taipei metro 20 m longitudinal bench window bays",
              layout: .commuterLongitudinal, focus: .seatLayout, caseIDs: ["V01"]),
        .init(id: "S02", region: .taiwan, titleZh: "城際特急 2+2 與高速鐵路寬體 3+2 座椅推導",
              titleEn: "Intercity express 2+2 and wide-body high-speed 3+2 seat derivation",
              layout: .expressReserved, focus: .seatLayout, caseIDs: ["V02", "V03"]),
        .init(id: "S03", region: .japan, titleZh: "區域對坐車廂與無效編組邊界防禦",
              titleEn: "Regional transverse car and invalid consist boundary clamping",
              layout: .regionalTransverse, focus: .seatLayout, caseIDs: ["V04"]),
        .init(id: "S04", region: .hongKong, titleZh: "香港都會線尖峰滿載 90% 封頂與保底空位",
              titleEn: "Hong Kong metro peak crush-load 90% cap and guaranteed vacant seat",
              layout: .commuterLongitudinal, focus: .occupancy, caseIDs: ["V05", "V06"]),
        .init(id: "S05", region: .japan, titleZh: "日本 16 節高速列車跨站確定性占位",
              titleEn: "Japanese 16-car high-speed deterministic occupancy across stops",
              layout: .expressReserved, focus: .occupancy, caseIDs: ["V07"]),
        .init(id: "S06", region: .taiwan, titleZh: "區域對坐車廂折返順逆向推薦換位",
              titleEn: "Regional box-seat turnaround forward-facing recommendation",
              layout: .regionalTransverse, focus: .occupancy, caseIDs: ["V08"]),
        .init(id: "S07", region: .taiwan, titleZh: "南迴線太平洋靠海側與跨河橋雙側排除",
              titleEn: "South-Link Pacific ocean hint and dual-water bridge exclusion",
              layout: .expressReserved, focus: .scenicHint, caseIDs: ["V09", "V10"]),
        .init(id: "S08", region: .taiwan, titleZh: "西海岸傍晚靠海夕陽與折返車側映射",
              titleEn: "West-coast evening ocean-and-sunset side mapping on reversal",
              layout: .expressReserved, focus: .scenicHint, caseIDs: ["V11"]),
        .init(id: "S09", region: .japan, titleZh: "急彎逐節車廂姿態貼窗與終點折返翻轉",
              titleEn: "Curved per-car segment window tracking and terminus reversal",
              layout: .expressReserved, focus: .seatPose, caseIDs: ["V12", "V13"]),
        .init(id: "S10", region: .taiwan, titleZh: "非四軌直線退回與越界車廂座號夾緊",
              titleEn: "Straight-line fallback with out-of-range car and seat clamping",
              layout: .regionalTransverse, focus: .seatPose, caseIDs: ["V14"]),
        .init(id: "S11", region: .taiwan, titleZh: "隧道洞內保持與退化零長車廂段防禦",
              titleEn: "Tunnel bore retention and degenerate zero-length segment fallback",
              layout: .expressReserved, focus: .seatPose, caseIDs: ["V15"]),
        .init(id: "S12", region: .hongKong, titleZh: "都會高架坡道長條椅三維世界座標投影",
              titleEn: "Elevated-grade urban commuter bench 3D world projection",
              layout: .commuterLongitudinal, focus: .seatPose, caseIDs: ["V16"]),
    ]

    // MARK: The sixteen worked cases

    public static let cases: [Map3DPassengerWindowSeatCase] = [
        .init(
            id: "V01", scenarioID: "S01",
            input: .layout(.init(layout: .commuterLongitudinal, carCount: 6, carLengthMm: 20_000, carWidthMm: 2_900,
                                 carGapMm: 600, isReversed: false, seatsAlignedToTravel: false)),
            expectedLine: "V01 layout kind=commuterLongitudinal fmt=longitudinalBench cars=6 len=20000 wid=2900 gap=600 bays=4 seats=8 total=48 cols=L/R trainLen=123000 across=1590 seatLat=1030 clamped=false"
        ),
        .init(
            id: "V02", scenarioID: "S02",
            input: .layout(.init(layout: .expressReserved, carCount: 12, carLengthMm: 20_000, carWidthMm: 2_900,
                                 carGapMm: 600, isReversed: false, seatsAlignedToTravel: true)),
            expectedLine: "V02 layout kind=expressReserved fmt=reserved2x2 cars=12 len=20000 wid=2900 gap=600 bays=14 seats=28 total=336 cols=A/D trainLen=246600 across=1590 seatLat=1030 clamped=false"
        ),
        .init(
            id: "V03", scenarioID: "S02",
            input: .layout(.init(layout: .expressReserved, carCount: 12, carLengthMm: 25_000, carWidthMm: 3_380,
                                 carGapMm: 600, isReversed: false, seatsAlignedToTravel: true)),
            expectedLine: "V03 layout kind=expressReserved fmt=reserved3x2 cars=12 len=25000 wid=3380 gap=600 bays=16 seats=32 total=384 cols=A/E trainLen=306600 across=1830 seatLat=1270 clamped=false"
        ),
        .init(
            id: "V04", scenarioID: "S03",
            input: .layout(.init(layout: .regionalTransverse, carCount: 0, carLengthMm: 3_000, carWidthMm: 1_500,
                                 carGapMm: -400, isReversed: false, seatsAlignedToTravel: false)),
            expectedLine: "V04 layout kind=regionalTransverse fmt=transverse2x2 cars=1 len=8000 wid=2200 gap=0 bays=4 seats=8 total=8 cols=A/D trainLen=8000 across=1240 seatLat=680 clamped=true"
        ),
        .init(
            id: "V05", scenarioID: "S04",
            input: .occupancy(.init(trainSeed: 2_064, stopSequenceIndex: 3, layout: .commuterLongitudinal,
                                    carCount: 8, carIndex: 2, carLengthMm: 20_000, carWidthMm: 2_900,
                                    loadPermille: 1_000, isReversed: false, seatsAlignedToTravel: false)),
            expectedLine: "V05 occupancy car=2 travelCar=2 bays=4 effLoad=900 occ=3,3 vac=1,1 mask=e,e rec=L1"
        ),
        .init(
            id: "V06", scenarioID: "S04",
            input: .occupancy(.init(trainSeed: 2_064, stopSequenceIndex: 3, layout: .commuterLongitudinal,
                                    carCount: 8, carIndex: 2, carLengthMm: 20_000, carWidthMm: 2_900,
                                    loadPermille: 0, isReversed: false, seatsAlignedToTravel: false)),
            expectedLine: "V06 occupancy car=2 travelCar=2 bays=4 effLoad=0 occ=0,0 vac=4,4 mask=0,0 rec=L2"
        ),
        .init(
            id: "V07", scenarioID: "S05",
            input: .occupancy(.init(trainSeed: 700_016, stopSequenceIndex: 5, layout: .expressReserved,
                                    carCount: 16, carIndex: 15, carLengthMm: 25_000, carWidthMm: 3_380,
                                    loadPermille: 950, isReversed: false, seatsAlignedToTravel: true)),
            expectedLine: "V07 occupancy car=15 travelCar=15 bays=16 effLoad=900 occ=14,14 vac=2,2 mask=b7ff,fff3 rec=12A"
        ),
        .init(
            id: "V08", scenarioID: "S06",
            input: .occupancy(.init(trainSeed: 80_223, stopSequenceIndex: 2, layout: .regionalTransverse,
                                    carCount: 4, carIndex: 1, carLengthMm: 20_000, carWidthMm: 2_900,
                                    loadPermille: 650, isReversed: true, seatsAlignedToTravel: false)),
            expectedLine: "V08 occupancy car=1 travelCar=2 bays=10 effLoad=650 occ=6,6 vac=4,4 mask=bd,3d1 rec=6D"
        ),
        .init(
            id: "V09", scenarioID: "S07",
            input: .scenic(.init(leftWaterSharePermille: 820, rightWaterSharePermille: 120,
                                 sunElevationDecideg: nil, sunRelativeBearingDecideg: nil, isReversed: false)),
            expectedLine: "V09 scenic travel=ocean,none car=ocean,none rev=false"
        ),
        .init(
            id: "V10", scenarioID: "S07",
            input: .scenic(.init(leftWaterSharePermille: 750, rightWaterSharePermille: 650,
                                 sunElevationDecideg: 250, sunRelativeBearingDecideg: 900, isReversed: false)),
            expectedLine: "V10 scenic travel=none,none car=none,none rev=false"
        ),
        .init(
            id: "V11", scenarioID: "S08",
            input: .scenic(.init(leftWaterSharePermille: 100, rightWaterSharePermille: 800,
                                 sunElevationDecideg: 90, sunRelativeBearingDecideg: 850, isReversed: true)),
            expectedLine: "V11 scenic travel=none,oceanAndSunset car=oceanAndSunset,none rev=true"
        ),
        .init(
            id: "V12", scenarioID: "S09",
            input: .pose(.init(
                trainSeed: 30_001, stopSequenceIndex: 1, carCount: 4, layout: .expressReserved,
                carLengthMm: 20_000, carWidthMm: 2_900, carGapMm: 600, loadPermille: 500,
                isReversed: false, seatsAlignedToTravel: true,
                leftWaterSharePermille: 760, rightWaterSharePermille: 120,
                sunElevationDecideg: 120, sunRelativeBearingDecideg: -900,
                selection: .init(carIndex: 3, bayIndex: 0, side: .left),
                carSegments: [
                    .init(frontXMm: 0, frontYMm: 0, frontZMm: -10_000, backXMm: 0, backYMm: 0, backZMm: 10_000, inTunnel: false),
                    .init(frontXMm: 0, frontYMm: 0, frontZMm: 10_600, backXMm: -10_000, backYMm: 0, backZMm: 27_920, inTunnel: false),
                    .init(frontXMm: -10_300, frontYMm: 0, frontZMm: 28_440, backXMm: -27_620, backYMm: 0, backZMm: 38_440, inTunnel: false),
                    .init(frontXMm: -28_220, frontYMm: 0, frontZMm: 38_440, backXMm: -48_220, backYMm: 0, backZMm: 38_440, inTunnel: false),
                ],
                fallbackTrainMiddleMm: .init(xMm: 0, yMm: 0, zMm: 0), fallbackHeadingDecideg: 0, fallbackInTunnel: false
            )),
            expectedLine: "V12 pose sel=3:0:left travelCar=3 winSide=left code=1A face=forwardFacing hint=oceanAndSunset occ=true fb=1:left rec=8A src=carSegment tun=false aheadTrain=-24075 aheadCar=6825 across=1590 eyeH=2000 lookDown=20 carHdg=900 lookHdg=0 locSeat=6825,1030,1550 wSeat=-31395,1550,37410 wEye=-31395,2000,36850 clamped=false"
        ),
        .init(
            id: "V13", scenarioID: "S09",
            input: .pose(.init(
                trainSeed: 30_001, stopSequenceIndex: 2, carCount: 4, layout: .expressReserved,
                carLengthMm: 20_000, carWidthMm: 2_900, carGapMm: 600, loadPermille: 500,
                isReversed: true, seatsAlignedToTravel: false,
                leftWaterSharePermille: 120, rightWaterSharePermille: 760,
                sunElevationDecideg: 120, sunRelativeBearingDecideg: 900,
                selection: .init(carIndex: 0, bayIndex: 0, side: .left),
                carSegments: [
                    .init(frontXMm: 0, frontYMm: 0, frontZMm: -10_000, backXMm: 0, backYMm: 0, backZMm: 10_000, inTunnel: false),
                    .init(frontXMm: 0, frontYMm: 0, frontZMm: 10_600, backXMm: -10_000, backYMm: 0, backZMm: 27_920, inTunnel: false),
                    .init(frontXMm: -10_300, frontYMm: 0, frontZMm: 28_440, backXMm: -27_620, backYMm: 0, backZMm: 38_440, inTunnel: false),
                    .init(frontXMm: -28_220, frontYMm: 0, frontZMm: 38_440, backXMm: -48_220, backYMm: 0, backZMm: 38_440, inTunnel: false),
                ],
                fallbackTrainMiddleMm: .init(xMm: 0, yMm: 0, zMm: 0), fallbackHeadingDecideg: 0, fallbackInTunnel: false
            )),
            expectedLine: "V13 pose sel=0:0:left travelCar=3 winSide=right code=1A face=backwardFacing hint=oceanAndSunset occ=true fb=1:left rec=7A src=carSegment tun=false aheadTrain=-37725 aheadCar=-6825 across=1590 eyeH=2000 lookDown=20 carHdg=900 lookHdg=1800 locSeat=6825,1030,1550 wSeat=-45045,1550,39470 wEye=-45045,2000,40030 clamped=false"
        ),
        .init(
            id: "V14", scenarioID: "S10",
            input: .pose(.init(
                trainSeed: 5_008, stopSequenceIndex: 0, carCount: 4, layout: .regionalTransverse,
                carLengthMm: 20_000, carWidthMm: 2_900, carGapMm: 600, loadPermille: 400,
                isReversed: false, seatsAlignedToTravel: false,
                leftWaterSharePermille: 0, rightWaterSharePermille: 0,
                sunElevationDecideg: nil, sunRelativeBearingDecideg: nil,
                selection: .init(carIndex: 99, bayIndex: -5, side: .right),
                carSegments: [],
                fallbackTrainMiddleMm: .init(xMm: 100_000, yMm: 5_000, zMm: -200_000),
                fallbackHeadingDecideg: 1_350, fallbackInTunnel: false
            )),
            expectedLine: "V14 pose sel=3:0:right travelCar=3 winSide=right code=1D face=forwardFacing hint=none occ=true fb=1:right rec=5A src=trainMiddleFallback tun=false aheadTrain=-24150 aheadCar=6750 across=1590 eyeH=2000 lookDown=20 carHdg=1350 lookHdg=2250 locSeat=6750,-1030,1550 wSeat=82196,6550,-216348 wEye=81800,7000,-215952 clamped=true"
        ),
        .init(
            id: "V15", scenarioID: "S11",
            input: .pose(.init(
                trainSeed: 9_999, stopSequenceIndex: 4, carCount: 2, layout: .expressReserved,
                carLengthMm: 20_000, carWidthMm: 2_900, carGapMm: 600, loadPermille: 1_000,
                isReversed: false, seatsAlignedToTravel: true,
                leftWaterSharePermille: 0, rightWaterSharePermille: 0,
                sunElevationDecideg: nil, sunRelativeBearingDecideg: nil,
                selection: .init(carIndex: 0, bayIndex: 6, side: .left),
                carSegments: [
                    .init(frontXMm: 50_000, frontYMm: 0, frontZMm: 50_000, backXMm: 50_000, backYMm: 0, backZMm: 50_000, inTunnel: false),
                    .init(frontXMm: 50_000, frontYMm: 0, frontZMm: 50_600, backXMm: 50_000, backYMm: 0, backZMm: 70_600, inTunnel: true),
                ],
                fallbackTrainMiddleMm: .init(xMm: 50_000, yMm: 0, zMm: 60_000),
                fallbackHeadingDecideg: 0, fallbackInTunnel: true
            )),
            expectedLine: "V15 pose sel=0:6:left travelCar=0 winSide=left code=7A face=forwardFacing hint=none occ=true fb=10:left rec=11A src=trainMiddleFallback tun=true aheadTrain=10825 aheadCar=525 across=1590 eyeH=2000 lookDown=20 carHdg=0 lookHdg=2700 locSeat=525,1030,1550 wSeat=48970,1550,49175 wEye=48410,2000,49175 clamped=false"
        ),
        .init(
            id: "V16", scenarioID: "S12",
            input: .pose(.init(
                trainSeed: 852_001, stopSequenceIndex: 7, carCount: 1, layout: .commuterLongitudinal,
                carLengthMm: 20_000, carWidthMm: 2_900, carGapMm: 600, loadPermille: 750,
                isReversed: false, seatsAlignedToTravel: false,
                leftWaterSharePermille: 700, rightWaterSharePermille: 200,
                sunElevationDecideg: 150, sunRelativeBearingDecideg: -1_050,
                selection: .init(carIndex: 0, bayIndex: 1, side: .left),
                carSegments: [
                    .init(frontXMm: 20_000, frontYMm: 12_600, frontZMm: 0, backXMm: 0, backYMm: 12_000, backZMm: 0, inTunnel: false),
                ],
                fallbackTrainMiddleMm: .init(xMm: 0, yMm: 0, zMm: 0), fallbackHeadingDecideg: 0, fallbackInTunnel: false
            )),
            expectedLine: "V16 pose sel=0:1:left travelCar=0 winSide=left code=L2 face=sideFacing hint=oceanAndSunset occ=false fb=1:left rec=L2 src=carSegment tun=false aheadTrain=2000 aheadCar=2000 across=1590 eyeH=2000 lookDown=20 carHdg=900 lookHdg=0 locSeat=2000,1030,1550 wSeat=11999,13909,-1030 wEye=11999,14359,-1590 clamped=false"
        ),
    ]

    /// What is wrong with the registry; empty when every invariant holds.
    public static func problems() -> [String] {
        var found: [String] = []
        if defaultWindowEyeAcrossMm != defaultCarWidthMm / 2 + windowBodyClearanceMm {
            found.append("defaultWindowEyeAcrossMm is not defaultCarWidthMm / 2 + windowBodyClearanceMm")
        }
        if halfCircleDecideg * 2 != fullCircleDecideg || quarterCircleDecideg * 4 != fullCircleDecideg {
            found.append("the circle constants do not agree")
        }
        if !(minCarCount == 1 && minCarCount < maxCarCount) {
            found.append("car count bounds are not 1 ..< maxCarCount")
        }
        if !(minCarLengthMm < defaultCarLengthMm && defaultCarLengthMm < highSpeedCarLengthMm && highSpeedCarLengthMm <= maxCarLengthMm) {
            found.append("car length bounds out of order")
        }
        if !(minCarWidthMm < defaultCarWidthMm && defaultCarWidthMm < wideBodyWidthThresholdMm && wideBodyWidthThresholdMm < maxCarWidthMm) {
            found.append("car width bounds out of order")
        }
        if !(minCarGapMm == 0 && minCarGapMm <= defaultCarGapMm && defaultCarGapMm <= maxCarGapMm) {
            found.append("car gap bounds out of order")
        }
        if !(maxOccupancyPermille > 0 && maxOccupancyPermille < permilleScale && minVacantSeatsPerSide >= 1) {
            found.append("occupancy cap or vacancy floor invalid")
        }
        if oceanMinWaterSharePermille - oceanMaxOppositeWaterSharePermille < oceanMinLeadPermille {
            found.append("ocean water share thresholds do not enforce lead margin")
        }
        if !(sunsetMinElevationDecideg < sunsetMaxElevationDecideg &&
             sunsetMinAbsBearingDecideg < sunsetMaxAbsBearingDecideg &&
             sunsetMaxAbsBearingDecideg < halfCircleDecideg) {
            found.append("sunset angle bounds out of order")
        }
        if !(minValidSegmentLengthMm > 0 && minValidSegmentLengthMm < maxValidSegmentLengthMm && maxValidSegmentLengthMm < maxWorldCoordMm) {
            found.append("segment length bounds out of order")
        }
        if sinMillionths.count != 91 || sinMillionths.first != 0 || sinMillionths.last != fixedUnitScale {
            found.append("sinMillionths table malformed")
        }
        if tanMillionths.count != 46 || tanMillionths.first != 0 || tanMillionths.last != fixedUnitScale {
            found.append("tanMillionths table malformed")
        }
        for layout in Map3DPassengerSeatLayout.allCases {
            if !(minBaysPerSide(for: layout) >= 2 && minBaysPerSide(for: layout) <= maxBaysPerSide(for: layout)) {
                found.append("\(layout.rawValue) bay bounds invalid")
            }
            if bayPitchMm(for: layout) <= 0 || endVestibuleMm(for: layout) <= 0 {
                found.append("\(layout.rawValue) pitch or vestibule non-positive")
            }
        }
        var names = Set<String>()
        for constant in constants where !names.insert(constant.name).inserted {
            found.append("constant \(constant.name) listed twice")
        }
        if scenarios.count != 12 { found.append("\(scenarios.count) scenarios, not 12") }
        if cases.count != 16 { found.append("\(cases.count) cases, not 16") }
        if Set(scenarios.map(\.id)).count != scenarios.count { found.append("duplicate scenario id") }
        if Set(cases.map(\.id)).count != cases.count { found.append("duplicate case id") }
        if Set(scenarios.map(\.region)) != Set(Map3DSeatScenarioRegion.allCases) { found.append("a region has no scenario") }
        if Set(scenarios.map(\.focus)) != Set(Map3DSeatCaseFocus.allCases) { found.append("a focus has no scenario") }
        if Set(scenarios.map(\.layout)) != Set(Map3DPassengerSeatLayout.allCases) { found.append("a layout has no scenario") }
        for (index, item) in cases.enumerated() {
            let id = String(format: "V%02d", index + 1)
            if item.id != id { found.append("case \(index + 1) is \(item.id), not \(id)") }
            if !item.expectedLine.hasPrefix(item.id + " ") { found.append("\(item.id) line does not start with its id") }
            guard let scenario = scenarios.first(where: { $0.id == item.scenarioID }) else {
                found.append("\(item.id) names unknown scenario \(item.scenarioID)")
                continue
            }
            if !scenario.caseIDs.contains(item.id) { found.append("\(scenario.id) does not list \(item.id)") }
            if scenario.focus != item.input.focus { found.append("\(item.id) runs another rule than \(scenario.id)") }
        }
        for scenario in scenarios {
            if scenario.caseIDs.isEmpty { found.append("\(scenario.id) has no case") }
            for caseID in scenario.caseIDs where !cases.contains(where: { $0.id == caseID && $0.scenarioID == scenario.id }) {
                found.append("\(scenario.id) lists \(caseID), which is not its case")
            }
        }
        return found
    }
}
