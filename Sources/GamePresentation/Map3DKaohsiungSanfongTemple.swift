import Map3DMeshData

/// Sanfong Temple (三鳳宮) in Kaohsiung, decision 2404: the long flight of
/// steps to the gate, the bell and drum towers and the three-tiered halls
/// under yellow tiles, from the author's studio's own model. Its outline
/// © OpenStreetMap contributors, way 215082663, ODbL 1.0; its fronts from
/// photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.81 --pack`; the
/// studio's origin is the middle of its footprint.
enum Map3DKaohsiungSanfongTemple {
    static let latitude = 22.63607702224326, longitude = 120.29408690357566

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-kaohsiung-sanfong-temple", map: "taiwan", latitude: latitude, longitude: longitude,
        // The studio's 0 on the ground at its middle.
        sink: 1.81,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm,
            Map3DPalette.patinaGreen, Map3DPalette.playerRoof, Map3DPalette.signBracket, Map3DPalette.slatGold, Map3DPalette.steel,
            Map3DPalette.terracottaTile, Map3DPalette.terrazzo,
        ],
        // The vermilion columns and gables, lit at night (decision 2242); the
        // long brick walls stay dark.
        floodlit: [10],
        source: .packed(Map3DKaohsiungSanfongTempleMesh.self),
        size: (52.42, 65.0, 28.51),
        clearsProps: true)
}
