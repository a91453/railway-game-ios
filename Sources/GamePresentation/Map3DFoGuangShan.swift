// Decision 1018, remade by decision 2211: the Fo Guang Shan Buddha Memorial
// Center (佛光山佛陀紀念館) on the Taiwan map, the whole precinct in three
// models: the great bronze Buddha on its tower and terrace; the main hall
// with its stupas, the Bodhi plaza, the avenue and the covered walks along
// it; and the eight pagodas, one model drawn eight times. Modelled by the
// local studio from photographs and OpenStreetMap's outlines (©
// OpenStreetMap contributors, ODbL 1.0) and written here by
// `tools/landmarks/glb_to_swift.py --turn 0 --raise 2.00` (``encoded``;
// decision 2211 has the commands). The avenue's bearing, 110.3°, is in the
// models. Their materials' names are the palette's own; none is glass.
//
// Each stands at the middle of its own footprint. A map is true to size at
// its own middle, so how far apart the three stand differs a little: on one
// of the whole island, which draws Kaohsiung 0.6% small, the Buddha's
// terrace ends 4 m from the hall and the walks' ramps 0.4 m on the pagodas'
// own terraces; on a 16 km map of Kaohsiung 6 m and 0.7 m.

import Map3DMeshData

/// The ground the precinct stands on.
enum Map3DFoGuangShan {
    /// How far the models go into the ground.
    static let sink: Float = 2.00

    /// One level under the whole precinct, the Bodhi plaza's (the middle of
    /// the map's heights there). The map's ground falls 24 m from the hill
    /// behind the hall to the eighth pagoda: with each on its own ground the
    /// walks' ramps would end in the air. It lies askew of the map between
    /// two hillsides, which a level rectangle round it would cut away.
    static let ground = Map3DSurveyedGround(id: "fgs-buddha-museum", latitude: 22.7566935, longitude: 120.4423730, corners: [], level: (60.5, [
        // Round the Buddha, the hall and the plaza, the pagodas between
        // their walks, and the walks' narrow eastern end.
        (-377.4, 109.7), (-357.9, 162.3), (-326.5, 154.9), (-272.8, 161.7), (-149.0, 115.9), (-35.8, 76.2),
        (6.7, 64.2), (246.8, -24.6), (233.8, -59.8), (287.2, -79.6), (267.6, -132.6), (214.2, -112.8),
        (200.6, -149.4), (-39.5, -60.6), (-77.4, -36.4), (-232.2, 20.8), (-312.7, 53.8), (-347.4, 98.6),
    ]))
}

/// The bronze Buddha seated on the light tower (佛光樓), its podium and the
/// terrace toward the hall.
enum Map3DFoGuangShanBuddha {
    static let palette: [UInt32] = [
        Map3DPalette.slatGold, Map3DPalette.trunk, Map3DPalette.limestoneWarm, Map3DPalette.plaza, Map3DPalette.terrazzo,
        Map3DPalette.concrete, Map3DPalette.platform, Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.arcade,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "fgs-big-buddha", map: "taiwan",
        latitude: 22.7576968, longitude: 120.4393180,
        sink: Map3DFoGuangShan.sink,
        palette: palette,
        floodlit: [0],
        encoded: encoded,
        // The top of its head 86.5 m over the plaza.
        size: (108.84, 90.53, 88.50))
}

/// The main hall (本館) with its five stupas, the Bodhi plaza and its two
/// towers, the avenue, and the covered walks on both sides of it.
enum Map3DFoGuangShanMainHall {
    static let palette: [UInt32] = [
        Map3DPalette.slatGold, Map3DPalette.trunk, Map3DPalette.limestoneWarm, Map3DPalette.plaza, Map3DPalette.terrazzo,
        Map3DPalette.concrete, Map3DPalette.platform, Map3DPalette.terracottaTile, Map3DPalette.heritageBrick,
        Map3DPalette.signBracket, Map3DPalette.arcade,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "fgs-main-hall", map: "taiwan",
        latitude: 22.7566935, longitude: 120.4423730,
        sink: Map3DFoGuangShan.sink,
        palette: palette,
        floodlit: [0, 3, 5],
        encoded: encoded,
        // Along the avenue, not the box round it, 292 m from north to south.
        body: [(-291.12, 33.35), (253.49, -168.11), (299.02, -45.01), (-245.58, 156.45)],
        size: (572.06, 291.96, 46.00))
}

/// The eight pagodas (八塔), one model at each pagoda's place.
enum Map3DFoGuangShanPagodas {
    static let palette: [UInt32] = [
        Map3DPalette.slatGold, Map3DPalette.trunk, Map3DPalette.limestoneWarm, Map3DPalette.concrete, Map3DPalette.terracottaTile,
        Map3DPalette.heritageBrick, Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.arcade,
    ]

