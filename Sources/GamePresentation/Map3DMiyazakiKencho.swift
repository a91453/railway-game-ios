// The main building of the Miyazaki Prefectural Office (宮崎県庁本館),
// finished in 1932, on the Miyazaki end of the Japan map (the `fukuoka`
// pack, decision 1128): its two three-storey wings in scratched brown
// tile over a grey stone base, the buttresses rising past the parapet,
// the Gothic central tower with its clock, the granite porte-cochère on
// its south front and the two tall Canary palms either side of it, and
// the north wing a storey higher with its canopied door. Modelled by the
// local studio from photographs and OSM relation 3817243
// (the private assets repository's
// `game-art-previews/docs/art/miyazaki-landmark-kencho-2026-12/revision-2`,
// #1019; lessons in `docs/studio/lessons/miyazaki-landmark-kencho.md`),
// its walls squared to x and y by turning the outline 3.64°, turned back
// here (its long side 86.3° east of north, its front facing 176.4°) and
// written by `tools/landmarks/glb_to_swift.py --centre --turn 3.64
// --raise 2.5` (``encoded``, raised by the 2.5 m its base reaches into the
// ground).

import Map3DMeshData

/// The Miyazaki Prefectural Office's main building (1932), Miyazaki
/// (decision 1141).
enum Map3DMiyazakiKencho {
    /// tile (kyushuGold), base (ballast), mouldings and clock
    /// (limestoneWarm), porch (granite), roof (trackPaving), windows and
    /// doorways (mtrCharcoal), palm fronds (bracketGreen), palm trunks
    /// (arcade): all existing ``Map3DPalette`` slots, as the studio's
    /// README lists them.
    static let palette: [UInt32] = [
        Map3DPalette.kyushuGold,
        Map3DPalette.ballast,
        Map3DPalette.limestoneWarm,
        Map3DPalette.granite,
        Map3DPalette.trackPaving,
        Map3DPalette.mtrCharcoal,
        Map3DPalette.bracketGreen,
        Map3DPalette.arcade,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "miyazaki-kencho", map: "fukuoka",
        // The middle of OSM relation 3817243's outline (31.9110436,
        // 131.4238842), the studio's origin, plus `--centre`'s shift: the
        // palms and porch take the model's middle 5.69 m south of it.
        latitude: 31.9109923, longitude: 131.4238842,
        // Its floor on the ground at its middle, its base 2.5 m into the
        // ground (GSI 5 m DEM: 1.5 m of fall under it).
        sink: 2.5,
        palette: palette,
        glass: [5], floodlit: [2, 3],
        encoded: encoded,
        // 72.8 m by 48.1 m (OSM), the porch and palms reaching 14 m further
        // south; 22.2 m to the tower's pinnacles over the 2.5 m base.
        size: (76.16, 67.10, 24.70))
}

extension Map3DMiyazakiKencho {
    static var encoded: [String: String] { Map3DMeshData.Map3DMiyazakiKenchoMesh.encoded }
}
