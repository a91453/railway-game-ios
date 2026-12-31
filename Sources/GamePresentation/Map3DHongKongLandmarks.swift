import Foundation
import GameCore
import Map3DMeshData

// Decision 791: Hong Kong's landmark towers on its 3D map. Their shapes
// are the Lands Department's surveyed models (3D Visualisation Map,
// non-textured individualised models), cut down and painted by the local
// studio in Blender (the author's studio asset library,
// `game-art-previews/docs/art/hk-landmarks-2026-11/revision-11/`);
// `tools/landmarks/glb_to_swift.py --legacy hongkong` writes them into
// `Map3DHongKongLandmarkMeshes.swift`. Decision 793 adds the bank
// headquarters at 1 Queen's Road Central, which the studio made again
// (and fixed in 793's later note: the same library,
// `hk-landmark-hsbc-fix-2026-12/revision-2/`);
// decision 798 the Convention and Exhibition Centre in Wan Chai, its
// curved roofs rebuilt piece by piece from the surveyed one (fixed in
// 798's later note: the same library,
// `hk-landmark-hkcec-fix-2026-12/revision-2/`). Decision 1339 replaces
// the other eight's meshes with the studio's repaired round
// (`hk-landmarks-fix-2026-12/revision-2/`), each where it stood; six of
// them were made again and are registered, the Tsim Sha Tsui Clock Tower
// (decision 2220, ``Map3DHKTSTClockTower``), the Cultural Centre
// (decision 2231, ``Map3DHKCulturalCentre``), Two IFC, The Center and
// the Bank of China Tower (decision 2253, ``Map3DHKTwoIFC``,
// ``Map3DHKTheCenter``, ``Map3DHKBankOfChinaTower``), and Central Plaza
// (decision 2390, ``Map3DHKCentralPlaza``). Decision
// 895: the registered landmarks (``Map3DLandmarkRegistration``, Fukuoka's
// since then) are placed here the same way, after these; Hong Kong's stay
// in this enum until they are made again.

/// Decision 791: the landmarks, each in its own metres (x east, y north,
/// z up, the middle of its footprint at the origin), stood where it is.
enum Map3DHongKongLandmark: String, CaseIterable, Sendable {
    case internationalCommerceCentre = "international-commerce-centre"
    case cheungKongCenter = "cheung-kong-center"
    case hsbcMainBuilding = "hsbc-main-building"
    case conventionCentre = "convention-centre"

    /// Where the middle of its footprint stands: the surveyed model's, from
    /// the Hong Kong 1980 Grid (`base/landmarks.json`).
    var latitude: Double {
        switch self {
        case .internationalCommerceCentre: 22.303338
        case .cheungKongCenter: 22.279541
        case .hsbcMainBuilding: 22.2802842
        case .conventionCentre: 22.2830975
        }
    }
    var longitude: Double {
        switch self {
        case .internationalCommerceCentre: 114.1602056
        case .cheungKongCenter: 114.1605384
        case .hsbcMainBuilding: 114.1595382
        case .conventionCentre: 114.1730512
        }
    }

    /// How high its foot stands above Principal Datum (metres), the
    /// surveyed model's: the International Commerce Centre stands on its
    /// podium, 29 m up.
    var baseHeight: Float {
        switch self {
        case .internationalCommerceCentre: 28.98
        case .cheungKongCenter: 7.32
        case .hsbcMainBuilding: 3.96
        case .conventionCentre: 3.99
        }
    }

    /// The colour of each of the brief's materials, in
    /// `tools/landmarks/glb_to_swift.py`'s `HONG_KONG` order: the city's
    /// building colours (`Map3DPalette`, and the old textures' colours in
    /// `tools/texture-palette/t003/`); only the gold is the landmarks' own.
    static let materialColours: [UInt32] = [
        Map3DPalette.paneSky,             // glassBlueGrey: reflective daylight sky curtain-wall glass
        Map3DPalette.cityConcreteWalls[5], // glassSilver
        Map3DPalette.dark,                // glassDark
        Map3DPalette.cityOfficeWalls[4],  // mullionWhite
        Map3DPalette.steel,               // steelGrey
        Map3DPalette.gold,                // goldBand (Central Plaza's, before decision 2390)
        Map3DPalette.cityOfficeWalls[3],  // podiumStone
        Map3DPalette.cityRoofs[1].color,  // roofGrey
        Map3DPalette.heritageBrick,       // brickRed
        Map3DPalette.concrete,            // graniteLight
        Map3DPalette.houseWalls[6].color, // tilePink: the houses' pink (#D9B9A2)
        Map3DPalette.tankSteel,           // mast
    ]

