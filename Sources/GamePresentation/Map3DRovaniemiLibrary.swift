import Map3DMeshData

/// Rovaniemi's city library (Alvar Aalto, 1965), decision 2396: the fan of
/// five reading rooms with their high windows, the long office wing, the
/// round roof lights and the western porch, from the author's studio's model,
/// on the National Land Survey of Finland's Buildings 3D (2022, CC BY 4.0)
/// and OpenStreetMap's outline (way 49921776, ODbL 1.0). It stands in the
/// place of the plainer one ``Map3DRovaniemiAaltoCenter`` had, whose hall,
/// city hall and square stay.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3 --pack`; the studio's
/// origin is the middle of its footprint.
enum Map3DRovaniemiLibrary {
    static let latitude = 66.496500888, longitude = 25.722552552

    static let registration = Map3DLandmarkRegistration(
        id: "fi-landmark-rovaniemi-library", map: "rovaniemi", latitude: latitude, longitude: longitude,
        // Its foot 3 m under the studio's 0, which is 0.24 m over the ground
        // at its middle, so the paving at its doors shows.
        sink: 2.76,
        palette: [
            Map3DPalette.arcade, Map3DPalette.concrete, Map3DPalette.paneSky, Map3DPalette.paved, Map3DPalette.slateRoofTile,
            Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terrazzo, Map3DPalette.timber,
        ],
        // Its windows, and the white walls lit at night (decision 2242).
        glass: [2], floodlit: [3],
        source: .packed(Map3DRovaniemiLibraryMesh.self),
        size: (98.24, 59.46, 13.61),
        clearsProps: true)
}
