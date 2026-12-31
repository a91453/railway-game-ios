import Foundation

// Decision 2071: pure-integer platform and multi-storey station walk
// contract (`Map3DStationWalk`).
//
// Values only: constants, camera and input modes, walkable polygons,
// pillar obstacles, vertical connectors, the five-storey Minquan West
// station layout aligned with `Map3DStationCutaway.Plan.minquanWest`,
// trilingual accessibility strings, and sixteen cross-platform worked
// cases pinned by an FNV-1a 64-bit digest.
//
// Every quantity is a whole integer: distances and coordinates in
// millimetres (`Mm`), angles in tenths of a degree (`Decideg`), times in
// milliseconds (`Ms`), and ratios in thousandths (`Permille`). Zero
// floating-point values appear anywhere in this file. Nothing here touches
// `GameCore`, saves, or Metal shaders.

/// How the station-walk camera frames the player.
public enum Map3DStationWalkCameraMode: String, CaseIterable, Sendable, Equatable, Codable {
    /// Default miniature third-person over-shoulder view with three boom presets.
    case overShoulderMiniature
    /// Optional first-person eye-level view at 1,600 mm above the floor.
    case firstPerson1600Mm
}

/// How the player moves through the station.
public enum Map3DStationWalkInputMode: String, CaseIterable, Sendable, Equatable, Codable {
    /// Default one-handed tap-on-floor movement with drag look.
    case tapToMove
    /// Left movement stick (120 permille deadzone, sprint over 1,350 permille) + right look.
    case dualStick
    /// Guided auto-walk along a station route (or stop-by-stop jump under Reduce Motion).
    case guidedRoute
}

/// Which shoulder the miniature over-shoulder camera sits behind.
public enum Map3DStationWalkShoulderSide: String, CaseIterable, Sendable, Equatable, Codable {
    case right
    case left
}

/// Three supported player languages for VoiceOver / TalkBack guidance.
public enum Map3DStationWalkLanguage: String, CaseIterable, Sendable, Equatable, Codable {
    case en
    case zhHant
    case ja
}

/// Where a contract constant comes from.
public enum Map3DStationWalkProvenance: String, CaseIterable, Sendable, Equatable, Codable {
    case exactMath
    case gameDefault
}

/// Unit of a contract constant.
public enum Map3DStationWalkUnit: String, CaseIterable, Sendable, Equatable, Codable {
    case mm
    case mmPerSecond
    case decideg
    case decidegPerSecond
    case ms
    case permille
    case scale
    case multiplier
}

/// One named constant of the contract.
public struct Map3DStationWalkConstant: Hashable, Sendable, Codable {
    public let name: String
    public let value: Int
    public let unit: Map3DStationWalkUnit
    public let provenance: Map3DStationWalkProvenance

    public init(name: String, value: Int, unit: Map3DStationWalkUnit, provenance: Map3DStationWalkProvenance) {
        self.name = name
        self.value = value
        self.unit = unit
        self.provenance = provenance
    }
}

/// A horizontal floor position in millimetres (x east, z south).
public struct Map3DWalkPointXZMm: Hashable, Sendable, Codable {
    public let xMm: Int
    public let zMm: Int

    public init(xMm: Int, zMm: Int) {
        self.xMm = xMm
        self.zMm = zMm
    }
}

/// A 3D position in millimetres (x east, y up from street, z south).
public struct Map3DWalkPoint3DMm: Hashable, Sendable, Codable {
    public let xMm: Int
    public let yMm: Int
    public let zMm: Int

    public init(xMm: Int, yMm: Int, zMm: Int) {
        self.xMm = xMm
        self.yMm = yMm
        self.zMm = zMm
    }
}

/// A 2D axis-aligned obstacle box (pillar, gate bank, shaft) excluded from walking.
public struct Map3DWalkBoxXZMm: Hashable, Sendable, Codable {
    public let id: String
    public let minXMm: Int
    public let maxXMm: Int
    public let minZMm: Int
    public let maxZMm: Int

    public init(id: String, minXMm: Int, maxXMm: Int, minZMm: Int, maxZMm: Int) {
        self.id = id
        self.minXMm = minXMm
        self.maxXMm = maxXMm
        self.minZMm = minZMm
        self.maxZMm = maxZMm
    }
}

/// A 3D architectural blocker (wall, pillar, bulkhead) checked by the 5-ray camera.
public struct Map3DWalkBox3DMm: Hashable, Sendable, Codable {
    public let id: String
    public let minXMm: Int
    public let maxXMm: Int
    public let minYMm: Int
    public let maxYMm: Int
    public let minZMm: Int
    public let maxZMm: Int

    public init(id: String, minXMm: Int, maxXMm: Int, minYMm: Int, maxYMm: Int, minZMm: Int, maxZMm: Int) {
        self.id = id
        self.minXMm = minXMm
        self.maxXMm = maxXMm
        self.minYMm = minYMm
        self.maxYMm = maxYMm
        self.minZMm = minZMm
        self.maxZMm = maxZMm
    }
}

/// One walkable storey zone: simple polygon pre-deducted for yellow lines and walls.
public struct Map3DWalkableZone: Hashable, Sendable, Codable {
    public let id: String
    public let storeyCode: String
    public let floorYMm: Int
    public let ceilingYMm: Int
    public let polygonMm: [Map3DWalkPointXZMm]
    public let obstaclesMm: [Map3DWalkBoxXZMm]
    public let isPlatform: Bool
    public let yellowLineSetbackMm: Int

    public init(
        id: String,
        storeyCode: String,
        floorYMm: Int,
        ceilingYMm: Int,
        polygonMm: [Map3DWalkPointXZMm],
        obstaclesMm: [Map3DWalkBoxXZMm],
        isPlatform: Bool,
        yellowLineSetbackMm: Int
    ) {
        self.id = id
        self.storeyCode = storeyCode
        self.floorYMm = floorYMm
        self.ceilingYMm = ceilingYMm
        self.polygonMm = polygonMm
        self.obstaclesMm = obstaclesMm
        self.isPlatform = isPlatform
        self.yellowLineSetbackMm = yellowLineSetbackMm
    }
}

/// Kind of vertical connection between two storeys.
public enum Map3DVerticalConnectorKind: String, CaseIterable, Sendable, Equatable, Codable {
    case stairs
    case escalator
    case lift
}

/// A bidirectional vertical link connecting two storeys.
public struct Map3DVerticalConnector: Hashable, Sendable, Codable {
    public let id: String
    public let kind: Map3DVerticalConnectorKind
    public let fromStorey: String
    public let fromXZMm: Map3DWalkPointXZMm
    public let fromYMm: Int
    public let toStorey: String
    public let toXZMm: Map3DWalkPointXZMm
    public let toYMm: Int

    public var isStepFree: Bool { kind == .lift }

    public init(
        id: String,
        kind: Map3DVerticalConnectorKind,
        fromStorey: String,
        fromXZMm: Map3DWalkPointXZMm,
        fromYMm: Int,
        toStorey: String,
        toXZMm: Map3DWalkPointXZMm,
        toYMm: Int
    ) {
        self.id = id
        self.kind = kind
        self.fromStorey = fromStorey
        self.fromXZMm = fromXZMm
        self.fromYMm = fromYMm
        self.toStorey = toStorey
        self.toXZMm = toXZMm
        self.toYMm = toYMm
    }
}

/// Semantic kind of a guided-route waypoint.
public enum Map3DWalkRouteWaypointKind: String, CaseIterable, Sendable, Equatable, Codable {
    case exit
    case gate
    case concourse
    case stairs
    case escalator
    case lift
    case platform

    /// Whether Reduce Motion key-stop jumping pauses at this waypoint.
    public var isKeyStop: Bool { self != .concourse }
}

/// One waypoint along a guided station walk route.
public struct Map3DWalkRouteWaypoint: Hashable, Sendable, Codable {
    public let kind: Map3DWalkRouteWaypointKind
    public let storeyCode: String
    public let xMm: Int
    public let yMm: Int
    public let zMm: Int
    public let labelKey: String

    public init(kind: Map3DWalkRouteWaypointKind, storeyCode: String, xMm: Int, yMm: Int, zMm: Int, labelKey: String) {
        self.kind = kind
        self.storeyCode = storeyCode
        self.xMm = xMm
        self.yMm = yMm
        self.zMm = zMm
        self.labelKey = labelKey
    }
}

/// A named multi-storey guided route through a station.
public struct Map3DWalkGuidedRoute: Hashable, Sendable, Codable {
    public let id: String
    public let exitNumber: Int?
    public let titleEn: String
    public let titleZhHant: String
    public let titleJa: String
    public let waypoints: [Map3DWalkRouteWaypoint]

    public var isStepFree: Bool {
        !waypoints.contains { $0.kind == .stairs || $0.kind == .escalator }
    }

    public init(
        id: String,
        exitNumber: Int?,
        titleEn: String,
        titleZhHant: String,
        titleJa: String,
        waypoints: [Map3DWalkRouteWaypoint]
    ) {
        self.id = id
        self.exitNumber = exitNumber
        self.titleEn = titleEn
        self.titleZhHant = titleZhHant
        self.titleJa = titleJa
        self.waypoints = waypoints
    }
}

