import Map3DMeshData

/// The international terminal of Taichung International Airport
/// (臺中國際機場國際航廈), decision 2390: the long slanting hall under two curved
/// roofs, one lying over the other, the open canopy and the prow at its
/// southern end, the raised road along its front and the five jet bridges,
/// from the author's studio's model. Its outline and place © OpenStreetMap
/// contributors, ODbL 1.0; its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3 --pack`; the studio's
/// origin is the middle of its footprint, its bearing its own.
enum Map3DTaichungAirport {
    static let latitude = 24.253843, longitude = 120.599673

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taichung-airport-rmq", map: "taiwan", latitude: latitude, longitude: longitude,
        // The studio's 0 is 3 m over the foot and 0.6 m under the ground at its
        // middle: the ground falls 4.6 m from its north-east to its south-west.
        sink: 3.6,
        palette: [
            Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.paneSky, Map3DPalette.platform, Map3DPalette.rail,
            Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.trunk, Map3DPalette.tunnelLining,
        ],
        glass: [3],
        // Lit at night (decision 2242): the bands of panels round the hall.
        floodlit: [5],
        source: .packed(Map3DTaichungAirportMesh.self),
        body: [(-11.47, -131.71), (-9.98, -128.56), (50.45, -0.13), (70.85, 43.22), (72.34, 46.37), (76.22, 59.87), (74.68, 62.53),
               (14.86, 131.87), (9.21, 127.79), (-39.73, 21.6), (-73.13, -51.14), (-76.07, -58.28), (-75.13, -112.75),
               (-60.63, -124.37)],
        size: (152.17, 263.36, 28.96),
        clearsProps: true)
}
