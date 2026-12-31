import Map3DMeshData

/// Dalongdong Baoan Temple (大龍峒保安宮), decision 2524: the front hall, the
/// main hall under its double roof, the rear hall, the bell and drum towers
/// over the side corridors and the two courts between them, the author's own
/// model. Its outlines and place © OpenStreetMap contributors, way 1463082589
/// and relation 20031657, ODbL 1.0; its fronts from photographs. No writing is
/// on it. Taipei's Confucius Temple stands across the street
/// (``Map3DTaipeiConfuciusTemple``).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.8 --centre --pack`: the
/// middle of its footprint is 5.15 m north of the model's own origin
/// (25.0733933, 121.5155236), and its place here is moved as much, so it stands
/// where it was surveyed.
enum Map3DDalongdongBaoanTemple {
    static let latitude = 25.07343956323746, longitude = 121.5155236

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-dalongdong-baoan-temple", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 0.94,
        palette: [
            Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.patinaGreen,
            Map3DPalette.redBrick, Map3DPalette.slatGold, Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile,
        ],
        // The gilding of its ridges and capitals; it has no panes.
        floodlit: [6],
        source: .packed(Map3DDalongdongBaoanTempleMesh.self),
        body: [
            (-22.54, 28.23), (-18.21, -41.07), (-7.34, -40.39), (22.54, -38.52), (18.2, 30.78), (12.28, 41.08), (7.38, 40.77), (-19.23, 38.68),
            (-19.32, 38.67),
        ],
        size: (45.08, 82.15, 13.35),
        clearsProps: true)
}