/// Complete walkable layout of a single-storey outdoor platform or multi-storey station.
public struct Map3DStationWalkLayout: Hashable, Sendable, Codable {
    public let stationID: String
    public let zones: [Map3DWalkableZone]
    public let connectors: [Map3DVerticalConnector]
    public let cameraBlockers: [Map3DWalkBox3DMm]
    public let guidedRoutes: [Map3DWalkGuidedRoute]

    public init(
        stationID: String,
        zones: [Map3DWalkableZone],
        connectors: [Map3DVerticalConnector],
        cameraBlockers: [Map3DWalkBox3DMm],
        guidedRoutes: [Map3DWalkGuidedRoute]
    ) {
        self.stationID = stationID
        self.zones = zones
        self.connectors = connectors
        self.cameraBlockers = cameraBlockers
        self.guidedRoutes = guidedRoutes
    }

    public func zone(forStorey storeyCode: String) -> Map3DWalkableZone? {
        zones.first { $0.storeyCode == storeyCode }
    }

    public func route(id: String) -> Map3DWalkGuidedRoute? {
        guidedRoutes.first { $0.id == id }
    }
}

/// Dimensions used to auto-generate a rectangular outdoor platform walkable zone.
public struct Map3DOutdoorPlatformSpec: Hashable, Sendable, Codable {
    public let zoneID: String
    public let centerXMm: Int
    public let centerZMm: Int
    public let floorYMm: Int
    public let clearanceHeightMm: Int
    public let lengthMm: Int
    public let widthMm: Int
    public let headingDecideg: Int
    public let isIslandPlatform: Bool

    public init(
        zoneID: String,
        centerXMm: Int,
        centerZMm: Int,
        floorYMm: Int,
        clearanceHeightMm: Int,
        lengthMm: Int,
        widthMm: Int,
        headingDecideg: Int,
        isIslandPlatform: Bool
    ) {
        self.zoneID = zoneID
        self.centerXMm = centerXMm
        self.centerZMm = centerZMm
        self.floorYMm = floorYMm
        self.clearanceHeightMm = clearanceHeightMm
        self.lengthMm = lengthMm
        self.widthMm = widthMm
        self.headingDecideg = headingDecideg
        self.isIslandPlatform = isIslandPlatform
    }
}

/// Transient presentation-layer state of a station walk session (never saved).
public struct Map3DStationWalkState: Hashable, Sendable, Codable {
    public var storeyCode: String
    public var xMm: Int
    public var yMm: Int
    public var zMm: Int
    public var headingDecideg: Int
    public var pitchDecideg: Int
    public var cameraMode: Map3DStationWalkCameraMode
    public var shoulderSide: Map3DStationWalkShoulderSide
    public var boomPresetIndex: Int
    public var currentBoomMm: Int
    public var avatarOpacityPermille: Int
    public var savedGameSpeedBeforeEntry: Int?
    public var activeInputMode: Map3DStationWalkInputMode
    public var tapDestination: Map3DWalkPointXZMm?
    public var activeRouteID: String?
    public var activeRouteWaypointIndex: Int
    public var isFastWalking: Bool
    public var reduceMotion: Bool

    public init(
        storeyCode: String,
        xMm: Int,
        yMm: Int,
        zMm: Int,
        headingDecideg: Int,
        pitchDecideg: Int,
        cameraMode: Map3DStationWalkCameraMode,
        shoulderSide: Map3DStationWalkShoulderSide,
        boomPresetIndex: Int,
        currentBoomMm: Int,
        avatarOpacityPermille: Int,
        savedGameSpeedBeforeEntry: Int?,
        activeInputMode: Map3DStationWalkInputMode,
        tapDestination: Map3DWalkPointXZMm?,
        activeRouteID: String?,
        activeRouteWaypointIndex: Int,
        isFastWalking: Bool,
        reduceMotion: Bool
    ) {
        self.storeyCode = storeyCode
        self.xMm = xMm
        self.yMm = yMm
        self.zMm = zMm
        self.headingDecideg = headingDecideg
        self.pitchDecideg = pitchDecideg
        self.cameraMode = cameraMode
        self.shoulderSide = shoulderSide
        self.boomPresetIndex = boomPresetIndex
        self.currentBoomMm = currentBoomMm
        self.avatarOpacityPermille = avatarOpacityPermille
        self.savedGameSpeedBeforeEntry = savedGameSpeedBeforeEntry
        self.activeInputMode = activeInputMode
        self.tapDestination = tapDestination
        self.activeRouteID = activeRouteID
        self.activeRouteWaypointIndex = activeRouteWaypointIndex
        self.isFastWalking = isFastWalking
        self.reduceMotion = reduceMotion
    }
}

/// One frame of input into the station walk engine.
public struct Map3DStationWalkCommand: Hashable, Sendable, Codable {
    public let dtMs: Int
    public let inputMode: Map3DStationWalkInputMode
    public let tapTargetXZMm: Map3DWalkPointXZMm?
    public let tapFastWalk: Bool
    public let moveStickXPermille: Int
    public let moveStickYPermille: Int
    public let lookYawDeltaDecideg: Int
    public let lookPitchDeltaDecideg: Int
    public let requestedConnectorID: String?
    public let guidedRouteID: String?
    public let advanceKeyStop: Bool
    public let reduceMotion: Bool
    public let outdoorGroundHeightMm: Int?
    public let outdoorOverheadDeckBottomMm: Int?
    public let outdoorOverheadDeckTopMm: Int?

    public init(
        dtMs: Int = 16,
        inputMode: Map3DStationWalkInputMode = .tapToMove,
        tapTargetXZMm: Map3DWalkPointXZMm? = nil,
        tapFastWalk: Bool = false,
        moveStickXPermille: Int = 0,
        moveStickYPermille: Int = 0,
        lookYawDeltaDecideg: Int = 0,
        lookPitchDeltaDecideg: Int = 0,
        requestedConnectorID: String? = nil,
        guidedRouteID: String? = nil,
        advanceKeyStop: Bool = false,
        reduceMotion: Bool = false,
        outdoorGroundHeightMm: Int? = nil,
        outdoorOverheadDeckBottomMm: Int? = nil,
        outdoorOverheadDeckTopMm: Int? = nil
    ) {
        self.dtMs = dtMs
        self.inputMode = inputMode
        self.tapTargetXZMm = tapTargetXZMm
        self.tapFastWalk = tapFastWalk
        self.moveStickXPermille = moveStickXPermille
        self.moveStickYPermille = moveStickYPermille
        self.lookYawDeltaDecideg = lookYawDeltaDecideg
        self.lookPitchDeltaDecideg = lookPitchDeltaDecideg
        self.requestedConnectorID = requestedConnectorID
        self.guidedRouteID = guidedRouteID
        self.advanceKeyStop = advanceKeyStop
        self.reduceMotion = reduceMotion
        self.outdoorGroundHeightMm = outdoorGroundHeightMm
        self.outdoorOverheadDeckBottomMm = outdoorOverheadDeckBottomMm
        self.outdoorOverheadDeckTopMm = outdoorOverheadDeckTopMm
    }
}

/// Kind of VoiceOver / TalkBack event emitted by a station walk step.
public enum Map3DStationWalkAnnouncementKind: String, CaseIterable, Sendable, Equatable, Codable {
    case enteredStation
    case movedOnStorey
    case clampedAtBoundary
    case changedStorey
    case guidedStep
    case arrivedDestination
    case cameraModeChanged
}

/// Structured accessibility announcement produced by the engine.
public struct Map3DStationWalkAnnouncement: Hashable, Sendable, Codable {
    public let kind: Map3DStationWalkAnnouncementKind
    public let storeyCode: String
    public let targetLabelKey: String
    public let distanceM: Int
    public let isPlatform: Bool
    public let isStepFree: Bool

    public init(
        kind: Map3DStationWalkAnnouncementKind,
        storeyCode: String,
        targetLabelKey: String,
        distanceM: Int,
        isPlatform: Bool,
        isStepFree: Bool
    ) {
        self.kind = kind
        self.storeyCode = storeyCode
        self.targetLabelKey = targetLabelKey
        self.distanceM = distanceM
        self.isPlatform = isPlatform
        self.isStepFree = isStepFree
    }
}

/// Which built-in station layout a worked case runs against.
public enum Map3DStationWalkCaseStation: String, CaseIterable, Sendable, Equatable, Codable {
    case minquanWest
    case outdoorIsland120x9
    case outdoorElevated120x9
}

/// Input of one cross-platform worked case.
public enum Map3DStationWalkCaseInput: Hashable, Sendable, Codable {
    case outdoorPlatform(spec: Map3DOutdoorPlatformSpec, tapXZMm: Map3DWalkPointXZMm)
    case walkStep(station: Map3DStationWalkCaseStation, initialState: Map3DStationWalkState, command: Map3DStationWalkCommand)
    case cameraPullbackAndRelease(initialBoomMm: Int, blocker: Map3DWalkBox3DMm, releaseDtMs: Int)
    case sessionLifecycleAndRoutes(priorGameSpeed: Int, language: Map3DStationWalkLanguage)
}

