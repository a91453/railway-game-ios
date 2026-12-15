import Foundation

// Decision 1514: the 3D map camera's follow path, its clearance envelope
// over terrain, water and viaducts, its tunnel-portal transition, its
// boom pullback in dense city blocks and its integer damping with a yaw
// rate limit (MAP3D-CAMERA-FOLLOW-CLIPPING-GUARD-SPEC).
//
// Only values: the constants, the twelve camera situations of Taiwan,
// Japan and Hong Kong, and the sixteen worked cases with their exact
// output lines. The arithmetic is in `Map3DCameraFollowClippingEngine`.
// Every quantity is an integer: lengths and heights in millimetres (`Mm`),
// angles in tenths of a degree (`Decideg`, a heading in `0 ..< 3_600`, a
// pitch the angle below the horizon in `0 ... 900`), times in milliseconds
// (`Ms`) and ratios in thousandths (`Permille`). Nothing here is drawn yet;
// `Map3DCamera` and `Map3DFollow` are not changed.

/// The three ways the 3D camera can be held.
public enum Map3DCameraFollowMode: String, CaseIterable, Sendable, Equatable, Codable {
    /// Free zoom and turn around a point on the map.
    case freeOrbit
    /// Behind and above a train, turning with it.
    case trainFollow
    /// High over the cab, looking ahead down the line.
    case cabOverlook
}

/// Where a number comes from.
public enum Map3DCameraClipProvenance: String, CaseIterable, Sendable, Equatable, Codable {
    /// Follows from the other numbers or from geometry; not to be tuned.
    case exactMath
    /// The project's own starting value, to be tuned on a device.
    case gameDefault
}

/// The unit a constant is counted in.
public enum Map3DCameraClipUnit: String, CaseIterable, Sendable, Equatable, Codable {
    case mm
    case decideg
    case decidegPerSecond
    case ms
    case permille
}

/// One named constant of the contract.
public struct Map3DCameraClipConstant: Sendable, Equatable, Codable {
    public let name: String
    public let value: Int
    public let unit: Map3DCameraClipUnit
    public let provenance: Map3DCameraClipProvenance

    public init(name: String, value: Int, unit: Map3DCameraClipUnit, provenance: Map3DCameraClipProvenance) {
        self.name = name
        self.value = value
        self.unit = unit
        self.provenance = provenance
    }
}

/// What a situation exercises.
public enum Map3DCameraClipFocus: String, CaseIterable, Sendable, Equatable, Codable {
    case groundClearance
    case tunnelPortal
    case boomPullback
    case damping
}

/// The region a situation is set in.
public enum Map3DCameraClipRegion: String, CaseIterable, Sendable, Equatable, Codable {
    case taiwan
    case japan
    case hongKong
}

/// One real-world camera situation and the worked cases that pin it.
public struct Map3DCameraClipScenario: Sendable, Equatable, Codable {
    public let id: String
    public let region: Map3DCameraClipRegion
    public let titleZh: String
    public let titleEn: String
    public let mode: Map3DCameraFollowMode
    public let focus: Map3DCameraClipFocus
    public let caseIDs: [String]

    public init(id: String, region: Map3DCameraClipRegion, titleZh: String, titleEn: String,
                mode: Map3DCameraFollowMode, focus: Map3DCameraClipFocus, caseIDs: [String]) {
        self.id = id
        self.region = region
        self.titleZh = titleZh
        self.titleEn = titleEn
        self.mode = mode
        self.focus = focus
        self.caseIDs = caseIDs
    }
}

/// Rule 1's input: the eye's wanted height and the surfaces around it.
public struct Map3DCameraGroundInput: Sendable, Equatable, Codable {
    public let mode: Map3DCameraFollowMode
    /// The height the eye would take before the envelope.
    public let desiredAltitudeMm: Int
    /// The ground under the eye.
    public let terrainHeightMm: Int
    /// The water surface under the eye; `nil` on land.
    public let waterSurfaceMm: Int?
    /// The top of a viaduct deck under the eye; `nil` when there is none.
    public let viaductDeckMm: Int?
    /// The underside of a deck over the eye; `nil` when the sky is open.
    public let overheadDeckBottomMm: Int?
    /// The top of that deck; `nil` takes the underside (a thin deck).
    public let overheadDeckTopMm: Int?

