import Foundation
import GameCore
import Map3DMeshData

// Decision 1891: a raised concourse (its hall on the upper floor, shops
// under it) beside a big Taiwan station expanded to a hall, and a 40 m
// covered bridge from it over the road or the track beside it to a second
// one across. The concourse's own ground floor has columns and shops, so it
// stands on no track or road; only the bridge's middle 30 m goes over them.

/// The hub kit's two pieces: their sizes, their colours and their models.
enum Map3DStationHubKit {
    enum Piece: String, CaseIterable, Sendable {
        case concourse = "station-elevated-concourse-65m"
        case skybridge = "skybridge-corridor-40m-65m"

        /// Over all, metres, its origin in the middle on the ground.
        var length: Float { self == .concourse ? 36.1 : 40 }
        var width: Float { self == .concourse ? 18.1 : 5.08 }
        var height: Float { self == .concourse ? 11.05 : 11.01 }
    }

    /// The underside of both pieces' upper floor over their foot.
    static let underside: Float = 6.55
    /// How far both pieces' feet go down under their origin.
    static let footing: Float = 0.25
    /// From a concourse's middle to that of a bridge at its end: the floors,
    /// the walls and the lintels meet 18 m from the concourse's middle.
    static let spacing: Float = 38
    /// The bridge's clear span: nothing of it stands within 15 m of its
    /// middle under its floor.
    static let clearSpan: Float = 30
    /// The ground each of the bridge's two piers takes: its middle along
    /// the bridge, its length along it and its width across.
    static let pier: (out: Float, length: Float, width: Float) = (16.6, 1.1, 4.16)

    /// What stays clear of the track out of tunnels, metres.
    static let trackClearance: Float = 4
    /// And of track raised over ``raisedTrack`` (its deck, parapets and
    /// roof reach out over the ground beside it).
    static let raisedTrackClearance: Float = 8
    static let raisedTrack: Float = 3
    /// And of the real building an exterior study draws (decision 625).
    static let studyClearance: Float = 10
    /// And of an underground station's exit.
    static let exitClearance: Float = 2
    /// The bridge's underside over the rails (``Map3DStationFootbridge``'s
    /// own 6.5 m) and over a road.
    static let overRails: Float = 6.5
    static let overRoad: Float = 4.6
    /// The most a concourse's foot may be raised over the ground, for the
    /// bridge to clear the rails (drawn ``Map3DScene/railLift`` over the
    /// ground), and the most the ground under it may fall away.
    static let mostRaised: Float = 1
    static let mostFall: Float = 2
    /// Between a station's building and its concourse.
    static let gap: Float = 0.5
    /// The most triangles a scene's hubs may have close up.
    static let triangles = 12_000

    /// The mesh's slots, in the order given to
    /// `tools/train-models/glb_to_swift.py`. The roof's colour is no other
    /// slot's, so the roof can be told apart (``Map3DKitRoofSplit``).
    static let palette: [UInt32] = [
        Map3DPalette.concrete, Map3DPalette.paved, Map3DPalette.tymetroHardware, Map3DPalette.tymetroDark, Map3DPalette.canopy,
        Map3DPalette.paneSky, Map3DPalette.timber, Map3DPalette.crown, Map3DPalette.tunnelLamp, Map3DPalette.steel, Map3DPalette.hallRoofs[2],
    ]
    /// The shop fronts, lit after dark.
    static let shopSlot = 8
    static let roofSlot = 10

    /// `piece`'s walls and all inside, and its roof apart; both are drawn
    /// on the map, solid.
    static func model(_ piece: Piece, far: Bool = false) -> Map3DKitRoofSplit? { models[piece.rawValue + (far ? "-far" : "")] }

