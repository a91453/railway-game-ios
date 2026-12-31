import Map3DMeshData

/// Taichung City Hall on Taiwan Boulevard (臺中市政府臺灣大道市政大樓),
/// decision 2366: two long wings joined by their upper floors over a passage
/// that runs right through from north to south, the blue-grey grid of glass
/// on the north with the dark box of the assembly hall hung out over the
/// passage, the close horizontal sunshades on the south, and the roof's long
/// sunken skylights round an open court, from the author's studio's model.
/// Its outline and place © OpenStreetMap contributors, ODbL 1.0, set where
/// the map's own building stands, 4 m north of OpenStreetMap's outline; its
/// fronts from photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.6`: the studio's origin
/// is the middle of its footprint already.
enum Map3DTaichungCityHall {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taichung-city-hall", map: "taiwan", latitude: 24.161761, longitude: 120.646846,
        sink: 1.6,
        palette: [
            Map3DPalette.ballast, Map3DPalette.bridge, Map3DPalette.concrete, Map3DPalette.embankment, Map3DPalette.ground,
            Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.park, Map3DPalette.platform, Map3DPalette.slateRoofTile,
            Map3DPalette.tankSteel, Map3DPalette.tunnelLining,
        ],
        // Its upright windows. Lit at night (decision 2242): the stone of the
        // passage's two walls and its ceiling.
        glass: [6], floodlit: [2],
        source: .packed(Map3DTaichungCityHallMesh.self),
        body: [(-123.18, 44.1), (95.43, -89.5), (123.18, -44.1), (-95.43, 89.5)],
        size: (243.75, 177.18, 51.30),
        clearsProps: true)
}
