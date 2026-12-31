import Foundation
import GameCore

// ARCHITECTURE decision 321: the 3D map's stations from the station kit
// (`Map3DStationKit`, #913). A station of the game near a real station of
// the kit's catalogue (on a real-world map) is built as that station's
// recipe, a landmark with its own outline; any other as the kit's general
// type for its platforms: on the ground a regional station or a halt by
// how many platforms it has, on a viaduct stair entrances, underground
// exits at street level. The kit's own track and platforms are left out:
// the game's track and `TrackPlatform`s are drawn as they are, the kit's
// canopy along each of them at the platform's own height, and the
// building beside them on the side clear of other track, its back to the
// platforms. Close up the kit's models; far off a box for each building
// and the flat canopy that was. Only drawing: which station stands where
// is GameCore's.

extension Map3DStationKit {
    /// How a station's platforms lie, for its general type.
    enum Layout: Equatable {
        /// On the ground: how many platforms, and the longest in metres.
        case surface(platforms: Int, longest: Float)
        /// On a viaduct or a bridge.
        case elevated
        /// Every platform in a tunnel.
        case underground
    }

    /// How near, in metres, a real station of the catalogue must be to a
    /// station of the game for the game's to be built as it.
    static let realReach: Double = 300

    /// The recipe station `id` is built as: the real station of the
    /// catalogue within ``realReach`` of `middle` (world units) on a
    /// real-world map, when its kind suits `layout` (an underground
    /// station's exits only over a tunnel, a viaduct's stairs only under a
    /// viaduct), the nearest first; otherwise the general type for
    /// `layout`.
    static func recipe(for id: StationID, at middle: (x: Double, y: Double), layout: Layout, frame: RealWorldFrame?) -> Station {
        if let frame {
            let reach = realReach * Double(WorldCoordinate.unitsPerMetre)
            let near = stations.compactMap { station -> (Station, Double)? in
                let p = frame.worldPosition(latitude: station.latitude, longitude: station.longitude)
                let distance = ((p.x - middle.x) * (p.x - middle.x) + (p.y - middle.y) * (p.y - middle.y)).squareRoot()
                return distance <= reach && suits(station.profile, layout) ? (station, distance) : nil
            }
            if let nearest = near.min(by: { $0.1 < $1.1 || $0.1 == $1.1 && $0.0.id < $1.0.id }) { return nearest.0 }
        }
        let seed = UInt32(truncatingIfNeeded: id.rawValue &* 2_654_435_761)
        let profile: Profile, tier: Int
        switch layout {
        case .underground: (profile, tier) = (.underground, 1)
        case .elevated: (profile, tier) = (.elevated, 1)
        case let .surface(platforms, longest):
            // The kit's classes: 特等 0 to 三等 3, the rest a halt.
            tier = max(0, 4 - platforms)
            profile = platforms <= 1 && longest < 100 ? .halt : .regional
        }
        return Station(id: "game-\(id.rawValue)", name: "", system: "game", latitude: 0, longitude: 0, lines: [], profile: profile,
                       tier: tier, seed: seed, planned: false, isLandmark: false)
    }

    /// Whether a station of `profile` can stand where the platforms lie
    /// as `layout`.
    static func suits(_ profile: Profile, _ layout: Layout) -> Bool {
        switch profile {
        case .underground, .formosa, .centralPark: layout == .underground
        case .elevated: layout == .elevated
        case .lightRail: layout != .underground
        default: true
        }
    }

    /// Whether `profile` is a building (beside the platforms, or over them
    /// when they are underground), not entrances alone.
    static func hasHouse(_ profile: Profile) -> Bool {
        switch profile {
        case .underground, .formosa, .centralPark, .elevated, .lightRail: false
        default: true
        }
    }

    /// Decision 506, later: how much of each platform the canopy covers,
    /// by how far its station is expanded: the middle three fifths as
    /// most of TRA's (decision 259), four fifths for a bigger concourse,
    /// all but the ramps' ends for a big station.
    static func canopyShare(_ expansion: StationExpansion?) -> Float {
        switch expansion {
        case nil: 0.6
        case .concourse: 0.8
        case .hall: 0.95
        }
    }

    /// Decision 506, later: what of the stations' expansions the 3D
    /// scene draws, for the key it is built again on: every station's
    /// level added up. A level is never taken back (a station keeps it
    /// until it goes, with its platforms), so the sum moves whenever one
    /// is expanded.
    public static func expansionSignature(of world: GameWorld) -> Int {
        world.stations.reduce(0) { $0 + ($1.expansion?.rawValue ?? 0) + ($1.commerce == .mall ? 1_000 : 0) }
    }

    /// Decision 722: how far the look takes a station's building from its
    /// recipe's colours: the closest detail's strength (decision 451),
    /// not the city's, under which a green or a blue roof was within 10
    /// to 16 L* of the forecourt it stands on.
    static let houseLook = Map3DLook.close

    /// The far box's walls and roof for a building of `profile`.
    static func farColours(_ profile: Profile) -> (wall: UInt32, roof: UInt32) {
        switch profile {
        case .taipei: (Map3DPalette.stone, Map3DPalette.templeRidge)
        case .kaohsiung: (Map3DPalette.tileWhite, Map3DPalette.gymGreen)
        case .timber: (Map3DPalette.counters[1], Map3DPalette.gymGreen)
        case .hsinchu, .tainan, .chiayi, .heritage, .taichung: (Map3DPalette.brick, Map3DPalette.templeRidge)
        case .coastTimber: (Map3DPalette.schoolWalls, Map3DPalette.arcade)
        case .baoan: (Map3DPalette.tileWhite, Map3DPalette.arcade)
        case .jiji: (Map3DPalette.schoolWalls, Map3DPalette.tinRoofs[2])
        // Decision 899: the generic stations' white tiles and concrete roofs.
        case .regional, .halt: (Map3DPalette.tileWhite, Map3DPalette.concrete)
        case .taitung: (Map3DPalette.schoolWalls, Map3DPalette.gymGreen)
        default: (Map3DPalette.tileWhite, Map3DPalette.tileWhite)
        }
    }
}

extension StationKitBuilder {
    /// Decision 321: the station's building alone, without the kit's track
    /// and platforms, its back (−x) to the platforms, its long side along
    /// them (z), a forecourt to its front; nothing for a profile that has
    /// only entrances (``Map3DStationKit/hasHouse(_:)``). The kit's own
    /// recipes (`station(_:)`), each rail court left out.
    mutating func house(_ station: Map3DStationKit.Station, expansion: StationExpansion? = nil) {
        // Decision 929: a station with the studio's own model of it.
        if let own = Map3DStudioStation(rawValue: station.id), !own.keepsKitForecourt {
            studioStation(own)
            return
        }
        let p = station.profile, v = Int(station.seed % 7)
        switch p {
        case .taipei: taipei()
        case .taichung:
            // The old brick station on the forecourt; the elevated hall is
            // the game's own viaduct.
            historic(0, 0.3, 0, length: 13, width: 35, wood: false, clock: true)
        case .kaohsiung: kaohsiung()
        case .hsinchu, .tainan, .chiayi, .heritage, .timber:
            let grand = p == .hsinchu || p == .tainan
            historic(0, 0.25, 0, length: 13, width: grand ? 43 : 21 + Float(v) * 2, wood: p == .timber, clock: grand || p == .chiayi)
        case .coastTimber, .baoan, .jiji:
            // Decision 1337: the studio's building, with the recipe's
            // forecourt, fence and name boards round it.
            if let own = Map3DStudioStation(classic: p) { classicStation(own, back: 7) }
        case .banqiao, .nangang:
            let w: Float = p == .nangang ? 74 : 64
            facade(0, 0.3, 0, 38, w, 10, Self.white, bays: 12)
            for sign: Float in [-1, 1] {
                let h: Float = p == .nangang ? 55 : 39
                facade(-7, 10.3, sign * w * 0.30, 23, w * 0.28, h, Map3DPalette.concrete, bays: 5)
                for floor in 1..<Int(h / 4) { box(-7, 10.3 + Float(floor) * 4, sign * w * 0.30, 23.15, w * 0.28 + 0.15, 0.22, Self.white) }
                box(-7, h + 10.3, sign * w * 0.30, 23.5, w * 0.28 + 0.5, 0.45, Self.steel)
            }
            canopy(24, 7, 0, length: 10, width: w * 0.8, rise: 2, color: Self.glass)
            for z: Float in [-w * 0.35, w * 0.35] { box(27, 0.3, z, 0.4, 0.4, 7.55, Self.steel) }
        case .hualien:
            facade(8, 0.25, 0, 28, 62, 6.5, Self.white, bays: 10)
            for z: Float in [-22, 0, 22] {
                for x: Float in [-5, 21] { box(x, 0.25, z, 0.5, 0.5, 8, Self.steel) }
                hip(8, 8.25, z, 30, 23, 4, Self.white)
            }
        case .taitung:
            facade(10, 0.25, 0, 22, 62, 5.8, Map3DPalette.schoolWalls, bays: 10)
            for z: Float in [-22, 0, 22] {
                canopy(9, 7, z, length: 27, width: 22, rise: 4, color: Self.white)
                for x: Float in [-3, 21] { for dz: Float in [-9, 9] { box(x, 0.25, z + dz, 0.35, 0.35, 7.55, Map3DPalette.brick) } }
            }
        case .keelung:
            facade(4, 0.25, 0, 30, 52, 7, Self.white, bays: 8)
            canopy(4, 7.25, 0, length: 32, width: 54, rise: 9, color: Self.white)
            for z: Float in [-24, 0, 24] {
                beam(Map3DPoint(20, 0.25, z), Map3DPoint(20, 7.25 + 9 * sinf((z + 27) / 54 * Float.pi), z), 0.45, Self.steel)
            }
        case .zuoying, .hsrTaichung, .hsrTaoyuan, .hsrHsinchu, .hsrTainan, .highSpeed:
            highSpeed(profile: p, variant: v)
        case .regional, .halt:
            // Decision 899: the local studio's generic stations, their
            // wings and front canopy with them.
            genericHouse(station, expansion: expansion)
        case .formosa, .centralPark, .underground, .elevated, .lightRail:
            return
        }
        // Decision 506, later: an expanded station's wings (decision 899:
        // the generic stations' own, drawn with them).
        if let expansion, p != .regional, p != .halt { expansionWings(expansion) }
        // A forecourt from its back to six metres before it.
        guard let bounds = mesh.bounds, bounds.min.x < bounds.max.x else { return }
        let length = bounds.max.x - bounds.min.x + 6, width = bounds.max.z - bounds.min.z + 8
        box(bounds.min.x + length / 2, 0, (bounds.min.z + bounds.max.z) / 2, length, width, 0.2, Map3DPalette.plaza)
    }

