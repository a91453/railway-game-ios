// Ōura Church (大浦天主堂), the 1864 Gothic church of the Twenty-Six Martyrs
// on the Minamiyamate hillside above the Ōura Tenshudō tram stop, on the
// Nagasaki end of the Fukuoka map: its white three-bay front, octagonal
// copper-green belfry and cross at the north end, facing Nishizaka.
// Modelled by the local studio from photographs and OSM way 243003159
// (the private assets repository's
// `game-art-previews/docs/art/nagasaki-landmarks-oura-glover-2026-12/revision-3`,
// #930; lessons in `docs/studio/lessons/nagasaki-landmarks-oura-glover.md`),
// turned half round (the studio's front, -y, to the north) and written here
// by `tools/landmarks/glb_to_swift.py --centre --turn 180 --raise 4.2`
// (``encoded``, raised so the stone base down the hillside is its 0).

import Map3DMeshData

/// Ōura Church (1864), Nagasaki.
enum Map3DNagasakiOuraChurch {
    /// wallWhite, wallTrim, roofTile, towerMetal, crossGold, timberDoor,
    /// stoneBase, paneDark: all existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.tileWhite,
        Map3DPalette.cityConcreteWalls[4],
        Map3DPalette.slateRoofTile,
        Map3DPalette.patinaGreen,
        Map3DPalette.gold,
        Map3DPalette.timberSiding,
        Map3DPalette.trackPaving,
        Map3DPalette.mtrCharcoal,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "nagasaki-oura-church", map: "fukuoka",
        // OSM way 243003159's bounding-box centre; `--centre` shift (0.00 m,
        // 0.00 m). Its long side lies due north as the outline's (0.0°).
        latitude: 32.7341462, longitude: 129.8701396,
        // Its entrance floor on the ground at its middle, the 4.2 m stone
        // base under it reaching down the hillside (the ground falls 3.9 m
        // under its outline, GSI 5 m DEM).
        sink: 4.2,
        palette: palette,
        glass: [7], floodlit: [1], glowing: [4],
        encoded: encoded,
        // 22.4 m by 31.8 m, 21.55 m to the belfry's cross over its 4.2 m base.
        size: (22.40, 31.80, 25.75))
}

extension Map3DNagasakiOuraChurch {
    static var encoded: [String: String] { Map3DMeshData.Map3DNagasakiOuraChurchMesh.encoded }
}
