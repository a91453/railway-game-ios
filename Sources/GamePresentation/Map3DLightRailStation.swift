import Foundation
import GameCore
import Map3DMeshData

/// Decision 1905: the light-rail stop of the station kit's
/// ``Map3DStationKit/Profile/lightRail``, from the local studio's model: two
/// low side platforms with a ramp at each end, each under a white canopy on
/// a row of masts with a glass wind screen, nothing over or between the two
/// tracks. Written here by `tools/landmarks/glb_to_swift.py --turn 0
/// --raise 0.25` (``encoded``): +X along the track, +Y across it, the
/// origin on the ground midway between the two tracks, 5 m apart.
///
/// On the map (``Map3DScene/Builder/addPlatforms(_:frame:suppressed:)``) each
/// of its two platforms stands beside its own track in place of the game's
/// platform and canopy, so it follows a curve and needs no second track.
enum Map3DLightRailStation {
    /// Its materials' colours, in `glb_to_swift.py --materials` order:
    /// roofWhite, steelWhite, railWhite, boxWhite, boxPanel, eaveGrey,
    /// soffitGrey, ribGrey, roofBand, windPane, paneFrame, kerbStone,
    /// floorTile, edgeYellow, benchDark, readerDark: all existing slots.
    static let palette: [UInt32] = [
        Map3DPalette.tankWhite, Map3DPalette.tankWhite, Map3DPalette.tankWhite, Map3DPalette.tankWhite,
        Map3DPalette.concreteWalls[0], Map3DPalette.concreteWalls[0], Map3DPalette.tymetroRoof, Map3DPalette.tymetroRoof,
        Map3DPalette.glazing, Map3DPalette.commPanelGlass, Map3DPalette.commPanelGlass, Map3DPalette.concrete,
        Map3DPalette.steel, Map3DPalette.hallWalls[4], Map3DPalette.tymetroHardware, Map3DPalette.tymetroDark,
    ]
    /// How far its foundations reach under the ground, metres (the
    /// converter's `--raise`, taken off again by ``model(full:)``).
    static let sink: Float = 0.25
    /// Its platforms' top over the ground, metres: a low-floor tram's floor.
    static let top: Float = 0.35
    /// Over the ramps' ends, and its platforms' level part, metres.
    static let length: Float = 38, level: Float = 30
    /// Across it, over the equipment boxes behind the platforms.
    static let width: Float = 16.6
    /// How far each platform's edge stands from the middle.
    static let edge: Float = 3.9
    /// How far each side of the middle nothing stands, at any height.
    static let clear: Float = 3.65
    /// On the map, how far a platform's edge stands from its own track's
    /// middle: ``edge`` less half the 5 m between the tracks.
    static let trackEdge: Float = 1.4
    /// How deep a platform is, and its canopy's posts and boxes with it,
    /// from its edge.
    static let platformDepth: Float = 2.8, depth: Float = 4.4
    /// The base under a platform where the ground lies lower or a viaduct
    /// carries it: its top under the rails (under the ramps' feet), and how
    /// far it shows past the ends and the back.
    static let baseTop: Float = -0.05, baseMargin: Float = 0.2
    /// How far behind the edge the game's own things (an overhead line's
    /// mast) keep, past the canopy's back.
    static let kept: Float = 4

    /// Whether a light rail's platform `length` metres long is drawn as one
    /// of the model's: on the side of its track (not half an `island`),
    /// long enough for the model and with `room` metres to the next track
    /// behind it.
    static func stands(length: Float, island: Bool, room: Float) -> Bool {
        !island && length >= Self.length && room >= trackEdge + depth + 1.6
    }

    /// How far along its track from the platform's middle the model stands,
    /// so its level part lies where the trains stand (decision 859: the head
    /// at the far end the way they come in); 0 where they come both ways.
    static func shift(length: Float, stands: Map3DPlatformProps.Stands) -> Float {
        let most = max(0, (length - Self.length) / 2)
        return stands == .forward ? most : stands == .backward ? -most : 0
    }

    /// How much further back than ``trackEdge`` it stands on `side` (1
    /// right, -1 left) of `track` at `at`: the model is straight, so on the
    /// inside of a curve its ends would reach towards the rails.
    static func standBack(track: Map3DStreetLife.Path, at: Float, side: Float) -> Float {
        let middle = track.at(at)
        return stride(from: -length / 2, through: length / 2, by: 1).map { along in
            (track.at(min(max(at + along, 0), track.length)).point - middle.point).dot(middle.right) * side
        }.max().map { max($0, 0) } ?? 0
    }

