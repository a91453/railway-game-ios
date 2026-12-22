import Foundation
import GameCore
import Map3DMeshData

// Decision 1820: a modern depot's stabling shed, two or four tracks wide,
// standing over the real stabling tracks of three Taiwan metro depots
// (``RealDepotKitSite``) in place of the depot yard kit's shed beside them.
// The trains stand inside it: both its ends are open, its doors 6.6 m high.

/// The depot kit's two sheds: their size, their colours and their models.
enum Map3DRealDepotKit {
    enum Shed: String, CaseIterable, Sendable {
        case twoTrack = "depot-shed-2track"
        case fourTrack = "depot-shed-4track"

        var tracks: Int { self == .twoTrack ? 2 : 4 }
        /// Over all, metres.
        var length: Float { self == .twoTrack ? 48.6 : 60.7 }
        var width: Float { self == .twoTrack ? 14.36 : 26.4 }
        /// From its floor to its ridge, and to the lowest thing over a track.
        var height: Float { self == .twoTrack ? 9.62 : 10.6 }
        var doorClear: Float { self == .twoTrack ? 6.58 : 6.6 }
        /// Its tracks' middles, metres to the left of its own.
        var slots: [Float] { (0..<tracks).map { (Float($0) - Float(tracks - 1) / 2) * Map3DRealDepotKit.slot } }
    }

    /// Track to track inside it.
    static let slot: Float = 5.2
    /// Its nearest part to a slot's middle: a door's pier, 2.25 m.
    static let nearestPart: Float = 2.25
    /// What a train keeps clear of a wall: half the widest car (3.38 m)
    /// and 0.15 m.
    static let carClear: Float = 1.84
    /// How far a track may stand off its slot.
    static let stray: Float = nearestPart - carClear
    /// The rails' top over its floor. The ballast's top is 0.35 m under the
    /// rails (``Map3DDepotParts/trackAlignedOriginY(railTop:bedDrop:)``);
    /// the floor lies 6 cm lower, or the two would flicker.
    static let railTop: Float = Map3DScene.Builder.bedDrop + 0.06
    /// How deep its floor slab goes.
    static let slab: Float = 0.25
    /// How much the rails inside may differ in height.
    static let level: Float = 0.15

    /// The mesh's slots, in the order given to
    /// `tools/train-models/glb_to_swift.py`: concrete, dark steel, light
    /// steel (the walls, each depot's own cladding), yellow, lamps, glass,
    /// and the roof, whose colour no other slot has.
    static func palette(cladding: UInt32) -> [UInt32] {
        [Map3DPalette.concrete, Map3DPalette.steel, cladding, Map3DPalette.platformEdge, Map3DPalette.shopLight,
         Map3DPalette.shadedGlass, Map3DPalette.hallRoofs[2]]
    }
    static let lampSlot = 4
    static let roofSlot = 6

    /// `shed`'s walls and all inside, and its roof apart; both are drawn
    /// on the map, solid.
    static func model(_ shed: Shed, cladding: UInt32) -> Map3DKitRoofSplit? {
        let colours = palette(cladding: cladding)
        guard let text = Map3DMeshData.Map3DRealDepotKitMesh.encoded[shed.rawValue],
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let whole = Map3DRedCommuter.decodedMesh([UInt8](data), named: shed.rawValue, palette: colours, lamps: [lampSlot]) else { return nil }
        return Map3DKitRoofSplit(whole, roofSlot: roofSlot, palette: colours)
    }

    /// Far off, a box to halfway up its roof, the roof's colour on top.
    static func far(_ shed: Shed, cladding: UInt32) -> Map3DMesh {
        var mesh = Map3DMesh()
        mesh.addBox(base: .zero, forward: Map3DPoint(1, 0, 0), length: shed.length, width: shed.width, height: shed.height - 0.6,
                    top: palette(cladding: cladding)[roofSlot], side: cladding)
        return mesh
    }

    /// Whether `shed` is high enough for a depot of `system`, its lowest
    /// rail ``railTop`` over the floor and the highest ``level`` more.
    static func fits(_ shed: Shed, _ system: Map3DDepotYardKit.System) -> Bool {
        shed.doorClear - railTop - level >= system.clearHeight
    }

    /// A shed stood in the scene: the middle of its floor and the level way
    /// it lies.
    struct Place: Sendable {
        let shed: Shed
        let origin: Map3DPoint
        let forward: Map3DPoint

        var left: Map3DPoint { Map3DPoint.up.cross(forward) }
        var corners: [Map3DPoint] { Map3DMesh.footprint(centre: origin, forward: forward, length: shed.length, width: shed.width) }

        /// `point` along it, to its left and over its floor.
        func local(_ point: Map3DPoint) -> Map3DPoint {
            let d = point - origin
            return Map3DPoint(d.dot(forward), d.dot(left), d.y)
        }
    }

