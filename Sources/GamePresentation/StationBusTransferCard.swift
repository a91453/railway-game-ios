import Foundation
import GameCore

/// Decision 1091 (REF-BUS-TRANSFER-CARD): executive feeder-bus intelligence
/// card for the station panel.
///
/// Queries nearby real city buses (``RealBuses`` via ``RealBusLibrary``),
/// intercity coaches (``RealCoaches`` and ``GameWorld/coachStops``), and
/// player-built bus routes (``GameWorld/busRoutes``) within outdoor walking
/// distance of a station. Read-only presentation logic: never mutates
/// ``GameCore`` state and hides cleanly when a station has no bus feeders.
public struct StationBusTransferCard: Equatable, Sendable {
    /// Default outdoor walking radius around a station, in metres.
    public static let defaultRadiusMetres: Double = 350
    /// Same-name stops within this distance (for example, opposite sides of a
    /// road) merge into a single stop card.
    public static let stopMergeMetres: Double = 45
    /// Maximum route badges shown inline before a "+N" overflow pill.
    public static let maxVisibleBadges = 6
    /// Maximum stops shown per category before an inline "show all" toggle.
    public static let defaultCategoryPreviewLimit = 4
    /// Outdoor straight-line detour factor and walking speed (m/min).
    public static let walkDetourFactor: Double = 1.25
    public static let walkMetresPerMinute: Double = 75.0

    /// Feeder bus category shown in executive priority order.
    public enum Category: String, CaseIterable, Hashable, Sendable, Identifiable {
        /// Player-built feeder or city bus routes serving or near the station.
        case playerBus
        /// Real intercity freeway / highway coaches.
        case intercityCoach
        /// Real city and county buses.
        case cityBus

        public var id: String { rawValue }

        public func title(in language: DisplayLanguage) -> String {
            switch self {
            case .playerBus:
                language.text("Company Feeder Buses", "公司接駁公車")
            case .intercityCoach:
                language.text("Intercity Coaches", "國道與公路客運")
            case .cityBus:
                language.text("Nearby City Buses", "周邊市區公車")
            }
        }

        public var systemImage: String {
            switch self {
            case .playerBus: "bus.fill"
            case .intercityCoach: "bus.doubledecker.fill"
            case .cityBus: "signpost.right.fill"
            }
        }
    }

    /// Feeder service strength summarized for quick executive scanning.
    public enum ActivityTier: Int, Comparable, Hashable, Sendable {
        case local = 0
        case steady = 1
        case high = 2

        public static func < (lhs: ActivityTier, rhs: ActivityTier) -> Bool {
            lhs.rawValue < rhs.rawValue
        }

        public func badgeText(in language: DisplayLanguage) -> String {
            switch self {
            case .high:
                language.text("High Frequency", "高頻接駁")
            case .steady:
                language.text("Steady Feeder", "穩定接駁")
            case .local:
                language.text("Local Feeder", "區域接駁")
            }
        }
    }

    /// One route badge displayed on a feeder stop card.
    public struct RouteBadge: Hashable, Sendable, Identifiable {
        public let id: String
        public let label: String
        public let headwayMinutes: Int?
        public let headwayEstimated: Bool
        public let dailyDepartures: Int?

        public init(
            id: String,
            label: String,
            headwayMinutes: Int? = nil,
            headwayEstimated: Bool = false,
            dailyDepartures: Int? = nil
        ) {
            self.id = id
            self.label = label
            self.headwayMinutes = headwayMinutes
            self.headwayEstimated = headwayEstimated
            self.dailyDepartures = dailyDepartures
        }
    }

    /// One nearby bus or coach stop that feeds or connects with the station.
    public struct Stop: Hashable, Sendable, Identifiable {
        public let id: String
        public let category: Category
        public let name: String
        /// Map target to fly the camera to when tapped.
        public let point: PlanPoint
        /// Straight-line outdoor distance from the station, in whole metres.
        public let distanceMetres: Int
        /// Estimated outdoor walk time in minutes (at least 1).
        public let walkMinutes: Int
        /// Distinct routes calling at this stop, ordered by frequency then name.
        public let routes: [RouteBadge]
        /// Shortest headway among routes at this stop, if known.
        public let bestHeadwayMinutes: Int?
        /// Whether headway values at this stop are estimated.
        public let headwayEstimated: Bool
        /// Combined daily departures / coaches calling at this stop, if known.
        public let dailyDepartures: Int?
        /// Recent daily riders or rail transfers when simulated.
        public let recentRiders: Int64?
        /// Number of player buses assigned (player bus category only).
        public let activeBuses: Int?
        public let activityTier: ActivityTier

