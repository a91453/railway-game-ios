import Map3DMeshData

/// Songshan Ciyou Temple (松山慈祐宮), decision 2524: the Mazu temple of six
/// storeys by Songshan Station and the head of Raohe Street, its front hall and
/// drum and bell towers, the two mural towers and the halls stepping up behind
/// under seventeen ridges, the author's own model. Its outline and place ©
/// OpenStreetMap contributors, way 197842872, ODbL 1.0; its fronts from
/// photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.0 --centre --pack`: the
/// middle of its footprint is 0.54 m north of the model's own origin
/// (25.0512936, 121.5776444), and its place here is moved as much, so it stands
/// where it was surveyed.
enum Map3DSongshanCiyouTemple {
    static let latitude = 25.05129845090257, longitude = 121.57764420168088

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-songshan-ciyou-temple", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 2.5,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.paneSky,
            Map3DPalette.patinaGreen, Map3DPalette.playerRoof, Map3DPalette.portal, Map3DPalette.redBrick, Map3DPalette.slatGold,
            Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile, Map3DPalette.timber,
        ],
        glass: [4],
        // The gilding of its eaves and ridges; its walls and roofs stay dark.
        floodlit: [9],
        source: .packed(Map3DSongshanCiyouTempleMesh.self),
        // The flats over the lane to its south-west, way 764255652, within the
        // cells cleared round its outline.
        keeps: [(-51, -34.5)],
        body: [
            (-2.73, -30.74), (14.18, -27.36), (19.42, -25.11), (19.64, -24.78), (19.59, -23.98), (19.28, -22.43), (18.18, -16.93), (8.28, 30.76),
            (-19.64, 25.18), (-10.44, -22.65), (-9.34, -28.15), (-9.03, -29.71), (-8.77, -30.46), (-8.44, -30.68),
        ],
        size: (39.15, 61.37, 33.43),
        clearsProps: true)

    /// The world's coarse water has the Keelung River from 55 m north of the
    /// temple in some beginnings, which drops the ground under its rear hall
    /// by 3 m; the river's real bank is 69 m to 97 m north of it. These points
    /// keep the cells between the temple and the bank land: the corner of the
    /// grid just past the bank too, or the ground still falls from the hall.
    static let ground = Map3DSurveyedGround(
        id: "tw-landmark-songshan-ciyou-temple", latitude: latitude, longitude: longitude, corners: [],
        land: [
            (-90, 40), (-60, 40), (-30, 40), (0, 40), (30, 40), (60, 40),
            (-90, 60), (-60, 90), (-30, 90), (0, 90), (30, 90), (60, 90),
        ])
}
