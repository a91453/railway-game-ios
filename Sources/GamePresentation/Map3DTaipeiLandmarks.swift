import Foundation
import GameCore

// Decision 370 (step 2): Taipei 101 (since decision 1899 the studio's
// model, `Map3DTaipei101`) and Taipei Main Station in the model look,
// where they stand. Their plans and heights are OpenStreetMap's
// (ODbL; read from osmtoday's Taiwan extract of 2026-10-23, the same data
// Overture's release 2026-10-21.0 carries for them): 101's building
// relation 11551064 and its parts, the station's way 23641610. The
// details the map does not hold and the colours and line patterns come
// from the preview's `landmarks.py` and `compose_palettes.py`
// (`PALETTES[1.0]`), in the reference repository's
// `Railway/game-art-previews/docs/art/map3d-mapbox-look-2026-10-23/scripts/`.
// The station is the local studio's model since decision 1900
// (``Map3DTaipeiLandmark/studio``).

/// Decision 370, 431, 457, 548, 550, 581, 592: the landmarks, each built in its own metres (x right,
/// y back, z up, its middle at the origin), then stood where it is.
enum Map3DTaipeiLandmark: CaseIterable, Sendable {
    case taipei101, taipeiMainStation, kaohsiungMainStation, kaohsiung85SkyTower, shinKongLifeTower
    // Decision 592: Kaohsiung Harbor's music center (its swing bridge is
    // ``Map3DGreatHarborBridge`` since decision 2002, its two ferry terminals
    // ``Map3DGushanFerry`` and ``Map3DCijinFerry`` since decision 2280).
    case kaohsiungMusicCenter
    // Decision 457: central Taipei's palace-style landmarks and old gates.
    case chiangKaiShekMemorialHall, libertySquareGate, nationalTheater, nationalConcertHall, presidentialOffice, ximenRedHouse
    case sunYatSenMemorialHall, grandHotel

    /// Where the landmark's middle stands (`placement.json`), and how far
    /// it is turned about the up axis, degrees east of north as the
    /// preview's group is.
    var latitude: Double {
        switch self {
        case .taipei101: 25.033946307135494
        case .taipeiMainStation: 25.0477174
        case .kaohsiungMainStation: 22.6394462
        case .kaohsiung85SkyTower: 22.611616109117193
        case .shinKongLifeTower: 25.04598631427511
        case .kaohsiungMusicCenter: 22.6180431
        case .chiangKaiShekMemorialHall: 25.0346856
        case .libertySquareGate: 25.0366529
        case .nationalTheater: 25.0353161
        case .nationalConcertHall: 25.0369989
        case .presidentialOffice: 25.0399911
        case .ximenRedHouse: 25.0420801
        case .sunYatSenMemorialHall: 25.0400042
        case .grandHotel: 25.0785629
        }
    }
    var longitude: Double {
        switch self {
        case .taipei101: 121.56455513294843
        case .taipeiMainStation: 121.51711425
        case .kaohsiungMainStation: 120.3025654
        case .kaohsiung85SkyTower: 120.3001601108381
        case .shinKongLifeTower: 121.51531117744537
        case .kaohsiungMusicCenter: 120.2888741
        case .chiangKaiShekMemorialHall: 121.5217163
        case .libertySquareGate: 121.5177174
        case .nationalTheater: 121.5182223
        case .nationalConcertHall: 121.5192192
        case .presidentialOffice: 121.5119850
        case .ximenRedHouse: 121.5065053
        case .sunYatSenMemorialHall: 121.5602918
        case .grandHotel: 121.5262637
        }
    }
    var rotation: Float {
        switch self {
        case .taipei101: 0
        case .taipeiMainStation: 169.5
        case .kaohsiungMainStation: 0
        case .kaohsiung85SkyTower: 108.5
        case .shinKongLifeTower: 90.5
        case .kaohsiungMusicCenter: 51.1
        case .chiangKaiShekMemorialHall: 242
        case .libertySquareGate: 242
        case .nationalTheater: 152
        case .nationalConcertHall: 332
        case .presidentialOffice: 84
        case .ximenRedHouse: 165
        case .sunYatSenMemorialHall: 358
        case .grandHotel: 338
        }
    }
    /// Decision 1162: the colour of the yard it lays round its foot, level
    /// on the highest drawn ground under it, or `nil` to stand on the
    /// lowest ground at its body's corners (the Changhua Roundhouse's gravel
    /// was the first; decision 2252's model stands in the registry). Its
    /// later note (LANDMARK-GROUND): the six whose uphill side the
    /// ground was drawn over by 0.65 m to 2 m, each on a base the colour
    /// of the lowest band of its own walls or terrace, so the base reads
    /// as that band carried down to the ground; and the Grand Hotel's
    /// terrace wall (``hillsideEntrance``).
    var yard: UInt32? {
        switch self {
        case .taipei101: Map3DPalette.arcade
        case .kaohsiungMainStation, .ximenRedHouse: Self.palette["plinth"]
        // Decision 1900: the studio's plinth stone and terrace stone.
        case .taipeiMainStation, .grandHotel: Map3DPalette.limestoneWarm
        case .chiangKaiShekMemorialHall: Map3DPalette.tankWhite
        case .kaohsiungMusicCenter: Self.palette["gateStone"]
        default: nil
        }
    }

