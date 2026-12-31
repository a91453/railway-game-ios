import Foundation
import Map3DMeshData

/// Decision 895: a landmark that keeps everything of its own in its own
/// files, as decision 782's trains do, so two pull requests that each add
/// a landmark touch no file in common but ``Map3DLandmarkRegistry/landmarks``'s
/// list (one line a landmark, merged line by line, `.gitattributes`). Its
/// source file holds this registration (where it stands, its palette, the
/// size it is checked against); its mesh file (`<Type>Mesh.swift`) the
/// encoded models, which `tools/landmarks/glb_to_swift.py` writes;
/// `tools/landmarks/locks/<id>.json` its models' hashes.
/// `Map3DLandmarkRegistryTests` reads the registry, so no test is edited
/// for a new landmark.
///
/// The landmarks made before the registry (Hong Kong's towers in
/// ``Map3DHongKongLandmark``, Sun Moon Lake's, Taipei's) stay where they
/// are until they are made again or changed (the owner, 2026-11-20: the
/// old ones are not moved for the sake of it); a new or remade one comes
/// in here.
///
/// CRASH-182: a class of constants, not a struct. The list's one-time
/// initializer keeps a copy of every element on the stack: of a struct of
/// some 350 bytes, 116 KB of it for the landmarks of 0.8.0 (182), more
/// with each one added. Of a reference it is a pointer each, at most.
public final class Map3DLandmarkRegistration: Sendable {
    /// Its name: its near model's (its far one's is `<id>-far`) and its
    /// lock file's stem.
    public let id: String
    /// The map it stands on (an ``OverseasMap``'s pack folder, or
    /// `taiwan`): each map's landmarks share one budget.
    public let map: String
    /// Where the middle of its footprint stands (a station's origin, where
    /// its ``Map3DStationLandmark/middle`` is off it).
    public let latitude: Double
    public let longitude: Double
    /// How high its foot stands above the map's datum (metres), where that
    /// is above the ground the map draws; 0 to stand on that ground.
    public let baseHeight: Float
    /// How far its model's foot stands below the ground it is set on
    /// (metres): a building whose ground floor is above its foot, as the
    /// Peak Tower's plaza stands over its plinth down the hillside
    /// (decision 913); its floor is set on the ground at its middle. 0 to
    /// stand on the lowest ground under it.
    public let sink: Float
    /// BRIDGE-LANDMARK-DECK: a road bridge's road surface over its model's
    /// foot (metres), or `nil` for a landmark no road crosses: its deck
    /// is set level with the banks at its two ends (their mean, and over
    /// the water between them: decision 2237), the roads that end there
    /// come up or down to it, and the real map's own bridge under it is
    /// left out (``Map3DBaseMap/leavingOut(_:)``).
    public let deck: Float?
    /// Decision 2300: the middles of the two ends of a road bridge's
    /// roadway whose deck climbs from one bank to the other (Shin-Aso's,
    /// 20 m over its 510 m), metres east and north of its own middle and
    /// over its foot; `deck` is then its height halfway. Empty for a level
    /// deck, whose ends are read from its model
    /// (``Map3DScene/Builder/deckEnds(of:deck:)``).
    package let deckEnds: [(east: Float, north: Float, height: Float)]
    /// The colour of each of its mesh's materials, in the order
    /// `glb_to_swift.py --materials` gave them: ``Map3DPalette``'s.
    package let palette: [UInt32]
    /// The palette's glass, drawn as curtain glass (mullions and floors by
    /// day, one bay in three lit after dark; decision 817).
    package let glass: Set<Int>
    /// The palette's glass drawn by its floors rather than its mullions
    /// (``Map3DVertex/floorLines``), as Fukuoka Tower's bands of mirror
    /// panes; lit at night as the rest.
    package let bandedGlass: Set<Int>
    /// Decision 2242: the palette's parts lit by floodlights after dark
    /// (``Map3DVertex/floodlit``), whichever way they face: a keep's
    /// plaster, a hall's columns, the ribs of an arch. The light is the
    /// same warm white whatever they are painted, so only a part that
    /// draws the building's shape, never the whole of it; and only on a
    /// landmark copied into its chunk (a ``sharedMesh`` takes ``glowing``
    /// alone, ``Map3DLandmarkPrototypes``).
    package let floodlit: Set<Int>
    /// Decision 2242: the palette's parts that shine in their own colour
    /// after dark (``Map3DVertex/glowing``), whichever way they face: a
    /// lighthouse's lantern, a temple's lanterns, a clock's face, a
    /// wheel's rim. No part is in two of the four sets.
    package let glowing: Set<Int>
    /// Decision 1785: where its models' bytes come from.
    public enum MeshSource: Sendable {
        /// `glb_to_swift.py`'s `encoded`: base64 by model name (its id and
        /// `<id>-far`).
        case encoded([String: String])
        /// The bytes themselves, as an extra map pack keeps them; `far`
        /// `nil` draws the near model far away too.
        case bytes(near: Data, far: Data?)
        /// Decision 2372: look up the landmark's id in the pack. When
        /// several landmarks share a model (decision 2397), use its name.
        case packed(any Map3DPackedMeshes.Type, name: String? = nil)
    }