    /// Decision 817: the materials that are glass (blue-grey, silver and
    /// dark), lit at night.
    static let glassMaterials: Set<Int> = [0, 1, 2]

    /// The model in full close by, or the studio's far model.
    func model(full: Bool) -> LandmarkMesh {
        let name = rawValue + (full ? "" : "-far")
        guard let data = Map3DHongKongLandmarkMeshes.bytes(name),
              let mesh = Self.decoded(Array(data), full: full) else { return LandmarkMesh(full: full) }
        return mesh
    }

    /// Reads `tools/landmarks/glb_to_swift.py`'s encoding
    /// (``LandmarkMesh/decodedLandmark(_:full:palette:glass:bandedGlass:)``)
    /// in ``materialColours``.
    static func decoded(_ bytes: [UInt8], full: Bool) -> LandmarkMesh? {
        LandmarkMesh.decodedLandmark(bytes, full: full, palette: materialColours, glass: glassMaterials)
    }

    /// Half its footprint's length (east) and width (north) in `model`.
    static func body(of model: LandmarkMesh) -> (x: Float, y: Float) {
        let xs = model.vertices.map(\.x), ys = model.vertices.map(\.y)
        return (((xs.max() ?? 0) - (xs.min() ?? 0)) / 2, ((ys.max() ?? 0) - (ys.min() ?? 0)) / 2)
    }
}

/// Near and far representations of a landmark, guaranteeing both detail levels
/// at compile time without force-unwrapping a `[Bool: ...]` dictionary.
private struct LandmarkDetailPair<Value> {
    var near: Value
    var far: Value
}

extension Map3DScene.Builder {
    /// Decision 976: the ground the landmarks take, kept while the scene is
    /// built (``LayerStates/landmarks``).
    struct LandmarkState {
        /// Decision 791: the ground Hong Kong's landmarks stand on, where
        /// no footprint is drawn.
        var landmarkPlots: [PlacedSquare] = []
        /// OLD-PORT-AUDIT: the ground each of the cities' landmarks
        /// covers (``LandmarkPlan``), where no footprint is drawn.
        var landmarkPlans: [LandmarkPlan] = []
        /// Decision 2033: of those, the ones no tree or street furniture of
        /// the map's stands on (``Map3DLandmarkRegistration/clearsProps``).
        var propFreePlans: [LandmarkPlan] = []
        /// Decision 2079: the ground the landmarks take from the houses
        /// along the roads.
        var cover = LandmarkCover()
        /// Decision 879: the squares a model stands on in the place of one
        /// real building (Sun Moon Lake's pavilion): the footprint
        /// whose middle is within one is not drawn again, but counts as
        /// built, so the houses along the roads round it stay
        /// (``landmarkPlots`` keeps them off its cells).
        var replacedPlots: [PlacedSquare] = []
        /// Decision 1928: points inside the real buildings drawn though a
        /// landmark stands in them (``Map3DLandmarkRegistration/keeps``).
        var keptSpots: [Map3DPoint] = []
        /// Decision 1020: where each station landmark stands and whether
        /// it does, asked once of the whole network
        /// (``stationLandmarkPlace(_:snapshot:frame:)``).
        var stationPlaces: [String: StationLandmarkPlace] = [:]
        /// Decision 2162: the rail decks of the landmarks that stand
        /// (``railDecks(_:frame:)``), `nil` until asked.
        var railDecks: [PlacedRailDeck]?
        /// Decision 1109: how high each registered landmark that is no
        /// station stands (its ``LandmarkFooting/ground``), by its id,
        /// for what is laid to it (Ocean Park's cable car's rope at its
        /// stations, ``addOceanParkCableway(frame:)``).
        var placedGround: [String: Float] = [:]
        /// Decision 1113: Ocean Park's grounds, world points, whose own
        /// buildings are drawn in its colours (``Map3DOceanParkRides/grounds``).
        var oceanParkGrounds: [[(x: Double, y: Double)]] = []
        /// Decision 2054: the colours each landmark keeps out of the model
        /// look, by the one chunk it stands in, not in
        /// ``Map3DScene/Builder/keptColours``: a chunk built without the
        /// landmark's would draw them otherwise than the whole scene.
        var keptColours: [ChunkKey: Set<UInt32>] = [:]
    }