    /// Whether its ``yard`` is a base under each part of its foot rather
    /// than one under the whole of it: Kaohsiung Main Station, whose two
    /// towers stand apart with its canopy's plazas between them
    /// (decision 2003); one base under both would lie over those.
    var yardByPart: Bool { self == .kaohsiungMainStation }
    /// The least a base shows (metres) for it to be built at all: none on
    /// level ground.
    static let partLeast: Float = 0.05

    /// Where its entrance is (its model's metres) when it is set into its
    /// hillside as decision 913's are: its floor is on the drawn ground
    /// there, not on the highest ground under it, so its entrance is on
    /// the ground, its uphill side in the hill, and its ``yard`` the
    /// terrace wall under its downhill side, which shows at most
    /// ``LandmarkMesh/plinthMost``. The Grand Hotel on Yuanshan's slope,
    /// the ground falling 13.1 m under it: the front of its porte-cochère
    /// (13.90 m west and 34.40 m south of its middle on the map).
    var hillsideEntrance: LandmarkMesh.P2? { self == .grandHotel ? (x: 0, y: -37.1) : nil }

    /// Decision 1162: how far under its model's foot a ``yard``'s top is,
    /// so a floor a centimetre over that foot is not drawn in the same
    /// plane.
    static let yardUnder: Float = 0.03

    /// Half the length and width of the ground it clears of the city
    /// (`compose_play.py`), and of its body, which the player's track must
    /// keep clear of (the podium and canopy; the station's eaves and
    /// porches).
    var clearing: (x: Float, y: Float) {
        switch self {
        case .taipei101: (82, 82)
        case .taipeiMainStation: (92, 80)
        case .kaohsiungMainStation: (336, 170)
        case .kaohsiung85SkyTower: (78, 40)
        case .shinKongLifeTower: (48, 25)
        case .kaohsiungMusicCenter: (98, 55)
        case .chiangKaiShekMemorialHall: (66, 76)
        case .libertySquareGate: (39.5, 10.5)
        case .nationalTheater: (55, 52.5)
        case .nationalConcertHall: (52.5, 52.5)
        case .presidentialOffice: (67, 53.5)
        case .ximenRedHouse: (47.5, 25.5)
        case .sunYatSenMemorialHall: (62.5, 64.5)
        case .grandHotel: (57.5, 39)
        }
    }
    /// Whether it clears only the cells its model and its ``canopy`` stand
    /// over or come within ``shapeMargin`` of, not the whole of
    /// ``clearing``: Kaohsiung Main Station, whose canopy's arms reach
    /// 327 m east and west of a middle some 200 m across, with the city's
    /// blocks between them (the whole rectangle, 672 m by 340 m, left
    /// those blocks bare).
    var clearsOnlyUnderItself: Bool { self == .kaohsiungMainStation }
    /// Decision 2003: the registered landmark whose ground it clears with
    /// its own: Kaohsiung Main Station's canopy, round these two towers.
    /// A registered landmark clears no cell itself (decision 791), and the
    /// roads run on under this one, 5 to 9 m up: the trees and the game's
    /// own houses along them would stand up through it.
    var canopy: Map3DLandmarkRegistration? { self == .kaohsiungMainStation ? Map3DKaohsiungNewStation.registration : nil }
    /// The station kit profile this landmark stands for, so the kit's
    /// own building gives way where the landmark stands (decision 370,
    /// KAOHSIUNG-KIT-OVERLAP).
    var stationKitProfile: Map3DStationKit.Profile? {
        switch self {
        case .taipeiMainStation: .taipei
        case .kaohsiungMainStation: .kaohsiung
        default: nil
        }
    }
    /// How near its model (metres) a cell is cleared with it.
    static let shapeMargin: Float = 6

