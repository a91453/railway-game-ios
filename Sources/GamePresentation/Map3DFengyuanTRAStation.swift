import Map3DMeshData

/// Decision 2498: Taiwan Railway's Fengyuan Station (臺鐵豐原站) on its
/// viaduct over four tracks: thirteen folds of roof set aslant between two
/// rows of H-shaped towers, the canopy of four folds and the great stairs on
/// the west front, and two long island platforms. Modelled by the author's
/// studio after the author's own model of it, on OpenStreetMap's tracks and
/// outlines (ODbL) and photographs, with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 2.6 --pack`. It takes the
/// place of the study decision 1770 made.
enum Map3DFengyuanTRAStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tra-fengyuan", map: "taiwan",
        latitude: 24.25416504117852, longitude: 120.72343106443482,
        sink: 2.6,
        palette: [
            Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.paneSky, Map3DPalette.paved,
            Map3DPalette.platform, Map3DPalette.portal, Map3DPalette.rail, Map3DPalette.railTop, Map3DPalette.redBrick,
            Map3DPalette.roof, Map3DPalette.slatGold, Map3DPalette.steel, Map3DPalette.timber, Map3DPalette.tunnelWall,
        ],
        // paneSky: upright panes only. At night the pale concrete is lit: the
        // towers, the piers and the halls under the tracks.
        glass: [3], floodlit: [2],
        source: .packed(Map3DFengyuanTRAStationMesh.self),
        station: Map3DStationLandmark(railHeight: 12.13, suppressesPlatforms: .all, keepsBelow: 2.6, minRailHeight: 10.9, maxShift: 1.5,
                                      ownsPlatforms: true),
        // The small building 10 m east of its south end.
        keeps: [(-0.43, -72.44)],
        size: (179.74, 305.06, 28.33),
        clearsProps: true)
}