    /// The model close by (`full`) or its far model, z 0 the ground; empty
    /// if it does not decode (`Map3DLightRailStationTests` keeps that from
    /// happening).
    static func model(full: Bool) -> LandmarkMesh {
        let name = full ? "tw-kit-light-rail-station" : "tw-kit-light-rail-station-far"
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              var mesh = LandmarkMesh.decodedLandmark(Array(data), full: full, palette: palette, glass: [])
        else { return LandmarkMesh(full: full) }
        for index in mesh.vertices.indices {
            mesh.vertices[index].z -= sink
            // After dark its edge line is lit as the game's platforms' is
            // (decision 721), and its canopy's underside by its lamps.
            let vertex = mesh.vertices[index]
            if vertex.color == Map3DPalette.hallWalls[4] {
                mesh.vertices[index].layer = Map3DVertex.nightLit
            } else if vertex.color == Map3DPalette.tymetroRoof, vertex.nz < -0.5 {
                mesh.vertices[index].layer = Map3DVertex.floodlit
            }
        }
        return mesh
    }

    /// Where a platform stands on a viaduct: the middle of its track beside
    /// it, along it, towards the platform, and half its length. The
    /// viaduct's parapet, higher than the platform, stops there.
    struct Opening {
        let at: Map3DPoint, along: Map3DPoint, out: Map3DPoint, half: Float
    }

    /// `line` (a viaduct's track) without the stretches where the parapet
    /// on `side` (1 right, -1 left) of it would run through a platform of
    /// `openings`.
    static func cut(_ line: [Map3DPoint], side: Float, at openings: [Opening]) -> [[Map3DPoint]] {
        var runs = [line]
        for opening in openings {
            runs = runs.flatMap { run -> [[Map3DPoint]] in
                var kept: [[Map3DPoint]] = [], current: [Map3DPoint] = []
                func end() {
                    if current.count > 1 { kept.append(current) }
                    current = []
                }
                for (a, b) in zip(run, run.dropFirst()) {
                    let from = (a - opening.at).dot(opening.along), to = (b - opening.at).dot(opening.along)
                    let first = (-opening.half - from) / (to - from), last = (opening.half - from) / (to - from)
                    let low = max(0, min(first, last)), high = min(1, max(first, last)), middle = a + (b - a) * ((low + high) / 2)
                    let away = middle - opening.at, right = Map3DPoint(a.z - b.z, 0, b.x - a.x)
                    guard abs(to - from) > 0.001, low < high, abs(away.dot(opening.out)) < 2, abs(away.y) < 2,
                          right.dot(opening.out) * side > 0 else {
                        if current.isEmpty { current = [a] }
                        current.append(b)
                        continue
                    }
                    if low > 0 {
                        if current.isEmpty { current = [a] }
                        current.append(a + (b - a) * low)
                    }
                    end()
                    if high < 1 { current = [a + (b - a) * high, b] }
                }
                end()
                return kept
            }
        }
        return runs
    }

    /// The model's two platforms, near and far, the one on +Y first: no
    /// face crosses the middle. Kept, as every stop is built of them.
    private static let platforms: [[LandmarkMesh]] = [true, false].map { full in
        let whole = model(full: full)
        return [true, false].map { left in
            var half = LandmarkMesh(full: full)
            for at in stride(from: 0, to: whole.indices.count, by: 3) {
                let corners = whole.indices[at..<at + 3].map { whole.vertices[Int($0)] }
                guard (corners[0].y > 0) == left else { continue }
                half.indices += (0..<3).map { UInt32(half.vertices.count + $0) }
                half.vertices += corners
            }
            return half
        }
    }

    /// The platform on +Y (`left`) or -Y of the near (`full`) or far model.
    static func platform(full: Bool, left: Bool) -> LandmarkMesh { platforms[full ? 0 : 1][left ? 0 : 1] }

    /// Decision 2070: from the first of a platform's `points` to its last;
    /// `nil` for fewer than two, which tell no way along.
    static func along(_ points: [Map3DPoint]) -> Map3DPoint? {
        guard let first = points.first, let last = points.last, points.count >= 2 else { return nil }
        return last - first
    }

