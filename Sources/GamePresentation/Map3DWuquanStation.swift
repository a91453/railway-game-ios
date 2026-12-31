import Map3DMeshData

/// Decision 2502: Taiwan Railway's Wuquan Station (臺鐵五權站) on Taichung's
/// viaduct: a long roof with a row of round skylights along the gap in its
/// middle, twelve white folded blades a side, rust-red edge beams, the glass
/// concourse, and the wide stair to Sanmin Road beside a black ribbon of
/// sculpture on the grass. Modelled by the author's studio after the author's
/// own model of it, on OpenStreetMap's tracks and outlines (ODbL) and
/// photographs, with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 1.6 --pack`.
enum Map3DWuquanStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tra-wuquan", map: "taiwan",
        latitude: 24.128724579, longitude: 120.666468934,
        sink: 1.6,
        palette: [
            Map3DPalette.arcade, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.heritageBrick,
            Map3DPalette.paneSky, Map3DPalette.park, Map3DPalette.patinaGreen, Map3DPalette.platform, Map3DPalette.slatGold,
            Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terrazzo, Map3DPalette.tunnelLining,
        ],
        // paneSky: upright panes only, the concourse's. At night the viaduct's concrete is lit.
        glass: [5], floodlit: [2],
        source: .packed(Map3DWuquanStationMesh.self),
        station: Map3DStationLandmark(railHeight: 10.95, suppressesPlatforms: .all, keepsBelow: 1.6, minRailHeight: 10.1, maxShift: 0.5,
                                      ownsPlatforms: true),
        size: (180.06, 99, 22.02),
        clearsProps: true)
}
