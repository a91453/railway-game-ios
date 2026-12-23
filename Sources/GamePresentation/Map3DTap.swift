import Foundation
import GameCore

/// Decision 517 續 (BUILD3D-2, PR 2): a tap on the 3D map while only
/// looking at it does what a tap on the 2D map does to a station (decision
/// 119: tap to look, hold to change): the station under the finger is
/// selected and its tag stands under it, here where it is drawn in 3D.
/// The finger's ground point comes from ``Map3DPick``, and the station is
/// found as the 2D map finds one (``GameSession/holdMap(at:reach:)``):
/// within half the reach first, then the whole reach, the reach being
/// ``NetworkBuilding/touchRadius`` points at the depth the finger landed.
/// Decision 1848: it also adds the station to a new line being picked, and
/// the building bar's remove and train tools take their taps here.
public enum Map3DTap {
    /// How many world units ``NetworkBuilding/touchRadius`` points cover
    /// at scene point `point` seen by `camera`: the screen's metres per
    /// point at that depth (its distance from the eye along the way the
    /// camera looks), so a station afar is reached as far on the screen as
    /// one near, as on the 2D map.
    public static func reach(at point: Map3DPoint, camera: Map3DCamera) -> Int64 {
        let eye = camera.eye
        let look = (camera.target - eye).normalized ?? Map3DPoint(0, -1, 0)
        let depth = max((point - eye).dot(look), 1)
        let metresPerPoint = 2 * depth * tanf(camera.fieldOfViewTall / 2) / max(camera.viewport.height, 1)
        return Int64((Double(metresPerPoint) * NetworkBuilding.touchRadius * Double(WorldCoordinate.unitsPerMetre)).rounded())
    }

    /// Where a station's tag stands in the scene: over the station's
    /// point, at the ground there up to where track is drawn
    /// (``Map3DScene/railLift``). `nil` for an ID `world` does not have.
    public static func anchor(of id: StationID, in world: GameWorld, space: Map3DPick.Space, ground: Map3DPick.Ground) -> Map3DPoint? {
        guard let station = world.station(id: id) else { return nil }
        var point = space.point(WorldCoordinate(x: station.location.x, y: station.location.y))
        point.y = ground(point.x, point.z) + Map3DScene.railLift
        return point
    }

    /// How far under the station the tag's top stands, in points: clear of
    /// a finger still over the station.
    public static let tagGap: Float = 14
    /// How far the tag keeps from the view's edges, in points.
    public static let tagMargin: Float = 8

    /// Where the top left of a tag `width` × `height` points stands for a
    /// station drawn at (`x`, `y`) in a view `viewport` points, its edges
    /// `clear` points kept free (the controls along them): centred under
    /// the station, or over it when there is no room under; moved in to
    /// stay in the view. `nil` when the station is drawn outside the free
    /// part of the view (the tag would point at nothing).
    public static func tagOrigin(under x: Float, _ y: Float, width: Float, height: Float, viewport: (width: Float, height: Float),
                                 clear: (top: Float, leading: Float, bottom: Float, trailing: Float) = (0, 0, 0, 0)) -> (x: Float, y: Float)? {
        let left = clear.leading + tagMargin, right = viewport.width - clear.trailing - tagMargin
        let top = clear.top + tagMargin, bottom = viewport.height - clear.bottom - tagMargin
        guard x >= left, x <= right, y >= top, y <= bottom else { return nil }
        let originX = min(max(x - width / 2, left), max(right - width, left))
        let under = y + tagGap
        let originY = under + height <= bottom ? under : max(y - tagGap - height, top)
        return (originX, originY)
    }
    /// Minimum ground-plane reach (metres) when matching a tap against a
    /// station's platform track polyline, wide enough to cover island/side
    /// platforms and canopies when zoomed close in 3D.
    public static let platformReachMetres: Int64 = 24

