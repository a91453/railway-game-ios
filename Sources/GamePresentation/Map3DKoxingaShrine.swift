import Map3DMeshData

/// Koxinga's Shrine in Tainan (延平郡王祠), decision 2411: the whole of its
/// grounds: the street gate standing askew on Kaishan Road, the screen wall,
/// the burner and the stone arch, the front hall, the main hall and the rear
/// hall one behind the other between two long side halls under green tiles,
/// and north of them the garden's bridge and hexagonal pavilion. The pond
/// under the bridge and the museum beside the shrine are the map's own.
/// Modelled by the author's studio on OpenStreetMap's outlines (relation
/// 3643237, ODbL 1.0), the author's own model of the halls and photographs,
/// and written here by `tools/landmarks/glb_to_swift.py --raise 3.2 --pack`,
/// no `--turn` and no `--centre`: the middle of its box is where it stands.
/// No writing is on it.
enum Map3DKoxingaShrine {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-tainan-koxinga-shrine", map: "taiwan",
        latitude: 22.98789748471718, longitude: 120.20787195732143,
        // 0.15 m over its ground, for the park's grass to be under the
        // courtyard's paving, 0.16 m high.
        baseHeight: 15.65, sink: 3.2,
        palette: [
            Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.embankment, Map3DPalette.heritageBrick,
            Map3DPalette.limestoneWarm, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.playerRim, Map3DPalette.redBrick,
            Map3DPalette.slatGold, Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile, Map3DPalette.terrazzo, Map3DPalette.trunk,
        ],
        // Lit at night (decision 2242): the red walls and columns.
        floodlit: [12],
        source: .packed(Map3DKoxingaShrineMesh.self),
        size: (93.16, 77.58, 13.54),
        clearsProps: true)

    /// One level under the whole of it, the middle of the map's heights
    /// there: the map's ground rises a metre and a half across it, and its
    /// grass came over the half of the front courtyard.
    static let ground = Map3DSurveyedGround(
        id: registration.id, latitude: registration.latitude, longitude: registration.longitude, corners: [],
        level: (15.5, [(-21.72, -38.81), (-46.6, -26.7), (-46.37, -22.14), (-44.72, 3.78), (-44.26, 8.34), (-7.93, 34.82), (-3.65, 36.93),
                       (10.52, 38.81), (13.51, 36.81), (39.03, 17.95), (46.6, 10.38), (41.13, -19.1), (13.76, -30.74)]))
}