    /// Decision 506, later: an expanded station's building, grown along
    /// its platforms (z) from what `house` drew. A bigger concourse
    /// (``StationExpansion/concourse``) adds a glass-fronted concourse
    /// wing at each end, its back with the building's, its front a little
    /// short of it; a big station (``StationExpansion/hall``) puts a
    /// second floor on each wing and a long glass canopy over the whole
    /// front. The wings are as tall as a two-floor hall at most, so a
    /// landmark's towers still stand out.
    mutating func expansionWings(_ expansion: StationExpansion) {
        guard let bounds = mesh.bounds, bounds.min.x < bounds.max.x else { return }
        let depth = bounds.max.x - bounds.min.x, width = bounds.max.z - bounds.min.z
        let wingDepth = max(depth * 0.8, 10), wingWidth = max(width * 0.35, 10)
        // A little in from the back, so the back windows and the roof's
        // edge stay within the building's own back.
        let x = bounds.min.x + 0.05 + wingDepth / 2, floor: Float = 5.2
        for sign: Float in [-1, 1] {
            let z = (bounds.min.z + bounds.max.z) / 2 + sign * (width / 2 + wingWidth / 2)
            facade(x, 0.25, z, wingDepth, wingWidth, floor, Map3DPalette.concrete, bays: max(2, Int(wingWidth / 4)))
            box(x, 0.25 + floor, z, wingDepth, wingWidth + 0.3, 0.3, Self.white)
            if expansion == .hall {
                facade(x, 0.55 + floor, z, wingDepth - 2, wingWidth, floor - 0.6, Self.glass, bays: max(2, Int(wingWidth / 4)))
                box(x, 2 * floor - 0.05, z, wingDepth - 1.7, wingWidth + 0.3, 0.35, Self.steel)
            }
        }
        guard expansion == .hall else { return }
        // The front canopy over the whole frontage, on columns before it.
        let front = bounds.min.x + wingDepth, span = width + 2 * wingWidth
        canopy(front + 3.5, 6.2, (bounds.min.z + bounds.max.z) / 2, length: 7, width: span, rise: 1.2, color: Self.glass)
        let columns = max(2, Int(span / 12))
        for index in 0...columns {
            let z = (bounds.min.z + bounds.max.z) / 2 - span / 2 + span * Float(index) / Float(columns)
            box(front + 6.5, 0.25, z, 0.4, 0.4, 5.95, Self.steel)
        }
    }

    /// The kit's canopy over `length` metres of a platform `width` wide
    /// whose top is at y 0: the closed curved roof 3.2 m up, a column at
    /// its start (and at its end when `last`), as the kit's
    /// `platformCanopy`.
    mutating func platformCanopy(length: Float, width: Float, last: Bool) {
        canopy(0, 3.2, 0, length: length, width: width, rise: 0.6, color: Map3DPalette.canopy)
        for x in last ? [-length / 2, length / 2] : [-length / 2] { box(x, 0, 0, 0.22, 0.22, 3.58, Self.steel) }
    }
}

extension Map3DScene.Builder {
    /// Decision 976: the stations' buildings and what stands round them,
    /// kept while the scene is built (``LayerStates/stations``).
    struct StationState {
        /// Decision 436: each station's station kit system
        /// (``Map3DStationKit/Station/system``), as ``addStations`` found it.
        var stationSystems: [StationID: String] = [:]
        /// Decision 874: the stations under a shell of their own
        /// (decision 827), with no kit canopy a sign could hang from.
        var shellRoofed: Set<StationID> = []
        /// Decision 1020: the stations a station landmark stands over
        /// (``stationsUnderLandmarks(_:frame:anchors:)``), with no
        /// building, entrances or canopies of their own.
        var underStationLandmarks: Set<StationID> = []
        /// Decision 936: the stations a real building stands for
        /// (decision 625).
        var studiedStations: Set<StationID> = []
        /// Decision 458: each station building's middle, the way its
        /// front faces, its depth and width, for the bushes on its plaza.
        /// Decision 794: and its top and whether it is a big station's,
        /// for the winter event's lights and tree.
        var stationFronts: [(centre: Map3DPoint, forward: Map3DPoint, depth: Float, wide: Float, top: Float, big: Bool, strings: [Map3DPoint])] = []
        /// WINTER-LIGHTS-2: the lights on the stations' exits and stair
        /// entrances: the middle of each length and the way it runs.
        var exitLights: [(at: Map3DPoint, forward: Map3DPoint)] = []
        /// Decision 1884: the ground 美麗島's own entrances stand on.
        var formosaOutlines: [[Map3DPoint]] = []
        /// The corners of each station building's ground.
        var houseFootprints: [[Map3DPoint]] = []
        /// Height-placement audit 2: each depot's shed, the corners of its
        /// floor and the foot of the base under it (its floor's height
        /// when it has none).
        var depotSheds: [StationID: (corners: [Map3DPoint], base: Float)] = [:]
        /// Decision 1615: the cutaway buildings stood beside the depots,
        /// drawn by the frame, not the chunks (``Map3DScene/cutawayFacilities``).
        var cutawayFacilities: [Map3DCutawayPlacement] = []
        /// MRT-SHELL-CLEAR-OUTLINE: the outlines of the stations' own
        /// buildings (the Tamsui line's shells, the kit's houses, the
        /// depots' sheds), ``Map3DScene/Builder/stationOutlineMargin``
        /// wider, where a real building is left out; and the 64 m cells
        /// only they take, where no city lot goes but the real buildings
        /// round them stay (``underRailway(_:)``).
        var stationOutlines: [StationOutline] = []
        /// MRT-SHELL-CLEAR-OUTLINE: the pieces of the track and the
        /// platforms out of tunnels, with how far round them no real
        /// building stands, by the 64 m cells they reach (``onTrack(_:)``).
        var trackPieces: [ChunkKey: [(a: Map3DPoint, b: Map3DPoint, reach: Float)]] = [:]
        var outlineOnlyCells: Set<ChunkKey> = []
        /// Decision 331: the big stations' buildings, for their commercial
        /// kit (`addStationCommerce`).
        var bigStations: [(centre: Map3DPoint, forward: Map3DPoint, depth: Float)] = []
        /// The shop streets still to lay beside the station buildings.
        var shopStreets: [(station: Map3DStationKit.Station, centre: Map3DPoint, forward: Map3DPoint, depth: Float, wide: Float,
                           cells: Set<ChunkKey>)] = []
        /// Decision 722: the triangles of the station kit's buildings among
        /// ``ownColourNear``'s, which hold the studies' too.
        var houseTriangleCount = 0
        /// Decision 1043: the stations whose building stands over their
        /// tracks (``Map3DOldOvertrack``), with no footbridge of their own.
        var overtracks: [StationID: PlacedOvertrack] = [:]
        /// Decision 1068: the elevated stations using the redesigned
        /// under-viaduct house or 76 m roofed box (``Map3DOldElevatedStation``),
        /// and their pier-exclusion zones.
        var elevatedStations: [StationID: PlacedElevatedStation] = [:]
        /// Decision 945 (continued): elevated through-track studio stations
        /// (Dongshan's melon-canopy viaduct station) straddling their tracks.
        var throughTrackStudioStations: [StationID: PlacedThroughTrackStudioStation] = [:]
        var elevatedPierExclusions: [ElevatedPierExclusion] = []
    }

    /// A platform as ``addPlatforms(_:)`` laid it: its line at the rails'
    /// height, how far its middle lies to the line's right and how wide
    /// it is, and what carries its track.
    struct LaidPlatform {
        let station: StationID
        let line: [Map3DPoint]
        let offset: Float
        let width: Float
        let structure: TrackStructure
        /// Half of an island, the other half laid from the track across.
        var island = false
        /// Decision 847: the track it stands beside.
        var edge: TrackEdgeID?
        /// Decision 882: an underground island's half, whether its line
        /// runs as its box's furniture modules do (decision 860).
        var modulesForward: Bool?
        /// Decision 1033: a street tram's stop (decision 1905: or a light
        /// rail's), the studio's model, with
        /// no canopy, props or footbridge of the game's.
        var tramStop = false
        /// Height plan, phase 3: on the ground, how far its left and
        /// right walls hang from its top at each point of ``line``, down
        /// to the ground under them
        /// (``Map3DScene/Builder/platformDrops(along:shifts:halves:depth:)``);
        /// `nil` on a viaduct or a bridge, in a tunnel, and a tram stop but
        /// for a light rail's on a base down to the ground (decision 1905).
        var drops: (left: [Float], right: [Float])?
        /// Phase 3: on a viaduct or a bridge, whether the deck is widened
        /// under it (``Map3DScene/Builder/addPlatformDeck(under:shifts:halves:side:look:at:)``).
        var onDeck = false
    }

    /// REVIEW-L27 P3-2 (ELEVATED-SHELL-CHUNK): the lines (at the rails'
    /// height, `lift`) of the raised (elevated or bridge) platforms of
    /// each station with one laid here, every one of them in `network`
    /// rather than only those `laid`, so its shell (decision 827) stands
    /// where the whole scene puts it in any block of chunks.
    static func shellLines(laid: [LaidPlatform],
                           network: [(station: StationID, structure: TrackStructure, points: [WorldCoordinate])],
                           lift: (WorldCoordinate) -> Map3DPoint) -> [StationID: [[Map3DPoint]]] {
        func raised(_ structure: TrackStructure) -> Bool { structure == .elevated || structure == .bridge }
        let here = Set(laid.lazy.filter { raised($0.structure) }.map(\.station))
        var lines: [StationID: [[Map3DPoint]]] = [:]
        for platform in network where here.contains(platform.station) && raised(platform.structure) && platform.points.count > 1 {
            lines[platform.station, default: []].append(platform.points.map(lift))
        }
        return lines
    }

