import Foundation
import GameCore
import Map3DMeshData

/// Decision 1068 (`OLD-STATION-INTEGRATION` priority 2): elevated stations in
/// Japan (`Map3DRegionLook.Buildings.japan`) using the studio's redesigned
/// elevated station kit (`old-port-station-elevated-2026-11/revision-4` and
/// `old-port-station-elevated-side-2026-11/revision-1`):
///
/// - Under-viaduct station houses (`s` 40 m, `l` 60 m) for conventional
///   unexpanded elevated stations (and curved / multi-track elevated stations
///   where the 76 m roofed box does not fit).
/// - 76 m modular roofed box stations (`roofed-base-2side(-low)`, three 20 m
///   bodies with central stair opening, two 8 m closed end walls, and sculpted
///   roof) for Shinkansen and expanded elevated stations, in both island
///   (`±5.5 m` tracks) and side-platform (`±2.5 m` tracks, `7.30 m` outer
///   platform edge, `2.55 m` floor slab band to `±9.85 m` inner wall) layouts.
/// - Pier exclusion inside each station's footprint with one boundary pier
///   added just outside each end on every passing viaduct (precedents:
///   decisions 869 and 1035).
///
/// Model space: metres, +x along the platforms, +y across the tracks, +z up;
/// ground at z 0, standard rail top at z 10.0 m (vertically stretched for
/// `railTop ∈ [6.0, 15.0]` without deforming any window pane).
enum Map3DOldElevatedStation {
    /// Which elevated station assembly a station takes.
    enum Kind: Equatable, Sendable {
        /// Under-viaduct station house (`s` 40 m when false, `l` 60 m when true).
        case underViaduct(large: Bool)
        /// 76 m roofed box station over an island platform (tracks `±5.5 m`).
        case roofedIsland
        /// 76 m roofed box station over two side platforms (tracks `±2.5 m`).
        case roofedSide

        var isRoofed: Bool {
            switch self {
            case .underViaduct: false
            case .roofedIsland, .roofedSide: true
            }
        }
    }

    /// Vertical stretch rule for each model family (exact port of studio
    /// `revision-4/tools/build.py`).
    enum Stretch: Sendable {
        case underViaduct
        case roofedBaseStandard
        case roofedBaseLow
        case roofedBody
        case roofedEnd
        case roofedRoof

        func apply(_ z: Float, railTop: Float) -> Float {
            let h = min(max(railTop, 6), 15)
            switch self {
            case .underViaduct:
                let targetH = h - 2.15
                let delta = targetH - 7.85
                let h1: Float, h2: Float
                if delta >= 0 {
                    h1 = 1.95
                    h2 = 3.30 + delta
                } else {
                    let t = (4.00 + delta) / 4.00
                    h1 = 1.15 + 0.80 * t
                    h2 = 0.10 + 3.20 * t
                }
                if z <= 0.10 { return z }
                if z < 2.05 { return 0.10 + (z - 0.10) * (h1 / 1.95) }
                if z <= 4.10 { return z + (h1 - 1.95) }
                if z < 7.40 { return (2.15 + h1) + (z - 4.10) * (h2 / 3.30) }
                return z + delta
            case .roofedBaseStandard:
                let targetTop = h - 1.30
                if z <= 8.20 { return z }
                return 8.20 + (z - 8.20) * ((targetTop - 8.20) / 0.50)
            case .roofedBaseLow:
                let targetTop = h - 1.30
                if z <= 4.30 { return z }
                return 4.30 + (z - 4.30) * ((targetTop - 4.30) / 0.40)
            case .roofedBody:
                let targetJoin = h - 1.30
                if z <= 8.70 { return z * (targetJoin / 8.70) }
                return z + (h - 10.0)
            case .roofedEnd:
                let targetSill = h - 3.70
                if z <= 6.30 { return z * (targetSill / 6.30) }
                return z + (h - 10.0)
            case .roofedRoof:
                return z + (h - 10.0)
            }
        }
    }

    /// The 13 shared palette slots from `Map3DPalette` (zero new colours).
    static let meshPalette: [UInt32] = [
        Map3DPalette.tileWhite, Map3DPalette.cityConcreteWalls[4], Map3DPalette.concrete,
        Map3DPalette.tankSteel, Map3DPalette.steel, Map3DPalette.arcade,
        Map3DPalette.roofSlate, Map3DPalette.dark, Map3DPalette.timber,
        Map3DPalette.hallRoofs[1], Map3DPalette.shadedGlass, Map3DPalette.tinAwnings[3],
        Map3DPalette.gold,
    ]

