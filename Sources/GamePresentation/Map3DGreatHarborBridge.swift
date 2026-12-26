import Map3DMeshData

/// Decision 2002: Kaohsiung's Great Harbor Bridge (大港橋, 2020), the swing
/// footbridge over the Third Ship Canal from the light rail's Dayi Pier-2 to
/// the Penglai warehouses: its two white shells, the lattice tower and its
/// ten stays, the viewing deck with the stair winding round the tower, the
/// six timber cable boxes, the turning pier in the water, the stairs and two
/// curved ramps on the Dayi quay. Modelled by the local studio on
/// OpenStreetMap's outline (way 1137765107, ODbL), its heights solved from
/// photographs, and written here by `tools/landmarks/glb_to_swift.py
/// --raise 4.00` (``encoded``); it takes the place of decision 592's, built
/// in code. Decision 895: a registered landmark.
enum Map3DGreatHarborBridge {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-great-harbor-bridge", map: "taiwan",
        // The studio's origin, the middle of its box.
        latitude: 22.6178995, longitude: 120.2839513,
        // The quay's level on the water at its middle, its piers' feet 4 m
        // under that. No `deck`: no road crosses, and its deck is over its
        // own ramps and stairs.
        sink: 4.00,
        // steelWhite, deckWhite, soffitGrey, asphalt, deckTimber, boxTimber,
        // pierConcrete, pierDark, socketSteel.
        palette: [Map3DPalette.ground, Map3DPalette.hallWalls[0], Map3DPalette.concreteWalls[1], Map3DPalette.arcade,
                  Map3DPalette.timber, Map3DPalette.terracottaTile, Map3DPalette.concrete, Map3DPalette.slateRoofTile,
                  Map3DPalette.steel],
        floodlit: [0],
        encoded: encoded,
        // Along the bridge, 63.0° from east: the box east and north would
        // reach over the light rail past its stairs' foot, and the bridge
        // would go once that line is bought.
        body: [(-20.61, -70.81), (39.52, 47.26), (5.49, 64.59), (-54.64, -53.48)],
        // 56.3 m over the quay.
        size: (78.08, 127.04, 60.30))
}

extension Map3DGreatHarborBridge {
    static var encoded: [String: String] { Map3DMeshData.Map3DGreatHarborBridgeMesh.encoded }
}
