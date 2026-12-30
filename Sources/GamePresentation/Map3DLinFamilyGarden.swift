import Map3DMeshData

/// Decision 2395: the Lin Family Mansion and Garden at Banqiao (林本源園邸),
/// New Taipei: the garden whole within its walls, its pond under the
/// banyans with the zigzag bridge, the Laiqing and Guanjia towers, the
/// Dingjing hall round its two courts, the stage and the covered walks between
/// them. The three-court mansion and the office beside it are the map's own.
/// Modelled by the author's studio on OpenStreetMap's outlines (ODbL) and
/// photographs, and written here by `tools/landmarks/glb_to_swift.py --turn 0
/// --raise 3 --allow-ground-plate --pack`: the ground of the garden is its own.
enum Map3DLinFamilyGarden {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-lin-family-garden", map: "taiwan",
        latitude: 25.01067305053852, longitude: 121.45498772957305,
        sink: 3,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.bridge, Map3DPalette.concrete, Map3DPalette.crown,
            Map3DPalette.embankment, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paneSky,
            Map3DPalette.park, Map3DPalette.patinaGreen, Map3DPalette.plaza, Map3DPalette.rail, Map3DPalette.redBrick,
            Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile, Map3DPalette.terrazzo, Map3DPalette.trunk,
            Map3DPalette.water,
        ],
        glass: [8], floodlit: [7],
        source: .packed(Map3DLinFamilyGardenMesh.self),
        // Its neighbours beyond the wall, the three-court mansion among them:
        // none touches it.
        keeps: [(95.5, -10.1), (104.4, -30.8), (-88.9, -13.3), (-8.2, -41), (86.5, -55), (89.8, -67)],
        // Along its walls, for the track to keep clear of.
        body: [(42.5, -84), (-48, -39), (-92, -10), (-93, 8), (-91.4, 18), (-86, 26.7), (-74, 39.2), (-50, 49.8), (57.5, 84),
               (93, -43.5), (79.5, -73.3)],
        size: (186, 168, 17.14),
        clearsProps: true)

    /// One level under the whole garden, the middle of the map's heights
    /// there: its yards lie on one, and on the map's own, which rise a metre
    /// to the south-east, the grass would come over them.
    static let ground = Map3DSurveyedGround(id: registration.id, latitude: registration.latitude, longitude: registration.longitude,
                                            corners: [], level: (7.5, (registration.body ?? []).map { (east: $0.x, north: $0.y) }))
}