    private static let models: [String: Map3DKitRoofSplit] = Map3DMeshData.Map3DStationHubKitMesh.encoded.reduce(into: [:]) { models, entry in
        guard let data = Data(base64Encoded: entry.value, options: .ignoreUnknownCharacters),
              let whole = Map3DRedCommuter.decodedMesh([UInt8](data), named: entry.key, palette: palette, lamps: [shopSlot]) else { return }
        models[entry.key] = Map3DKitRoofSplit(whole, roofSlot: roofSlot, palette: palette)
    }

    static func triangleCount(_ piece: Piece) -> Int {
        model(piece).map { ($0.shell.vertices.count + $0.roof.vertices.count) / 3 } ?? 0
    }

    /// The ground `piece` takes with its middle on `centre`, its length
    /// along `along`.
    static func outline(_ piece: Piece, centre: Map3DPoint, along: Map3DPoint) -> [Map3DPoint] {
        Map3DMesh.footprint(centre: centre, forward: along, length: piece.length, width: piece.width)
    }

    /// The ground the piers of a bridge there take.
    static func piers(centre: Map3DPoint, along: Map3DPoint) -> [[Map3DPoint]] {
        [-pier.out, pier.out].map { Map3DMesh.footprint(centre: centre + along * $0, forward: along, length: pier.length, width: pier.width) }
    }

    /// What of a bridge there lies over its clear span.
    static func span(centre: Map3DPoint, along: Map3DPoint) -> [Map3DPoint] {
        Map3DMesh.footprint(centre: centre, forward: along, length: clearSpan, width: Piece.skybridge.width)
    }

    /// Across the ground, how far the piece `a`–`b` of a line passes from
    /// the outline `ring`: 0 where it reaches it.
    static func distance(of ring: [Map3DPoint], from a: Map3DPoint, _ b: Map3DPoint) -> Float {
        typealias Builder = Map3DScene.Builder
        if Builder.inside(a, [ring]) || Builder.inside(b, [ring]) { return 0 }
        var least = Float.infinity
        for (i, c) in ring.enumerated() {
            let d = ring[(i + 1) % ring.count]
            if StationOutline.cross(a, b, c, d) { return 0 }
            least = min(least, Builder.distance(c, a, b), Builder.distance(a, c, d), Builder.distance(b, c, d))
        }
        return least
    }

    /// And how far apart the outlines `ring` and `other` are.
    static func distance(of ring: [Map3DPoint], to other: [Map3DPoint]) -> Float {
        if let corner = ring.first, Map3DScene.Builder.inside(corner, [other]) { return 0 }
        return other.indices.map { distance(of: ring, from: other[$0], other[($0 + 1) % other.count]) }.min() ?? .infinity
    }

    /// A station's building a hub may stand beside: its middle, the way its
    /// front faces, its depth and its width; and the ground of the real
    /// buildings when an exterior study draws them, its width then with
    /// the expansion's wings either side.
    struct House: Sendable {
        let centre: Map3DPoint
        let forward: Map3DPoint
        let depth: Float
        let wide: Float
        var studied: [[Map3DPoint]] = []
    }

    /// Where a station's hub stands, every piece's length along `along`,
    /// their feet at one height `floor` and the lowest ground under them at
    /// `low`: one concourse, or two with the bridge between them.
    struct Place: Sendable {
        let along: Map3DPoint
        let concourses: [Map3DPoint]
        let bridge: Map3DPoint?
        let floor: Float
        let low: Float

        var pieces: [(piece: Piece, centre: Map3DPoint)] {
            concourses.map { (.concourse, $0) } + (bridge.map { [(.skybridge, $0)] } ?? [])
        }
        var outlines: [[Map3DPoint]] { pieces.map { Map3DStationHubKit.outline($0.piece, centre: $0.centre, along: along) } }
        var triangles: Int { pieces.reduce(0) { $0 + Map3DStationHubKit.triangleCount($1.piece) } }
    }
}

// MARK: - Which stations

