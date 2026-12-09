import GameCore

#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
import Android
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// How a real-world game's world lies over the Earth, for the C interface:
/// GamePresentation's `RealWorldFrame.coordinate(worldX:worldY:)` again
/// (the middle of the map at the anchor, x east and y south, a world metre
/// a Web Mercator metre at the anchor's latitude), because this target has
/// GameCore only. `GameCoreCTests` holds the two to the same places.
struct WorldFrame {
    let anchorLatitude: Double
    let anchorLongitude: Double
    private let middleX: Double
    private let middleY: Double
    private let anchorMercatorX: Double
    private let anchorMercatorY: Double
    private let pointsPerUnit: Double

    /// The width of the Earth in Web Mercator points, and its radius in
    /// metres: `RealWorldFrame`'s.
    private static let worldPoints = 268_435_456.0
    private static let earthRadius = 6_378_137.0

    /// `world`'s frame, or `nil` for a blank map.
    init?(world: GameWorld) {
        guard let anchor = world.geoAnchor else { return nil }
        let bounds = world.geoAnchorBounds ?? world.bounds
        anchorLatitude = Double(anchor.latitude) / 10_000_000
        anchorLongitude = Double(anchor.longitude) / 10_000_000
        middleX = Double(bounds.width) / 2
        middleY = Double(bounds.height) / 2
        anchorMercatorX = (anchorLongitude + 180) / 360 * Self.worldPoints
        let sine = sin(anchorLatitude * .pi / 180)
        anchorMercatorY = (0.5 - log((1 + sine) / (1 - sine)) / (4 * Double.pi)) * Self.worldPoints
        let pointsPerMetre = Self.worldPoints / (2 * Double.pi * Self.earthRadius * cos(anchorLatitude * .pi / 180))
        pointsPerUnit = pointsPerMetre / Double(WorldCoordinate.unitsPerMetre)
    }

    /// The place on the Earth at `point`, in degrees.
    func coordinate(of point: WorldCoordinate) -> (latitude: Double, longitude: Double) {
        let mercatorX = anchorMercatorX + (Double(point.x) - middleX) * pointsPerUnit
        let mercatorY = anchorMercatorY + (Double(point.y) - middleY) * pointsPerUnit
        let longitude = mercatorX / Self.worldPoints * 360 - 180
        let latitude = asin(tanh((0.5 - mercatorY / Self.worldPoints) * 2 * Double.pi)) * 180 / .pi
        return (latitude, longitude)
    }

    /// Exact inverse of ``coordinate(of:)``: turns WGS-84 `(latitude, longitude)`
    /// in degrees into a `PlanPoint` in `world`'s coordinate frame.
    func planPoint(latitude: Double, longitude: Double) -> PlanPoint {
        let clampedLat = min(max(latitude, -85.0), 85.0)
        let mercatorX = (longitude + 180.0) / 360.0 * Self.worldPoints
        let sine = sin(clampedLat * .pi / 180.0)
        let mercatorY = (0.5 - log((1.0 + sine) / (1.0 - sine)) / (4.0 * Double.pi)) * Self.worldPoints
        let x = middleX + (mercatorX - anchorMercatorX) / pointsPerUnit
        let y = middleY + (mercatorY - anchorMercatorY) / pointsPerUnit
        return PlanPoint(x: Int64(x.rounded()), y: Int64(y.rounded()))
    }

    /// The compass bearing of `direction` (x east, y south), in degrees
    /// clockwise from north, from 0 up to 360.
    static func bearing(of direction: PlanVector) -> Double {
        let degrees = atan2(Double(direction.dx), -Double(direction.dy)) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }
}
