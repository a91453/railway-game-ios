import Map3DMeshData

/// The Lin family's mansion at Wufeng (霧峰林家宮保第園區), Taichung, decision
/// 2390: the five halls of Gongbaodi one behind another round their courts,
/// the Dahuating hall beside them with its opera stage under two roofs, the
/// low timber fence along the street and the lawns behind, from the author's
/// studio's model. Its outlines and place © OpenStreetMap contributors, ODbL
/// 1.0; its roofs and fronts from photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3 --pack`; the studio's
/// origin is the middle of its footprint, its bearing its own.
enum Map3DWufengLinMansion {
    static let latitude = 24.063044966, longitude = 120.701184021

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-wufeng-lin-mansion", map: "taiwan", latitude: latitude, longitude: longitude,
        // The studio's 0 is 3 m over the foot; the street at its western gates
        // is some 1.1 m lower than the ground at its middle.
        sink: 4.58,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.embankment, Map3DPalette.heritageBrick,
            Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.redBrick, Map3DPalette.slatGold,
            Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile, Map3DPalette.timber, Map3DPalette.trunk,
        ],
        // Lit at night (decision 2242): the plastered walls. Its lattices are
        // no windows of glass.
        floodlit: [5],
        source: .packed(Map3DWufengLinMansionMesh.self),
        body: [(-26.11, -41.8), (-49.98, -41.59), (-53.58, 30.41), (18.89, 40.65), (41.89, 41.8), (49.82, 35.58), (52.64, -12.8),
               (53.59, -31.8), (25.69, -39.21)],
        size: (107.17, 83.60, 13.16),
        terraces: terraces,
        clearsProps: true)

    /// The ground under its courts, for the hillside over it to be cut away:
    /// twelve triangles that fill its outline, 3.5 m over its foot, 5 cm
    /// under the paving.
    private static let terraces: [Map3DLandmarkTerrace] = stride(from: 0, to: paving.count, by: 6).map { at in
        Map3DLandmarkTerrace((0..<3).map { (paving[at + $0 * 2], paving[at + $0 * 2 + 1], 3.5) }, open: [0, 1, 2])
    }

    /// Their corners, metres east and north of its middle.
    private static let paving: [Float] = [
        53.59, -31.8, 52.64, -12.8, 52.24, -12.82, 42.22, 35.2, 41.89, 41.8, 18.89, 40.65,
        42.22, 35.2, 18.89, 40.65, 19.22, 34.05, 25.39, -33.21, 53.59, -31.8, 52.24, -12.82,
        52.24, -12.82, 49.82, 35.58, 42.22, 35.2, -26.18, -40.4, -26.11, -41.8, 25.69, -39.21,
        -26.18, -40.4, 25.69, -39.21, 25.39, -33.21, 52.24, -12.82, 42.22, 35.2, 19.22, 34.05,
        25.39, -33.21, 52.24, -12.82, 19.22, 34.05, -49.98, -41.59, -26.18, -40.4, 25.39, -33.21,
        -53.58, 30.41, -49.98, -41.59, 25.39, -33.21, 25.39, -33.21, 19.22, 34.05, -53.58, 30.41,
    ]
}