    /// Which way the trains stand at a platform running `along`, across
    /// from a tram's running `tramAlong` where they stand `tram` (forward
    /// or backward): the same way where the two run opposite ways, the
    /// other way otherwise; decision 2070: `[]` where either has no way
    /// along (``along(_:)``).
    static func stands(along: Map3DPoint?, across tramAlong: Map3DPoint?, tram: Map3DPlatformProps.Stands) -> Map3DPlatformProps.Stands {
        guard let along, let tramAlong else { return [] }
        return (tram == .forward) == (tramAlong.dot(along) < 0) ? .forward : .backward
    }
}

extension Map3DLightRailStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DLightRailStationMesh.encoded }
}

extension StationKitBuilder {
    /// Decision 1905: the kit's light-rail stop, its track side open: the
    /// game lays the tracks.
    mutating func lightRailStation(far: Bool = false) {
        mesh.append(Map3DLightRailStation.model(full: !far).placed(origin: .zero, ground: 0, rotation: 0), at: .zero, forward: Self.forward)
    }
}

extension Map3DScene.Builder {
    /// Decision 1905: which of `platforms` are a light rail's, by their
    /// place in it, at the stations whose recipe
    /// (``Map3DStationKit/recipe(for:at:layout:frame:)``) is the kit's
    /// light-rail stop, and which way the trains stand at each: those a
    /// tram calls at, and at a station of trams alone those no line's
    /// journey runs by (a ring's other way round, where the trains stand
    /// the other way).
    func lightRailPlatforms(of platforms: [RailwaySnapshot.Platform], kinds: [TrackEdgeID: Map3DTrackKind],
                            frame: RealWorldFrame?) -> [Int: Map3DPlatformProps.Stands] {
        guard let frame, kinds.values.contains(.embedded) else { return [:] }
        let doors = shared.screenDoors(of: world)
        var found: [Int: Map3DPlatformProps.Stands] = [:]
        for (id, all) in Dictionary(grouping: platforms.indices, by: { platforms[$0].platform.station }) {
            let trams = all.filter { kinds[platforms[$0].platform.edge] == .embedded }
            guard !trams.isEmpty, world.station(id: id)?.isDepot != true else { continue }
            // Its recipe, as ``addStations(_:)`` asks for it.
            let onGround = all.filter { platforms[$0].structure != .elevated && platforms[$0].structure != .bridge }, open = onGround.isEmpty ? all : onGround
            let paths = open.compactMap { Map3DStreetLife.Path(platforms[$0].points.map(point)) }
            guard let longest = paths.max(by: { $0.length < $1.length }) else { continue }
            let middle = longest.at(longest.length / 2).point
            let recipe = Map3DStationKit.recipe(
                for: id, at: (x: originX + Double(middle.x) * Self.metre, y: originY + Double(middle.z) * Self.metre),
                layout: onGround.isEmpty ? .elevated : .surface(platforms: open.count, longest: longest.length), frame: frame)
            guard recipe.profile == .lightRail else { continue }
            for index in trams { found[index] = doors.stands(edge: platforms[index].platform.edge) }
            guard all.allSatisfy({ kinds[platforms[$0].platform.edge] ?? .embedded == .embedded }) else { continue }
            func along(_ index: Int) -> Map3DPoint? { Map3DLightRailStation.along(platforms[index].points.map(point)) }
            for index in all where found[index] == nil {
                let across = trams.first { found[$0] == .forward || found[$0] == .backward }
                found[index] = across.map { tram in
                    Map3DLightRailStation.stands(along: along(index), across: along(tram), tram: found[tram] ?? [])
                } ?? []
            }
        }
        return found
    }

