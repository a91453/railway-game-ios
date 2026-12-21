import Foundation
import GameCore

/// Decision 1775: VoiceOver summary and custom jump actions for ``MiniMap``
/// (both 2D and 3D overview maps), dividing the map into a 3 × 3 compass grid
/// and offering jumps to populated areas and service lines.
public enum MiniMapVoiceOver {
    /// One cell of the 3 × 3 compass grid covering a ``MiniMap/region``, in
    /// reading order from north-west to south-east.
    public enum Sector: String, CaseIterable, Hashable, Sendable {
        case northwest
        case north
        case northeast
        case west
        case centre
        case east
        case southwest
        case south
        case southeast

        /// Localized area name in `language`.
        public func title(in language: DisplayLanguage) -> String {
            switch self {
            case .northwest: language.text("northwest", "西北")
            case .north: language.text("north", "北")
            case .northeast: language.text("northeast", "東北")
            case .west: language.text("west", "西")
            case .centre: language.text("centre", "中央")
            case .east: language.text("east", "東")
            case .southwest: language.text("southwest", "西南")
            case .south: language.text("south", "南")
            case .southeast: language.text("southeast", "東南")
            }
        }
    }

    /// A VoiceOver custom action that jumps the map to a world point.
    public struct Target: Equatable, Hashable, Sendable, Identifiable {
        /// Stable unique identifier across sectors and lines (avoids duplicate
        /// SwiftUI `ForEach` IDs if two lines share a name).
        public let id: String
        public let name: String
        public let point: MiniMap.WorldPoint

        public init(id: String, name: String, point: MiniMap.WorldPoint) {
            self.id = id
            self.name = name
            self.point = point
        }
    }

    /// At most this many service lines are added as individual jump actions so
    /// the VoiceOver rotor stays navigable on large networks.
    public static let maximumLineTargets = 12

    /// Maps `point` into one of the nine sectors of `region` (`x` east, `y` south).
    /// Boundary coordinates at `1/3` and `2/3` belong to the middle and far
    /// sectors respectively; out-of-range coordinates clamp to the edge sectors,
    /// and non-finite or zero-span axes resolve to the centre.
    public static func sector(of point: MiniMap.WorldPoint, in region: WorldRegion) -> Sector {
        let col = bucket(value: point.x, min: region.minX, span: region.width)
        let row = bucket(value: point.y, min: region.minY, span: region.height)
        switch (row, col) {
        case (0, 0): return .northwest
        case (0, 1): return .north
        case (0, 2): return .northeast
        case (1, 0): return .west
        case (1, 1): return .centre
        case (1, 2): return .east
        case (2, 0): return .southwest
        case (2, 1): return .south
        default: return .southeast
        }
    }

    /// Concise VoiceOver value summarizing the overview map's counts and the
    /// area currently in view (`looking == nil` omits the current area).
    public static func summary(
        map: MiniMap,
        looking point: MiniMap.WorldPoint?,
        language: DisplayLanguage
    ) -> String {
        let stations = map.stations.count
        let lines = map.lines.count
        if let point {
            let area = sector(of: point, in: map.region).title(in: language)
            return language.text(
                "Stations: \(stations). Lines: \(lines). Showing the \(area).",
                "車站 \(stations) 個，路線 \(lines) 條，目前顯示\(area)。"
            )
        }
        return language.text(
            "Stations: \(stations). Lines: \(lines).",
            "車站 \(stations) 個，路線 \(lines) 條。"
        )
    }

    /// VoiceOver jump actions for `map`: first every sector containing at least
    /// one station or stretch of track (in fixed NW…SE order), then up to
    /// ``maximumLineTargets`` named service lines in `map.lines` order (each
    /// targeting its middle stop).
    public static func targets(map: MiniMap, language: DisplayLanguage) -> [Target] {
        var stationPointsBySector: [Sector: [MiniMap.WorldPoint]] = [:]
        for station in map.stations {
            let clamped = clamp(station, to: map.region)
            let area = sector(of: clamped, in: map.region)
            stationPointsBySector[area, default: []].append(clamped)
        }

        var trackPointsBySector: [Sector: [MiniMap.WorldPoint]] = [:]
        for segment in map.track {
            let from = clamp(segment.from, to: map.region)
            let to = clamp(segment.to, to: map.region)
            let mid = clamp(
                MiniMap.WorldPoint(x: (segment.from.x + segment.to.x) / 2, y: (segment.from.y + segment.to.y) / 2),
                to: map.region
            )
            for sample in [from, mid, to] {
                let area = sector(of: sample, in: map.region)
                trackPointsBySector[area, default: []].append(sample)
            }
        }

        var result: [Target] = []
        for area in Sector.allCases {
            let points = stationPointsBySector[area] ?? trackPointsBySector[area]
            guard let points, !points.isEmpty else { continue }
            let areaName = area.title(in: language)
            let targetPoint = centroid(of: points)
            result.append(Target(
                id: "sector.\(area.rawValue)",
                name: language.text("Go to the \(areaName)", "移到\(areaName)"),
                point: targetPoint
            ))
        }

        var addedLines = 0
        for line in map.lines {
            guard addedLines < maximumLineTargets else { break }
            guard !line.stops.isEmpty else { continue }
            guard let rawName = map.lineNames[line.id]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawName.isEmpty
            else { continue }
            let uniqueStopCount = (line.stops.count > 2 && line.stops.first == line.stops.last)
                ? line.stops.count - 1
                : line.stops.count
            let middle = line.stops[uniqueStopCount / 2]
            result.append(Target(
                id: "line.\(line.id.rawValue)",
                name: language.text("Go to \(rawName)", "移到\(rawName)"),
                point: middle
            ))
            addedLines += 1
        }

        return result
    }

    private static func bucket(value: Double, min lower: Double, span: Double) -> Int {
        guard value.isFinite, lower.isFinite, span.isFinite, span > 0 else { return 1 }
        let ratio = (value - lower) / span
        if ratio < 1.0 / 3.0 { return 0 }
        if ratio < 2.0 / 3.0 { return 1 }
        return 2
    }

    private static func clamp(_ point: MiniMap.WorldPoint, to region: WorldRegion) -> MiniMap.WorldPoint {
        let x = point.x.isFinite ? min(max(point.x, region.minX), region.maxX) : (region.minX + region.maxX) / 2
        let y = point.y.isFinite ? min(max(point.y, region.minY), region.maxY) : (region.minY + region.maxY) / 2
        return MiniMap.WorldPoint(x: x, y: y)
    }

    private static func centroid(of points: [MiniMap.WorldPoint]) -> MiniMap.WorldPoint {
        var sumX = 0.0
        var sumY = 0.0
        for point in points {
            sumX += point.x
            sumY += point.y
        }
        let count = Double(points.count)
        return MiniMap.WorldPoint(x: sumX / count, y: sumY / count)
    }
}
