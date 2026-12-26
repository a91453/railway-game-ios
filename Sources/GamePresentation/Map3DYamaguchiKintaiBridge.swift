// Kintai Bridge (錦帯橋), Iwakuni, the 1673 wooden bridge of five arches
// over the Nishiki River, rebuilt as it was in 2001–2004, on the Yamaguchi
// end of the Japan map (the `fukuoka` pack, decision 1115): its three tall
// middle arches and two lower end spans on X-braced wooden trestles, the
// four cutwater stone piers and the two stone abutments, the pale
// weathered deck, the dark grey railings and the dark ribs under the
// arches. Modelled by the local studio from photographs, Iwakuni City's
// figures and OSM way 34582350 (the private assets repository's
// `game-art-previews/docs/art/yamaguchi-landmarks-kintai-rurikoji-2026-12/revision-2`,
// #977; lessons in `docs/studio/lessons/yamaguchi-landmarks-kintai-rurikoji.md`),
// its +x (the bridge's axis) turned onto the way's line (307.0° east of
// north, toward the castle-town bank) and written here by
// `tools/landmarks/glb_to_swift.py --turn 143.0 --raise 4.0` (``encoded``,
// raised by the 4 m its piers and abutments reach under the river).

import Map3DMeshData

/// Kintai Bridge (1673), Iwakuni. Its deck's ends, 10.25 m over the
/// model's foot, are set level with the drawn ground on the two banks
/// (``Map3DLandmarkRegistration/deck``), and the map's own footbridge
/// under it is left out (decision 1133).
enum Map3DYamaguchiKintaiBridge {
    /// riverbedStone, pierStone, capGranite, deckWood (limestoneWarm),
    /// railing (arcade), saddleTimber (timber), archRibs (timberSiding):
    /// all existing ``Map3DPalette`` slots, as the studio's README lists
    /// them.
    static let palette: [UInt32] = [
        Map3DPalette.trackPaving,
        Map3DPalette.stone,
        Map3DPalette.granite,
        Map3DPalette.limestoneWarm,
        Map3DPalette.arcade,
        Map3DPalette.timber,
        Map3DPalette.timberSiding,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "yamaguchi-kintai-bridge", map: "fukuoka",
        // The middle of OSM way 34582350 (its ends 34.1671096, 132.1791683
        // and 34.1681743, 132.1774712), the studio's origin.
        latitude: 34.1676420, longitude: 132.1783198,
        // The deck's ends 6.25 m over the riverbed, raised 4.0 m.
        deck: 10.25,
        palette: palette,
        floodlit: [4, 5],
        encoded: encoded,
        // 193.3 m by 7.5 m turned 143.0°; the middle arches' railings
        // 13 m over the riverbed, the piers' foot 4 m under it.
        size: (158.28, 121.52, 17.00))
}

extension Map3DYamaguchiKintaiBridge {
    static var encoded: [String: String] { Map3DMeshData.Map3DYamaguchiKintaiBridgeMesh.encoded }
}
