import Map3DMeshData

/// The Main Building of the University of Hong Kong (香港大學本部大樓) over
/// Bonham Road, decision 2473, of 1912: the clock tower, the corner turrets
/// and two storeys of white colonnades, the four open courts round Loke Yew
/// Hall and the stone forecourt with its stairs, from the author's studio's
/// model, its shape checked against the Lands Department's 3D Visualisation
/// Map. Its outlines © OpenStreetMap contributors, way 181773523 and relation
/// 2424275, ODbL 1.0; its fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.2 --pack`: the studio's
/// origin is the middle of its footprint already.
enum Map3DHKUMainBuilding {
    static let latitude = 22.284058090569197, longitude = 114.1378524048078

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-hku-main-building", map: "hongkong", latitude: latitude, longitude: longitude,
        // The ground at its middle is 58.6 m over the datum, and its foot 49.22.
        baseHeight: 60, sink: 10.78,
        palette: [
            Map3DPalette.plaza, Map3DPalette.paved, Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.slateRoofTile,
            Map3DPalette.signBracket, Map3DPalette.tankSteel, Map3DPalette.terracottaTile, Map3DPalette.timber, Map3DPalette.crown,
            Map3DPalette.bridge, Map3DPalette.limestoneWarm,
        ],
        glass: [5], floodlit: [1],
        source: .packed(Map3DHKUMainBuildingMesh.self),
        size: (86.14, 81.10, 45.48),
        // The two southern courts, which the hillside would fill.
        terraces: [Map3DLandmarkTerrace([(-26, -24.91, 13), (23.28, -27.15, 13), (24.16, -7.79, 13), (-25.12, -5.55, 13)])],
        clearsProps: true)
}