    /// Decision 1785: its near and far models.
    let source: MeshSource
    /// Its near and far models, encoded (`glb_to_swift.py`'s `encoded`);
    /// empty for one whose models are bytes.
    package var encoded: [String: String] {
        switch source {
        case .encoded(let encoded): return encoded
        case .bytes: return [:]
        case .packed(let meshes, let name):
            guard let name else { return meshes.encoded }
            var pair: [String: String] = [:]
            for suffix in ["", "-far"] {
                pair[id + suffix] = meshes.bytes(name + suffix)?.base64EncodedString()
            }
            return pair
        }
    }
    /// Its size, metres east, north and up, that
    /// `Map3DLandmarkRegistryTests` checks its models against (half a
    /// metre either way): the real building's.
    package let size: (x: Float, y: Float, z: Float)
    /// Decision 1020: what makes it a station's building (Hakata,
    /// Kumamoto, Duoliang), `nil` for any other landmark.
    public let station: Map3DStationLandmark?
    /// Decision 1033: the corners of the rectangle round its body,
    /// metres east and north of its middle, in turn, that the track is
    /// kept clear of: for a long building turned across the map, whose
    /// box east and north would reach over the line beside it (Ōmura's
    /// sheds). `nil` for that box. Decision 2231: or, of more than four
    /// corners, its own outline, bends and all (the Hong Kong Cultural
    /// Centre's, with the clock tower in its bend).
    package let body: [(x: Float, y: Float)]?
    /// Decision 1018 (continued 4): the middles (the mean of their
    /// outlines' corners, as ``Map3DFootprints`` takes them) of the real
    /// buildings it stands in the place of though it covers neither their
    /// middles nor a third of their corners, metres east and north of its
    /// own middle: Dazaifu's main hall, whose OpenStreetMap outline is the
    /// whole precinct, cloister and gate with it. The footprint whose
    /// middle is within ``replacedReach`` of one is not drawn again but
    /// counts as built (decision 879's ``Map3DScene/Builder/LandmarkState/replacedPlots``).
    package let replaces: [(east: Float, north: Float)]
    /// How far from a ``replaces`` point (metres, either way) the
    /// footprint's middle may be: an outline's corners as the map pack
    /// keeps them move its mean a little from OpenStreetMap's.
    package static let replacedReach: Float = 6
    /// Decision 1928: a point inside each real building it stands in the
    /// middle of that is drawn all the same, metres east and north of its
    /// own middle: Tokyo Skytree's foot stands inside the shopping town
    /// round it, which OpenStreetMap maps as one outline with no hole for
    /// the tower, so its middle is under the tower and the whole of it
    /// would be left undrawn. The footprint whose outline holds one is
    /// kept, however its corners were simplified; a point clear of the
    /// landmark's own outline keeps no outline of the landmark itself.
    /// Empty for every landmark that clears its own ground.
    package let keeps: [(east: Float, north: Float)]
    /// LANDMARK-PLINTH: the colour of the stone (or concrete) base under a
    /// building that stands on level ground where the map's 64 m ground
    /// slopes under it (Dazaifu's hall: 2.6 m from its north-west corner
    /// to its south-east one): it stands on the highest drawn ground under
    /// its foot, and a base of this colour, the outline round its foot,
    /// reaches down to the lowest, so no part of it is sunk into the
    /// ground. `nil` for no base of its own colour: it then stands on the
    /// lowest ground under it where that leaves its uphill side sunk less
    /// than ``LandmarkMesh/plinthLeast``, and from that on
    /// (LANDMARK-PLINTH-DEFAULT, decision 1053) on a base of
    /// ``LandmarkMesh/plinthStone`` no taller than
    /// ``LandmarkMesh/plinthMost``, unless it has a ``sink``, a ``deck``
    /// or a ``baseHeight``, is a ``station``, or is one of
    /// ``LandmarkMesh/standingLow``.
    package let plinth: UInt32?
    /// Decision 1110: its parts that turn (a carousel's platform, a big
    /// wheel's rotor), which its meshes leave out: models of the pack,
    /// drawn turning where it stands (``Map3DTurningRides``).
    package let turning: [Map3DTurningPart]
    /// Decision 1165: a landmark's own woods (LANDMARK-GROVES), which lie
    /// on the map's ground part by part rather than stand on it whole
    /// (``LandmarkMesh/draped(origin:top:earth:folds:ground:)``).
    package let drapes: Bool
    /// Decision 1987: the paved terraces and stairs of a landmark built down
    /// a hillside: where the drawn ground lies over one it is cut away and
    /// a retaining wall stands round the cut
    /// (``Map3DScene/Builder/planLandmarkTerraces(_:frame:of:)``). Empty for
    /// one that stands on the ground as it is drawn.
    package let terraces: [Map3DLandmarkTerrace]
    /// Decision 1989: the shared mesh it is drawn as an instance of
    /// (``Map3DLandmarkPrototypes``), for a landmark that is one of many
    /// of one model (Fo Guang Shan's eight pagodas); `nil` for one with a
    /// model of its own, copied into its chunk.
    package let sharedMesh: String?
    /// Decision 2033: whether the trees and street furniture the map puts
    /// out keep off it (``Map3DScene/Builder/removePropsOnLandmarks()``),
    /// for one on ground the map plants: Taipei's Small South Gate, on a
    /// roundabout mapped as a wood, the pavement of a street over its edge.
    package let clearsProps: Bool
    /// Decision 2162: the deck a real line's track runs on, for a railway's
    /// bridge (``Map3DLandmarkRailDeck``); `nil` for every other landmark,
    /// which keeps clear of the track.
    package let railDeck: Map3DLandmarkRailDeck?

