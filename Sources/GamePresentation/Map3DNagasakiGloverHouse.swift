// The former Glover House (旧グラバー住宅), the 1863 clover-plan bungalow
// with its stone-flagged verandas and chimneys in Glover Garden, up the
// hill from Ōura Church and the Ōura Tenshudō tram stop, on the Nagasaki
// end of the Fukuoka map. Modelled by the local studio from photographs and
// OSM way 253877520 (the private assets repository's
// `game-art-previews/docs/art/nagasaki-landmarks-oura-glover-2026-12/revision-3`,
// #930; lessons in `docs/studio/lessons/nagasaki-landmarks-oura-glover.md`),
// turned 12° clockwise, its front bay into the outline's south lobe (the
// turn that covers the most of the outline, 74 %), and written here by
// `tools/landmarks/glb_to_swift.py --centre --turn -12 --raise 2.5`
// (``encoded``, raised so the stone base down the hillside is its 0).

import Map3DMeshData

/// The former Glover House (1863), Nagasaki.
enum Map3DNagasakiGloverHouse {
    /// wallWhite, wallTrim, roofTile, chimneyBrick (the studio kept the name
    /// for the photographs' grey stone), shutterGreen, timberDoor,
    /// stoneBase, paneDark: all existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.terrazzo,
        Map3DPalette.limestoneWarm,
        Map3DPalette.slateRoofTile,
        Map3DPalette.stone,
        Map3DPalette.patinaGreen,
        Map3DPalette.timberSiding,
        Map3DPalette.trackPaving,
        Map3DPalette.mtrCharcoal,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "nagasaki-glover-house", map: "fukuoka",
        // OSM way 253877520's bounding-box centre (32.7340636, 129.8690770),
        // 2.0 m west and 1.5 m north to where the turned model covers the
        // outline best, plus the `--centre` shift (-0.25 m east, +0.55 m north).
        latitude: 32.7340821, longitude: 129.8690530,
        // Its veranda floor on the ground at its middle, the 2.5 m stone
        // base under it reaching down the hillside (the ground falls 2.2 m
        // under its outline, GSI 5 m DEM).
        sink: 2.5,
        palette: palette,
        glass: [7], floodlit: [1],
        encoded: encoded,
        // 34.0 m by 26.0 m turned 12° clockwise, 9.6 m to its chimneys over
        // its 2.5 m base.
        size: (36.25, 28.39, 12.10))
}

extension Map3DNagasakiGloverHouse {
    static var encoded: [String: String] { Map3DMeshData.Map3DNagasakiGloverHouseMesh.encoded }
}