    /// Every station in the scene from the station kit: the canopies over
    /// its platforms, its building or its entrances; the cells (64 m) its
    /// building stands on, for a plaza there and no city lot. On a
    /// real-world map (`frame`), the real stations' recipes.
    /// With `shops` false, the shop streets wait for
    /// ``addShopStreets()``, after the streets they keep clear of. No
    /// building of the profiles in `drawnElsewhere` (decision 370,
    /// KAOHSIUNG-KIT-OVERLAP: Taipei and Kaohsiung Main Stations, where
    /// their landmarks stand).
    mutating func addStations(_ snapshot: RailwaySnapshot, frame: RealWorldFrame?, shops: Bool = true,
                              drawnElsewhere: Set<Map3DStationKit.Profile> = []) -> Set<Map3DScene.ChunkKey> {
        let saved = target
        defer { target = saved }
        // Decision 827: the Tamsui-Xinyi line's elevated stations under
        // their shells, which roof their platforms (no kit canopy there).
        var shells: [StationID: (station: Map3DTaipeiMRTStation, placement: Map3DTaipeiMRTStation.Placement)] = [:]
        if frame != nil {
            // REVIEW-L27 P3-2 (ELEVATED-SHELL-CHUNK): placed by all its
            // raised platforms, not only those laid in this block of
            // chunks, so a block holding part of the station agrees.
            let network = snapshot.platforms.map { (station: $0.platform.station, structure: $0.structure, points: $0.points) }
            let lines = Self.shellLines(laid: state.platforms.laidPlatforms, network: network) { self.point($0) + Self.lifted }
            for (id, platformLines) in lines.sorted(by: { $0.key < $1.key }) where world.station(id: id)?.isDepot != true {
                if let shell = taipeiMRTShell(platforms: platformLines, frame: frame) { shells[id] = shell }
            }
        }
        // Decision 625: each station's middle from all its platforms, not
        // only those in the scene, so every block of chunks agrees.
        let platformAnchors = stationPlatformAnchors(of: snapshot)
        let anchors = platformAnchors.longest
        // Decision 1020: the stations a station landmark stands over, which
        // draw no building, entrances or canopies of their own.
        let underLandmarks = stationsUnderLandmarks(snapshot, frame: frame, anchors: platformAnchors.middles)
        state.stations.underStationLandmarks = underLandmarks
        // Decision 625: a station a real exterior study stands for (one of
        // its recipes, or its platforms within the study's outlines) draws
        // no building of its own, but an expanded one's wings beside it.
        // Whether the study stands is asked of the whole network, so a
        // block of chunks without the study's origin agrees.
        var standing: [Map3DExteriorStudy: Bool] = [:]
        func exterior(for id: StationID, profile: Map3DStationKit.Profile, at anchor: Map3DPoint) -> Map3DExteriorStudy? {
            guard let frame else { return nil }
            let within = Map3DExteriorStudy.allCases.filter { study in
                sceneOutlines(of: study, frame: frame).contains { Map3DStationExterior.distance(from: anchor, to: $0) <= Self.exteriorCovers }
            }
            for study in (Map3DExteriorStudy.study(for: profile).map { [$0] } ?? []) + within {
                // Review L14-7: a study drawn nowhere stands for no station.
                if let reach = studyRegion {
                    let origin = study.origin
                    let place = frame.worldPosition(latitude: origin.latitude, longitude: origin.longitude)
                    guard place.x >= reach.minX, place.x <= reach.maxX, place.y >= reach.minY, place.y <= reach.maxY else { continue }
                }
                if standing[study] == nil {
                    standing[study] = state.exteriors.stationExteriors.contains { $0.station == study } || exteriorStands(study, snapshot: snapshot, frame: frame)
                }
                if standing[study] == true { return study }
            }
            return nil
        }
        // Decision 1043: in Japan, the stations whose building stands over
        // their tracks, before their canopies, which leave room for it.
        if look.buildings == .japan && Map3DOldOvertrack.inGame {
            // As decision 936's footbridges: none at a station with a
            // platform wholly outside this block of chunks.
            var partial = Set<StationID>(), underground = Set<StationID>()
            for platform in snapshot.platforms where platform.points.count > 1 {
                if platform.structure == .tunnel { underground.insert(platform.platform.station); continue }
                if !platform.points.contains(where: { contains(x: Double($0.x), y: Double($0.y)) }) { partial.insert(platform.platform.station) }
            }
            var byStation: [StationID: [Int]] = [:]
            for (index, platform) in state.platforms.laidPlatforms.enumerated() { byStation[platform.station, default: []].append(index) }
            let tracks = state.track.trackLines.filter { $0.kind != .tunnel }.compactMap { Map3DStreetLife.Path($0.points) }
            let skipped = Set(shells.keys).union(underLandmarks)
            for (id, indices) in byStation.sorted(by: { $0.key < $1.key }) where indices.count >= 2 {
                let platforms = indices.map { state.platforms.laidPlatforms[$0] }
                guard platforms.allSatisfy({ $0.structure == .surface && !$0.tramStop }), !underground.contains(id), !partial.contains(id),
                      !skipped.contains(id), let game = self.world.station(id: id), !game.isDepot, game.expansion != .hall, game.commerce != .mall,
                      let longest = platforms.compactMap({ Map3DStreetLife.Path($0.line) }).max(by: { $0.length < $1.length }) else { continue }
                let middle = longest.at(longest.length / 2)
                let at = (x: originX + Double(middle.point.x) * Self.metre, y: originY + Double(middle.point.z) * Self.metre)
                let station = Map3DStationKit.recipe(for: id, at: at, layout: .surface(platforms: platforms.count, longest: longest.length),
                                                     frame: frame)
                guard station.profile == .regional, !drawnElsewhere.contains(station.profile), Map3DStudioStation(rawValue: station.id) == nil,
                      exterior(for: id, profile: station.profile, at: anchors[id] ?? middle.point) == nil,
                      let placed = planOvertrack(id, indices: indices, tracks: tracks),
                      Map3DOldOvertrack.chosen(placed.plan, expansion: game.expansion,
                                               roomBeside: roomBeside(station, id: id, platforms: platforms, middle: middle)) else { continue }
                state.stations.overtracks[id] = placed
                for (index, range) in placed.keepOut { state.stationCrossings.crossingKeepOut[index] = range }
            }
        }
        // Decision 1068 & Decision 945 (continued): elevated through-track
        // studio stations (Dongshan) in any region, and Japan's redesigned
        // elevated stations, omitting generic piers inside the station and
        // suppressing kit canopies under roofed shells.
        var roofedElevated = Set<StationID>()
        do {
            var partial = Set<StationID>(), underground = Set<StationID>()
            for platform in snapshot.platforms where platform.points.count > 1 {
                if platform.structure == .tunnel { underground.insert(platform.platform.station); continue }
                if !platform.points.contains(where: { contains(x: Double($0.x), y: Double($0.y)) }) { partial.insert(platform.platform.station) }
            }
            var byStation: [StationID: [Int]] = [:]
            for (index, platform) in state.platforms.laidPlatforms.enumerated() { byStation[platform.station, default: []].append(index) }
            let tracks = look.buildings == .japan
                ? state.track.trackLines.filter { $0.kind != .tunnel }.compactMap { Map3DStreetLife.Path($0.points) }
                : []
            let hsEdges = look.buildings == .japan ? highSpeedTrack() : []
            let skipped = Set(shells.keys).union(underLandmarks)
            for (id, indices) in byStation.sorted(by: { $0.key < $1.key }) {
                let platforms = indices.map { state.platforms.laidPlatforms[$0] }
                // Decision 1768: a studio concourse spanning tracks on the
                // ground (Douliu's) is planned here too, over its tracks.
                let raised = platforms.allSatisfy { $0.structure == .elevated || $0.structure == .bridge }
                guard !platforms.isEmpty, raised || platforms.allSatisfy({ $0.structure == .surface }), platforms.allSatisfy({ !$0.tramStop }),
                      !underground.contains(id), !partial.contains(id), !skipped.contains(id),
                      let game = self.world.station(id: id), !game.isDepot,
                      let longest = platforms.compactMap({ Map3DStreetLife.Path($0.line) }).max(by: { $0.length < $1.length }) else { continue }
                let middle = longest.at(longest.length / 2)
                let at = (x: originX + Double(middle.point.x) * Self.metre, y: originY + Double(middle.point.z) * Self.metre)
                let station = Map3DStationKit.recipe(for: id, at: at, layout: raised ? .elevated : .surface(platforms: platforms.count, longest: longest.length),
                                                     frame: frame)
                guard raised || Map3DStudioStation(rawValue: station.id)?.throughTrackLayout?.groundLevel == true else { continue }
                guard !drawnElsewhere.contains(station.profile),
                      exterior(for: id, profile: station.profile, at: anchors[id] ?? middle.point) == nil else { continue }
                if !raised {
                    if let own = Map3DStudioStation(rawValue: station.id), let placed = planThroughTrackStudioStation(own, indices: indices) {
                        state.stations.throughTrackStudioStations[id] = placed
                    }
                    continue
                }
                if let own = Map3DStudioStation(rawValue: station.id) {
                    if own.isThroughTrack, let placed = planThroughTrackStudioStation(own, indices: indices) {
                        state.stations.throughTrackStudioStations[id] = placed
                        state.stations.elevatedPierExclusions.append(placed.pierExclusion)
                        roofedElevated.insert(id)
                    }
                    continue
                }
                guard look.buildings == .japan else { continue }
                let highSpeed = station.profile == .highSpeed
                    || Map3DViaduct(system: station.system) == .highSpeed
                    || platforms.contains { $0.edge.map { hsEdges.contains($0) } == true }
                guard let placed = planElevatedStation(id, indices: indices, tracks: tracks,
                                                       highSpeed: highSpeed, expansion: game.expansion) else { continue }
                state.stations.elevatedStations[id] = placed
                state.stations.elevatedPierExclusions.append(placed.pierExclusion)
                if placed.plan.kind.isRoofed { roofedElevated.insert(id) }
            }
        }
        let roofedStations = Set(shells.keys).union(underLandmarks).union(roofedElevated)
        addCanopies(skipping: roofedStations)
        // Decision 1020: a station landmark roofs its platforms as a shell
        // does: no kit canopy's columns or hung signs, no footbridge.
        state.stations.shellRoofed = roofedStations
        let tunnels = snapshot.platforms.filter { platform in
            platform.structure == .tunnel && platform.points.count > 1 && world.station(id: platform.platform.station)?.isSignal != true
                && platform.points.contains { contains(x: Double($0.x), y: Double($0.y)) }
        }
        var laid: [StationID: [LaidPlatform]] = [:], under: [StationID: [[Map3DPoint]]] = [:]
        for platform in state.platforms.laidPlatforms { laid[platform.station, default: []].append(platform) }
        for platform in tunnels { under[platform.platform.station, default: []].append(platform.points.map { point($0) + Self.lifted }) }
        var cells = Set<Map3DScene.ChunkKey>()
        // MRT-SHELL-CLEAR-OUTLINE: the cells of the buildings with an
        // outline of their own (``outlining(_:)``).
        var outlined = Set<Map3DScene.ChunkKey>()
        typealias Found = (id: StationID, station: Map3DStationKit.Station, open: [LaidPlatform], longest: Map3DStreetLife.Path,
                           middle: (point: Map3DPoint, along: Map3DPoint, right: Map3DPoint))
        var found: [Found] = []
        for id in Set(laid.keys).union(under.keys).sorted() {
            // A station with platforms both on the ground and on a viaduct
            // (two lines crossing) stands by those on the ground.
            let all = laid[id] ?? [], onGround = all.filter { $0.structure != .elevated && $0.structure != .bridge }
            let open = onGround.isEmpty ? all : onGround, lines = open.isEmpty ? under[id] ?? [] : open.map(\.line)
            guard let longest = lines.compactMap(Map3DStreetLife.Path.init).max(by: { $0.length < $1.length }) else { continue }
            let middle = longest.at(longest.length / 2)
            let layout: Map3DStationKit.Layout = open.isEmpty ? .underground
                : onGround.isEmpty ? .elevated
                : .surface(platforms: open.count, longest: longest.length)
            let world = (x: originX + Double(middle.point.x) * Self.metre, y: originY + Double(middle.point.z) * Self.metre)
            let station = Map3DStationKit.recipe(for: id, at: world, layout: layout, frame: frame)
            state.stations.stationSystems[id] = station.system
            found.append((id, station, open, longest, middle))
            // Decision 721: the station's own light on the ground round it
            // after dark, wide and soft, so its building stands against it.
            if contains(x: world.x, y: world.y) {
                let pool = Map3DNight.stationPool
                let centre = self.onGround([middle.point])[0], ring = self.onGround(Map3DProp.poolRing.map { middle.point + $0 * pool.radius })
                shadow(at: key(of: middle.point), size: 4 * pool.radius) {
                    $0.addPool(centre: centre, ring: ring, colour: Map3DProp.lampLight, strength: pool.strength)
                }
            }
        }
        let yards = freightYards
        for (id, station, open, longest, middle) in found {
            if self.world.station(id: id)?.isDepot == true {
                // Decision 441: a depot's maintenance shed, not a station's
                // building; none by sidings under ground.
                // Height-placement audit 2 (2026-11-29): its floor level
                // with its sidings' track, at the middle of the longest.
                let edges = Set(open.compactMap(\.edge))
                let sidings = snapshot.platforms.filter { $0.platform.station == id && edges.contains($0.platform.edge) }
                    .compactMap { Map3DStreetLife.Path($0.points.map(point)) }
                let track = sidings.max { $0.length < $1.length }.map { $0.at($0.length / 2).point.y }
                if !open.isEmpty {
                    outlined.formUnion(outlining { $0.addDepotShed(id, platforms: open, path: longest, middle: middle, track: track) })
                }
            } else if drawnElsewhere.contains(station.profile) || underLandmarks.contains(id) {
                continue
            } else if let shell = shells[id] {
                outlined.formUnion(outlining { $0.addTaipeiMRTShell(shell.station, at: shell.placement) })
            } else if let study = exterior(for: id, profile: station.profile, at: anchors[id] ?? middle.point) {
                // Decision 625: the real building stands for it.
                state.stations.studiedStations.insert(id)
                if let expansion = self.world.station(id: id)?.expansion, let frame {
                    cells.formUnion(addExpansionWings(expansion, beside: study, frame: frame, snapshot: snapshot))
                }
            } else if let placed = state.stations.overtracks[id] {
                // Decision 1043: its building over its tracks.
                outlined.formUnion(outlining { $0.addOvertrack(placed) })
            } else if let placed = state.stations.throughTrackStudioStations[id] {
                // Decision 945 (continued): elevated through-track studio station (Dongshan).
                outlined.formUnion(outlining { $0.addThroughTrackStudioStation(placed) })
            } else if let placed = state.stations.elevatedStations[id] {
                // Decision 1068: its elevated station house or 76 m roofed box.
                outlined.formUnion(outlining { $0.addElevatedStation(placed) })
            } else if !open.isEmpty, open.allSatisfy(\.tramStop) {
                // Decision 1055: a street tram's stop is its low platform
                // in the road and nothing else: no building, no entrance
                // (one stood in the carriageway beside it).
            } else if Map3DStationKit.hasHouse(station.profile) {
                outlined.formUnion(outlining { $0.addHouse(station, id: id, platforms: open, middle: middle, frame: frame) })
            } else {
                addEntrances(station, id: id, platforms: open, path: longest, middle: middle, frame: frame)
            }
            // Decision 837: its freight yard, beside platforms on the
            // ground, away from its building.
            if let product = yards[id], open.contains(where: { $0.structure != .elevated && $0.structure != .bridge }) {
                let house = state.stations.stationFronts.last { ($0.centre - middle.point).length < 60 }?.forward
                cells.formUnion(addFreightYard(product, at: id, platforms: open.filter { $0.structure != .elevated && $0.structure != .bridge },
                                               house: house, middle: middle))
            }
        }
        if shops { addShopStreets() }
        state.stations.outlineOnlyCells.formUnion(outlined.subtracting(cells))
        return cells.union(outlined)
    }

