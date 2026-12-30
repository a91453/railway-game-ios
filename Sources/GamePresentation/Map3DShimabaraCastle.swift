import Map3DMeshData

/// Shimabara Castle in Nagasaki (島原城), decision 2411: the white five-storey
/// keep on its tall stone base, four plain skirts of roof one over another,
/// the railed gallery under the only gable and the steps up into the base on
/// the west side, from the author's studio's model. Its outline and place
/// © OpenStreetMap contributors (way 477197128), ODbL 1.0; its fronts and
/// proportions from photographs; its ground from the Geospatial Information
/// Authority of Japan's elevation tiles. Its three corner towers and the moat
/// are the map's own. No writing is on it.
///
/// Converted with `glb_to_swift.py --raise 6`, no `--turn` and no `--centre`:
/// the studio set the model on the middle of its own box, 0.33 m east and
/// 0.10 m north of the middle of the keep's outline.
enum Map3DShimabaraCastle {
    static let latitude = 32.789238598315, longitude = 130.36725662629

    /// The outline of its base and steps, metres east and north of its middle.
    private static let base: [(x: Float, y: Float)] = [(-8.39, -16.57), (-16.13, 9.21), (8.39, 16.57), (16.13, -9.21)]

    /// The castle hill, which the map's 64 m ground had lost between its
    /// moats: at the keep it was 20.6 m over the sea, sloping, and the real
    /// courtyard is 27.35 to 27.54 m (the Geospatial Information Authority of
    /// Japan's elevation tiles). The four corners round the keep are level a
    /// hand under the courtyard, so that the park's grass is not over the
    /// lowest step, 0.2 m high; the six round those come down to the moat.
    static let ground = Map3DSurveyedGround(id: registration.id, latitude: latitude, longitude: longitude, corners: corners, land: land)

    private static let corners: [(east: Float, north: Float, height: Float)] = [
        (-57.5, 109.5, 22), (6.5, 109.5, 20),
        (-57.5, 45.5, 27.25), (6.5, 45.5, 27.25), (70.5, 45.5, 20),
        (-57.5, -18.5, 27.25), (6.5, -18.5, 27.25), (70.5, -18.5, 22),
        (-57.5, -82.5, 24), (6.5, -82.5, 18),
    ]

    /// The middles of the cells round those corners, land though the map's
    /// coarse water has the moat in some of them.
    private static let land: [(east: Float, north: Float)] = corners.flatMap { corner in
        [(-32, -32), (-32, 32), (32, -32), (32, 32)].map { (corner.east + $0.0, corner.north + $0.1) }
    }

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-shimabara-castle", map: "fukuoka", latitude: latitude, longitude: longitude,
        // Its courtyard's height over the sea.
        baseHeight: 27.4, sink: 6,
        palette: [
            Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.paved, Map3DPalette.arcade,
            Map3DPalette.shopInterior, Map3DPalette.ballast, Map3DPalette.steel, Map3DPalette.concrete, Map3DPalette.rail,
        ],
        // Lit at night (decision 2242): the white plaster of its walls and
        // eaves. The stone base and the roofs are dark.
        floodlit: [2],
        source: .packed(Map3DShimabaraCastleMesh.self),
        body: base,
        size: (32.22, 33.10, 39.07),
        clearsProps: true)
}
