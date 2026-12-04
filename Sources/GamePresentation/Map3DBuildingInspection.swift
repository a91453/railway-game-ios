import Foundation
import GameCore

// Decision 1080 (SMALLSF-BUILDING-WIREFRAME): building inspection ViewModel
// and 3D hit-test resolver for tapped buildings, landmarks, stations and
// track-laying demolition previews. Pure presentation: reads GameWorld,
// Map3DScene and PlaceNames without changing GameCore or save formats.

/// ViewModel for the compact 3D building info card shown when a player taps a
/// building, landmark or station, or previews buildings cleared by track laying.
public struct Map3DBuildingCard: Equatable, Sendable {
    /// High-level building usage classification shown in plain language.
    public enum Category: String, Hashable, CaseIterable, Sendable {
        case residential
        case commercial
        case industrial
        case civic
        case landmark
        case station
        case companyBuilding
        case temple
        case transport
        case other

        /// Plain-language localized label.
        public func label(in language: DisplayLanguage) -> String {
            switch self {
            case .residential: language.text("Residential", "住宅")
            case .commercial: language.text("Commercial", "商業")
            case .industrial: language.text("Industrial", "工業")
            case .civic: language.text("Civic", "公共設施")
            case .landmark: language.text("Landmark", "地標")
            case .station: language.text("Station", "車站")
            case .companyBuilding: language.text("Company Building", "公司建物")
            case .temple: language.text("Temple", "寺廟")
            case .transport: language.text("Transport", "交通設施")
            case .other: language.text("Building", "一般建物")
            }
        }

        /// Fallback building title when the building has no specific proper name.
        public func defaultTitle(in language: DisplayLanguage) -> String {
            switch self {
            case .residential: language.text("Residential Building", "住宅建築")
            case .commercial: language.text("Commercial Building", "商業大樓")
            case .industrial: language.text("Industrial Building", "工業廠房")
            case .civic: language.text("Civic Building", "公共建築")
            case .landmark: language.text("Landmark", "地標建築")
            case .station: language.text("Railway Station", "鐵道車站")
            case .companyBuilding: language.text("Company Building", "公司建物")
            case .temple: language.text("Temple", "寺廟建築")
            case .transport: language.text("Transport Facility", "交通設施")
            case .other: language.text("City Building", "城市建物")
            }
        }

        /// SF Symbol name representing this building category.
        public var symbolName: String {
            switch self {
            case .residential: "house.fill"
            case .commercial: "storefront.fill"
            case .industrial: "gearshape.2.fill"
            case .civic: "building.columns.fill"
            case .landmark: "star.fill"
            case .station: "tram.fill"
            case .companyBuilding: "building.2.fill"
            case .temple: "sparkles"
            case .transport: "bus.fill"
            case .other: "building.fill"
            }
        }
    }

    public let id: String
    public let title: String
    public let category: Category
    public let categoryLabel: String
    public let floors: Int
    public let floorsEstimated: Bool
    public let heightMetres: Float
    public let metricsText: String
    public let subtitle: String?
    public let demolitionNotice: String?
    public let isDemolitionPreview: Bool
    public let anchor: Map3DPoint
    public let wireframe: Map3DBuildingWireframe.Mesh
    /// Playable 3D (Step 1): optional player bus route and/or station associated
    /// with a tapped 3D bus stop so the card can offer one-tap actions.
    public let busRouteID: BusRouteID?
    public let linkedStationID: StationID?

    public init(
        id: String,
        title: String,
        category: Category,
        categoryLabel: String,
        floors: Int,
        floorsEstimated: Bool,
        heightMetres: Float,
        metricsText: String,
        subtitle: String? = nil,
        demolitionNotice: String? = nil,
        isDemolitionPreview: Bool = false,
        anchor: Map3DPoint,
        wireframe: Map3DBuildingWireframe.Mesh,
        busRouteID: BusRouteID? = nil,
        linkedStationID: StationID? = nil
    ) {
        self.id = id
        self.title = title
        self.category = category
        self.categoryLabel = categoryLabel
        self.floors = floors
        self.floorsEstimated = floorsEstimated
        self.heightMetres = heightMetres
        self.metricsText = metricsText
        self.subtitle = subtitle
        self.demolitionNotice = demolitionNotice
        self.isDemolitionPreview = isDemolitionPreview
        self.anchor = anchor
        self.wireframe = wireframe
        self.busRouteID = busRouteID
        self.linkedStationID = linkedStationID
    }
}

/// Resolves 3D building taps and track-laying demolition previews into
/// ``Map3DBuildingCard`` ViewModels with matching 3D wireframe geometry.
public enum Map3DBuildingInspector {
    /// Standard floor-to-floor height in metres (matches `Map3DScene.Builder.storeyHeight`).
    public static let storeyHeight: Float = 3.2

    /// Estimates whole-number floors from a building's height in metres.
    public static func estimateFloors(heightMetres: Float, storeyHeight: Float = Self.storeyHeight) -> Int {
        guard heightMetres.isFinite, storeyHeight.isFinite, heightMetres > 0, storeyHeight > 0 else { return 1 }
        return max(1, Int((heightMetres / storeyHeight).rounded()))
    }

    /// Estimates height in metres from a known floor count.
    public static func estimateHeight(floors: Int, storeyHeight: Float = Self.storeyHeight) -> Float {
        guard floors > 0, storeyHeight.isFinite, storeyHeight > 0 else { return storeyHeight }
        return Float(floors) * storeyHeight
    }

