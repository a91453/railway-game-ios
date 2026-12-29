import Map3DMeshData

/// Lappia Hall (Lappia-talo) in Rovaniemi, decision 2404: Alvar Aalto's
/// theatre and congress hall of 1975, the overlapping vaults of its fly tower
/// over the long white front on the square, from the author's studio's model,
/// on the National Land Survey of Finland's Buildings 3D (2022, CC BY 4.0)
/// and OpenStreetMap's outline (way 49921713, ODbL 1.0). It stands in the
/// place of the plainer one ``Map3DRovaniemiAaltoCenter`` had, whose city
/// hall and square stay.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3 --pack`; the studio's
/// origin is the middle of its footprint.
enum Map3DLappiaHall {
    static let latitude = 66.49700942412115, longitude = 25.720438395062438

    static let registration = Map3DLandmarkRegistration(
        id: "fi-landmark-lappia-house", map: "rovaniemi", latitude: latitude, longitude: longitude,
        // The feet of its doors a hand over the square's paving, which rises
        // under its front, before the Kemijärvi line is laid and after.
        sink: 2.3,
        palette: [
            Map3DPalette.concrete, Map3DPalette.paneSky, Map3DPalette.paved, Map3DPalette.slateRoofTile, Map3DPalette.steel,
            Map3DPalette.tankSteel, Map3DPalette.timber,
        ],
        // Its windows, and the white walls lit at night (decision 2242).
        glass: [1], floodlit: [2],
        source: .packed(Map3DLappiaHallMesh.self),
        size: (83.3, 95.96, 23.29),
        clearsProps: true)
}