    public init(mode: Map3DCameraFollowMode, desiredAltitudeMm: Int, terrainHeightMm: Int, waterSurfaceMm: Int?,
                viaductDeckMm: Int?, overheadDeckBottomMm: Int?, overheadDeckTopMm: Int?) {
        self.mode = mode
        self.desiredAltitudeMm = desiredAltitudeMm
        self.terrainHeightMm = terrainHeightMm
        self.waterSurfaceMm = waterSurfaceMm
        self.viaductDeckMm = viaductDeckMm
        self.overheadDeckBottomMm = overheadDeckBottomMm
        self.overheadDeckTopMm = overheadDeckTopMm
    }
}

/// Rule 2's input: the train's nose against the nearest tunnel portal.
public struct Map3DCameraTunnelInput: Sendable, Equatable, Codable {
    /// From the nose to the portal: positive outside (before it or past
    /// it), negative how deep inside.
    public let distanceToPortalMm: Int
    public let isInsideTunnel: Bool
    /// Whether the portal is ahead of the nose (an entrance) rather than
    /// behind it (the exit just left). A positive distance alone cannot
    /// tell the two apart.
    public let portalAhead: Bool
    public let trackHeightMm: Int
    /// The highest ground over the tunnel near the nose; `nil` with no data.
    public let ridgeHeightMm: Int?
    /// The follow view's own pitch, below the horizon.
    public let basePitchDecideg: Int

    public init(distanceToPortalMm: Int, isInsideTunnel: Bool, portalAhead: Bool, trackHeightMm: Int,
                ridgeHeightMm: Int?, basePitchDecideg: Int) {
        self.distanceToPortalMm = distanceToPortalMm
        self.isInsideTunnel = isInsideTunnel
        self.portalAhead = portalAhead
        self.trackHeightMm = trackHeightMm
        self.ridgeHeightMm = ridgeHeightMm
        self.basePitchDecideg = basePitchDecideg
    }
}

/// Rule 3's input: the boom from the target to the eye and what blocks it.
public struct Map3DCameraBoomInput: Sendable, Equatable, Codable {
    public let desiredBoomMm: Int
    /// The nearest building along the line of sight from the target;
    /// `nil` when nothing blocks it.
    public let nearestObstacleMm: Int?
    public let basePitchDecideg: Int

    public init(desiredBoomMm: Int, nearestObstacleMm: Int?, basePitchDecideg: Int) {
        self.desiredBoomMm = desiredBoomMm
        self.nearestObstacleMm = nearestObstacleMm
        self.basePitchDecideg = basePitchDecideg
    }
}

/// Rule 4's input: one frame of the smoothed look-at point and heading.
public struct Map3DCameraDampingInput: Sendable, Equatable, Codable {
    public let mode: Map3DCameraFollowMode
    /// The frame's step; held to `minDtMs ... maxDtMs`.
    public let dtMs: Int
    public let focusXMm: Int
    public let focusYMm: Int
    public let focusZMm: Int
    public let yawDecideg: Int
    public let targetXMm: Int
    public let targetYMm: Int
    public let targetZMm: Int
    public let targetYawDecideg: Int

    public init(mode: Map3DCameraFollowMode, dtMs: Int, focusXMm: Int, focusYMm: Int, focusZMm: Int, yawDecideg: Int,
                targetXMm: Int, targetYMm: Int, targetZMm: Int, targetYawDecideg: Int) {
        self.mode = mode
        self.dtMs = dtMs
        self.focusXMm = focusXMm
        self.focusYMm = focusYMm
        self.focusZMm = focusZMm
        self.yawDecideg = yawDecideg
        self.targetXMm = targetXMm
        self.targetYMm = targetYMm
        self.targetZMm = targetZMm
        self.targetYawDecideg = targetYawDecideg
    }
}

/// A worked case's input: which rule it runs, with what.
public enum Map3DCameraClipCaseInput: Sendable, Equatable, Codable {
    case ground(Map3DCameraGroundInput)
    case tunnel(Map3DCameraTunnelInput)
    case boom(Map3DCameraBoomInput)
    case damping(Map3DCameraDampingInput)

    public var focus: Map3DCameraClipFocus {
        switch self {
        case .ground: .groundClearance
        case .tunnel: .tunnelPortal
        case .boom: .boomPullback
        case .damping: .damping
        }
    }
}

/// One worked case and its exact output line.
public struct Map3DCameraClipCase: Sendable, Equatable, Codable {
    public let id: String
    public let scenarioID: String
    public let input: Map3DCameraClipCaseInput
    public let expectedLine: String

