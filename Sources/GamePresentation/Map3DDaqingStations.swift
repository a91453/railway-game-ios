import Map3DMeshData

/// Decision 2308: Taiwan Railway's Daqing (臺鐵大慶站) on its viaduct in
/// Taichung: two side platforms, their curved silver sides and four wings of
/// roof turned up at the ends, fifteen oval skylights down the middle and
/// the V-shaped struts along the edge; from the western end of its second
/// platform a glazed passage towards the metro. Modelled by the local studio
/// on OpenStreetMap's outlines and tracks (ODbL) and photographs, with no
/// lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 1.6`: its feet reach
/// 1.6 m under the street.
enum Map3DDaqingTRAStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tra-daqing", map: "taiwan",
        latitude: 24.11942, longitude: 120.648777,
        sink: 1.6,
        palette: [Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.heritageBrick, Map3DPalette.paneSky,
                  Map3DPalette.patinaGreen, Map3DPalette.platform, Map3DPalette.slatGold, Map3DPalette.slateRoofTile, Map3DPalette.steel,
                  Map3DPalette.tankSteel, Map3DPalette.tunnelLining],
        // paneSky: upright panes only. At night the steel is lit: the rims
        // of the fifteen skylights, the eaves and the ribs of the shells.
        glass: [4], floodlit: [9],
        encoded: encoded,
        // The real second track runs north-west of the first, between the
        // platforms; the game lays one to the south-east (the demo's Taiwan
        // Railway), and the station goes 4 m that way to have both between
        // its platforms. Over one track, or none, it stands where it is.
        station: Map3DStationLandmark(railHeight: 10.75, suppressesPlatforms: .all, keepsBelow: 1.6, maxShift: 4.5,
                                      ownsPlatforms: true, middle: (4.165, 4.435)),
        size: (174.77, 127.75, 19.22))
}

/// Decision 2308: the Taichung MRT's Daqing (臺中捷運大慶站, G13), 125 m to
/// the west: two wavy bands of roof out of step over the Green Line's
/// viaduct, windows set back behind close upright ribs, a tall and a low
/// station house on the street, and to the east the bridge to Taiwan
/// Railway's second platform. From the same studio, by the same command.
///
/// The bridge's floor is Taiwan Railway's (``Map3DStationLandmark/connection``):
/// its eastern part stands at that platform, on columns and a lift as long
/// as that takes, and the two passages from the metro's concourse run up or down
/// to it.
enum Map3DDaqingMRTStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tmrt-daqing", map: "taiwan",
        latitude: 24.119113, longitude: 120.64759,
        sink: 1.6,
        palette: [Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.paneSky, Map3DPalette.patinaGreen,
                  Map3DPalette.platform, Map3DPalette.slatGold, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel,
                  Map3DPalette.tunnelLining],
        glass: [3], floodlit: [8],
        encoded: encoded,
        // Its own rails are drawn 10.5 to 13.5 m over its feet; higher ones
        // are Taiwan Railway's beside it (14.8 m with that station bought).
        station: Map3DStationLandmark(railHeight: 16.35, suppressesPlatforms: .all, keepsBelow: 1.6,
                                      maxRailAboveGround: 14.1, maxShift: 0, ownsPlatforms: true, middle: (2.115, -6.3), connection: transfer),
        size: (96.13, 83.92, 31.34))

    /// The seam is 6 mm short of Taiwan Railway's floor, so no two faces lie
    /// in one plane there.
    static let transfer = Map3DStationLandmark.Connection(
        landmark: Map3DDaqingTRAStation.registration.id,
        seam: (49.205, 3.1333, 12.14), otherSeam: (-71.46, -30.87, 11.52),
        outline: [(8.61, -14.72), (46.06, 10.24), (52.14, 1.11), (14.70, -23.85)], above: 5)
}

extension Map3DDaqingTRAStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DDaqingTRAStationMesh.encoded }
}

extension Map3DDaqingMRTStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DDaqingMRTStationMesh.encoded }
}