extension Map3DScene.Builder {
    /// The buildings a hub may stand beside: those of Taiwan's big
    /// stations (``isBig(_:)``) expanded to a hall, the station kit's,
    /// their platforms on the ground or under it, and the real ones their
    /// exterior studies draw (decision 625), each once; at no landmark,
    /// metro shell or building over the tracks. Decision 2388: nor at a
    /// station with a model of its own (``hasOwnBuilding(_:_:)``), whose
    /// real forecourt has no such bridge.
    mutating func hubHouses(_ snapshot: RailwaySnapshot) -> [Map3DStationHubKit.House] {
        guard look.buildings == .taiwan, let frame = RealWorldFrame(world: world),
              world.stations.contains(where: { $0.expansion == .hall && !$0.isDepot }) else { return [] }
        // Each big station's middle, as ``addStations(_:frame:shops:drawnElsewhere:)``
        // finds it, for the building it has.
        var laid: [StationID: [LaidPlatform]] = [:], under: [StationID: [[Map3DPoint]]] = [:]
        for platform in state.platforms.laidPlatforms { laid[platform.station, default: []].append(platform) }
        for platform in state.underground.undergroundStations.platforms { under[platform.station, default: []].append(platform.line) }
        var owners: [(point: Map3DPoint, along: Map3DPoint, takes: Bool)] = [], studies: [Map3DExteriorStudy] = [], dedicated: [Map3DExteriorStudy] = []
        for id in Set(laid.keys).union(under.keys).sorted() {
            guard let game = world.station(id: id), !game.isDepot else { continue }
            let all = laid[id] ?? [], onGround = all.filter { $0.structure != .elevated && $0.structure != .bridge }
            let open = onGround.isEmpty ? all : onGround, lines = open.isEmpty ? under[id] ?? [] : open.map(\.line)
            guard let longest = lines.compactMap(Map3DStreetLife.Path.init).max(by: { $0.length < $1.length }) else { continue }
            let middle = longest.at(longest.length / 2), raised = !all.isEmpty && onGround.isEmpty
            let layout: Map3DStationKit.Layout = open.isEmpty ? .underground : raised ? .elevated
                : .surface(platforms: open.count, longest: longest.length)
            let at = (x: originX + Double(middle.point.x) * Self.metre, y: originY + Double(middle.point.z) * Self.metre)
            let station = Map3DStationKit.recipe(for: id, at: at, layout: layout, frame: frame)
            guard Self.isBig(station) else { continue }
            if hasOwnBuilding(id, station) {
                if let study = Map3DExteriorStudy.study(for: station.profile) { dedicated.append(study) }
                owners.append((middle.point, middle.along, false))
            } else if state.stations.studiedStations.contains(id) {
                if game.expansion == .hall, let study = Map3DExteriorStudy.study(for: station.profile), !studies.contains(study) { studies.append(study) }
            } else {
                // Taipei's and Kaohsiung's are landmarks (decision 370):
                // none, where the track keeps their landmark out too.
                let landmark = station.profile == .taipei || station.profile == .kaohsiung
                owners.append((middle.point, middle.along, game.expansion == .hall && !raised && !landmark))
            }
        }
        var houses = state.stations.bigStations.compactMap { big -> Map3DStationHubKit.House? in
            // A building stands square to its own station's platforms.
            let owner = owners.filter { abs($0.along.dot(big.forward)) < 0.02 }
                .min { ($0.point - big.centre).length < ($1.point - big.centre).length }
            guard owner?.takes == true, let front = state.stations.stationFronts.first(where: { $0.centre == big.centre }) else { return nil }
            return Map3DStationHubKit.House(centre: big.centre, forward: big.forward, depth: big.depth, wide: front.wide)
        }
        for study in studies where !dedicated.contains(study) {
            if let house = hubHouse(of: study, snapshot: snapshot, frame: frame) { houses.append(house) }
        }
        return houses
    }

    /// Decision 2388: whether station `id` is drawn as a model of its own,
    /// a studio station's or a landmark's over its platforms.
    func hasOwnBuilding(_ id: StationID, _ station: Map3DStationKit.Station) -> Bool {
        state.stations.underStationLandmarks.contains(id) || Map3DStudioStation(rawValue: station.id) != nil
    }