    /// Decision 1989: the one mesh all eight are drawn from.
    static let sharedMesh = "fgs-pagoda"
    /// Lit at night (decision 2242): the finial (slatGold) and the tiled
    /// eaves (terracottaTile), in their own colours. Glowing, not floodlit:
    /// the eight are drawn as instances of one mesh, whose stage has no
    /// floodlit layer (`Map3DCityKitPrototypes.Prototype`).
    static let glowing: Set<Int> = [0, 4]

    /// The pagoda's near and far meshes under the landmark `id`'s names.
    static func model(as id: String) -> [String: String] {
        [id: encoded["fgs-pagoda"] ?? "", id + "-far": encoded["fgs-pagoda-far"] ?? ""]
    }

    private static let size: (x: Float, y: Float, z: Float) = (32.90, 28.76, 40.00)

    // OSM way 471316484 (一教塔).
    static let first = Map3DLandmarkRegistration(id: "fgs-pagoda-1", map: "taiwan", latitude: 22.7562430, longitude: 120.4423501,
        sink: Map3DFoGuangShan.sink, palette: palette, glowing: glowing,
        encoded: model(as: "fgs-pagoda-1"), size: size, sharedMesh: sharedMesh)
    // OSM way 471316481 (二眾塔).
    static let second = Map3DLandmarkRegistration(id: "fgs-pagoda-2", map: "taiwan", latitude: 22.7570115, longitude: 120.4426526,
        sink: Map3DFoGuangShan.sink, palette: palette, glowing: glowing,
        encoded: model(as: "fgs-pagoda-2"), size: size, sharedMesh: sharedMesh)
    // OSM way 526772902 (三好塔).
    static let third = Map3DLandmarkRegistration(id: "fgs-pagoda-3", map: "taiwan", latitude: 22.7560389, longitude: 120.4429438,
        sink: Map3DFoGuangShan.sink, palette: palette, glowing: glowing,
        encoded: model(as: "fgs-pagoda-3"), size: size, sharedMesh: sharedMesh)
    // OSM way 526772901 (四給塔).
    static let fourth = Map3DLandmarkRegistration(id: "fgs-pagoda-4", map: "taiwan", latitude: 22.7567998, longitude: 120.4432277,
        sink: Map3DFoGuangShan.sink, palette: palette, glowing: glowing,
        encoded: model(as: "fgs-pagoda-4"), size: size, sharedMesh: sharedMesh)
    // OSM way 526772903 (五和塔).
    static let fifth = Map3DLandmarkRegistration(id: "fgs-pagoda-5", map: "taiwan", latitude: 22.7558383, longitude: 120.4435289,
        sink: Map3DFoGuangShan.sink, palette: palette, glowing: glowing,
        encoded: model(as: "fgs-pagoda-5"), size: size, sharedMesh: sharedMesh)
    // OSM way 526772905 (六度塔).
    static let sixth = Map3DLandmarkRegistration(id: "fgs-pagoda-6", map: "taiwan", latitude: 22.7565911, longitude: 120.4438294,
        sink: Map3DFoGuangShan.sink, palette: palette, glowing: glowing,
        encoded: model(as: "fgs-pagoda-6"), size: size, sharedMesh: sharedMesh)
    // OSM way 526772904 (七誡塔).
    static let seventh = Map3DLandmarkRegistration(id: "fgs-pagoda-7", map: "taiwan", latitude: 22.7556303, longitude: 120.4441159,
        sink: Map3DFoGuangShan.sink, palette: palette, glowing: glowing,
        encoded: model(as: "fgs-pagoda-7"), size: size, sharedMesh: sharedMesh)
    // OSM way 526772906 (八道塔).
    static let eighth = Map3DLandmarkRegistration(id: "fgs-pagoda-8", map: "taiwan", latitude: 22.7563930, longitude: 120.4444228,
        sink: Map3DFoGuangShan.sink, palette: palette, glowing: glowing,
        encoded: model(as: "fgs-pagoda-8"), size: size, sharedMesh: sharedMesh)
}

extension Map3DFoGuangShanBuddha {
    static var encoded: [String: String] { Map3DMeshData.Map3DFoGuangShanBuddhaMesh.encoded }
}

extension Map3DFoGuangShanMainHall {
    static var encoded: [String: String] { Map3DMeshData.Map3DFoGuangShanMainHallMesh.encoded }
}

extension Map3DFoGuangShanPagodas {
    static var encoded: [String: String] { Map3DMeshData.Map3DFoGuangShanPagodasMesh.encoded }
}
