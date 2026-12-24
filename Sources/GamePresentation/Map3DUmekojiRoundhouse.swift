import Map3DMeshData

/// Decision 2019: the Umekoji roundhouse of the Kyoto Railway Museum
/// (梅小路蒸気機関車庫, 1914): 20 tracks fanned round a turntable in its pit,
/// from the studio's model (the outline © OpenStreetMap contributors, way
/// 45408134, ODbL 1.0; the heights from photographs).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.80 --centre
/// --far-keeps-tall 1`: the studio's origin is the middle of the turntable
/// (34.9866058, 135.7429710); it is registered at the middle of its
/// footprint, 10.19 m west and 13.92 m north of that, and its far model has
/// the near one's lightning rod.
enum Map3DUmekojiRoundhouse {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-umekoji-roundhouse", map: OverseasMap.kansai.packFolder,
        latitude: 34.9867308, longitude: 135.7428593,
        // Its foot is 2.8 m under the studio's datum, which is set 0.15 m over
        // the ground: the pit's floor is only 0.06 m over that datum, and the
        // drawn ground up to 0.05 m over its height at the registered point.
        sink: 2.65,
        // frameWhite, wallGrey, roofGrey, pillarPink, steelWhite, windowGlass,
        // bayDark, locoBlack, asphalt, gravel, trackBed, concrete, pitFloor,
        // sleeper, rail, bridgeGreen, signBlue, lineYellow.
        palette: [Map3DPalette.paved, Map3DPalette.tankSteel, Map3DPalette.cityRoof, Map3DPalette.plaza, Map3DPalette.ground,
                  Map3DPalette.slateRoofTile, Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.portal,
                  Map3DPalette.concrete, Map3DPalette.ballast, Map3DPalette.terrazzo, Map3DPalette.arcade, Map3DPalette.signBracket,
                  Map3DPalette.rail, Map3DPalette.patinaGreen, Map3DPalette.canopy, Map3DPalette.playerRoof],
        glass: [5],
        encoded: encoded,
        // Two neighbours it bends round: the old Nijo Station (way 191034998)
        // and a hut beside the shed's east end (way 449092827).
        keeps: [(32, 51.5), (68, 16)],
        // Turned 29 degrees: the box east and north would come within 3 m of
        // the real San'in Main Line, this stays 21 m from it.
        body: [(-35.20, -74.86), (77.31, -12.50), (33.99, 65.64), (-78.51, 3.27)],
        size: (130.77, 90.52, 25.50))
}

extension Map3DUmekojiRoundhouse {
    static var encoded: [String: String] { Map3DMeshData.Map3DUmekojiRoundhouseMesh.encoded }
}
