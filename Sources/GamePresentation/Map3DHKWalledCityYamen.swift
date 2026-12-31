import Map3DMeshData

/// The former Yamen of the Kowloon Walled City (九龍寨城衙門) in the Walled
/// City Park, decision 2519, of 1847: three halls and four side wings of
/// grey brick under tiled roofs round two open courts, the wooden shelters
/// and old cannon before its door, from the author's studio's model, its
/// shape checked against the Lands Department's 3D Visualisation Map. Its
/// outlines © OpenStreetMap contributors, ways 263310088, 263310089,
/// 263310091, 263310100, 263310102, 263310106 and 263310107, ODbL 1.0; its
/// fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.7 --centre --pack`: the
/// studio's origin is 1.4 m off the middle of its plan, and the place moves
/// with it.
enum Map3DHKWalledCityYamen {
    static let latitude = 22.3322508669477, longitude = 114.19046797175399

    /// The 64 m corners round it, on the park's gentle slope: the map's own
    /// ground, a surface model that has the trees, climbs 6.6 m under the
    /// halls where the floors rise 3.8 m.
    static let ground = Map3DSurveyedGround(
        id: "hk-landmark-kowloon-walled-city-yamen", latitude: latitude, longitude: longitude,
        corners: [(-35.8, 39.3, 15), (28.2, 39.3, 12), (-35.8, -24.7, 9), (28.2, -24.7, 9)])

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-kowloon-walled-city-yamen", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 2.5,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm,
            Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.playerRim, Map3DPalette.rail, Map3DPalette.slateRoofTile,
            Map3DPalette.trunk,
        ],
        // The stone of its porch and the white walls to its courts; it has no
        // glass.
        floodlit: [4, 6],
        source: .packed(Map3DHKWalledCityYamenMesh.self),
        body: [
            (-4.19, -26.57), (-4.48, -26.43), (-4.59, -25.99), (-4.61, -25.91), (-14.2, 23.16), (-0.52, 26.58),
            (8.95, -2.46), (14.07, -21.24), (14.12, -21.44), (14.2, -21.76), (14.01, -22.02), (-2.03, -26.03),
        ],
        size: (28.40, 53.15, 10.60),
        clearsProps: true)
}