    public init(id: String, scenarioID: String, input: Map3DCameraClipCaseInput, expectedLine: String) {
        self.id = id
        self.scenarioID = scenarioID
        self.input = input
        self.expectedLine = expectedLine
    }
}

/// Decision 1514's registry: the constants, the twelve situations and the
/// sixteen worked cases.
public enum Map3DCameraFollowClippingRegistry {
    // MARK: Rule 1, the clearance envelope

    /// The eye's least height over the highest surface under it.
    public static let minGroundClearanceMm = 2_500
    /// The near-plane guard sphere around the eye.
    public static let nearClipGuardRadiusMm = 800
    /// `minGroundClearanceMm + nearClipGuardRadiusMm`.
    public static let surfaceFloorOffsetMm = 3_300
    /// The least room between the eye's guard sphere and a deck overhead.
    public static let overheadClearanceMm = 1_800
    /// `surfaceFloorOffsetMm + overheadClearanceMm`: a gap under a deck
    /// lower than this cannot hold the eye, which then leaves over the deck.
    public static let minSandwichGapMm = 5_100

    // MARK: Rule 2, the tunnel portal

    /// Before an entrance the boom shortens and the view tips down over
    /// this run.
    public static let approachWindowMm = 45_000
    /// After the exit the boom lengthens back over this run.
    public static let exitWindowMm = 35_000
    /// Inside, the eye stays this far over the ridge (or the track).
    public static let tunnelOverlookClearanceMm = 12_000
    /// The boom at the portal and inside, as a share of the follow boom.
    public static let tunnelBoomFloorPermille = 450
    /// The most the pitch tips down at the portal, over the follow pitch.
    public static let tunnelPitchBoostDecideg = 200
    /// Inside, the view looks down at least this steeply.
    public static let tunnelOverlookPitchDecideg = 750

    // MARK: Rule 3, the boom pullback

    public static let buildingMarginMm = 1_500
    public static let minSafeBoomMm = 6_000
    /// A street canyon too narrow for `minSafeBoomMm` looks down at least
    /// this steeply, over the roofs.
    public static let canyonOverridePitchDecideg = 420
    /// The follow booms the situations use: `minFollowBoomMm ..< maxFollowBoomMm`.
    public static let minFollowBoomMm = 18_000
    public static let maxFollowBoomMm = 120_000

    // MARK: Rule 4, damping and the yaw rate limit

    public static let minDtMs = 1
    public static let maxDtMs = 100
    public static let freeOrbitDampingGainPermille = 6_000
    public static let trainFollowDampingGainPermille = 4_000
    public static let cabOverlookDampingGainPermille = 8_000
    /// The gain of a glide to a train some way off.
    public static let glideDampingGainPermille = 2_500
    public static let maxYawRateDecidegPerSec = 900
    /// A jump of the target past this glides rather than damps.
    public static let snapTeleportThresholdMm = 500_000
    /// A jump past this cuts through black rather than glides.
    public static let cutWithFadeThresholdMm = 5_000_000
    public static let cutFadeDurationMs = 400

    // MARK: Units

    public static let permilleScale = 1_000
    public static let msPerSecond = 1_000
    public static let fullCircleDecideg = 3_600
    public static let halfCircleDecideg = 1_800
    public static let straightDownPitchDecideg = 900

    /// The damping gain of each mode.
    public static func dampingGainPermille(for mode: Map3DCameraFollowMode) -> Int {
        switch mode {
        case .freeOrbit: freeOrbitDampingGainPermille
        case .trainFollow: trainFollowDampingGainPermille
        case .cabOverlook: cabOverlookDampingGainPermille
        }
    }

