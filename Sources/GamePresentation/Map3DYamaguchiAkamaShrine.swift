// Akama Shrine's sea gate, the Suitenmon (赤間神宮水天門), Shimonoseki,
// on the Yamaguchi end of the Japan map (the `fukuoka` pack, decision
// 1115): the white plaster "Ryūgū-jō" base with its arched passage, the
// vermilion upper storey and galleries under green copper roofs, the
// drum towers at the two wings, the stone wall with its vermilion fence
// before the arch and the steps up from the sea side to its left. Modelled
// by the local studio from photographs, OSM way 382828684 and GSI's 5 m
// DEM (the private assets repository's
// `game-art-previews/docs/art/yamaguchi-landmarks-akama-2026-12/revision-1`,
// #996; lessons in `docs/studio/lessons/yamaguchi-landmarks-akama.md`).
//
// Decision 1133: at the foot of its steps, facing the strait, the
// studio's pair of komainu (阿形 open-mouthed on the right as one faces
// the shrine, 吽形 on the left) and a stone lantern outside each
// (`jp-shrine-props-komainu-lantern-2026-12/revision-1`, #995; lessons in
// `docs/studio/lessons/jp-shrine-props-komainu-lantern.md`). The komainu
// are the owner's Meshy model rebuilt by the studio, so the data-source
// page says they are AI-generated (``DataSourceCredits``' `meshy`); the
// lantern is the owner's own model from the earlier version. They are
// joined to the gate by `tools/landmarks/compose_glb.py`:
//
//     python3 -I tools/landmarks/compose_glb.py --rename roofSlate=mtrCharcoal \
//         --out yamaguchi-akama-shrine.glb \
//         AKAMA/landmark-yamaguchi-akama-shrine.glb \
//         --part PROPS/jp-shrine-komainu-a.glb@-6.9,0,8.3,-90 \
//         --part PROPS/jp-shrine-komainu-un.glb@-13.56,0,8.3,-90 \
//         --part PROPS/jp-shrine-stone-lantern.glb@-5.6,0,8.4,-90 \
//         --part PROPS/jp-shrine-stone-lantern.glb@-14.85,0,8.4,-90
//
// (and the same with each `-far.glb` for the far model), its long side
// (the studio's +x) turned onto the outline's (53.7° east of north), so
// the gate faces 143.7°, the strait, and written here by
// `tools/landmarks/glb_to_swift.py --centre --turn 36.3 --raise 4.0`
// (``encoded``, raised by the 4 m its stone base reaches down).

import Map3DMeshData

/// The Suitenmon of Akama Shrine, Shimonoseki, with komainu and stone
/// lanterns at the foot of its steps (decision 1133).
enum Map3DYamaguchiAkamaShrine {
    /// trackPaving, stone, granite, arcade, ballast (the steps, wall and
    /// base), tileWhite, limestoneWarm (the plaster), heritageBrick,
    /// terracottaTile (the vermilion), mtrCharcoal, patinaGreen,
    /// slateRoofTile (the roofs and the shade under them), timber (the
    /// ridge ornaments): all existing ``Map3DPalette`` slots, as the
    /// studio's READMEs list them; the far lanterns' fire boxes, the
    /// studio's `roofSlate`, drawn in the near ones' `mtrCharcoal`
    /// (`compose_glb.py --rename`), so the far model has no colour of
    /// its own.
    static let palette: [UInt32] = [
        Map3DPalette.trackPaving,
        Map3DPalette.stone,
        Map3DPalette.granite,
        Map3DPalette.arcade,
        Map3DPalette.ballast,
        Map3DPalette.tileWhite,
        Map3DPalette.limestoneWarm,
        Map3DPalette.heritageBrick,
        Map3DPalette.terracottaTile,
        Map3DPalette.mtrCharcoal,
        Map3DPalette.patinaGreen,
        Map3DPalette.slateRoofTile,
        Map3DPalette.timber,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "yamaguchi-akama-shrine", map: "fukuoka",
        // The middle of OSM way 382828684 (the gate, the studio's origin)
        // with the `--centre` shift: the footprint's middle 0.26 m east
        // and 2.31 m south of it, toward the steps and the wall.
        latitude: 33.9593599, longitude: 130.9488716,
        // The foot of its steps on the ground at its middle, its stone
        // base 4 m down (GSI 5 m DEM: the gate stands 8.6–9.7 m up, on
        // the hillside of the precinct).
        sink: 4.0,
        palette: palette,
        floodlit: [5, 8],
        encoded: encoded,
        // 29.1 m by 14.8 m and the steps, wall and lanterns before it,
        // turned 36.3°; 14.5 m to the ridge ornaments over the 4 m base.
        size: (28.35, 27.77, 18.47))
}

extension Map3DYamaguchiAkamaShrine {
    static var encoded: [String: String] { Map3DMeshData.Map3DYamaguchiAkamaShrineMesh.encoded }
}