        public init(
            id: String,
            category: Category,
            name: String,
            point: PlanPoint,
            distanceMetres: Int,
            walkMinutes: Int,
            routes: [RouteBadge],
            bestHeadwayMinutes: Int? = nil,
            headwayEstimated: Bool = false,
            dailyDepartures: Int? = nil,
            recentRiders: Int64? = nil,
            activeBuses: Int? = nil,
            activityTier: ActivityTier
        ) {
            self.id = id
            self.category = category
            self.name = name
            self.point = point
            self.distanceMetres = distanceMetres
            self.walkMinutes = walkMinutes
            self.routes = routes
            self.bestHeadwayMinutes = bestHeadwayMinutes
            self.headwayEstimated = headwayEstimated
            self.dailyDepartures = dailyDepartures
            self.recentRiders = recentRiders
            self.activeBuses = activeBuses
            self.activityTier = activityTier
        }

        /// Visible route badges capped at ``StationBusTransferCard/maxVisibleBadges``.
        public var visibleRoutes: [RouteBadge] {
            Array(routes.prefix(StationBusTransferCard.maxVisibleBadges))
        }

        /// Count of additional routes beyond ``visibleRoutes``.
        public var hiddenRouteCount: Int {
            max(0, routes.count - StationBusTransferCard.maxVisibleBadges)
        }

        /// Walking distance and estimated outdoor walk time text.
        public func distanceText(in language: DisplayLanguage) -> String {
            language.text(
                "\(distanceMetres) m · ~\(walkMinutes) min walk",
                "\(distanceMetres) 公尺 · 步行約 \(walkMinutes) 分"
            )
        }

        /// Concise executive summary of service frequency and ridership.
        public func frequencyText(in language: DisplayLanguage) -> String {
            switch category {
            case .playerBus:
                guard let headway = bestHeadwayMinutes, let buses = activeBuses, buses > 0 else {
                    return language.text("Suspended (no buses)", "停駛中（無配車）")
                }
                if let riders = recentRiders, riders > 0 {
                    return language.text(
                        "Every \(headway) min · \(buses) buses · \(riders.groupedText) riders/day",
                        "每 \(headway) 分一班 · \(buses) 輛車 · 昨日 \(riders.groupedText) 人"
                    )
                }
                return language.text(
                    "Every \(headway) min · \(buses) buses",
                    "每 \(headway) 分一班 · \(buses) 輛車"
                )
            case .intercityCoach:
                if let deps = dailyDepartures, deps > 0, let riders = recentRiders, riders > 0 {
                    return language.text(
                        "\(deps) coaches/day · \(riders.groupedText) rail transfers",
                        "每日 \(deps) 班 · 昨日 \(riders.groupedText) 人轉乘"
                    )
                }
                if let deps = dailyDepartures, deps > 0 {
                    return language.text("\(deps) coaches/day", "每日 \(deps) 班")
                }
                return language.text("\(routes.count) coach routes", "\(routes.count) 條客運路線")
            case .cityBus:
                if let headway = bestHeadwayMinutes {
                    if headwayEstimated {
                        return language.text("Est. every \(headway) min", "約每 \(headway) 分一班")
                    }
                    return language.text("Every \(headway) min", "每 \(headway) 分一班")
                }
                return language.text("\(routes.count) bus routes", "\(routes.count) 條公車路線")
            }
        }
    }

    /// One category section inside the card.
    public struct Group: Hashable, Sendable, Identifiable {
        public let category: Category
        public let stops: [Stop]

        public var id: Category { category }

        public init(category: Category, stops: [Stop]) {
            self.category = category
            self.stops = stops
        }
    }

    public let stationID: StationID
    public let stationName: String
    public let radiusMetres: Int
    public let groups: [Group]

    public init(stationID: StationID, stationName: String, radiusMetres: Int, groups: [Group]) {
        self.stationID = stationID
        self.stationName = stationName
        self.radiusMetres = radiusMetres
        self.groups = groups
    }

    /// True when no nearby real buses, coaches, or player bus routes exist.
    public var isEmpty: Bool { groups.isEmpty }