    /// Decision 1905: one of the light-rail stop's platforms beside `line`
    /// (its rails) on `side` (1 right, -1 left), its level part where the
    /// trains stand (`stands`), on the ground, on a base down to it, or on the
    /// viaduct's deck widened under it.
    mutating func addLightRailPlatform(_ platform: RailwaySnapshot.Platform, line: [Map3DPoint], side: Float, stands: Map3DPlatformProps.Stands) {
        typealias Stop = Map3DLightRailStation
        guard let path = Map3DStreetLife.Path(line) else { return }
        let id = platform.platform.station, edge = platform.platform.edge
        let along = path.length / 2 + Stop.shift(length: path.length, stands: stands)
        let at = path.at(along), face = Stop.trackEdge + Stop.standBack(track: path, at: along, side: side)
        state.platforms.guides.append(.init(station: id, edge: edge, line: line, offset: side * face))
        // The straight line it stands along, at the rails.
        func straight(_ half: Float) -> [Map3DPoint] {
            [-1, -0.5, 0, 0.5, 1].map { at.point + at.along * (half * $0) }
        }
        // Its people wait on its level part, those outside on the ground.
        let raised = platform.structure == .elevated || platform.structure == .bridge
        let low = Map3DPoint(0, Stop.top - Self.platformHeight, 0), offset = side * (face + Stop.platformDepth / 2)
        let level = straight(Stop.level / 2 - 1).map { $0 + low }
        addStationLife(line: level, offset: offset, width: Stop.platformDepth, station: id, outside: platform.structure == .surface)
        addPlatformLight(level, shifts: level.map { _ in offset }, halves: level.map { _ in Stop.platformDepth / 2 })

        // The base: on a viaduct its deck, on the ground a wall down to it
        // where the ground lies under the model's own foundations.
        let half = Stop.length / 2 + Stop.baseMargin, wide = Stop.depth + Stop.baseMargin - 0.05
        let base = straight(half), shift = side * (face + 0.05 + wide / 2)
        let shifts = base.map { _ in shift }, halves = base.map { _ in wide / 2 }
        let hung = base.map { $0 + Map3DPoint(0, Stop.baseTop - Self.platformHeight, 0) }, depth = Self.bedDrop + Stop.baseTop
        let drops = raised ? nil : platformDrops(along: hung, shifts: shifts, halves: halves, depth: depth)
        if raised {
            state.platforms.openings.append(.init(at: at.point, along: at.along, out: at.right * side, half: half))
            // A tram's track rides a metro's viaduct.
            addPlatformDeck(under: base, shifts: shifts, halves: halves, side: side, look: Map3DViaduct.metro.look(),
                            concrete: platform.structure == .bridge ? Map3DPalette.bridge : Map3DPalette.concrete, at: at.point)
        }
        let walled = drops.map { ($0.left + $0.right).contains { $0 > Stop.sink + Self.platformTuck } } == true
        if raised || walled {
            mesh(at: at.point) { mesh in
                mesh.addRibbon(along: hung, width: wide, offset: shift, lift: Self.platformHeight, depth: depth,
                               top: Map3DPalette.platform, side: Map3DPalette.platform, topPaint: Self.paving, sidePaint: Self.concrete, drops: drops)
                Self.addPlatformEnds(along: hung, shifts: shifts, halves: halves, depth: depth, drops: drops, into: &mesh)
            }
        }

        // The model's +Y is on the left of its +X, the scene's z south.
        let rotation = atan2(-at.along.z, at.along.x) * 180 / .pi
        let origin = at.point + at.right * (side * (face - Stop.edge)), key = key(of: at.point)
        for full in [true, false] where !full || !isCoarse(key) {
            var model = Stop.platform(full: full, left: side < 0)
                .placed(origin: Map3DPoint(origin.x, 0, origin.z), ground: at.point.y, rotation: rotation)
            Map3DLook.restyle(&model, keeping: keptColours, strength: Map3DStationKit.houseLook)
            if full {
                ownColourNear[key, default: Map3DMesh()].append(model)
            } else {
                ownColourFar[key, default: Map3DMesh()].append(model)
            }
        }
        // As laid: along its own track, bent where that is, and as deep as
        // the back of the model wherever the track bends away from it.
        let beside = stride(from: -half, through: half, by: half / 10).map { path.at(min(max(along + $0, 0), path.length)).point + low }
        let kept = Stop.kept + Stop.standBack(track: path, at: along, side: -side)
        // The base's walls as drawn, from this line's top down to their
        // feet, which run straight between the base's points.
        func walls(_ drops: [Float]) -> [Float] {
            beside.indices.map { index in
                let at = Float(index) / Float(beside.count - 1) * Float(hung.count - 1), from = min(Int(at), hung.count - 2)
                let feet = [from, from + 1].map { hung[$0].y - drops[$0] }
                return beside[index].y - (feet[0] + (feet[1] - feet[0]) * (at - Float(from)))
            }
        }
        state.platforms.laidPlatforms.append(LaidPlatform(
            station: id, line: beside, offset: side * (face + kept / 2), width: kept, structure: platform.structure, edge: edge, tramStop: true,
            drops: walled ? drops.map { (left: walls($0.left), right: walls($0.right)) } : nil))
    }
}