    /// Formats floors and height in metres for the compact building card.
    public static func formatMetrics(
        floors: Int,
        estimated: Bool,
        heightMetres: Float,
        in language: DisplayLanguage
    ) -> String {
        let clampedFloors = max(1, floors)
        let roundedHeight = max(1, Int(heightMetres.isFinite ? heightMetres.rounded() : 3))
        if estimated {
            return language.text(
                "~\(clampedFloors) floors · \(roundedHeight) m",
                "約 \(clampedFloors) 層 · \(roundedHeight) 公尺"
            )
        }
        return language.text(
            "\(clampedFloors) floors · \(roundedHeight) m",
            "\(clampedFloors) 層 · \(roundedHeight) 公尺"
        )
    }

    /// Maps a city cell's ``LandUse`` to a building card category.
    public static func category(for use: LandUse) -> Map3DBuildingCard.Category {
        switch use {
        case .residential: .residential
        case .commercial, .office: .commercial
        case .industrial, .agricultural: .industrial
        case .civic: .civic
        case .leisure, .park: .landmark
        }
    }

    /// Maps an Overture footprint tile use code (`Map3DFootprints.Building.use`)
    /// to a building card category.
    public static func category(forFootprintUse use: Int, storeys: Int) -> Map3DBuildingCard.Category {
        switch use {
        case 1, 6, 9: .industrial
        case 2, 4, 7, 8: .civic
        case 3, 5: .commercial
        case 10: .temple
        case 12: .civic
        case 13: .transport
        default: storeys > 0 ? .residential : .other
        }
    }

    /// Maps a PLATEAU / CityTileArea usage code to a building card category.
    public static func category(forTileUsage usage: Int) -> Map3DBuildingCard.Category {
        switch usage {
        case 401...404: .commercial
        case 413, 414: .residential
        case 421, 422: .civic
        case 431: .transport
        case 441: .industrial
        case 454: .temple
        default: .other
        }
    }

    /// Typical floors and height (metres) for a player-placed company building.
    public static func estimatedDimensions(for kind: PlacedBuildingKind) -> (floors: Int, heightMetres: Float) {
        switch kind {
        case .house: (3, 9.6)
        case .shop: (2, 7.2)
        case .office: (8, 26.0)
        case .departmentStore: (7, 24.0)
        case .hotel: (10, 32.0)
        case .school: (4, 14.0)
        case .hospital: (6, 20.0)
        case .temple: (2, 10.0)
        case .nightMarket: (1, 5.0)
        case .railwayMuseum: (3, 12.0)
        case .morningMarket: (1, 10.5)
        case .officeTower: (12, 44.0)
        case .leisureFarm: (1, 13.6)
        case .theatre: (3, 18.5)
        case .sportsArena: (3, 18.0)
        case .amusementPark: (3, 14.0)
        case .wharf: (2, 7.5)
        case .marina: (2, 7.0)
        case .park: (1, 4.0)
        }
    }

    /// Typical floors and height (metres) for a named OpenStreetMap landmark kind.
    public static func estimatedDimensions(for kind: StationLandmarks.Kind) -> (floors: Int, heightMetres: Float) {
        switch kind {
        case .university: (5, 18.0)
        case .school: (4, 14.0)
        case .hospital: (8, 27.0)
        case .mall: (6, 22.0)
        case .market: (2, 7.0)
        case .park: (1, 4.0)
        }
    }