    /// The real building `study` draws, as a hub stands beside it: its
    /// largest outline, its front away from the track, its width with the
    /// wings ``addExpansionWings(_:beside:frame:snapshot:)`` puts at its
    /// ends. Asked of the whole network, not of what this scene drew, so
    /// a block of chunks without the study's origin agrees.
    private mutating func hubHouse(of study: Map3DExteriorStudy, snapshot: RailwaySnapshot, frame: RealWorldFrame) -> Map3DStationHubKit.House? {
        let (_, outlines, _, room) = exteriorPlace(study, snapshot: snapshot, frame: frame)
        let rectangles = outlines.map(Map3DStationExterior.rectangle(round:)).filter { $0.count == 4 }
        guard let largest = rectangles.max(by: { a, b in
            (a[1] - a[0]).length * (a[2] - a[1]).length < (b[1] - b[0]).length * (b[2] - b[1]).length
        }) else { return nil }
        var long = largest[1] - largest[0], short = largest[2] - largest[1]
        if long.length < short.length { swap(&long, &short) }
        let centre = largest.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * 0.25
        guard var forward = Map3DPoint(short.x, 0, short.z).normalized else { return nil }
        let nearest = room.stretches.min { ($0.a + $0.b - centre * 2).length < ($1.a + $1.b - centre * 2).length }
        if let nearest, ((nearest.a + nearest.b) * 0.5 - centre).dot(forward) > 0 { forward = forward * -1 }
        let wing = max(long.length * 0.35, Map3DStationHubKit.studyClearance)
        return Map3DStationHubKit.House(centre: centre, forward: forward, depth: short.length, wide: long.length + 2 * wing, studied: rectangles)
    }

    // MARK: Where

    /// The track a hub keeps clear of: the player's and the real lines',
    /// out of tunnels.
    private var hubTracks: [[Map3DPoint]] {
        state.track.trackLines.compactMap { $0.kind == .tunnel ? nil : $0.points } + state.realTrains.realTrackLines
    }

    /// Whether the ground `ring` is clear for a part of a hub that stands
    /// on it: of the track, the platforms, the roads, the underground
    /// stations' exits, what the player built and the other buildings.
    func isHubGroundClear(_ ring: [Map3DPoint]) -> Bool {
        typealias Kit = Map3DStationHubKit
        guard isClearOfRoads(ring), isHubAirClear(ring) else { return false }
        for line in hubTracks {
            for (a, b) in zip(line, line.dropFirst()) {
                let raised = max(a.y, b.y) - (ring.first?.y ?? 0) > Kit.raisedTrack
                if Kit.distance(of: ring, from: a, b) < (raised ? Kit.raisedTrackClearance : Kit.trackClearance) { return false }
            }
        }
        return true
    }

    /// Whether nothing a bridge cannot go over stands on the ground `ring`:
    /// all of ``isHubGroundClear(_:)``'s but the track and the roads.
    private func isHubAirClear(_ ring: [Map3DPoint]) -> Bool {
        typealias Kit = Map3DStationHubKit
        for platform in state.platforms.laidPlatforms where platform.structure != .tunnel {
            let reach = abs(platform.offset) + platform.width / 2 + 1
            for (a, b) in zip(platform.line, platform.line.dropFirst()) where Kit.distance(of: ring, from: a, b) < reach { return false }
        }
        let pavilion = Map3DOldUndergroundStation.entrancePavilionBounds
        for exit in state.underground.exits.values.joined() {
            guard let along = Map3DPoint(exit.forward.x, 0, exit.forward.z).normalized else { continue }
            let left = Map3DPoint.up.cross(along)
            let corners = [(pavilion.minX, pavilion.minY), (pavilion.maxX, pavilion.minY), (pavilion.maxX, pavilion.maxY), (pavilion.minX, pavilion.maxY)]
                .map { exit.point + along * $0.0 + left * $0.1 }
            if Kit.distance(of: ring, to: corners) < Kit.exitClearance { return false }
        }
        return !onPlacedGround(ring) && !state.stations.houseFootprints.contains { StationOutline($0, margin: 0).overlaps(ring) }
    }

