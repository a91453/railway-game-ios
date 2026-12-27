// Decision 1018: the Queen's Head (女王頭) and two mushroom rocks (蕈狀岩)
// at Yehliu on the Taiwan map's north coast. Decision 2294: modelled again
// by the local studio from photographs, each rock its own shape in the
// place of the turned ones of before (lessons in the private assets
// repository's `docs/studio/lessons/tw-landmark-yehliu-queens-head.md`), and
// written here by `tools/landmarks/glb_to_swift.py --raise 0.20`
// (``encoded``): each rock's foot goes 0.20 m into the ground (`sink`), as
// the studio built it, and its origin is the middle of its neck, not of the
// box round it. Not turned: OpenStreetMap maps the rocks as points with no
// bearing.

import Map3DMeshData

/// The Queen's Head.
enum Map3DYehliuQueensHead {
    static let registration = Map3DLandmarkRegistration(
        id: "yehliu-queens-head", map: "taiwan",
        // OSM node 4199791991 (女王頭).
        latitude: 25.2087809, longitude: 121.6931330,
        sink: 0.20,
        // The sandstone of the neck and mound; the hard rock of the head, its
        // edges in the light, and its hollows.
        palette: [Map3DPalette.slatGold, Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.cityRoofs[2].color],
        encoded: encoded,
        size: (1.86, 1.38, 2.70))
}

/// Two mushroom rocks along the path to the Queen's Head.
enum Map3DYehliuMushroomRocks {
    static let rockA = Map3DLandmarkRegistration(
        id: "yehliu-mushroom-rock-a", map: "taiwan",
        // OSM node 4199791990 (冰淇淋石).
        latitude: 25.2075065, longitude: 121.6909667,
        sink: 0.20,
        // The sandstone, the red-brown lower ball, then the hard rock as the
        // Queen's Head's.
        palette: [Map3DPalette.slatGold, Map3DPalette.trunk, Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.cityRoofs[2].color],
        encoded: Map3DMeshData.Map3DYehliuMushroomRockAMesh.encoded,
        size: (1.76, 1.74, 1.95))

    static let rockB = Map3DLandmarkRegistration(
        id: "yehliu-mushroom-rock-b", map: "taiwan",
        // OSM node 13890675029 (俏皮公主).
        latitude: 25.2079437, longitude: 121.6919598,
        sink: 0.20,
        // The sandstone, the hard rock and its hollows.
        palette: [Map3DPalette.slatGold, Map3DPalette.arcade, Map3DPalette.cityRoofs[2].color],
        encoded: Map3DMeshData.Map3DYehliuMushroomRockBMesh.encoded,
        size: (1.81, 1.60, 1.65))
}

extension Map3DYehliuQueensHead {
    static var encoded: [String: String] { Map3DMeshData.Map3DYehliuQueensHeadMesh.encoded }
}
