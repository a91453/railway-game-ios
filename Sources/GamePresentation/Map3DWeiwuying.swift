import Map3DMeshData

/// The National Kaohsiung Center for the Arts (衛武營, decision 928), since
/// decision 1948 the local studio's revision 4.1: one white roof that rolls
/// over four halls, its crests measured on photographs, three light wells
/// open right through it and 62 skylights, the plaza under it between the
/// halls, and the outdoor theatre's eight curved tiers in the lawn where the
/// roof comes down in the middle of its long south side. Its plan is
/// OpenStreetMap's (way 203360692, ODbL), its long side bearing 110°, and it
/// is written here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25`
/// (``encoded``).
enum Map3DWeiwuying {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-weiwuying", map: "taiwan",
        // OpenStreetMap's outline's middle.
        latitude: 22.6229169, longitude: 120.3423926,
        // roofWhite, ceilingGrey (under the roof), hallWall, glazing,
        // opening, lawn, seatWhite (the outdoor theatre), warm_lit.
        palette: [Map3DPalette.ground, Map3DPalette.tankSteel, Map3DPalette.concrete, Map3DPalette.signBracket,
                  Map3DPalette.slateRoofTile, Map3DPalette.park, Map3DPalette.terrazzo, Map3DPalette.tunnelLamp],
        glass: [3], floodlit: [6], glowing: [7],
        encoded: encoded,
        // The map's ground is near level under it, but for its edges, up to
        // 1.1 m lower: on its highest, over a base of its paving's concrete.
        plinth: Map3DPalette.concrete,
        // The turned roof, 264.5 m by 226 m; its highest crest 39.5 m over
        // its plaza.
        size: (264.48, 226.04, 39.75))
}

extension Map3DPalette {
    /// Decision 928: glass in the shade (under a deep roof, behind a
    /// depot's doors): the dark glass the depots, the street's shops and
    /// the old models already wrote for themselves, now the palette's.
    static let shadedGlass = Map3DColor.rgb(0x26313D)
}

extension Map3DWeiwuying {
    static var encoded: [String: String] { Map3DMeshData.Map3DWeiwuyingMesh.encoded }
}
