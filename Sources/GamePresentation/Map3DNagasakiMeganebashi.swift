// Megane Bridge (眼鏡橋), the 1634 stone double-arch footbridge over the
// Nakashima River in central Nagasaki, its two arches and their
// reflection the "spectacles" of its name, on the Nagasaki end of the
// Fukuoka map: its dark andesite spandrels, the projecting voussoir rings,
// the pierced stone railings, the cutwater with its steps on the
// upstream (north-east) side. Modelled by the local studio from
// photographs and OSM way 496841322 (the private assets repository's
// `game-art-previews/docs/art/nagasaki-landmarks-megane-dejima-2026-12/revision-2`,
// #940; lessons in `docs/studio/lessons/nagasaki-landmarks-megane-dejima.md`),
// its +x turned onto the way's line (309.8° east of north, the cutwater to
// the north-east, upstream) and written here by
// `tools/landmarks/glb_to_swift.py --turn 140.2 --raise 2.0` (``encoded``,
// raised by the 2 m its piers and abutments reach under the water).

import Map3DMeshData

/// Megane Bridge (1634), Nagasaki. The deck's ends, 6.6 m over the
/// model's foot, are set level with the drawn ground on the two banks
/// (``Map3DLandmarkRegistration/deck``), and the map's own footbridge
/// under it is left out.
enum Map3DNagasakiMeganebashi {
    /// andesiteDark, bankStone, stoneRailing, voussoirRing, deckGranite,
    /// archShadow: all existing ``Map3DPalette`` slots, as the studio's
    /// README lists them.
    static let palette: [UInt32] = [
        Map3DPalette.arcade,
        Map3DPalette.ballast,
        Map3DPalette.trackPad,
        Map3DPalette.trackPaving,
        Map3DPalette.stone,
        Map3DPalette.mtrCharcoal,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "nagasaki-meganebashi", map: "fukuoka",
        // The middle of OSM way 496841322 (its ends 32.747096, 129.880201
        // and 32.747234, 129.880004), the studio's origin.
        latitude: 32.7471650, longitude: 129.8801025,
        // The deck's ends 4.6 m over the water, raised 2.0 m.
        deck: 6.6,
        palette: palette,
        floodlit: [2, 3],
        encoded: encoded,
        // 22.0 m by 5.25 m turned 140.2°; the railings 6.3 m over the
        // water, the piers' foot 2.0 m under it.
        size: (19.78, 17.60, 8.30))
}

extension Map3DNagasakiMeganebashi {
    static var encoded: [String: String] { Map3DMeshData.Map3DNagasakiMeganebashiMesh.encoded }
}