    /// `shed` with its middle over `middle`, its floor under the rails of
    /// `tracks` (each a line of the rails' top): `nil` unless, every metre
    /// of its length, one track runs within ``stray`` of each slot, all as
    /// good as level, and every other keeps `clearance` from its outside.
    static func place(_ shed: Shed, over middle: Map3DPoint, forward: Map3DPoint, tracks: [[Map3DPoint]], clearance: Float) -> Place? {
        let flat = Place(shed: shed, origin: Map3DPoint(middle.x, 0, middle.z), forward: forward)
        let half = shed.length / 2, steps = Int(shed.length.rounded(.up))
        // Which slots' metres have a track, and the rails' heights there.
        var held = Array(repeating: Set<Int>(), count: shed.tracks)
        var low = Float.infinity, high = -Float.infinity
        var others: [Map3DPoint] = []
        for line in tracks {
            for (a, b) in zip(line, line.dropFirst()) {
                let p = flat.local(a), q = flat.local(b)
                let reachX = half + clearance, reachY = shed.width / 2 + clearance
                guard max(p.x, q.x) >= -reachX, min(p.x, q.x) <= reachX, max(p.y, q.y) >= -reachY, min(p.y, q.y) <= reachY else { continue }
                // At each of its metres the piece runs over, and every
                // metre of the piece.
                if p.x != q.x {
                    for step in 0...steps {
                        let x = -half + shed.length * Float(step) / Float(steps)
                        guard x >= min(p.x, q.x), x <= max(p.x, q.x) else { continue }
                        let at = p + (q - p) * ((x - p.x) / (q.x - p.x))
                        if let slot = shed.slots.firstIndex(where: { abs(at.y - $0) <= stray }) {
                            held[slot].insert(step)
                            low = min(low, at.z)
                            high = max(high, at.z)
                        }
                    }
                }
                let count = max(1, Int((q - p).length.rounded(.up)))
                for step in 0...count { others.append(p + (q - p) * (Float(step) / Float(count))) }
            }
        }
        guard held.allSatisfy({ $0.count == steps + 1 }), high - low <= level else { return nil }
        for p in others where p.z > low - 4 && p.z < low + shed.height + 4 {
            let out = (x: max(0, abs(p.x) - half), y: max(0, abs(p.y) - shed.width / 2))
            guard hypotf(out.x, out.y) < clearance else { continue }
            // Its own tracks, inside it and running on out of its doors.
            guard shed.slots.contains(where: { abs(p.y - $0) <= stray + (out.x > 0 ? clearance : 0) }) else { return nil }
        }
        let floor = Map3DDepotParts.trackAlignedOriginY(railTop: low, bedDrop: railTop)
        return Place(shed: shed, origin: Map3DPoint(middle.x, floor, middle.z), forward: forward)
    }
}

// MARK: - Building

extension Map3DScene.Builder {
    /// Where the kit's sheds stand at the depot `id`: those of the real
    /// depot it is laid as, where the player's own track runs through them
    /// as the real one does. None where it does not (the depot laid as a
    /// yard of the game's own, or changed since), nor where they are too
    /// low for its trains. Read from the whole network, not the scene's
    /// blocks, so each block has the same.
    func realDepotKitPlaces(_ id: StationID, system: Map3DDepotYardKit.System) -> [Map3DRealDepotKit.Place] {
        guard let frame = RealWorldFrame(world: world), let station = world.station(id: id) else { return [] }
        func ground(_ station: Station) -> Map3DPoint { point(x: Double(station.location.x), y: Double(station.location.y), height: 0) }
        let depot = ground(station)
        func scene(_ latitude: Double, _ longitude: Double) -> Map3DPoint {
            let at = frame.worldPosition(latitude: latitude, longitude: longitude)
            return point(x: at.x, y: at.y, height: 0)
        }
        func away(_ a: Map3DPoint, _ b: Map3DPoint) -> Float { hypotf(a.x - b.x, a.z - b.z) }
        guard let site = RealDepotKitSite.all.first(where: { site in
            site.placements.contains { away(scene($0.latitude, $0.longitude), depot) < Self.realDepotReach }
        }) else { return [] }
        let middles = site.placements.map { scene($0.latitude, $0.longitude) }
        // Of two depots there, the nearer's.
        let near = world.stations.filter(\.isDepot).min { away(ground($0), middles[0]) < away(ground($1), middles[0]) }
        guard near?.id == id else { return [] }
        let tracks = world.network.edges.compactMap { edge -> [Map3DPoint]? in
            guard let from = world.network.node(edge.from)?.position, let to = world.network.node(edge.to)?.position,
                  let points = TrackGeometry(from: from, to: to, curve: edge.curve, profile: edge.profile)?.points.map({ point($0) + Self.lifted }),
                  zip(points, points.dropFirst()).contains(where: { a, b in
                      let length = away(a, b)
                      return middles.contains { away(a, $0) < length + 50 }
                  }) else { return nil }
            return points
        }
        return zip(site.placements, middles).compactMap { placement, middle in
            guard Map3DRealDepotKit.fits(placement.shed, system) else { return nil }
            let bearing = Float(placement.bearing) * .pi / 180
            return Map3DRealDepotKit.place(placement.shed, over: middle, forward: Map3DPoint(sinf(bearing), 0, -cosf(bearing)), tracks: tracks,
                                           clearance: Float(placement.clearance))
        }
    }