    /// Decision 2054: keeps `colours` out of the model look in the chunk
    /// `scene` is in only: that of a landmark standing there.
    mutating func keepLandmarkColours(_ colours: some Sequence<UInt32>, at scene: Map3DPoint) {
        state.landmarks.keptColours[key(of: scene), default: []].formUnion(colours)
        // Decision 2357: and as they were before the mark, for what else in
        // the chunk is of the same colours.
        state.landmarks.keptColours[key(of: scene), default: []].formUnion(colours.lazy.filter { $0 >> 24 == Map3DSkylineBeacons.mark }.map { $0 | 0xFF00_0000 })
    }

    /// Decision 2054: the colours the look leaves as they are in chunk
    /// `key`: the whole scene's and its own landmarks'.
    func keptColours(in key: ChunkKey) -> Set<UInt32> {
        guard let own = state.landmarks.keptColours[key] else { return keptColours }
        return keptColours.union(own)
    }

    /// Decision 791: Hong Kong's landmarks where they stand, and after
    /// them the registered ones (decision 895, ``Map3DLandmarkRegistry``),
    /// when the scene holds their middle and no track or platform but a
    /// tunnel's runs within their body: in full close by, the far model
    /// from afar. Unlike Taipei's they clear no 64 m cell (the towers of
    /// Central stand closer than that); the footprints their model stands
    /// on are left undrawn (``landmarkPlans``). Returns the names of those
    /// built (the enum's raw values, the registrations' ids).
    /// Decision 1020: a station landmark is not kept clear of the track
    /// but stands where `snapshot`'s track and platforms and the real
    /// lines' track keep clear of it
    /// (``stationLandmarkPlace(_:snapshot:frame:)``).
    @discardableResult
    mutating func addHongKongLandmarks(frame: RealWorldFrame, snapshot: RailwaySnapshot? = nil) -> Set<String> {
        typealias Placed = (id: String, latitude: Double, longitude: Double, baseHeight: Float, sink: Float, deck: Float?,
                            model: (Bool) -> LandmarkMesh, registration: Map3DLandmarkRegistration?)
        // Decision 1785: and the Taiwan extra pack's, while it is on
        // (empty, and nothing added, while off).
        let packLandmarks = TaiwanOverlayPackStore.activeLandmarkRegistrations().filter { landmark in
            landmark.map == ExtraMapPack.taiwanPlus.map
        }
        let registered = packLandmarks.isEmpty ? Map3DLandmarkRegistry.landmarks : Map3DLandmarkRegistry.landmarks + packLandmarks
        let landmarks: [Placed] = Map3DHongKongLandmark.allCases.map { landmark in
            (landmark.rawValue, landmark.latitude, landmark.longitude, landmark.baseHeight, 0, nil, landmark.model(full:), nil)
        } + registered.map { landmark in
            (landmark.id, landmark.latitude, landmark.longitude, landmark.baseHeight, landmark.sink, landmark.deck, landmark.model(full:), landmark)
        }
        var built = Set<String>()
        state.landmarks.oceanParkGrounds = Map3DOceanParkRides.grounds.map { ring in
            ring.map { frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude) }
        }
        for landmark in landmarks {
            let place = frame.worldPosition(ofLandmark: landmark.id, latitude: landmark.latitude, longitude: landmark.longitude)
            guard contains(x: place.x, y: place.y) else {
                // Decision 2079: drawn by another block, but its ground may
                // reach into this one.
                if let registration = landmark.registration { coverGround(ofLandmarkBeyond: registration, snapshot: snapshot, frame: frame) }
                continue
            }
            var models = LandmarkDetailPair(near: landmark.model(true), far: landmark.model(false))
            let anchor = point(x: place.x, y: place.y, height: 0)
            let meshes: LandmarkDetailPair<Map3DMesh>
            // Decision 1989: what its chunk holds of one drawn as an
            // instance of a shared mesh: the base under its foot, if any.
            var isShared = false
            var sharedBases: LandmarkDetailPair<Map3DMesh>?
            if let station = landmark.registration, station.station != nil {
                // Decision 1020: its rails on the drawn ones, cut clear of
                // the trains' room.
                let stood = stationLandmarkPlace(station, snapshot: snapshot, frame: frame)
                guard stood.stands else { continue }
                meshes = LandmarkDetailPair(near: stood.mesh(models.near), far: stood.mesh(models.far))
            } else {
                let centre = anchor
                let body = landmark.registration?.body.map { $0.map { Map3DPoint(centre.x + $0.x, 0, centre.z - $0.y) } }
                    ?? LandmarkMesh.corners(Map3DHongKongLandmark.body(of: models.near), origin: centre, rotation: 0)
                // Decision 1987: nor one whose terraces were not cut.
                // Decision 2162: one the track runs on, where it does.
                if landmark.registration?.railDeck != nil {
                    guard railDecks(snapshot, frame: frame).contains(where: { $0.landmark == landmark.id }) else { continue }
                } else {
                    guard isClearOfTrack(body), state.terraces.stands[landmark.id] ?? true else { continue }
                }
                let footing = landmarkFooting(of: models.near, body: body, centre: centre, baseHeight: landmark.baseHeight,
                                              sink: landmark.sink, deck: landmark.deck, registration: landmark.registration)
                if let plinth = footing.plinth {
                    models.near.addPlinth(plinth.ring, top: plinth.top, bottom: plinth.bottom, colour: plinth.colour)
                    models.far.addPlinth(plinth.ring, top: plinth.top, bottom: plinth.bottom, colour: plinth.colour)
                }
                // Decision 2237: a bridge's piers down to the ground.
                if landmark.deck != nil {
                    models.near = reachingGround(models.near, centre: centre, ground: footing.ground)
                    models.far = reachingGround(models.far, centre: centre, ground: footing.ground)
                }
                // Decision 1165: a grove laid on the ground tree by tree.
                if landmark.registration?.drapes == true {
                    let nearMesh = laidGrove(models.near, centre: centre)
                    let farMesh = laidGrove(models.far, centre: centre)
                    meshes = LandmarkDetailPair(near: nearMesh, far: farMesh)
                } else {
                    meshes = LandmarkDetailPair(
                        near: models.near.placed(origin: centre, ground: footing.ground, rotation: 0),
                        far: models.far.placed(origin: centre, ground: footing.ground, rotation: 0)
                    )
                }
                if let name = landmark.registration?.sharedMesh,
                   addSharedLandmark(name, foot: Map3DPoint(centre.x, footing.ground, centre.z), turn: 0, at: anchor) {
                    isShared = true
                    if let plinth = footing.plinth {
                        func plinthMesh(full: Bool) -> Map3DMesh {
                            var base = LandmarkMesh(full: full)
                            base.addPlinth(plinth.ring, top: plinth.top, bottom: plinth.bottom, colour: plinth.colour)
                            return base.placed(origin: centre, ground: footing.ground, rotation: 0)
                        }
                        sharedBases = LandmarkDetailPair(near: plinthMesh(full: true), far: plinthMesh(full: false))
                    }
                }
                if landmark.registration != nil { state.landmarks.placedGround[landmark.id] = footing.ground }
                // Decision 1110: its parts that turn, at its foot.
                if let registration = landmark.registration, !registration.turning.isEmpty {
                    state.turning.placements.append(.init(landmark: registration.id, foot: Map3DPoint(centre.x, footing.ground, centre.z)))
                }
            }
            let saved = target
            for (level, placed, ownBase) in [(Target.near, meshes.near, sharedBases?.near), (.far, meshes.far, sharedBases?.far)] {
                target = level
                var mesh = placed
                if Map3DSkylineBeacons.holds(landmark.id) { mesh = Map3DSkylineBeacons.marked(mesh) }
                // Decision 1987: the walls round its terraces' cuts.
                if let walls = state.terraces.walls[landmark.id] { mesh.append(walls) }
                keepLandmarkColours(mesh.vertices.lazy.map(\.color), at: anchor)
                // In the chunk of its real middle, whether or not it was
                // moved, as every block puts it.
                if isShared {
                    if let base = ownBase { self.mesh(at: anchor) { $0.append(base) } }
                } else if level == .far {
                    // Decision 2502: each piece of it left out from afar by
                    // its own size, as a building's walls (decision 2327),
                    // but never the most of what is seen of it.
                    let sized = (sizesFar, farSizing)
                    sizesFar = true
                    for part in mesh.bySize(heightShare: Map3DFarDetail.heightSeen) {
                        farSizing = Map3DFarDetail.sizes[part.rank]
                        self.mesh(at: anchor) { $0.append(part.mesh) }
                    }
                    (sizesFar, farSizing) = sized
                } else {
                    self.mesh(at: anchor) { $0.append(mesh) }
                }
            }
            target = saved
            // OLD-PORT-AUDIT: the ground the model itself covers, not the
            // rectangle round it (Hakata station's, 197 m by 400 m, left
            // 13 real buildings beside it undrawn).
            // Decision 1165: a grove stands in no building's place (its
            // trees keep clear of every outline the map has).
            if landmark.registration?.drapes != true { state.landmarks.landmarkPlans.append(LandmarkPlan(meshes.far)) }
            if landmark.registration?.clearsProps == true { state.landmarks.propFreePlans.append(LandmarkPlan(meshes.far)) }
            // Decision 2079: and the ground no house along a road is laid on,
            // its near model's and a grove's too.
            coverGround(under: meshes.near)
            // Decision 1018 (continued 4): the real buildings it stands in
            // the place of whose outlines reach beyond it.
            let reach = Map3DLandmarkRegistration.replacedReach
            for spot in landmark.registration?.replaces ?? [] {
                let x = anchor.x + spot.east, z = anchor.z - spot.north
                state.landmarks.replacedPlots.append(PlacedSquare(minX: x - reach, minZ: z - reach, maxX: x + reach, maxZ: z + reach))
            }
            for spot in landmark.registration?.keeps ?? [] {
                state.landmarks.keptSpots.append(Map3DPoint(anchor.x + spot.east, 0, anchor.z - spot.north))
            }
            built.insert(landmark.id)
        }
        return built
    }

    /// How a landmark that is no station stands: how high its model's 0
    /// is set, and the base added under its foot, if it stands on one.
    struct LandmarkFooting {
        let ground: Float
        let plinth: (ring: [LandmarkMesh.P2], top: Float, bottom: Float, colour: UInt32)?
    }

    /// Where the landmark whose near model is `model` stands with its
    /// middle on `centre` and the corners of its body on `body`.
    mutating func landmarkFooting(of model: LandmarkMesh, body: [Map3DPoint], centre: Map3DPoint, baseHeight: Float, sink: Float, deck: Float?,
                         registration: Map3DLandmarkRegistration?) -> LandmarkFooting {
        // On its podium where the ground is lower than its foot; one
        // sunk into a hillside (decision 913) with its floor on the
        // ground at its middle, its foot that far below.
        // Decision 2162: one the track runs on where it was surveyed, as
        // its track is.
        if registration?.railDeck != nil { return LandmarkFooting(ground: baseHeight - sink, plinth: nil) }
        // BRIDGE-LANDMARK-DECK: a road bridge's deck level with the
        // ground at its ends, where the roads come onto it: decision 2237,
        // the banks' the roads are laid on, not the water's edge.
        var level: Float?
        if let deck, let ends = registration?.levelDeckEnds ?? Self.deckEnds(of: model, deck: deck) {
            level = bridgeFoot(deck: deck, ends: ends, centre: centre)
        }
        return Self.standing(of: model, body: body, centre: centre, baseHeight: baseHeight, sink: sink, deck: deck, level: level,
                             registration: registration) { drawnGround(x: $0, z: $1) }
    }

    /// The same over the ground `ground` gives at a scene point (x, z), a
    /// bridge's foot at `level`: decision 2357's, which stands one where
    /// nothing is built.
    static func standing(of model: LandmarkMesh, body: [Map3DPoint], centre: Map3DPoint, baseHeight: Float, sink: Float, deck: Float? = nil,
                         level: Float? = nil, registration: Map3DLandmarkRegistration?, ground drawnGround: (Float, Float) -> Float) -> LandmarkFooting {
        var found = level ?? (sink > 0 ? drawnGround(centre.x, centre.z)
            : body.map { drawnGround($0.x, $0.z) }.min() ?? 0)
        var plinth: (ring: [LandmarkMesh.P2], top: Float, bottom: Float, colour: UInt32)?
        // LANDMARK-PLINTH: on the highest ground under its foot, on
        // a base down to the lowest.
        if let colour = registration?.plinth, sink == 0, deck == nil, let foot = model.footOutline() {
            let heights = LandmarkMesh.plinthSamples(foot.ring, step: 2).map { drawnGround(centre.x + $0.x, centre.z - $0.y) }
            if let high = heights.max(), let low = heights.min() {
                found = high
                plinth = (foot.ring, foot.z, foot.z - (high - low) - LandmarkMesh.plinthTuck, colour)
            }
        } else if registration?.takesDefaultPlinth ?? true, let foot = model.footOutline() {
            // LANDMARK-PLINTH-DEFAULT: and one that asked for no base, of
            // its own accord where its uphill side would be sunk; and
            // (decision 798's later note, 2026-12-05) Hong Kong's made
            // before the registry, over their surveyed foot.
            let heights = LandmarkMesh.plinthSamples(foot.ring, step: 2).map { drawnGround(centre.x + $0.x, centre.z - $0.y) }
            if let footing = LandmarkMesh.defaultFooting(heights: heights, standing: registration == nil ? max(found, baseHeight) : found) {
                found = footing.floor
                plinth = (foot.ring, foot.z, foot.z - footing.depth, LandmarkMesh.plinthStone)
            }
        }
        return LandmarkFooting(ground: max(found, baseHeight) - sink, plinth: plinth)
    }

    /// BRIDGE-LANDMARK-DECK: the two ends of a bridge landmark's road,
    /// model metres east and north of its middle: the points of its
    /// surface `deck` metres up (within half a metre) farthest apart.
    static func deckEnds(of model: LandmarkMesh, deck: Float) -> [(x: Float, y: Float)]? {
        let top = model.vertices.filter { abs($0.z - deck) <= 0.5 }.map { (x: $0.x, y: $0.y) }
        guard let first = top.min(by: { ($0.x, $0.y) < ($1.x, $1.y) }) else { return nil }
        func far(from p: (x: Float, y: Float)) -> (x: Float, y: Float) {
            top.max { hypot($0.x - p.x, $0.y - p.y) < hypot($1.x - p.x, $1.y - p.y) } ?? p
        }
        let one = far(from: first)
        return [one, far(from: one)]
    }

    /// BRIDGE-LANDMARK-DECK: the plans of the road bridges among the
    /// registry's landmarks (``Map3DLandmarkRegistration/deck``) in the
    /// region, on level ground: where the real map's own bridge is left
    /// out (``Map3DBaseMap/leavingOut(_:)``), the landmark's deck carrying
    /// its road instead (decision 907's §3: the two drawn one inside the
    /// other).
    func landmarkDecks(frame: RealWorldFrame) -> [LandmarkPlan] {
        Map3DLandmarkRegistry.landmarks.compactMap { landmark in
            // Decision 2162: and a railway's bridge with a road in it, where
            // it stands.
            let deck = landmark.deck != nil || Map3DLandmarkGroups.carriesRoads.contains(landmark.id)
            guard deck || state.landmarks.railDecks?.contains(where: { $0.landmark == landmark.id }) == true else { return nil }
            let place = frame.worldPosition(ofLandmark: landmark.id, latitude: landmark.latitude, longitude: landmark.longitude)
            // Decision 2237: a road's bridge also where only its middle is
            // beyond the region, or the block beside it drew the map's.
            guard deck ? reaches(landmark, at: place) : contains(x: place.x, y: place.y) else { return nil }
            let centre = point(x: place.x, y: place.y, height: 0)
            return LandmarkPlan(landmark.model(full: false).placed(origin: centre, ground: 0, rotation: 0))
        }
    }

    /// Whether the scene point `middle` stands on a landmark's ground (or
    /// within a cell of it), so the footprint round it (the surveyed
    /// building the landmark draws) is not drawn again.
    func underLandmark(_ middle: Map3DPoint) -> Bool {
        state.landmarks.landmarkPlots.contains { $0.minX <= middle.x && middle.x <= $0.maxX && $0.minZ <= middle.z && middle.z <= $0.maxZ }
            || state.landmarks.landmarkPlans.contains { $0.covers(middle) }
    }

    /// OLD-PORT-AUDIT: whether a landmark stands on a third or more of
    /// the `outline`'s corners: a surveyed building whose middle is clear
    /// of the model but which the model stands in is not drawn either.
    func underLandmark(outline: [Map3DPoint]) -> Bool {
        guard !state.landmarks.landmarkPlans.isEmpty, !outline.isEmpty else { return false }
        return state.landmarks.landmarkPlans.contains { plan in outline.filter(plan.covers).count * 3 >= outline.count }
    }

    /// Decision 1928: whether the surveyed building of `outline` is drawn
    /// though a landmark stands in it (``Map3DLandmarkRegistration/keeps``).
    func keptByLandmark(outline: [Map3DPoint]) -> Bool {
        guard !state.landmarks.keptSpots.isEmpty else { return false }
        let ring = outline.map { (x: Double($0.x), y: Double($0.z)) }
        return state.landmarks.keptSpots.contains { Map3DOceanParkRides.contains(ring, x: Double($0.x), y: Double($0.z)) }
    }

    /// Decision 879 / 2499: whether scene point `spot` stands inside a
    /// landmark's ``LandmarkState/replacedPlots`` square.
    func inReplacedPlot(_ spot: Map3DPoint) -> Bool {
        state.landmarks.replacedPlots.contains { $0.minX <= spot.x && spot.x <= $0.maxX && $0.minZ <= spot.z && spot.z <= $0.maxZ }
    }
}