    /// Finds the station whose platform track polyline passes nearest `point`
    /// within `max(reach, platformReachMetres)`, so tapping anywhere along a
    /// 3D station platform (not only at `station.location`) selects the station.
    public static func stationOnPlatform(near point: PlanPoint, in world: GameWorld, within reach: Int64) -> StationID? {
        let limit = Double(max(reach, platformReachMetres * WorldCoordinate.unitsPerMetre))
        let limitSq = limit * limit
        let px = Double(point.x), py = Double(point.y)
        var best: (station: StationID, distSq: Double)?

        for platform in world.network.platforms {
            guard let points = world.trackGeometry(of: platform.edge)?.points, !points.isEmpty else { continue }
            var minDistSq = Double.greatestFiniteMagnitude
            if points.count == 1 {
                let dx = px - Double(points[0].x), dy = py - Double(points[0].y)
                minDistSq = dx * dx + dy * dy
            } else {
                for i in 0..<(points.count - 1) {
                    let ax = Double(points[i].x), ay = Double(points[i].y)
                    let bx = Double(points[i + 1].x), by = Double(points[i + 1].y)
                    let abx = bx - ax, aby = by - ay
                    let lenSq = abx * abx + aby * aby
                    let dSq: Double
                    if lenSq <= 1e-6 {
                        let dx = px - ax, dy = py - ay
                        dSq = dx * dx + dy * dy
                    } else {
                        let t = max(0, min(1, ((px - ax) * abx + (py - ay) * aby) / lenSq))
                        let cx = ax + abx * t, cy = ay + aby * t
                        let dx = px - cx, dy = py - cy
                        dSq = dx * dx + dy * dy
                    }
                    if dSq < minDistSq { minDistSq = dSq }
                }
            }
            guard minDistSq <= limitSq else { continue }
            if best == nil || minDistSq < best!.distSq {
                best = (platform.station, minDistSq)
            }
        }
        return best?.station
    }

    /// Decision 1848: where red beacons stand along the track `edge` the
    /// remove tool would take down: both its ends and between them no
    /// farther than 40 m apart, 24 at most, at the track's height. Empty for
    /// an edge `world` does not have.
    public static func removalMarks(along edge: TrackEdgeID, in world: GameWorld) -> [WorldCoordinate] {
        guard let length = world.network.edge(edge)?.length, let geometry = world.trackGeometry(of: edge) else { return [] }
        let gaps = min(max(length / (40 * WorldCoordinate.unitsPerMetre), 1), 23)
        return (0...gaps).map { geometry.location(at: length * $0 / gaps).position }
    }
}

/// Decision 1848 (UI-D): what the 3D map's building bar can do without
/// leaving 3D: lay track, put up a station, build the city, take down
/// track or a building, and buy, place and send trains. Decision 1859
/// (UI-D2): and the tools of its More menu, which were the 2D map's.
public enum Map3DQuickBuildTool: CaseIterable, Hashable, Sendable {
    case track
    case station
    case city
    case remove
    case train
    /// Buses, roads and ferries (``ConstructionTool/bus``).
    case bus
    case zoning
    case passingLoop
    case depot
    case cableway

    /// The five always in the bar.
    public static let main: [Map3DQuickBuildTool] = [.track, .station, .city, .remove, .train]
    /// Those the bar's More menu lists, in order.
    public static let more: [Map3DQuickBuildTool] = [.bus, .zoning, .passingLoop, .depot, .cableway]

    /// Whether the More menu lists it.
    public var isInMoreMenu: Bool { Self.more.contains(self) }

    /// Its name in the bar.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .track: language.text("Lay track", "鋪軌")
        case .station: language.text("Station", "設站")
        case .city: language.text("City", "造鎮")
        case .remove: language.text("Remove", "拆除")
        case .train: language.text("Train", "列車")
        case .bus: BuildToolbarButton.bus.title(in: language)
        case .zoning: BuildToolbarButton.zoning.title(in: language)
        case .passingLoop: NetworkToolMode.passingLoop.title(in: language)
        case .depot: NetworkToolMode.depot.title(in: language)
        case .cableway: NetworkToolMode.cableway.title(in: language)
        }
    }

    /// The end of its accessibility identifier.
    public var identifier: String { "\(self)" }
}

