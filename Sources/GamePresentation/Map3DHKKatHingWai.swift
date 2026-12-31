import Map3DMeshData

/// Kat Hing Wai (吉慶圍) in Kam Tin, Hong Kong, decision 2299: the walled
/// village by the Tuen Ma Line's Kam Sheung Road station: the grey brick
/// wall with a flat-topped tower at each corner, the western gate over the
/// moat, the lanes of houses old and new, and the shrine at the end of the
/// middle lane. From the author's studio's model, its outline and place ©
/// OpenStreetMap contributors (way 449876417), ODbL 1.0, its heights and
/// proportions checked against the Lands Department's 3D Visualisation Map.
/// No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2 --centre`: the
/// studio's origin is 22.4396315, 114.0639990; it is registered at the
/// middle of its footprint, 0.82 m west and 0.12 m south of that.
enum Map3DHKKatHingWai {
    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-kat-hing-wai", map: OverseasMap.hongKong.packFolder,
        latitude: 22.4396304595, longitude: 114.0639910948,
        // The studio's 0 is 2 m over the model's foot.
        sink: 2,
        palette: [
            Map3DPalette.ballast, Map3DPalette.rail, Map3DPalette.steel, Map3DPalette.slateRoofTile, Map3DPalette.bridge,
            Map3DPalette.tunnelLining, Map3DPalette.concrete, Map3DPalette.limestoneWarm, Map3DPalette.tankSteel, Map3DPalette.paved,
            Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.slatGold, Map3DPalette.patinaGreen, Map3DPalette.water,
            Map3DPalette.embankment, Map3DPalette.crown, Map3DPalette.playerRim, Map3DPalette.plaza, Map3DPalette.arcade,
        ],
        // The windows of the newer houses; the brick of the gate's passage,
        // the loopholes of the towers and the lattice of the shrine.
        glass: [5],
        floodlit: [11, 17],
        source: .packed(Map3DHKKatHingWaiMesh.self),
        size: (84.83, 88.99, 17.17),
        clearsProps: true)
}
