// Nagasaki Station (長崎駅), the 2020–2023 fully elevated western terminus of
// the Nishi-Kyushu Shinkansen (`kyushushinkansen:NK`) alongside the elevated
// Nagasaki Main Line on the `fukuoka` map: a 219.14 m by 255.04 m complex
// (60.00 m tall at the east hotel tower, 24.62 m at the double-layer white
// tensile sail roofs) aligned along the real -1.685° station axis, with four
// elevated island platforms, exposed steel arch trusses, harbour-side south
// glass end wall and charcoal corrugated viaduct apron, warm stone piers with
// timber-slat soffits, and the stepped east 13-storey station building with
// landscaped roof terraces and plaza canopy, well clear of the tram lines.
//
// Original low-poly architectural model by the local studio from
// OpenStreetMap outlines (ODbL 1.0) and 2023 site photographs (`a91453/
// railway-assets-private-2` `game-art-previews/docs/art/
// jp-station-nagasaki-2026-12/revision-1`). Written here by
// `tools/landmarks/glb_to_swift.py --turn 0 --centre` (``encoded``, origin
// 32.7523, 129.8691 shifted +52.36 m east and +8.87 m north in
// ``RealWorldFrame`` metres). Decision 1213.

import Map3DMeshData

/// Nagasaki Station in Nagasaki Prefecture on Kyushu's map (decision 1213).
enum Map3DNagasakiStation {
    /// sailWhite (tileWhite), stoneWhite (cityConcreteWalls[4]), warmStone
    /// (limestoneWarm), silverTruss (roof), warmGrey (cityConcreteWalls[3]),
    /// concretePier (concrete), platformFloor (terrazzo), safetyYellow
    /// (hallWalls[4]), steelFrame (steel), viaductSlate (slateRoofTile),
    /// roofSlate (cityRoofs[1]), timberSoffit (timber), arcadeShadow (arcade),
    /// terraceGreen (crown), windowPane (paneSky, vertical glazing lit at
    /// night): all 15 existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.tileWhite,
        Map3DPalette.cityConcreteWalls[4],
        Map3DPalette.limestoneWarm,
        Map3DPalette.roof,
        Map3DPalette.cityConcreteWalls[3],
        Map3DPalette.concrete,
        Map3DPalette.terrazzo,
        Map3DPalette.hallWalls[4],
        Map3DPalette.steel,
        Map3DPalette.slateRoofTile,
        Map3DPalette.cityRoofs[1].color,
        Map3DPalette.timber,
        Map3DPalette.arcade,
        Map3DPalette.crown,
        Map3DPalette.paneSky,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-nagasaki", map: "fukuoka",
        // Studio ENU origin (32.7523, 129.8691) plus `--centre` shift
        // (+52.36 m east, +8.87 m north in RealWorldFrame metres).
        latitude: 32.7523798, longitude: 129.8696599,
        palette: palette,
        // `windowPane` faces are strictly vertical (|n.z| = 0.000) and draw
        // as night-lit curtain glazing above ground floor on the concourse,
        // south lunettes, side clerestories, and east station tower.
        glass: [14],
        encoded: encoded,
        // Decision 1020 & 1200: a fully elevated terminal station whose four
        // built-in island platforms (10.60 m over 9.50 m rails) replace all
        // generic non-tunnel platform slabs (`suppressesPlatforms: .all`).
        station: Map3DStationLandmark(railHeight: 9.5, suppressesPlatforms: .all),
        // 219.14 m east–west by 255.04 m north–south, 60.00 m tall.
        size: (219.14, 255.04, 60.00))
}

extension Map3DNagasakiStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DNagasakiStationMesh.encoded }
}