    package convenience init(id: String, map: String, latitude: Double, longitude: Double, baseHeight: Float = 0, sink: Float = 0, deck: Float? = nil,
                     deckEnds: [(east: Float, north: Float, height: Float)] = [],
                     palette: [UInt32],
                     glass: Set<Int> = [], bandedGlass: Set<Int> = [], floodlit: Set<Int> = [], glowing: Set<Int> = [],
                     encoded: [String: String], station: Map3DStationLandmark? = nil,
                     replaces: [(east: Float, north: Float)] = [], keeps: [(east: Float, north: Float)] = [],
                     body: [(x: Float, y: Float)]? = nil, plinth: UInt32? = nil, size: (x: Float, y: Float, z: Float),
                     turning: [Map3DTurningPart] = [], drapes: Bool = false, terraces: [Map3DLandmarkTerrace] = [],
                     sharedMesh: String? = nil, clearsProps: Bool = false, railDeck: Map3DLandmarkRailDeck? = nil) {
        self.init(id: id, map: map, latitude: latitude, longitude: longitude, baseHeight: baseHeight, sink: sink, deck: deck, deckEnds: deckEnds,
                  palette: palette, glass: glass, bandedGlass: bandedGlass, floodlit: floodlit, glowing: glowing,
                  source: .encoded(encoded), station: station,
                  replaces: replaces, keeps: keeps, body: body, plinth: plinth, size: size, turning: turning, drapes: drapes,
                  terraces: terraces, sharedMesh: sharedMesh, clearsProps: clearsProps, railDeck: railDeck)
    }

    /// Decision 1785: a landmark whose models come from `source`.
    package init(id: String, map: String, latitude: Double, longitude: Double, baseHeight: Float = 0, sink: Float = 0, deck: Float? = nil,
         deckEnds: [(east: Float, north: Float, height: Float)] = [],
         palette: [UInt32],
         glass: Set<Int> = [], bandedGlass: Set<Int> = [], floodlit: Set<Int> = [], glowing: Set<Int> = [],
         source: MeshSource, station: Map3DStationLandmark? = nil,
         replaces: [(east: Float, north: Float)] = [], keeps: [(east: Float, north: Float)] = [],
         body: [(x: Float, y: Float)]? = nil, plinth: UInt32? = nil, size: (x: Float, y: Float, z: Float),
         turning: [Map3DTurningPart] = [], drapes: Bool = false, terraces: [Map3DLandmarkTerrace] = [],
         sharedMesh: String? = nil, clearsProps: Bool = false, railDeck: Map3DLandmarkRailDeck? = nil) {
        self.turning = turning
        self.drapes = drapes
        self.terraces = terraces
        self.sharedMesh = sharedMesh
        self.clearsProps = clearsProps
        self.railDeck = railDeck
        self.replaces = replaces
        self.keeps = keeps
        self.plinth = plinth
        self.id = id
        self.map = map
        self.latitude = latitude
        self.longitude = longitude
        self.baseHeight = baseHeight
        self.sink = sink
        self.deck = deck
        self.deckEnds = deckEnds
        self.palette = palette
        self.glass = glass
        self.bandedGlass = bandedGlass
        self.floodlit = floodlit
        self.glowing = glowing
        self.source = source
        self.station = station
        self.body = body
        self.size = size
    }

