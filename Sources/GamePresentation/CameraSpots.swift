import Foundation
import GameCore

// Decision 1081 (FUSE-CAMERA-SPOTS): player-saved camera viewpoint bookmarks
// (up to 10 per map) shared between the 3D map, Photo Mode and the 2D map.
// Stored purely in presentation-layer UserDefaults keyed by map; GameCore and
// save files never read or write them.

/// A saved camera viewpoint bookmark on a map (decision 1081).
public struct CameraSpot: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    /// Player-visible name (defaults to the current place name or "Spot N").
    public var name: String
    /// Focused world X coordinate in world units (64 units per metre).
    public var worldX: Double
    /// Focused world Y coordinate in world units (64 units per metre).
    public var worldY: Double
    /// Focused target elevation in metres (used by 3D cameras; 0 for 2D).
    public var targetElevation: Double
    /// 3D camera distance from the target, in metres.
    public var distance: Double
    /// Optional 2D zoom level (points per 16 m ``MapScale/referenceLength``).
    /// Preserved directly when saved from 2D; derived via ``Map3DHandoff`` when
    /// absent.
    public var referenceSize: Double?
    /// Camera yaw in radians clockwise from north (`0` = north).
    public var heading: Double
    /// Optional explicit 3D tilt/pitch in radians from straight down (`nil`
    /// uses distance-driven tilt plus ``lean``).
    public var pitch: Double?
    /// Two-finger added 3D tilt in radians (`0...Map3DCamera.mostLean`).
    public var lean: Double
    /// Whether this spot was originally saved from the 3D map.
    public var savedIn3D: Bool
    /// Decision 1913: which rule ``lean`` was saved under, kept with the
    /// spot: ``currentLeanRule``, or none in a spot saved before it
    /// (``init(from:)``).
    private let leanRule: Int
    private static let currentLeanRule = 2

    public init(
        id: UUID = UUID(),
        name: String,
        worldX: Double,
        worldY: Double,
        targetElevation: Double = 0,
        distance: Double = 400,
        referenceSize: Double? = nil,
        heading: Double = 0,
        pitch: Double? = nil,
        lean: Double = 0,
        savedIn3D: Bool = true
    ) {
        self.id = id
        self.name = name
        self.worldX = worldX
        self.worldY = worldY
        self.targetElevation = targetElevation.isFinite ? targetElevation : 0
        let minDistance = Double(Map3DCamera.nearest)
        let maxDistance = Double(Map3DCamera.farthest)
        let safeDistance = distance.isFinite ? distance : 400
        self.distance = min(max(safeDistance, minDistance), maxDistance)
        if let referenceSize, referenceSize.isFinite, referenceSize > 0 {
            self.referenceSize = referenceSize
        } else {
            self.referenceSize = nil
        }
        let safeHeading = heading.isFinite ? heading : 0
        self.heading = Double(Map3DCamera.turnFromNorth(Float(safeHeading)))
        if let pitch, pitch.isFinite {
            let maxPitch = Double(PhotoSpots.skylineTilts.first ?? (80 * .pi / 180))
            self.pitch = min(max(pitch, 0), maxPitch)
        } else {
            self.pitch = nil
        }
        let safeLean = lean.isFinite ? lean : 0
        self.lean = min(max(safeLean, 0), Double(Map3DCamera.mostLean))
        self.savedIn3D = savedIn3D
        leanRule = Self.currentLeanRule
    }

    /// Decision 1913: a spot saved under decision 555's rule, whose lean
    /// counted only as far as the distance's own tilt (none from 800 m
    /// out) and stopped at 60°, gets the lean that shows the view it was
    /// saved with.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let distance = try values.decode(Double.self, forKey: .distance)
        var lean = try values.decode(Double.self, forKey: .lean)
        if try values.decodeIfPresent(Int.self, forKey: .leanRule) == nil {
            let own = Double(Map3DCamera.tilt(atDistance: Float(distance)))
            let shown = own + max(lean, 0) * own / Double(Map3DCamera.mostTilt)
            lean = min(shown, max(own, 60 * .pi / 180)) - own
        }
        self.init(
            id: try values.decode(UUID.self, forKey: .id),
            name: try values.decode(String.self, forKey: .name),
            worldX: try values.decode(Double.self, forKey: .worldX),
            worldY: try values.decode(Double.self, forKey: .worldY),
            targetElevation: try values.decode(Double.self, forKey: .targetElevation),
            distance: distance,
            referenceSize: try values.decodeIfPresent(Double.self, forKey: .referenceSize),
            heading: try values.decode(Double.self, forKey: .heading),
            pitch: try values.decodeIfPresent(Double.self, forKey: .pitch),
            lean: lean,
            savedIn3D: try values.decode(Bool.self, forKey: .savedIn3D)
        )
    }

    /// Captures a bookmark from the current 3D camera in `scene`.
    public static func capture(
        from camera: Map3DCamera,
        in scene: Map3DScene,
        name: String,
        id: UUID = UUID()
    ) -> CameraSpot {
        let worldPosition = scene.worldPosition(of: camera.target)
        let referenceSize = Map3DHandoff.referenceSize(
            distance: camera.distance,
            viewportHeight: Double(camera.viewport.height)
        )
        return CameraSpot(
            id: id,
            name: name,
            worldX: worldPosition.x,
            worldY: worldPosition.y,
            targetElevation: Double(camera.target.y),
            distance: Double(camera.distance),
            referenceSize: referenceSize,
            heading: Double(camera.heading),
            pitch: camera.pitch.map(Double.init),
            lean: Double(camera.lean),
            savedIn3D: true
        )
    }

    /// Captures a bookmark from the current 2D plan camera.
    public static func capture(
        from camera: PlanCamera,
        name: String,
        id: UUID = UUID()
    ) -> CameraSpot {
        let distance = Map3DHandoff.distance(
            referenceSize: camera.referenceSize,
            viewportHeight: camera.viewport.height
        )
        return CameraSpot(
            id: id,
            name: name,
            worldX: camera.centerX,
            worldY: camera.centerY,
            targetElevation: 0,
            distance: Double(distance),
            referenceSize: camera.referenceSize,
            heading: 0,
            pitch: nil,
            lean: 0,
            savedIn3D: false
        )
    }

    /// Builds a 3D camera aimed at `target` with this bookmark's distance,
    /// heading, pitch and lean, preserving `current`'s viewport.
    public func camera3D(from current: Map3DCamera, target: Map3DPoint) -> Map3DCamera {
        var goal = current
        goal.target = target
        goal.distance = min(max(Float(distance), Map3DCamera.nearest), Map3DCamera.farthest)
        goal.heading = Map3DCamera.turnFromNorth(Float(heading))
        goal.pitch = pitch.map(Float.init)
        goal.lean = min(max(Float(lean), 0), Map3DCamera.mostLean)
        goal.lens = nil
        goal.tiltsFrom = Map3DCamera.flatFrom
        return goal
    }

    /// Builds a 3D camera in `scene` for `world`, keeping the target at or
    /// above the drawn ground height so the camera never looks underground.
    public func camera3D(from current: Map3DCamera, in scene: Map3DScene, world: GameWorld) -> Map3DCamera {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        var target = scene.point(worldX: worldX, worldY: worldY, height: targetElevation * metre)
        let ground = scene.drawnGround.height(x: target.x, z: target.z, world: world)
        target.y = max(target.y, ground)
        return camera3D(from: current, target: target)
    }

    /// Builds a 2D plan camera centred on this bookmark's world coordinate and
    /// zoomed to match its saved zoom (or equivalent 3D distance).
    public func camera2D(from current: PlanCamera) -> PlanCamera {
        let centred = current.centered(atX: worldX, y: worldY)
        let desiredReferenceSize = referenceSize ?? Map3DHandoff.referenceSize(
            distance: Float(distance),
            viewportHeight: current.viewport.height
        )
        guard centred.referenceSize > 0, desiredReferenceSize.isFinite, desiredReferenceSize > 0 else {
            return centred
        }
        let anchor = ScreenPoint(x: centred.viewport.width / 2, y: centred.viewport.height / 2)
        return centred.zoomed(by: desiredReferenceSize / centred.referenceSize, around: anchor)
    }

    /// Compact subtitle describing the viewpoint's mode, distance and cardinal
    /// direction for the bookmark list.
    public func summaryText(in language: DisplayLanguage) -> String {
        guard savedIn3D else {
            return language.text("2D Map", "平面地圖")
        }
        let metres = Int(distance.rounded())
        let direction = Self.cardinalDirection(heading: heading, in: language)
        if metres >= 1_000 {
            let km = String(format: "%.1f", Double(metres) / 1_000.0)
            return "\(km) km · \(direction)"
        }
        return "\(metres) m · \(direction)"
    }

    /// Eight-way compass label for `heading` (radians clockwise from north).
    public static func cardinalDirection(heading: Double, in language: DisplayLanguage) -> String {
        let degrees = (heading * 180 / .pi).truncatingRemainder(dividingBy: 360)
        let normalized = degrees < 0 ? degrees + 360 : degrees
        let index = Int(((normalized + 22.5) / 45.0).truncatingRemainder(dividingBy: 8))
        switch index {
        case 0: return language.text("N", "北")
        case 1: return language.text("NE", "東北")
        case 2: return language.text("E", "東")
        case 3: return language.text("SE", "東南")
        case 4: return language.text("S", "南")
        case 5: return language.text("SW", "西南")
        case 6: return language.text("W", "西")
        default: return language.text("NW", "西北")
        }
    }
}

