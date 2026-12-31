import Map3DMeshData

/// The Hyogo Prefectural Museum of Art (兵庫縣立美術館) on Kobe's eastern
/// waterfront, decision 2300: Tadao Ando's three long galleries, each a glass
/// box under a wide flat roof with its rows of skylights, on a base of pale
/// stone, the great stairs down to the sea, the round court with its spiral
/// stair, the gallery added between two of them in 2019, and the green
/// figure at the edge of the roof; from the author's studio's model. Its
/// outline and place © OpenStreetMap contributors, way 182492589, ODbL 1.0;
/// its fronts from photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3`: the studio's origin
/// is the middle of its footprint already.
enum Map3DHyogoMuseumOfArt {
    static let latitude = 34.69913684, longitude = 135.21815337

    /// The two 64 m corners under its great stairs, at the promenade's
    /// height in the elevation tiles (Geospatial Information Authority of
    /// Japan). The map's cells count all of it as sea, and its base stood
    /// in the water with a gap under the stairs.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-hyogo-museum-of-art", latitude: latitude, longitude: longitude, corners: [
        (6.0, -49.3, 2.8), (70.0, -49.3, 1.2),
    ], land: [(-26, -17), (-26, -81), (38, -17), (38, -81), (102, -17), (102, -81)])

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-hyogo-museum-of-art", map: "kansai", latitude: latitude, longitude: longitude,
        // The studio's 0 is 1.95 m over the sea wherever the ground at its
        // middle is lower than this.
        baseHeight: 4.45, sink: 5.5,
        palette: [
            Map3DPalette.concrete, Map3DPalette.platform, Map3DPalette.ballast, Map3DPalette.railTop, Map3DPalette.steel,
            Map3DPalette.paneSky, Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.terracottaTile, Map3DPalette.cityRoof,
            Map3DPalette.slatGold, Map3DPalette.patinaGreen,
        ],
        // The galleries' glass, a third of it lit; its walls stay dark.
        glass: [5],
        source: .packed(Map3DHyogoMuseumOfArtMesh.self),
        body: [(-73.62, 41.64), (-73.29, 37.79), (-21.78, -72.13), (-15.84, -83.62), (8.49, -77.56), (31.86, -60.75), (68.43, -21.34),
               (73.85, -9.90), (22.24, 83.61), (-33.78, 60.75)],
        size: (147.25, 167.23, 34.04),
        clearsProps: true)
}
