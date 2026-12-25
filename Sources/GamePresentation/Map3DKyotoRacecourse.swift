import Map3DMeshData

/// Decision 2077: Kyoto's racecourse beside Yodo Station: its two grandstands
/// (the newer, 2023, and the one of 1999), the oval parade ring sunk 3 m
/// between tiers of steps with a deck round it, and the footbridge to the
/// round hall by the station, from the studio's model (the outlines
/// © OpenStreetMap contributors, ways 1279323717, 383394838 and 1575751239,
/// ODbL 1.0; the heights from the Geospatial Information Authority of
/// Japan's elevation data). The track, the infield and the buildings beside
/// it are the map's own.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 5.50 --centre`. The
/// studio measured from 34.90667, 135.72500; it is registered at the middle
/// of the footprint, 76.34 m east and 99.03 m north of that, so every part
/// stands where it was measured.
enum Map3DKyotoRacecourse {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-kyoto-racecourse", map: OverseasMap.kansai.packFolder,
        latitude: 34.9075604, longitude: 135.7258370,
        // 0.25 m higher than surveyed: the map's ground, read every 64 m, is
        // up to 0.1 m over the top step of the parade ring's tiers.
        sink: 5.25,
        palette: [Map3DPalette.paved, Map3DPalette.tankSteel, Map3DPalette.park, Map3DPalette.paneSky,
                  Map3DPalette.arcade, Map3DPalette.timber, Map3DPalette.signBracket, Map3DPalette.slateRoofTile,
                  Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.steel, Map3DPalette.patinaGreen,
                  Map3DPalette.rail, Map3DPalette.embankment, Map3DPalette.redBrick, Map3DPalette.roof],
        glass: [7],
        encoded: encoded,
        // Turned with the Keihan Main Line, which passes 40 m from the round
        // hall and crosses the corner of the box north and east.
        body: [(-130.13, -145.31), (220.23, -7.30), (144.92, 183.88), (-205.45, 45.87)],
        size: (367.73, 277.99, 41.30),
        terraces: [paradeRing])

    /// The parade ring, whose track is 3 m under the ground the map draws:
    /// cut away inside the top step of its tiers, so the cut's edge is
    /// inside the model, near and far.
    private static let paradeRing = Map3DLandmarkTerrace(
        [(45.9, 80.7), (64.3, 100.3), (45.3, 126.1), (32.7, 126.8), (17.2, 121.3), (-24.8, 91.2), (-31.4, 83.5),
         (-36.1, 74.7), (-35.5, 65.3), (-32.7, 56.6), (-24.8, 50.3), (-15.6, 46.1), (-5.4, 47.2), (4.0, 50.8)].map { ($0.0, $0.1, 2.65) },
        open: Set(0..<14))
}

extension Map3DKyotoRacecourse {
    static var encoded: [String: String] { Map3DMeshData.Map3DKyotoRacecourseMesh.encoded }
}
