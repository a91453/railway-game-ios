import Map3DMeshData

/// Liu Man Shek Tong (廖萬石堂) in Sheung Shui, decision 2402: the Liu clan's
/// ancestral hall of three halls and two open courts, with the low red-coped
/// walls of its forecourt, from the author's studio's model, its shape
/// checked against the Lands Department's 3D Visualisation Map. Its outline
/// © OpenStreetMap contributors, way 147463751, ODbL 1.0. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3 --pack`; the studio's
/// origin is the middle of its footprint, forecourt and all.
enum Map3DHKLiuManShekTong {
    static let latitude = 22.510414645196473, longitude = 114.12410433779053

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-liu-man-shek-tong", map: "hongkong", latitude: latitude, longitude: longitude,
        // Its courts are the map's own ground, level to 0.2 m here.
        sink: 3,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.rail, Map3DPalette.steel, Map3DPalette.slateRoofTile,
            Map3DPalette.concrete, Map3DPalette.terrazzo, Map3DPalette.limestoneWarm, Map3DPalette.heritageBrick, Map3DPalette.terracottaTile,
            Map3DPalette.trunk, Map3DPalette.patinaGreen, Map3DPalette.playerRim, Map3DPalette.slatGold,
        ],
        // The grey brick of its fronts and gables lit at night (decision 2242).
        floodlit: [2],
        source: .packed(Map3DHKLiuManShekTongMesh.self),
        // The village houses along its lanes, the nearest 0.6 m from its walls.
        keeps: [
            (24.6, 30.4), (5.3, 15.9), (6.1, 13.4), (11.9, -7.6), (34.9, -0.1), (31.2, -1.5), (24.6, -3.9),
            (13.3, -11.3), (0.7, -13.2), (-10.5, -17.8), (-9.4, -21.2), (-37.4, -10.9), (-36, -14.7), (-33.5, -17.4),
        ],
        // Its own outline, askew of the map.
        body: [
            (-26.47, -17.494), (-11.703, -12.327), (4.997, -6.467), (16.757, -2.277), (31.574, 3.26), (26.527, 17.378),
            (26.478, 17.492), (11.524, 12.387), (9.413, 11.647), (-0.227, 8.197), (-16.867, 2.137), (-31.56, -3.215), (-31.56, -3.259),
        ],
        size: (63.02, 34.86, 13.13),
        clearsProps: true)
}
