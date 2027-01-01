import Map3DMeshData

/// Zhongshan Hall (臺北中山堂), decision 2539: Taipei's city hall of
/// assembly of 1936, its porch of three arches, six tall windows under six
/// round ones in a stepped gable, its wings stepping back and the long ridged
/// roof of its auditorium behind, the author's own model. Its outline and
/// place © OpenStreetMap contributors, way 232326529, ODbL 1.0; its fronts
/// from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0.8 --pack`: the model's
/// origin is the middle of its footprint already.
enum Map3DTaipeiZhongshanHall {
    static let latitude = 25.043325615857732, longitude = 121.50960309211676

    /// The ground under it level at 4.2 m, where the map's own lies within
    /// 0.2 m of it, and so with the lines bought too: their tunnels would put
    /// the ground of their cells back to the world's whole 4 m and take the
    /// building down with it.
    static let ground = {
        var ground = Map3DSurveyedGround(id: registration.id, latitude: latitude, longitude: longitude, corners: [],
                                         level: (height: 4.2, outline: (registration.body ?? []).map { ($0.x, $0.y) }))
        ground.overTunnels = true
        return ground
    }()

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taipei-zhongshan-hall", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 0.94,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.limestoneWarm, Map3DPalette.paneSky,
            Map3DPalette.platform, Map3DPalette.redBrick, Map3DPalette.slateRoofTile, Map3DPalette.terrazzo, Map3DPalette.tunnelWall,
        ],
        // Its windows, and the pale stone of its porch and of the round windows
        // and cornice over it.
        glass: [4], floodlit: [3, 8],
        source: .packed(Map3DTaipeiZhongshanHallMesh.self),
        // The underground mall to its north, way 1226373332, which the map's
        // tiles would draw as a tower of fifteen storeys: by the mean of its
        // corners, which is not in the office tower beside it.
        replaces: [(-32.6, 103.9)],
        // Its four low neighbours, ways 1347520314, 1347520311, 1347520313
        // and 1347520309.
        keeps: [(-8.9, 23.4), (30.9, -43.4), (-16.2, 32.6), (44.1, 9.2)],
        body: [
            (30.37, -40.8), (58.1, -35.16), (62.68, -18), (41.48, 0.84), (-35.21, 38.65), (-43.36, 40.82), (-52.09, 11.12), (-55.93, -3.28),
            (-62.67, -31.58), (-47.77, -35.55), (-12.68, -38.96),
        ],
        size: (125.23, 81.51, 25.5),
        clearsProps: true)
}
