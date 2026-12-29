import Map3DMeshData

/// The Museum of Archaeology, Tainan Branch of the National Museum of
/// Prehistory (史前館南科考古館), beside the High Speed Rail in the Tainan
/// Science Park, decision 2317: two wings of dark basalt with a square glass
/// tube some 89 m long run through them askew, the bridges across it, the
/// two sunken courts in the roof and the rows of panels, from the author's
/// studio's model. Its outline and place © OpenStreetMap contributors, way
/// 782263341, ODbL 1.0; its measures from what its architects published and
/// photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3.05 --centre`: the
/// studio's origin is 23.1009336, 120.2837116; it is registered at the
/// middle of its footprint, 0.81 m west of that.
enum Map3DNankeArchaeologyMuseum {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-nanke-archaeology-museum", map: "taiwan", latitude: 23.1009336, longitude: 120.2837037,
        // Its foot 4.70 m over the sea, over the lake the map's ground has as
        // its yard: the ground at its middle is about 6.5 m.
        baseHeight: 7.75, sink: 3.05,
        palette: [
            Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.tankSteel, Map3DPalette.arcade, Map3DPalette.steel, Map3DPalette.paneSky,
            Map3DPalette.bridge, Map3DPalette.playerRim, Map3DPalette.cityRoof, Map3DPalette.playerRoof, Map3DPalette.slatGold,
            Map3DPalette.tunnelLining,
        ],
        // The glass tube; the basalt wings lit at night (decision 2242).
        glass: [5], floodlit: [0, 2],
        source: .packed(Map3DNankeArchaeologyMuseumMesh.self),
        // The two wings, without the ends of the tube over the ground.
        body: [(-34.69, -35.5), (36.31, -35.5), (36.31, 35.5), (-34.69, 35.5)],
        size: (91.42, 71.00, 24.05),
        clearsProps: true)
}
