import Foundation
import GameCore

// Decision 1661: Official curated 3D scenic camera presets catalog
// (`Map3DScenicPresetCatalog`) for 3D Photo Mode and guided map tours.
// Pure immutable value layer in `GamePresentation`: zero mutations to
// `GameCore`, save files, camera implementations, or existing files.

/// Identifier of one of the five currently shipped real-world maps.
///
/// Covers Taiwan (`AirMap.taiwan.id`) and every map in ``OverseasMaps/open``
/// (`hongKong`, `fukuoka`, `kansai`, `rovaniemi`). Unlaunched expansion
/// regions are intentionally excluded.
public enum Map3DScenicMapID: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case taiwan = "taiwan"
    case hongKong = "hongKong"
    case fukuoka = "fukuoka"
    case kansai = "kansai"
    case rovaniemi = "rovaniemi"

    public var id: String { rawValue }

    /// Canonical deterministic ordering matching ``IAPRegion/order`` with
    /// always-open Rovaniemi placed last.
    public var sortOrder: Int {
        switch self {
        case .taiwan: 0
        case .hongKong: 1
        case .fukuoka: 2
        case .kansai: 3
        case .rovaniemi: 4
        }
    }

    /// Neutral localization key for this real-world map.
    public var labelKey: String {
        switch self {
        case .taiwan: "scenic.map.taiwan"
        case .hongKong: "scenic.map.hong_kong"
        case .fukuoka: "scenic.map.fukuoka"
        case .kansai: "scenic.map.kansai"
        case .rovaniemi: "scenic.map.rovaniemi"
        }
    }

    /// Matching ``AirMap/id`` (`"taiwan"` or ``OverseasMap/rawValue``).
    public var airMapID: String { rawValue }

    /// Corresponding ``OverseasMap``, or `nil` for Taiwan.
    public var overseasMap: OverseasMap? {
        switch self {
        case .taiwan: nil
        case .hongKong: .hongKong
        case .fukuoka: .fukuoka
        case .kansai: .kansai
        case .rovaniemi: .rovaniemi
        }
    }

    /// Corresponding ``RailDiscoveryRegion``.
    public var discoveryRegion: RailDiscoveryRegion {
        switch self {
        case .taiwan: .taiwan
        case .hongKong: .hongKong
        case .fukuoka: .kyushu
        case .kansai: .kansai
        case .rovaniemi: .rovaniemi
        }
    }

    /// Corresponding four-pick-one ``IAPRegion``, or `nil` for always-open
    /// Rovaniemi (Decision 1649).
    public var iapRegion: IAPRegion? {
        switch self {
        case .taiwan: .taiwan
        case .hongKong: .hongKong
        case .fukuoka: .kyushuYamaguchi
        case .kansai: .kansai
        case .rovaniemi: nil
        }
    }

    /// Geographic bounding box of the shipped real-world map (matching
    /// ``WholeTaiwan`` for Taiwan and each overseas pack's `pack.json`
    /// `extent`).
    public var coordinateExtent: MapPack.Extent {
        switch self {
        case .taiwan:
            MapPack.Extent(
                north: WholeTaiwan.north,
                south: WholeTaiwan.south,
                west: WholeTaiwan.west,
                east: WholeTaiwan.east
            )
        case .hongKong:
            MapPack.Extent(north: 22.5584, south: 22.15, west: 113.8333, east: 114.4417)
        case .fukuoka:
            MapPack.Extent(north: 34.7, south: 30.98, west: 129.34, east: 132.25)
        case .kansai:
            MapPack.Extent(north: 35.8, south: 34.15, west: 135.0, east: 136.46)
        case .rovaniemi:
            MapPack.Extent(north: 66.8, south: 66.3, west: 25.2, east: 27.6)
        }
    }

    /// Whether `(latitude, longitude)` is finite and lies inside
    /// ``coordinateExtent``.
    public func contains(latitude: Double, longitude: Double) -> Bool {
        latitude.isFinite
            && longitude.isFinite
            && coordinateExtent.holds(latitude: latitude, longitude: longitude)
    }

    /// Creates a map ID from an ``OverseasMap``; `nil` for one not open yet
    /// (Tokyo's, decision 1855), which has no presets.
    public init?(_ overseasMap: OverseasMap) {
        switch overseasMap {
        case .hongKong: self = .hongKong
        case .fukuoka: self = .fukuoka
        case .kansai: self = .kansai
        case .rovaniemi: self = .rovaniemi
        case .tokyo: return nil
        }
    }

    /// Creates a map ID from a ``RailDiscoveryRegion``.
    public init(_ discoveryRegion: RailDiscoveryRegion) {
        switch discoveryRegion {
        case .taiwan: self = .taiwan
        case .hongKong: self = .hongKong
        case .kyushu: self = .fukuoka
        case .kansai: self = .kansai
        case .rovaniemi: self = .rovaniemi
        }
    }

    /// Resolves common canonical and alias map keys (case-insensitive).
    public init?(mapKey: String) {
        let normalized = mapKey
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        switch normalized {
        case "taiwan", "tw":
            self = .taiwan
        case "hongkong", "hong_kong", "hk":
            self = .hongKong
        case "fukuoka", "kyushu", "kyushuyamaguchi", "kyushu_yamaguchi":
            self = .fukuoka
        case "kansai":
            self = .kansai
        case "rovaniemi", "fi":
            self = .rovaniemi
        default:
            return nil
        }
    }

    /// Detects the active map ID from `world`'s geographic anchor, returning
    /// `nil` for blank or unmapped worlds.
    public static func detect(for world: GameWorld) -> Map3DScenicMapID? {
        guard let region = RailDiscoveryRegion.detect(for: world) else { return nil }
        return Map3DScenicMapID(region)
    }

    /// Detects the map ID covering `anchor`, returning `nil` outside the five
    /// shipped real-world maps.
    public static func detect(for anchor: GeoAnchor) -> Map3DScenicMapID? {
        guard let region = RailDiscoveryRegion.detect(for: anchor) else { return nil }
        return Map3DScenicMapID(region)
    }

    /// Pure-data trilingual map display label.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .taiwan:
            switch language {
            case .traditionalChinese: "台灣"
            case .english: "Taiwan"
            case .japanese: "台湾"
            }
        case .hongKong:
            switch language {
            case .traditionalChinese: "香港"
            case .english: "Hong Kong"
            case .japanese: "香港"
            }
        case .fukuoka:
            switch language {
            case .traditionalChinese: "九州・山口"
            case .english: "Kyushu & Yamaguchi"
            case .japanese: "九州・山口"
            }
        case .kansai:
            switch language {
            case .traditionalChinese: "京阪神"
            case .english: "Kansai"
            case .japanese: "関西"
            }
        case .rovaniemi:
            switch language {
            case .traditionalChinese: "羅瓦涅米"
            case .english: "Rovaniemi"
            case .japanese: "ロヴァニエミ"
            }
        }
    }
}