    /// Whether a bridge with its middle on `centre` goes over a road or the
    /// track, all of it within its clear span, and the least its foot may
    /// be at to clear them; `nil` when there is nothing to cross or it
    /// cannot: a road on a deck, or raised track, comes up to its floor.
    private mutating func hubCrossing(centre: Map3DPoint, along: Map3DPoint) -> Float? {
        typealias Kit = Map3DStationHubKit
        let whole = Kit.outline(.skybridge, centre: centre, along: along), span = Kit.span(centre: centre, along: along)
        guard isHubAirClear(whole), Kit.piers(centre: centre, along: along).allSatisfy(isHubGroundClear) else { return nil }
        var foot: Float?
        func over(_ height: Float) { foot = max(foot ?? -.infinity, height - Kit.underside) }
        for line in hubTracks {
            for (a, b) in zip(line, line.dropFirst()) where Kit.distance(of: span, from: a, b) == 0 { over(max(a.y, b.y) + Kit.overRails) }
        }
        for (index, road) in state.baseMap.roadLines.enumerated()
        where zip(road.points, road.points.dropFirst()).contains(where: { Kit.distance(of: span, from: $0, $1) == 0 }) {
            if state.baseMap.roadDecks.indices.contains(index), state.baseMap.roadDecks[index] { return nil }
            for p in Map3DDepotFacilities.samples(span) { over(drawnGround(x: p.x, z: p.z) + Kit.overRoad) }
        }
        return foot
    }

    /// The foot of a hub's pieces on the ground `rings`, at least at
    /// `least`: on the highest ground under them, and the lowest; `nil`
    /// where that falls away too far or the foot would stand too high.
    private mutating func hubFoot(_ rings: [[Map3DPoint]], least: Float?) -> (floor: Float, low: Float)? {
        let heights = rings.flatMap { Map3DDepotFacilities.samples($0) }.map { drawnGround(x: $0.x, z: $0.z) }
        guard let high = heights.max(), let low = heights.min(), high - low <= Map3DStationHubKit.mostFall else { return nil }
        let floor = max(high, least ?? high)
        return floor - high <= Map3DStationHubKit.mostRaised ? (floor, low) : nil
    }

    /// Where the hub of `house` stands: a concourse beside the building,
    /// its long side along the platforms and its back in line with the
    /// building's, or as little farther out as clears the track; with a
    /// bridge from its far end to a second concourse where there is a road
    /// or track to cross and the ground beyond it is clear, on either side
    /// of the building; else the concourse alone, on the first side it
    /// fits. On no 64 m cell in `cleared` but the real building's own,
    /// which nothing else stands on, and
    /// ``Map3DStationHubKit/studyClearance`` from that.
    mutating func hubPlace(beside house: Map3DStationHubKit.House, clearOf cleared: Set<Map3DScene.ChunkKey>) -> Map3DStationHubKit.Place? {
        typealias Kit = Map3DStationHubKit
        let right = house.forward.cross(.up), back = house.centre - house.forward * (house.depth / 2)
        let taken = house.studied.reduce(cleared) { $0.subtracting(cells(under: $1)) }
        func stands(_ piece: Kit.Piece, _ centre: Map3DPoint, _ along: Map3DPoint) -> Bool {
            let ring = Kit.outline(piece, centre: centre, along: along)
            return taken.isDisjoint(with: cells(under: ring)) && house.studied.allSatisfy { Kit.distance(of: ring, to: $0) >= Kit.studyClearance }
        }
        var alone: Kit.Place?
        for out in stride(from: Float(0), through: max(house.depth - Kit.Piece.concourse.width, 4), by: 1) {
            for side: Float in [1, -1] {
                let along = right * side
                let near = back + house.forward * (out + Kit.Piece.concourse.width / 2)
                    + along * (house.wide / 2 + Kit.gap + Kit.Piece.concourse.length / 2)
                let ring = Kit.outline(.concourse, centre: near, along: along)
                guard stands(.concourse, near, along), isHubGroundClear(ring), let foot = hubFoot([ring], least: nil) else { continue }
                if alone == nil { alone = Kit.Place(along: along, concourses: [near], bridge: nil, floor: foot.floor, low: foot.low) }
                let bridge = near + along * Kit.spacing, across = bridge + along * Kit.spacing
                let other = Kit.outline(.concourse, centre: across, along: along)
                guard stands(.skybridge, bridge, along), stands(.concourse, across, along), isHubGroundClear(other),
                      let least = hubCrossing(centre: bridge, along: along),
                      let both = hubFoot([ring, other] + Kit.piers(centre: bridge, along: along), least: least) else { continue }
                return Kit.Place(along: along, concourses: [near, across], bridge: bridge, floor: both.floor, low: both.low)
            }
        }
        return alone
    }

