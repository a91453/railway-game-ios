import Map3DMeshData

/// Decision 2536: Taiwan Railway's Toujiacuo Station (臺鐵頭家厝站) on
/// Taichung's viaduct in Tanzi: a long roof of waves with a folded wing down
/// either side on forked posts, rust-red edge beams, eighteen piers, the stairs
/// at its four corners and, at its south end, the wide stair beside the glass
/// lift shaft. Modelled by the author's studio after the author's own model of
/// it, on OpenStreetMap's tracks and outlines (ODbL) and photographs, with no
/// lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.72 --pack`.
///
/// Its feet reach 0.72 m under the files' height 0, which stands 1.8 m under
/// the street (``Map3DLandmarkRegistration/sink``).
enum Map3DToujiacuoTRAStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tra-toujiacuo", map: "taiwan",
        latitude: 24.1953448315, longitude: 120.7039605385,
        sink: 2.52,
        palette: [
            Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.paneSky,
            Map3DPalette.platform, Map3DPalette.rail, Map3DPalette.slatGold, Map3DPalette.steel, Map3DPalette.tankSteel,
        ],
        // paneSky: upright panes only. At night the wings of its roof
        // and the rust-red beams along it are lit, not the viaduct.
        glass: [4], floodlit: [0, 3],
        source: .packed(Map3DToujiacuoTRAStationMesh.self),
        station: Map3DStationLandmark(railHeight: 13.02, suppressesPlatforms: .all, keepsBelow: 2.77, minRailHeight: 10, maxShift: 0,
                                      ownsPlatforms: true),
        // The houses along either side, some under the edge of its roof.
        keeps: [
            (-13.8, 61.8), (-18.7, -3.3), (-20.1, 14.2), (-20.8, 80.6), (-25.4, -15.8), (-25.5, -23.3),
            (-27.5, 1.2), (-36.8, -72.9), (-71.5, -50), (1.3, -123.9), (11.7, -30.8), (13.5, -70.7),
            (16.1, -42.7), (17.9, 4.8), (19, -7.5), (21.8, 29.8), (21.9, 13.6), (23, -20),
            (25.8, 87.7), (32.6, 83.3), (42, -52), (54.2, -16.7),
        ],
        size: (46.58, 209.16, 22.07),
        clearsProps: true)

    /// The five storeys beside its middle, whose corner comes 0.2 m
    /// into the wing of its roof: from just outside the wing on.
    static let cut = Map3DNeighbourCut(
        landmark: registration.id, latitude: registration.latitude, longitude: registration.longitude,
        building: (19, -7.5), pieces: [(from: (13.5, -1.69), toward: (0.9923, -0.124))])
}