/// Suggested lighting mood / time of day for framing a 3D scenic preset.
public enum Map3DScenicTimeOfDay: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    case clearDay = "clearDay"
    case dawn = "dawn"
    case dusk = "dusk"
    case blueHour = "blueHour"
    case night = "night"

    public var id: String { rawValue }

    /// Neutral localization key for this lighting mood.
    public var labelKey: String {
        switch self {
        case .clearDay: "scenic.time.clear_day"
        case .dawn: "scenic.time.dawn"
        case .dusk: "scenic.time.dusk"
        case .blueHour: "scenic.time.blue_hour"
        case .night: "scenic.time.night"
        }
    }

    /// Equivalent ``PhotoModeLook/Light`` choice for 3D Photo Mode.
    public var photoLookLight: PhotoModeLook.Light {
        switch self {
        case .clearDay: .preset(.noon)
        case .dawn: .preset(.dawn)
        case .dusk: .preset(.dusk)
        case .blueHour: .blueHour
        case .night: .preset(.night)
        }
    }

    /// Default clear weather paired with curated showcase lighting.
    public var preferredWeather: Map3DWeather { .clear }

    /// Pure-data trilingual label.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .clearDay:
            switch language {
            case .traditionalChinese: "白天晴天"
            case .english: "Clear Day"
            case .japanese: "快晴の日中"
            }
        case .dawn:
            switch language {
            case .traditionalChinese: "晨曦"
            case .english: "Dawn"
            case .japanese: "朝焼け"
            }
        case .dusk:
            switch language {
            case .traditionalChinese: "黃昏"
            case .english: "Golden Hour"
            case .japanese: "夕暮れ"
            }
        case .blueHour:
            switch language {
            case .traditionalChinese: "藍調時刻"
            case .english: "Blue Hour"
            case .japanese: "ブルーアワー"
            }
        case .night:
            switch language {
            case .traditionalChinese: "夜景"
            case .english: "Night Lights"
            case .japanese: "夜景"
            }
        }
    }
}

/// Railway landscape category tagging each curated 3D scenic preset.
public enum Map3DScenicCategory: String, CaseIterable, Hashable, Codable, Sendable, Identifiable {
    /// Urban elevated viaducts and dense city rail corridors.
    case urbanElevated = "urbanElevated"
    /// High-speed rail viaducts and major intercity hubs.
    case highSpeedRail = "highSpeedRail"
    /// Multi-track stabling yards and rolling-stock depots.
    case depotYard = "depotYard"
    /// Historic railway architecture, roundhouses, and cultural landmarks.
    case heritageLandmark = "heritageLandmark"
    /// Mountain branch lines and river-gorge rail corridors.
    case mountainValley = "mountainValley"
    /// Coastal harbor skylines and Arctic snowfields.
    case harborAndSnow = "harborAndSnow"

    public var id: String { rawValue }

    /// Canonical deterministic ordering.
    public var sortOrder: Int {
        switch self {
        case .urbanElevated: 0
        case .highSpeedRail: 1
        case .depotYard: 2
        case .heritageLandmark: 3
        case .mountainValley: 4
        case .harborAndSnow: 5
        }
    }

    /// Neutral localization key for this category.
    public var labelKey: String {
        switch self {
        case .urbanElevated: "scenic.category.urban_elevated"
        case .highSpeedRail: "scenic.category.high_speed_rail"
        case .depotYard: "scenic.category.depot_yard"
        case .heritageLandmark: "scenic.category.heritage_landmark"
        case .mountainValley: "scenic.category.mountain_valley"
        case .harborAndSnow: "scenic.category.harbor_and_snow"
        }
    }

    /// SF Symbol name representing this scenic category.
    public var symbolName: String {
        switch self {
        case .urbanElevated: "building.2.fill"
        case .highSpeedRail: "bolt.horizontal.fill"
        case .depotYard: "square.grid.3x3.fill"
        case .heritageLandmark: "building.columns.fill"
        case .mountainValley: "mountain.2.fill"
        case .harborAndSnow: "snowflake"
        }
    }

    /// Pure-data trilingual label.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .urbanElevated:
            switch language {
            case .traditionalChinese: "都會高架"
            case .english: "Urban Elevated"
            case .japanese: "都市高架"
            }
        case .highSpeedRail:
            switch language {
            case .traditionalChinese: "高速鐵道"
            case .english: "High-Speed Rail"
            case .japanese: "高速鉄道"
            }
        case .depotYard:
            switch language {
            case .traditionalChinese: "機廠基地"
            case .english: "Depot & Yard"
            case .japanese: "車両基地"
            }
        case .heritageLandmark:
            switch language {
            case .traditionalChinese: "古蹟地標"
            case .english: "Heritage & Landmarks"
            case .japanese: "歴史・名所"
            }
        case .mountainValley:
            switch language {
            case .traditionalChinese: "山谷支線"
            case .english: "Mountain Valley"
            case .japanese: "山間渓谷"
            }
        case .harborAndSnow:
            switch language {
            case .traditionalChinese: "海港雪原"
            case .english: "Harbor & Snow"
            case .japanese: "港湾・雪原"
            }
        }
    }
}