    // MARK: - Building

    /// Decision 1891: the hub kit beside each of ``hubHouses(_:)``, within
    /// ``Map3DStationHubKit/triangles``: close up its walls and roofs with
    /// their shadow, far off its far models, on a base where the ground
    /// falls away under it. Returns the 64 m cells they stand on, which
    /// keep no city lot.
    mutating func addStationHubKit(_ snapshot: RailwaySnapshot, clearOf cleared: Set<Map3DScene.ChunkKey>) -> Set<Map3DScene.ChunkKey> {
        addStationHubs(beside: hubHouses(snapshot), clearOf: cleared)
    }

    mutating func addStationHubs(beside houses: [Map3DStationHubKit.House], clearOf cleared: Set<Map3DScene.ChunkKey>) -> Set<Map3DScene.ChunkKey> {
        var taken = Set<Map3DScene.ChunkKey>(), triangles = 0
        for house in houses {
            guard let place = hubPlace(beside: house, clearOf: cleared), triangles + place.triangles <= Map3DStationHubKit.triangles else { continue }
            triangles += place.triangles
            addStationHub(place)
            for outline in place.outlines {
                state.stations.houseFootprints.append(outline)
                taken.formUnion(cells(under: outline))
            }
        }
        return taken
    }

    private mutating func addStationHub(_ place: Map3DStationHubKit.Place) {
        typealias Kit = Map3DStationHubKit
        let saved = target
        defer { target = saved }
        let along = place.along, base = Map3DDepotFacilities.baseFoot(floor: place.floor - Kit.footing, low: place.low)
        for (piece, centre) in place.pieces {
            let foot = Map3DPoint(centre.x, place.floor, centre.z)
            for (level, far) in [(Target.near, false), (.far, true)] {
                guard let model = Kit.model(piece, far: far) else { continue }
                target = level
                mesh(at: foot) { mesh in
                    for part in [model.shell, model.roof] { Map3DStationFootbridge.add(part, to: &mesh, at: foot, forward: along) }
                    guard let base else { return }
                    // A concourse on a paved base as big as its floor, a
                    // bridge's piers each on their own.
                    let bases = piece == .concourse ? [(at: Float(0), length: piece.length, width: piece.width)]
                        : [-Kit.pier.out, Kit.pier.out].map { (at: $0, length: Kit.pier.length, width: Kit.pier.width) }
                    for slab in bases {
                        let at = foot + along * slab.at
                        mesh.addBox(base: Map3DPoint(at.x, base, at.z), forward: along, length: slab.length, width: slab.width,
                                    height: place.floor - base, top: Map3DPalette.plaza, side: Map3DPalette.concrete)
                    }
                }
                if !far { addShadow(centre: foot, forward: along, length: piece.length, width: piece.width, spread: 3, darkness: 0.3) }
            }
        }
    }
}