    var body: (x: Float, y: Float) {
        switch self {
        case .taipei101: (70.2, 73.4)
        case .taipeiMainStation: (78.7, 63.7)
        case .kaohsiungMainStation: (88.3, 109.4)
        case .kaohsiung85SkyTower: (71.7, 33.9)
        case .shinKongLifeTower: (42.5, 20.2)
        case .kaohsiungMusicCenter: (93.5, 51.0)
        case .chiangKaiShekMemorialHall: (62.2, 73.8)
        case .libertySquareGate: (37.4, 8.5)
        case .nationalTheater: (53.6, 51.8)
        case .nationalConcertHall: (51.2, 51.6)
        case .presidentialOffice: (66.3, 52.5)
        case .ximenRedHouse: (47.1, 24.1)
        case .sunYatSenMemorialHall: (60.8, 63)
        case .grandHotel: (55, 38.5)
        }
    }

    /// The README's colours (`PALETTES[1.0]`), and Decision 431's Imperial
    /// Crown slate roof in the same look.
    static let palette: [String: UInt32] = [
        "glass": 0xC0DDEE, "frame": 0xF9F9F7,
        "wall": 0xF5F1E9, "trim": 0xFBF9F4, "plinth": 0xE4E2DE,
        "soffit": 0xE9E4DB, "flatRoof": 0xE6E4E0,
        // Decision 457: marble and blue tile, gold tile, gate stone, in
        // the same pale look.
        "stone": 0xF1EFEA, "hallWhite": 0xF8F7F3, "blueTile": 0x9DB4D6,
        "vermilion": 0xDC968A, "goldTile": 0xEACB80, "hallWall": 0xF0E8DD,
        "column": 0xB5B6B2, "gateStone": 0xD9D2C6, "greenRidge": 0x98C4AE, "bracket": 0x70A09A, "doorway": 0x5E676D,
        // Each hall's parts keep their order of light to dark: roof, wall,
        // columns, brackets (the memorial hall: wall, roof, doorway).
        // Decision 457 (later): Taipei Main Station's tiles a deeper
        // orange-brown, between the reference models' and the pale look.
        "stationRoof": 0xDDB19C,
    ].mapValues(Map3DColor.rgb)

