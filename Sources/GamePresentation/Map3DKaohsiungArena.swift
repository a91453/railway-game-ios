import Map3DMeshData

/// Decision 1926: Kaohsiung Arena (高雄巨蛋, 42 m) by the metro's Kaohsiung
/// Arena station: the shallow oval dome tilted up to the south-east over
/// its glass front, with a flight of steps either side. The hall of
/// `EventVenueCatalog`'s `tw19`. Modelled by the local studio on
/// OpenStreetMap's outline (relation 5663918, ODbL), its shape read from
/// photographs, and written here by `tools/landmarks/glb_to_swift.py
/// --turn 0 --raise 0.25` (``encoded``). Decision 895: a registered
/// landmark.
enum Map3DKaohsiungArena {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-kaohsiung-arena", map: "taiwan",
        // The outline's own middle, which the studio built it round; half
        // a metre from the venue's.
        latitude: 22.6686604, longitude: 120.3019101,
        // railTop, tankSteel, ground, paved, concrete, slateRoofTile,
        // rail, steel, paneSky, ballast, canopy: all existing slots.
        palette: [Map3DPalette.railTop, Map3DPalette.tankSteel, Map3DPalette.ground, Map3DPalette.paved,
                  Map3DPalette.concrete, Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.steel,
                  Map3DPalette.paneSky, Map3DPalette.ballast, Map3DPalette.canopy],
        glass: [5, 8],
        encoded: encoded,
        // OpenStreetMap relation 5663919, an "office" without a name: the
        // arena's own east wing, which would stand before its glass front
        // and its steps as a grey block.
        replaces: [(east: 64.22, north: -27.89)],
        // The map's ground falls 1 m across it, highest at its middle: it
        // stands on a base, or its edge would be 0.75 m in the air.
        plinth: Map3DPalette.concrete,
        // 42 m over its ground, its foot 0.25 m under it.
        size: (142.45, 141.97, 42.25))
}

extension Map3DKaohsiungArena {
    static var encoded: [String: String] { Map3DMeshData.Map3DKaohsiungArenaMesh.encoded }
}
