import Map3DMeshData

/// The Tianhou Temple of Lukang in Changhua (鹿港天后宮), decision 2420: the
/// gateway on the street, its forecourt, the front hall, the main hall and the
/// rear hall one behind the other, the side halls between them, and the
/// incense pool in the rear court. Another temple than Taipei's in Ximen
/// (``Map3DTianhouTemple``). Modelled by the author's studio on
/// OpenStreetMap's outlines (© OpenStreetMap contributors, ODbL 1.0), the
/// author's own model of the halls and photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --raise 0.65 --pack`, no `--turn` and no
/// `--centre`. No writing is on it.
enum Map3DLukangTianhouTemple {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-lukang-tianhou-temple", map: "taiwan", latitude: 24.0593343505547, longitude: 120.43138976538286,
        // A hand over its flat ground, 3.0 m over the sea.
        baseHeight: 3.1, sink: 0.65,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm,
            Map3DPalette.patinaGreen, Map3DPalette.rail, Map3DPalette.redBrick, Map3DPalette.slatGold, Map3DPalette.slateRoofTile,
            Map3DPalette.steel, Map3DPalette.terracottaTile, Map3DPalette.timber, Map3DPalette.trunk, Map3DPalette.water,
        ],
        // Lit at night (decision 2242): the red columns of the courts and the
        // pale ridges of the roofs.
        floodlit: [3, 4],
        source: .packed(Map3DLukangTianhouTempleMesh.self),
        // The houses 6 m north-west and west of it.
        keeps: [(-22.4, 35.9), (-36.2, -1.1)],
        size: (83.44, 49.26, 14),
        terraces: courts,
        clearsProps: true)

    /// The stone paving of its two open courts, which the model leaves to the
    /// ground, just under the halls' plinths.
    private static let courts: [Map3DLandmarkTerrace] = [
        [(-5.81, 9), (-9.69, 0.87), (1.44, -4.42), (5.3, 3.71)],
        [(28.72, -17.94), (33.11, -8.76), (21.99, -3.47), (17.62, -12.65)],
    ].map { ring in .init(ring.map { ($0.0, $0.1, 0.63) }, open: Set(ring.indices), surface: .stone) }
}