/// Safe, clamped 3D camera framing pose for scenic presets.
///
/// Uses the same angle conventions as ``Map3DCamera`` and
/// ``Map3DScreenshotView``:
/// - `distanceMeters` is clamped to ``safeDistanceRange``
///   (`Map3DCamera.nearest...Map3DCamera.farthest`, 60–12,000 m).
/// - `bearingDegrees` (clockwise from geographic north) is wrapped into
///   `[0, 360)`.
/// - `pitchDegrees` (tilt from straight down, where `0°` is nadir) is clamped
///   to ``safePitchDegreesRange`` (`0°...60°`; two fingers lean further,
///   ``Map3DCamera/mostLean``) so the eye always remains at least 30 m above
///   target ground (`60 * cos(60°) = 30 m == PhotoSpots.skylineClearance`)
///   and within full shadow and ground-draw reach without clipping the
///   horizon or piercing terrain.
public struct Map3DScenicCameraPose: Equatable, Hashable, Codable, Sendable {
    public static let defaultDistanceMeters: Double = 450
    public static let defaultBearingDegrees: Double = 0
    public static let defaultPitchDegrees: Double = 38

    /// Legal zoom distance range aligned with ``Map3DCamera/nearest`` and
    /// ``Map3DCamera/farthest`` (60–12,000 m).
    public static let safeDistanceRange: ClosedRange<Double> =
        Double(Map3DCamera.nearest)...Double(Map3DCamera.farthest)

    /// Legal tilt range from straight down (`0°`) to `60°`, preventing
    /// terrain clipping and horizon over-tilt. Decision 1913 let two fingers
    /// lean the map to 80° (``Map3DCamera/mostLean``); the presets stay here.
    public static let safePitchDegreesRange: ClosedRange<Double> = 0.0...60.0

    /// Guaranteed minimum eye elevation above the target point after clamping:
    /// `60 m * cos(60°) = 30 m`.
    public static let minimumSafeEyeAltitudeMeters: Double =
        safeDistanceRange.lowerBound * cos(safePitchDegreesRange.upperBound * .pi / 180.0)

    public let distanceMeters: Double
    public let bearingDegrees: Double
    public let pitchDegrees: Double

    /// Creates a camera pose clamped to legal safe ranges.
    public init(distanceMeters: Double, bearingDegrees: Double, pitchDegrees: Double) {
        self.distanceMeters = Self.clampDistance(distanceMeters)
        self.bearingDegrees = Self.normalizeBearing(bearingDegrees)
        self.pitchDegrees = Self.clampPitch(pitchDegrees)
    }

    /// Clamps raw camera framing values into a safe ``Map3DScenicCameraPose``.
    public static func clamped(
        distanceMeters: Double,
        bearingDegrees: Double,
        pitchDegrees: Double
    ) -> Map3DScenicCameraPose {
        Map3DScenicCameraPose(
            distanceMeters: distanceMeters,
            bearingDegrees: bearingDegrees,
            pitchDegrees: pitchDegrees
        )
    }

    /// Clamps `meters` into ``safeDistanceRange`` (`NaN` falls back to
    /// ``defaultDistanceMeters``).
    public static func clampDistance(_ meters: Double) -> Double {
        guard !meters.isNaN else { return defaultDistanceMeters }
        return min(max(meters, safeDistanceRange.lowerBound), safeDistanceRange.upperBound)
    }

    /// Normalizes `degrees` clockwise from north into `[0, 360)` (non-finite
    /// values fall back to ``defaultBearingDegrees``).
    public static func normalizeBearing(_ degrees: Double) -> Double {
        guard degrees.isFinite else { return defaultBearingDegrees }
        var wrapped = degrees.truncatingRemainder(dividingBy: 360.0)
        if wrapped < 0 { wrapped += 360.0 }
        if wrapped >= 360.0 || wrapped == 0 { wrapped = 0.0 }
        return wrapped
    }

    /// Clamps `degrees` from straight down into ``safePitchDegreesRange``
    /// (`NaN` falls back to ``defaultPitchDegrees``).
    public static func clampPitch(_ degrees: Double) -> Double {
        guard !degrees.isNaN else { return defaultPitchDegrees }
        return min(max(degrees, safePitchDegreesRange.lowerBound), safePitchDegreesRange.upperBound)
    }

    /// Clockwise bearing from geographic north in radians (`0..<2π`).
    public var bearingRadians: Double { bearingDegrees * .pi / 180.0 }

    /// Pitch tilt from straight down in radians (`0...π/3`).
    public var pitchRadians: Double { pitchDegrees * .pi / 180.0 }

    /// Vertical height of the eye above the target point, in metres.
    public var eyeAltitudeAboveTargetMeters: Double { distanceMeters * cos(pitchRadians) }

    /// Horizontal offset of the eye behind the target point, in metres.
    public var horizontalOffsetMeters: Double { distanceMeters * sin(pitchRadians) }

    /// Formats this pose as `"distance,bearing,pitch"` compatible with
    /// ``Map3DScreenshotView``.
    public var screenshotViewArgument: String {
        "\(Int(distanceMeters.rounded())),\(Int(bearingDegrees.rounded())),\(Int(pitchDegrees.rounded()))"
    }

    /// Builds a ``Map3DCamera`` looking at `target` using this clamped pose.
    ///
    /// When `ground` is provided, lifts `target.y` onto terrain if below it
    /// and steps `pitch` toward straight down in `2°` increments (mirroring
    /// ``PhotoLensPreset/camera(framing:ground:)``) until the eye stands at
    /// least `minimumEyeClearance` metres above `ground(eye.x, eye.z)`.
    public func camera(
        lookingAt target: Map3DPoint,
        viewport: (width: Float, height: Float) = (390, 844),
        minimumEyeClearance: Float = PhotoSpots.skylineClearance,
        ground: ((_ x: Float, _ z: Float) -> Float)? = nil
    ) -> Map3DCamera {
        let safeTargetX = target.x.isFinite ? target.x : 0
        let safeTargetY = target.y.isFinite ? target.y : 0
        let safeTargetZ = target.z.isFinite ? target.z : 0
        let safeWidth = viewport.width.isFinite && viewport.width > 0 ? viewport.width : 390
        let safeHeight = viewport.height.isFinite && viewport.height > 0 ? viewport.height : 844
        let clearance = minimumEyeClearance.isFinite && minimumEyeClearance >= 0
            ? minimumEyeClearance
            : PhotoSpots.skylineClearance

        var resolvedTarget = Map3DPoint(safeTargetX, safeTargetY, safeTargetZ)
        if let ground {
            let groundAtTarget = ground(resolvedTarget.x, resolvedTarget.z)
            if groundAtTarget.isFinite {
                resolvedTarget.y = max(resolvedTarget.y, groundAtTarget)
            }
        }

        var camera = Map3DCamera(
            target: resolvedTarget,
            distance: Float(distanceMeters),
            heading: Float(bearingRadians),
            viewport: (safeWidth, safeHeight)
        )
        var tilt = Float(pitchRadians)
        camera.pitch = tilt
        camera.lean = 0
        camera.roll = 0

        if let ground {
            let step: Float = 2 * .pi / 180
            while tilt > 0 {
                let eye = camera.eye
                let groundUnderEye = ground(eye.x, eye.z)
                if !groundUnderEye.isFinite || eye.y >= groundUnderEye + clearance {
                    break
                }
                tilt = max(tilt - step, 0)
                camera.pitch = tilt
            }
            let eye = camera.eye
            let groundUnderEye = ground(eye.x, eye.z)
            if groundUnderEye.isFinite, eye.y < groundUnderEye + clearance {
                let needed = (groundUnderEye + clearance) - camera.target.y
                camera.distance = min(max(needed, Map3DCamera.nearest), Map3DCamera.farthest)
            }
        }

        return camera
    }
}