    /// Total feeder stop entries across all categories.
    public var totalStops: Int {
        groups.reduce(0) { $0 + $1.stops.count }
    }

    /// Total distinct route badges across all categories (falls back to coach
    /// hub count when a coach hub has no route-level badges).
    public var totalRoutes: Int {
        var seen: Set<String> = []
        var unbadged = 0
        for group in groups {
            for stop in group.stops {
                if stop.routes.isEmpty {
                    unbadged += 1
                } else {
                    for route in stop.routes {
                        seen.insert("\(group.category.rawValue):\(route.label)")
                    }
                }
            }
        }
        return seen.count + unbadged
    }

    /// Highest feeder activity tier among all nearby stops.
    public var overallTier: ActivityTier {
        groups.flatMap(\.stops).map(\.activityTier).max() ?? .local
    }

    /// Card section title in `language`.
    public static func sectionTitle(in language: DisplayLanguage) -> String {
        language.text("Off-Station Bus Feeders", "站外接駁情報")
    }

    /// One-line executive summary shown in the card header.
    public func summaryText(in language: DisplayLanguage) -> String {
        language.text(
            "\(totalStops) stops · \(totalRoutes) routes within \(radiusMetres) m",
            "\(radiusMetres) 公尺內 \(totalStops) 處站牌 · \(totalRoutes) 條路線"
        )
    }

    /// Short footer hint explaining tap-to-fly and outdoor walk estimates.
    public static func footerText(in language: DisplayLanguage) -> String {
        language.text(
            "Tap any stop to fly to it on the map. Walk times are outdoor estimates.",
            "點擊任一站牌可直接飛往地圖查看街上接駁公車；步行時間為戶外估算。"
        )
    }

    /// Expand/collapse button label for a category with more than the preview count.
    public static func showMoreText(remaining: Int, in language: DisplayLanguage) -> String {
        language.text("Show \(remaining) more stops", "顯示其餘 \(remaining) 處站牌")
    }

    public static func showLessText(in language: DisplayLanguage) -> String {
        language.text("Show fewer stops", "收合站牌")
    }

    /// Outdoor walking time estimate in whole minutes (minimum 1 minute).
    public static func walkMinutes(forMetres metres: Double) -> Int {
        let adjusted = max(0, metres) * walkDetourFactor
        return max(1, Int((adjusted / walkMetresPerMinute).rounded()))
    }

    /// Builds the feeder-bus intelligence card for `stationID` in `world`.
    /// Returns `nil` if `stationID` does not exist in `world`.
    public static func build(
        world: GameWorld,
        stationID: StationID,
        realBuses: RealBusLibrary? = nil,
        realCoaches: RealCoaches? = nil,
        radiusMetres: Double = defaultRadiusMetres,
        in language: DisplayLanguage = .english
    ) -> StationBusTransferCard? {
        guard let station = world.station(id: stationID) else { return nil }
        let radius = max(1, radiusMetres)
        let frame = RealWorldFrame(world: world)
        let weekday = Map3DCoaches.weekday(ofDay: world.clock.now.seconds / GameTime.secondsPerDay)

        let nearbyCityRouteStops: [RealBusLibrary.NearbyRouteStop]
        if let realBuses, let frame {
            nearbyCityRouteStops = realBuses.routeStops(around: station.point, frame: frame, within: radius)
        } else {
            nearbyCityRouteStops = []
        }

        let playerStops = buildPlayerBusStops(
            world: world,
            station: station,
            nearbyRealStops: nearbyCityRouteStops,
            radiusMetres: radius,
            in: language
        )
        let coachStops = buildCoachStops(
            world: world,
            station: station,
            frame: frame,
            realCoaches: realCoaches,
            weekday: weekday,
            radiusMetres: radius
        )
        let cityStops = buildCityBusStops(nearbyStops: nearbyCityRouteStops)

        var groups: [Group] = []
        if !playerStops.isEmpty { groups.append(Group(category: .playerBus, stops: playerStops)) }
        if !coachStops.isEmpty { groups.append(Group(category: .intercityCoach, stops: coachStops)) }
        if !cityStops.isEmpty { groups.append(Group(category: .cityBus, stops: cityStops)) }

        return StationBusTransferCard(
            stationID: station.id,
            stationName: station.name,
            radiusMetres: Int(radius.rounded()),
            groups: groups
        )
    }

    // MARK: - Category Builders

