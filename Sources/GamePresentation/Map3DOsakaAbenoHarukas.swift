// Decision 1444: Abeno Harukas (あべのハルカス, 2014) on the Kansai map
// (the `kansai` pack, decision 1262), over Kintetsu's Osaka-Abenobashi
// Station across the road from JR Tennoji: the west tower's three
// set-backs to 300 m, the glass box cantilevered out east at 55–85 m,
// the four bands of exposed V-trusses (62–77 m, 135–146 m, 168–180 m on
// the south, west and east and the north terrace's screen from 193.5 m,
// 275–286 m) and the open frame of the crown, on its podium of the 9-storey
// middle wing, the 2-storey east wing and the south arcade.
//
// Made by the local studio from OpenStreetMap's four `building:part`s of
// way 187296989 and four photographs, its west tower's corners checked
// against MLIT's PLATEAU Osaka City 2025 LOD1 (which is not drawn: its
// 328.4 m overstates the tower and it has no east wing), reviewed by
// another maker twice (the private assets repository's
// `game-art-previews/docs/art/kansai-landmark-abeno-harukas-2026-12/revision-3`,
// lessons in `docs/studio/lessons/kansai-landmark-abeno-harukas.md` there)
// and written by `tools/landmarks/glb_to_swift.py --centre --turn 0
// --raise 3.0` (``encoded``): the studio built it on east, north and up
// round (34.6457626, 135.5142781), its long side already along OSM's
// 106.0°, its walls 3.00 m below its ground; `--centre` moved its
// footprint's middle 12.84 m east and 2.09 m south of that. Every colour
// is an existing ``Map3DPalette`` slot, as the studio's README lists them;
// no lettering, sign or company mark is drawn.

import Map3DMeshData

/// Abeno Harukas, 300 m, Japan's tallest building (decision 1444).
enum Map3DOsakaAbenoHarukas {
    /// curtainGlass (paneSky), upperGlass (glazing), mullionSilver
    /// (concreteWalls[0]: the floor ribs, the four bands' diagonals and
    /// the crown), roofDeck (mtrRoofSilver), trussSteel (steel: the
    /// trusses' chords and the railings' foot), spandrelSlate
    /// (slateRoofTile), podiumCharcoal (mtrCharcoal: the cantilever's
    /// underside), podiumStone (stone).
    static let palette: [UInt32] = [
        Map3DPalette.paneSky,
        Map3DPalette.glazing,
        Map3DPalette.concreteWalls[0],
        Map3DPalette.mtrRoofSilver,
        Map3DPalette.steel,
        Map3DPalette.slateRoofTile,
        Map3DPalette.mtrCharcoal,
        Map3DPalette.stone,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kansai-abeno-harukas", map: "kansai",
        // The studio's origin (34.6457626, 135.5142781) moved by `--centre`.
        latitude: 34.6457438, longitude: 135.5144182,
        // Its walls 3 m into the ground (GSI DEM: 2.62 m of fall under
        // its footprint), its floor on the ground at its middle.
        sink: 3.0,
        palette: palette,
        // Decision 817: its two glasses, the curtain walls and the paler
        // upper and cantilevered glass, drawn as curtain glass and lit one
        // bay in three after dark; its floor ribs and trusses stand out
        // from them, so nothing lies in their plane.
        glass: [0, 1],
        encoded: encoded,
        // 274.56 m along 106.0° by 87.29 m, east of north; 300 m to the
        // crown's frame over the 3 m below.
        size: (269.27, 157.40, 303.00))
}

extension Map3DOsakaAbenoHarukas {
    static var encoded: [String: String] { Map3DMeshData.Map3DOsakaAbenoHarukasMesh.encoded }
}