    static let models: [String: Map3DModelPack.Model] = {
        var out: [String: Map3DModelPack.Model] = [:]
        for (name, text) in encoded {
            guard let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { continue }
            out[name] = Map3DRedCommuter.decodedMesh([UInt8](data), named: "old-port-station-elevated-" + name,
                                                     palette: meshPalette)
        }
        return out
    }()

    /// The decoded model `name`, near or `far` (models without a `-far`
    /// variant return their near mesh).
    static func model(_ name: String, far: Bool = false) -> Map3DModelPack.Model? {
        if far, let distant = models[name + "-far"] { return distant }
        return models[name]
    }

    // MARK: Sizes (studio `report.json`)

    static let boxHalfLength: Float = 38
    static let boxOuterHalfWidth: Float = 13.85
    static let boxInnerWall: Float = 9.85
    static let sidePlatformOuterLimit: Float = 8.2
    static let smallHalfLength: Float = 20
    static let largeHalfLength: Float = 30
    static let minRailTop: Float = 5.5
    static let standardRailTop: Float = 10.0

    // MARK: Planning

    struct Plan: Equatable, Sendable {
        let kind: Kind
        /// The station's lateral centre across the reference platform line.
        let centre: Float

        var halfLength: Float {
            switch kind {
            case .roofedIsland, .roofedSide: boxHalfLength
            case .underViaduct(large: true): largeHalfLength
            case .underViaduct(large: false): smallHalfLength
            }
        }

        var footprintHalfWidth: Float {
            switch kind {
            case .roofedIsland, .roofedSide: boxOuterHalfWidth
            case .underViaduct(large: true): 2.94
            case .underViaduct(large: false): 2.56
            }
        }

        /// Pier exclusion zone dimensions (`|along| <= pierHalfLength`,
        /// `|across| <= pierHalfWidth`) and where boundary piers stand
        /// (`along = ±endPierAlong`).
        var pierHalfLength: Float { halfLength + 2.0 }
        var pierHalfWidth: Float { kind.isRoofed ? 11.0 : 7.5 }
        var endPierAlong: Float { halfLength + 3.5 }
    }

    /// Chooses the elevated station plan for the platforms met along a
    /// station's middle (`bodies`), the tracks met (`tracks`), whether the
    /// station serves high-speed lines, its `expansion`, total platform count
    /// and longest platform length.
    static func plan(bodies: [Map3DStationFootbridge.Body], tracks: [Float], highSpeed: Bool,
                     expansion: StationExpansion?, platformCount: Int, longestLength: Float) -> Plan? {
        let all = Map3DStationFootbridge.merged(bodies), sortedTracks = tracks.sorted()
        guard !all.isEmpty else { return nil }
        if (highSpeed || expansion != nil) && longestLength >= boxHalfLength * 2 {
            if let roofed = roofedPlan(all, tracks: sortedTracks) { return roofed }
        }
        let wantLarge = expansion != nil || platformCount >= 3
        let large = wantLarge && longestLength >= largeHalfLength * 2
        guard longestLength >= smallHalfLength * 2 else { return nil }
        let low = all.map(\.low).min() ?? 0, high = all.map(\.high).max() ?? 0
        return Plan(kind: .underViaduct(large: large), centre: (low + high) / 2)
    }