    /// The model in full close by, or the far model; empty if it does not
    /// decode (`Map3DLandmarkRegistryTests` keeps that from happening).
    package func model(full: Bool) -> LandmarkMesh {
        let bytes: [UInt8]
        switch source {
        case .encoded(let encoded):
            guard let text = encoded[full ? id : id + "-far"], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters)
            else { return LandmarkMesh(full: full) }
            bytes = Array(data)
        case .bytes(let near, let far):
            // Decision 1785: no base64 round trip; no far model, the near one.
            bytes = Array(full ? near : far ?? near)
        case .packed(let meshes, let name):
            let key = name ?? id
            guard let data = meshes.bytes(full ? key : key + "-far") else { return LandmarkMesh(full: full) }
            bytes = Array(data)
        }
        guard let mesh = LandmarkMesh.decodedLandmark(bytes, full: full, palette: palette, glass: glass, bandedGlass: bandedGlass,
                                                       floodlit: floodlit, glowing: glowing)
        else { return LandmarkMesh(full: full) }
        return mesh
    }
}

/// Decision 1020 (the owner, 2026-11-27: one rule for every station): a
/// landmark that is a station's building. Unlike any other landmark it
/// does not give way to the track: the player's track and platforms and
/// the real lines' track may run through it, in the room it leaves for
/// them (``Map3DScene/Builder/stationLandmarkStands(_:snapshot:frame:)``),
/// so it stands before and after its line is bought, and the game's own
/// building, entrances and canopies of a station whose platforms it
/// stands over are left out (its platforms stay, laid by the game,
/// unless ``suppressesPlatforms`` asks to leave out the generic platform
/// slabs where the model builds its own).
public struct Map3DStationLandmark: Sendable {
    /// Decision 1200: which of the game's generic platform slabs (and the
    /// canopies, name boards, props and platform lights on them) a standing
    /// station landmark suppresses for the stations it covers.
    public enum PlatformSuppression: Int, Comparable, Sendable {
        /// Keep every generic platform slab (default for existing landmarks).
        case none = 0
        /// Suppress only elevated and bridge generic platform slabs
        /// (`.elevated` / `.bridge`), while leaving surface (`.surface`)
        /// platforms drawn as usual (e.g. Kokura Station's built-in
        /// Shinkansen island platforms paired with game-laid Nippo Line
        /// surface platforms).
        case elevated = 1
        /// Suppress every non-underground generic platform slab
        /// (`.surface`, `.elevated`, `.bridge`).
        case all = 2

        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// How high over the model's foot the rails it was built round are
    /// (Hakata's Shinkansen platforms' roofs clear a train on rails
    /// 12.3 m up, Kumamoto's shed 10 m, Duoliang's platforms on their
    /// retaining walls 2.5 m): those rails are then put on the drawn
    /// rails under it, all of it under them stretched down to the
    /// ground and all over them raised as much. `nil` to stand on the
    /// ground as it was built.
    public let railHeight: Float?
    /// Decision 1200: which generic platform slabs this landmark replaces
    /// with its own geometry when standing over a game station.
    public let suppressesPlatforms: PlatformSuppression

    /// Decision 1272 (KITAKYUSHU-KOKURA-MONORAIL-STAGE2): a guideway the
    /// model was built round, its beams its own (Kokura's two straddle
    /// monorail beams into its fourth floor): one of its beams' middle
    /// lines, by a point on it and its way, in metres from the model's
    /// origin (x east, z south), and the drawn line of the guideway over
    /// the model's foot (its beams' top less the running surface,
    /// ``Map3DGuideway/Kind/runningSurface``).
    public struct Guideway: Sendable {
        public let x: Float
        public let z: Float
        /// The beam's way on the ground, a unit length.
        public let way: (x: Float, z: Float)
        public let line: Float

        public init(x: Float, z: Float, bearing: Double, line: Float) {
            self.x = x
            self.z = z
            let angle = bearing * Double.pi / 180
            way = (Float(sin(angle)), Float(-cos(angle)))
            self.line = line
        }
    }

    /// Decision 1272: the guideway the model was built round, `nil` for
    /// none. A guideway's track does not move it (its room is the
    /// model's own: neither its height, its cut nor where it stands is
    /// read from that track), but where the game's guideway runs along
    /// the model's beam it stands across onto it, and, with no rails
    /// under it (``railHeight``), its guideway on the game's.
    public let guideway: Guideway?

    /// Decision 1284: how high over its foot it keeps its own heights
    /// when its rails (``railHeight``) are put on the drawn ones, what is
    /// between that and its rails stretched instead (Shin-Osaka's JR
    /// platforms on the ground stay level with JR's rails, under the
    /// Midosuji Line's viaduct the game lays 10 m up); 0 for all of it.
    public let keepsBelow: Float

