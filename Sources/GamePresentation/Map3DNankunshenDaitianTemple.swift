import Map3DMeshData

/// Nankunshen Daitian Temple (南鯤鯓代天府) in Beimen, Tainan, decision 2536:
/// the gateway of five doors on twelve vermilion columns under four steps of
/// roof and, 90 m behind it across the open forecourt, the halls one after
/// another under swallow-tail ridges between the bell and drum towers, with
/// the long side courts and the rear hall, one model, the author's own. The
/// outlines and place of both © OpenStreetMap contributors, ways 147303082 and
/// 490349473, ODbL 1.0; the plan of its roofs from aerial photographs, its
/// fronts from photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.2 --pack`: the studio's
/// origin is the middle of its footprint already, in the open forecourt.
enum Map3DNankunshenDaitianTemple {
    static let latitude = 23.28600778408263, longitude = 120.14273229710399

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-nankunshen-daitian-temple", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 1.65,
        palette: [
            Map3DPalette.arcade, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm,
            Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.playerRoof, Map3DPalette.redBrick, Map3DPalette.signBracket,
            Map3DPalette.slatGold, Map3DPalette.terracottaTile,
        ],
        glass: [5],
        // The gilding of its brackets and lintels and the painted band under
        // them; its walls and roofs stay dark.
        floodlit: [6, 10],
        source: .packed(Map3DNankunshenDaitianTempleMesh.self),
        size: (268.06, 131.07, 19.05),
        clearsProps: true)
}