    /// MRT-SHELL-CLEAR-OUTLINE: the cells `build` returns, its station
    /// building's outline (the footprint it adds to ``houseFootprints``)
    /// kept in ``stationOutlines``, so the real buildings round it are
    /// judged by that outline, not by the whole 64 m cells it touches.
    private mutating func outlining(_ build: (inout Self) -> Set<Map3DScene.ChunkKey>) -> Set<Map3DScene.ChunkKey> {
        let before = state.stations.houseFootprints.count
        let taken = build(&self)
        state.stations.stationOutlines.append(contentsOf: state.stations.houseFootprints[before...].map { StationOutline($0, margin: Self.stationOutlineMargin) })
        return taken
    }

    /// MRT-SHELL-CLEAR-OUTLINE: how far past a station building's outline
    /// a real building is still left out (its eaves, the gap a viaduct's
    /// shell needs; the audit's trial).
    static let stationOutlineMargin: Float = 2.8

    /// MRT-SHELL-CLEAR-OUTLINE: how near the track's centre line a real
    /// building is left out: half a viaduct's deck for one track and a
    /// little more (each track has its own line).
    static let trackClearance: Float = 4.5

    /// MRT-SHELL-CLEAR-OUTLINE: ``trackLines`` and ``laidPlatforms`` out
    /// of tunnels, by the cells their pieces reach: after the platforms
    /// are laid, before the real buildings.
    mutating func indexTrackOutline() {
        state.stations.trackPieces = [:]
        func add(_ points: [Map3DPoint], reach: Float) {
            for (a, b) in zip(points, points.dropFirst()) {
                let low = chunk(of: Map3DPoint(min(a.x, b.x) - reach, 0, min(a.z, b.z) - reach))
                let high = chunk(of: Map3DPoint(max(a.x, b.x) + reach, 0, max(a.z, b.z) + reach))
                for row in low.row...high.row {
                    for column in low.column...high.column {
                        state.stations.trackPieces[Map3DScene.ChunkKey(column: column, row: row), default: []].append((a, b, reach))
                    }
                }
            }
        }
        for line in state.track.trackLines where line.kind != .tunnel { add(line.points, reach: Self.trackClearance) }
        // A platform beside its track's line, as wide as it is, and a
        // metre more.
        for platform in state.platforms.laidPlatforms where platform.structure != .tunnel {
            add(platform.line, reach: max(Self.trackClearance, abs(platform.offset) + platform.width / 2 + 1))
        }
    }

    /// MRT-SHELL-CLEAR-OUTLINE: whether the track or a platform (out of
    /// tunnels) comes within its reach of the real building `ring` or
    /// runs through it, so it is not drawn. Before, every one reaching a
    /// 64 m cell the track ran through was left out: whole blocks beside
    /// a viaduct.
    func onTrack(_ ring: [Map3DPoint]) -> Bool {
        guard !state.stations.trackPieces.isEmpty, ring.count >= 3 else { return false }
        let low = chunk(of: Map3DPoint(ring.map(\.x).min() ?? 0, 0, ring.map(\.z).min() ?? 0))
        let high = chunk(of: Map3DPoint(ring.map(\.x).max() ?? 0, 0, ring.map(\.z).max() ?? 0))
        for row in low.row...high.row {
            for column in low.column...high.column {
                for piece in state.stations.trackPieces[Map3DScene.ChunkKey(column: column, row: row)] ?? [] {
                    let (a, b, reach) = piece
                    if Self.inside(a, [ring]) { return true }
                    for (at, c) in ring.enumerated() {
                        let d = ring[(at + 1) % ring.count]
                        if StationOutline.cross(a, b, c, d) || Self.distance(c, a, b) < reach || Self.distance(a, c, d) < reach { return true }
                    }
                }
            }
        }
        return false
    }

    /// The distance across the ground from `p` to the piece `a`–`b`.
    static func distance(_ p: Map3DPoint, _ a: Map3DPoint, _ b: Map3DPoint) -> Float {
        let ab = (x: b.x - a.x, z: b.z - a.z), ap = (x: p.x - a.x, z: p.z - a.z)
        let length = ab.x * ab.x + ab.z * ab.z
        let t = length > 0 ? max(0, min(1, (ap.x * ab.x + ap.z * ab.z) / length)) : 0
        return hypot(ap.x - ab.x * t, ap.z - ab.z * t)
    }

