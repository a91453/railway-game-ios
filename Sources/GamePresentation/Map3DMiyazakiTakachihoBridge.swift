// The Takachiho Bridge (高千穂橋梁, 1972), the Takachiho Railway's deck
// truss over the Iwato River's gorge, 105 m from the river bed to the
// rails, once the highest railway bridge in Japan and since the line
// closed (2008) a sight on its own, on the Miyazaki end of the Japan map
// (the `fukuoka` pack, decision 1128): its silver Warren deck trusses on
// five slender concrete piers and two abutments, 353.76 m from abutment
// to abutment (19.2, 58.8, 117.6, 78.4, 58.8 and 19.2 m spans), the rusty
// steel walkways, railings and the single track over them. No line of
// the game runs over it. Modelled by the local studio from photographs,
// the bridge's drawing, OSM way 639991508 and GSI's 5 m DEM
// (the private assets repository's
// `game-art-previews/docs/art/miyazaki-landmark-takachiho-bridge-2026-12/revision-2`,
// #1026; lessons in `docs/studio/lessons/miyazaki-landmark-takachiho-bridge.md`).
//
// Decision 1141 (as decision 1133's Kanmon Bridge): a landmark's mesh
// holds centimetres in 16 bits (±327.67 m from its middle), so the studio
// built it in two halves of 176.88 m that meet over the middle of the
// bridge (98.00 m west of pier P2), each its +x from the Nobeoka end (A1)
// toward Takachiho (A2), 330.5° east of north along the outline's long
// side; each is written by `glb_to_swift.py --centre --turn 119.5 --raise
// 8.0` (``encoded``), raised by the 8 m its piers reach below the river
// bed.

import Map3DMeshData

/// The Takachiho Bridge, in two halves that meet over the gorge.
enum Map3DMiyazakiTakachihoBridge {
    /// concrete (the piers and abutments), stone (the pier caps,
    /// bearings and rail heads), mtrRoofSilver (the trusses), steel (the
    /// bracing, cross beams and the deck's underside), heritageBrick (the
    /// walkways, railings and the rails' webs), trackPaving (the ballast):
    /// all existing colours, as the studio's README lists them.
    static let palette: [UInt32] = [
        Map3DPalette.concrete,
        Map3DPalette.stone,
        Map3DPalette.mtrRoofSilver,
        Map3DPalette.steel,
        Map3DPalette.heritageBrick,
        Map3DPalette.trackPaving,
    ]

    /// The rails' heads 113.56 m over the foot of the piers (105.56 m over
    /// the river bed, the 8 m below): the ``sink`` under ``railLevel``.
    static let railHeight: Float = 113.56

    /// Where its rails stand over the map's datum, both halves at one
    /// height: the mean of the drawn ground at its two abutments (291.4 m
    /// at A1, 286.4 m at A2), so the line comes off the hills at their
    /// level; GSI's 5 m DEM has them at about 296 m over a river bed at
    /// 191.1 m, and the map's 64 m grid draws the gorge's floor some 40 m
    /// higher than that, so the piers' feet stand below its ground. The
    /// map draws no bridge of its own here (OSM's outline is an area).
    static let railLevel: Float = 288.9

    /// 176.88 m by 6.5 m turned 119.5°; 114.15 m from the piers' feet,
    /// 8 m below the river bed, to the railings' tops.
    static let size: (x: Float, y: Float, z: Float) = (92.76, 157.15, 114.15)

    /// The Nobeoka half: from abutment A1, over piers P1 and P2, to the
    /// middle of the 117.6 m main span.
    static let east = Map3DLandmarkRegistration(
        id: "miyazaki-takachiho-bridge-east", map: "fukuoka",
        // 88.44 m toward 150.5° from the middle of OSM way 639991508
        // (32.7073615, 131.3288931), in the map's own metres; `--centre`
        // does not move it.
        latitude: 32.7066688, longitude: 131.3293588,
        baseHeight: railLevel, sink: railHeight,
        palette: palette,
        floodlit: [2],
        encoded: East.encoded,
        size: size)

    /// The Takachiho half: from the middle of the main span, over piers
    /// P3, P4 and P5, to abutment A2.
    static let west = Map3DLandmarkRegistration(
        id: "miyazaki-takachiho-bridge-west", map: "fukuoka",
        // 88.44 m toward 330.5° from the outline's middle.
        latitude: 32.7080542, longitude: 131.3284274,
        baseHeight: railLevel, sink: railHeight,
        palette: palette,
        floodlit: [2],
        encoded: West.encoded,
        size: size)

    /// The Nobeoka half's meshes.
    enum East {}
    /// The Takachiho half's meshes.
    enum West {}
}

extension Map3DMiyazakiTakachihoBridge.East {
    static var encoded: [String: String] { Map3DMeshData.Map3DMiyazakiTakachihoBridgeEastMesh.encoded }
}

extension Map3DMiyazakiTakachihoBridge.West {
    static var encoded: [String: String] { Map3DMeshData.Map3DMiyazakiTakachihoBridgeWestMesh.encoded }
}