    /// The model, in full close by, or without its small parts from afar.
    func model(full: Bool) -> LandmarkMesh {
        var mesh = LandmarkMesh(full: full)
        switch self {
        case .taipei101: mesh = Map3DTaipei101.model(full: full)
        case .taipeiMainStation: mesh = studioModel(full: full)
        case .kaohsiungMainStation: mesh.kaohsiungMainStation()
        case .kaohsiung85SkyTower: mesh = studioModel(full: full)
        case .shinKongLifeTower: mesh = studioModel(full: full)
        case .kaohsiungMusicCenter: mesh = Map3DKaohsiungMusicCenter.model(full: full)
        case .chiangKaiShekMemorialHall: mesh = studioModel(full: full)
        case .libertySquareGate: mesh = studioModel(full: full)
        case .nationalTheater: mesh = studioModel(full: full)
        case .nationalConcertHall: mesh = studioModel(full: full)
        case .presidentialOffice: mesh = studioModel(full: full)
        case .ximenRedHouse: mesh = studioModel(full: full)
        case .sunYatSenMemorialHall: mesh = studioModel(full: full)
        case .grandHotel: mesh = studioModel(full: full)
        }
        return mesh
    }
}

/// A landmark's faces in its own metres (x right, y back, z up), each
/// vertex with its u and v in metres for its line pattern.
struct LandmarkMesh {
    typealias P2 = (x: Float, y: Float)
    typealias P3 = (x: Float, y: Float, z: Float)

    /// No small parts when false (the far model).
    let full: Bool
    var vertices: [Map3DVertex] = []
    var indices: [UInt32] = []

    static let curtain = Map3DVertex.curtainGlass, plain = Map3DVertex.plain
    static let tiles = Map3DVertex.roofTiles, floors = Map3DVertex.floorLines

    func colour(_ name: String) -> UInt32 { Map3DTaipeiLandmark.palette[name]! }

