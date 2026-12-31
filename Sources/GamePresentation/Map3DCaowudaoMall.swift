import Map3DMeshData

/// The shopping centre at the Calligraphy Greenway (草悟道商場) in Taichung,
/// decision 2390: planted walls round its lower floors, the ribbed parking
/// floors, the terraces of green over them, the dark service tower and the
/// round drum on its roof, from the author's studio's model. Its outline and
/// place © OpenStreetMap contributors, way 238733789, ODbL 1.0; its fronts
/// from photographs. No name, sign or mark of any business is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3 --pack`; the studio's
/// origin is the middle of its footprint.
enum Map3DCaowudaoMall {
    static let latitude = 24.1512756, longitude = 120.663867

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-caowudao-mall", map: "taiwan", latitude: latitude, longitude: longitude,
        // The studio's 0 is 3 m over the foot, 0.35 m under the ground at its
        // middle.
        sink: 3.35,
        palette: [
            Map3DPalette.arcade, Map3DPalette.bridge, Map3DPalette.concrete, Map3DPalette.embankment, Map3DPalette.heritageBrick,
            Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.platform, Map3DPalette.rail, Map3DPalette.signBracket,
            Map3DPalette.slatGold, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel,
        ],
        glass: [5],
        // Lit at night (decision 2242): the tower walls, the white piers and the
        // edges of the floors.
        floodlit: [2],
        source: .packed(Map3DCaowudaoMallMesh.self),
        body: [(-9.55, -33.57), (6.95, -33.57), (32.76, -31.23), (32.96, -30.58), (32.96, 33.57), (-32.85, 33.57), (-32.97, 33.07),
               (-32.97, -15.53), (-32.85, -16.4), (-24.64, -30.58), (-23.65, -31.23)],
        size: (65.83, 67.04, 68.50),
        clearsProps: true)
}