    /// Every constant, its unit and where it comes from.
    public static let constants: [Map3DCameraClipConstant] = [
        .init(name: "minGroundClearanceMm", value: minGroundClearanceMm, unit: .mm, provenance: .gameDefault),
        .init(name: "nearClipGuardRadiusMm", value: nearClipGuardRadiusMm, unit: .mm, provenance: .gameDefault),
        .init(name: "surfaceFloorOffsetMm", value: surfaceFloorOffsetMm, unit: .mm, provenance: .exactMath),
        .init(name: "overheadClearanceMm", value: overheadClearanceMm, unit: .mm, provenance: .gameDefault),
        .init(name: "minSandwichGapMm", value: minSandwichGapMm, unit: .mm, provenance: .exactMath),
        .init(name: "approachWindowMm", value: approachWindowMm, unit: .mm, provenance: .gameDefault),
        .init(name: "exitWindowMm", value: exitWindowMm, unit: .mm, provenance: .gameDefault),
        .init(name: "tunnelOverlookClearanceMm", value: tunnelOverlookClearanceMm, unit: .mm, provenance: .gameDefault),
        .init(name: "tunnelBoomFloorPermille", value: tunnelBoomFloorPermille, unit: .permille, provenance: .gameDefault),
        .init(name: "tunnelPitchBoostDecideg", value: tunnelPitchBoostDecideg, unit: .decideg, provenance: .gameDefault),
        .init(name: "tunnelOverlookPitchDecideg", value: tunnelOverlookPitchDecideg, unit: .decideg, provenance: .gameDefault),
        .init(name: "buildingMarginMm", value: buildingMarginMm, unit: .mm, provenance: .gameDefault),
        .init(name: "minSafeBoomMm", value: minSafeBoomMm, unit: .mm, provenance: .gameDefault),
        .init(name: "canyonOverridePitchDecideg", value: canyonOverridePitchDecideg, unit: .decideg, provenance: .gameDefault),
        .init(name: "minFollowBoomMm", value: minFollowBoomMm, unit: .mm, provenance: .gameDefault),
        .init(name: "maxFollowBoomMm", value: maxFollowBoomMm, unit: .mm, provenance: .gameDefault),
        .init(name: "minDtMs", value: minDtMs, unit: .ms, provenance: .exactMath),
        .init(name: "maxDtMs", value: maxDtMs, unit: .ms, provenance: .gameDefault),
        .init(name: "freeOrbitDampingGainPermille", value: freeOrbitDampingGainPermille, unit: .permille, provenance: .gameDefault),
        .init(name: "trainFollowDampingGainPermille", value: trainFollowDampingGainPermille, unit: .permille, provenance: .gameDefault),
        .init(name: "cabOverlookDampingGainPermille", value: cabOverlookDampingGainPermille, unit: .permille, provenance: .gameDefault),
        .init(name: "glideDampingGainPermille", value: glideDampingGainPermille, unit: .permille, provenance: .gameDefault),
        .init(name: "maxYawRateDecidegPerSec", value: maxYawRateDecidegPerSec, unit: .decidegPerSecond, provenance: .gameDefault),
        .init(name: "snapTeleportThresholdMm", value: snapTeleportThresholdMm, unit: .mm, provenance: .gameDefault),
        .init(name: "cutWithFadeThresholdMm", value: cutWithFadeThresholdMm, unit: .mm, provenance: .gameDefault),
        .init(name: "cutFadeDurationMs", value: cutFadeDurationMs, unit: .ms, provenance: .gameDefault),
        .init(name: "permilleScale", value: permilleScale, unit: .permille, provenance: .exactMath),
        .init(name: "msPerSecond", value: msPerSecond, unit: .ms, provenance: .exactMath),
        .init(name: "fullCircleDecideg", value: fullCircleDecideg, unit: .decideg, provenance: .exactMath),
        .init(name: "halfCircleDecideg", value: halfCircleDecideg, unit: .decideg, provenance: .exactMath),
        .init(name: "straightDownPitchDecideg", value: straightDownPitchDecideg, unit: .decideg, provenance: .exactMath),
    ]

    /// The constants still to be tuned by hand on a device.
    public static var pendingConstants: [Map3DCameraClipConstant] {
        constants.filter { $0.provenance == .gameDefault }
    }

    // MARK: The twelve situations

