import Map3DMeshData

/// Decision 1926: the Southern Branch of the National Palace Museum
/// (故宮南院, 29.3 m) by its lake in Taibao, Chiayi: the dark, closed wing
/// of brushed panels and the light one of 34 white ribs over glass, each
/// rising where the other falls, round a lawn. Modelled by the local
/// studio on OpenStreetMap's outline (relation 20372537, ODbL), and
/// written here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25
/// --centre --slope 0,0 --feet-deeper 2` (``encoded``). Decision 895: a
/// registered landmark.
enum Map3DNPMSouthernBranch {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-npm-southern-branch", map: "taiwan",
        // The studio's origin is 23.4736385, 120.2923022; the footprint's
        // middle 2.97 m east and 22.65 m north of it.
        latitude: 23.4738433, longitude: 120.2923313,
        // The map's ground is highest at its middle and falls 1.9 m to the
        // north-west: its floor is on that ground and its own walls go
        // 2.25 m down. No `plinth`: that is a base over the hull of the
        // two curved wings, on the drives and the houses beside them.
        sink: 2.25,
        // tymetroDark, tymetroHardware, tankWhite, tymetroRoof, paneSky,
        // concrete, park: all existing slots.
        palette: [Map3DPalette.tymetroDark, Map3DPalette.tymetroHardware, Map3DPalette.tankWhite, Map3DPalette.tymetroRoof,
                  Map3DPalette.paneSky, Map3DPalette.concrete, Map3DPalette.park],
        glass: [4],
        encoded: encoded,
        // 29.3 m over its floor.
        size: (157.70, 247.22, 31.55))
}

extension Map3DNPMSouthernBranch {
    static var encoded: [String: String] { Map3DMeshData.Map3DNPMSouthernBranchMesh.encoded }
}
