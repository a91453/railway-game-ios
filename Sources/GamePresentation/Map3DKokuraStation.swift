// Kokura Station (小倉駅), northern Kyushu's elevated Sanyo Shinkansen
// (`sanyoshinkansen:SY`), ground-level Nippo / Kagoshima Main Line
// (`jrkyushu:NP`), and Kitakyushu Monorail interchange hub in Fukuoka
// Prefecture on the `fukuoka` map: a 401.63 m by 197.60 m complex (58.46 m
// tall) aligned along the real -14.036° station axis, with the south-exit
// light-grey stone towers and medium-cool-grey wing podiums with silver
// horizontal relief bands, bright cyan-blue central curtain-wall glazing
// framed in off-white mullions over the dark rectangular portal pierced by
// the Kitakyushu Monorail twin beams and island platform, the 7.00 m
// elevated concourse straddling the ground-level conventional tracks on five
// island column rows with seven open conventional canopy promenades below,
// and the 401 m Shinkansen viaduct hall with built-in island platforms and
// north-exit 2F colonnade deck.
//
// Modelled by the local studio in headless Blender on top of MLIT /
// Kitakyushu City Project PLATEAU 2020 official LOD2 eight-building merged
// geometry (PDL 1.0 / CC BY 4.0 compatible: `3D都市モデル（Project PLATEAU）
// 北九州市（2020）（国土交通省／北九州市）
// （https://www.geospatial.jp/ckan/dataset/plateau-40100-kitakyushu-shi-2020）
// を加工して作成`), checked against OpenStreetMap footprints and all 75 game +
// OSM railway corridors (`a91453/railway-assets-private-2`
// `game-art-previews/docs/art/jp-station-kokura-2026-12/revision-1`, lessons
// in `docs/studio/lessons/jp-station-kokura.md`). Written here by
// `tools/landmarks/glb_to_swift.py --turn 0` (``encoded``, without `--centre`)
// so the model stays aligned to the PLATEAU origin (33.8869182, 130.8832203).
// Decision 1200.

import Map3DMeshData

/// Kokura Station in Kitakyushu, Fukuoka Prefecture on Kyushu's map (decision 1200).
enum Map3DKokuraStation {
    /// stoneWhite (cityConcreteWalls[4]), roofConcrete (cityConcreteWalls[5]),
    /// silverPanel (roof), steelGrey (steel), roofSteel (cityRoofs[1]),
    /// slateBand (slateRoofTile), arcadeShadow (arcade), concretePier
    /// (concrete), platformStone (terrazzo), windowPane (paneSky, vertical
    /// band glazing lit at night), curtainPane (water, vertical curtain-wall
    /// glazing lit at night): all 11 existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.cityConcreteWalls[4],
        Map3DPalette.cityConcreteWalls[5],
        Map3DPalette.roof,
        Map3DPalette.steel,
        Map3DPalette.cityRoofs[1].color,
        Map3DPalette.slateRoofTile,
        Map3DPalette.arcade,
        Map3DPalette.concrete,
        Map3DPalette.terrazzo,
        Map3DPalette.paneSky,
        Map3DPalette.water,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-kokura", map: "fukuoka",
        // Project PLATEAU Kitakyushu City 2020 official LOD2 origin (no `--centre` shift).
        latitude: 33.8869182, longitude: 130.8832203,
        palette: palette,
        // Only `windowPane` (9) and `curtainPane` (10) are vertical glass lit
        // at night; ground-floor shadowed portal/colonnade plinths use `arcadeShadow`.
        glass: [9, 10],
        encoded: encoded,
        // Decision 1020 & 1200: an elevated station landmark whose built-in
        // Shinkansen island platforms sit at 13.25 m and monorail portal
        // clears 18.60 m over 12.00 m beam tops, while conventional platforms
        // remain game-laid at ground level (`suppressesPlatforms: .elevated`).
        // Decision 1272: and the Kitakyushu Monorail's two beams through
        // its fourth-floor portal, built round its own: the west beam's
        // middle line (u −97.738 m across the station's axis, taken at
        // v −40 m along it), running 14.036° east of north, its drawn
        // line 10.70 m over the foot (beam tops 12.00 m, less the running
        // surface's 1.3 m; decision 1259 §4).
        station: Map3DStationLandmark(railHeight: 12.3, suppressesPlatforms: .elevated,
                                      guideway: .init(x: -104.521, z: 15.101, bearing: 14.036, line: 10.70)),
        // 401.63 m east–west by 197.60 m north–south, 58.46 m tall.
        size: (401.63, 197.60, 58.46))
}

extension Map3DKokuraStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DKokuraStationMesh.encoded }
}