    /// 2D point-in-polygon test in the horizontal `(x, z)` scene plane using ray casting.
    public static func pointInPolygon(_ point: (x: Float, z: Float), polygon: [Map3DPoint]) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var j = polygon.count - 1
        for i in 0..<polygon.count {
            let pi = polygon[i]
            let pj = polygon[j]
            let intersects = ((pi.z > point.z) != (pj.z > point.z))
                && (point.x < (pj.x - pi.x) * (point.z - pi.z) / (pj.z - pi.z) + pi.x)
            if intersects { inside.toggle() }
            j = i
        }
        return inside
    }

    /// Builds a card and wireframe for a player-built station.
    public static func inspectStation(
        _ id: StationID,
        in world: GameWorld,
        scene: Map3DScene,
        language: DisplayLanguage
    ) -> Map3DBuildingCard? {
        inspectStation(
            id,
            in: world,
            space: Map3DPick.Space(scene: scene),
            ground: Map3DPick.ground(of: scene, world: world),
            language: language
        )
    }

    /// Builds a card and wireframe for a player-built station with explicit coordinate space.
    public static func inspectStation(
        _ id: StationID,
        in world: GameWorld,
        space: Map3DPick.Space,
        ground: Map3DPick.Ground,
        language: DisplayLanguage
    ) -> Map3DBuildingCard? {
        guard let station = world.station(id: id) else { return nil }
        let base = space.point(WorldCoordinate(x: station.location.x, y: station.location.y))
        let y = ground(base.x, base.z)
        let platformCount = max(1, world.network.platforms(of: id).count)
        let width: Float = station.isDepot ? 28 : Float(min(48, 18 + platformCount * 4))
        let depth: Float = station.isDepot ? 20 : Float(min(32, 14 + platformCount * 3))
        let floors = station.expansion != nil ? 3 : (station.commerce != nil ? 2 : 1)
        let height: Float = station.isDepot ? 8.5 : Float(floors) * 3.8 + 2.5
        let footprint = Map3DBuildingWireframe.rectangleFootprint(
            centerX: base.x,
            centerZ: base.z,
            width: width,
            depth: depth
        )
        let wireframe = Map3DBuildingWireframe.build(
            footprint: footprint,
            ground: y,
            height: height,
            style: .selection
        )
        let subtitle: String?
        if station.isDepot {
            subtitle = language.text("Depot", "機廠")
        } else {
            subtitle = language.text("\(platformCount) platforms", "\(platformCount) 座月台")
        }
        return Map3DBuildingCard(
            id: "station-\(id.rawValue)",
            title: station.name,
            category: .station,
            categoryLabel: Map3DBuildingCard.Category.station.label(in: language),
            floors: floors,
            floorsEstimated: true,
            heightMetres: height,
            metricsText: formatMetrics(floors: floors, estimated: true, heightMetres: height, in: language),
            subtitle: subtitle,
            demolitionNotice: nil,
            isDemolitionPreview: false,
            anchor: Map3DPoint(base.x, y + height, base.z),
            wireframe: wireframe
        )
    }

    /// Builds a card and wireframe for a player-placed company building.
    public static func inspectPlacedBuilding(
        _ building: PlacedBuilding,
        space: Map3DPick.Space,
        ground: Map3DPick.Ground,
        language: DisplayLanguage,
        demolitionCost: Money? = nil,
        isDemolitionPreview: Bool = false
    ) -> Map3DBuildingCard {
        let centre = space.point(WorldCoordinate(x: building.centre.x, y: building.centre.y))
        let y = ground(centre.x, centre.z)
        let sideMetres = max(4, Float(Double(building.kind.side) / Double(WorldCoordinate.unitsPerMetre)))
        let (floors, height) = estimatedDimensions(for: building.kind)
        let footprint = Map3DBuildingWireframe.rectangleFootprint(
            centerX: centre.x,
            centerZ: centre.z,
            width: sideMetres,
            depth: sideMetres
        )
        let style: Map3DBuildingWireframe.Style = isDemolitionPreview ? .demolitionPreview : .selection
        let wireframe = Map3DBuildingWireframe.build(
            footprint: footprint,
            ground: y,
            height: height,
            style: style
        )
        let subtitle: String?
        if building.residents > 0 && building.jobs > 0 {
            subtitle = language.text(
                "\(building.residents) residents · \(building.jobs) jobs",
                "居民 \(building.residents) 人 · 就業 \(building.jobs) 人"
            )
        } else if building.residents > 0 {
            subtitle = language.text("\(building.residents) residents", "居民 \(building.residents) 人")
        } else if building.jobs > 0 {
            subtitle = language.text("\(building.jobs) jobs", "就業 \(building.jobs) 人")
        } else {
            subtitle = nil
        }
        let notice: String?
        if isDemolitionPreview {
            if let demolitionCost, demolitionCost.amount > 0 {
                notice = language.text(
                    "Will be demolished by track (est. \(demolitionCost.moneyText))",
                    "鋪軌將拆遷此建物（拆遷費 \(demolitionCost.moneyText)）"
                )
            } else {
                notice = language.text(
                    "Will be demolished by track",
                    "鋪軌將拆遷此建物"
                )
            }
        } else {
            notice = nil
        }
        return Map3DBuildingCard(
            id: "placed-\(building.id.rawValue)\(isDemolitionPreview ? "-demolish" : "")",
            title: building.kind.title(in: language),
            category: .companyBuilding,
            categoryLabel: Map3DBuildingCard.Category.companyBuilding.label(in: language),
            floors: floors,
            floorsEstimated: true,
            heightMetres: height,
            metricsText: formatMetrics(floors: floors, estimated: true, heightMetres: height, in: language),
            subtitle: subtitle,
            demolitionNotice: notice,
            isDemolitionPreview: isDemolitionPreview,
            anchor: Map3DPoint(centre.x, y + height, centre.z),
            wireframe: wireframe
        )
    }

    /// Builds a card and wireframe for a real-world polygon building.
    public static func inspectRealBuilding(
        footprint: [Map3DPoint],
        ground: Float,
        heightMetres: Float,
        storeys: Int?,
        category: Map3DBuildingCard.Category,
        landmarkName: String? = nil,
        id: String,
        language: DisplayLanguage
    ) -> Map3DBuildingCard? {
        let effectiveHeight = max(3, heightMetres.isFinite ? heightMetres : 3)
        let wireframe = Map3DBuildingWireframe.build(
            footprint: footprint,
            ground: ground,
            height: effectiveHeight,
            style: .selection
        )
        guard !wireframe.isEmpty else { return nil }
        let hasExactStoreys = (storeys ?? 0) > 0
        let resolvedFloors = hasExactStoreys ? storeys! : estimateFloors(heightMetres: effectiveHeight)
        let resolvedCategory: Map3DBuildingCard.Category = landmarkName != nil ? .landmark : category
        let title = landmarkName ?? resolvedCategory.defaultTitle(in: language)
        let inv = 1 / Float(footprint.count)
        let cx = footprint.reduce(Float(0)) { $0 + $1.x } * inv
        let cz = footprint.reduce(Float(0)) { $0 + $1.z } * inv
        return Map3DBuildingCard(
            id: id,
            title: title,
            category: resolvedCategory,
            categoryLabel: resolvedCategory.label(in: language),
            floors: resolvedFloors,
            floorsEstimated: !hasExactStoreys,
            heightMetres: effectiveHeight,
            metricsText: formatMetrics(floors: resolvedFloors, estimated: !hasExactStoreys, heightMetres: effectiveHeight, in: language),
            subtitle: nil,
            demolitionNotice: nil,
            isDemolitionPreview: false,
            anchor: Map3DPoint(cx, ground + effectiveHeight, cz),
            wireframe: wireframe
        )
    }

    /// Builds a card and wireframe for a procedural city cell building.
    public static func inspectCityBuilding(
        _ building: Building,
        at cell: CellPosition,
        space: Map3DPick.Space,
        ground: Map3DPick.Ground,
        language: DisplayLanguage
    ) -> Map3DBuildingCard {
        let cellLen = Double(Land.cellLength)
        let worldX = Int64(((Double(cell.column) + 0.5) * cellLen).rounded())
        let worldY = Int64(((Double(cell.row) + 0.5) * cellLen).rounded())
        let centre = space.point(WorldCoordinate(x: worldX, y: worldY))
        let y = ground(centre.x, centre.z)
        let floors = max(1, Int(building.density.floors))
        let height = estimateHeight(floors: floors)
        let side: Float = 42
        let footprint = Map3DBuildingWireframe.rectangleFootprint(
            centerX: centre.x,
            centerZ: centre.z,
            width: side,
            depth: side
        )
        let wireframe = Map3DBuildingWireframe.build(
            footprint: footprint,
            ground: y,
            height: height,
            style: .selection
        )
        let cat = category(for: building.use)
        return Map3DBuildingCard(
            id: "city-\(cell.row)-\(cell.column)",
            title: cat.defaultTitle(in: language),
            category: cat,
            categoryLabel: cat.label(in: language),
            floors: floors,
            floorsEstimated: false,
            heightMetres: height,
            metricsText: formatMetrics(floors: floors, estimated: false, heightMetres: height, in: language),
            subtitle: nil,
            demolitionNotice: nil,
            isDemolitionPreview: false,
            anchor: Map3DPoint(centre.x, y + height, centre.z),
            wireframe: wireframe
        )
    }

    /// Builds a warning-coloured wireframe and summary card for buildings
    /// that will be demolished by an active track-laying preview.
    public static func demolitionPreview(
        cleared: [PlacedBuilding],
        cost: Money? = nil,
        in world: GameWorld,
        scene: Map3DScene,
        language: DisplayLanguage
    ) -> Map3DBuildingCard? {
        demolitionPreview(
            cleared: cleared,
            cost: cost,
            space: Map3DPick.Space(scene: scene),
            ground: Map3DPick.ground(of: scene, world: world),
            language: language
        )
    }

    /// Builds a warning-coloured wireframe and summary card for cleared buildings
    /// using an explicit coordinate space and ground sampler.
    public static func demolitionPreview(
        cleared: [PlacedBuilding],
        cost: Money? = nil,
        space: Map3DPick.Space,
        ground: Map3DPick.Ground,
        language: DisplayLanguage
    ) -> Map3DBuildingCard? {
        guard !cleared.isEmpty else { return nil }
        if cleared.count == 1, let only = cleared.first {
            return inspectPlacedBuilding(
                only,
                space: space,
                ground: ground,
                language: language,
                demolitionCost: cost,
                isDemolitionPreview: true
            )
        }
        let cards = cleared.map {
            inspectPlacedBuilding($0, space: space, ground: ground, language: language, demolitionCost: nil, isDemolitionPreview: true)
        }
        let merged = Map3DBuildingWireframe.Mesh.merging(cards.map(\.wireframe), style: .demolitionPreview)
        let maxFloors = cards.map(\.floors).max() ?? 1
        let maxHeight = cards.map(\.heightMetres).max() ?? storeyHeight
        let inv = 1 / Float(cards.count)
        let anchor = Map3DPoint(
            cards.reduce(Float(0)) { $0 + $1.anchor.x } * inv,
            cards.map(\.anchor.y).max() ?? maxHeight,
            cards.reduce(Float(0)) { $0 + $1.anchor.z } * inv
        )
        let names = cleared.prefix(3).map { $0.kind.title(in: language) }.joined(separator: language.text(", ", "、"))
        let subtitle = cleared.count > 3
            ? language.text("\(names) and \(cleared.count - 3) more", "\(names) 等 \(cleared.count) 棟")
            : names
        let notice: String
        if let cost, cost.amount > 0 {
            notice = language.text(
                "Track draft clears \(cleared.count) buildings (est. \(cost.moneyText))",
                "鋪軌預覽將拆遷 \(cleared.count) 棟建物（拆遷費 \(cost.moneyText)）"
            )
        } else {
            notice = language.text(
                "Track draft clears \(cleared.count) buildings",
                "鋪軌預覽將拆遷 \(cleared.count) 棟建物"
            )
        }
        return Map3DBuildingCard(
            id: "demolition-\(cleared.map { String($0.id.rawValue) }.joined(separator: "-"))",
            title: language.text("Demolition Preview (\(cleared.count))", "拆遷預覽（\(cleared.count) 棟）"),
            category: .companyBuilding,
            categoryLabel: Map3DBuildingCard.Category.companyBuilding.label(in: language),
            floors: maxFloors,
            floorsEstimated: true,
            heightMetres: maxHeight,
            metricsText: formatMetrics(floors: maxFloors, estimated: true, heightMetres: maxHeight, in: language),
            subtitle: subtitle,
            demolitionNotice: notice,
            isDemolitionPreview: true,
            anchor: anchor,
            wireframe: merged
        )
    }

    /// Model indices in ``Map3DModelCatalog/standard`` representing 3D roadside
    /// bus stop poles and shelters across all map regions.
    private static let busStopModelIndices: Set<Int> = Set([
        Map3DProp.busStop.modelName,
        Map3DSceneryProp.busStopPole.modelName,
        Map3DJapanStreet.Unit.busStop.rawValue,
        Map3DFinlandStreet.Unit.busStop.rawValue,
        Map3DFinlandStreet.Unit.shelter.rawValue,
    ].compactMap { Map3DModelCatalog.standard.index(of: $0) })

    /// Playable 3D (Step 1): builds a 3D wireframe and info card for a specific
    /// player bus route stop (used by both 3D road taps and floating 3D bus-stop pins).
    public static func inspectPlayerBusStop(
        route: BusRoute,
        at stopPoint: PlanPoint,
        in world: GameWorld,
        space: Map3DPick.Space,
        ground: Map3DPick.Ground,
        realBuses: RealBusLibrary? = nil,
        language: DisplayLanguage
    ) -> Map3DBuildingCard {
        let frame = RealWorldFrame(world: world)
        let pt = space.point(WorldCoordinate(x: stopPoint.x, y: stopPoint.y))
        let y = ground(pt.x, pt.z)
        let footprint = Map3DBuildingWireframe.rectangleFootprint(centerX: pt.x, centerZ: pt.z, width: 4.4, depth: 4.4)
        let wireframe = Map3DBuildingWireframe.build(footprint: footprint, ground: y, height: 3.2, style: .selection)
        let routeName = BusRouteText.name(route.id, city: route.station == nil, in: language)
        let realName = frame.flatMap { realBuses?.stops(around: stopPoint, frame: $0, within: 80).nearest(to: stopPoint, within: 80)?.name }
        let title = realName ?? routeName
        let metrics: String
        if let headway = route.headway {
            metrics = language.text(
                "\(routeName) · every \(headway) min · \(BusRouteText.buses(route.buses))",
                "\(routeName) · 每 \(headway) 分 · \(route.buses) 輛車"
            )
        } else {
            metrics = language.text("\(routeName) · no buses", "\(routeName) · 停駛中")
        }
        let linkedStation = route.station ?? route.transfer?.station
        let subtitle: String
        if let stationID = linkedStation, let station = world.station(id: stationID) {
            subtitle = language.text("Transfer: \(station.name)", "轉乘：\(station.name)")
        } else {
            subtitle = language.text("\(BusRouteText.stops(route.stops.count))", "共 \(route.stops.count) 個站牌")
        }
        return Map3DBuildingCard(
            id: "bus-route-\(route.id.rawValue)-\(stopPoint.x)-\(stopPoint.y)",
            title: title,
            category: .transport,
            categoryLabel: language.text("Bus Stop", "公車站牌"),
            floors: 1,
            floorsEstimated: false,
            heightMetres: 3.2,
            metricsText: metrics,
            subtitle: subtitle,
            demolitionNotice: nil,
            isDemolitionPreview: false,
            anchor: Map3DPoint(pt.x, y + 3.2, pt.z),
            wireframe: wireframe,
            busRouteID: route.id,
            linkedStationID: linkedStation
        )
    }

    /// Resolves road-snapped stop points for a player bus route when `busRoads`
    /// is available, falling back cleanly to each cell's middle.
    public static func stopPoints(for route: BusRoute, in world: GameWorld, busRoads: BusRoads? = nil) -> [PlanPoint] {
        if let busRoads {
            let stationPoint = route.station.flatMap { world.station(id: $0)?.location }
            let way = busRoads.way(ofSaved: route.stops, station: stationPoint)
            let snapped = stationPoint == nil ? way.stops : Array(way.stops.dropLast())
            if snapped.count == route.stops.count {
                return snapped
            }
        }
        return route.stops.map(\.middle)
    }

    /// Playable 3D (Step 1): resolves a 3D tap on a player bus route stop,
    /// a real-world bus stop, or a 3D roadside bus stop pole / shelter.
    public static func inspectBusStop(
        at hit: Map3DPick.Hit,
        in world: GameWorld,
        scene: Map3DScene,
        busRoads: BusRoads? = nil,
        realBuses: RealBusLibrary? = nil,
        language: DisplayLanguage
    ) -> Map3DBuildingCard? {
        let space = Map3DPick.Space(scene: scene)
        let ground = Map3DPick.ground(of: scene, world: world)
        let frame = RealWorldFrame(world: world)
        let metre = Double(WorldCoordinate.unitsPerMetre)

        // 1. Player's own bus route stops (within 30 m of the stop kerb or cell).
        let playerReach = 30.0 * metre
        let playerReachSq = playerReach * playerReach
        var bestPlayer: (route: BusRoute, stop: PlanPoint, distSq: Double)?
        for route in world.busRoutes {
            for stopPoint in stopPoints(for: route, in: world, busRoads: busRoads) {
                let dx = Double(hit.plan.x - stopPoint.x)
                let dy = Double(hit.plan.y - stopPoint.y)
                let dSq = dx * dx + dy * dy
                if dSq <= playerReachSq, bestPlayer == nil || dSq < bestPlayer!.distSq {
                    bestPlayer = (route, stopPoint, dSq)
                }
            }
        }
        if let best = bestPlayer {
            return inspectPlayerBusStop(
                route: best.route,
                at: best.stop,
                in: world,
                space: space,
                ground: ground,
                realBuses: realBuses,
                language: language
            )
        }

        // 2. Real-world bus stops from the city's bus library (within 24 m).
        if let realBuses, let frame {
            let nearby = realBuses.routeStops(around: hit.plan, frame: frame, within: 24)
            if let nearest = nearby.min(by: { $0.distanceMetres < $1.distanceMetres }) {
                let stopName = nearest.stop.stopName
                let sameStop = nearby.filter { $0.stop.stopName == stopName }
                var seenRoutes: Set<String> = []
                let routeNames = sameStop.compactMap { item -> String? in
                    let name = item.stop.routeName
                    guard !name.isEmpty, seenRoutes.insert(name).inserted else { return nil }
                    return name
                }
                let pt = space.point(WorldCoordinate(x: nearest.point.x, y: nearest.point.y))
                let y = ground(pt.x, pt.z)
                let footprint = Map3DBuildingWireframe.rectangleFootprint(centerX: pt.x, centerZ: pt.z, width: 3.6, depth: 3.6)
                let wireframe = Map3DBuildingWireframe.build(footprint: footprint, ground: y, height: 3.0, style: .selection)
                let metrics: String
                if routeNames.isEmpty {
                    metrics = language.text("City bus stop", "市區公車站牌")
                } else {
                    let shown = routeNames.prefix(4).joined(separator: " / ")
                    if routeNames.count > 4 {
                        metrics = language.text("\(shown) +\(routeNames.count - 4) more", "\(shown) 等 \(routeNames.count) 線")
                    } else {
                        metrics = shown
                    }
                }
                let nearStation = world.station(near: nearest.point, within: Int64(220 * metre))
                let subtitle = nearStation.map { language.text("Near \($0.name)", "鄰近 \($0.name)") }
                return Map3DBuildingCard(
                    id: "real-bus-stop-\(nearest.point.x)-\(nearest.point.y)",
                    title: stopName,
                    category: .transport,
                    categoryLabel: language.text("Bus Stop", "公車站牌"),
                    floors: 1,
                    floorsEstimated: false,
                    heightMetres: 3.0,
                    metricsText: metrics,
                    subtitle: subtitle,
                    demolitionNotice: nil,
                    isDemolitionPreview: false,
                    anchor: Map3DPoint(pt.x, y + 3.0, pt.z),
                    wireframe: wireframe,
                    busRouteID: nil,
                    linkedStationID: nearStation?.id
                )
            }
        }

        // 3. 3D roadside bus stop pole / shelter prop instances in the scene (within 14 m).
        if !busStopModelIndices.isEmpty {
            let maxDistSq: Float = 14 * 14
            var bestProp: (pos: Map3DPoint, distSq: Float)?
            for chunk in scene.chunks {
                guard hit.point.x >= chunk.minimum.x - 16, hit.point.x <= chunk.maximum.x + 16,
                      hit.point.z >= chunk.minimum.z - 16, hit.point.z <= chunk.maximum.z + 16 else { continue }
                for prop in chunk.props where busStopModelIndices.contains(prop.model) && prop.transform.count >= 15 {
                    let px = prop.transform[12]
                    let py = prop.transform[13]
                    let pz = prop.transform[14]
                    let dx = px - hit.point.x
                    let dz = pz - hit.point.z
                    let dSq = dx * dx + dz * dz
                    if dSq <= maxDistSq, bestProp == nil || dSq < bestProp!.distSq {
                        bestProp = (Map3DPoint(px, py, pz), dSq)
                    }
                }
            }
            if let best = bestProp {
                let footprint = Map3DBuildingWireframe.rectangleFootprint(centerX: best.pos.x, centerZ: best.pos.z, width: 3.6, depth: 2.6)
                let wireframe = Map3DBuildingWireframe.build(footprint: footprint, ground: best.pos.y, height: 3.0, style: .selection)
                let realName = frame.flatMap { realBuses?.stops(around: hit.plan, frame: $0, within: 100).nearest(to: hit.plan, within: 100)?.name }
                let title = realName ?? language.text("Bus Stop", "公車站牌")
                let nearStation = world.station(near: hit.plan, within: Int64(220 * metre))
                let subtitle = nearStation.map { language.text("Near \($0.name)", "鄰近 \($0.name)") }
                return Map3DBuildingCard(
                    id: "prop-bus-stop-\(Int(best.pos.x.rounded()))-\(Int(best.pos.z.rounded()))",
                    title: title,
                    category: .transport,
                    categoryLabel: language.text("Bus Stop", "公車站牌"),
                    floors: 1,
                    floorsEstimated: false,
                    heightMetres: 3.0,
                    metricsText: language.text("Street bus stop", "街道公車站牌"),
                    subtitle: subtitle,
                    demolitionNotice: nil,
                    isDemolitionPreview: false,
                    anchor: Map3DPoint(best.pos.x, best.pos.y + 3.0, best.pos.z),
                    wireframe: wireframe,
                    busRouteID: nil,
                    linkedStationID: nearStation?.id
                )
            }
        }

        return nil
    }

    /// Inspects whatever bus stop, building or landmark stands under a 3D ground tap `hit`.
    /// Returns `nil` when tapping empty ground, water or open space.
    public static func inspect(
        at hit: Map3DPick.Hit,
        in world: GameWorld,
        scene: Map3DScene,
        placeNames: PlaceNames?,
        busRoads: BusRoads? = nil,
        realBuses: RealBusLibrary? = nil,
        language: DisplayLanguage
    ) -> Map3DBuildingCard? {
        // 0. Bus stops (player bus route stops, real bus stops, or 3D roadside stop poles).
        if let busStop = inspectBusStop(at: hit, in: world, scene: scene, busRoads: busRoads, realBuses: realBuses, language: language) {
            return busStop
        }

        let space = Map3DPick.Space(scene: scene)
        let ground = Map3DPick.ground(of: scene, world: world)

        // 1. Player-placed company buildings.
        let margin = Int64(4 * WorldCoordinate.unitsPerMetre)
        if let placed = world.placedBuildings.first(where: { building in
            let half = building.kind.side / 2 + margin
            return abs(hit.plan.x - building.centre.x) <= half && abs(hit.plan.y - building.centre.y) <= half
        }) {
            return inspectPlacedBuilding(placed, space: space, ground: ground, language: language)
        }

        // 2. Real-world footprint buildings (with optional OSM landmark name enrichment).
        if let frame = RealWorldFrame(world: world) {
            let coord = frame.coordinate(worldX: Double(hit.plan.x), worldY: Double(hit.plan.y))
            let geoPoint = RealRailways.Coordinate(latitude: coord.latitude, longitude: coord.longitude)
            let nearbyLandmark = placeNames?.landmarks?.landmarks(near: geoPoint, within: 42).first

            if let tiles = scene.footprintTiles {
                let searchSpan = Double(50 * WorldCoordinate.unitsPerMetre)
                let region = WorldRegion(
                    minX: Double(hit.plan.x) - searchSpan,
                    minY: Double(hit.plan.y) - searchSpan,
                    maxX: Double(hit.plan.x) + searchSpan,
                    maxY: Double(hit.plan.y) + searchSpan
                )
                let footprints = Map3DFootprints(tiles: tiles, frame: frame, region: region)
                let tapXZ = (x: hit.point.x, z: hit.point.z)
                var bestFallback: (distanceSquared: Float, building: Map3DFootprints.Building, outline: [Map3DPoint])?

                for building in footprints.buildings {
                    guard let rawRing = building.rings.first, rawRing.count >= 3 else { continue }
                    let outline = rawRing.map {
                        space.point(WorldCoordinate(x: Int64($0.x.rounded()), y: Int64($0.y.rounded())))
                    }
                    if pointInPolygon(tapXZ, polygon: outline) {
                        let inv = 1 / Float(outline.count)
                        let cx = outline.reduce(Float(0)) { $0 + $1.x } * inv
                        let cz = outline.reduce(Float(0)) { $0 + $1.z } * inv
                        let y = ground(cx, cz)
                        let storeys = building.drawnStoreys
                        let height = estimateHeight(floors: storeys)
                        let cat = category(forFootprintUse: building.use, storeys: storeys)
                        let landmarkTitle = nearbyLandmark?.thing.name.name(in: language)
                        let id = "footprint-\(Int(cx.rounded()))-\(Int(cz.rounded()))"
                        return inspectRealBuilding(
                            footprint: outline,
                            ground: y,
                            heightMetres: height,
                            storeys: building.storeys > 0 ? building.storeys : nil,
                            category: cat,
                            landmarkName: landmarkTitle,
                            id: id,
                            language: language
                        )
                    }
                    // Keep nearest building within 8 m in case the finger tapped the side of a wall.
                    let inv = 1 / Float(outline.count)
                    let cx = outline.reduce(Float(0)) { $0 + $1.x } * inv
                    let cz = outline.reduce(Float(0)) { $0 + $1.z } * inv
                    let dx = cx - tapXZ.x
                    let dz = cz - tapXZ.z
                    let distSq = dx * dx + dz * dz
                    if distSq <= 64, bestFallback.map({ distSq < $0.distanceSquared }) ?? true {
                        bestFallback = (distSq, building, outline)
                    }
                }
                if let fallback = bestFallback {
                    let outline = fallback.outline
                    let inv = 1 / Float(outline.count)
                    let cx = outline.reduce(Float(0)) { $0 + $1.x } * inv
                    let cz = outline.reduce(Float(0)) { $0 + $1.z } * inv
                    let y = ground(cx, cz)
                    let storeys = fallback.building.drawnStoreys
                    let height = estimateHeight(floors: storeys)
                    let cat = category(forFootprintUse: fallback.building.use, storeys: storeys)
                    let landmarkTitle = nearbyLandmark?.thing.name.name(in: language)
                    let id = "footprint-\(Int(cx.rounded()))-\(Int(cz.rounded()))"
                    return inspectRealBuilding(
                        footprint: outline,
                        ground: y,
                        heightMetres: height,
                        storeys: fallback.building.storeys > 0 ? fallback.building.storeys : nil,
                        category: cat,
                        landmarkName: landmarkTitle,
                        id: id,
                        language: language
                    )
                }
            }

            // 3. Named landmark without a matching footprint polygon.
            if let found = nearbyLandmark, found.metres <= 35 {
                let landmark = found.thing
                let pos = frame.worldPosition(latitude: landmark.coordinate.latitude, longitude: landmark.coordinate.longitude)
                let pt = space.point(WorldCoordinate(x: Int64(pos.x.rounded()), y: Int64(pos.y.rounded())))
                let y = ground(pt.x, pt.z)
                let side: Float = landmark.area > 0
                    ? min(64, max(18, Float(sqrt(landmark.area))))
                    : 24
                let (_, height) = estimatedDimensions(for: landmark.kind)
                let footprint = Map3DBuildingWireframe.rectangleFootprint(
                    centerX: pt.x,
                    centerZ: pt.z,
                    width: side,
                    depth: side
                )
                return inspectRealBuilding(
                    footprint: footprint,
                    ground: y,
                    heightMetres: height,
                    storeys: nil,
                    category: .landmark,
                    landmarkName: landmark.name.name(in: language),
                    id: "landmark-\(Int(pt.x.rounded()))-\(Int(pt.z.rounded()))",
                    language: language
                )
            }
        }

        // 4. Procedural city building on the tapped land cell.
        let cell = CellPosition(row: hit.row, column: hit.column)
        if let cityBuilding = world.buildings.building(row: hit.row, column: hit.column), cityBuilding.use != .park {
            return inspectCityBuilding(cityBuilding, at: cell, space: space, ground: ground, language: language)
        }

        return nil
    }
}