/// Curated 3D real-world scenic camera preset (Decision 1661).
///
/// Immutable value record describing a real-world geographic focus point,
/// camera framing, suggested lighting mood, corner-minimap default, neutral
/// localization keys, landscape category, and trilingual pure-data copy.
public struct Map3DScenicPreset: Identifiable, Equatable, Hashable, Codable, Sendable {
    public let id: String
    public let mapID: Map3DScenicMapID
    public let sortOrder: Int
    public let latitude: Double
    public let longitude: Double
    /// Camera distance from target in metres.
    public let distanceMeters: Double
    /// Clockwise bearing from geographic north in degrees (`0..<360`).
    public let bearingDegrees: Double
    /// Camera tilt from straight down in degrees (`0...60`).
    public let pitchDegrees: Double
    public let suggestedTimeOfDay: Map3DScenicTimeOfDay
    /// Whether this panoramic framing pairs well with the 3D corner minimap
    /// FOV cone visible by default (Decision 1648).
    public let showsMinimapByDefault: Bool
    /// Neutral localization key for the preset title.
    public let titleKey: String
    /// Neutral localization key for the preset description.
    public let descriptionKey: String
    public let category: Map3DScenicCategory
    public let titleZH: String
    public let titleEN: String
    public let titleJA: String
    public let descriptionZH: String
    public let descriptionEN: String
    public let descriptionJA: String

    public init(
        id: String,
        mapID: Map3DScenicMapID,
        sortOrder: Int,
        latitude: Double,
        longitude: Double,
        distanceMeters: Double,
        bearingDegrees: Double,
        pitchDegrees: Double,
        suggestedTimeOfDay: Map3DScenicTimeOfDay,
        showsMinimapByDefault: Bool,
        titleKey: String,
        descriptionKey: String,
        category: Map3DScenicCategory,
        titleZH: String,
        titleEN: String,
        titleJA: String,
        descriptionZH: String,
        descriptionEN: String,
        descriptionJA: String
    ) {
        self.id = id
        self.mapID = mapID
        self.sortOrder = sortOrder
        self.latitude = latitude
        self.longitude = longitude
        self.distanceMeters = distanceMeters
        self.bearingDegrees = bearingDegrees
        self.pitchDegrees = pitchDegrees
        self.suggestedTimeOfDay = suggestedTimeOfDay
        self.showsMinimapByDefault = showsMinimapByDefault
        self.titleKey = titleKey
        self.descriptionKey = descriptionKey
        self.category = category
        self.titleZH = titleZH
        self.titleEN = titleEN
        self.titleJA = titleJA
        self.descriptionZH = descriptionZH
        self.descriptionEN = descriptionEN
        self.descriptionJA = descriptionJA
    }

    /// Geographic focus point as a ``RealRailways/Coordinate``.
    public var coordinate: RealRailways.Coordinate {
        RealRailways.Coordinate(latitude: latitude, longitude: longitude)
    }

    /// Safe, clamped camera pose derived from this preset's parameters.
    public var clampedCameraPose: Map3DScenicCameraPose {
        Map3DScenicCameraPose.clamped(
            distanceMeters: distanceMeters,
            bearingDegrees: bearingDegrees,
            pitchDegrees: pitchDegrees
        )
    }

    /// Whether `(latitude, longitude)` falls inside ``mapID``'s geographic extent.
    public var isWithinMapExtent: Bool {
        mapID.contains(latitude: latitude, longitude: longitude)
    }

    /// Whether the stored raw camera parameters already satisfy all safe
    /// camera bounds without clamping.
    public var isCameraSafe: Bool {
        distanceMeters.isFinite
            && Map3DScenicCameraPose.safeDistanceRange.contains(distanceMeters)
            && bearingDegrees.isFinite
            && bearingDegrees >= 0.0
            && bearingDegrees < 360.0
            && pitchDegrees.isFinite
            && Map3DScenicCameraPose.safePitchDegreesRange.contains(pitchDegrees)
    }

    /// Returns a copy of this preset whose camera framing parameters are
    /// clamped into ``Map3DScenicCameraPose``'s legal safe ranges.
    public func clamped() -> Map3DScenicPreset {
        let pose = clampedCameraPose
        return Map3DScenicPreset(
            id: id,
            mapID: mapID,
            sortOrder: sortOrder,
            latitude: latitude,
            longitude: longitude,
            distanceMeters: pose.distanceMeters,
            bearingDegrees: pose.bearingDegrees,
            pitchDegrees: pose.pitchDegrees,
            suggestedTimeOfDay: suggestedTimeOfDay,
            showsMinimapByDefault: showsMinimapByDefault,
            titleKey: titleKey,
            descriptionKey: descriptionKey,
            category: category,
            titleZH: titleZH,
            titleEN: titleEN,
            titleJA: titleJA,
            descriptionZH: descriptionZH,
            descriptionEN: descriptionEN,
            descriptionJA: descriptionJA
        )
    }

    /// Pure-data trilingual preset title.
    public func title(in language: DisplayLanguage) -> String {
        switch language {
        case .traditionalChinese: titleZH
        case .english: titleEN
        case .japanese: titleJA
        }
    }

    /// Pure-data trilingual scenic description.
    public func description(in language: DisplayLanguage) -> String {
        switch language {
        case .traditionalChinese: descriptionZH
        case .english: descriptionEN
        case .japanese: descriptionJA
        }
    }

