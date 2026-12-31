import Map3DMeshData

/// The Kowloon Mosque and Islamic Centre (九龍清真寺暨伊斯蘭中心) on Nathan
/// Road in Tsim Sha Tsui, decision 2497, of 1984: the white dome over the
/// upper prayer hall, a minaret at each corner and the rows of pointed
/// windows, from the author's studio's model, its shape checked against the
/// Lands Department's 3D Visualisation Map. Its outlines © OpenStreetMap
/// contributors, ways 149352980, 184759923 and 184759925, ODbL 1.0; its
/// fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.4 --pack`: the studio's
/// origin is the middle of its footprint already.
enum Map3DHKKowloonMosque {
    static let latitude = 22.29872399423985, longitude = 114.1717182331718

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-kowloon-mosque", map: "hongkong", latitude: latitude, longitude: longitude,
        sink: 4.7,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.heritageBrick,
            Map3DPalette.limestoneWarm, Map3DPalette.paved, Map3DPalette.tankSteel, Map3DPalette.terracottaTile,
        ],
        // Its panes are painted dark grey.
        glass: [1],
        source: .packed(Map3DHKKowloonMosqueMesh.self),
        // The two small buildings along its south side (ways 724436709 and
        // 724436710).
        keeps: [(8.36, -23.79), (2.53, -23.28)],
        size: (38.75, 36.67, 32.35),
        clearsProps: true)
}