    private static func buildPlayerBusStops(
        world: GameWorld,
        station: Station,
        nearbyRealStops: [RealBusLibrary.NearbyRouteStop],
        radiusMetres: Double,
        in language: DisplayLanguage
    ) -> [Stop] {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        var stops: [Stop] = []

        for route in world.busRoutes {
            let feedsDirectly = route.station == station.id || route.transfer?.station == station.id
            let closest = closestStopPoint(of: route, to: station.point, metre: metre)
            guard feedsDirectly || closest.distance <= radiusMetres else { continue }

            let stopName = nearestRealStopName(to: closest.point, in: nearbyRealStops, metre: metre)
                ?? BusRouteText.name(route.id, city: route.station == nil, in: language)
            let routeLabel = BusRouteText.name(route.id, city: route.station == nil, in: language)
            let headway = route.headway.map(Int.init)
            let departures = Int(route.dailyDepartures)
            let riders = route.days.last?.riders ?? route.ridersToday
            let tier = playerBusTier(headwayMinutes: headway, riders: riders)

            let badge = RouteBadge(
                id: "player:\(route.id.rawValue)",
                label: routeLabel,
                headwayMinutes: headway,
                headwayEstimated: false,
                dailyDepartures: departures > 0 ? departures : nil
            )
            stops.append(Stop(
                id: "player:\(route.id.rawValue)",
                category: .playerBus,
                name: stopName,
                point: closest.point,
                distanceMetres: Int(closest.distance.rounded()),
                walkMinutes: walkMinutes(forMetres: closest.distance),
                routes: [badge],
                bestHeadwayMinutes: headway,
                headwayEstimated: false,
                dailyDepartures: departures > 0 ? departures : nil,
                recentRiders: riders > 0 ? riders : nil,
                activeBuses: route.buses,
                activityTier: tier
            ))
        }

        return stops.sorted(by: stopSortOrder)
    }

    private static func closestStopPoint(of route: BusRoute, to target: PlanPoint, metre: Double) -> (point: PlanPoint, distance: Double) {
        var best: (point: PlanPoint, distance: Double)?
        for cell in route.stops {
            let point = cell.middle
            let distance = hypot(Double(point.x - target.x), Double(point.y - target.y)) / metre
            if best.map({ distance < $0.distance }) ?? true {
                best = (point, distance)
            }
        }
        return best ?? (target, 0)
    }

    private static func nearestRealStopName(
        to point: PlanPoint,
        in nearbyRealStops: [RealBusLibrary.NearbyRouteStop],
        metre: Double
    ) -> String? {
        var best: (name: String, distance: Double)?
        for item in nearbyRealStops {
            let distance = hypot(Double(item.point.x - point.x), Double(item.point.y - point.y)) / metre
            guard distance <= RealBusStops.snapReach else { continue }
            if best.map({ distance < $0.distance || (distance == $0.distance && item.stop.stopName < $0.name) }) ?? true {
                best = (item.stop.stopName, distance)
            }
        }
        return best?.name
    }

