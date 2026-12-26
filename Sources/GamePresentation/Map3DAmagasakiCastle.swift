import Map3DMeshData

/// Decision 2057: the keep of Amagasaki Castle in Hyogo (尼崎城天守, rebuilt
/// in 2018): four white storeys over their stone wall, the turret and the two
/// entrance wings built onto it, the stone steps, the gravel court and the
/// moat, from the studio's model (the outline © OpenStreetMap contributors,
/// way 687765338, ODbL 1.0; the heights from the Geospatial Information
/// Authority of Japan's elevation data).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.80 --centre`: the
/// studio's origin is the middle of the keep's outline (34.7166746,
/// 135.4187704); it is registered at the middle of its own footprint,
/// 3.71 m east and 6.71 m south of that.
enum Map3DAmagasakiCastle {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-amagasaki-castle", map: OverseasMap.kansai.packFolder,
        latitude: 34.7166141, longitude: 135.4188111,
        // 0.35 m less than the studio's 1.80: the base map lays the park's
        // grass and the real moat up to 0.25 m over the ground, which would
        // cover its gravel court, its lawn and its own moat's water.
        sink: 1.45,
        // white, tile, ridge, frame, stone, rust, grey, concrete, gravel,
        // turf, water, glass.
        palette: [Map3DPalette.paved, Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.arcade,
                  Map3DPalette.limestoneWarm, Map3DPalette.timber, Map3DPalette.ballast, Map3DPalette.concrete,
                  Map3DPalette.plaza, Map3DPalette.embankment, Map3DPalette.water, Map3DPalette.signBracket],
        glass: [11], floodlit: [0],
        encoded: encoded,
        size: (58.20, 61.44, 27.39))
}

extension Map3DAmagasakiCastle {
    static var encoded: [String: String] { Map3DMeshData.Map3DAmagasakiCastleMesh.encoded }
}