/// Playable 3D (Step 1): projects the player's own bus route stops into 3D
/// screen space as crisp floating pins so players can spot and tap bus stops
/// without poking blindly on roads.
public enum Map3DBusStopProjection {
    /// A player bus stop anchored in 3D world space.
    public struct Anchor: Equatable, Sendable, Identifiable {
        public let id: String
        public let routeID: BusRouteID
        public let stopPoint: PlanPoint
        public let label: String
        public let lineID: LineID?
        public let position: Map3DPoint

        public init(
            id: String,
            routeID: BusRouteID,
            stopPoint: PlanPoint,
            label: String,
            lineID: LineID?,
            position: Map3DPoint
        ) {
            self.id = id
            self.routeID = routeID
            self.stopPoint = stopPoint
            self.label = label
            self.lineID = lineID
            self.position = position
        }
    }

    /// One projected bus stop pin ready for SwiftUI layout.
    public struct Placed: Equatable, Sendable, Identifiable {
        public let anchor: Anchor
        public let x: Float
        public let y: Float
        /// Shows the stop's short name beside the bus icon when close up.
        public let named: Bool

        public var id: String { anchor.id }

        public init(anchor: Anchor, x: Float, y: Float, named: Bool) {
            self.anchor = anchor
            self.x = x
            self.y = y
            self.named = named
        }
    }