    private static func roofedPlan(_ all: [Map3DStationFootbridge.Body], tracks: [Float]) -> Plan? {
        if all.count == 1 {
            let island = all[0]
            let near = tracks.filter { abs($0 - island.middle) <= 10.5 }
            guard near.count == 2, let a = near.first, let b = near.last,
                  a < island.low + 0.2, b > island.high - 0.2 else { return nil }
            let halfSpacing = (b - a) / 2
            guard halfSpacing >= 4.0 && halfSpacing <= 7.0 else { return nil }
            let centre = (a + b) / 2
            guard !tracks.contains(where: { $0 != a && $0 != b && abs($0 - centre) < 10.5 }) else { return nil }
            return Plan(kind: .roofedIsland, centre: centre)
        }
        if all.count == 2 {
            let low = all[0], high = all[1]
            let between = tracks.filter { $0 > low.high - 0.2 && $0 < high.low + 0.2 }
            guard between.count == 2 else { return nil }
            let spacing = between[1] - between[0]
            guard spacing >= 3.5 && spacing <= 6.5 else { return nil }
            let centre = (between[0] + between[1]) / 2
            // Both side platforms must sit inside the 7.30 m outer edge band
            // (with margin for game platform widths), leaving the 2.55 m
            // floor slab band to the ±9.85 m inner wall.
            guard centre - low.low <= sidePlatformOuterLimit, high.high - centre <= sidePlatformOuterLimit else { return nil }
            guard !tracks.contains(where: { $0 != between[0] && $0 != between[1] && abs($0 - centre) < 10.5 }) else { return nil }
            return Plan(kind: .roofedSide, centre: centre)
        }
        return nil
    }

    /// Appends `model` into `mesh` at `origin` with basis `(forward, left, up)`,
    /// vertically stretched by `stretch` for `railTop`, shifted along x by
    /// `xOffset`, and optionally rotated 180° around z (`flipX`, preserving
    /// winding).
    static func append(_ model: Map3DModelPack.Model, to mesh: inout Map3DMesh, at origin: Map3DPoint,
                       forward: Map3DPoint, left: Map3DPoint, railTop: Float, stretch: Stretch,
                       xOffset: Float = 0, flipX: Bool = false) {
        let vertices = model.vertices
        for start in stride(from: 0, to: vertices.count, by: 3) {
            let a = vertices[start], b = vertices[start + 1], c = vertices[start + 2]
            func transform(_ v: Map3DVertex) -> Map3DPoint {
                let px = flipX ? -v.x + xOffset : v.x + xOffset
                let py = flipX ? -v.y : v.y
                let pz = stretch.apply(v.z, railTop: railTop)
                return origin + forward * px + left * py + Map3DPoint.up * pz
            }
            let p0 = transform(a), p1 = transform(b), p2 = transform(c)
            let normal = (p1 - p0).cross(p2 - p0).normalized ?? Map3DPoint.up
            mesh.appendTriangle([
                Map3DVertex(p0, normal: normal, color: a.color, layer: a.layer),
                Map3DVertex(p1, normal: normal, color: b.color, layer: b.layer),
                Map3DVertex(p2, normal: normal, color: c.color, layer: c.layer),
            ])
        }
    }
}

// MARK: - Scene integration

extension Map3DScene.Builder {
    /// Decision 1068: a pier-exclusion zone around an elevated station, plus
    /// the boundary pier offsets just outside each end.
    struct ElevatedPierExclusion: Sendable {
        let origin: Map3DPoint
        let forward: Map3DPoint
        let left: Map3DPoint
        let halfLength: Float
        let halfWidth: Float
        let endPierAlong: Float

        func contains(_ point: Map3DPoint) -> Bool {
            let d = point - origin
            let along = abs(d.x * forward.x + d.z * forward.z)
            let across = abs(d.x * left.x + d.z * left.z)
            return along <= halfLength && across <= halfWidth
        }
    }

    /// Decision 1068: an elevated station planned for the scene.
    struct PlacedElevatedStation {
        let plan: Map3DOldElevatedStation.Plan
        /// Ground origin under the station's middle (`origin.y == railY - stretchedRailTop`).
        let origin: Map3DPoint
        let forward: Map3DPoint
        let left: Map3DPoint
        let railTop: Float

        var pierExclusion: ElevatedPierExclusion {
            ElevatedPierExclusion(origin: origin, forward: forward, left: left,
                                  halfLength: plan.pierHalfLength, halfWidth: plan.pierHalfWidth,
                                  endPierAlong: plan.endPierAlong)
        }

        func point(_ x: Float, _ y: Float, _ z: Float) -> Map3DPoint {
            origin + forward * x + left * y + Map3DPoint.up * z
        }
    }

