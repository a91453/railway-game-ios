import Map3DMeshData

/// Decision 928: Chihkan Tower (赤崁樓), Tainan. Since decision 2189 the
/// local studio's second model, the whole precinct inside its wall: the two
/// halls under their double eaves (Haishen Temple before, Wenchang Pavilion
/// behind) on the brick platforms of the Dutch fort, the nine steles on
/// their stone tortoises before them, and round them the Penghu Academy's
/// gate hall, the moon gate, the half-moon pond with its bridge, the lawns
/// and paths, and what is left of the fort's walls. Its plan is
/// OpenStreetMap's (way 158995081 and those in it, ODbL), its heights read
/// from photographs, and it is written here by
/// `tools/landmarks/glb_to_swift.py` (``encoded``; decision 2189 has the
/// command).
enum Map3DChihkanTower {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-chihkan-tower", map: "taiwan",
        // The studio's origin, midway between the two halls (ways 561994807
        // and 183052614), is 22.9975554, 120.2026125; the middle of the
        // precinct 9.77 m west and 13.37 m south of it.
        latitude: 22.9974353, longitude: 120.2025172,
        // The map's ground falls 1.6 m from its south-east corner to its
        // north-western side, and it leans with it (its upright parts
        // upright), its garden 0.25 m over the ground so that neither that
        // nor a park laid on it covers the lawns; the foot of its walls
        // 0.25 m deeper than the studio's.
        sink: 1.58,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.ballast, Map3DPalette.canopy, Map3DPalette.concrete, Map3DPalette.embankment,
                  Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.park, Map3DPalette.patinaGreen,
                  Map3DPalette.paved, Map3DPalette.rail, Map3DPalette.redBrick, Map3DPalette.signBracket,
                  Map3DPalette.slatGold, Map3DPalette.terracottaTile, Map3DPalette.water],
        floodlit: [8, 12],
        encoded: encoded,
        // The hall of the temple next door (OpenStreetMap way 561994812) and
        // the canopy before it (way 1382572619), 3 and 4 m from its northern
        // wall, in the same 4 m squares as its plan.
        keeps: [(-0.36, 54.93), (-5.51, 56.79)],
        // 16.42 m over its garden, to the tips of the halls' ridges.
        size: (69.55, 114.73, 18.32),
        // The base map has the precinct and what lies east of it as one
        // park, and the map put a playground across its wall.
        clearsProps: true)
}

extension Map3DChihkanTower {
    static var encoded: [String: String] { Map3DMeshData.Map3DChihkanTowerMesh.encoded }
}