    /// MRT-SHELL-CLEAR-OUTLINE: whether the real building `ring` overlaps
    /// a station building's outline or the track runs by it, so it is not
    /// drawn.
    func underRailway(_ ring: [Map3DPoint]) -> Bool {
        guard ring.count >= 3 else { return false }
        return state.stations.stationOutlines.contains { $0.overlaps(ring) } || onTrack(ring)
    }

    /// Decision 322: the shop streets of the stations' buildings laid so
    /// far, on the plazas they leave.
    mutating func addShopStreets() {
        let saved = target
        defer { target = saved }
        for street in state.stations.shopStreets {
            addShopStreet(street.station, centre: street.centre, forward: street.forward, depth: street.depth, wide: street.wide, cells: street.cells)
        }
        state.stations.shopStreets = []
    }

    /// The kit's canopy over the middle three fifths of each platform (as
    /// most of TRA's are, decision 259), more of it at an expanded station
    /// (decision 506, later: ``Map3DStationKit/canopyShare(_:)``), in
    /// pieces of at most 8 m along its line; far off the flat canopy.
    private mutating func addCanopies(skipping roofed: Set<StationID> = []) {
        let all = state.platforms.laidPlatforms
        for (index, platform) in all.enumerated() where !roofed.contains(platform.station) && !platform.tramStop {
            if oldCanopy(platform) {
                addOldCanopy(on: index, of: all)
                continue
            }
            let share = Map3DStationKit.canopyShare(world.station(id: platform.station)?.expansion)
            let middle = Self.middle(of: platform.line, share: share)
            guard let path = Map3DStreetLife.Path(middle) else { continue }
            let count = max(1, Int((path.length / 8).rounded(.up))), step = path.length / Float(count)
            let width = min(platform.width + 0.3, 7)
            let centre = path.at(path.length / 2).point
            target = .near
            mesh(at: centre) { mesh in
                for index in 0..<count {
                    let a = path.at(step * Float(index)), b = path.at(step * Float(index + 1))
                    let along = Map3DPoint(b.point.x - a.point.x, 0, b.point.z - a.point.z)
                    var kit = StationKitBuilder()
                    // A little longer, so the pieces meet on a curve.
                    kit.platformCanopy(length: along.length + 0.3, width: width, last: index == count - 1)
                    let foot = (a.point + b.point) * 0.5 + (a.right + b.right) * (platform.offset / 2) + Map3DPoint(0, Self.platformHeight, 0)
                    mesh.append(kit.mesh, at: foot, forward: along)
                }
            }
            target = .far
            mesh(at: centre) { mesh in
                mesh.addRibbon(along: middle, width: min(platform.width, 3.6), offset: platform.offset, lift: Self.canopyHeight, depth: 0.3,
                               top: Map3DPalette.canopy, side: Map3DPalette.canopy, topPaint: Self.metal)
            }
        }
    }

    /// Decision 1042: whether `platform` takes the earlier version's 20 m
    /// canopies and end railings: on the ground in Japan.
    func oldCanopy(_ platform: LaidPlatform) -> Bool {
        look.buildings == .japan && platform.structure == .surface
    }

    /// Decision 1042: the earlier version's canopy over platform `index`
    /// of `all` (``Map3DOldGroundStation``), in units of about 20 m over
    /// its middle share: an island's whole, from the half laid first and
    /// over its middle line, as wide as the island; a side platform's (or
    /// a half with no other found, on a curve) its own, as wide as it.
    mutating func addOldCanopy(on index: Int, of all: [LaidPlatform]) {
        typealias Old = Map3DOldGroundStation
        let platform = all[index]
        let share = Map3DStationKit.canopyShare(world.station(id: platform.station)?.expansion)
        let middle = Self.middle(of: platform.line, share: share)
        guard let line = Map3DStreetLife.Path(platform.line), let path = Map3DStreetLife.Path(middle) else { return }
        let side: Float = platform.offset >= 0 ? 1 : -1
        func back(_ platform: LaidPlatform, _ path: Map3DStreetLife.Path) -> Map3DPoint {
            let at = path.at(path.length / 2), side: Float = platform.offset >= 0 ? 1 : -1
            return at.point + at.right * (platform.offset + side * platform.width / 2)
        }
        var partner: Int?
        if platform.island {
            let here = back(platform, line)
            partner = all.indices.first { other in
                guard other != index, all[other].station == platform.station, all[other].island,
                      all[other].structure == platform.structure, let path = Map3DStreetLife.Path(all[other].line) else { return false }
                let there = back(all[other], path)
                return abs(there.x - here.x) + abs(there.z - here.z) < 1 && abs(there.y - here.y) < 0.3
            }
            // The other half draws it.
            if let partner, partner < index { return }
        }
        let island = partner != nil
        let offset = island ? platform.offset + side * platform.width / 2 : platform.offset
        let across = island ? (platform.width + all[partner!].width) / 7.8 : min(platform.width, 7) / Self.platformWidth
        let units = Old.units(length: path.length, share: 1)
        let centre = path.at(path.length / 2).point
        // Decision 1043: none under a building over the tracks (its stairs
        // and columns stand there), a closing post before it.
        let from = line.length * (1 - share) / 2
        let hall = state.stations.overtracks[platform.station]?.keepOut[index]
        let kept = (0..<units.count).map { unit in
            hall.map { from + units.step * Float(unit + 1) <= $0.lowerBound || from + units.step * Float(unit) >= $0.upperBound } ?? true
        }
        target = .near
        mesh(at: centre) { mesh in
            for unit in 0..<units.count where kept[unit] {
                let a = path.at(units.step * Float(unit)), b = path.at(units.step * Float(unit + 1))
                let along = Map3DPoint(b.point.x - a.point.x, 0, b.point.z - a.point.z)
                let last = unit == units.count - 1 || !kept[unit + 1]
                let piece = Old.placed(Old.canopyUnit(island: island, last: last), alongShift: -Old.canopyUnit / 2,
                                       along: units.stretch, across: across, trackLeft: side > 0)
                let foot = (a.point + b.point) * 0.5 + (a.right + b.right) * (offset / 2) + Map3DPoint(0, Self.platformHeight, 0)
                mesh.append(piece, at: foot, forward: along)
            }
        }
        target = .far
        mesh(at: centre) { mesh in
            mesh.addRibbon(along: middle, width: (island ? Old.islandCanopyWidth : Old.sideCanopyWidth) * across,
                           offset: offset, lift: Self.canopyHeight, depth: 0.3,
                           top: Map3DPalette.canopy, side: Map3DPalette.canopy, topPaint: Self.metal)
        }
    }

