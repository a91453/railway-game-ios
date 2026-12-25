import Map3DMeshData

/// Decision 2080: Kobe Station's west front, the station building of 1930
/// and the two canopies before it: the flat-topped mass of brown brick, the
/// middle higher than its wings, seven tall windows between eight splayed
/// white piers, the great clock, the round-cornered canopy over the three
/// doors and the long shelter south of it, from the studio's model (outlines
/// © OpenStreetMap contributors, ODbL 1.0; ground from the Geospatial
/// Information Authority of Japan's elevation tiles).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.6 --centre`. The studio
/// measured from the ground under the clock (34.6797613, 135.1779792); it is
/// registered at the middle of its footprint, 7.43 m south of that.
///
/// It is the building in front of the viaduct, not the whole station: the
/// tracks and platforms behind it, and what stands under them, are the
/// game's, so it is a station's landmark (``Map3DStationLandmark``, which
/// stays when the line beside it is bought) that stands over no platform.
enum Map3DKobeStation {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-kobe", map: OverseasMap.kansai.packFolder,
        latitude: 34.6796944, longitude: 135.1779788,
        // The 2.6 m its bases go down, less 0.1 m: the map's ground rises
        // 0.07 m under it, and its doorsills stand 0.03 m up.
        sink: 2.5,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.arcade, Map3DPalette.bridge, Map3DPalette.canopy, Map3DPalette.cityRoof,
                  Map3DPalette.concrete, Map3DPalette.forestFloor, Map3DPalette.paneSky, Map3DPalette.patinaGreen,
                  Map3DPalette.platform, Map3DPalette.redBrick, Map3DPalette.signBracket, Map3DPalette.steel,
                  Map3DPalette.tankSteel, Map3DPalette.timber, Map3DPalette.tunnelWall],
        // paneSky: every window, the doors and the shelter's screen.
        glass: [6],
        encoded: encoded,
        // It stands where it was surveyed, never moved off the square.
        station: Map3DStationLandmark(maxShift: 0),
        size: (29.66, 72.67, 15.22))
}

extension Map3DKobeStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DKobeStationMesh.encoded }
}
