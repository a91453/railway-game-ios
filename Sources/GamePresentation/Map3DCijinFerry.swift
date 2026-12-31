import Map3DMeshData

/// Cijin Ferry Terminal (旗津輪渡站), decision 2280: the brick terminal at
/// the end of Miaocian Road, from the author's studio's own model: the long
/// hall with its bent north-western wing, eight bays of arched windows each
/// side, the two gabled pavilions on its roof, the open tower of four piers
/// and two tiers of white beams round an octagonal turret, and its two
/// boarding decks on the harbour. It takes the place of decision 592's, and
/// is registered as every remade landmark is. Its plan and place ©
/// OpenStreetMap contributors, way 255744758, ODbL 1.0; its fronts from
/// photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 4 --centre`: the
/// studio's origin is 22.6139938, 120.2697235; it is registered at the
/// middle of its footprint, 0.32 m west and 4.10 m south of that.
enum Map3DCijinFerry {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-cijin-ferry", map: "taiwan", latitude: 22.6139566943, longitude: 120.2697203627,
        // The studio's 0, the ground it was built on; its floor 0.62 m over
        // that, its footings down into the water's edge.
        sink: 4,
        // The footings; its brick and roof tiles; the darker brick; the
        // tower's beams, bands and caps; the decks and copings; the sign
        // boards; the windows; the lanes; the railings and lettering; the
        // awnings and the dark panels on the roof; the flat roof; the
        // openings' shadows.
        palette: [Map3DPalette.concrete, Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.paved,
                  Map3DPalette.limestoneWarm, Map3DPalette.slateRoofTile, Map3DPalette.paneSky, Map3DPalette.patinaGreen,
                  Map3DPalette.slatGold, Map3DPalette.playerRim, Map3DPalette.steel, Map3DPalette.redBrick],
        glass: [6], floodlit: [3],
        source: .packed(Map3DCijinFerryMesh.self),
        // Way 255744758, the terminal itself.
        replaces: [(-5.91, 4.42)],
        // It lies across the map (its long side bears 146.3°): the box
        // round it east and north would reach over the street behind it.
        body: [(-34.60, 25.67), (6.22, -35.56), (33.94, -17.08), (-6.88, 44.15)],
        size: (64.20, 60.87, 23.32),
        clearsProps: true)
}