    private static func buildCoachStops(
        world: GameWorld,
        station: Station,
        frame: RealWorldFrame?,
        realCoaches: RealCoaches?,
        weekday: Int,
        radiusMetres: Double
    ) -> [Stop] {
        let metre = Double(WorldCoordinate.unitsPerMetre)

        struct Cluster {
            var name: String
            var point: PlanPoint
            var distance: Double
            var routes: [String: (departures: Int, kind: RealCoachRoute.Kind)]
            var totalDepartures: Int
            var recentRiders: Int64?
        }

        var clusters: [Cluster] = []

        // 1. Detailed routes from RealCoaches when available on a real-world map.
        if let realCoaches, let frame {
            for route in realCoaches.routes {
                var closest: (stop: RealCoachRoute.Stop, point: PlanPoint, distance: Double)?
                for stop in route.stops {
                    let pos = frame.worldPosition(latitude: stop.coordinate.latitude, longitude: stop.coordinate.longitude)
                    let point = PlanPoint(x: Int64(pos.x.rounded()), y: Int64(pos.y.rounded()))
                    let distance = hypot(Double(point.x - station.point.x), Double(point.y - station.point.y)) / metre
                    guard distance <= radiusMetres else { continue }
                    if closest.map({ distance < $0.distance }) ?? true {
                        closest = (stop, point, distance)
                    }
                }
                guard let hit = closest else { continue }
                let dayDepartures = route.departures(on: weekday).count
                let routeDeps = dayDepartures > 0 ? dayDepartures : route.departures.count
                let label = route.name.isEmpty ? route.subRoute : route.name

                if let idx = clusters.firstIndex(where: {
                    $0.name == hit.stop.name &&
                    hypot(Double($0.point.x - hit.point.x), Double($0.point.y - hit.point.y)) / metre <= stopMergeMetres
                }) {
                    if hit.distance < clusters[idx].distance {
                        clusters[idx].point = hit.point
                        clusters[idx].distance = hit.distance
                    }
                    let prev = clusters[idx].routes[label]?.departures ?? 0
                    clusters[idx].routes[label] = (max(prev, routeDeps), route.kind)
                    clusters[idx].totalDepartures += routeDeps
                } else {
                    clusters.append(Cluster(
                        name: hit.stop.name,
                        point: hit.point,
                        distance: hit.distance,
                        routes: [label: (routeDeps, route.kind)],
                        totalDepartures: routeDeps,
                        recentRiders: nil
                    ))
                }
            }
        }

        // 2. Simulated coach hubs in GameWorld.coachStops (enriches or adds hubs).
        for hub in world.coachStops {
            let distance = hypot(Double(hub.point.x - station.point.x), Double(hub.point.y - station.point.y)) / metre
            guard distance <= radiusMetres else { continue }
            let riders = hub.yesterdayRiders > 0 ? hub.yesterdayRiders : nil

            if let idx = clusters.firstIndex(where: {
                $0.name == hub.name ||
                hypot(Double($0.point.x - hub.point.x), Double($0.point.y - hub.point.y)) / metre <= stopMergeMetres
            }) {
                clusters[idx].totalDepartures = max(clusters[idx].totalDepartures, Int(hub.dailyCoaches))
                if let riders {
                    clusters[idx].recentRiders = max(clusters[idx].recentRiders ?? 0, riders)
                }
            } else {
                clusters.append(Cluster(
                    name: hub.name,
                    point: hub.point,
                    distance: distance,
                    routes: [:],
                    totalDepartures: Int(hub.dailyCoaches),
                    recentRiders: riders
                ))
            }
        }

        return clusters.enumerated().map { index, cluster in
            let badges = cluster.routes
                .sorted { lhs, rhs in
                    if lhs.value.departures != rhs.value.departures {
                        return lhs.value.departures > rhs.value.departures
                    }
                    return naturalRouteCompare(lhs.key, rhs.key)
                }
                .map { label, info in
                    RouteBadge(
                        id: "coach:\(cluster.name):\(label)",
                        label: label,
                        headwayMinutes: nil,
                        headwayEstimated: false,
                        dailyDepartures: info.departures > 0 ? info.departures : nil
                    )
                }
            let tier = coachTier(
                dailyDepartures: cluster.totalDepartures,
                routeCount: badges.count,
                riders: cluster.recentRiders ?? 0
            )
            return Stop(
                id: "coach:\(index):\(cluster.name)",
                category: .intercityCoach,
                name: cluster.name,
                point: cluster.point,
                distanceMetres: Int(cluster.distance.rounded()),
                walkMinutes: walkMinutes(forMetres: cluster.distance),
                routes: badges,
                bestHeadwayMinutes: nil,
                headwayEstimated: false,
                dailyDepartures: cluster.totalDepartures > 0 ? cluster.totalDepartures : nil,
                recentRiders: cluster.recentRiders,
                activeBuses: nil,
                activityTier: tier
            )
        }.sorted(by: stopSortOrder)
    }