    /// Decision 1384: the highest over its ground the drawn rails may be
    /// for its rails (``railHeight``) to be put on them, `nil` for any
    /// height. Rails over that are a storey above the one it was built
    /// round and are not read (``Map3DTrainRoom/railHeight(near:within:below:)``):
    /// Shin-Osaka's rails are the Midosuji Line's, which the game lays
    /// 10 m over the station's ground, and the Shinkansen's viaduct 18 m
    /// over it had stretched the whole station 3.75 times.
    public let maxRailAboveGround: Float?

    /// Decision 2290: the lowest over its foot the drawn rails may be for
    /// it to be put on them, 0 for any height: squeezed down onto lower ones
    /// it would leave the streets under its deck no room (Miaoli's two, under
    /// 5 m at 9.9 m), and it is not drawn; the game's own station is.
    public let minRailHeight: Float

    /// Decision 1789: how far across the track under it this station landmark
    /// may shift to reduce clearance intrusion (metres, capped by
    /// ``Map3DScene/Builder/stationShift``). `nil` keeps the default 6 m
    /// search; a narrow single-track side-platform station aligned to real
    /// survey tiles (JR Shin-Suizenji, whose northwest wall sits 4.00 m from
    /// the track centreline) sets `0` so the lateral search cannot push the
    /// building off its own elevated track.
    public let maxShift: Float?

    /// Decision 1902: whether the people wait on the model's own platforms
    /// (with ``suppressesPlatforms``): only the trains' room is then cut
    /// out of it, not the room over the game's platforms, which would take
    /// its platforms and their roofs' posts away and leave the roofs in
    /// the air (Love Pier's side platforms, inside 8 m of the tracks).
    /// Decision 2222: also for a building beside the tracks that is clear
    /// of the game's platforms as they are laid, which that room, 8 m
    /// either side of every track, does not ask: it took the foot of
    /// Yilan's footbridge away where no platform is.
    public let ownsPlatforms: Bool

    /// Decision 2442: with ``ownsPlatforms`` on a model that leaves out only
    /// the raised platforms (``PlatformSuppression/elevated``), whether the
    /// people's room over the game's platforms on the ground, which stay, is
    /// still cut out of it: Shin-Osaka's own ground platforms would stand
    /// through the game's JR Kyoto Line ones.
    public let clearsGroundPlatforms: Bool

    /// Decision 2442: points, metres east and north of the model's registered
    /// place, on the tracks whose platforms get no strip to the model's
    /// (``Map3DPlatformGapFill``) though it has one beside them: those the
    /// model had none for where it stood before (decision 2426).
    public let unfilled: [(x: Float, y: Float)]

    /// Decision 2442: whether its platforms are sheets with an upper and an
    /// under side at one height, which would flicker through one another, so
    /// only the upper is drawn (Kansai Airport's).
    public let hasSheetPlatforms: Bool

    /// Decision 2179: where the middle of the model's footprint is, metres
    /// east and north of its origin: 0 for one centred on it, as every
    /// other landmark is. Hakata's platforms run on further north than
    /// south, so its middle is 30 m north of the point it was surveyed
    /// from, on the real tracks; its origin stays there.
    public let middle: (x: Float, y: Float)

    /// Decision 2234: whether what of it is between the cars of two tracks
    /// side by side (``Map3DScene/Builder/tracksTogether``) is cut away
    /// with what is in their way, a model whose own tracks are a platform's
    /// width from the game's: the edge of Izumi's eastern platform had
    /// stood as a wall between the two.
    public let clearsBetweenTracks: Bool

    /// Decision 2222: how far beside its plan, metres, the middle of a
    /// platform of its station may be for the game to leave out its own
    /// building, entrances and canopies there; 0 for a platform it stands
    /// over, as every other station landmark's. Yilan's building stands
    /// beside its tracks, and the game lays a station bought by itself with
    /// its platforms' middles past it, where only the open sky is.
    public let platformReach: Float

