// The five-storied pagoda of Rurikō-ji (瑠璃光寺五重塔), Yamaguchi, built
// in 1442 and a national treasure, on the Yamaguchi end of the Japan map
// (the `fukuoka` pack, decision 1115): its five cypress-bark roofs, each
// narrower than the one below (12.00 m to 9.84 m, as measured on the
// front photograph), only the second storey with a balcony, the white
// plaster between the brackets, the patinated bronze finial 31.2 m up, on
// its stone podium. Modelled by the local studio from photographs and OSM
// way 297966191 (the private assets repository's
// `game-art-previews/docs/art/yamaguchi-landmarks-kintai-rurikoji-2026-12/revision-2`,
// #977; lessons in `docs/studio/lessons/yamaguchi-landmarks-kintai-rurikoji.md`),
// its +x turned onto the outline's sides (106.9° east of north), so its
// front faces 196.9°, toward the pond, and written here by
// `tools/landmarks/glb_to_swift.py --turn -16.9 --raise 1.5` (``encoded``,
// raised by the 1.5 m its podium reaches into the ground).

import Map3DMeshData

/// The Rurikō-ji five-storied pagoda (1442), Yamaguchi (decision 1133).
enum Map3DYamaguchiRurikojiPagoda {
    /// podiumStone (trackPaving), barkRoof (trackInsulator),
    /// ridges (slateRoofTile), plainWood (timberSiding), doors (ballast),
    /// bracketShade (mtrCharcoal), plaster (limestoneWarm), finial
    /// (patinaGreen), waterFlame (mtrRoofSilver): all existing
    /// ``Map3DPalette`` slots, as the studio's README lists them.
    static let palette: [UInt32] = [
        Map3DPalette.trackPaving,
        Map3DPalette.trackInsulator,
        Map3DPalette.slateRoofTile,
        Map3DPalette.timberSiding,
        Map3DPalette.ballast,
        Map3DPalette.mtrCharcoal,
        Map3DPalette.limestoneWarm,
        Map3DPalette.patinaGreen,
        Map3DPalette.mtrRoofSilver,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "yamaguchi-rurikoji-pagoda", map: "fukuoka",
        // The middle of OSM way 297966191, the studio's origin.
        latitude: 34.1901773, longitude: 131.4729143,
        // Its podium's top on the ground at its middle, the podium 1.5 m
        // into the ground (GSI 5 m DEM: 0.70 m of fall under it).
        sink: 1.5,
        palette: palette,
        floodlit: [3, 6],
        encoded: encoded,
        // 12.0 m by 11.8 m turned 16.9°; 31.2 m to the finial over the
        // 1.5 m podium.
        size: (14.92, 14.78, 32.70))
}

extension Map3DYamaguchiRurikojiPagoda {
    static var encoded: [String: String] { Map3DMeshData.Map3DYamaguchiRurikojiPagodaMesh.encoded }
}