    /// Whether this preset's coordinates project inside `world`'s active bounds.
    public func isWithinWorld(_ world: GameWorld) -> Bool {
        guard latitude.isFinite, longitude.isFinite, let frame = RealWorldFrame(world: world) else {
            return false
        }
        let point = frame.worldPosition(latitude: latitude, longitude: longitude)
        let region = WorldRegion(bounds: world.bounds)
        return point.x >= region.minX && point.x <= region.maxX
            && point.y >= region.minY && point.y <= region.maxY
    }

    /// Builds a clamped ``CameraSpot`` in `frame` suitable for 3D camera
    /// flights or bookmark saving.
    public func cameraSpot(in frame: RealWorldFrame, language: DisplayLanguage) -> CameraSpot {
        let pose = clampedCameraPose
        let point = frame.worldPosition(latitude: latitude, longitude: longitude)
        return CameraSpot(
            name: title(in: language),
            worldX: point.x,
            worldY: point.y,
            targetElevation: 0,
            distance: pose.distanceMeters,
            heading: pose.bearingRadians,
            pitch: pose.pitchRadians,
            lean: 0,
            savedIn3D: true
        )
    }

    /// Builds a terrain-cleared ``Map3DCamera`` looking at `target`.
    public func camera(
        lookingAt target: Map3DPoint,
        viewport: (width: Float, height: Float) = (390, 844),
        minimumEyeClearance: Float = PhotoSpots.skylineClearance,
        ground: ((_ x: Float, _ z: Float) -> Float)? = nil
    ) -> Map3DCamera {
        clampedCameraPose.camera(
            lookingAt: target,
            viewport: viewport,
            minimumEyeClearance: minimumEyeClearance,
            ground: ground
        )
    }

    /// Projects this preset onto `scene`'s drawn ground in `world` and returns
    /// a terrain-cleared ``Map3DCamera``, or `nil` on a blank map.
    public func camera(
        in scene: Map3DScene,
        of world: GameWorld,
        viewport: (width: Float, height: Float) = (390, 844),
        minimumEyeClearance: Float = PhotoSpots.skylineClearance
    ) -> Map3DCamera? {
        guard latitude.isFinite, longitude.isFinite, let frame = RealWorldFrame(world: world) else {
            return nil
        }
        let worldPoint = frame.worldPosition(latitude: latitude, longitude: longitude)
        let flat = scene.point(worldX: worldPoint.x, worldY: worldPoint.y, height: 0)
        let groundHeight = scene.drawnGround.height(x: flat.x, z: flat.z, world: world)
        let target = Map3DPoint(flat.x, groundHeight, flat.z)
        return clampedCameraPose.camera(
            lookingAt: target,
            viewport: viewport,
            minimumEyeClearance: minimumEyeClearance
        ) { x, z in
            scene.drawnGround.height(x: x, z: z, world: world)
        }
    }
}

/// Official catalog of curated 3D real-world scenic camera presets
/// (Decision 1661).
///
/// Covers all five currently shipped real-world maps (`taiwan`, `hongKong`,
/// `fukuoka`, `kansai`, `rovaniemi`) with 12 verified presets, safe camera
/// clamping, lookup, filtering, and deterministic sorting APIs.
public enum Map3DScenicPresetCatalog {
    /// Deterministic ordering keys for ``sorted(_:by:)``.
    public enum SortOrder: String, CaseIterable, Hashable, Sendable {
        /// Canonical catalog order (`(mapID.sortOrder, sortOrder, id)`).
        case canonical
        /// Lexicographical preset ID order.
        case identifier
        /// Closest camera distance first, breaking ties canonically.
        case distanceAscending
        /// North-to-south latitude order, breaking ties by longitude and ID.
        case latitudeDescending
        /// Grouped by ``Map3DScenicCategory/sortOrder``, then canonical order.
        case category
    }

