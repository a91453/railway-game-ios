// Tsurumaru Castle Goromon (鶴丸城跡御樓門), the 2020 reconstructed two-storey
// castle gate with namako-kabe plasterwork, copper shachihoko and low flanking
// stone walls on the Fukuoka map. Modelled by the local studio from photographs
// and OSM way 810023057 (the private assets repository's
// `game-art-previews/docs/art/kagoshima-historic-landmarks-2026-12/revision-3`;
// lessons in `docs/studio/lessons/kagoshima-historic-landmarks.md`), turned
// 55.4° anticlockwise (+x along 34.6°, -y facing the moat and stone bridge)
// and written by `tools/landmarks/glb_to_swift.py --centre --turn 55.4` (``encoded``).

import Map3DMeshData

/// Tsurumaru Castle Ruins Goromon gate in Kagoshima.
enum Map3DKagoshimaTsurumaruGoromon {
    /// trunk, dark, woodDark, stoneWall, portal, slate, tileWhite, copper:
    /// all existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.trunk,
        Map3DPalette.dark,
        Map3DPalette.cityRoofs[2].color,
        Map3DPalette.arcade,
        Map3DPalette.portal,
        Map3DPalette.cityRoofs[1].color,
        Map3DPalette.tileWhite,
        Map3DPalette.gymGreen,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kagoshima-tsurumaru-goromon", map: "fukuoka",
        // OSM way 810023057 minimum-bounding-box centre (31.5982947,
        // 130.5556703; `--centre` shift 0.00 m).
        latitude: 31.5982947, longitude: 130.5556703,
        palette: palette,
        floodlit: [6],
        encoded: encoded,
        size: (20.50, 26.22, 20.00))
}

extension Map3DKagoshimaTsurumaruGoromon {
    static var encoded: [String: String] { Map3DMeshData.Map3DKagoshimaTsurumaruGoromonMesh.encoded }
}