/// Decision 1848: the tools that still work on the 2D map, listed in the
/// building bar's More menu: there to build, back in 3D when done
/// (``Map3DBuildReturn``).
public enum Map3DFlatTool: CaseIterable, Hashable, Sendable {
    case expandMap

    /// Its name, the one the 2D map's own button has.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .expandMap: language.text("Expand Map", "擴建地圖")
        }
    }

    /// The end of its accessibility identifier.
    public var identifier: String { "\(self)" }
}

/// Decision 1848: what the 3D map's remove tool has under the finger, taken
/// down once the player confirms.
public enum Map3DRemoval: Hashable, Sendable {
    case track(TrackEdgeID)
    case building(PlacedBuildingID)

    public var isBuilding: Bool {
        if case .building = self { true } else { false }
    }
}

extension GameSession {
    /// Review L19, P3-16: the station a tap on the 3D map that landed on
    /// `hit` would select (``tapMap3D(at:reach:)``), without selecting
    /// it: a station under the finger comes before the long body of an
    /// aircraft taxiing beside it.
    public func stationUnderMap3D(at hit: Map3DPick.Hit, reach: Int64) -> StationID? {
        guard tool == .select || isPickingLineStops, tutorial == nil else { return nil }
        return stationOnMap3D(at: hit.plan, reach: reach)
    }

    /// A tap on the 3D map that landed on `hit`, reaching `reach` world
    /// units (``Map3DTap/reach(at:camera:)``): selects the station there,
    /// as ``holdMap(at:reach:)`` finds one (or anywhere along its 3D
    /// platforms), and returns it; elsewhere lets go of what was selected,
    /// so the tag goes, and returns `nil`. Only while looking at the map
    /// (the select tool, no tutorial). Never changes the world.
    ///
    /// Decision 1848: while a new line's stations are picked, whichever tool
    /// is chosen, the station also joins the line's draft, as a tap on the
    /// 2D map adds it (``tapMap(at:reach:)``), and a tap beside every
    /// station leaves the draft as it is.
    @discardableResult
    public func tapMap3D(at hit: Map3DPick.Hit, reach: Int64) -> StationID? {
        guard tool == .select || isPickingLineStops, tutorial == nil else { return nil }
        if let id = stationOnMap3D(at: hit.plan, reach: reach) {
            pickStationOnMap3D(id)
            return id
        }
        clearSelection()
        // Decision 585 續 (FERRY-STATION-TAP): a real ferry station opens its ferry.
        if !isPickingLineStops { openRealFerryStation(at: hit.plan) }
        return nil
    }

    /// The station at `point` on the 3D map: its mark within half the reach,
    /// then the whole of it, then anywhere along its platforms.
    func stationOnMap3D(at point: PlanPoint, reach: Int64) -> StationID? {
        guard world.bounds.contains(point) else { return nil }
        return (world.station(near: point, within: reach / 2) ?? world.station(near: point, within: reach))?.id
            ?? Map3DTap.stationOnPlatform(near: point, in: world, within: reach)
    }

    /// Selects station `id` picked on the 3D map (its platform, its mark or
    /// its pin) and, while a new line's stations are picked, adds it to the
    /// draft. Returns whether it did what was asked: a stop the draft
    /// refuses keeps the message saying why, as on the 2D map.
    @discardableResult
    public func pickStationOnMap3D(_ id: StationID) -> Bool {
        guard world.station(id: id) != nil else { return false }
        selectStation(id)
        return isPickingLineStops && tutorial == nil ? appendToLineDraft(id) : true
    }

    /// The stations picked for the new line, in order, for the 3D map's
    /// draft bar: "Ashford → Brookfield".
    public var lineDraftNamesText: String {
        lineDraft.compactMap { world.station(id: $0)?.name }.joined(separator: " → ")
    }
}

// MARK: - Decision 1848: building in 3D