    /// Complete official catalog of 12 curated 3D scenic camera presets across
    /// all five open real-world maps, in canonical deterministic order.
    public static let all: [Map3DScenicPreset] = [
        // MARK: Taiwan (6)
        Map3DScenicPreset(
            id: "tw-taipei-elevated",
            mapID: .taiwan,
            sortOrder: 10,
            latitude: 25.04804,
            longitude: 121.51703,
            distanceMeters: 600,
            bearingDegrees: 215,
            pitchDegrees: 40,
            suggestedTimeOfDay: .clearDay,
            showsMinimapByDefault: true,
            titleKey: "scenic.preset.tw_taipei_elevated.title",
            descriptionKey: "scenic.preset.tw_taipei_elevated.description",
            category: .urbanElevated,
            titleZH: "臺北都會高架走廊",
            titleEN: "Taipei Urban Elevated Corridor",
            titleJA: "台北都市高架回廊",
            descriptionZH: "從高空斜角俯瞰臺北都會核心高架與站場廊道，呈現多線匯流與城市天際線層次。",
            descriptionEN: "Oblique aerial overview of Taipei's central urban rail corridor, framing dense multi-track junctions and city blocks.",
            descriptionJA: "台北都心の高架回廊と多線駅構内を斜め上空から一望し、都市の街並みと線路網を捉えます。"
        ),
        Map3DScenicPreset(
            id: "tw-zuoying-high-speed",
            mapID: .taiwan,
            sortOrder: 20,
            latitude: 22.68721,
            longitude: 120.30767,
            distanceMeters: 340,
            bearingDegrees: 210,
            pitchDegrees: 34,
            suggestedTimeOfDay: .clearDay,
            showsMinimapByDefault: false,
            titleKey: "scenic.preset.tw_zuoying_high_speed.title",
            descriptionKey: "scenic.preset.tw_zuoying_high_speed.description",
            category: .highSpeedRail,
            titleZH: "左營高速鐵道都會廊道",
            titleEN: "Zuoying High-Speed Rail Corridor",
            titleJA: "左営高速鉄道回廊",
            descriptionZH: "俯瞰左營南段高速鐵道高架橋匯入都會街區，遠方山陵與寬闊站場一次入鏡。",
            descriptionEN: "High-angle view of the southern high-speed viaduct curving into Zuoying's urban basin against coastal hills.",
            descriptionJA: "左営南側の高速鉄道高架が都市部へ合流する景観を、背後の山並みとともに俯瞰します。"
        ),
        Map3DScenicPreset(
            id: "tw-pingtung-viaduct",
            mapID: .taiwan,
            sortOrder: 30,
            latitude: 22.66888,
            longitude: 120.48613,
            distanceMeters: 260,
            bearingDegrees: 145,
            pitchDegrees: 36,
            suggestedTimeOfDay: .clearDay,
            showsMinimapByDefault: false,
            titleKey: "scenic.preset.tw_pingtung_viaduct.title",
            descriptionKey: "scenic.preset.tw_pingtung_viaduct.description",
            category: .urbanElevated,
            titleZH: "屏東高架站場與市鎮",
            titleEN: "Pingtung Elevated Station & Town",
            titleJA: "屏東高架駅と市街",
            descriptionZH: "貼近屏東高架站場與市鎮街廓，捕捉雙線高架月台交會與南國城鎮風貌。",
            descriptionEN: "Mid-range elevated view over Pingtung's viaduct station, framing double-track platforms above town rooftops.",
            descriptionJA: "屏東の高架駅と市街地を中景で捉え、複線高架ホームと南国の街並みを見渡します。"
        ),
        Map3DScenicPreset(
            id: "tw-chaozhou-depot",
            mapID: .taiwan,
            sortOrder: 40,
            latitude: 22.56984,
            longitude: 120.53806,
            distanceMeters: 450,
            bearingDegrees: 110,
            pitchDegrees: 42,
            suggestedTimeOfDay: .clearDay,
            showsMinimapByDefault: false,
            titleKey: "scenic.preset.tw_chaozhou_depot.title",
            descriptionKey: "scenic.preset.tw_chaozhou_depot.description",
            category: .depotYard,
            titleZH: "潮州車站與十二股車輛基地",
            titleEN: "Chaozhou Station & 12-Track Depot",
            titleJA: "潮州駅と12線車両基地",
            descriptionZH: "鳥瞰潮州站以北岔口與十二股並列車輛基地全貌，清晰展現進出庫與調度配線。",
            descriptionEN: "Overview spanning the Chaozhou turnout junction and its 12-track stabling yard, highlighting depot leads and switches.",
            descriptionJA: "潮州駅北側の分岐部と12線並列の車両基地全景を見渡し、出入庫配線を明瞭に捉えます。"
        ),
        Map3DScenicPreset(
            id: "tw-changhua-roundhouse",
            mapID: .taiwan,
            sortOrder: 50,
            latitude: 24.08580,
            longitude: 120.53840,
            distanceMeters: 220,
            bearingDegrees: 210,
            pitchDegrees: 42,
            suggestedTimeOfDay: .dusk,
            showsMinimapByDefault: false,
            titleKey: "scenic.preset.tw_changhua_roundhouse.title",
            descriptionKey: "scenic.preset.tw_changhua_roundhouse.description",
            category: .heritageLandmark,
            titleZH: "彰化扇形車庫與轉車盤",
            titleEN: "Changhua Roundhouse & Turntable",
            titleJA: "彰化扇形庫と転車台",
            descriptionZH: "黃昏斜光映照彰化扇形車庫與放射狀轉車盤股道，呈現經典機務古蹟構圖。",
            descriptionEN: "Golden-hour view over Changhua's radial roundhouse bays and central turntable tracks.",
            descriptionJA: "夕暮れの斜光に映える彰化扇形庫と放射状の転車台線路を捉える歴史的名景です。"
        ),
        Map3DScenicPreset(
            id: "tw-pingxi-mountain",
            mapID: .taiwan,
            sortOrder: 60,
            latitude: 25.04111,
            longitude: 121.77514,
            distanceMeters: 380,
            bearingDegrees: 120,
            pitchDegrees: 44,
            suggestedTimeOfDay: .clearDay,
            showsMinimapByDefault: false,
            titleKey: "scenic.preset.tw_pingxi_mountain.title",
            descriptionKey: "scenic.preset.tw_pingxi_mountain.description",
            category: .mountainValley,
            titleZH: "平溪十分山線河谷",
            titleEN: "Pingxi Shifen Mountain Valley",
            titleJA: "平渓・十分渓谷山線",
            descriptionZH: "沿基隆河谷俯瞰平溪十分山線鐵道，單線軌道貼著山城屋簷與溪谷緩行。",
            descriptionEN: "Mountain-valley framing along the Pingxi single-track corridor winding past riverside rooftops in Shifen.",
            descriptionJA: "基隆河渓谷に沿って走る平渓・十分の単線山岳回廊と山間の家並みを俯瞰します。"
        ),

        // MARK: Hong Kong (1)
        Map3DScenicPreset(
            id: "hk-victoria-harbour",
            mapID: .hongKong,
            sortOrder: 10,
            latitude: 22.30490,
            longitude: 114.16150,
            distanceMeters: 1100,
            bearingDegrees: 165,
            pitchDegrees: 38,
            suggestedTimeOfDay: .night,
            showsMinimapByDefault: true,
            titleKey: "scenic.preset.hk_victoria_harbour.title",
            descriptionKey: "scenic.preset.hk_victoria_harbour.description",
            category: .harborAndSnow,
            titleZH: "九龍與維多利亞港岸線",
            titleEN: "Kowloon & Victoria Harbour Shoreline",
            titleJA: "九龍・ビクトリア港沿岸",
            descriptionZH: "由九龍南望維多利亞港兩岸立體摩天樓與跨海軌道岸線，適合展現都會夜色全景。",
            descriptionEN: "Wide harbor panorama from Kowloon across Victoria Harbour's vertical skyline and cross-harbor rail shoreline.",
            descriptionJA: "九龍からビクトリア港両岸の高層ビル群と沿岸鉄道網を一望する夜景パノラマです。"
        ),

        // MARK: Kyushu & Yamaguchi (2)
        Map3DScenicPreset(
            id: "kyushu-hakata-corridor",
            mapID: .fukuoka,
            sortOrder: 10,
            latitude: 33.58970,
            longitude: 130.42070,
            distanceMeters: 540,
            bearingDegrees: 20,
            pitchDegrees: 40,
            suggestedTimeOfDay: .dusk,
            showsMinimapByDefault: true,
            titleKey: "scenic.preset.kyushu_hakata_corridor.title",
            descriptionKey: "scenic.preset.kyushu_hakata_corridor.description",
            category: .highSpeedRail,
            titleZH: "博多高速鐵道都會樞紐",
            titleEN: "Hakata High-Speed Rail Hub",
            titleJA: "博多高速鉄道ターミナル",
            descriptionZH: "俯瞰博多高速鐵道與都會幹線匯流廊道，黃昏暖光襯托九州玄關多層次股道。",
            descriptionEN: "Dusk overview of Hakata's high-speed and regional rail hub, framing multi-level tracks across the city center.",
            descriptionJA: "博多の高速鉄道と都市幹線が集う多層線路網を、夕暮れの光の中で見渡す俯瞰アングルです。"
        ),
        Map3DScenicPreset(
            id: "kyushu-kumamoto-station",
            mapID: .fukuoka,
            sortOrder: 20,
            latitude: 32.78990,
            longitude: 130.68850,
            distanceMeters: 150,
            bearingDegrees: 215,
            pitchDegrees: 35,
            suggestedTimeOfDay: .clearDay,
            showsMinimapByDefault: false,
            titleKey: "scenic.preset.kyushu_kumamoto_station.title",
            descriptionKey: "scenic.preset.kyushu_kumamoto_station.description",
            category: .heritageLandmark,
            titleZH: "熊本站前與城下路面電車",
            titleEN: "Kumamoto Station & Castle Tramway",
            titleJA: "熊本駅前と城下路面電車",
            descriptionZH: "以近中景斜角欣賞熊本站房立面、月台停靠列車與站前城下路面電車街景。",
            descriptionEN: "Three-quarter front framing of Kumamoto Station, platform tracks, and streetcars along the castle-town avenue.",
            descriptionJA: "熊本駅舎正面とホームの列車、駅前の城下町を走る路面電車を斜め前方の近中景で捉えます。"
        ),

        // MARK: Kansai (2)
        Map3DScenicPreset(
            id: "kansai-osaka-umeda",
            mapID: .kansai,
            sortOrder: 10,
            latitude: 34.70190,
            longitude: 135.49590,
            distanceMeters: 520,
            bearingDegrees: 35,
            pitchDegrees: 42,
            suggestedTimeOfDay: .clearDay,
            showsMinimapByDefault: true,
            titleKey: "scenic.preset.kansai_osaka_umeda.title",
            descriptionKey: "scenic.preset.kansai_osaka_umeda.description",
            category: .urbanElevated,
            titleZH: "大阪梅田都會高架廊道",
            titleEN: "Osaka Umeda Elevated Corridor",
            titleJA: "大阪・梅田都市高架回廊",
            descriptionZH: "晴空鳥瞰大阪梅田多線高架與都會核心路網，適合搭配角落小地圖展現全景巡航。",
            descriptionEN: "Clear daylight overview of Osaka's Umeda elevated rail corridor and dense downtown network.",
            descriptionJA: "大阪・梅田の多線高架回廊と都心ネットワークを快晴の俯瞰アングルで一望します。"
        ),
        Map3DScenicPreset(
            id: "kansai-kyoto-toji",
            mapID: .kansai,
            sortOrder: 20,
            latitude: 34.97987,
            longitude: 135.74872,
            distanceMeters: 360,
            bearingDegrees: 195,
            pitchDegrees: 38,
            suggestedTimeOfDay: .dusk,
            showsMinimapByDefault: false,
            titleKey: "scenic.preset.kansai_kyoto_toji.title",
            descriptionKey: "scenic.preset.kansai_kyoto_toji.description",
            category: .heritageLandmark,
            titleZH: "京都東寺五重塔鐵道走廊",
            titleEN: "Kyoto Toji Five-Story Pagoda Corridor",
            titleJA: "京都・東寺五重塔沿線",
            descriptionZH: "黃昏暖光下取景京都東寺五重塔與周邊東西向鐵道廊道，古剎剪影與現代軌道相映。",
            descriptionEN: "Warm sunset framing pairing Kyoto's five-storied pagoda at Toji with the adjacent east-west railway corridor.",
            descriptionJA: "夕陽に浮かぶ京都・東寺五重塔のシルエットと隣接する東西鉄道回廊を収める構図です。"
        ),

        // MARK: Rovaniemi (1)
        Map3DScenicPreset(
            id: "fi-rovaniemi-snowfield",
            mapID: .rovaniemi,
            sortOrder: 10,
            latitude: 66.49720,
            longitude: 25.70640,
            distanceMeters: 420,
            bearingDegrees: 45,
            pitchDegrees: 38,
            suggestedTimeOfDay: .clearDay,
            showsMinimapByDefault: false,
            titleKey: "scenic.preset.fi_rovaniemi_snowfield.title",
            descriptionKey: "scenic.preset.fi_rovaniemi_snowfield.description",
            category: .harborAndSnow,
            titleZH: "羅瓦涅米極圈雪原與鐵橋",
            titleEN: "Rovaniemi Arctic Snowfield & Bridge",
            titleJA: "ロヴァニエミ北極圏雪原と鉄橋",
            descriptionZH: "北極圈拉普蘭雪白站場與跨河鐵橋全景，展現極地針葉林與遼闊單線鐵道風光。",
            descriptionEN: "Crisp Lapland overview of Rovaniemi's snow-covered yard, conifer forest, and river rail bridge near the Arctic Circle.",
            descriptionJA: "北極圏ラップランドの雪に覆われたロヴァニエミ駅構内と針葉樹林・鉄橋を一望します。"
        ),
    ]