    /// `station`'s building: beside its platforms on the side with less
    /// other track, its back a metre past the farthest of them, or over
    /// the middle of its underground platforms. Close up the kit's model
    /// with its shadow, far off a box. The cells it stands on.
    private mutating func addHouse(_ station: Map3DStationKit.Station, id: StationID, platforms: [LaidPlatform],
                                   middle: (point: Map3DPoint, along: Map3DPoint, right: Map3DPoint),
                                   frame: RealWorldFrame? = nil) -> Set<Map3DScene.ChunkKey> {
        var kit = StationKitBuilder()
        let gameStation = world.station(id: id)
        // Review L19, P3-17: its name boards say the game's station's name.
        kit.gameName = gameStation?.name
        kit.japanese = look.buildings == .japan
        kit.finnish = look.buildings == .nordic
        kit.rovaniemiMainStation = kit.finnish && Map3DRovaniemiStationWinter.isMainStation(
            at: (x: originX + Double(middle.point.x) * Self.metre, y: originY + Double(middle.point.z) * Self.metre),
            frame: frame, name: kit.gameName)
        kit.hongKong = look.buildings == .hongKong
        kit.commerce = gameStation?.commerce
        kit.terminus = Map3DTerminalHall.isTerminus(id, in: world)
        kit.house(station, expansion: gameStation?.expansion)
        guard let bounds = kit.mesh.bounds else { return [] }
        let depth = bounds.max.x - bounds.min.x, wide = bounds.max.z - bounds.min.z
        // Decision 1772 & 1779: when a studio station declares its real building's
        // geographic centre, determine which side of `middle.right` the real
        // building lies on relative to the catalog station point (invariant to
        // track direction and to which platform is longest on wide interchange
        // yards) and use that side whenever clear of other tracks
        // (`blocked == 0`), falling back to the default `[-1, 1]` choice otherwise.
        // Stations with `alignsAlongRealHouse` also try sliding along the laid
        // platforms towards the real building centre when every corner clears
        // every open track by at least structure gauge half-width (2.2 m).
        let studio = Map3DStudioStation(rawValue: station.id)
        var preferred: (forward: Map3DPoint, back: Map3DPoint)?
        if let frame, !platforms.isEmpty, let own = studio, let target = own.realHouseCoordinate {
            let stationPlace = frame.worldPosition(latitude: station.latitude, longitude: station.longitude)
            let targetPlace = frame.worldPosition(latitude: target.latitude, longitude: target.longitude)
            let targetPoint = point(x: targetPlace.x, y: targetPlace.y, height: 0)
            let offset = targetPoint - point(x: stationPlace.x, y: stationPlace.y, height: 0)
            let lateral = offset.dot(middle.right)
            if lateral != 0 {
                let preferredSide: Float = lateral > 0 ? 1 : -1
                if own.alignsAlongRealHouse,
                   let aligned = alignedBeside(depth: depth, wide: wide, platforms: platforms, middle: middle,
                                               side: preferredSide, target: targetPoint) {
                    preferred = aligned
                } else {
                    let candidate = bestBeside(depth: depth, wide: wide, platforms: platforms, middle: middle, sides: [preferredSide])
                    if candidate.blocked == 0 {
                        preferred = (candidate.forward, candidate.back)
                    }
                }
            }
        }
        let (forward, back) = preferred ?? besidePlatforms(depth: depth, wide: wide, platforms: platforms, middle: middle)
        // The building's back on `back`, its middle across it there.
        let shift = Map3DPoint(-bounds.min.x, 0, -(bounds.min.z + bounds.max.z) / 2)
        var moved = Map3DMesh()
        moved.append(kit.mesh, at: shift, forward: Map3DPoint(1, 0, 0))
        var foot = Map3DPoint(back.x, drawnGround(x: back.x, z: back.z), back.z)
        // Decision 1337: a station whose studio building keeps the kit's
        // grounds stands on the highest of the drawn ground under its
        // outline, on a plinth down to the lowest (as LANDMARK-PLINTH),
        // not sunk into the 64 m grid's slope on its higher side.
        let plinth = Map3DStudioStation(rawValue: station.id)?.keepsKitForecourt == true
            ? drawnGroundRange(foot: foot, forward: forward, depth: depth, wide: wide) : nil
        if let plinth { foot.y = plinth.upperBound }
        let centre = foot + forward * (depth / 2)
        // Decision 722: the building nearer its own colours than the
        // city round it (``Map3DStationKit/houseLook``), so in the look
        // here and added after the chunk's, as the exterior studies are.
        var near = Map3DMesh(), far = Map3DMesh()
        if let plinth {
            // Its top inside the forecourt's slab (0 to 0.2 m), its foot under the lowest ground.
            let base = Map3DPoint(centre.x, plinth.lowerBound - 0.1, centre.z), height = foot.y - plinth.lowerBound + 0.2
            near.addBox(base: base, forward: forward, length: depth, width: wide, height: height, top: Map3DPalette.plaza, side: Map3DPalette.plaza)
            far.addBox(base: base, forward: forward, length: depth, width: wide, height: height, top: Map3DPalette.plaza, side: Map3DPalette.plaza)
        }
        near.append(moved, at: foot, forward: forward)
        if let own = Map3DStudioStation(rawValue: station.id) {
            // Decision 929: its own far version, placed as the near
            // (decision 945: before the `halt` and `regional` profiles',
            // since Hexing and Neiwan are halts).
            var farKit = StationKitBuilder()
            farKit.studioStation(own, far: true)
            var farMoved = Map3DMesh()
            farMoved.append(farKit.mesh, at: shift, forward: Map3DPoint(1, 0, 0))
            far.append(farMoved, at: foot, forward: forward)
        } else if station.profile == .regional || station.profile == .halt {
            // Decision 899: the studio's far versions, placed as the near.
            var farKit = StationKitBuilder()
            farKit.japanese = kit.japanese
            farKit.finnish = kit.finnish
            farKit.rovaniemiMainStation = kit.rovaniemiMainStation
            farKit.hongKong = kit.hongKong
            farKit.commerce = kit.commerce
            farKit.terminus = kit.terminus
            farKit.genericHouse(station, expansion: gameStation?.expansion, far: true)
            var farMoved = Map3DMesh()
            farMoved.append(farKit.mesh, at: shift, forward: Map3DPoint(1, 0, 0))
            far.append(farMoved, at: foot, forward: forward)
        } else {
            let colours = Map3DStationKit.farColours(station.profile)
            far.addBox(base: centre, forward: forward, length: depth, width: wide, height: max(bounds.max.y * 0.8, 1),
                       top: colours.roof, side: colours.wall)
        }
        Map3DLook.restyle(&near, keeping: keptColours, strength: Map3DStationKit.houseLook)
        Map3DLook.restyle(&far, keeping: keptColours, strength: Map3DStationKit.houseLook)
        let key = key(of: centre)
        if !isCoarse(key) {
            ownColourNear[key, default: Map3DMesh()].append(near)
            state.stations.houseTriangleCount += near.triangleCount
        }
        ownColourFar[key, default: Map3DMesh()].append(far)
        target = .near
        addShadow(centre: centre, forward: forward, length: depth, width: wide, spread: 3, darkness: 0.3)
        target = .far
        // The cells under its footprint.
        let right = forward.cross(.up)
        let corners = [(-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)].map { centre + forward * (Float($0.0) * depth) + right * (Float($0.1) * wide) }
        let cell = Double(Land.cellLength)
        func index(_ value: Float, _ origin: Double) -> Int { Int(((origin + Double(value) * Self.metre) / cell).rounded(.down)) }
        let columns = corners.map { index($0.x, originX) }, rows = corners.map { index($0.z, originY) }
        var cells = Set<Map3DScene.ChunkKey>()
        for row in rows.min()!...rows.max()! { for column in columns.min()!...columns.max()! { cells.insert(Map3DScene.ChunkKey(column: column, row: row)) } }
        state.stations.houseFootprints.append(corners)
        if let frame, let own = studio { registerExcludedRealFootprints(of: own, frame: frame) }
        // Decision 322: the shop street on the plaza they leave.
        state.stations.shopStreets.append((station, centre, forward, depth, wide, cells))
        // WINTER-LIGHTS-2: the lights on the building's own front.
        let strings = Map3DWinterLights.strings(on: kit.mesh).map { foot + forward * ($0.x + shift.x) + right * ($0.z + shift.z) + Map3DPoint(0, $0.y, 0) }
        state.stations.stationFronts.append((centre, forward, depth, wide, bounds.max.y, Self.isBig(station) || platforms.count >= Map3DWinterLights.bigPlatforms, strings))
        // Decision 331: a big station's commercial kit, later.
        if Self.isBig(station) { state.stations.bigStations.append((centre, forward, depth)) }
        return cells
    }

    /// Decision 1337: the drawn ground under a building `depth` deep
    /// (along `forward` from `foot`, the middle of its back) and `wide`,
    /// lowest to highest, on a grid of about two metres.
    mutating func drawnGroundRange(foot: Map3DPoint, forward: Map3DPoint, depth: Float, wide: Float) -> ClosedRange<Float> {
        let right = forward.cross(.up), across = max(1, Int((depth / 2).rounded(.up))), along = max(1, Int((wide / 2).rounded(.up)))
        var low = Float.infinity, high = -Float.infinity
        for i in 0...across {
            for j in 0...along {
                let p = foot + forward * (depth * Float(i) / Float(across)) + right * (wide * (Float(j) / Float(along) - 0.5))
                let h = drawnGround(x: p.x, z: p.z)
                low = min(low, h)
                high = max(high, h)
            }
        }
        return low...high
    }

    /// Decision 1043: whether `station`'s own building would stand beside
    /// its `platforms` with no other track where it stands.
    func roomBeside(_ station: Map3DStationKit.Station, id: StationID, platforms: [LaidPlatform],
                    middle: (point: Map3DPoint, along: Map3DPoint, right: Map3DPoint)) -> Bool {
        var kit = StationKitBuilder()
        let gameStation = world.station(id: id)
        kit.japanese = look.buildings == .japan
        kit.commerce = gameStation?.commerce
        kit.terminus = Map3DTerminalHall.isTerminus(id, in: world)
        kit.house(station, expansion: gameStation?.expansion)
        guard let bounds = kit.mesh.bounds else { return true }
        return bestBeside(depth: bounds.max.x - bounds.min.x, wide: bounds.max.z - bounds.min.z, platforms: platforms, middle: middle).blocked == 0
    }

    /// Where a building `depth` deep (across the line) and `wide` long
    /// (along it) stands beside `platforms`: the way it faces out from
    /// them (`forward`) and the middle of its back (`back`), on the side
    /// with less other track, a metre past the farthest platform or the
    /// track just beyond it; over the middle when there are none.
    /// Decision 837: on one of `sides` only (−1 left of the line, 1 right).
    func besidePlatforms(depth: Float, wide: Float, platforms: [LaidPlatform],
                         middle: (point: Map3DPoint, along: Map3DPoint, right: Map3DPoint),
                         sides: [Float] = [-1, 1]) -> (forward: Map3DPoint, back: Map3DPoint) {
        let best = bestBeside(depth: depth, wide: wide, platforms: platforms, middle: middle, sides: sides)
        return (best.forward, best.back)
    }

    /// Decision 1779: structure gauge half-width (metres) used when checking
    /// whether an along-track aligned studio station clears every open track.
    private static let alignedHouseTrackClearance: Float = 2.2

    /// Decision 1779: registers extra real station building footprints in
    /// ``StationState/houseFootprints`` (as ``addStationExterior(_:snapshot:frame:)``
    /// does) so ``outlining(_:)`` records them in ``StationState/stationOutlines``
    /// and the base map never redraws a second station building beside the model.
    private mutating func registerExcludedRealFootprints(of own: Map3DStudioStation, frame: RealWorldFrame) {
        for polygon in own.excludedRealStationFootprints where polygon.count >= 3 {
            let outline = polygon.map { coord -> Map3DPoint in
                let place = frame.worldPosition(latitude: coord.latitude, longitude: coord.longitude)
                return point(x: place.x, y: place.y, height: 0)
            }
            state.stations.houseFootprints.append(Map3DStationExterior.rectangle(round: outline))
        }
    }

    /// Decision 1779: slides a studio building along `middle.along` towards
    /// `target` on `side` (`+1` or `-1`), returning that placement only when
    /// `blocked == 0` and every corner stays at least ``alignedHouseTrackClearance``
    /// from every open track (both laid and background real-line tracks).
    private func alignedBeside(depth: Float, wide: Float, platforms: [LaidPlatform],
                               middle: (point: Map3DPoint, along: Map3DPoint, right: Map3DPoint),
                               side: Float, target: Map3DPoint) -> (forward: Map3DPoint, back: Map3DPoint)? {
        let half = platforms.compactMap { Map3DStreetLife.Path($0.line)?.length }.max().map { $0 / 2 } ?? 0
        let rawAlong = (target - middle.point).dot(middle.along)
        let slide = min(max(rawAlong, -max(half, 1)), max(half, 1))
        let candidate = bestBeside(depth: depth, wide: wide, platforms: platforms, middle: middle,
                                   sides: [side], slides: [slide])
        guard candidate.blocked == 0 else { return nil }
        let forward = candidate.forward
        let right = forward.cross(.up)
        let centre = Map3DPoint(candidate.back.x, 0, candidate.back.z) + forward * (depth / 2)
        let corners = [(-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)].map {
            centre + forward * (Float($0.0) * depth) + right * (Float($0.1) * wide)
        }
        guard isFootprintClearOfTracks(corners, clearance: Self.alignedHouseTrackClearance) else { return nil }
        return (candidate.forward, candidate.back)
    }

    /// Decision 1884: whether the convex `outline` keeps clear of the open
    /// track (4 m, as ``isClearOfTrack(_:)``) and of every platform out of a
    /// tunnel (a metre).
    func isClearOfOpenTrack(_ outline: [Map3DPoint]) -> Bool {
        isFootprintClearOfTracks(outline, clearance: 4) && !state.platforms.laidPlatforms.contains { platform in
            let reach = abs(platform.offset) + platform.width / 2 + 1
            return platform.structure != .tunnel && zip(platform.line, platform.line.dropFirst()).contains { a, b in
                Self.inside(a, [outline]) || outline.indices.contains { at in
                    let c = outline[at], d = outline[(at + 1) % outline.count]
                    return StationOutline.cross(a, b, c, d) || Self.distance(c, a, b) < reach || Self.distance(a, c, d) < reach
                        || Self.distance(b, c, d) < reach
                }
            }
        }
    }