/// One of the 16 cross-platform worked cases and its exact expected output line.
public struct Map3DStationWalkCase: Hashable, Sendable, Codable {
    public let id: String
    public let summary: String
    public let input: Map3DStationWalkCaseInput
    public let expectedLine: String

    public init(id: String, summary: String, input: Map3DStationWalkCaseInput, expectedLine: String) {
        self.id = id
        self.summary = summary
        self.input = input
        self.expectedLine = expectedLine
    }
}

/// Decision 2071's registry: constants, integer sine lookup table,
/// Minquan West five-storey layout, trilingual labels, and 16 worked cases.
public enum Map3DStationWalkRegistry {
    // MARK: Walking speeds

    public static let walkSpeedMmPerSec = 1_600
    public static let fastWalkSpeedMmPerSec = 3_000
    public static let stairsSpeedMmPerSec = 1_000
    public static let escalatorSpeedMmPerSec = 800
    public static let liftSpeedMmPerSec = 1_200

    // MARK: Dual-stick input

    public static let stickDeadzonePermille = 120
    public static let stickFastWalkThresholdPermille = 1_350
    public static let stickMaxMagnitudePermille = 1_500
    public static let stickYawRateDecidegPerSec = 900
    public static let stickPitchRateDecidegPerSec = 600

    // MARK: Containment & platform safety

    /// Aligns with `Map3DStationCrowdFlowRegistry.yellowLineSetbackMm` (decision 1518).
    public static let yellowLineSetbackMm = 800
    public static let wallPaddingMm = 300
    public static let avatarRadiusMm = 300
    public static let minOutdoorWalkWidthMm = 600
    public static let tapArrivalToleranceMm = 120
    public static let connectorTriggerRadiusMm = 1_500

    // MARK: Camera presets & geometry

    public static let overShoulderBoomShortMm = 2_700
    public static let overShoulderBoomMediumMm = 4_100
    public static let overShoulderBoomLongMm = 6_000
    public static let firstPersonEyeHeightMm = 1_600
    public static let shoulderHeightMm = 1_450
    public static let shoulderLateralOffsetMm = 380
    public static let pitchMinDecideg = -300
    public static let pitchMaxDecideg = 600
    public static let defaultOverShoulderPitchDecideg = 140
    public static let defaultFirstPersonPitchDecideg = 40
    public static let cameraLensDecideg = 580

    // MARK: 5-ray anti-clipping & asymmetric damping

    public static let raySideOffsetMm = 250
    public static let rayUpOffsetMm = 200
    public static let rayDownOffsetMm = 150
    public static let cameraWallMarginMm = 250
    public static let minCameraBoomMm = 600
    public static let boomPullInAlphaPermille = 1_000
    /// Aligns with `Map3DCameraFollowClippingRegistry.glideDampingGainPermille` (decision 1514).
    public static let boomReleaseGainPermille = 2_500

    // MARK: Near-camera avatar opacity fade

    public static let avatarFadeStartMm = 900
    public static let avatarFadeZeroMm = 550

    // MARK: Time step, game speed & units

    public static let minDtMs = 1
    public static let maxDtMs = 100
    public static let forcedWalkGameSpeedMultiplier = 1
    public static let permilleScale = 1_000
    public static let msPerSecond = 1_000
    public static let fullCircleDecideg = 3_600
    public static let halfCircleDecideg = 1_800
    public static let trigScale = 10_000
    public static let routeLengthTolerancePermille = 20

    /// The three over-shoulder boom presets in ascending order.
    public static let overShoulderBoomPresetsMm: [Int] = [
        overShoulderBoomShortMm,
        overShoulderBoomMediumMm,
        overShoulderBoomLongMm,
    ]

    /// Exact integer sine table for 0...90 degrees scaled by `trigScale` (10,000).
    public static let sinQuarterTable: [Int] = [
        0, 175, 349, 523, 698, 872, 1_045, 1_219, 1_392, 1_564,
        1_736, 1_908, 2_079, 2_250, 2_419, 2_588, 2_756, 2_924, 3_090, 3_256,
        3_420, 3_584, 3_746, 3_907, 4_067, 4_226, 4_384, 4_540, 4_695, 4_848,
        5_000, 5_150, 5_299, 5_446, 5_592, 5_736, 5_878, 6_018, 6_157, 6_293,
        6_428, 6_561, 6_691, 6_820, 6_947, 7_071, 7_193, 7_314, 7_431, 7_547,
        7_660, 7_771, 7_880, 7_986, 8_090, 8_192, 8_290, 8_387, 8_480, 8_572,
        8_660, 8_746, 8_829, 8_910, 8_988, 9_063, 9_135, 9_205, 9_272, 9_336,
        9_397, 9_455, 9_511, 9_563, 9_613, 9_659, 9_703, 9_744, 9_781, 9_816,
        9_848, 9_877, 9_903, 9_925, 9_945, 9_962, 9_976, 9_986, 9_994, 9_998,
        10_000,
    ]

    /// Every integer constant with its unit and provenance.
    public static let constants: [Map3DStationWalkConstant] = [
        .init(name: "walkSpeedMmPerSec", value: walkSpeedMmPerSec, unit: .mmPerSecond, provenance: .gameDefault),
        .init(name: "fastWalkSpeedMmPerSec", value: fastWalkSpeedMmPerSec, unit: .mmPerSecond, provenance: .gameDefault),
        .init(name: "stairsSpeedMmPerSec", value: stairsSpeedMmPerSec, unit: .mmPerSecond, provenance: .gameDefault),
        .init(name: "escalatorSpeedMmPerSec", value: escalatorSpeedMmPerSec, unit: .mmPerSecond, provenance: .gameDefault),
        .init(name: "liftSpeedMmPerSec", value: liftSpeedMmPerSec, unit: .mmPerSecond, provenance: .gameDefault),
        .init(name: "stickDeadzonePermille", value: stickDeadzonePermille, unit: .permille, provenance: .gameDefault),
        .init(name: "stickFastWalkThresholdPermille", value: stickFastWalkThresholdPermille, unit: .permille, provenance: .gameDefault),
        .init(name: "stickMaxMagnitudePermille", value: stickMaxMagnitudePermille, unit: .permille, provenance: .gameDefault),
        .init(name: "stickYawRateDecidegPerSec", value: stickYawRateDecidegPerSec, unit: .decidegPerSecond, provenance: .gameDefault),
        .init(name: "stickPitchRateDecidegPerSec", value: stickPitchRateDecidegPerSec, unit: .decidegPerSecond, provenance: .gameDefault),
        .init(name: "yellowLineSetbackMm", value: yellowLineSetbackMm, unit: .mm, provenance: .gameDefault),
        .init(name: "wallPaddingMm", value: wallPaddingMm, unit: .mm, provenance: .gameDefault),
        .init(name: "avatarRadiusMm", value: avatarRadiusMm, unit: .mm, provenance: .gameDefault),
        .init(name: "minOutdoorWalkWidthMm", value: minOutdoorWalkWidthMm, unit: .mm, provenance: .gameDefault),
        .init(name: "tapArrivalToleranceMm", value: tapArrivalToleranceMm, unit: .mm, provenance: .gameDefault),
        .init(name: "connectorTriggerRadiusMm", value: connectorTriggerRadiusMm, unit: .mm, provenance: .gameDefault),
        .init(name: "overShoulderBoomShortMm", value: overShoulderBoomShortMm, unit: .mm, provenance: .gameDefault),
        .init(name: "overShoulderBoomMediumMm", value: overShoulderBoomMediumMm, unit: .mm, provenance: .gameDefault),
        .init(name: "overShoulderBoomLongMm", value: overShoulderBoomLongMm, unit: .mm, provenance: .gameDefault),
        .init(name: "firstPersonEyeHeightMm", value: firstPersonEyeHeightMm, unit: .mm, provenance: .gameDefault),
        .init(name: "shoulderHeightMm", value: shoulderHeightMm, unit: .mm, provenance: .gameDefault),
        .init(name: "shoulderLateralOffsetMm", value: shoulderLateralOffsetMm, unit: .mm, provenance: .gameDefault),
        .init(name: "pitchMinDecideg", value: pitchMinDecideg, unit: .decideg, provenance: .gameDefault),
        .init(name: "pitchMaxDecideg", value: pitchMaxDecideg, unit: .decideg, provenance: .gameDefault),
        .init(name: "defaultOverShoulderPitchDecideg", value: defaultOverShoulderPitchDecideg, unit: .decideg, provenance: .gameDefault),
        .init(name: "defaultFirstPersonPitchDecideg", value: defaultFirstPersonPitchDecideg, unit: .decideg, provenance: .gameDefault),
        .init(name: "cameraLensDecideg", value: cameraLensDecideg, unit: .decideg, provenance: .gameDefault),
        .init(name: "raySideOffsetMm", value: raySideOffsetMm, unit: .mm, provenance: .gameDefault),
        .init(name: "rayUpOffsetMm", value: rayUpOffsetMm, unit: .mm, provenance: .gameDefault),
        .init(name: "rayDownOffsetMm", value: rayDownOffsetMm, unit: .mm, provenance: .gameDefault),
        .init(name: "cameraWallMarginMm", value: cameraWallMarginMm, unit: .mm, provenance: .gameDefault),
        .init(name: "minCameraBoomMm", value: minCameraBoomMm, unit: .mm, provenance: .gameDefault),
        .init(name: "boomPullInAlphaPermille", value: boomPullInAlphaPermille, unit: .permille, provenance: .exactMath),
        .init(name: "boomReleaseGainPermille", value: boomReleaseGainPermille, unit: .permille, provenance: .gameDefault),
        .init(name: "avatarFadeStartMm", value: avatarFadeStartMm, unit: .mm, provenance: .gameDefault),
        .init(name: "avatarFadeZeroMm", value: avatarFadeZeroMm, unit: .mm, provenance: .gameDefault),
        .init(name: "minDtMs", value: minDtMs, unit: .ms, provenance: .exactMath),
        .init(name: "maxDtMs", value: maxDtMs, unit: .ms, provenance: .gameDefault),
        .init(name: "forcedWalkGameSpeedMultiplier", value: forcedWalkGameSpeedMultiplier, unit: .multiplier, provenance: .exactMath),
        .init(name: "permilleScale", value: permilleScale, unit: .permille, provenance: .exactMath),
        .init(name: "msPerSecond", value: msPerSecond, unit: .ms, provenance: .exactMath),
        .init(name: "fullCircleDecideg", value: fullCircleDecideg, unit: .decideg, provenance: .exactMath),
        .init(name: "halfCircleDecideg", value: halfCircleDecideg, unit: .decideg, provenance: .exactMath),
        .init(name: "trigScale", value: trigScale, unit: .scale, provenance: .exactMath),
        .init(name: "routeLengthTolerancePermille", value: routeLengthTolerancePermille, unit: .permille, provenance: .exactMath),
    ]