    /// Decision 2308: a way across to another station landmark, each on
    /// its own line's rails: Daqing's metro station and Taiwan Railway's,
    /// whose platform its bridge comes out on. The metro's rails go up
    /// 2.2 m once the Green Line is bought and Taiwan Railway's 0.1 m, so
    /// the bridge cannot go with its own station's floors alone: this part
    /// of the model stands at the other station's floor instead, and what
    /// joins it to the rest runs up or down between the two.
    public struct Connection: Sendable {
        /// The other landmark's ``Map3DLandmarkRegistration/id``; one with
        /// no connection of its own.
        public let landmark: String
        /// The middle of the seam between the two floors on this model and
        /// on the other, each in its own model's metres: east and north of
        /// its origin and up from its foot.
        public let seam: (x: Float, y: Float, z: Float)
        public let otherSeam: (x: Float, y: Float, z: Float)
        /// The part that goes with the other: the corners round it on the
        /// ground, in turn, metres east and north. All of it moves across
        /// with the other station; what is higher than ``above`` over the
        /// model's foot stands at the other's floor too, and what is lower
        /// (the feet of its columns and lift) on this station's ground.
        public let outline: [(x: Float, y: Float)]
        public let above: Float
        /// Decision 2312: the most over the model's foot the part reaches:
        /// what is higher within ``outline`` is the station's own and stays
        /// with it (Songzhu's station house, which its bridge runs in under).
        public let top: Float
        /// Decision 2312: how high over each model's foot the roof over the
        /// way across is, for the two to meet at the seam as the floors do:
        /// between floor and roof the part is stretched or squeezed as the
        /// other station is; `nil` for a part that keeps its own height.
        public let roof: (seam: Float, other: Float)?
        /// Decision 2312: where, along the way across, it begins to move
        /// across with the other station and where it is all the way there,
        /// for a part whose near end stays in its own station; `nil` for one
        /// that moves as a whole.
        public let easing: (from: (x: Float, y: Float), to: (x: Float, y: Float))?
        /// Decision 2446: whether it goes up or down to the other's floor
        /// along ``easing`` as it moves across, rather than standing at it
        /// all the way: Hsinchu's bridge to Liujia, whose own end is a floor
        /// of the high-speed station.
        public let climbs: Bool

        public init(landmark: String, seam: (x: Float, y: Float, z: Float), otherSeam: (x: Float, y: Float, z: Float),
                    outline: [(x: Float, y: Float)], above: Float, top: Float = .infinity,
                    roof: (seam: Float, other: Float)? = nil,
                    easing: (from: (x: Float, y: Float), to: (x: Float, y: Float))? = nil, climbs: Bool = false) {
            self.landmark = landmark
            self.seam = seam
            self.otherSeam = otherSeam
            self.outline = outline
            self.above = above
            self.top = top
            self.roof = roof
            self.easing = easing
            self.climbs = climbs
        }

        /// Whether `(x, y)`, metres east and north of the model's origin,
        /// is within ``outline`` (no bend in it).
        package func holds(x: Float, y: Float) -> Bool {
            var left = false, right = false
            for (a, b) in zip(outline, outline.dropFirst() + outline.prefix(1)) {
                let side = (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x)
                if side > 0 { left = true } else if side < 0 { right = true }
            }
            return left != right
        }

        /// Decision 2312: how much of the way to the other station what is
        /// at `(x, y)` moves (``easing``): 0 at its own station's end, 1 at
        /// the other's.
        package func eased(x: Float, y: Float) -> Float {
            guard let (from, to) = easing else { return 1 }
            let way = (x: to.x - from.x, y: to.y - from.y)
            return max(0, min(1, ((x - from.x) * way.x + (y - from.y) * way.y) / (way.x * way.x + way.y * way.y)))
        }
    }

    /// Decision 2308: the way across to another station landmark, `nil`
    /// for none. Where the other does not stand, the model is as it is
    /// without one.
    public let connection: Connection?

