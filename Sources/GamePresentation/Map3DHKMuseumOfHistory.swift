import Map3DMeshData

/// The Hong Kong Museum of History (香港歷史博物館) in Tsim Sha Tsui East,
/// decision 2545, of 1998: a long wall of blue-grey tiles with a round bay of
/// windows in its middle and a drum above it, five metal vaults that rise one
/// behind the other, an open wing of a roof over its plant and a curved
/// canopy at its door, from the author's studio's model, its shape checked
/// against the Lands Department's 3D Visualisation Map. Its outline ©
/// OpenStreetMap contributors, relation 10331794, ODbL 1.0; its fronts from
/// photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1 --pack`: the studio's
/// origin is the middle of its footprint already.
enum Map3DHKMuseumOfHistory {
    static let latitude = 22.30193409626395, longitude = 114.177420828503

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-museum-of-history", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 2,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete,
            Map3DPalette.limestoneWarm, Map3DPalette.paved, Map3DPalette.plaza, Map3DPalette.portal, Map3DPalette.railTop,
            Map3DPalette.redBrick, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.tunnelWall,
        ],
        glass: [11], floodlit: [6],
        source: .packed(Map3DHKMuseumOfHistoryMesh.self),
        // Itself, its entrance's glass porch, and two outlines at the foot
        // of its wing on Science Museum Road.
        replaces: [(-9.77, 9.58), (-17.19, -51.59), (47.08, -8.69), (48.67, -12.94)],
        // The Hong Kong Science Museum beside it.
        keeps: [(16.11, -94.88)],
        body: [
            (-45.71, -67.88), (-48.05, -67.57), (-50.85, -64.44), (-52.45, -62.65), (-54.05, -60.86), (-58.13, -53.79), (-58.68, -41.17),
            (-56.96, -28.06), (-19.92, 45.7), (-13.53, 58.39), (-9.62, 61.9), (4.31, 66.76), (7.21, 67.52), (9.64, 67.88),
            (36.21, 51.73), (38.89, 49.41), (40.55, 45.75), (44.62, 27.97), (58.68, -34.96), (58.12, -36.06), (37.7, -58.85),
            (33.84, -62.32),
        ],
        size: (117.36, 135.76, 32.52),
        clearsProps: true)
}