    public static let scenarios: [Map3DCameraClipScenario] = [
        .init(id: "S01", region: .taiwan, titleZh: "淡水河高架下夾層逃逸", titleEn: "Escaping the gap under a Tamsui River viaduct",
              mode: .trainFollow, focus: .groundClearance, caseIDs: ["V01", "V02"]),
        .init(id: "S02", region: .taiwan, titleZh: "北迴線山岳隧道進洞前縮臂", titleEn: "Shortening the boom before a North-Link mountain tunnel",
              mode: .trainFollow, focus: .tunnelPortal, caseIDs: ["V06", "V07"]),
        .init(id: "S03", region: .taiwan, titleZh: "花東線隧道洞內山脊俯視", titleEn: "Looking down from over the ridge inside a Hualien–Taitung line tunnel",
              mode: .trainFollow, focus: .tunnelPortal, caseIDs: ["V08"]),
        .init(id: "S04", region: .taiwan, titleZh: "北迴線出洞平滑釋放", titleEn: "Letting the boom out after a North-Link tunnel exit",
              mode: .trainFollow, focus: .tunnelPortal, caseIDs: ["V09"]),
        .init(id: "S05", region: .japan, titleZh: "東京丸之內超高密大樓峽谷縮臂", titleEn: "Boom pullback in the Marunouchi tower canyon, Tokyo",
              mode: .trainFollow, focus: .boomPullback, caseIDs: ["V12"]),
        .init(id: "S06", region: .japan, titleZh: "新宿急彎道岔限速防甩尾", titleEn: "Yaw rate limit through the Shinjuku sharp-curve turnouts",
              mode: .trainFollow, focus: .damping, caseIDs: ["V13"]),
        .init(id: "S07", region: .japan, titleZh: "關西新幹線高架高速跟車", titleEn: "Following on the Kansai Shinkansen viaduct",
              mode: .trainFollow, focus: .groundClearance, caseIDs: ["V03", "V05"]),
        .init(id: "S08", region: .hongKong, titleZh: "香港維港海岸水面淨空", titleEn: "Water clearance on the Victoria Harbour shore",
              mode: .freeOrbit, focus: .groundClearance, caseIDs: ["V04"]),
        .init(id: "S09", region: .japan, titleZh: "折返終點 180° 換端防暈眩", titleEn: "A 180° reversal at a terminus without a whip",
              mode: .cabOverlook, focus: .damping, caseIDs: ["V14"]),
        .init(id: "S10", region: .taiwan, titleZh: "同城滑行換車與跨城遠距切車", titleEn: "Gliding to a train nearby, cutting to one in another city",
              mode: .trainFollow, focus: .damping, caseIDs: ["V15", "V16"]),
        .init(id: "S11", region: .japan, titleZh: "大阪梅田高樓街區一般縮臂", titleEn: "An ordinary boom pullback among the Umeda towers, Osaka",
              mode: .trainFollow, focus: .boomPullback, caseIDs: ["V11"]),
        .init(id: "S12", region: .taiwan, titleZh: "南迴線中央隧道無山脊資料保底", titleEn: "The South-Link Central Tunnel with no ridge data",
              mode: .trainFollow, focus: .tunnelPortal, caseIDs: ["V10"]),
    ]

    // MARK: The sixteen worked cases