    /// Decision 1779: whether the convex horizontal footprint `corners` keeps at
    /// least `clearance` metres from every non-tunnel track segment and neither
    /// crosses nor encloses one.
    private func isFootprintClearOfTracks(_ corners: [Map3DPoint], clearance: Float) -> Bool {
        guard corners.count >= 3 else { return true }
        let openLines: [[Map3DPoint]] = state.track.trackLines.compactMap { $0.kind == .tunnel ? nil : $0.points }
            + state.realTrains.realTrackLines
        for line in openLines where line.count >= 2 {
            for (a, b) in zip(line, line.dropFirst()) {
                if Self.inside(a, [corners]) || Self.inside(b, [corners]) { return false }
                for i in corners.indices {
                    let c = corners[i], d = corners[(i + 1) % corners.count]
                    if StationOutline.cross(a, b, c, d)
                        || Self.distance(c, a, b) < clearance
                        || Self.distance(a, c, d) < clearance
                        || Self.distance(b, c, d) < clearance {
                        return false
                    }
                }
            }
        }
        return true
    }

    /// ``besidePlatforms(depth:wide:platforms:middle:sides:)``'s choice
    /// and how many points of other track lie where the building stands
    /// there (decision 1043: none when there is room beside them).
    func bestBeside(depth: Float, wide: Float, platforms: [LaidPlatform],
                    middle: (point: Map3DPoint, along: Map3DPoint, right: Map3DPoint),
                    sides: [Float] = [-1, 1],
                    slides customSlides: [Float]? = nil) -> (forward: Map3DPoint, back: Map3DPoint, blocked: Int) {
        if platforms.isEmpty {
            let forward = middle.right
            return (forward, middle.point - forward * (depth / 2), 0)
        }
        // How far each side the platforms and their track reach from
        // the middle, and how much other track lies where the
        // building would stand.
        func reach(_ side: Float, of across: (LaidPlatform) -> [Float]) -> Float {
            platforms.map { platform -> Float in
                guard let path = Map3DStreetLife.Path(platform.line) else { return 0 }
                let at = path.at(path.length / 2)
                return across(platform).map { (at.point + at.right * $0 - middle.point).dot(middle.right) * side }.max() ?? 0
            }.max() ?? 0
        }
        func reach(_ side: Float) -> Float {
            reach(side) { [$0.offset - $0.width / 2, $0.offset + $0.width / 2, -2.5, 2.5] }
        }
        // Whether a platform, not its track, is outermost that way: the
        // building then opens onto it, as most stations' do.
        func opensOnto(_ side: Float) -> Bool {
            reach(side) { [$0.offset - $0.width / 2, $0.offset + $0.width / 2] } >= reach(side) { _ in [-2.5, 2.5] }
        }
        // How far the track points within `from` to `to` metres of
        // `anchor` that way lie, beside the building's length.
        func farthest(_ side: Float, from: Float, to: Float, at anchor: Map3DPoint) -> [Float] {
            state.track.trackLines.flatMap { line in
                line.points.compactMap { p -> Float? in
                    let d = p - anchor, across = d.dot(middle.right) * side, along = abs(d.dot(middle.along))
                    return across > from && across < to && along < wide / 2 + 4 ? across : nil
                }
            }
        }
        // Past the platforms, and past any track just beyond them
        // (a through track with no platform of its own).
        func clear(_ side: Float, at anchor: Map3DPoint) -> Float {
            var edge = reach(side)
            for _ in 0..<6 {
                guard let next = farthest(side, from: edge - 0.1, to: edge + 5, at: anchor).max() else { break }
                edge = next + 2.5
            }
            return edge + 1
        }
        // Each side, at the middle or slid along the platform (where
        // another line crosses at the middle): the least other track
        // where it would stand, then opening onto a platform, then
        // the least slid, then the left.
        let half = platforms.compactMap { Map3DStreetLife.Path($0.line)?.length }.max().map { $0 / 2 } ?? 0
        let slides = customSlides ?? [Float(0), 1, -1, 2, -2].map { $0 * (wide / 2 + 4) }.filter { abs($0) <= max(half, 1) }
        let choices = slides.flatMap { slide in
            sides.map { side in
                let anchor = middle.point + middle.along * slide, edge = clear(side, at: anchor)
                return (side: side, slide: slide, edge: edge, blocked: farthest(side, from: edge, to: edge + depth, at: anchor).count,
                        shut: opensOnto(side) ? 0 : 1)
            }
        }
        let best = choices.min { ($0.blocked, $0.shut, abs($0.slide), $0.side) < ($1.blocked, $1.shut, abs($1.slide), $1.side) }!
        let forward = middle.right * best.side
        return (forward, middle.point + middle.along * best.slide + forward * best.edge, best.blocked)
    }

    /// Plans surface-level exits and `ground_cutout_xy` stairwell cuts for
    /// underground-only stations before ``addGround(water:lots:clearOf:)`` runs,
    /// avoiding surface tracks and levelling across 64 m sloped terrain (decision 1241).
    mutating func planUndergroundExits(_ snapshot: RailwaySnapshot, frame: RealWorldFrame?) {
        var tunnelByStation: [StationID: [[Map3DPoint]]] = [:]
        var nonTunnelStations = Set<StationID>()
        for platform in snapshot.platforms where platform.points.count > 1 {
            let sid = platform.platform.station
            if platform.structure == .tunnel {
                if platform.points.contains(where: { contains(x: Double($0.x), y: Double($0.y)) }) {
                    tunnelByStation[sid, default: []].append(platform.points.map { point($0) + Self.lifted })
                }
            } else {
                nonTunnelStations.insert(sid)
            }
        }
        guard !tunnelByStation.isEmpty else { return }

        // Collect non-tunnel track points directly from `snapshot.edges` for track clearance.
        var surfaceTrackPoints: [Map3DPoint] = []
        for entry in snapshot.edges {
            for span in entry.edge.sectionSpans where span.kind != .tunnel && span.end > span.start {
                for pt in entry.geometry.points(from: span.start, to: span.end) {
                    surfaceTrackPoints.append(point(pt) + Self.lifted)
                }
            }
        }

        var plannedExits: [StationID: [UndergroundState.PlannedExit]] = [:]
        var cutouts: [(ring: [Map3DBaseMap.Point], floor: Float, along: Map3DPoint)] = []
        for id in tunnelByStation.keys.sorted() where !nonTunnelStations.contains(id) {
            guard let gameStation = world.station(id: id), !gameStation.isDepot, !gameStation.isSignal,
                  let lines = tunnelByStation[id],
                  let longest = lines.compactMap(Map3DStreetLife.Path.init).max(by: { $0.length < $1.length }) else { continue }
            let mid = longest.at(longest.length / 2)
            let worldPos = (x: originX + Double(mid.point.x) * Self.metre, y: originY + Double(mid.point.z) * Self.metre)
            let recipe = Map3DStationKit.recipe(for: id, at: worldPos, layout: .underground, frame: frame)
            guard recipe.profile != .lightRail else { continue }
            let extra = gameStation.expansion?.rawValue ?? 0
            // Decision 1884: 美麗島's own entrances (``addFormosaEntrances(frame:)``).
            var exits = recipe.profile == .formosa ? [] : planExitsForStation(id: id, path: longest, extra: extra, surfaceTrackPoints: surfaceTrackPoints)
            if recipe.profile == .centralPark, let frame { exits.removeAll { isCentralParkExit($0.point, frame: frame) } }
            plannedExits[id] = exits
            for exit in exits {
                let along = Map3DPoint(exit.forward.x, 0, exit.forward.z).normalized ?? Map3DPoint(1, 0, 0)
                let left = Map3DPoint.up.cross(along)
                let cut = Map3DOldUndergroundStation.entranceGroundCutout
                let corners = [
                    exit.point + along * cut.minX + left * cut.minY,
                    exit.point + along * cut.maxX + left * cut.minY,
                    exit.point + along * cut.maxX + left * cut.maxY,
                    exit.point + along * cut.minX + left * cut.maxY,
                ]
                cutouts.append((corners.map { Map3DBaseMap.Point(x: Double($0.x), z: Double($0.z)) }, exit.point.y - 2.5, along))
            }
        }
        state.underground.exits = plannedExits
        state.underground.exitCuts = Map3DTrenches(cutouts: cutouts)
    }

    /// Decision 2385: whether a plain exit at `exit` would stand where
    /// 中央公園's Exit 1 does, which is a landmark of its own: within 3 m of
    /// its outline's box.
    private func isCentralParkExit(_ exit: Map3DPoint, frame: RealWorldFrame) -> Bool {
        let landmark = Map3DCentralParkEntrance.registration
        let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let middle = point(x: place.x, y: place.y, height: 0)
        return abs(exit.x - middle.x) < landmark.size.x / 2 + 3 && abs(exit.z - middle.z) < landmark.size.y / 2 + 3
    }

