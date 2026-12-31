import Map3DMeshData

/// Taichung City Council (臺中市議會議政大樓), decision 2366: the tall thin
/// slab of glass across the garden avenue from the City Hall, with the great
/// opening through its upper half over a hollowed terrace, the assembly hall
/// under that, the dark band across its north front and the high passage
/// under its middle, from the author's studio's model. Its outline and place
/// © OpenStreetMap contributors, ODbL 1.0, set where the map's own building
/// stands, 4 m north-west of OpenStreetMap's outline; its fronts from
/// photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.6`: the studio's origin
/// is the middle of its footprint already.
enum Map3DTaichungCityCouncil {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taichung-city-council", map: "taiwan", latitude: 24.158608, longitude: 120.644766,
        sink: 1.6,
        palette: [
            Map3DPalette.bridge, Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.paneSky, Map3DPalette.platform,
            Map3DPalette.slateRoofTile, Map3DPalette.tankSteel,
        ],
        // Its upright windows. Lit at night (decision 2242): the pale stone
        // inside the great opening and the passage.
        glass: [3], floodlit: [1],
        source: .packed(Map3DTaichungCityCouncilMesh.self),
        body: [(-55.11, 15.1), (38.58, -42.15), (55.11, -15.1), (-38.58, 42.15)],
        size: (110.10, 84.20, 73.50),
        clearsProps: true)
}