/// OLD-PORT-AUDIT: the ground a placed landmark's model covers, seen from
/// above, in cells ``cell`` metres square: what its rectangle was taken
/// for before (decision 791), which is far more than an L-shaped station
/// or a three-sided tower stands on.
struct LandmarkPlan: Sendable, Equatable {
    static let cell: Float = 4
    let minX: Float, minZ: Float
    let columns: Int, rows: Int
    private(set) var covered: [Bool]

    /// The plan of `mesh` as it stands in the scene.
    init(_ mesh: Map3DMesh) {
        let xs = mesh.vertices.map(\.x), zs = mesh.vertices.map(\.z)
        minX = xs.min() ?? 0
        minZ = zs.min() ?? 0
        columns = Int((((xs.max() ?? 0) - minX) / Self.cell).rounded(.down)) + 1
        rows = Int((((zs.max() ?? 0) - minZ) / Self.cell).rounded(.down)) + 1
        covered = Array(repeating: false, count: columns * rows)
        // Each triangle's points, close enough that no cell under it is
        // stepped over.
        for at in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
            let a = mesh.vertices[Int(mesh.indices[at])], b = mesh.vertices[Int(mesh.indices[at + 1])], c = mesh.vertices[Int(mesh.indices[at + 2])]
            let longest = max(hypot(b.x - a.x, b.z - a.z), hypot(c.x - a.x, c.z - a.z), hypot(c.x - b.x, c.z - b.z))
            let steps = max(1, Int((longest / (Self.cell / 2)).rounded(.up)))
            for i in 0...steps {
                for j in 0...(steps - i) {
                    let u = Float(i) / Float(steps), v = Float(j) / Float(steps)
                    let x = a.x + (b.x - a.x) * u + (c.x - a.x) * v, z = a.z + (b.z - a.z) * u + (c.z - a.z) * v
                    let column = min(columns - 1, Int((x - minX) / Self.cell)), row = min(rows - 1, Int((z - minZ) / Self.cell))
                    covered[row * columns + column] = true
                }
            }
        }
    }

    /// Decision 2033: whether the model stands over `point`'s own cell.
    func holds(_ point: Map3DPoint) -> Bool {
        let column = Int(((point.x - minX) / Self.cell).rounded(.down)), row = Int(((point.z - minZ) / Self.cell).rounded(.down))
        return column >= 0 && column < columns && row >= 0 && row < rows && covered[row * columns + column]
    }

    /// Whether the model stands over `point`'s cell or one beside it.
    func covers(_ point: Map3DPoint) -> Bool {
        let column = Int(((point.x - minX) / Self.cell).rounded(.down)), row = Int(((point.z - minZ) / Self.cell).rounded(.down))
        for r in (row - 1)...(row + 1) where r >= 0 && r < rows {
            for c in (column - 1)...(column + 1) where c >= 0 && c < columns && covered[r * columns + c] { return true }
        }
        return false
    }
}

