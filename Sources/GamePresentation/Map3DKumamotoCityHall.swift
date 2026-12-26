// Decision 1018 (續 7): Kumamoto City Hall (熊本市役所本庁舎) across the
// tramway from Kumamoto Castle on the Fukuoka map's south end: the 15-storey
// cream-striped administrative tower (64.10 m with penthouse) joined to the
// lower dark-brown assembly hall and south-east podium. Modelled by the local
// studio from photographs and OSM way 331478319 (the private assets repository's
// `game-art-previews/docs/art/kumamoto-city-hall-2026-11/revision-2`; lessons
// in `docs/studio/lessons/kumamoto-city-hall.md`), turned 126.8° clockwise
// (+x along SW 216.8°, -y facing NW 306.8° toward the tramway and castle) and
// written by `tools/landmarks/glb_to_swift.py --centre --turn -126.8` (``encoded``).

import Map3DMeshData

/// Kumamoto City Hall main building and assembly hall.
enum Map3DKumamotoCityHall {
    /// schoolWalls, dark, cityRoofBrown, ochre, concrete, tinRoofBrown, glassBlueGrey:
    /// all existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.schoolWalls,
        Map3DPalette.dark,
        Map3DPalette.cityRoofs[2].color,
        Map3DPalette.houseWalls[6].color,
        Map3DPalette.concrete,
        Map3DPalette.tinRoofs[4],
        Map3DPalette.cityOfficeWalls[5],
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kumamoto-city-hall", map: "fukuoka",
        // OSM way 331478319 minimum-bounding-box centre (+2.725 m east,
        // +3.7175 m north of survey centre 32.8032369, 130.7080359) plus
        // `--centre` shift (-2.62 m east, -1.37 m north).
        latitude: 32.8032581, longitude: 130.7080370,
        palette: palette,
        glass: [1, 6],
        encoded: encoded,
        size: (106.08, 123.24, 64.10))
}

extension Map3DKumamotoCityHall {
    static var encoded: [String: String] { Map3DMeshData.Map3DKumamotoCityHallMesh.encoded }
}