/// Manages per-map persistence and list mutations for ``CameraSpot`` bookmarks
/// in `UserDefaults` (decision 1081).
public enum CameraSpotStore {
    /// Maximum number of saved camera spots allowed per map.
    public static let maximumSpots = 10
    /// `UserDefaults` key prefix for per-map camera spot lists.
    public static let userDefaultsPrefix = "cameraSpots.v1."

    /// Full `UserDefaults` storage key for `mapKey`.
    public static func defaultsKey(for mapKey: String) -> String {
        userDefaultsPrefix + mapKey
    }

    /// Stable, per-map storage identifier derived from `world`.
    /// Real-world maps are keyed by their geographic anchor; blank maps are
    /// keyed by their dimensions so bookmarks stay isolated between maps.
    public static func mapKey(for world: GameWorld) -> String {
        if let anchor = world.geoAnchor {
            return "geo:\(anchor.latitude),\(anchor.longitude)"
        }
        return "blank:\(world.bounds.width)x\(world.bounds.height)"
    }

    /// Suggests a default name for a newly saved camera spot: prefers the
    /// resolved ``CurrentPlaceName`` when available, otherwise falls back to
    /// "Spot N" / "景點 N" (1...10).
    public static func defaultName(
        place: CurrentPlaceName?,
        existingCount: Int,
        language: DisplayLanguage
    ) -> String {
        if let primary = place?.primary.trimmingCharacters(in: .whitespacesAndNewlines), !primary.isEmpty {
            return primary
        }
        let slot = min(max(existingCount + 1, 1), maximumSpots)
        return language.text("Spot \(slot)", "景點 \(slot)")
    }

