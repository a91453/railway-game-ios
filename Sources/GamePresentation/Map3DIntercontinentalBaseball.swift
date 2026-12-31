import Map3DMeshData

/// Taichung Intercontinental Baseball Stadium (臺中洲際棒球場), decision
/// 2296: the two red steel arches, one along each side of the infield, that
/// hold the white roof over its stands, the truss between them over the
/// great stairs at its south-western corner, two tiers of seats, the
/// diamond and the open outfield under four light towers, from the author's
/// studio's model. Its outline and place © OpenStreetMap contributors,
/// relation 9106109, ODbL 1.0; its arches from photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3.5 --centre`: the
/// studio's origin is 24.19971785, 120.6847864; it is registered at the
/// middle of its footprint, 8.07 m west and 1.87 m north of that.
enum Map3DIntercontinentalBaseball {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taichung-intercontinental-baseball", map: "taiwan", latitude: 24.1997346, longitude: 120.6847069,
        // The studio's 0, the ground at its middle; its plaza is 2.45 m over
        // that and its field 2.55 m, over the ground all round.
        sink: 3.5,
        palette: [
            Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.concrete, Map3DPalette.steel, Map3DPalette.slateRoofTile,
            Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.canopy, Map3DPalette.playerRim, Map3DPalette.patinaGreen,
            Map3DPalette.crown, Map3DPalette.redBrick, Map3DPalette.tankSteel, Map3DPalette.playerRoof, Map3DPalette.paneSky,
            Map3DPalette.slatGold, Map3DPalette.bridge, Map3DPalette.platform, Map3DPalette.embankment, Map3DPalette.rail,
        ],
        glass: [14],
        // Lit at night (decision 2242): the white roof and the red arches.
        // Not the pale yellow of its light towers (13): it is on their
        // backs, away from the field, and on the arches' feet.
        floodlit: [0, 5, 6],
        source: .packed(Map3DIntercontinentalBaseballMesh.self),
        // The domed banquet hall south of it. The shopping centre east of it
        // is a landmark of its own (decision 2477).
        keeps: [(-6.78, -147.14)],
        size: (222.23, 201.00, 61.11),
        clearsProps: true)
}