    /// The constants still to be validated on a device.
    public static var pendingConstants: [Map3DStationWalkConstant] {
        constants.filter { $0.provenance == .gameDefault }
    }

    // MARK: Built-in five-storey Minquan West station layout

    /// Five-storey Minquan West station (`GL`, `1F`, `B1`, `B2`, `B3`),
    /// aligned with `Map3DStationCutaway.Plan.minquanWest` (decision 1825).
    /// Platform zones (`B1`, `B3`) pre-deduct `yellowLineSetbackMm = 800`
    /// from both track edges; concourse and hall zones pre-deduct
    /// `wallPaddingMm = 300`.
    public static let minquanWestLayout: Map3DStationWalkLayout = Map3DStationWalkLayout(
        stationID: "tw-minquan-west",
        zones: [
            Map3DWalkableZone(
                id: "mw-gl",
                storeyCode: "GL",
                floorYMm: 0,
                ceilingYMm: 3_800,
                polygonMm: [
                    Map3DWalkPointXZMm(xMm: -113_840, zMm: -50_350),
                    Map3DWalkPointXZMm(xMm: 117_240, zMm: -50_350),
                    Map3DWalkPointXZMm(xMm: 117_240, zMm: 16_340),
                    Map3DWalkPointXZMm(xMm: -113_840, zMm: 16_340),
                ],
                obstaclesMm: [
                    Map3DWalkBoxXZMm(id: "gl-shelter-west", minXMm: -40_000, maxXMm: -37_000, minZMm: -16_000, maxZMm: -13_000),
                    Map3DWalkBoxXZMm(id: "gl-shelter-east", minXMm: 40_000, maxXMm: 43_000, minZMm: -16_000, maxZMm: -13_000),
                ],
                isPlatform: false,
                yellowLineSetbackMm: 0
            ),
            Map3DWalkableZone(
                id: "mw-1f",
                storeyCode: "1F",
                floorYMm: 900,
                ceilingYMm: 10_060,
                polygonMm: [
                    Map3DWalkPointXZMm(xMm: -40_539, zMm: 14_699),
                    Map3DWalkPointXZMm(xMm: -7_210, zMm: 101_522),
                    Map3DWalkPointXZMm(xMm: 20_797, zMm: 90_771),
                    Map3DWalkPointXZMm(xMm: -12_531, zMm: 3_948),
                ],
                obstaclesMm: [
                    Map3DWalkBoxXZMm(id: "1f-pillar-west", minXMm: -22_000, maxXMm: -20_000, minZMm: 52_000, maxZMm: 54_000),
                    Map3DWalkBoxXZMm(id: "1f-pillar-east", minXMm: 2_000, maxXMm: 4_000, minZMm: 48_000, maxZMm: 50_000),
                ],
                isPlatform: false,
                yellowLineSetbackMm: 0
            ),
            Map3DWalkableZone(
                id: "mw-b1",
                storeyCode: "B1",
                floorYMm: -6_000,
                ceilingYMm: -1_500,
                polygonMm: [
                    Map3DWalkPointXZMm(xMm: -32_440, zMm: -6_619),
                    Map3DWalkPointXZMm(xMm: 5_188, zMm: 91_407),
                    Map3DWalkPointXZMm(xMm: 14_151, zMm: 87_966),
                    Map3DWalkPointXZMm(xMm: -23_478, zMm: -10_060),
                ],
                obstaclesMm: [
                    Map3DWalkBoxXZMm(id: "b1-col-north", minXMm: -18_917, maxXMm: -17_517, minZMm: 24_711, maxZMm: 26_111),
                    Map3DWalkBoxXZMm(id: "b1-col-south", minXMm: -6_374, maxXMm: -4_974, minZMm: 57_386, maxZMm: 58_786),
                ],
                isPlatform: true,
                yellowLineSetbackMm: yellowLineSetbackMm
            ),
            Map3DWalkableZone(
                id: "mw-b2",
                storeyCode: "B2",
                floorYMm: -12_000,
                ceilingYMm: -8_000,
                polygonMm: [
                    Map3DWalkPointXZMm(xMm: -35_000, zMm: -29_000),
                    Map3DWalkPointXZMm(xMm: 90_000, zMm: -29_000),
                    Map3DWalkPointXZMm(xMm: 90_000, zMm: 12_000),
                    Map3DWalkPointXZMm(xMm: 4_000, zMm: 12_000),
                    Map3DWalkPointXZMm(xMm: 4_000, zMm: 70_000),
                    Map3DWalkPointXZMm(xMm: -35_000, zMm: 70_000),
                ],
                obstaclesMm: [
                    Map3DWalkBoxXZMm(id: "b2-col-east", minXMm: 28_000, maxXMm: 31_000, minZMm: -22_000, maxZMm: -19_000),
                    Map3DWalkBoxXZMm(id: "b2-col-south", minXMm: -8_000, maxXMm: -5_000, minZMm: 44_000, maxZMm: 47_000),
                ],
                isPlatform: false,
                yellowLineSetbackMm: 0
            ),
            Map3DWalkableZone(
                id: "mw-b3",
                storeyCode: "B3",
                floorYMm: -18_300,
                ceilingYMm: -14_200,
                polygonMm: [
                    Map3DWalkPointXZMm(xMm: -109_700, zMm: -9_200),
                    Map3DWalkPointXZMm(xMm: 124_700, zMm: -9_200),
                    Map3DWalkPointXZMm(xMm: 124_700, zMm: 5_200),
                    Map3DWalkPointXZMm(xMm: -109_700, zMm: 5_200),
                ],
                obstaclesMm: [
                    Map3DWalkBoxXZMm(id: "b3-col-west", minXMm: -40_000, maxXMm: -38_400, minZMm: -2_800, maxZMm: -1_200),
                    Map3DWalkBoxXZMm(id: "b3-col-east", minXMm: 45_000, maxXMm: 46_600, minZMm: -2_800, maxZMm: -1_200),
                ],
                isPlatform: true,
                yellowLineSetbackMm: yellowLineSetbackMm
            ),
        ],
        connectors: [
            Map3DVerticalConnector(
                id: "conn-b1-b2-stairs",
                kind: .stairs,
                fromStorey: "B1",
                fromXZMm: Map3DWalkPointXZMm(xMm: -8_897, zMm: 41_320),
                fromYMm: -6_000,
                toStorey: "B2",
                toXZMm: Map3DWalkPointXZMm(xMm: -12_621, zMm: 31_618),
                toYMm: -12_000
            ),
            Map3DVerticalConnector(
                id: "conn-1f-b2-escalator",
                kind: .escalator,
                fromStorey: "1F",
                fromXZMm: Map3DWalkPointXZMm(xMm: -11_805, zMm: 80_624),
                fromYMm: 900,
                toStorey: "B2",
                toXZMm: Map3DWalkPointXZMm(xMm: -19_812, zMm: 59_764),
                toYMm: -12_000
            ),
            Map3DVerticalConnector(
                id: "conn-b2-b3-stairs",
                kind: .stairs,
                fromStorey: "B2",
                fromXZMm: Map3DWalkPointXZMm(xMm: -1_456, zMm: -2_000),
                fromYMm: -12_000,
                toStorey: "B3",
                toXZMm: Map3DWalkPointXZMm(xMm: 9_456, zMm: -2_000),
                toYMm: -18_300
            ),
            Map3DVerticalConnector(
                id: "conn-gl-b2-lift",
                kind: .lift,
                fromStorey: "GL",
                fromXZMm: Map3DWalkPointXZMm(xMm: 77_000, zMm: -26_000),
                fromYMm: 0,
                toStorey: "B2",
                toXZMm: Map3DWalkPointXZMm(xMm: 77_000, zMm: -26_000),
                toYMm: -12_000
            ),
            Map3DVerticalConnector(
                id: "conn-b2-b1-lift",
                kind: .lift,
                fromStorey: "B2",
                fromXZMm: Map3DWalkPointXZMm(xMm: -23_659, zMm: 2_863),
                fromYMm: -12_000,
                toStorey: "B1",
                toXZMm: Map3DWalkPointXZMm(xMm: -23_659, zMm: 2_863),
                toYMm: -6_000
            ),
        ],
        cameraBlockers: [
            Map3DWalkBox3DMm(id: "wall-b2-north", minXMm: -35_500, maxXMm: 90_500, minYMm: -12_000, maxYMm: -8_000, minZMm: -29_600, maxZMm: -29_100),
            Map3DWalkBox3DMm(id: "wall-b2-east", minXMm: 90_100, maxXMm: 90_600, minYMm: -12_000, maxYMm: -8_000, minZMm: -29_500, maxZMm: 12_500),
            Map3DWalkBox3DMm(id: "col-b2-east", minXMm: 28_000, maxXMm: 31_000, minYMm: -12_000, maxYMm: -8_000, minZMm: -22_000, maxZMm: -19_000),
            Map3DWalkBox3DMm(id: "col-b2-south", minXMm: -8_000, maxXMm: -5_000, minYMm: -12_000, maxYMm: -8_000, minZMm: 44_000, maxZMm: 47_000),
            Map3DWalkBox3DMm(id: "col-b3-west", minXMm: -40_000, maxXMm: -38_400, minYMm: -18_300, maxYMm: -14_200, minZMm: -2_800, maxZMm: -1_200),
            Map3DWalkBox3DMm(id: "col-b3-east", minXMm: 45_000, maxXMm: 46_600, minYMm: -18_300, maxYMm: -14_200, minZMm: -2_800, maxZMm: -1_200),
        ],
        guidedRoutes: [
            Map3DWalkGuidedRoute(
                id: "red-to-orange",
                exitNumber: nil,
                titleEn: "Red Line Platform to Orange Line Platform",
                titleZhHant: "紅線月台轉乘橘線月台",
                titleJa: "レッドラインホームからオレンジラインホームへ乗り換え",
                waypoints: [
                    Map3DWalkRouteWaypoint(kind: .platform, storeyCode: "B1", xMm: 6_300, yMm: -6_000, zMm: 71_699, labelKey: "platform-red"),
                    Map3DWalkRouteWaypoint(kind: .platform, storeyCode: "B1", xMm: -3_018, yMm: -6_000, zMm: 47_426, labelKey: "platform-red"),
                    Map3DWalkRouteWaypoint(kind: .platform, storeyCode: "B1", xMm: -8_249, yMm: -6_000, zMm: 43_007, labelKey: "platform-red"),
                    Map3DWalkRouteWaypoint(kind: .stairs, storeyCode: "B1", xMm: -8_897, yMm: -6_000, zMm: 41_320, labelKey: "stairs-b1-b2"),
                    Map3DWalkRouteWaypoint(kind: .stairs, storeyCode: "B2", xMm: -12_621, yMm: -12_000, zMm: 31_618, labelKey: "stairs-b1-b2"),
                    Map3DWalkRouteWaypoint(kind: .concourse, storeyCode: "B2", xMm: -12_149, yMm: -12_000, zMm: 23_082, labelKey: "concourse-b2"),
                    Map3DWalkRouteWaypoint(kind: .concourse, storeyCode: "B2", xMm: -9_000, yMm: -12_000, zMm: -2_000, labelKey: "concourse-b2"),
                    Map3DWalkRouteWaypoint(kind: .stairs, storeyCode: "B2", xMm: -1_456, yMm: -12_000, zMm: -2_000, labelKey: "stairs-b2-b3"),
                    Map3DWalkRouteWaypoint(kind: .stairs, storeyCode: "B3", xMm: 9_456, yMm: -18_300, zMm: -2_000, labelKey: "stairs-b2-b3"),
                    Map3DWalkRouteWaypoint(kind: .platform, storeyCode: "B3", xMm: 14_000, yMm: -18_300, zMm: -2_000, labelKey: "platform-orange"),
                    Map3DWalkRouteWaypoint(kind: .platform, storeyCode: "B3", xMm: 22_000, yMm: -18_300, zMm: -7_200, labelKey: "platform-orange"),
                ]
            ),
            Map3DWalkGuidedRoute(
                id: "exit1-to-orange",
                exitNumber: 1,
                titleEn: "Exit 1 to Orange Line Platform",
                titleZhHant: "1 號出口往橘線月台",
                titleJa: "1番出口からオレンジラインホームへ",
                waypoints: [
                    Map3DWalkRouteWaypoint(kind: .exit, storeyCode: "1F", xMm: -20_075, yMm: 0, zMm: 12_199, labelKey: "exit-1"),
                    Map3DWalkRouteWaypoint(kind: .concourse, storeyCode: "1F", xMm: -19_434, yMm: 900, zMm: 19_451, labelKey: "concourse-1f"),
                    Map3DWalkRouteWaypoint(kind: .gate, storeyCode: "1F", xMm: -13_417, yMm: 900, zMm: 40_707, labelKey: "gate-1f"),
                    Map3DWalkRouteWaypoint(kind: .concourse, storeyCode: "1F", xMm: -9_050, yMm: 900, zMm: 60_453, labelKey: "concourse-1f"),
                    Map3DWalkRouteWaypoint(kind: .concourse, storeyCode: "1F", xMm: -5_259, yMm: 900, zMm: 81_492, labelKey: "concourse-1f"),
                    Map3DWalkRouteWaypoint(kind: .concourse, storeyCode: "1F", xMm: -10_673, yMm: 900, zMm: 83_570, labelKey: "concourse-1f"),
                    Map3DWalkRouteWaypoint(kind: .escalator, storeyCode: "1F", xMm: -11_805, yMm: 900, zMm: 80_624, labelKey: "escalator-1f-b2"),
                    Map3DWalkRouteWaypoint(kind: .escalator, storeyCode: "B2", xMm: -19_812, yMm: -12_000, zMm: 59_764, labelKey: "escalator-1f-b2"),
                    Map3DWalkRouteWaypoint(kind: .concourse, storeyCode: "B2", xMm: -19_886, yMm: -12_000, zMm: 51_759, labelKey: "concourse-b2"),
                    Map3DWalkRouteWaypoint(kind: .concourse, storeyCode: "B2", xMm: -21_000, yMm: -12_000, zMm: 4_000, labelKey: "concourse-b2"),
                    Map3DWalkRouteWaypoint(kind: .concourse, storeyCode: "B2", xMm: -9_000, yMm: -12_000, zMm: -2_000, labelKey: "concourse-b2"),
                    Map3DWalkRouteWaypoint(kind: .stairs, storeyCode: "B2", xMm: -1_456, yMm: -12_000, zMm: -2_000, labelKey: "stairs-b2-b3"),
                    Map3DWalkRouteWaypoint(kind: .stairs, storeyCode: "B3", xMm: 9_456, yMm: -18_300, zMm: -2_000, labelKey: "stairs-b2-b3"),
                    Map3DWalkRouteWaypoint(kind: .platform, storeyCode: "B3", xMm: 14_000, yMm: -18_300, zMm: -2_000, labelKey: "platform-orange"),
                    Map3DWalkRouteWaypoint(kind: .platform, storeyCode: "B3", xMm: 20_000, yMm: -18_300, zMm: 3_200, labelKey: "platform-orange"),
                ]
            ),
            Map3DWalkGuidedRoute(
                id: "exit10-to-red",
                exitNumber: 10,
                titleEn: "Exit 10 to Red Line Platform (Step-Free)",
                titleZhHant: "10 號出口無障礙動線往紅線月台",
                titleJa: "10番出口バリアフリー経路（レッドラインホーム行き）",
                waypoints: [
                    Map3DWalkRouteWaypoint(kind: .exit, storeyCode: "GL", xMm: 77_000, yMm: 0, zMm: -30_000, labelKey: "exit-10"),
                    Map3DWalkRouteWaypoint(kind: .lift, storeyCode: "GL", xMm: 77_000, yMm: 0, zMm: -26_000, labelKey: "lift-gl-b2"),
                    Map3DWalkRouteWaypoint(kind: .lift, storeyCode: "B2", xMm: 77_000, yMm: -12_000, zMm: -26_000, labelKey: "lift-gl-b2"),
                    Map3DWalkRouteWaypoint(kind: .concourse, storeyCode: "B2", xMm: 72_000, yMm: -12_000, zMm: -20_000, labelKey: "concourse-b2"),
                    Map3DWalkRouteWaypoint(kind: .gate, storeyCode: "B2", xMm: 66_000, yMm: -12_000, zMm: -10_000, labelKey: "gate-b2"),
                    Map3DWalkRouteWaypoint(kind: .concourse, storeyCode: "B2", xMm: 56_000, yMm: -12_000, zMm: -9_500, labelKey: "concourse-b2"),
                    Map3DWalkRouteWaypoint(kind: .concourse, storeyCode: "B2", xMm: 14_000, yMm: -12_000, zMm: -6_000, labelKey: "concourse-b2"),
                    Map3DWalkRouteWaypoint(kind: .concourse, storeyCode: "B2", xMm: -18_000, yMm: -12_000, zMm: -5_000, labelKey: "concourse-b2"),
                    Map3DWalkRouteWaypoint(kind: .lift, storeyCode: "B2", xMm: -23_659, yMm: -12_000, zMm: 2_863, labelKey: "lift-b2-b1"),
                    Map3DWalkRouteWaypoint(kind: .lift, storeyCode: "B1", xMm: -23_659, yMm: -6_000, zMm: 2_863, labelKey: "lift-b2-b1"),
                    Map3DWalkRouteWaypoint(kind: .platform, storeyCode: "B1", xMm: -22_225, yMm: -6_000, zMm: 6_598, labelKey: "platform-red"),
                    Map3DWalkRouteWaypoint(kind: .platform, storeyCode: "B1", xMm: -15_826, yMm: -6_000, zMm: 13_782, labelKey: "platform-red"),
                    Map3DWalkRouteWaypoint(kind: .platform, storeyCode: "B1", xMm: -10_809, yMm: -6_000, zMm: 26_852, labelKey: "platform-red"),
                ]
            ),
        ]
    )