    /// Pre-indexed O(1) lookup table keyed by ``Map3DScenicPreset/id``.
    private static let byID: [String: Map3DScenicPreset] = Dictionary(
        uniqueKeysWithValues: all.map { ($0.id, $0) }
    )

    /// Shipped real-world map IDs covered by ``all``, in canonical order.
    public static var coveredMapIDs: [Map3DScenicMapID] {
        let covered = Set(all.map(\.mapID))
        return Map3DScenicMapID.allCases.filter { covered.contains($0) }
    }

    /// Returns the official preset matching `id`, or `nil` if unknown.
    public static func preset(id: String) -> Map3DScenicPreset? {
        byID[id]
    }

    /// Returns presets for `mapID`, optionally filtered by `category`,
    /// `timeOfDay`, or `minimapOnly`, in deterministic canonical order.
    public static func presets(
        for mapID: Map3DScenicMapID,
        category: Map3DScenicCategory? = nil,
        timeOfDay: Map3DScenicTimeOfDay? = nil,
        minimapOnly: Bool = false
    ) -> [Map3DScenicPreset] {
        let filtered = all.filter { preset in
            preset.mapID == mapID
                && (category == nil || preset.category == category)
                && (timeOfDay == nil || preset.suggestedTimeOfDay == timeOfDay)
                && (!minimapOnly || preset.showsMinimapByDefault)
        }
        return sorted(filtered, by: .canonical)
    }

