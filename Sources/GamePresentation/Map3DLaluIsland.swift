import Map3DMeshData

/// Decision 928: Lalu Island (拉魯島) in the middle of Sun Moon Lake.
/// Decision 2294: modelled again by the local studio from photographs
/// (lessons in the private assets repository's
/// `docs/studio/lessons/tw-landmark-cien-pagoda.md`): a mound of grass and
/// reeds with a pale stone rim and two trees, and seven floating rafts of
/// plants west, south and east of it, near and far. Written here by
/// `tools/landmarks/glb_to_swift.py --centre --turn 0 --raise 0.50` (``encoded``):
/// it reaches half a metre under the lake's bed, so it is sunk that far, and
/// the rafts lie 0.2 m and more over the water the map draws 0.245 m over
/// that bed.
enum Map3DLaluIsland {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-lalu-island", map: "taiwan",
        // The island's middle is OpenStreetMap's (way 558290837,
        // 23.8556785, 120.9112909); with its rafts the footprint's middle
        // is 2.5 m west and 2.7 m south of it.
        latitude: 23.8556540, longitude: 120.9112660,
        sink: 0.5,
        // Its materials' names are the palette's own. Dark at night, as the
        // real one is.
        palette: [
            Map3DPalette.terrazzo, Map3DPalette.concrete, Map3DPalette.embankment, Map3DPalette.slatGold, Map3DPalette.timber,
            Map3DPalette.crown, Map3DPalette.patinaGreen, Map3DPalette.trunk, Map3DPalette.cityRoofs[2].color, Map3DPalette.arcade,
        ],
        encoded: encoded,
        // 78.9 m by 21.5 m with the rafts, the treetops 9.6 m over the
        // lake's bed.
        size: (78.88, 21.47, 10.10))

    /// The island's line in the water, for the lake to run on under it: the
    /// base map leaves out an island of its own there, wider than the
    /// model's shore north and south, a strip of bare ground on which one
    /// of the rafts lay. The lake's bed is level round it, so the site's
    /// level is the bed's.
    static let site = Map3DLevelledSite(id: "tw-lalu-island", latitude: registration.latitude, longitude: registration.longitude,
                                        west: -39.44, east: 39.44, south: -10.74, north: 10.74,
                                        island: [(-22, -10), (-12, -20), (14, -20), (26, -8), (26, 14), (12, 26), (-10, 26), (-22, 14)])
}

extension Map3DLaluIsland {
    static var encoded: [String: String] { Map3DMeshData.Map3DLaluIslandMesh.encoded }
}