extension GameSession {
    /// The 3D map's tool that the tool and mode chosen now are, or `nil`
    /// where 3D has none (looking at the map, and ``Map3DFlatTool``'s): a
    /// panel over the 3D map that chose one goes on building there, and one
    /// that chose another goes to the 2D map.
    public var map3DQuickBuildTool: Map3DQuickBuildTool? {
        guard tutorial == nil else { return nil }
        switch tool {
        case .select: return nil
        case .train: return .train
        case .bus: return .bus
        case .network:
            switch networkMode {
            case .build: return .track
            case .platform: return .station
            case .remove: return .remove
            case .passingLoop: return .passingLoop
            case .depot: return .depot
            case .cableway: return .cableway
            }
        case .building:
            switch buildingMode {
            case .build: return .city
            case .zone: return .zoning
            case .demolish, .sell: return nil
            }
        }
    }

    /// The building bar's tools this game offers, in order: in a lesson
    /// only those unlocked (decision 266).
    public var map3DQuickBuildTools: [Map3DQuickBuildTool] {
        Map3DQuickBuildTool.main.filter(offersOnMap3D)
    }

    /// The tools of the bar's More menu this game offers, in order
    /// (decision 1859).
    public var map3DMoreTools: [Map3DQuickBuildTool] {
        guard tutorial == nil else { return [] }
        return Map3DQuickBuildTool.more.filter(offersOnMap3D)
    }

    private func offersOnMap3D(_ tool: Map3DQuickBuildTool) -> Bool {
        switch tool {
        case .track, .station, .remove: true
        case .city, .zoning: allows(ConstructionTool.building)
        case .train: allows(ConstructionTool.train)
        case .bus: allows(ConstructionTool.bus)
        case .passingLoop: allows(NetworkToolMode.passingLoop)
        case .depot: allows(NetworkToolMode.depot)
        case .cableway: allows(NetworkToolMode.cableway)
        }
    }

    /// Chooses the building bar's `tool` on the 3D map, with nothing picked
    /// for it yet. The train tool keeps the station or train selected, as
    /// on the 2D map: it is where the train goes. Never changes the world
    /// but its clock (``selectTool(_:)``).
    public func chooseMap3DTool(_ tool: Map3DQuickBuildTool) {
        clearBuildingSite()
        clearNetworkDraft()
        map3DDraws = false
        if tool != .train || selectedBuildingID != nil { clearSelection() }
        switch tool {
        case .track:
            selectTool(.network)
            setNetworkMode(.build)
        case .station:
            selectTool(.network)
            setNetworkMode(.platform)
        case .remove:
            selectTool(.network)
            setNetworkMode(.remove)
        case .city:
            selectTool(.building)
            buildingMode = .build
            let offered = buildingKindsOffered
            if !offered.contains(buildingKind), let first = offered.first {
                buildingKind = first
            }
        case .train:
            selectTool(.train)
        case .bus:
            choose(.bus)
        case .zoning:
            choose(.zoning)
        case .passingLoop:
            selectTool(.network)
            setNetworkMode(.passingLoop)
        case .depot:
            selectTool(.network)
            setNetworkMode(.depot)
        case .cableway:
            selectTool(.network)
            setNetworkMode(.cableway)
        }
    }

    /// Building in 3D ends: what was picked is let go, and the track tools
    /// do not open on removing the next time.
    public func leaveMap3DTool() {
        clearNetworkDraft()
        // Nor on one of the More menu's (decision 1859).
        if networkMode != .build, networkMode != .platform { setNetworkMode(.build) }
        clearBuildingSite()
        clearSelection()
        selectTool(.select)
    }

    // MARK: The tools of the 2D map

    /// The tools the bar's More menu offers in this game, in order.
    public var map3DFlatTools: [Map3DFlatTool] {
        guard tutorial == nil else { return [] }
        return Map3DFlatTool.allCases.filter { tool in
            switch tool {
            case .expandMap: buysMap
            }
        }
    }

    /// Chooses `tool` for the 2D map, what was picked in 3D let go.
    public func chooseFlatTool(_ tool: Map3DFlatTool) {
        clearNetworkDraft()
        clearBuildingSite()
        clearSelection()
        switch tool {
        case .expandMap: startChoosingMapTile()
        }
    }

    // MARK: Taking down

