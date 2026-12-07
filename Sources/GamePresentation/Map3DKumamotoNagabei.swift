// Decision 1018 (續 7): Kumamoto Castle's Nagabei (熊本城長塀), the 242.44 m
// black-and-white plaster wall and curving stone wall (ishigaki) along the
// north bank of the Tsuboi River on the Fukuoka map's south end. Modelled by
// the local studio from photographs (`a91453/railway-assets-private-2`
// `game-art-previews/docs/art/kumamoto-nagabei-2026-11/revision-1`; lessons
// in `docs/studio/lessons/kumamoto-nagabei.md`), turned 21.3° anticlockwise
// (+x along bearing 68.7° of OSM way 375783919) and written by
// `tools/landmarks/glb_to_swift.py --centre --turn 21.3` (``encoded``).

import Map3DMeshData

/// Kumamoto Castle's Nagabei (long wall and stone wall) along the Tsuboi River.
enum Map3DKumamotoNagabei {
    static let registration = Map3DLandmarkRegistration(
        id: "kumamoto-nagabei", map: "fukuoka",
        // Midpoint of OSM way 375783919 (west 32.803187, 130.705110 to east
        // 32.803955, 130.707440; `--centre` shift 0.00 m). The 5 m stone wall
        // stands at the river-side foot (sink 0), its north face buried into
        // the higher castle terrain.
        latitude: 32.803571, longitude: 130.706275,
        palette: Map3DKumamotoCastleKeep.palette,
        encoded: encoded,
        size: (227.50, 92.24, 7.16))
}

extension Map3DKumamotoNagabei {
    static var encoded: [String: String] { Map3DMeshData.Map3DKumamotoNagabeiMesh.encoded }
}
