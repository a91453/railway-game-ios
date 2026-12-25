import Map3DMeshData

/// Decision 2147: the heart of the Santa Claus village on the Arctic Circle,
/// its fifteen buildings round the plaza: Santa's office with its square log
/// tower, the round hall with the highest roof and the two log shops west of
/// it; the grey gift house with its glass gables and terrace stairs; the main
/// post office, the Arctic hall and the elves' tower; Roosevelt's cabin of
/// 1950 and the salmon tent; and across the plaza the white line of the
/// Arctic Circle with its four red posts and the stone lantern tower.
/// Modelled by the local studio on the National Land Survey of Finland's
/// 3D buildings and elevation model (CC BY 4.0), OpenStreetMap's outlines
/// (ODbL) and photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 4.0 --centre`
/// (``encoded``), in place of decision 907's red house and two log houses.
/// A registered landmark (decision 895).
enum Map3DRovaniemiArcticVillage {
    // The studio's origin is the plaza's middle, 66.543660, 25.846980; the
    // footprint's middle 0.38 m west and 1.63 m south of it.
    static let latitude = 66.54364535, longitude = 25.84697142

    /// The 64 m corners round the plaza (decision 2061), fitted to the 2 m
    /// elevation model so that the white line and the steps are over the
    /// ground and the streets round the village, which have surveyed heights
    /// of their own (decision 1176), stay out of it: as the map had them the
    /// plaza was up to 1.7 m too low in the east, and the ground lay
    /// over the line and the doorsteps in the west.
    static let ground = Map3DSurveyedGround(id: "rovaniemi-arctic-village", latitude: latitude, longitude: longitude, corners: [
        (-115.0, -123.3, 160.88), (-51.0, -123.3, 163.50), (13.0, -123.3, 164.53), (77.0, -123.3, 164.67), (141.0, -123.3, 165.56),
        (-115.0, -59.3, 161.20), (-51.0, -59.3, 163.33), (13.0, -59.3, 164.74), (77.0, -59.3, 164.63), (141.0, -59.3, 164.25),
        (-115.0, 4.7, 160.98), (-51.0, 4.7, 161.42), (13.0, 4.7, 162.99), (77.0, 4.7, 162.61), (141.0, 4.7, 162.49),
        (-115.0, 68.7, 161.42), (-51.0, 68.7, 161.37), (13.0, 68.7, 162.01), (77.0, 68.7, 162.08), (141.0, 68.7, 162.05),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "rovaniemi-arctic-village", map: "rovaniemi",
        latitude: latitude, longitude: longitude,
        // The plaza's surveyed height (N2000), and how far its bases go down
        // under it.
        baseHeight: 163.26, sink: 4,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.ground, Map3DPalette.slateRoofTile, Map3DPalette.timber, Map3DPalette.trunk,
                  Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.arcade, Map3DPalette.terracottaTile,
                  Map3DPalette.heritageBrick, Map3DPalette.paneSky, Map3DPalette.signBracket, Map3DPalette.patinaGreen],
        glass: [9],
        encoded: encoded,
        // The neighbour 2 m off the gift house's east end.
        keeps: [(85.7, 54.8)],
        // 29 m over the plaza; the rest its bases in the ground.
        size: (164.29, 108.83, 33))
}

extension Map3DRovaniemiArcticVillage {
    static var encoded: [String: String] { Map3DMeshData.Map3DRovaniemiArcticVillageMesh.encoded }
}