    /// A tap with the 3D map's remove tool: picks the building of the
    /// company's under the finger, or else the track within reach, or else
    /// the nearest such building within reach. Nothing is taken down until
    /// ``confirmMap3DRemoval()``. Never changes the world.
    public func tapMap3DRemoval(at point: PlanPoint, reach: Int64) {
        guard world.bounds.contains(point) else { return }
        clearNetworkDraft()
        clearSelection()
        // How far `point` is outside a building's square, squared; 0 on it.
        func outside(_ building: PlacedBuilding) -> Int64 {
            let dx = max(building.minX - point.x, 0, point.x - building.maxX)
            let dy = max(building.minY - point.y, 0, point.y - building.maxY)
            return dx > reach || dy > reach ? .max : dx * dx + dy * dy
        }
        let nearest = world.placedBuildings
            .map { (id: $0.id, distance: outside($0)) }
            .min { ($0.distance, $0.id.rawValue) < ($1.distance, $1.id.rawValue) }
        if let nearest, nearest.distance == 0 {
            selectedBuildingID = nearest.id
        } else if let track = world.trackEdgePoint(near: point, within: reach) {
            networkEdgePoint = track
        } else if let nearest, nearest.distance <= reach * reach {
            selectedBuildingID = nearest.id
        }
    }

    /// What the remove tool has picked and is still there.
    public var map3DRemoval: Map3DRemoval? {
        guard map3DQuickBuildTool == .remove else { return nil }
        if let id = selectedBuildingID, world.placedBuilding(id: id) != nil { return .building(id) }
        if let id = networkEdgePoint?.edge, world.network.edge(id) != nil { return .track(id) }
        return nil
    }

    /// What the remove tool would take down: the track's length, structure
    /// and platforms, or the building's name and what demolishing it costs.
    public var map3DRemovalText: String? {
        switch map3DRemoval {
        case .track(let id): return world.trackEdgeSummary(id, in: language)
        case .building(let id):
            guard let building = world.placedBuilding(id: id) else { return nil }
            let fee = world.demolitionCost(of: building)
            return [building.kind.title(in: language), fee > .zero ? fee.moneyText : nil].compactMap(\.self).joined(separator: " · ")
        case nil: return nil
        }
    }

    /// Takes down what the remove tool has picked, as the 2D map's tools do
    /// (``removeNetworkEdge()``, ``demolishBuilding(_:)``): one edit that
    /// Undo takes back. What GameCore refuses stays picked, its message
    /// saying why.
    public func confirmMap3DRemoval() {
        switch map3DRemoval {
        case .track: removeNetworkEdge()
        case .building(let id):
            if demolishBuilding(id) { selectedBuildingID = nil }
        case nil: break
        }
    }

    /// Lets go of what the remove tool has picked.
    public func cancelMap3DRemoval() {
        clearNetworkDraft()
        clearSelection()
    }

    // MARK: The new line and trains

    /// The draft bar's ✓: the new line's confirmation card, over the 3D map
    /// (``confirmLineDraft()``). Returns whether there is none to show, the
    /// line having been made at once, so the lines panel opens on it.
    public func confirmLineDraftOnMap3D() -> Bool {
        confirmLineDraft()
        return lineDraft.isEmpty && lineConfirmation == nil
    }

    /// A tap with the 3D map's train tool, as ``tapMap(at:reach:)`` with
    /// the 2D map's: a station right under the finger is where the train
    /// goes; else the train tapped (`train`, the one drawn under the
    /// finger) is the one the tool acts on; else the nearest station within
    /// reach or along its platforms; else the station is let go. Never
    /// changes the world.
    public func tapMap3DTrain(at point: PlanPoint, reach: Int64, train: TrainID?) {
        guard world.bounds.contains(point) else { return }
        if let station = world.station(near: point, within: reach / 2) {
            selectStation(station.id)
        } else if let train, world.train(id: train) != nil {
            tapTrain(train)
        } else if let station = stationOnMap3D(at: point, reach: reach) {
            selectStation(station)
        } else {
            clearSelection()
        }
    }
}