    /// Standard 120 m × 9 m outdoor island platform specification used in worked cases.
    public static let outdoorIsland120x9Spec = Map3DOutdoorPlatformSpec(
        zoneID: "outdoor-island-120x9",
        centerXMm: 0,
        centerZMm: 0,
        floorYMm: 1_150,
        clearanceHeightMm: 20_000,
        lengthMm: 120_000,
        widthMm: 9_000,
        headingDecideg: 0,
        isIslandPlatform: true
    )

    /// Elevated 120 m × 9 m outdoor island platform (12 m high) used to exercise overhead footbridge clearance.
    public static let outdoorElevated120x9Spec = Map3DOutdoorPlatformSpec(
        zoneID: "outdoor-elevated-120x9",
        centerXMm: 0,
        centerZMm: 0,
        floorYMm: 12_000,
        clearanceHeightMm: 20_000,
        lengthMm: 120_000,
        widthMm: 9_000,
        headingDecideg: 0,
        isIslandPlatform: true
    )

    // MARK: 16 cross-platform worked cases and FNV-1a 64-bit digest pin

    /// Pinned FNV-1a 64-bit digest of all 16 worked-case lines joined by "\n".
    public static let standardCasesDigestFNV1a64: UInt64 = 0xf10f_d67f_e11a_6304