    private mutating func planExitsForStation(id: StationID, path: Map3DStreetLife.Path, extra: Int,
                                              surfaceTrackPoints: [Map3DPoint]) -> [UndergroundState.PlannedExit] {
        var slots: [(share: Float, sign: Float)] = [(1 / 6, -1), (5 / 6, 1)]
        if extra >= 1 { slots += [(Float(1) / 3, Float(1)), (Float(2) / 3, Float(-1))] }
        if extra >= 2 { slots += [(Float(0.5), Float(1)), (Float(0.5), Float(-1))] }

        let boxes = state.underground.undergroundStations.boxes.filter { $0.station == id }
        let stationPlatforms = state.underground.undergroundStations.platforms.filter { $0.station == id }
        let fallbackRailsY = stationPlatforms.first?.line.first?.y ?? (path.at(path.length * 0.5).point.y)
        let boxRailsY = boxes.first.map { $0.path[$0.path.count / 2].y } ?? fallbackRailsY
        let isVaultCandidate = boxes.first.map { ($0.right - $0.left) >= 14.5 && $0.platforms.count >= 2 } ?? false

        func isTrackClear(footXZ: Map3DPoint, forward: Map3DPoint, ground: Float) -> Bool {
            guard !surfaceTrackPoints.isEmpty else { return true }
            let left = Map3DPoint.up.cross(forward)
            let mid = footXZ + forward * (-2.5)
            for pt in surfaceTrackPoints where abs(pt.y - ground) < 5.0 {
                let d = pt - mid
                if abs(d.dot(forward)) <= 4.5 && abs(d.dot(left)) <= 3.5 {
                    return false
                }
            }
            return true
        }

        var result: [UndergroundState.PlannedExit] = []
        for (share, sign) in slots {
            let at = path.at(path.length * share)
            // `-X` is the street entry away from middle; `+X` descends towards middle.
            let forward = (at.along * (-sign)).normalized ?? Map3DPoint(1, 0, 0)
            let left = Map3DPoint.up.cross(forward)

            var chosenOut: Float = 8.0 * sign
            for candidate in [Float(8.0) * sign, Float(10.5) * sign, Float(13.0) * sign, Float(-8.0) * sign] {
                let pt = at.point + at.right * candidate
                let g = drawnGround(x: pt.x, z: pt.z)
                if isTrackClear(footXZ: pt, forward: forward, ground: g) {
                    chosenOut = candidate
                    break
                }
            }

            let baseXZ = at.point + at.right * chosenOut
            let pav = Map3DOldUndergroundStation.entrancePavilionBounds
            let sampleOffsets: [(Float, Float)] = [
                (pav.minX, pav.minY), (pav.minX, pav.maxY),
                (-2.5, pav.minY), (-2.5, pav.maxY),
                (pav.maxX, pav.minY), (pav.maxX, pav.maxY),
                (pav.minX, 0), (pav.maxX, 0),
            ]
            let samples = sampleOffsets.map { dx, dy in
                let p = baseXZ + forward * dx + left * dy
                return drawnGround(x: p.x, z: p.z)
            }
            let entryPt = baseXZ + forward * pav.minX
            let entryGround = drawnGround(x: entryPt.x, z: entryPt.z)
            let footing = Map3DOldUndergroundStation.streetFooting(around: samples, atEntry: entryGround)
            let foot = Map3DPoint(baseXZ.x, footing.streetGround, baseXZ.z)

            let cover = footing.streetGround - boxRailsY
            let targetFloorY = (isVaultCandidate && cover >= 13.0)
                ? (boxRailsY - Map3DOldUndergroundStation.domeRailLocalZ + 7.76)
                : (boxRailsY + Self.platformHeight)
            let depth = max(5.0, min(25.0, footing.streetGround - targetFloorY))

            result.append(UndergroundState.PlannedExit(
                point: foot, forward: forward, depth: depth,
                skirtDrop: footing.skirtDrop, entryDrop: footing.entryDrop
            ))
        }
        return result
    }

    /// An underground station's exits at street level, a viaduct's stair
    /// entrances beside it, 美麗島's glass entrances (中央公園's roof is a
    /// landmark, ``Map3DCentralParkEntrance``); a light-rail stop has its
    /// canopies alone.
    private mutating func addEntrances(_ station: Map3DStationKit.Station, id: StationID, platforms: [LaidPlatform], path: Map3DStreetLife.Path,
                                       middle: (point: Map3DPoint, along: Map3DPoint, right: Map3DPoint), frame: RealWorldFrame?) {
        guard station.profile != .lightRail else { return }
        let extra = world.station(id: id)?.expansion?.rawValue ?? 0
        var pieces: [(mesh: Map3DMesh, at: Map3DPoint, forward: Map3DPoint)] = []
        func part(_ part: Map3DStationKit.Part) -> Map3DMesh {
            var kit = StationKitBuilder()
            kit.part(part)
            return kit.mesh
        }
        switch station.profile {
        case .elevated:
            // At the middle, a stair entrance each way beside the viaduct;
            // decision 506, later: an expanded station one more pair per
            // level, further along.
            let out = (platforms.map { abs($0.offset) + $0.width / 2 }.max() ?? Self.platformEdge) + 3
            for sign: Float in [-1, 1] {
                for level in 0...extra {
                    // 12 m from the middle, then 36 m the other way, then 60 m.
                    let along = sign * (12 + Float(level) * 24) * (level % 2 == 0 ? 1 : -1)
                    pieces.append((part(.stairHead), middle.point + middle.along * along + middle.right * (sign * out), middle.along * sign))
                }
            }
        default:
            // Decision 1241: r4 modular glass underground entrances (near and far
            // in station colours) grounded smoothly onto 64 m sloped terrain.
            // Decision 1884: 美麗島's are its own four, where the real ones
            // are; the general ones would stand in its crossroads. Decision
            // 1998: the scene has laid them already, and lays none twice.
            if station.profile == .formosa, let frame {
                addFormosaEntrances(frame: frame)
                break
            }
            let planned = state.underground.exits[id] ?? planExitsForStation(
                id: id, path: path, extra: extra,
                surfaceTrackPoints: state.track.trackLines.filter { $0.kind != .tunnel }.flatMap(\.points)
            )
            for exit in planned {
                let along = Map3DPoint(exit.forward.x, 0, exit.forward.z).normalized ?? Map3DPoint(1, 0, 0)
                let left = Map3DPoint.up.cross(along)
                var nearMesh = Map3DMesh()
                var farMesh = Map3DMesh()
                Map3DOldUndergroundStation.appendEntrance(
                    depth: exit.depth, far: false, skirtDrop: exit.skirtDrop, entryDrop: exit.entryDrop,
                    to: &nearMesh, at: exit.point, forward: along, left: left
                )
                Map3DOldUndergroundStation.appendEntrance(
                    depth: exit.depth, far: true, skirtDrop: exit.skirtDrop, entryDrop: exit.entryDrop,
                    to: &farMesh, at: exit.point, forward: along, left: left
                )
                Map3DLook.restyle(&nearMesh, keeping: keptColours, strength: Map3DStationKit.houseLook)
                Map3DLook.restyle(&farMesh, keeping: keptColours, strength: Map3DStationKit.houseLook)
                let key = key(of: exit.point)
                if !isCoarse(key) {
                    ownColourNear[key, default: Map3DMesh()].append(nearMesh)
                }
                ownColourFar[key, default: Map3DMesh()].append(farMesh)

                let canopyCenter = exit.point + along * (-2.5)
                addExitBikeRack(exit: canopyCenter, forward: along * -1, width: 2.0, length: 5.0)
                for ySide: Float in [-1.05, 1.05] {
                    state.stations.exitLights.append((canopyCenter + left * ySide + Map3DPoint(0, 2.75, 0), along))
                }
            }
        }
        for piece in pieces {
            let foot = Map3DPoint(piece.at.x, drawnGround(x: piece.at.x, z: piece.at.z), piece.at.z)
            target = .near
            mesh(at: foot) { $0.append(piece.mesh, at: foot, forward: piece.forward) }
            // Decision 949: a bicycle rack beside some of them, away from
            // the track (each exit's right).
            if let bounds = piece.mesh.bounds {
                addExitBikeRack(exit: foot, forward: piece.forward, width: 2 * max(-bounds.min.z, bounds.max.z),
                                length: 2 * max(-bounds.min.x, bounds.max.x))
            }
            // WINTER-LIGHTS-2: the lights along an exit's canopy.
            let along = Map3DPoint(piece.forward.x, 0, piece.forward.z).normalized ?? Map3DPoint(1, 0, 0), right = along.cross(.up)
            for string in Map3DWinterLights.exitStrings {
                state.stations.exitLights.append((foot + along * string.x + right * string.z + Map3DPoint(0, string.y, 0), along))
            }
        }
    }
}

/// MRT-SHELL-CLEAR-OUTLINE: a station building's outline seen from above,
/// a convex quadrilateral (a shell's, a kit house's, a depot shed's
/// corners) pushed `margin` metres out at each side.
struct StationOutline: Sendable, Equatable {
    let corners: [Map3DPoint]
    let minX: Float, minZ: Float, maxX: Float, maxZ: Float

    init(_ footprint: [Map3DPoint], margin: Float) {
        let count = footprint.count
        corners = footprint.indices.map { at in
            let corner = footprint[at], before = footprint[(at + count - 1) % count], after = footprint[(at + 1) % count]
            let out = ((corner - before).normalized ?? .zero) + ((corner - after).normalized ?? .zero)
            return Map3DPoint(corner.x + out.x * margin, 0, corner.z + out.z * margin)
        }
        minX = corners.map(\.x).min() ?? 0
        minZ = corners.map(\.z).min() ?? 0
        maxX = corners.map(\.x).max() ?? 0
        maxZ = corners.map(\.z).max() ?? 0
    }

    /// Whether `ring` (any simple outline) and this one overlap: a corner
    /// of either inside the other, or two of their sides crossing.
    func overlaps(_ ring: [Map3DPoint]) -> Bool {
        guard ring.contains(where: { $0.x >= minX }), ring.contains(where: { $0.x <= maxX }),
              ring.contains(where: { $0.z >= minZ }), ring.contains(where: { $0.z <= maxZ }) else { return false }
        if ring.contains(where: { Map3DScene.Builder.inside($0, [corners]) }) { return true }
        if corners.contains(where: { Map3DScene.Builder.inside($0, [ring]) }) { return true }
        for (i, a) in ring.enumerated() {
            let b = ring[(i + 1) % ring.count]
            for (j, c) in corners.enumerated() where Self.cross(a, b, c, corners[(j + 1) % corners.count]) { return true }
        }
        return false
    }

    /// Whether the sides `a`–`b` and `c`–`d` cross, across the ground.
    static func cross(_ a: Map3DPoint, _ b: Map3DPoint, _ c: Map3DPoint, _ d: Map3DPoint) -> Bool {
        func side(_ p: Map3DPoint, _ q: Map3DPoint, _ r: Map3DPoint) -> Float { (q.x - p.x) * (r.z - p.z) - (q.z - p.z) * (r.x - p.x) }
        let d1 = side(c, d, a), d2 = side(c, d, b), d3 = side(a, b, c), d4 = side(a, b, d)
        return (d1 > 0) != (d2 > 0) && (d3 > 0) != (d4 > 0)
    }
}