    public static let cases: [Map3DCameraClipCase] = [
        .init(
            id: "V01", scenarioID: "S01",
            input: .ground(.init(mode: .trainFollow, desiredAltitudeMm: 5_000, terrainHeightMm: 3_000, waterSurfaceMm: nil,
                                 viaductDeckMm: nil, overheadDeckBottomMm: 7_500, overheadDeckTopMm: 9_500)),
            expectedLine: "V01 ground mode=trainFollow surface=3000 floor=6300 gap=4500 outcome=escapeAboveViaduct altitude=12800 lift=7800"
        ),
        .init(
            id: "V02", scenarioID: "S01",
            input: .ground(.init(mode: .trainFollow, desiredAltitudeMm: 4_000, terrainHeightMm: 2_000, waterSurfaceMm: 1_200,
                                 viaductDeckMm: nil, overheadDeckBottomMm: 7_100, overheadDeckTopMm: 9_100)),
            expectedLine: "V02 ground mode=trainFollow surface=2000 floor=5300 gap=5100 outcome=clampedAboveSurface altitude=5300 lift=1300"
        ),
        .init(
            id: "V03", scenarioID: "S07",
            input: .ground(.init(mode: .freeOrbit, desiredAltitudeMm: 11_000, terrainHeightMm: 0, waterSurfaceMm: nil,
                                 viaductDeckMm: nil, overheadDeckBottomMm: 12_000, overheadDeckTopMm: 14_000)),
            expectedLine: "V03 ground mode=freeOrbit surface=0 floor=3300 gap=12000 outcome=clampedBelowDeck altitude=10200 lift=-800"
        ),
        .init(
            id: "V04", scenarioID: "S08",
            input: .ground(.init(mode: .freeOrbit, desiredAltitudeMm: 1_200, terrainHeightMm: -5_000, waterSurfaceMm: 0,
                                 viaductDeckMm: nil, overheadDeckBottomMm: nil, overheadDeckTopMm: nil)),
            expectedLine: "V04 ground mode=freeOrbit surface=0 floor=3300 gap=- outcome=clampedAboveSurface altitude=3300 lift=2100"
        ),
        .init(
            id: "V05", scenarioID: "S07",
            input: .ground(.init(mode: .trainFollow, desiredAltitudeMm: 15_000, terrainHeightMm: 1_000, waterSurfaceMm: nil,
                                 viaductDeckMm: 13_000, overheadDeckBottomMm: nil, overheadDeckTopMm: nil)),
            expectedLine: "V05 ground mode=trainFollow surface=13000 floor=16300 gap=- outcome=clampedAboveSurface altitude=16300 lift=1300"
        ),
        .init(
            id: "V06", scenarioID: "S02",
            input: .tunnel(.init(distanceToPortalMm: 22_500, isInsideTunnel: false, portalAhead: true, trackHeightMm: 40_000,
                                 ridgeHeightMm: 160_000, basePitchDecideg: 300)),
            expectedLine: "V06 tunnel phase=approachingPortal progress=500 boom=725 pitch=400 minAltitude=- base=-"
        ),
        .init(
            id: "V07", scenarioID: "S02",
            input: .tunnel(.init(distanceToPortalMm: 0, isInsideTunnel: false, portalAhead: true, trackHeightMm: 40_000,
                                 ridgeHeightMm: 160_000, basePitchDecideg: 300)),
            expectedLine: "V07 tunnel phase=approachingPortal progress=1000 boom=450 pitch=500 minAltitude=- base=-"
        ),
        .init(
            id: "V08", scenarioID: "S03",
            input: .tunnel(.init(distanceToPortalMm: -600_000, isInsideTunnel: true, portalAhead: true, trackHeightMm: 120_000,
                                 ridgeHeightMm: 310_000, basePitchDecideg: 300)),
            expectedLine: "V08 tunnel phase=insideTunnelOverlook progress=1000 boom=450 pitch=750 minAltitude=322000 base=ridge"
        ),
        .init(
            id: "V09", scenarioID: "S04",
            input: .tunnel(.init(distanceToPortalMm: 7_000, isInsideTunnel: false, portalAhead: false, trackHeightMm: 40_000,
                                 ridgeHeightMm: 150_000, basePitchDecideg: 300)),
            expectedLine: "V09 tunnel phase=exitingPortal progress=800 boom=560 pitch=460 minAltitude=- base=-"
        ),
        .init(
            id: "V10", scenarioID: "S12",
            input: .tunnel(.init(distanceToPortalMm: -2_000_000, isInsideTunnel: true, portalAhead: true, trackHeightMm: 85_000,
                                 ridgeHeightMm: nil, basePitchDecideg: 300)),
            expectedLine: "V10 tunnel phase=insideTunnelOverlook progress=1000 boom=450 pitch=750 minAltitude=97000 base=track"
        ),
        .init(
            id: "V11", scenarioID: "S11",
            input: .boom(.init(desiredBoomMm: 60_000, nearestObstacleMm: 30_000, basePitchDecideg: 350)),
            expectedLine: "V11 boom boom=28500 pullback=true delta=31500 override=false pitch=350"
        ),
        .init(
            id: "V12", scenarioID: "S05",
            input: .boom(.init(desiredBoomMm: 40_000, nearestObstacleMm: 5_000, basePitchDecideg: 300)),
            expectedLine: "V12 boom boom=6000 pullback=true delta=34000 override=true pitch=420"
        ),
        .init(
            id: "V13", scenarioID: "S06",
            input: .damping(.init(mode: .trainFollow, dtMs: 16, focusXMm: 1_000_000, focusYMm: 2_000_000, focusZMm: 15_000,
                                  yawDecideg: 3_550, targetXMm: 1_000_400, targetYMm: 2_001_200, targetZMm: 15_000,
                                  targetYawDecideg: 300)),
            expectedLine: "V13 damping mode=trainFollow dt=16 transition=continuousDamp alpha=64 focus=1000025,2000076,15000 yawDelta=350 yawStep=14 yawClamped=true yaw=3564 fade=0"
        ),
        .init(
            id: "V14", scenarioID: "S09",
            input: .damping(.init(mode: .cabOverlook, dtMs: 8, focusXMm: 0, focusYMm: 0, focusZMm: 20_000,
                                  yawDecideg: 0, targetXMm: 3, targetYMm: -2, targetZMm: 20_000,
                                  targetYawDecideg: 1_800)),
            expectedLine: "V14 damping mode=cabOverlook dt=8 transition=continuousDamp alpha=64 focus=1,-1,20000 yawDelta=1800 yawStep=7 yawClamped=true yaw=7 fade=0"
        ),
        .init(
            id: "V15", scenarioID: "S10",
            input: .damping(.init(mode: .trainFollow, dtMs: 33, focusXMm: 0, focusYMm: 0, focusZMm: 10_000,
                                  yawDecideg: 900, targetXMm: 800_000, targetYMm: -300_000, targetZMm: 12_000,
                                  targetYawDecideg: 2_700)),
            expectedLine: "V15 damping mode=trainFollow dt=33 transition=glideTransition alpha=82 focus=65600,-24600,10164 yawDelta=1800 yawStep=29 yawClamped=true yaw=929 fade=0"
        ),
        .init(
            id: "V16", scenarioID: "S10",
            input: .damping(.init(mode: .trainFollow, dtMs: 16, focusXMm: 0, focusYMm: 0, focusZMm: 10_000,
                                  yawDecideg: 900, targetXMm: 30_000_000, targetYMm: 12_000_000, targetZMm: 25_000,
                                  targetYawDecideg: 2_250)),
            expectedLine: "V16 damping mode=trainFollow dt=16 transition=cutWithFade alpha=1000 focus=30000000,12000000,25000 yawDelta=1350 yawStep=1350 yawClamped=false yaw=2250 fade=400"
        ),
    ]

