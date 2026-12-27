import Map3DMeshData

/// Decision 2312: Taiwan Railway's Songzhu (臺鐵松竹站) on its viaduct in
/// Taichung: two side platforms under one long silver roof in waves, cut
/// aslant at both ends and turned down along its sides, thirteen round
/// skylights down its ridge, dark forked struts and red level slats along
/// the platforms, a glazed concourse on the second floor and from it, to the
/// north-west, a short landing towards the metro. Modelled by the local studio
/// on OpenStreetMap's outlines and tracks (ODbL) and photographs, with no
/// lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 1.6`: its feet reach
/// 1.6 m under the street.
enum Map3DSongzhuTRAStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tra-songzhu", map: "taiwan",
        latitude: 24.179868, longitude: 120.70199,
        sink: 1.6,
        palette: [Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.heritageBrick, Map3DPalette.paneSky,
                  Map3DPalette.patinaGreen, Map3DPalette.platform, Map3DPalette.redBrick, Map3DPalette.slatGold, Map3DPalette.slateRoofTile,
                  Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terrazzo, Map3DPalette.tunnelLining],
        // paneSky: upright panes only. At night the red slats and girders
        // along both platforms are lit.
        glass: [4], floodlit: [7],
        encoded: encoded,
        // The real second track runs west of the first; the demo's Taiwan
        // Railway has its own to the east, and the station goes 4.5 m that
        // way to have both between its platforms.
        station: Map3DStationLandmark(railHeight: 10.51, suppressesPlatforms: .all, keepsBelow: 1.6, maxShift: 4.5,
                                      ownsPlatforms: true, middle: (-0.66, 9.67)),
        size: (48.44, 207.34, 21.04))
}

/// Decision 2312: the Taichung MRT's Songzhu (臺中捷運松竹站, G04), 120 m to
/// the north-west over Beitun Road: a long pale roof in two wings, open
/// between them over the trusses, a low station house on the park's side and
/// a tall one behind upright fins on the other, and from its third exit the
/// covered bridge, bent once, to Taiwan Railway's concourse. From the same
/// studio, by the same command.
///
/// The bridge is level and stands at Taiwan Railway's floor
/// (``Map3DStationLandmark/connection``), its roof at that station's; the
/// stairs and the lift of the tall station house take up the difference.
enum Map3DSongzhuMRTStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tmrt-songzhu", map: "taiwan",
        latitude: 24.180821, longitude: 120.701395,
        sink: 1.6,
        palette: [Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.paneSky, Map3DPalette.patinaGreen,
                  Map3DPalette.platform, Map3DPalette.slatGold, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel,
                  Map3DPalette.terrazzo, Map3DPalette.tunnelLining],
        // paneSky: upright panes only. At night the steel is lit: the
        // trusses in the roof's openings, the window frames and the bridge.
        glass: [3], floodlit: [8],
        encoded: encoded,
        station: Map3DStationLandmark(railHeight: 16.77, suppressesPlatforms: .all, keepsBelow: 1.6, maxShift: 0,
                                      ownsPlatforms: true, middle: (2.415, -4.645), connection: transfer),
        size: (96.13, 101.47, 31.04))

    /// The seam is 6 mm short of Taiwan Railway's floor, so no two faces lie
    /// in one plane there. The end under the station house stays where it
    /// is; the bend and what is beyond it go with the other station.
    static let transfer = Map3DStationLandmark.Connection(
        landmark: Map3DSongzhuTRAStation.registration.id,
        seam: (50.1159, -53.3961, 6.15), otherSeam: (-10.34, 52.155, 4.88),
        outline: [(29.79, -31.41), (56.41, -42.06), (50.51, -56.82), (23.88, -46.17)], above: 5.2, top: 9.8,
        roof: (9.38, 8.21), easing: ((41.596, -38.179), (51.809, -42.264)))
}

extension Map3DSongzhuTRAStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DSongzhuTRAStationMesh.encoded }
}

extension Map3DSongzhuMRTStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DSongzhuMRTStationMesh.encoded }
}