    /// Returns presets for a string `mapKey` (`"taiwan"`, `"hongKong"`,
    /// `"fukuoka"`, `"kansai"`, `"rovaniemi"`, or recognized aliases).
    public static func presets(
        forMapKey mapKey: String,
        category: Map3DScenicCategory? = nil,
        timeOfDay: Map3DScenicTimeOfDay? = nil,
        minimapOnly: Bool = false
    ) -> [Map3DScenicPreset] {
        guard let mapID = Map3DScenicMapID(mapKey: mapKey) else { return [] }
        return presets(for: mapID, category: category, timeOfDay: timeOfDay, minimapOnly: minimapOnly)
    }

    /// Returns presets for an ``OverseasMap`` in deterministic canonical order;
    /// none for one not open yet.
    public static func presets(
        forOverseas overseasMap: OverseasMap,
        category: Map3DScenicCategory? = nil,
        timeOfDay: Map3DScenicTimeOfDay? = nil,
        minimapOnly: Bool = false
    ) -> [Map3DScenicPreset] {
        guard let mapID = Map3DScenicMapID(overseasMap) else { return [] }
        return presets(
            for: mapID,
            category: category,
            timeOfDay: timeOfDay,
            minimapOnly: minimapOnly
        )
    }

    /// Returns presets for `world`'s detected real-world map, prioritizing
    /// presets whose coordinates fall inside `world`'s active bounds (or
    /// restricting strictly to in-bounds presets when `withinWorldBoundsOnly`
    /// is true). Returns an empty array on blank/unmapped worlds.
    public static func presets(
        for world: GameWorld,
        category: Map3DScenicCategory? = nil,
        withinWorldBoundsOnly: Bool = false
    ) -> [Map3DScenicPreset] {
        guard let mapID = Map3DScenicMapID.detect(for: world) else { return [] }
        let matching = presets(for: mapID, category: category)
        let onMap = matching.filter { $0.isWithinWorld(world) }
        if withinWorldBoundsOnly {
            return onMap
        }
        let offMap = matching.filter { !$0.isWithinWorld(world) }
        return onMap + offMap
    }

    /// Returns all official presets matching `category` across every open map,
    /// in deterministic canonical order.
    public static func presets(in category: Map3DScenicCategory) -> [Map3DScenicPreset] {
        sorted(all.filter { $0.category == category }, by: .canonical)
    }

    /// Deterministically sorts `presets` using total tie-broken ordering
    /// (every comparator ends with `lhs.id < rhs.id`).
    public static func sorted(
        _ presets: [Map3DScenicPreset],
        by order: SortOrder = .canonical
    ) -> [Map3DScenicPreset] {
        presets.sorted { lhs, rhs in
            switch order {
            case .canonical:
                if lhs.mapID.sortOrder != rhs.mapID.sortOrder {
                    return lhs.mapID.sortOrder < rhs.mapID.sortOrder
                }
                if lhs.sortOrder != rhs.sortOrder {
                    return lhs.sortOrder < rhs.sortOrder
                }
                return lhs.id < rhs.id
            case .identifier:
                return lhs.id < rhs.id
            case .distanceAscending:
                let ld = lhs.clampedCameraPose.distanceMeters
                let rd = rhs.clampedCameraPose.distanceMeters
                if ld != rd { return ld < rd }
                if lhs.mapID.sortOrder != rhs.mapID.sortOrder {
                    return lhs.mapID.sortOrder < rhs.mapID.sortOrder
                }
                if lhs.sortOrder != rhs.sortOrder {
                    return lhs.sortOrder < rhs.sortOrder
                }
                return lhs.id < rhs.id
            case .latitudeDescending:
                if lhs.latitude != rhs.latitude { return lhs.latitude > rhs.latitude }
                if lhs.longitude != rhs.longitude { return lhs.longitude < rhs.longitude }
                return lhs.id < rhs.id
            case .category:
                if lhs.category.sortOrder != rhs.category.sortOrder {
                    return lhs.category.sortOrder < rhs.category.sortOrder
                }
                if lhs.mapID.sortOrder != rhs.mapID.sortOrder {
                    return lhs.mapID.sortOrder < rhs.mapID.sortOrder
                }
                if lhs.sortOrder != rhs.sortOrder {
                    return lhs.sortOrder < rhs.sortOrder
                }
                return lhs.id < rhs.id
            }
        }
    }

    /// Clamps raw camera framing parameters into a safe
    /// ``Map3DScenicCameraPose`` that neither clips terrain nor over-tilts.
    public static func clampedPose(
        distanceMeters: Double,
        bearingDegrees: Double,
        pitchDegrees: Double
    ) -> Map3DScenicCameraPose {
        Map3DScenicCameraPose.clamped(
            distanceMeters: distanceMeters,
            bearingDegrees: bearingDegrees,
            pitchDegrees: pitchDegrees
        )
    }

    /// Clamps `preset`'s camera framing parameters into safe bounds.
    public static func clampedPreset(_ preset: Map3DScenicPreset) -> Map3DScenicPreset {
        preset.clamped()
    }

    /// Builds a terrain-cleared ``Map3DCamera`` for `preset` looking at
    /// `target`.
    public static func clampedCamera(
        for preset: Map3DScenicPreset,
        target: Map3DPoint,
        viewport: (width: Float, height: Float) = (390, 844),
        minimumEyeClearance: Float = PhotoSpots.skylineClearance,
        ground: ((_ x: Float, _ z: Float) -> Float)? = nil
    ) -> Map3DCamera {
        preset.camera(
            lookingAt: target,
            viewport: viewport,
            minimumEyeClearance: minimumEyeClearance,
            ground: ground
        )
    }
}