    public init(railHeight: Float? = nil, suppressesPlatforms: PlatformSuppression = .none, guideway: Guideway? = nil,
                keepsBelow: Float = 0, maxRailAboveGround: Float? = nil, minRailHeight: Float = 0, maxShift: Float? = nil,
                ownsPlatforms: Bool = false, clearsGroundPlatforms: Bool = false, unfilled: [(x: Float, y: Float)] = [],
                hasSheetPlatforms: Bool = false,
                middle: (x: Float, y: Float) = (0, 0), clearsBetweenTracks: Bool = false, platformReach: Float = 0,
                connection: Connection? = nil) {
        self.railHeight = railHeight
        self.suppressesPlatforms = suppressesPlatforms
        self.guideway = guideway
        self.keepsBelow = keepsBelow
        self.maxRailAboveGround = maxRailAboveGround
        self.minRailHeight = minRailHeight
        self.maxShift = maxShift
        self.ownsPlatforms = ownsPlatforms
        self.clearsGroundPlatforms = clearsGroundPlatforms
        self.unfilled = unfilled
        self.hasSheetPlatforms = hasSheetPlatforms
        self.middle = middle
        self.clearsBetweenTracks = clearsBetweenTracks
        self.platformReach = platformReach
        self.connection = connection
    }
}

/// The registered landmarks: the list is `Map3DLandmarkRegistryList.swift`'s.
package enum Map3DLandmarkRegistry {}

/// A landmark's faces in its own metres (x right, y back, z up), each
/// vertex with its u and v in metres for its line pattern.
package struct LandmarkMesh {
    package typealias P2 = (x: Float, y: Float)
    package typealias P3 = (x: Float, y: Float, z: Float)

    /// No small parts when false (the far model).
    package let full: Bool
    package var vertices: [Map3DVertex] = []
    package var indices: [UInt32] = []

    package init(full: Bool) { self.full = full }

    package static let curtain = Map3DVertex.curtainGlass, plain = Map3DVertex.plain
    package static let tiles = Map3DVertex.roofTiles, floors = Map3DVertex.floorLines

    package mutating func tri(_ a: P3, _ b: P3, _ c: P3, _ color: UInt32, _ layer: Float, _ uv: [P2]? = nil) {
        let e1 = Map3DPoint(b.x - a.x, b.y - a.y, b.z - a.z), e2 = Map3DPoint(c.x - a.x, c.y - a.y, c.z - a.z)
        guard let n = e1.cross(e2).normalized else { return }
        let uvs = uv ?? [(0, 0), (0, 0), (0, 0)]
        let base = UInt32(vertices.count)
        for (p, t) in zip([a, b, c], uvs) {
            vertices.append(Map3DVertex(Map3DPoint(p.x, p.y, p.z), normal: n, color: color, u: t.x, v: t.y, layer: layer))
        }
        indices += [base, base + 1, base + 2]
    }

    /// `a b c d` counter-clockwise seen from outside.
    package mutating func quad(_ a: P3, _ b: P3, _ c: P3, _ d: P3, _ color: UInt32, _ layer: Float, _ uv: [P2]? = nil) {
        let uv = uv ?? [(0, 0), (0, 0), (0, 0), (0, 0)]
        tri(a, b, c, color, layer, [uv[0], uv[1], uv[2]])
        tri(a, c, d, color, layer, [uv[0], uv[2], uv[3]])
    }

    package static func distance(_ a: P2, _ b: P2) -> Float { ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot() }

    /// Walls between two closed rings at heights `z0` and `z1`, facing
    /// out; u along the ring and v up, in metres.
    package mutating func wallBand(_ ring0: [P2], _ z0: Float, _ ring1: [P2], _ z1: Float, _ color: UInt32, _ layer: Float) {
        band(ring0, Array(repeating: z0, count: ring0.count), ring1, Array(repeating: z1, count: ring1.count), color, layer)
    }

    /// Like ``wallBand``, but each ring point at its own height.
    package mutating func band(_ ring0: [P2], _ zs0: [Float], _ ring1: [P2], _ zs1: [Float], _ color: UInt32, _ layer: Float) {
        var u: Float = 0
        for k in ring0.indices {
            let j = (k + 1) % ring0.count
            let a0 = ring0[k], b0 = ring0[j], a1 = ring1[k], b1 = ring1[j]
            let w = Self.distance(a0, b0)
            quad((a0.x, a0.y, zs0[k]), (b0.x, b0.y, zs0[j]), (b1.x, b1.y, zs1[j]), (a1.x, a1.y, zs1[k]), color, layer,
                 [(u, zs0[k]), (u + w, zs0[j]), (u + w, zs1[j]), (u, zs1[k])])
            u += w
        }
    }

    package mutating func cap(_ ring: [P2], _ z: Float, _ color: UInt32, _ layer: Float = Self.plain) {
        let n = Float(ring.count)
        let c = (x: ring.reduce(0) { $0 + $1.x } / n, y: ring.reduce(0) { $0 + $1.y } / n)
        for k in ring.indices {
            let a = ring[k], b = ring[(k + 1) % ring.count]
            tri((c.x, c.y, z), (a.x, a.y, z), (b.x, b.y, z), color, layer, [c, a, b])
        }
    }

    package mutating func box(_ x0: Float, _ y0: Float, _ z0: Float, _ x1: Float, _ y1: Float, _ z1: Float, _ color: UInt32, _ layer: Float,
                      top: UInt32? = nil) {
        let ring: [P2] = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
        wallBand(ring, z0, ring, z1, color, layer)
        cap(ring, z1, top ?? color, Self.plain)
    }

    /// A rectangle's outline, each side cut into `perSide` pieces,
    /// counter-clockwise from the front-left corner; with each point, how
    /// far (0 to 1) it is from the nearest corner along its side.
    package static func rectRing(_ hx: Float, _ hy: Float, perSide: Int = 12) -> (points: [P2], near: [Float]) {
        let corners: [P2] = [(-hx, -hy), (hx, -hy), (hx, hy), (-hx, hy)]
        var points: [P2] = [], near: [Float] = []
        for c in 0..<4 {
            let a = corners[c], b = corners[(c + 1) % 4]
            for s in 0..<perSide {
                let t = Float(s) / Float(perSide)
                points.append((a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t))
                near.append(min(t, 1 - t) * 2)
            }
        }
        return (points, near)
    }

    /// Pilasters `step` apart round a rectangle's walls, standing `depth`
    /// proud, and between them the wall's glass panels.
    package mutating func pilasters(_ hx: Float, _ hy: Float, _ z0: Float, _ z1: Float, step: Float, depth: Float, width: Float,
                            _ color: UInt32, panel: UInt32, panelLayer: Float) {
        let corners: [P2] = [(-hx, -hy), (hx, -hy), (hx, hy), (-hx, hy)]
        for c in 0..<4 {
            let a = corners[c], b = corners[(c + 1) % 4]
            let length = Self.distance(a, b)
            let dx = (b.x - a.x) / length, dy = (b.y - a.y) / length
            let ox = dy, oy = -dx
            if full {
                let n = max(1, Int((length / step).rounded()))
                for s in 0...n {
                    let t = Float(s) / Float(n) * length
                    let x = a.x + dx * t, y = a.y + dy * t, w = width / 2
                    let p: [P2] = [(x - dx * w, y - dy * w), (x + dx * w, y + dy * w),
                                   (x + dx * w + ox * depth, y + dy * w + oy * depth), (x - dx * w + ox * depth, y - dy * w + oy * depth)]
                    wallBand(p, z0, p, z1, color, Self.plain)
                }
            }
            quad((a.x, a.y, z0), (b.x, b.y, z0), (b.x, b.y, z1), (a.x, a.y, z1), panel, panelLayer,
                 [(0, z0), (length, z0), (length, z1), (0, z1)])
        }
    }
}

extension LandmarkMesh {
    /// Reads `tools/landmarks/glb_to_swift.py`'s encoding: the vertex
    /// count (UInt16), each vertex x and y in centimetres (Int16) and z in
    /// centimetres (UInt16), the triangle count (UInt16), each triangle's
    /// three vertex indices (UInt16) and `palette` index (UInt8),
    /// little-endian; whole or not at all. Its `glass` walls are curtain
    /// glass (decision 817), u metres along the wall and v metres up; its
    /// `bandedGlass` walls floor-lined glass. Decision 2242: its `floodlit`
    /// and `glowing` parts take their light after dark on every face, a
    /// roof's and a soffit's too, and by day are the plain colour.
    package static func decodedLandmark(_ bytes: [UInt8], full: Bool, palette: [UInt32], glass: Set<Int>, bandedGlass: Set<Int> = [],
                                floodlit: Set<Int> = [], glowing: Set<Int> = []) -> LandmarkMesh? {
        var at = 0
        func u16() -> Int? {
            guard at + 2 <= bytes.count else { return nil }
            defer { at += 2 }
            return Int(UInt16(bytes[at]) | UInt16(bytes[at + 1]) << 8)
        }
        guard let vertexCount = u16() else { return nil }
        var points: [LandmarkMesh.P3] = []
        points.reserveCapacity(vertexCount)
        for _ in 0..<vertexCount {
            guard let x = u16(), let y = u16(), let z = u16() else { return nil }
            func signed(_ n: Int) -> Float { Float(Int16(truncatingIfNeeded: n)) / 100 }
            points.append((signed(x), signed(y), Float(z) / 100))
        }
        guard let triangleCount = u16() else { return nil }
        var mesh = LandmarkMesh(full: full)
        for _ in 0..<triangleCount {
            guard let a = u16(), let b = u16(), let c = u16(), at < bytes.count else { return nil }
            let paint = Int(bytes[at])
            at += 1
            guard [a, b, c].allSatisfy(points.indices.contains), palette.indices.contains(paint) else { return nil }
            let (p, q, s) = (points[a], points[b], points[c])
            let n = Map3DPoint(q.x - p.x, q.y - p.y, q.z - p.z).cross(Map3DPoint(s.x - p.x, s.y - p.y, s.z - p.z)).normalized
            if glass.contains(paint) || bandedGlass.contains(paint), let n, abs(n.z) < 0.7, let along = Map3DPoint(-n.y, n.x, 0).normalized {
                let uv = [p, q, s].map { (x: $0.x * along.x + $0.y * along.y, y: $0.z) }
                mesh.tri(p, q, s, palette[paint], bandedGlass.contains(paint) ? LandmarkMesh.floors : LandmarkMesh.curtain, uv)
            } else {
                let layer = glowing.contains(paint) ? Map3DVertex.glowing : floodlit.contains(paint) ? Map3DVertex.floodlit : LandmarkMesh.plain
                mesh.tri(p, q, s, palette[paint], layer)
            }
        }
        guard at == bytes.count else { return nil }
        return mesh
    }
}
