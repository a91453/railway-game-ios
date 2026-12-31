import Map3DMeshData

/// Lui Seng Chun (雷生春) at the corner of Lai Chi Kok Road and Tong Mi Road
/// in Mong Kok, decision 2497, of 1931: the shophouse whose glazed verandahs
/// bend round the corner over an arcade of stone columns, from the author's
/// studio's model, its shape checked against the Lands Department's 3D
/// Visualisation Map. Its outlines © OpenStreetMap contributors, ways
/// 746293594 and 1595724730, ODbL 1.0; its fronts from photographs. No
/// writing is on it: the panels of its gables are blank.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.24 --pack`: the
/// studio's origin is the middle of its footprint already.
enum Map3DHKLuiSengChun {
    static let latitude = 22.32483048794985, longitude = 114.16505523628462

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-lui-seng-chun", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 1.3,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.limestoneWarm, Map3DPalette.paneSky,
            Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.shutterGrey, Map3DPalette.signBracket, Map3DPalette.slateRoofTile,
            Map3DPalette.steel, Map3DPalette.terrazzo, Map3DPalette.tunnelLining,
        ],
        glass: [4],
        source: .packed(Map3DHKLuiSengChunMesh.self),
        // The shophouse next door, wall to wall with it.
        keeps: [(2.83, -12.37)],
        size: (19.04, 23.88, 23.58),
        clearsProps: true)
}