    /// Decision 1068: plans an elevated station for the elevated platforms
    /// `indices` (of ``PlatformState/laidPlatforms``) among `tracks`.
    mutating func planElevatedStation(_ id: StationID, indices: [Int], tracks: [Map3DStreetLife.Path],
                                      highSpeed: Bool, expansion: StationExpansion?) -> PlacedElevatedStation? {
        typealias Old = Map3DOldElevatedStation
        typealias Bridge = Map3DStationFootbridge
        let laid = state.platforms.laidPlatforms
        let paths = indices.compactMap { index in Map3DStreetLife.Path(laid[index].line).map { (index: index, path: $0) } }
        guard paths.count == indices.count, let reference = paths.max(by: { $0.path.length < $1.path.length }) else { return nil }
        let here = reference.path.at(reference.path.length / 2)
        var bodies: [Bridge.Body] = [], railHeights: [Float] = []
        for (index, path) in paths {
            let platform = laid[index]
            guard let meeting = Self.meeting(of: path, across: here.right, through: here.point),
                  abs(meeting.direction.dot(here.along)) >= 0.99 else { return nil }
            let same: Float = meeting.direction.dot(here.along) >= 0 ? 1 : -1
            let middle = meeting.lateral + platform.offset * same
            bodies.append(Bridge.Body(low: middle - platform.width / 2, high: middle + platform.width / 2, fits: true))
            railHeights.append(meeting.height)
        }
        guard let maxRail = railHeights.max(), let minRail = railHeights.min(), maxRail - minRail <= 0.5 else { return nil }
        let railY = (maxRail + minRail) / 2
        var laterals: [Float] = []
        for track in tracks where track.boxDistance(to: here.point) <= 80 {
            guard let meeting = Self.meeting(of: track, across: here.right, through: here.point),
                  abs(meeting.height - railY) <= 1.5 else { continue }
            laterals.append(meeting.lateral)
        }
        guard var plan = Old.plan(bodies: bodies, tracks: laterals, highSpeed: highSpeed,
                                  expansion: expansion, platformCount: indices.count, longestLength: reference.path.length) else { return nil }
        // Verify straightness for a 76 m roofed box; if curved, fall back to
        // an under-viaduct house if it fits.
        if plan.kind.isRoofed {
            let half = Old.boxHalfLength
            let straight = paths.allSatisfy { _, path in
                guard let meeting = Self.meeting(of: path, across: here.right, through: here.point),
                      meeting.along - half >= 0, meeting.along + half <= path.length else { return false }
                return [meeting.along - half, meeting.along + half].allSatisfy { end in
                    let at = path.at(end)
                    let offset = Map3DPoint(at.point.x - here.point.x, 0, at.point.z - here.point.z).dot(here.right)
                    return abs(offset - meeting.lateral) < 0.5
                }
            }
            if !straight {
                guard let fallback = Old.plan(bodies: bodies, tracks: laterals, highSpeed: false,
                                              expansion: nil, platformCount: indices.count, longestLength: reference.path.length) else { return nil }
                plan = fallback
            }
        }
        let originXZ = here.point + here.right * plan.centre
        let groundY = drawnGround(x: originXZ.x, z: originXZ.z)
        let rawRailTop = railY - groundY
        guard rawRailTop >= Old.minRailTop else { return nil }
        let railTop = min(max(rawRailTop, 6), 15)
        let forward = here.along
        let left = Map3DPoint.up.cross(forward)
        // Orient `left` to match `here.right` so lateral offsets match.
        let (alignedForward, alignedLeft) = left.dot(here.right) >= 0 ? (forward, left) : (forward * -1, left * -1)
        let origin = Map3DPoint(originXZ.x, railY - railTop, originXZ.z)
        return PlacedElevatedStation(plan: plan, origin: origin, forward: alignedForward, left: alignedLeft, railTop: railTop)
    }