    public static let cases: [Map3DStationWalkCase] = [
        Map3DStationWalkCase(
            id: "W01",
            summary: "Outdoor island platform 120x9m clamps track-edge tap behind 800mm yellow line",
            input: .outdoorPlatform(
                spec: outdoorIsland120x9Spec,
                tapXZMm: Map3DWalkPointXZMm(xMm: 4_300, zMm: 10_000)
            ),
            expectedLine: "W01 outdoor id=outdoor-island-120x9 valid=true setback=800 verts=-3700,-59700;3700,-59700;3700,59700;-3700,59700 tap=3700,10000 clamped=true"
        ),
        Map3DStationWalkCase(
            id: "W02",
            summary: "Rotated outdoor side platform 80x4.5m deducts 800mm track and 300mm wall setbacks",
            input: .outdoorPlatform(
                spec: Map3DOutdoorPlatformSpec(
                    zoneID: "outdoor-side-80x45",
                    centerXMm: 10_000,
                    centerZMm: -5_000,
                    floorYMm: 1_150,
                    clearanceHeightMm: 18_000,
                    lengthMm: 80_000,
                    widthMm: 4_500,
                    headingDecideg: 350,
                    isIslandPlatform: false
                ),
                tapXZMm: Map3DWalkPointXZMm(xMm: 16_000, zMm: -5_000)
            ),
            expectedLine: "W02 outdoor id=outdoor-side-80x45 valid=true setback=800 verts=31174,-38640;33959,-36690;-11584,28353;-14369,26403 tap=13161,-6987 clamped=true"
        ),
        Map3DStationWalkCase(
            id: "W03",
            summary: "Too-narrow outdoor island platform (2.1m) refused to protect 800mm yellow lines",
            input: .outdoorPlatform(
                spec: Map3DOutdoorPlatformSpec(
                    zoneID: "outdoor-narrow-reject",
                    centerXMm: 0,
                    centerZMm: 0,
                    floorYMm: 1_150,
                    clearanceHeightMm: 18_000,
                    lengthMm: 80_000,
                    widthMm: 2_100,
                    headingDecideg: 0,
                    isIslandPlatform: true
                ),
                tapXZMm: Map3DWalkPointXZMm(xMm: 0, zMm: 0)
            ),
            expectedLine: "W03 outdoor id=outdoor-narrow-reject valid=false"
        ),
        Map3DStationWalkCase(
            id: "W04",
            summary: "Tap-to-move normal walk on B1 Red Line platform clamps behind 800mm yellow line",
            input: .walkStep(
                station: .minquanWest,
                initialState: Map3DStationWalkState(
                    storeyCode: "B1",
                    xMm: -8_249,
                    yMm: -6_000,
                    zMm: 43_007,
                    headingDecideg: 900,
                    pitchDecideg: defaultOverShoulderPitchDecideg,
                    cameraMode: .overShoulderMiniature,
                    shoulderSide: .right,
                    boomPresetIndex: 1,
                    currentBoomMm: overShoulderBoomMediumMm,
                    avatarOpacityPermille: permilleScale,
                    savedGameSpeedBeforeEntry: 3,
                    activeInputMode: .tapToMove,
                    tapDestination: nil,
                    activeRouteID: nil,
                    activeRouteWaypointIndex: 0,
                    isFastWalking: false,
                    reduceMotion: false
                ),
                command: Map3DStationWalkCommand(
                    dtMs: 100,
                    inputMode: .tapToMove,
                    tapTargetXZMm: Map3DWalkPointXZMm(xMm: 12_000, zMm: 43_007),
                    tapFastWalk: false
                )
            ),
            expectedLine: "W04 step storey=B1 pos=-8119,-6000,43099 hdg=990 pitch=140 moved=159 clamped=true blocked=false conn=- reached=false fast=false hit=- boom=4100 pullIn=false eye=-12107,-3559,42853 opacity=1000 ground=-"
        ),
        Map3DStationWalkCase(
            id: "W05",
            summary: "Tap-to-move fast walk on concave B2 concourse slides cleanly around structural pillar",
            input: .walkStep(
                station: .minquanWest,
                initialState: Map3DStationWalkState(
                    storeyCode: "B2",
                    xMm: 27_900,
                    yMm: -12_000,
                    zMm: -20_500,
                    headingDecideg: 900,
                    pitchDecideg: defaultOverShoulderPitchDecideg,
                    cameraMode: .overShoulderMiniature,
                    shoulderSide: .right,
                    boomPresetIndex: 0,
                    currentBoomMm: overShoulderBoomShortMm,
                    avatarOpacityPermille: permilleScale,
                    savedGameSpeedBeforeEntry: 2,
                    activeInputMode: .tapToMove,
                    tapDestination: nil,
                    activeRouteID: nil,
                    activeRouteWaypointIndex: 0,
                    isFastWalking: true,
                    reduceMotion: false
                ),
                command: Map3DStationWalkCommand(
                    dtMs: 100,
                    inputMode: .tapToMove,
                    tapTargetXZMm: Map3DWalkPointXZMm(xMm: 29_500, zMm: -20_500),
                    tapFastWalk: true
                )
            ),
            expectedLine: "W05 step storey=B2 pos=27999,-12000,-20500 hdg=900 pitch=140 moved=99 clamped=false blocked=true conn=- reached=true fast=true hit=- boom=2700 pullIn=false eye=25380,-9897,-20120 opacity=1000 ground=-"
        ),
        Map3DStationWalkCase(
            id: "W06",
            summary: "Reduce Motion tap-to-move on 1F hall jumps directly without sliding",
            input: .walkStep(
                station: .minquanWest,
                initialState: Map3DStationWalkState(
                    storeyCode: "1F",
                    xMm: -19_434,
                    yMm: 900,
                    zMm: 19_451,
                    headingDecideg: 0,
                    pitchDecideg: defaultOverShoulderPitchDecideg,
                    cameraMode: .overShoulderMiniature,
                    shoulderSide: .right,
                    boomPresetIndex: 1,
                    currentBoomMm: overShoulderBoomMediumMm,
                    avatarOpacityPermille: permilleScale,
                    savedGameSpeedBeforeEntry: 1,
                    activeInputMode: .tapToMove,
                    tapDestination: nil,
                    activeRouteID: nil,
                    activeRouteWaypointIndex: 0,
                    isFastWalking: false,
                    reduceMotion: true
                ),
                command: Map3DStationWalkCommand(
                    dtMs: 16,
                    inputMode: .tapToMove,
                    tapTargetXZMm: Map3DWalkPointXZMm(xMm: -13_417, zMm: 40_707),
                    reduceMotion: true
                )
            ),
            expectedLine: "W06 step storey=1F pos=-13417,900,40707 hdg=1642 pitch=140 moved=22091 clamped=false blocked=false conn=- reached=true fast=false hit=- boom=4100 pullIn=false eye=-14864,3341,36983 opacity=1000 ground=-"
        ),
        Map3DStationWalkCase(
            id: "W07",
            summary: "Dual-stick inside 120 permille deadzone produces zero movement",
            input: .walkStep(
                station: .minquanWest,
                initialState: Map3DStationWalkState(
                    storeyCode: "B3",
                    xMm: 14_000,
                    yMm: -18_300,
                    zMm: -2_000,
                    headingDecideg: 900,
                    pitchDecideg: defaultOverShoulderPitchDecideg,
                    cameraMode: .overShoulderMiniature,
                    shoulderSide: .right,
                    boomPresetIndex: 1,
                    currentBoomMm: overShoulderBoomMediumMm,
                    avatarOpacityPermille: permilleScale,
                    savedGameSpeedBeforeEntry: 1,
                    activeInputMode: .dualStick,
                    tapDestination: nil,
                    activeRouteID: nil,
                    activeRouteWaypointIndex: 0,
                    isFastWalking: false,
                    reduceMotion: false
                ),
                command: Map3DStationWalkCommand(
                    dtMs: 33,
                    inputMode: .dualStick,
                    moveStickXPermille: 80,
                    moveStickYPermille: 70
                )
            ),
            expectedLine: "W07 step storey=B3 pos=14000,-18300,-2000 hdg=900 pitch=140 moved=0 clamped=false blocked=false conn=- reached=false fast=false hit=- boom=4100 pullIn=false eye=10022,-15859,-1620 opacity=1000 ground=-"
        ),
        Map3DStationWalkCase(
            id: "W08",
            summary: "Dual-stick sprint past 1350 permille with yaw rate clamped at 90 deg/s",
            input: .walkStep(
                station: .minquanWest,
                initialState: Map3DStationWalkState(
                    storeyCode: "B3",
                    xMm: 14_000,
                    yMm: -18_300,
                    zMm: -2_000,
                    headingDecideg: 900,
                    pitchDecideg: defaultOverShoulderPitchDecideg,
                    cameraMode: .overShoulderMiniature,
                    shoulderSide: .right,
                    boomPresetIndex: 2,
                    currentBoomMm: overShoulderBoomLongMm,
                    avatarOpacityPermille: permilleScale,
                    savedGameSpeedBeforeEntry: 1,
                    activeInputMode: .dualStick,
                    tapDestination: nil,
                    activeRouteID: nil,
                    activeRouteWaypointIndex: 0,
                    isFastWalking: false,
                    reduceMotion: false
                ),
                command: Map3DStationWalkCommand(
                    dtMs: 100,
                    inputMode: .dualStick,
                    moveStickXPermille: 0,
                    moveStickYPermille: 1_400,
                    lookYawDeltaDecideg: 250,
                    lookPitchDeltaDecideg: 100
                )
            ),
            expectedLine: "W08 step storey=B3 pos=14296,-18300,-1954 hdg=990 pitch=200 moved=299 clamped=false blocked=false conn=- reached=false fast=true hit=- boom=6000 pullIn=false eye=8669,-14798,-2460 opacity=1000 ground=-"
        ),
        Map3DStationWalkCase(
            id: "W09",
            summary: "Stairs transition B1 to B2 via conn-b1-b2-stairs",
            input: .walkStep(
                station: .minquanWest,
                initialState: Map3DStationWalkState(
                    storeyCode: "B1",
                    xMm: -8_897,
                    yMm: -6_000,
                    zMm: 41_320,
                    headingDecideg: 2_000,
                    pitchDecideg: defaultOverShoulderPitchDecideg,
                    cameraMode: .overShoulderMiniature,
                    shoulderSide: .right,
                    boomPresetIndex: 1,
                    currentBoomMm: overShoulderBoomMediumMm,
                    avatarOpacityPermille: permilleScale,
                    savedGameSpeedBeforeEntry: 1,
                    activeInputMode: .tapToMove,
                    tapDestination: nil,
                    activeRouteID: nil,
                    activeRouteWaypointIndex: 0,
                    isFastWalking: false,
                    reduceMotion: false
                ),
                command: Map3DStationWalkCommand(
                    dtMs: 16,
                    inputMode: .tapToMove,
                    requestedConnectorID: "conn-b1-b2-stairs"
                )
            ),
            expectedLine: "W09 step storey=B2 pos=-12621,-12000,31618 hdg=2000 pitch=140 moved=16392 clamped=false blocked=false conn=conn-b1-b2-stairs reached=false fast=false hit=- boom=4100 pullIn=false eye=-11618,-9559,27752 opacity=1000 ground=-"
        ),
        Map3DStationWalkCase(
            id: "W10",
            summary: "Step-free lift transition GL to B2 via conn-gl-b2-lift",
            input: .walkStep(
                station: .minquanWest,
                initialState: Map3DStationWalkState(
                    storeyCode: "GL",
                    xMm: 77_000,
                    yMm: 0,
                    zMm: -26_000,
                    headingDecideg: 1_800,
                    pitchDecideg: defaultOverShoulderPitchDecideg,
                    cameraMode: .overShoulderMiniature,
                    shoulderSide: .left,
                    boomPresetIndex: 0,
                    currentBoomMm: overShoulderBoomShortMm,
                    avatarOpacityPermille: permilleScale,
                    savedGameSpeedBeforeEntry: 1,
                    activeInputMode: .tapToMove,
                    tapDestination: nil,
                    activeRouteID: nil,
                    activeRouteWaypointIndex: 0,
                    isFastWalking: false,
                    reduceMotion: false
                ),
                command: Map3DStationWalkCommand(
                    dtMs: 16,
                    inputMode: .tapToMove,
                    requestedConnectorID: "conn-gl-b2-lift"
                )
            ),
            expectedLine: "W10 step storey=B2 pos=77000,-12000,-26000 hdg=1800 pitch=140 moved=12000 clamped=false blocked=false conn=conn-gl-b2-lift reached=false fast=false hit=- boom=2700 pullIn=false eye=77380,-9897,-28619 opacity=1000 ground=-"
        ),
        Map3DStationWalkCase(
            id: "W11",
            summary: "Guided route continuous walk step along red-to-orange on B1",
            input: .walkStep(
                station: .minquanWest,
                initialState: Map3DStationWalkState(
                    storeyCode: "B1",
                    xMm: 6_300,
                    yMm: -6_000,
                    zMm: 71_699,
                    headingDecideg: 0,
                    pitchDecideg: defaultOverShoulderPitchDecideg,
                    cameraMode: .overShoulderMiniature,
                    shoulderSide: .right,
                    boomPresetIndex: 1,
                    currentBoomMm: overShoulderBoomMediumMm,
                    avatarOpacityPermille: permilleScale,
                    savedGameSpeedBeforeEntry: 1,
                    activeInputMode: .guidedRoute,
                    tapDestination: nil,
                    activeRouteID: "red-to-orange",
                    activeRouteWaypointIndex: 0,
                    isFastWalking: false,
                    reduceMotion: false
                ),
                command: Map3DStationWalkCommand(
                    dtMs: 100,
                    inputMode: .guidedRoute,
                    guidedRouteID: "red-to-orange"
                )
            ),
            expectedLine: "W11 step storey=B1 pos=6243,-6000,71550 hdg=3510 pitch=140 moved=159 clamped=false blocked=false conn=- reached=false fast=false hit=- boom=4100 pullIn=false eye=7239,-3559,75420 opacity=1000 ground=-"
        ),
        Map3DStationWalkCase(
            id: "W12",
            summary: "Guided route Reduce Motion key-stop jump along step-free exit10-to-red",
            input: .walkStep(
                station: .minquanWest,
                initialState: Map3DStationWalkState(
                    storeyCode: "GL",
                    xMm: 77_000,
                    yMm: 0,
                    zMm: -30_000,
                    headingDecideg: 1_800,
                    pitchDecideg: defaultOverShoulderPitchDecideg,
                    cameraMode: .overShoulderMiniature,
                    shoulderSide: .right,
                    boomPresetIndex: 1,
                    currentBoomMm: overShoulderBoomMediumMm,
                    avatarOpacityPermille: permilleScale,
                    savedGameSpeedBeforeEntry: 1,
                    activeInputMode: .guidedRoute,
                    tapDestination: nil,
                    activeRouteID: "exit10-to-red",
                    activeRouteWaypointIndex: 1,
                    isFastWalking: false,
                    reduceMotion: true
                ),
                command: Map3DStationWalkCommand(
                    dtMs: 16,
                    inputMode: .guidedRoute,
                    guidedRouteID: "exit10-to-red",
                    advanceKeyStop: true,
                    reduceMotion: true
                )
            ),
            expectedLine: "W12 step storey=B2 pos=77000,-12000,-26000 hdg=2198 pitch=140 moved=16000 clamped=false blocked=false conn=lift-gl-b2 reached=false fast=false hit=3620 boom=3370 pullIn=true eye=78801,-9735,-28754 opacity=1000 ground=-"
        ),
        Map3DStationWalkCase(
            id: "W13",
            summary: "5-ray camera immediate pull-in near B2 north wall with near-camera avatar fade",
            input: .walkStep(
                station: .minquanWest,
                initialState: Map3DStationWalkState(
                    storeyCode: "B2",
                    xMm: 0,
                    yMm: -12_000,
                    zMm: -28_050,
                    headingDecideg: 1_800,
                    pitchDecideg: 0,
                    cameraMode: .overShoulderMiniature,
                    shoulderSide: .right,
                    boomPresetIndex: 1,
                    currentBoomMm: overShoulderBoomMediumMm,
                    avatarOpacityPermille: permilleScale,
                    savedGameSpeedBeforeEntry: 1,
                    activeInputMode: .tapToMove,
                    tapDestination: nil,
                    activeRouteID: nil,
                    activeRouteWaypointIndex: 0,
                    isFastWalking: false,
                    reduceMotion: false
                ),
                command: Map3DStationWalkCommand(
                    dtMs: 16,
                    inputMode: .tapToMove
                )
            ),
            expectedLine: "W13 step storey=B2 pos=0,-12000,-28050 hdg=1800 pitch=0 moved=0 clamped=false blocked=false conn=- reached=false fast=false hit=1050 boom=800 pullIn=true eye=-380,-10550,-28850 opacity=714 ground=-"
        ),
        Map3DStationWalkCase(
            id: "W14",
            summary: "Asymmetric boom damping: instant 1000 permille pull-in to 600mm floor then smooth 2500 permille release",
            input: .cameraPullbackAndRelease(
                initialBoomMm: overShoulderBoomLongMm,
                blocker: Map3DWalkBox3DMm(
                    id: "test-tight-wall",
                    minXMm: -3_000,
                    maxXMm: 3_000,
                    minYMm: 0,
                    maxYMm: 4_000,
                    minZMm: 700,
                    maxZMm: 1_200
                ),
                releaseDtMs: 33
            ),
            expectedLine: "W14 pullback hit=700 target=600 pullBoom=600 pullIn=true pullOpacity=142 releaseBoom=1042 releasePullIn=false releaseOpacity=1000"
        ),
        Map3DStationWalkCase(
            id: "W15",
            summary: "First-person 1600mm eye height on outdoor platform with overhead footbridge ground guard",
            input: .walkStep(
                station: .outdoorElevated120x9,
                initialState: Map3DStationWalkState(
                    storeyCode: "PLAT",
                    xMm: 0,
                    yMm: 12_000,
                    zMm: 0,
                    headingDecideg: 0,
                    pitchDecideg: defaultFirstPersonPitchDecideg,
                    cameraMode: .firstPerson1600Mm,
                    shoulderSide: .right,
                    boomPresetIndex: 0,
                    currentBoomMm: 0,
                    avatarOpacityPermille: 0,
                    savedGameSpeedBeforeEntry: 4,
                    activeInputMode: .tapToMove,
                    tapDestination: nil,
                    activeRouteID: nil,
                    activeRouteWaypointIndex: 0,
                    isFastWalking: false,
                    reduceMotion: false
                ),
                command: Map3DStationWalkCommand(
                    dtMs: 16,
                    inputMode: .tapToMove,
                    outdoorGroundHeightMm: 0,
                    outdoorOverheadDeckBottomMm: 15_000,
                    outdoorOverheadDeckTopMm: 17_000
                )
            ),
            expectedLine: "W15 step storey=PLAT pos=0,12000,0 hdg=0 pitch=40 moved=0 clamped=false blocked=false conn=- reached=false fast=false hit=- boom=0 pullIn=false eye=0,13200,0 opacity=0 ground=clampedBelowDeck"
        ),
        Map3DStationWalkCase(
            id: "W16",
            summary: "Session speed lock restore, trilingual accessibility prompt, and Minquan West 3-route lengths",
            input: .sessionLifecycleAndRoutes(priorGameSpeed: 5, language: .zhHant),
            expectedLine: "W16 session forced=1 saved=5 restored=5 routes=red-to-orange:111414/12300/false,exit1-to-orange:202400/20100/false,exit10-to-red:144949/18000/true prompt=已於 B1 層月台黃線內側安全停步。"
        ),
    ]

