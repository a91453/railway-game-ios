import Map3DMeshData

/// The old Taichung Distillery (舊臺中酒廠), the Cultural Heritage Park of the
/// Ministry of Culture, decision 2517: its rows of brick and plaster
/// workshops under saw-toothed gables, the distilling works and its white
/// chimney, 43.65 m tall, the covered walks between them and the archive
/// building under its slatted roof, the author's own model. Its outlines and
/// place © OpenStreetMap contributors, way 331477463, ODbL 1.0; its fronts
/// from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 26.565051177 --raise 2.13 --centre
/// --pack`; its place is the middle of its footprint.
enum Map3DTaichungDistillery {
    static let latitude = 24.13218263, longitude = 120.68149565843422

    /// Its ground is the map's own; the park's lanes, which the map has as
    /// straight lines, are cut off where they run into its halls.
    static let ground: Map3DSurveyedGround = {
        var ground = Map3DSurveyedGround(id: "tw-landmark-taichung-distillery", latitude: latitude, longitude: longitude, corners: [])
        ground.paths = [(-80.5, -47.5, -12.5, 4.5), (15.5, 25.5, 77.5, 96), (64.5, 105, -41, 31)]
        return ground
    }()

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taichung-distillery", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 3.93,
        palette: [
            Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paneSky,
            Map3DPalette.patinaGreen, Map3DPalette.rail, Map3DPalette.redBrick, Map3DPalette.slateRoofTile, Map3DPalette.steel,
            Map3DPalette.tankSteel,
        ],
        glass: [4],
        // The chimney; its brick and its roofs stay dark.
        floodlit: [10],
        source: .packed(Map3DTaichungDistilleryMesh.self),
        // A long low box the buildings' data has with a corner in one of the
        // halls, where OpenStreetMap has none.
        replaces: [(-71.47, -94.26)],
        // The dance studio by the west gate and four small houses along the
        // walls, not of the park's halls the model has.
        keeps: [(-84.27, -33.83), (-52.11, 133.46), (-106.19, 96.9), (-20.88, -126.64), (41.22, 121.41)],
        body: [
            (-51.68, -133.11), (-42.32, -129.41), (8.73, -106.84), (12.26, -105.08), (86.82, -65.96), (120.05, -48.36), (107.07, 6.65),
            (82.47, 63.02), (75.55, 76.87), (55.04, 117.88), (54.62, 118.6), (-28.82, 133.12), (-65.16, 118.71), (-75.46, 113.56),
            (-119.16, 82.35), (-120.05, 3.65), (-119.98, 2.42), (-59.97, -119.25), (-58.04, -123.11),
        ],
        size: (240.10, 266.23, 47.58),
        clearsProps: true)
}