    /// How high above the road surface a bus stop pin floats, metres.
    public static let liftMetres: Float = 8
    /// Maximum distance from the camera eye for bus stop pins to appear, metres.
    public static let maxDistanceMetres: Float = 2_400
    /// Distance within which the pin expands to include its stop name, metres.
    public static let namedWithinMetres: Float = 650
    /// Maximum simultaneous pins shown on screen to keep the view uncluttered.
    public static let maxVisible = 18
    /// Minimum screen-space separation (points) between two bus stop pins.
    public static let minSeparationPoints: Float = 22

    /// Builds 3D anchors for all stops of the player's bus routes in `world`.
    public static func anchors(
        in world: GameWorld,
        space: Map3DPick.Space,
        ground: Map3DPick.Ground,
        busRoads: BusRoads? = nil,
        realBuses: RealBusLibrary? = nil,
        language: DisplayLanguage
    ) -> [Anchor] {
        guard !world.busRoutes.isEmpty else { return [] }
        let frame = RealWorldFrame(world: world)
        var result: [Anchor] = []
        for route in world.busRoutes {
            let lineID = route.station.flatMap { world.lines(callingAt: $0).first?.id }
            let points = Map3DBuildingInspector.stopPoints(for: route, in: world, busRoads: busRoads)
            let fallbackName = BusRouteText.name(route.id, city: route.station == nil, in: language)
            for (index, stopPoint) in points.enumerated() {
                let flat = space.point(WorldCoordinate(x: stopPoint.x, y: stopPoint.y))
                let y = ground(flat.x, flat.z) + liftMetres
                let realName = frame.flatMap {
                    realBuses?.stops(around: stopPoint, frame: $0, within: 80).nearest(to: stopPoint, within: 80)?.name
                }
                let label = realName ?? "\(fallbackName) #\(index + 1)"
                result.append(Anchor(
                    id: "bus-\(route.id.rawValue)-\(index)",
                    routeID: route.id,
                    stopPoint: stopPoint,
                    label: label,
                    lineID: lineID,
                    position: Map3DPoint(flat.x, y, flat.z)
                ))
            }
        }
        return result
    }