    /// How far a depot's station may be from its real sheds.
    static let realDepotReach: Float = 1_500

    /// Decision 1820: the kit's sheds over the stabling tracks of the
    /// depot `id` (``realDepotKitPlaces(_:system:)``), each on a concrete
    /// base down to the ground: close up its walls and roof with its
    /// shadow, far off a box. The cells they stand on; `nil` when there
    /// are none, and the depot keeps the yard kit's shed.
    mutating func addRealDepotKit(_ id: StationID, system: Map3DDepotYardKit.System) -> Set<Map3DScene.ChunkKey>? {
        let places = realDepotKitPlaces(id, system: system)
        guard !places.isEmpty else { return nil }
        let cladding = Map3DDepotFacilities.cladding(for: id), saved = target
        defer { target = saved }
        clearCanopies(of: id, under: places)
        var used = Set<Map3DScene.ChunkKey>()
        for place in places {
            let shed = place.shed, foot = place.origin, corners = place.corners
            guard let model = Map3DRealDepotKit.model(shed, cladding: cladding) else { return nil }
            let under = foot.y - Map3DRealDepotKit.slab
            let low = Map3DDepotFacilities.samples(corners).map { drawnGround(x: $0.x, z: $0.z) }.min() ?? under
            let base = Map3DDepotFacilities.baseFoot(floor: under, low: low)
            for (level, far) in [(Target.near, false), (.far, true)] {
                target = level
                mesh(at: foot) { mesh in
                    if far {
                        mesh.append(Map3DRealDepotKit.far(shed, cladding: cladding), at: foot, forward: place.forward)
                    } else {
                        for part in [model.shell, model.roof] { Map3DStationFootbridge.add(part, to: &mesh, at: foot, forward: place.forward) }
                    }
                    if let base {
                        mesh.addBox(base: Map3DPoint(foot.x, base, foot.z), forward: place.forward, length: shed.length, width: shed.width,
                                    height: under - base, top: Map3DPalette.concrete, side: Map3DPalette.concrete, capped: false)
                    }
                }
                if !far { addShadow(centre: foot, forward: place.forward, length: shed.length, width: shed.width, spread: 3, darkness: 0.3) }
            }
            state.stations.houseFootprints.append(corners)
            if state.stations.depotSheds[id] == nil { state.stations.depotSheds[id] = (corners, base ?? under) }
            used.formUnion(cells(under: corners))
        }
        return used
    }

    /// The platforms' canopies of the depot `id` that reach into a shed of
    /// `places`, whole: its roof is theirs, and they would stand through
    /// its walls. They are drawn before the depots
    /// (``addStations(_:frame:shops:)``), so their triangles are made
    /// nothing in place: the meshes keep their counts, which others hold.
    private mutating func clearCanopies(of id: StationID, under places: [Map3DRealDepotKit.Place]) {
        let share = Map3DStationKit.canopyShare(world.station(id: id)?.expansion)
        for platform in state.platforms.laidPlatforms where platform.station == id {
            guard let path = Map3DStreetLife.Path(Self.middle(of: platform.line, share: share)) else { continue }
            let half = min(platform.width + 0.3, 7) / 2, middle = path.at(path.length / 2).point
            let line = stride(from: Float(0), through: path.length, by: 1).map { path.at($0) }
            guard line.contains(where: { at in
                places.contains { place in
                    let p = place.local(at.point + at.right * platform.offset)
                    return abs(p.x) < place.shed.length / 2 + 0.5 && abs(p.y) < place.shed.width / 2 + half
                }
            }) else { continue }
            func isCanopy(_ p: Map3DPoint) -> Bool {
                let over = p.y - middle.y
                guard over > Self.platformHeight - 0.05, over < Self.canopyHeight + 1.5,
                      hypotf(p.x - middle.x, p.z - middle.z) < path.length / 2 + half + 2 else { return false }
                return line.contains { at in
                    let d = p - at.point
                    return abs(d.dot(at.along)) < 1 && abs(d.dot(at.right) - platform.offset) < half + 0.1
                }
            }
            let key = key(of: middle)
            nearMeshes[key]?.flatten(where: isCanopy)
            farMeshes[key]?.flatten(where: isCanopy)
        }
    }
}

private extension Map3DMesh {
    /// Each triangle whose three corners are all `gone` made nothing, its
    /// place kept.
    mutating func flatten(where gone: (Map3DPoint) -> Bool) {
        let out = vertices.map { gone($0.position) }
        guard out.contains(true) else { return }
        var kept = indices
        for start in stride(from: 0, to: kept.count - 2, by: 3) where (start..<start + 3).allSatisfy({ out[Int(kept[$0])] }) {
            kept[start + 1] = kept[start]
            kept[start + 2] = kept[start]
        }
        reorder(indices: kept, boxes: boxes)
    }
}
