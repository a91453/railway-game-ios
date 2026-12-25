import Map3DMeshData

/// Decision 2044: Rinku Gate Tower at Izumisano, across the water from
/// Kansai Airport (1996, 256.10 m, 56 storeys): the slab stepped back twice
/// on its way up, its cap, and the convention centre at its north-west foot
/// with the blue curved balconies and the passage the raised footway goes
/// through, from the studio's model (the outline © OpenStreetMap
/// contributors, way 438088179, ODbL 1.0; the ground from the Geospatial
/// Information Authority of Japan's elevation tiles).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.00 --centre`: the
/// studio measured from 34.41131, 135.29986; it is registered at the middle
/// of its own footprint, 1.35 m west and 3.93 m south of that.
enum Map3DRinkuGateTower {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-rinku-gate-tower", map: OverseasMap.kansai.packFolder,
        latitude: 34.4112745, longitude: 135.2998453,
        sink: 2,
        // white, wall, stone, dark, roof, pad, fascia, blue, glass, pale.
        palette: [Map3DPalette.paved, Map3DPalette.tankSteel, Map3DPalette.concrete, Map3DPalette.slateRoofTile, Map3DPalette.steel,
                  Map3DPalette.ballast, Map3DPalette.bridge, Map3DPalette.canopy, Map3DPalette.tunnelLining, Map3DPalette.paneSky],
        // The offices' and the entrance's windows, and the hotel's.
        glass: [8, 9],
        encoded: encoded,
        // The building stands at 43° to the map, beside Rinku Town's
        // tracks: the box round it east and north reaches over them.
        body: [(-54.10, 16.38), (18.80, -51.66), (51.98, -16.10), (-20.92, 51.94)],
        size: (101.34, 96.81, 258.10))
}

extension Map3DRinkuGateTower {
    static var encoded: [String: String] { Map3DMeshData.Map3DRinkuGateTowerMesh.encoded }
}