    /// Decision 1068: draws the elevated station (near and far) in its own
    /// colours and returns the cells under its footprint.
    mutating func addElevatedStation(_ placed: PlacedElevatedStation) -> Set<Map3DScene.ChunkKey> {
        typealias Old = Map3DOldElevatedStation
        let plan = placed.plan
        var near = Map3DMesh(), far = Map3DMesh()
        for distant in [false, true] {
            var mesh = Map3DMesh()
            switch plan.kind {
            case let .underViaduct(large):
                let name = large ? "l" : "s"
                guard let model = Old.model(name, far: distant) else { return [] }
                Old.append(model, to: &mesh, at: placed.origin, forward: placed.forward, left: placed.left,
                           railTop: placed.railTop, stretch: .underViaduct)
            case .roofedIsland, .roofedSide:
                let isSide = plan.kind == .roofedSide
                let low = placed.railTop < Old.standardRailTop
                let baseName = low ? "roofed-base-2side-low" : "roofed-base-2side"
                let baseStretch: Old.Stretch = low ? .roofedBaseLow : .roofedBaseStandard
                let bodyName = isSide ? "roofed-body-side" : "roofed-body"
                let stairsName = isSide ? "roofed-body-stairs-side" : "roofed-body-stairs"
                let endName = isSide ? "roofed-end-side" : "roofed-end"
                guard let base = Old.model(baseName, far: distant),
                      let body = Old.model(bodyName, far: distant),
                      let stairs = Old.model(stairsName, far: distant),
                      let end = Old.model(endName, far: distant),
                      let roof = Old.model("roofed-roof", far: distant),
                      let roofEnd = Old.model("roofed-roof-end", far: distant) else { return [] }
                Old.append(base, to: &mesh, at: placed.origin, forward: placed.forward, left: placed.left,
                           railTop: placed.railTop, stretch: baseStretch)
                Old.append(body, to: &mesh, at: placed.origin, forward: placed.forward, left: placed.left,
                           railTop: placed.railTop, stretch: .roofedBody, xOffset: -20)
                Old.append(stairs, to: &mesh, at: placed.origin, forward: placed.forward, left: placed.left,
                           railTop: placed.railTop, stretch: .roofedBody, xOffset: 0)
                Old.append(body, to: &mesh, at: placed.origin, forward: placed.forward, left: placed.left,
                           railTop: placed.railTop, stretch: .roofedBody, xOffset: 20)
                Old.append(end, to: &mesh, at: placed.origin, forward: placed.forward, left: placed.left,
                           railTop: placed.railTop, stretch: .roofedEnd, xOffset: 30, flipX: false)
                Old.append(end, to: &mesh, at: placed.origin, forward: placed.forward, left: placed.left,
                           railTop: placed.railTop, stretch: .roofedEnd, xOffset: -30, flipX: true)
                for xOff: Float in [-20, 0, 20] {
                    Old.append(roof, to: &mesh, at: placed.origin, forward: placed.forward, left: placed.left,
                               railTop: placed.railTop, stretch: .roofedRoof, xOffset: xOff)
                }
                Old.append(roofEnd, to: &mesh, at: placed.origin, forward: placed.forward, left: placed.left,
                           railTop: placed.railTop, stretch: .roofedRoof, xOffset: 30, flipX: false)
                Old.append(roofEnd, to: &mesh, at: placed.origin, forward: placed.forward, left: placed.left,
                           railTop: placed.railTop, stretch: .roofedRoof, xOffset: -30, flipX: true)
            }
            if distant { far = mesh } else { near = mesh }
        }
        Map3DLook.restyle(&near, keeping: keptColours, strength: Map3DStationKit.houseLook)
        Map3DLook.restyle(&far, keeping: keptColours, strength: Map3DStationKit.houseLook)
        let key = key(of: placed.origin)
        if !isCoarse(key) {
            ownColourNear[key, default: Map3DMesh()].append(near)
            state.stations.houseTriangleCount += near.triangleCount
        }
        ownColourFar[key, default: Map3DMesh()].append(far)
        let hl = plan.halfLength, hw = plan.footprintHalfWidth
        let corners = [(-hl, -hw), (hl, -hw), (hl, hw), (-hl, hw)].map { placed.point($0.0, $0.1, 0) }
        let cell = Double(Land.cellLength)
        func index(_ value: Float, _ origin: Double) -> Int { Int(((origin + Double(value) * Self.metre) / cell).rounded(.down)) }
        let columns = corners.map { index($0.x, originX) }, rows = corners.map { index($0.z, originY) }
        var cells = Set<Map3DScene.ChunkKey>()
        for row in rows.min()!...rows.max()! { for column in columns.min()!...columns.max()! { cells.insert(Map3DScene.ChunkKey(column: column, row: row)) } }
        state.stations.houseFootprints.append(corners)
        return cells
    }
}

extension Map3DOldElevatedStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DOldElevatedStationMesh.encoded }
}