    private static func buildCityBusStops(
        nearbyStops: [RealBusLibrary.NearbyRouteStop]
    ) -> [Stop] {
        guard !nearbyStops.isEmpty else { return [] }
        let metre = Double(WorldCoordinate.unitsPerMetre)

        struct Cluster {
            var name: String
            var point: PlanPoint
            var distance: Double
            var routes: [String: (headway: Int, estimated: Bool)]
        }

        var clusters: [Cluster] = []
        // Process closest stops first so cluster anchors stay nearest the station.
        let ordered = nearbyStops.sorted {
            if $0.distanceMetres != $1.distanceMetres { return $0.distanceMetres < $1.distanceMetres }
            if $0.stop.stopName != $1.stop.stopName { return $0.stop.stopName < $1.stop.stopName }
            return $0.stop.routeName < $1.stop.routeName
        }

        for item in ordered {
            let name = item.stop.stopName
            let routeLabel = item.stop.routeName.isEmpty ? item.stop.subRoute : item.stop.routeName
            let headway = item.stop.headwayMinutes
            let estimated = item.stop.headwayEstimated

            if let idx = clusters.firstIndex(where: {
                $0.name == name &&
                hypot(Double($0.point.x - item.point.x), Double($0.point.y - item.point.y)) / metre <= stopMergeMetres
            }) {
                if item.distanceMetres < clusters[idx].distance {
                    clusters[idx].point = item.point
                    clusters[idx].distance = item.distanceMetres
                }
                if let existing = clusters[idx].routes[routeLabel] {
                    let betterHeadway = headway < existing.headway
                        || (headway == existing.headway && !estimated && existing.estimated)
                    if betterHeadway {
                        clusters[idx].routes[routeLabel] = (headway, estimated)
                    }
                } else {
                    clusters[idx].routes[routeLabel] = (headway, estimated)
                }
            } else {
                clusters.append(Cluster(
                    name: name,
                    point: item.point,
                    distance: item.distanceMetres,
                    routes: [routeLabel: (headway, estimated)]
                ))
            }
        }

        return clusters.enumerated().map { index, cluster in
            let badges = cluster.routes
                .sorted { lhs, rhs in
                    if lhs.value.headway != rhs.value.headway {
                        return lhs.value.headway < rhs.value.headway
                    }
                    return naturalRouteCompare(lhs.key, rhs.key)
                }
                .map { label, info in
                    RouteBadge(
                        id: "city:\(cluster.name):\(label)",
                        label: label,
                        headwayMinutes: info.headway,
                        headwayEstimated: info.estimated,
                        dailyDepartures: nil
                    )
                }
            let bestHeadway = badges.compactMap(\.headwayMinutes).min()
            let allEstimated = !badges.isEmpty && badges.allSatisfy(\.headwayEstimated)
            let tier = cityBusTier(bestHeadwayMinutes: bestHeadway, routeCount: badges.count)
            return Stop(
                id: "city:\(index):\(cluster.name)",
                category: .cityBus,
                name: cluster.name,
                point: cluster.point,
                distanceMetres: Int(cluster.distance.rounded()),
                walkMinutes: walkMinutes(forMetres: cluster.distance),
                routes: badges,
                bestHeadwayMinutes: bestHeadway,
                headwayEstimated: allEstimated,
                dailyDepartures: nil,
                recentRiders: nil,
                activeBuses: nil,
                activityTier: tier
            )
        }.sorted(by: stopSortOrder)
    }

    // MARK: - Helpers

    private static func playerBusTier(headwayMinutes: Int?, riders: Int64) -> ActivityTier {
        guard let headway = headwayMinutes else { return .local }
        if headway <= 10 || riders >= 200 { return .high }
        if headway <= 20 || riders >= 50 { return .steady }
        return .local
    }

    private static func coachTier(dailyDepartures: Int, routeCount: Int, riders: Int64) -> ActivityTier {
        if dailyDepartures >= 60 || routeCount >= 4 || riders >= 200 { return .high }
        if dailyDepartures >= 20 || routeCount >= 2 || riders >= 50 { return .steady }
        return .local
    }

    private static func cityBusTier(bestHeadwayMinutes: Int?, routeCount: Int) -> ActivityTier {
        if let headway = bestHeadwayMinutes, headway <= 10 { return .high }
        if routeCount >= 6 { return .high }
        if let headway = bestHeadwayMinutes, headway <= 20 { return .steady }
        if routeCount >= 3 { return .steady }
        return .local
    }

    private static func stopSortOrder(_ lhs: Stop, _ rhs: Stop) -> Bool {
        if lhs.distanceMetres != rhs.distanceMetres {
            return lhs.distanceMetres < rhs.distanceMetres
        }
        if lhs.routes.count != rhs.routes.count {
            return lhs.routes.count > rhs.routes.count
        }
        return lhs.name < rhs.name
    }

    private static func naturalRouteCompare(_ lhs: String, _ rhs: String) -> Bool {
        let a = Int(lhs), b = Int(rhs)
        switch (a, b) {
        case let (x?, y?): return x < y
        case (.some, .none): return true
        case (.none, .some): return false
        case (.none, .none): return lhs < rhs
        }
    }
}