extension Map3DBaseMap {
    /// BRIDGE-LANDMARK-DECK: how much of a bridge's line, every 4 m along
    /// it, a landmark bridge's plan must cover for it to be left out.
    static let landmarkDeckShare: Double = 0.8

    /// BRIDGE-LANDMARK-DECK: the map without its bridges (and the roads
    /// on them) that `plans`' landmark bridges stand over: most of their
    /// line (``landmarkDeckShare``) under one plan, or (decision 1133)
    /// under several together.
    func leavingOut(_ plans: [LandmarkPlan]) -> Map3DBaseMap {
        guard !plans.isEmpty else { return self }
        func under(_ points: [Point]) -> Bool {
            var samples: [Map3DPoint] = []
            for (a, b) in zip(points, points.dropFirst()) {
                let length = ((b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z)).squareRoot()
                let steps = max(1, Int((length / 4).rounded(.up)))
                for step in 0..<steps {
                    let t = Double(step) / Double(steps)
                    samples.append(Map3DPoint(Float(a.x + (b.x - a.x) * t), 0, Float(a.z + (b.z - a.z) * t)))
                }
            }
            guard !samples.isEmpty else { return false }
            // Decision 1133: under them together, as the Kanmon Bridge's
            // two halves stand over the one bridge of the map.
            let covered = samples.filter { sample in plans.contains { $0.covers(sample) } }.count
            return Double(covered) >= Double(samples.count) * Self.landmarkDeckShare
        }
        var map = self
        map.roads.removeAll { $0.bridgeLevel > 0 && under($0.points) }
        map.bridges.removeAll { under($0.points) }
        return map
    }
}