    /// Self-check of the registry's internal consistency; empty when valid.
    public static func problems() -> [String] {
        var found: [String] = []
        if yellowLineSetbackMm != Map3DStationCrowdFlowRegistry.yellowLineSetbackMm {
            found.append("yellowLineSetbackMm disagrees with Map3DStationCrowdFlowRegistry")
        }
        if boomReleaseGainPermille != Map3DCameraFollowClippingRegistry.glideDampingGainPermille {
            found.append("boomReleaseGainPermille disagrees with Map3DCameraFollowClippingRegistry")
        }
        if stickYawRateDecidegPerSec != Map3DCameraFollowClippingRegistry.maxYawRateDecidegPerSec {
            found.append("stickYawRateDecidegPerSec disagrees with Map3DCameraFollowClippingRegistry")
        }
        if !(walkSpeedMmPerSec > 0 && walkSpeedMmPerSec < fastWalkSpeedMmPerSec) {
            found.append("walk speeds out of order")
        }
        if !(stickDeadzonePermille > 0 && stickDeadzonePermille < permilleScale && permilleScale < stickFastWalkThresholdPermille && stickFastWalkThresholdPermille <= stickMaxMagnitudePermille) {
            found.append("dual-stick thresholds out of order")
        }
        if overShoulderBoomPresetsMm != [overShoulderBoomShortMm, overShoulderBoomMediumMm, overShoulderBoomLongMm] {
            found.append("overShoulderBoomPresetsMm mismatch")
        }
        if !(minCameraBoomMm < avatarFadeStartMm && avatarFadeZeroMm < minCameraBoomMm && avatarFadeStartMm < overShoulderBoomShortMm) {
            found.append("boom and avatar fade bounds out of order")
        }
        if !(overShoulderBoomShortMm < overShoulderBoomMediumMm && overShoulderBoomMediumMm < overShoulderBoomLongMm) {
            found.append("boom presets not strictly increasing")
        }
        if !(pitchMinDecideg < 0 && 0 < pitchMaxDecideg && defaultOverShoulderPitchDecideg <= pitchMaxDecideg) {
            found.append("pitch bounds invalid")
        }
        if !(minDtMs == 1 && minDtMs < maxDtMs) {
            found.append("dt bounds invalid")
        }
        if halfCircleDecideg * 2 != fullCircleDecideg {
            found.append("circle decideg constants disagree")
        }
        if sinQuarterTable.count != 91 || sinQuarterTable.first != 0 || sinQuarterTable.last != trigScale {
            found.append("sinQuarterTable invalid")
        }
        for i in 1 ..< sinQuarterTable.count where sinQuarterTable[i] < sinQuarterTable[i - 1] {
            found.append("sinQuarterTable not monotonic at \(i)")
        }
        var constantNames = Set<String>()
        for constant in constants where !constantNames.insert(constant.name).inserted {
            found.append("duplicate constant \(constant.name)")
        }
        if minquanWestLayout.zones.count != 5 {
            found.append("minquanWestLayout does not have 5 storeys")
        }
        if minquanWestLayout.zones.map(\.storeyCode) != ["GL", "1F", "B1", "B2", "B3"] {
            found.append("minquanWestLayout storey codes mismatch")
        }
        if minquanWestLayout.guidedRoutes.count != 3 {
            found.append("minquanWestLayout does not have 3 guided routes")
        }
        for zone in minquanWestLayout.zones {
            if zone.polygonMm.count < 3 { found.append("zone \(zone.id) has fewer than 3 vertices") }
            if zone.ceilingYMm <= zone.floorYMm { found.append("zone \(zone.id) ceiling not above floor") }
            if zone.isPlatform && zone.yellowLineSetbackMm < yellowLineSetbackMm {
                found.append("platform \(zone.id) yellow line setback below \(yellowLineSetbackMm)")
            }
        }
        if cases.count != 16 {
            found.append("\(cases.count) cases, not 16")
        }
        if standardCasesDigestFNV1a64 == 0 {
            found.append("standardCasesDigestFNV1a64 is unset")
        }
        var caseIDs = Set<String>()
        for (index, item) in cases.enumerated() {
            let expectedID = index + 1 < 10 ? "W0\(index + 1)" : "W\(index + 1)"
            if item.id != expectedID { found.append("case \(index + 1) is \(item.id), not \(expectedID)") }
            if !item.expectedLine.hasPrefix(item.id + " ") { found.append("\(item.id) line does not start with its id") }
            if !caseIDs.insert(item.id).inserted { found.append("duplicate case \(item.id)") }
        }
        return found
    }
}
