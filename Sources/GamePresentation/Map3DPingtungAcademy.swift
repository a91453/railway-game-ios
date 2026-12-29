import Map3DMeshData

/// Decision 2395: the Pingtung Academy (屏東書院), the city's Confucius temple,
/// whole within its walls: the screen wall and forecourt with its two round
/// gates, the gate hall under its swallowtail ridges, the main and rear halls
/// one behind the other and the two long side halls. Modelled by the author's
/// studio on OpenStreetMap's walls (ODbL), the author's own model of the halls
/// and photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.7 --pack`.
enum Map3DPingtungAcademy {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-pingtung-academy", map: "taiwan",
        latitude: 22.678875120373696, longitude: 120.49281211393136,
        sink: 0.7,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.embankment,
            Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.patinaGreen,
            Map3DPalette.paved, Map3DPalette.playerRim, Map3DPalette.plaza, Map3DPalette.redBrick, Map3DPalette.slatGold,
            Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile, Map3DPalette.terrazzo, Map3DPalette.timber,
            Map3DPalette.trunk,
        ],
        glass: [7], floodlit: [9],
        source: .packed(Map3DPingtungAcademyMesh.self),
        body: [(7.14, -33.97), (24.66, 24.43), (-7.14, 33.97), (-24.66, -24.43)],
        size: (49.32, 67.94, 9.38),
        clearsProps: true)
}
