import Map3DMeshData

/// The Mizuki earthwork (水城跡) at Dazaifu and Onojo, decision 2328, a dyke
/// of 664 against an invasion, where the JR Kagoshima Main Line cuts through
/// it beside Mizuki Station: 359 m of its two banks under their trees, from
/// the site of the west gate to beyond the line, the stone on the bank and
/// the section through its layers beside the road, and the park with its
/// timber shelter, from the author's studio's model. The cut is left open to
/// the line and the road. Its outlines and place © OpenStreetMap
/// contributors, ways 156953389 and 156953388, ODbL 1.0; its ground from the
/// Geospatial Information Authority of Japan's elevation tiles; its details
/// from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 4`: the studio's origin
/// is the middle of its footprint already.
enum Map3DMizukiRuins {
    static let latitude = 33.517040998195, longitude = 130.491072191044

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-mizuki-ruins", map: "fukuoka", latitude: latitude, longitude: longitude,
        // Its foot 19 m over the sea wherever the ground at its middle, the
        // floor of the cut: its banks rise from 24 m to 39 m.
        baseHeight: 34, sink: 15,
        palette: [
            Map3DPalette.embankment, Map3DPalette.park, Map3DPalette.crown, Map3DPalette.patinaGreen, Map3DPalette.plaza,
            Map3DPalette.limestoneWarm, Map3DPalette.concrete, Map3DPalette.platform, Map3DPalette.ballast,
            Map3DPalette.arcade, Map3DPalette.rail, Map3DPalette.timber, Map3DPalette.trunk, Map3DPalette.redBrick,
            Map3DPalette.heritageBrick, Map3DPalette.slateRoofTile, Map3DPalette.paneSky, Map3DPalette.terrazzo,
        ],
        // Lit at night (decision 2242): the stone and the section's face,
        // and the shelter's posts. The banks and their trees are dark.
        floodlit: [13, 14, 17],
        source: .packed(Map3DMizukiRuinsMesh.self),
        // The park's real shelter, which the model has: the map's buildings
        // leave it out today.
        replaces: [(6.35, 81.72)],
        // Round the western bank alone: the line runs between the two, so a
        // box round both would leave the whole out once it is bought.
        body: [(-132.3, -116.5), (23.7, 0.5), (12.9, 14.9), (-143.1, -102.1)],
        size: (299.80, 234.60, 29.52),
        clearsProps: true)
}