    /// What is wrong with the registry; empty when it holds together.
    public static func problems() -> [String] {
        var found: [String] = []
        if surfaceFloorOffsetMm != minGroundClearanceMm + nearClipGuardRadiusMm {
            found.append("surfaceFloorOffsetMm is not minGroundClearanceMm + nearClipGuardRadiusMm")
        }
        if minSandwichGapMm != surfaceFloorOffsetMm + overheadClearanceMm {
            found.append("minSandwichGapMm is not surfaceFloorOffsetMm + overheadClearanceMm")
        }
        if halfCircleDecideg * 2 != fullCircleDecideg || straightDownPitchDecideg * 4 != fullCircleDecideg {
            found.append("the circle constants do not agree")
        }
        if !(minDtMs == 1 && minDtMs < maxDtMs) { found.append("dt bounds are not 1 ... maxDtMs") }
        if !(tunnelBoomFloorPermille > 0 && tunnelBoomFloorPermille < permilleScale) {
            found.append("tunnelBoomFloorPermille is outside 1 ..< 1000")
        }
        if !(snapTeleportThresholdMm < cutWithFadeThresholdMm) { found.append("the glide threshold is not under the cut threshold") }
        if !(minSafeBoomMm < minFollowBoomMm && minFollowBoomMm < maxFollowBoomMm) { found.append("boom bounds out of order") }
        for mode in Map3DCameraFollowMode.allCases where dampingGainPermille(for: mode) < permilleScale {
            found.append("\(mode.rawValue) damping gain is under \(permilleScale)")
        }
        var names = Set<String>()
        for constant in constants where !names.insert(constant.name).inserted {
            found.append("constant \(constant.name) listed twice")
        }
        if scenarios.count != 12 { found.append("\(scenarios.count) scenarios, not 12") }
        if cases.count != 16 { found.append("\(cases.count) cases, not 16") }
        if Set(scenarios.map(\.id)).count != scenarios.count { found.append("duplicate scenario id") }
        if Set(cases.map(\.id)).count != cases.count { found.append("duplicate case id") }
        if Set(scenarios.map(\.region)) != Set(Map3DCameraClipRegion.allCases) { found.append("a region has no scenario") }
        if Set(scenarios.map(\.focus)) != Set(Map3DCameraClipFocus.allCases) { found.append("a rule has no scenario") }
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
            if case .boom(let boom) = item.input,
               !(minFollowBoomMm ..< maxFollowBoomMm).contains(boom.desiredBoomMm) {
                found.append("\(item.id) boom outside \(minFollowBoomMm) ..< \(maxFollowBoomMm)")
            }
            if case .ground(let ground) = item.input,
               (ground.overheadDeckBottomMm == nil) != (ground.overheadDeckTopMm == nil) {
                found.append("\(item.id) gives only one side of the overhead deck")
            }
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
