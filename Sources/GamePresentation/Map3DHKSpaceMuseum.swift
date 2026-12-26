// Hong Kong Space Museum (香港太空館), the 1980 Stanley Ho Space Theatre
// white ellipsoidal geodesic dome (20.40 m) and cantilevered concave-curved
// exhibition wing with vertical corner pylon, recessed dark-glazed entrance
// lobby, north forecourt shallow pool, exterior north-east spiral stair, and
// low courtyard perimeter wall at 10 Salisbury Road, Tsim Sha Tsui, on the
// Hong Kong map. Modelled from scratch by the local studio from OpenStreetMap
// footprints (way/184731574 outline, way/184731572 dome, way/37664428 west
// wing, way/777994864 curved wing; ODbL 1.0) and street photographs
// (the private assets repository's
// `game-art-previews/docs/art/hk-space-museum-2026-12/revision-1`; lessons in
// `docs/studio/lessons/hk-space-museum.md`), turned 4.2° anticlockwise so its
// local +X axis aligns to its real 85.8° ENE Salisbury Road bearing and
// written here by `tools/landmarks/glb_to_swift.py --turn 4.2 --centre`
// (``encoded``). Decision 1816.

import Map3DMeshData

/// Hong Kong Space Museum at 10 Salisbury Road, Tsim Sha Tsui (decision 1816).
enum Map3DHKSpaceMuseum {
    /// domeWhite (tileWhite), domeGroove (tankSteel), wingWarm (limestoneWarm),
    /// wingTrim (concrete), roofSlate (roofSlate), paneDark (tymetroDark),
    /// plazaPool (water): all 7 existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.tileWhite,
        Map3DPalette.tankSteel,
        Map3DPalette.limestoneWarm,
        Map3DPalette.concrete,
        Map3DPalette.roofSlate,
        Map3DPalette.tymetroDark,
        Map3DPalette.water,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "hk-space-museum", map: "hongkong",
        // OSM way/184731574 surveyed origin (22.2942272, 114.1719122) plus
        // `--turn 4.2 --centre` shift (-4.35 m east, -1.16 m north in
        // RealWorldFrame metres).
        latitude: 22.2942168, longitude: 114.1718699,
        palette: palette,
        glass: [5], floodlit: [0],
        encoded: encoded,
        // 91.00 m by 67.21 m turned 4.2° anticlockwise (bearing 85.8°), 20.40 m to the dome apex.
        size: (93.13, 68.07, 20.40))
}

extension Map3DHKSpaceMuseum {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKSpaceMuseumMesh.encoded }
}
