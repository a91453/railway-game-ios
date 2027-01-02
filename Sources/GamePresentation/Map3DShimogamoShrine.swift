import Map3DMeshData

/// Shimogamo Shrine in Kyoto (下鴨神社, 賀茂御祖神社), decision 2561: the
/// vermilion two-storeyed gate and the corridors either side of it, the
/// stage, the bridge hall over its brook and the inner gate behind it, the
/// little Kotosha shrines, and the two main halls side by side under their
/// long front roofs, from the author's own model. Its outlines and place
/// © OpenStreetMap contributors, ODbL 1.0; its ground from the Geospatial
/// Information Authority of Japan's elevation tiles; its fronts from
/// photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.9 --pack`, no
/// `--centre`: its origin is the middle of its footprint already.
enum Map3DShimogamoShrine {
    static let latitude = 35.038867152, longitude = 135.772959014

    /// The 64 m corners round it at the 60.03 m the elevation tiles have its
    /// courts at, and at the tiles' own heights towards the river; the map had
    /// them within a metre of that.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-shimogamo-shrine", latitude: latitude, longitude: longitude, corners: [
        (-38.22, 70.71, 60.03), (25.78, 70.71, 60.03), (-38.22, 6.71, 60.03), (25.78, 6.71, 60.03), (89.78, 6.71, 59.41),
        (-38.22, -57.29, 60.03), (25.78, -57.29, 60.03), (89.78, -57.29, 58.27),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-shimogamo-shrine", map: OverseasMap.kansai.packFolder, latitude: latitude, longitude: longitude,
        // Its floor on the ground at its middle, its footings under it.
        sink: 1.9,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.heritageBrick,
            Map3DPalette.limestoneWarm, Map3DPalette.patinaGreen, Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile,
            Map3DPalette.timber, Map3DPalette.trunk,
        ],
        // Lit at night (decision 2242): the vermilion of its gate and its
        // corridors. Its bark roofs and plain timber are dark. It has no glass.
        floodlit: [7],
        source: .packed(Map3DShimogamoShrineMesh.self),
        // The offices and stores against its corridors, which are the map's.
        keeps: [(-34.5, 3.1), (-33.2, 7.9), (-33, 15.3), (41.7, -19.5)],
        // Its hull, for the track to keep clear of.
        body: [(5.97, -42.97), (-8.31, -42.29), (-34.33, -38.21), (-34.12, -33.8), (-25.79, 27.49), (-19.04, 42.97), (-11.27, 42.6), (15.32, 37.12),
               (28.57, 23.58), (33.96, -19.37), (34.33, -37.05), (34.12, -41.46)],
        size: (68.66, 85.94, 14.12),
        clearsProps: true)
}