    /// Loads saved spots for `mapKey` from `defaults`. Returns an empty array
    /// when nothing is stored or stored data cannot be decoded.
    public static func load(for mapKey: String, in defaults: UserDefaults = .standard) -> [CameraSpot] {
        guard let data = defaults.data(forKey: defaultsKey(for: mapKey)) else { return [] }
        guard let decoded = try? JSONDecoder().decode([CameraSpot].self, from: data) else { return [] }
        return Array(decoded.prefix(maximumSpots))
    }

    /// Convenience overload loading saved spots for `world`.
    public static func load(for world: GameWorld, in defaults: UserDefaults = .standard) -> [CameraSpot] {
        load(for: mapKey(for: world), in: defaults)
    }

    /// Persists `spots` (capped to ``maximumSpots``) for `mapKey` into `defaults`.
    public static func save(_ spots: [CameraSpot], for mapKey: String, in defaults: UserDefaults = .standard) {
        let clamped = Array(spots.prefix(maximumSpots))
        if clamped.isEmpty {
            defaults.removeObject(forKey: defaultsKey(for: mapKey))
            return
        }
        guard let data = try? JSONEncoder().encode(clamped) else { return }
        defaults.set(data, forKey: defaultsKey(for: mapKey))
    }

    /// Convenience overload saving `spots` for `world`.
    public static func save(_ spots: [CameraSpot], for world: GameWorld, in defaults: UserDefaults = .standard) {
        save(spots, for: mapKey(for: world), in: defaults)
    }

    /// Appends `spot` to `spots` if below ``maximumSpots``; returns `nil` when
    /// the list is already full.
    public static func add(_ spot: CameraSpot, to spots: [CameraSpot]) -> [CameraSpot]? {
        guard spots.count < maximumSpots else { return nil }
        var normalized = spot
        let trimmed = spot.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            normalized.name = trimmed
        }
        var next = spots
        next.append(normalized)
        return next
    }

    /// Renames the spot matching `id` to `newName` (trimmed). Ignores blank
    /// names so a spot never becomes unnamed.
    public static func rename(id: UUID, to newName: String, in spots: [CameraSpot]) -> [CameraSpot] {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return spots }
        return spots.map { spot in
            guard spot.id == id else { return spot }
            var copy = spot
            copy.name = trimmed
            return copy
        }
    }

    /// Removes the spot matching `id` from `spots`.
    public static func remove(id: UUID, from spots: [CameraSpot]) -> [CameraSpot] {
        spots.filter { $0.id != id }
    }

    /// Loads, appends `spot` if under ``maximumSpots``, persists, and returns
    /// the updated list (`nil` when full).
    @discardableResult
    public static func addAndSave(
        _ spot: CameraSpot,
        for mapKey: String,
        in defaults: UserDefaults = .standard
    ) -> [CameraSpot]? {
        let current = load(for: mapKey, in: defaults)
        guard let updated = add(spot, to: current) else { return nil }
        save(updated, for: mapKey, in: defaults)
        return updated
    }

    /// Loads, renames `id`, persists, and returns the updated list.
    @discardableResult
    public static func renameAndSave(
        id: UUID,
        to newName: String,
        for mapKey: String,
        in defaults: UserDefaults = .standard
    ) -> [CameraSpot] {
        let current = load(for: mapKey, in: defaults)
        let updated = rename(id: id, to: newName, in: current)
        save(updated, for: mapKey, in: defaults)
        return updated
    }

    /// Loads, removes `id`, persists, and returns the updated list.
    @discardableResult
    public static func removeAndSave(
        id: UUID,
        for mapKey: String,
        in defaults: UserDefaults = .standard
    ) -> [CameraSpot] {
        let current = load(for: mapKey, in: defaults)
        let updated = remove(id: id, from: current)
        save(updated, for: mapKey, in: defaults)
        return updated
    }
}
