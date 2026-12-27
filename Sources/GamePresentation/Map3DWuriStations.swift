import Map3DMeshData

/// Decision 2295: Taiwan Railway's Wuri (臺鐵烏日站), on the ground: the
/// station house on Sanmin Street with its ten white waves of eaves between
/// green columns, the tower at its western end, and north of it the island
/// platform between the two tracks, 271 m long, its long roof on pairs of
/// brick-red columns. Modelled by the local studio on OpenStreetMap's
/// outlines and tracks (ODbL) and photographs, with no lettering, and
/// written here by `tools/landmarks/glb_to_swift.py --turn -0.31 --raise 1.2`:
/// its feet reach 1.2 m under the street.
///
/// The Taichung MRT's viaduct runs beside its platform: the station stands
/// on the rails on the ground and reads none over
/// ``Map3DStationLandmark/maxRailAboveGround``.
enum Map3DWuriTRAStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tra-wuri", map: "taiwan",
        latitude: 24.108879, longitude: 120.622403,
        sink: 1.2,
        palette: [Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm,
                  Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.platform, Map3DPalette.redBrick, Map3DPalette.slatGold,
                  Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terrazzo, Map3DPalette.tunnelLining],
        // paneSky: upright panes only. Lit at night: the white waves of the
        // eaves and the ribs over them.
        glass: [5], floodlit: [2],
        encoded: encoded,
        station: Map3DStationLandmark(railHeight: 2.36, suppressesPlatforms: .all, maxRailAboveGround: 4, maxShift: 1.5,
                                      ownsPlatforms: true, middle: (-17.67, -0.125)),
        size: (269.14, 52.07, 8.44))
}

/// Decision 2295: the Taichung MRT's Wuri (臺中捷運烏日站, G16), 250 m east of
/// Taiwan Railway's: two curved white wings of roof over the Green Line's
/// viaduct, the chequered green and blue panes and the planting down its
/// sides, the tower of Exit 2 on Jianguo Road to its north and the covered
/// bridge over the railway to Exit 1's hall to its south. From the same
/// studio, `glb_to_swift.py --raise 2`.
///
/// Its piers stand between the lanes of Jianguo Road, so it is not moved
/// across (``Map3DStationLandmark/maxShift``).
enum Map3DWuriMRTStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tmrt-wuri", map: "taiwan",
        latitude: 24.108891, longitude: 120.624898,
        sink: 2,
        palette: [Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.concrete, Map3DPalette.platform, Map3DPalette.slateRoofTile,
                  Map3DPalette.rail, Map3DPalette.steel, Map3DPalette.bridge, Map3DPalette.tankSteel, Map3DPalette.paneSky,
                  Map3DPalette.patinaGreen, Map3DPalette.embankment, Map3DPalette.crown, Map3DPalette.terracottaTile, Map3DPalette.slatGold],
        // bridge, paneSky and patinaGreen: the upright panes of the hall, the
        // lift and the exits.
        glass: [7, 9, 10],
        encoded: encoded,
        station: Map3DStationLandmark(railHeight: 12.74, suppressesPlatforms: .elevated, keepsBelow: 2, maxShift: 0,
                                      ownsPlatforms: true, middle: (-1.78, -23.095)),
        // The three buildings beside Exit 2's tower and the one beside the
        // bridge, 1.7 m and more clear of it but within the plan's margin.
        keeps: [(-10.9, 45.3), (2.5, 29.4), (5.2, 19.3), (31.6, -53.1)],
        size: (88.52, 139.43, 32.49))
}

extension Map3DWuriTRAStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DWuriTRAStationMesh.encoded }
}

extension Map3DWuriMRTStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DWuriMRTStationMesh.encoded }
}
