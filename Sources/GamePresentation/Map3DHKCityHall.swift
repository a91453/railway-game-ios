import Map3DMeshData

/// Hong Kong City Hall (香港大會堂) by Edinburgh Place, decision 2492, of
/// 1962: the thin High Block, the Low Block's stone boxes with the great
/// window to the harbour, the south wing, and between them the Memorial
/// Garden in its raised white walkway with the twelve-sided shrine, from the
/// author's studio's model. Its outlines © OpenStreetMap contributors, ways
/// 25608273, 101959153, 101959243 and 392192445, ODbL 1.0; its heights and
/// proportions checked against the 3D Visualisation Map, Lands Department,
/// Government of the Hong Kong SAR; its fronts from photographs. No writing
/// is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.2 --allow-ground-plate
/// --pack`: the studio's origin is the middle of its footprint already, set
/// 1.6 m along its own north of where it was surveyed, clear of the paths
/// the map has round it.
enum Map3DHKCityHall {
    static let latitude = 22.282403821302676, longitude = 114.1615014189667

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-hong-kong-city-hall", map: OverseasMap.hongKong.packFolder, latitude: latitude, longitude: longitude,
        sink: 1.38,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.cityRoof, Map3DPalette.concrete,
            Map3DPalette.crown, Map3DPalette.embankment, Map3DPalette.gold, Map3DPalette.ground,
            Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.portal,
            Map3DPalette.redBrick, Map3DPalette.slateRoofTile, Map3DPalette.tankSteel, Map3DPalette.trunk,
            Map3DPalette.tunnelLining,
        ],
        glass: [9], floodlit: [8],
        source: .packed(Map3DHKCityHallMesh.self),
        // The car park north of the Low Block and the City Gallery east of
        // it, inside the box round it.
        keeps: [(70, 20), (56.4, -46.8)],
        size: (180.06, 106.2, 58.21),
        clearsProps: true)
}
