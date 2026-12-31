import Map3DMeshData

/// Donglong Temple (東隆宮) in Donggang, Pingtung, decision 2497: the golden
/// gateway of three roofs on the street, the open forecourt and, 80 m behind
/// it, the halls one after another under swallow-tail ridges between the
/// bell and drum towers, one model, the author's own. The outline and place
/// of its halls © OpenStreetMap contributors, way 332142548, ODbL 1.0; its
/// fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.2 --pack`: the studio's
/// origin is the middle of its footprint already, in the open forecourt.
enum Map3DDonggangDonglongTemple {
    static let latitude = 22.463160102848384, longitude = 120.44826483300618

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-donggang-donglong-temple", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 1.35,
        palette: [
            Map3DPalette.arcade, Map3DPalette.canopy, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.heritageBrick,
            Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.playerRoof, Map3DPalette.redBrick,
            Map3DPalette.signBracket, Map3DPalette.slatGold, Map3DPalette.terracottaTile,
        ],
        glass: [6],
        source: .packed(Map3DDonggangDonglongTempleMesh.self),
        size: (166.39, 75.68, 30.63),
        clearsProps: true)
}