    /// Projects `anchors` through `camera`, culling distant/off-screen stops and
    /// deduplicating overlapping pins so shared kerb stops never stack.
    public static func layout(
        anchors: [Anchor],
        camera: Map3DCamera,
        clearTop: Float = 76,
        clearBottom: Float = 76,
        clearLeading: Float = 16,
        clearTrailing: Float = 16,
        maxDistance: Float = maxDistanceMetres,
        namedWithin: Float = namedWithinMetres,
        limit: Int = maxVisible
    ) -> [Placed] {
        guard !anchors.isEmpty, camera.viewport.width > 0, camera.viewport.height > 0 else {
            return []
        }
        let matrix = camera.viewProjection
        let eye = camera.eye
        let minX = clearLeading
        let maxX = camera.viewport.width - clearTrailing
        let minY = clearTop
        let maxY = camera.viewport.height - clearBottom

        var candidates: [(anchor: Anchor, x: Float, y: Float, dist: Float)] = []
        for anchor in anchors {
            let dist = (anchor.position - eye).length
            guard dist <= maxDistance,
                  let pt = camera.screenPoint(of: anchor.position, through: matrix),
                  pt.x >= minX, pt.x <= maxX, pt.y >= minY, pt.y <= maxY
            else { continue }
            candidates.append((anchor, pt.x.rounded(), pt.y.rounded(), dist))
        }
        candidates.sort { $0.dist < $1.dist }

        let sepSq = minSeparationPoints * minSeparationPoints
        var placed: [Placed] = []
        placed.reserveCapacity(min(limit, candidates.count))
        for item in candidates {
            guard placed.count < limit else { break }
            let overlaps = placed.contains { existing in
                let dx = existing.x - item.x
                let dy = existing.y - item.y
                return dx * dx + dy * dy < sepSq
            }
            if overlaps { continue }
            placed.append(Placed(
                anchor: item.anchor,
                x: item.x,
                y: item.y,
                named: item.dist < namedWithin
            ))
        }
        return placed
    }
}