    mutating func tri(_ a: P3, _ b: P3, _ c: P3, _ color: UInt32, _ layer: Float, _ uv: [P2]? = nil) {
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
    mutating func quad(_ a: P3, _ b: P3, _ c: P3, _ d: P3, _ color: UInt32, _ layer: Float, _ uv: [P2]? = nil) {
        let uv = uv ?? [(0, 0), (0, 0), (0, 0), (0, 0)]
        tri(a, b, c, color, layer, [uv[0], uv[1], uv[2]])
        tri(a, c, d, color, layer, [uv[0], uv[2], uv[3]])
    }

    static func distance(_ a: P2, _ b: P2) -> Float { ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot() }

    /// Walls between two closed rings at heights `z0` and `z1`, facing
    /// out; u along the ring and v up, in metres.
    mutating func wallBand(_ ring0: [P2], _ z0: Float, _ ring1: [P2], _ z1: Float, _ color: UInt32, _ layer: Float) {
        band(ring0, Array(repeating: z0, count: ring0.count), ring1, Array(repeating: z1, count: ring1.count), color, layer)
    }

    /// Like ``wallBand``, but each ring point at its own height.
    mutating func band(_ ring0: [P2], _ zs0: [Float], _ ring1: [P2], _ zs1: [Float], _ color: UInt32, _ layer: Float) {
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

    mutating func cap(_ ring: [P2], _ z: Float, _ color: UInt32, _ layer: Float = Self.plain) {
        let n = Float(ring.count)
        let c = (x: ring.reduce(0) { $0 + $1.x } / n, y: ring.reduce(0) { $0 + $1.y } / n)
        for k in ring.indices {
            let a = ring[k], b = ring[(k + 1) % ring.count]
            tri((c.x, c.y, z), (a.x, a.y, z), (b.x, b.y, z), color, layer, [c, a, b])
        }
    }

    mutating func box(_ x0: Float, _ y0: Float, _ z0: Float, _ x1: Float, _ y1: Float, _ z1: Float, _ color: UInt32, _ layer: Float,
                      top: UInt32? = nil) {
        let ring: [P2] = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
        wallBand(ring, z0, ring, z1, color, layer)
        cap(ring, z1, top ?? color, Self.plain)
    }

    /// A rectangle's outline, each side cut into `perSide` pieces,
    /// counter-clockwise from the front-left corner; with each point, how
    /// far (0 to 1) it is from the nearest corner along its side.
    static func rectRing(_ hx: Float, _ hy: Float, perSide: Int = 12) -> (points: [P2], near: [Float]) {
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
    mutating func pilasters(_ hx: Float, _ hy: Float, _ z0: Float, _ z1: Float, step: Float, depth: Float, width: Float,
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

    // MARK: Kaohsiung Main Station

    /// Decision 431, 457: the two joint-development towers either side of
    /// Kaohsiung Main Station's canopy. The canopy, its halls and columns
    /// are the studio's, a landmark of their own since decision 2003
    /// (``Map3DKaohsiungNewStation``), as is the preserved 1941 station on
    /// its south plaza (``Map3DKaohsiungOldStation``, decision 1898).
    mutating func kaohsiungMainStation() {
        // Decision 457 (later): the joint-development towers on OSM's plans
        // (way 1298938833 the offices, 1298938834 the hotel; OSM has no
        // height): 10 and 11 floors by the news, 3.5 m a floor (estimated).
        jointTower(Self.kaohsiungOffices, height: 35)
        jointTower(Self.kaohsiungHotel, height: 38.5)
    }

    /// The offices' and the hotel's plans (OSM ways 1298938833 and
    /// 1298938834), counter-clockwise.
    static let kaohsiungOffices: [P2] = Array([
        (-29.8, -19.5), (-33.1, -62.4), (-33.7, -71.2), (-34.8, -84.6), (-35.9, -99.1), (-36.2, -102.1), (-37.3, -104.8), (-39.3, -107.1),
        (-41.8, -108.7), (-44.7, -109.4), (-47.7, -109.2), (-77.9, -106.9), (-80.9, -106.6), (-83.7, -105.5), (-86.0, -103.5),
        (-87.5, -101.0), (-88.3, -98.1), (-88.1, -95.1), (-81.9, -15.5), (-81.7, -12.5), (-80.5, -9.7), (-78.6, -7.5), (-76.0, -5.9),
        (-73.1, -5.2), (-70.1, -5.4), (-39.9, -7.7), (-36.9, -8.0), (-34.1, -9.1), (-31.9, -11.1), (-30.3, -13.6), (-29.6, -16.5)
    ].reversed())
    static let kaohsiungHotel: [P2] = Array([
        (42.3, -16.0), (57.8, -17.1), (61.0, -18.2), (64.1, -20.2), (67.5, -23.5), (69.5, -26.2), (71.7, -29.6), (72.5, -33.0),
        (72.7, -38.9), (71.1, -57.6), (69.8, -61.6), (68.0, -64.9), (65.9, -67.8), (63.0, -70.3), (59.9, -72.0), (56.4, -73.0),
        (51.3, -73.5), (37.8, -72.9), (33.3, -71.8), (31.5, -71.3), (27.6, -69.2), (24.3, -66.3), (21.9, -63.4), (20.1, -59.9),
        (19.1, -54.7), (18.8, -50.3), (18.5, -44.9), (19.6, -35.5), (21.4, -29.0), (24.1, -24.0), (28.6, -19.9), (31.8, -18.0),
        (35.8, -17.0), (39.3, -16.4)
    ].reversed())

    /// A plain glass tower `height` high on `plan`, in the pale look: glass
    /// with white floor bands every third floor close by, a white parapet
    /// and a flat roof; every second corner from afar.
    mutating func jointTower(_ plan: [P2], height h: Float) {
        let ring = full ? plan : plan.indices.filter { $0.isMultiple(of: 2) }.map { plan[$0] }
        wallBand(ring, 0, ring, h - 1.2, colour("glass"), Self.curtain)
        if full {
            for z in stride(from: Float(10.5), to: h - 1.5, by: 10.5) {
                wallBand(ring, z, ring, z + 0.5, colour("frame"), Self.plain)
            }
        }
        wallBand(ring, h - 1.2, ring, h, colour("frame"), Self.plain)
        cap(ring, h, colour("flatRoof"), Self.plain)
    }

    /// The model stood in the scene (x east, y up, z south) with its
    /// middle on `origin` and its foot `ground` high, turned `rotation`
    /// degrees about the up axis as the preview's `place` does.
    func placed(origin: Map3DPoint, ground: Float, rotation: Float) -> Map3DMesh {
        let r = rotation * .pi / 180, c = cos(r), s = sin(r)
        return Map3DMesh(vertices: vertices.map { v in
            let e = v.x * c - v.y * s, n = v.x * s + v.y * c
            let ne = v.nx * c - v.ny * s, nn = v.nx * s + v.ny * c
            return Map3DVertex(Map3DPoint(e + origin.x, v.z + ground, -n + origin.z), normal: Map3DPoint(ne, v.nz, -nn),
                               color: v.color, u: v.u, v: v.v, layer: v.layer)
        }, indices: indices)
    }

    /// The scene points of the rectangle of half sides `x` and `y` round
    /// the model's middle, stood as ``placed(origin:ground:rotation:)``.
    static func corners(_ half: (x: Float, y: Float), origin: Map3DPoint, rotation: Float) -> [Map3DPoint] {
        let r = rotation * .pi / 180, c = cos(r), s = sin(r)
        return [(-half.x, -half.y), (half.x, -half.y), (half.x, half.y), (-half.x, half.y)].map { p in
            Map3DPoint(p.0 * c - p.1 * s + origin.x, 0, -(p.0 * s + p.1 * c) + origin.z)
        }
    }
}

extension Map3DScene.Builder {
    /// Decision 370: Taipei 101 and Taipei Main Station where they stand,
    /// when the scene holds their middle and neither the player's track
    /// nor a platform runs within their body: in full close by, without
    /// their small parts from afar. Returns those built, each with the
    /// 64 m cells of the ground it clears, which keep no city lot or real
    /// building.
    mutating func addTaipeiLandmarks(frame: RealWorldFrame) -> [Map3DTaipeiLandmark: Set<Map3DScene.ChunkKey>] {
        var built: [Map3DTaipeiLandmark: Set<Map3DScene.ChunkKey>] = [:]
        for landmark in Map3DTaipeiLandmark.allCases {
            let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            guard contains(x: place.x, y: place.y) else { continue }
            let centre = point(x: place.x, y: place.y, height: 0)
            let body = LandmarkMesh.corners(landmark.body, origin: centre, rotation: landmark.rotation)
            guard isClearOfTrack(body) else { continue }
            let clearing = LandmarkMesh.corners(landmark.clearing, origin: centre, rotation: landmark.rotation)
            // Decision 1162: on a yard where it lays one, else on the
            // lowest ground at its body's corners.
            let footing = taipeiFooting(landmark, centre: centre)
            let ground = footing.ground
            let saved = target
            var shape = Map3DMesh()
            for (level, full) in [(Target.near, true), (.far, false)] {
                target = level
                var model = landmark.model(full: full)
                for base in footing.bases { model.addPlinth(base.ring, top: base.top, bottom: base.bottom, colour: base.colour) }
                var mesh = model.placed(origin: centre, ground: ground, rotation: landmark.rotation)
                if Map3DSkylineBeacons.holds("\(landmark)") { mesh = Map3DSkylineBeacons.marked(mesh) }
                if full { shape = mesh }
                keepLandmarkColours(mesh.vertices.lazy.map(\.color), at: centre)
                self.mesh(at: centre) { $0.append(mesh) }
            }
            target = saved
            // Kaohsiung's canopy: only the ground under it and beside it,
            // so the blocks between its arms keep their buildings.
            if let canopy = landmark.canopy {
                let place = frame.worldPosition(latitude: canopy.latitude, longitude: canopy.longitude)
                shape.append(canopy.model(full: true).placed(origin: point(x: place.x, y: place.y, height: 0), ground: ground, rotation: 0))
            }
            built[landmark] = landmark.clearsOnlyUnderItself
                ? cells(under: clearing).intersection(cells(under: shape, margin: Map3DTaipeiLandmark.shapeMargin)) : cells(under: clearing)
        }
        return built
    }

    /// A base under a landmark's foot (``LandmarkMesh/addPlinth(_:top:bottom:colour:)``),
    /// in its model's metres.
    typealias TaipeiBase = (ring: [LandmarkMesh.P2], top: Float, bottom: Float, colour: UInt32)

    /// How `landmark` stands with its middle on `centre`: the height of
    /// its model's 0 and the bases under it. On the lowest drawn ground at
    /// its body's corners with none (decision 370), unless it lays a yard
    /// (decision 1162, ``Map3DTaipeiLandmark/yard``): then its foot is on
    /// the highest drawn ground under it, or for one set into its hillside
    /// on the ground at its entrance (``Map3DTaipeiLandmark/hillsideEntrance``),
    /// and a base of the yard's colour reaches from
    /// ``Map3DTaipeiLandmark/yardUnder`` under its foot to
    /// ``LandmarkMesh/plinthTuck`` under the lowest ground: one under the
    /// convex hull of its foot, or one under each part of it
    /// (``Map3DTaipeiLandmark/yardByPart``) that shows.
    mutating func taipeiFooting(_ landmark: Map3DTaipeiLandmark, centre: Map3DPoint) -> (ground: Float, bases: [TaipeiBase]) {
        Self.taipeiFooting(landmark, centre: centre) { drawnGround(x: $0, z: $1) }
    }

    /// The same over the ground `ground` gives at a scene point (x, z):
    /// decision 2357's, which stands one where nothing is built.
    static func taipeiFooting(_ landmark: Map3DTaipeiLandmark, centre: Map3DPoint, ground drawnGround: (Float, Float) -> Float)
        -> (ground: Float, bases: [TaipeiBase]) {
        let body = LandmarkMesh.corners(landmark.body, origin: centre, rotation: landmark.rotation)
        let lowest = body.map { drawnGround($0.x, $0.z) }.min() ?? 0
        guard let colour = landmark.yard else { return (lowest, []) }
        let model = landmark.model(full: true)
        guard landmark.yardByPart || landmark.hillsideEntrance != nil else {
            guard let yard = yard(under: model, colour: colour, centre: centre, rotation: landmark.rotation, ground: drawnGround) else {
                return (lowest, [])
            }
            // A base is built only where the ground falls under it.
            let shows = yard.top - yard.bottom - LandmarkMesh.plinthTuck
            guard shows >= Map3DTaipeiLandmark.partLeast else { return (yard.ground, []) }
            return (yard.ground, [(yard.ring, yard.top, yard.bottom, yard.colour)])
        }
        let parts: (rings: [[LandmarkMesh.P2]], z: Float)? = landmark.yardByPart
            ? model.footConnectedParts() : model.footOutline().map { ([$0.ring], $0.z) }
        guard let foot = parts else { return (lowest, []) }
        let r = landmark.rotation * .pi / 180, c = cos(r), s = sin(r)
        let spans: [(ring: [LandmarkMesh.P2], low: Float, high: Float)] = foot.rings.compactMap { ring in
            let heights = LandmarkMesh.plinthSamples(ring, step: 2).map { p in
                drawnGround(centre.x + p.x * c - p.y * s, centre.z - (p.x * s + p.y * c))
            }
            guard let low = heights.min(), let high = heights.max() else { return nil }
            return (ring, low, high)
        }
        guard let high = spans.map(\.high).max(), let low = spans.map(\.low).min() else { return (lowest, []) }
        let floor = landmark.hillsideEntrance.map { p in
            min(drawnGround(centre.x + p.x * c - p.y * s, centre.z - (p.x * s + p.y * c)), low + LandmarkMesh.plinthMost)
        } ?? high
        let top = foot.z - Map3DTaipeiLandmark.yardUnder
        let bases: [TaipeiBase] = spans.compactMap { span in
            guard floor - span.low >= Map3DTaipeiLandmark.partLeast else { return nil }
            return (span.ring, top, top - (floor - span.low) - LandmarkMesh.plinthTuck, colour)
        }
        return (floor - foot.z, bases)
    }

    /// Decision 1162: where a landmark that lays a yard of `colour` round
    /// its foot (``Map3DTaipeiLandmark/yard``) stands, its model `model`
    /// with its middle on `centre` turned `rotation` degrees: its foot on
    /// the highest drawn ground under the convex hull of its foot, and
    /// that hull a base capped ``Map3DTaipeiLandmark/yardUnder`` under its
    /// foot (under a floor a centimetre over it) down to
    /// ``LandmarkMesh/plinthTuck`` under the lowest ground. `nil` where it
    /// has no foot.
    mutating func yard(under model: LandmarkMesh, colour: UInt32, centre: Map3DPoint, rotation: Float)
        -> (ground: Float, ring: [LandmarkMesh.P2], top: Float, bottom: Float, colour: UInt32)? {
        Self.yard(under: model, colour: colour, centre: centre, rotation: rotation) { drawnGround(x: $0, z: $1) }
    }

    /// The same over the ground `ground` gives at a scene point (x, z).
    static func yard(under model: LandmarkMesh, colour: UInt32, centre: Map3DPoint, rotation: Float, ground drawnGround: (Float, Float) -> Float)
        -> (ground: Float, ring: [LandmarkMesh.P2], top: Float, bottom: Float, colour: UInt32)? {
        guard let foot = model.footOutline() else { return nil }
        let r = rotation * .pi / 180, c = cos(r), s = sin(r)
        let heights = LandmarkMesh.plinthSamples(foot.ring, step: 2).map { p in
            drawnGround(centre.x + p.x * c - p.y * s, centre.z - (p.x * s + p.y * c))
        }
        guard let high = heights.max(), let low = heights.min() else { return nil }
        let top = foot.z - Map3DTaipeiLandmark.yardUnder
        return (high - foot.z, foot.ring, top, top - (high - low) - LandmarkMesh.plinthTuck, colour)
    }

    /// Whether no track comes within 4 m of the rectangle `outline` (its
    /// corners in turn), nor any platform within a metre: as
    /// ``isClear(_:facing:)``, but over the real roads the landmark stands
    /// beside, and over tunnels (the real station's tracks run under it).
    /// Decision 2231: an outline of more than four corners is taken as it
    /// is, bends and all (``Map3DScene/Builder/comes(_:within:of:)``).
    func isClearOfTrack(_ outline: [Map3DPoint]) -> Bool {
        let middle = outline.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * 0.25
        let along = outline[1] - outline[0], across = outline[2] - outline[1]
        guard let facing = along.normalized, let side = across.normalized else { return false }
        let length = along.length / 2, width = across.length / 2
        func near(_ p: Map3DPoint, _ margin: Float) -> Bool {
            guard outline.count <= 4 else { return Self.comes(p, within: margin, of: outline) }
            let d = p - middle
            return abs(d.dot(facing)) < length + margin && abs(d.dot(side)) < width + margin
        }
        if state.track.trackLines.contains(where: { $0.kind != .tunnel && $0.points.contains { near($0, 4) } }) { return false }
        return !state.platforms.laidPlatforms.contains { platform in
            platform.structure != .tunnel && platform.line.contains { near($0, abs(platform.offset) + platform.width / 2 + 1) }
        }
    }

    /// Decision 2231: whether `p`, seen from above, is inside `outline` (its
    /// corners in turn) or less than `margin` metres from it.
    static func comes(_ p: Map3DPoint, within margin: Float, of outline: [Map3DPoint]) -> Bool {
        if Map3DOceanParkRides.contains(outline.map { (x: Double($0.x), y: Double($0.z)) }, x: Double(p.x), y: Double(p.z)) { return true }
        return zip(outline, outline.dropFirst() + outline.prefix(1)).contains { a, b in distance(p, a, b) < margin }
    }
}