extension Map3DHongKongLandmark {
    static var encodedMeshes: [String: String] { Map3DMeshData.Map3DHongKongLandmarkMeshes.encodedMeshes }
}

extension Map3DMesh {
    /// Decision 2502: its pieces (the triangles that meet at their corners,
    /// to a centimetre) put together by their own size's class
    /// (``Map3DFarDetail/rank(size:)``), the largest first: from afar a
    /// landmark's railings and mullions are left out where a house's walls
    /// as small are. The largest of them, down to the class with which they
    /// make `kept` of what is seen of it from above, are
    /// ``Map3DFarDetail/always``: a landmark, however small, is never gone
    /// from the map.
    func bySize(heightShare: Float, kept: Float = 0.9) -> [(rank: Int, mesh: Map3DMesh)] {
        struct Corner: Hashable { let x, y, z: Int32 }
        var parents: [Int] = [], corners: [Corner: Int] = [:]
        corners.reserveCapacity(vertices.count)
        func root(_ of: Int) -> Int {
            var at = of
            while parents[at] != at {
                parents[at] = parents[parents[at]]
                at = parents[at]
            }
            return at
        }
        func centimetres(_ metres: Float) -> Int32 { Int32((metres * 100).rounded()) }
        let ids = vertices.map { vertex -> Int in
            let corner = Corner(x: centimetres(vertex.x), y: centimetres(vertex.y), z: centimetres(vertex.z))
            if let id = corners[corner] { return id }
            corners[corner] = parents.count
            parents.append(parents.count)
            return parents.count - 1
        }
        for at in stride(from: 0, to: indices.count - 2, by: 3) {
            let first = root(ids[Int(indices[at])])
            parents[root(ids[Int(indices[at + 1])])] = first
            parents[root(ids[Int(indices[at + 2])])] = first
        }
        var bounds: [Int: (low: Map3DPoint, high: Map3DPoint)] = [:]
        for index in indices {
            let point = vertices[Int(index)].position, piece = root(ids[Int(index)])
            let known = bounds[piece] ?? (point, point)
            bounds[piece] = (Map3DPoint(min(known.low.x, point.x), min(known.low.y, point.y), min(known.low.z, point.z)),
                             Map3DPoint(max(known.high.x, point.x), max(known.high.y, point.y), max(known.high.z, point.z)))
        }
        let ranks = bounds.mapValues { bound -> Int in
            let size = bound.high - bound.low
            return Map3DFarDetail.rank(size: max(size.x, size.y * heightShare, size.z))
        }
        var parts = Array(repeating: (vertices: [Map3DVertex](), indices: [UInt32]()), count: Map3DFarDetail.ranks)
        var moved = Array(repeating: UInt32.max, count: vertices.count)
        for index in indices {
            let rank = ranks[root(ids[Int(index)])] ?? 0
            if moved[Int(index)] == .max {
                moved[Int(index)] = UInt32(parts[rank].vertices.count)
                parts[rank].vertices.append(vertices[Int(index)])
            }
            parts[rank].indices.append(moved[Int(index)])
        }
        let sized = parts.indices.reversed().filter { !parts[$0].indices.isEmpty }
            .map { (rank: $0, mesh: Map3DMesh(vertices: parts[$0].vertices, indices: parts[$0].indices)) }
        let whole = areaFromAbove
        var shown: Float = 0
        return sized.map { part in
            let isKept = shown < whole * kept || part.rank == sized.first?.rank
            shown += part.mesh.areaFromAbove
            return (isKept ? Map3DFarDetail.always : part.rank, part.mesh)
        }
    }

    /// The area of its triangles laid flat, in square metres.
    var areaFromAbove: Float {
        stride(from: 0, to: indices.count - 2, by: 3).reduce(into: Float(0)) { area, at in
            let corner = vertices[Int(indices[at])].position
            let one = vertices[Int(indices[at + 1])].position - corner, other = vertices[Int(indices[at + 2])].position - corner
            area += abs(one.x * other.z - one.z * other.x) / 2
        }
    }
}
