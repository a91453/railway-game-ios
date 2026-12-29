import Map3DMeshData

/// The Lover's Bridge (情人橋) of Tamsui's Fisherman's Wharf, decision 2321:
/// the white leaning tower and its fourteen cables, the walkway arched over
/// the harbour's mouth, the stairs and the planter at its northern end and,
/// at its southern one, the flight down to the roof of the boardwalk's shops,
/// from the author's studio's model. For walkers only: no road crosses it.
/// Its outline and place © OpenStreetMap contributors, ways 1138561369 and
/// 75606910, ODbL 1.0; its tower and cables from photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3 --centre`: the studio's
/// origin is 25.1831000, 121.4108000, its 0 the harbour's water; it is
/// registered at the middle of its footprint, 3.36 m east and 3.85 m north of
/// that, so it stands where it was surveyed.
enum Map3DTamsuiLoversBridge {
    /// The ground under the whole bridge, a metre or so round it, level with
    /// the harbour's water: the map's coarse ground climbs up to 4 m within
    /// 64 m of the shore, wherever the game's grid falls so, and lay over the
    /// northern stairs' lower half and the planter. Both ends at once: with the
    /// northern one alone the ground rose 0.7 m at the southern stairs, which
    /// come down to the roof of the boardwalk's shops.
    static let ground = Map3DSurveyedGround(id: "tw-landmark-tamsui-lovers-bridge", latitude: 25.1831345851, longitude: 121.4108333526, corners: [],
                                            level: (height: 0, outline: [(-30.4, -88.5), (-6.7, -92.5), (23.3, 87.9), (-0.3, 91.9)]))

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-tamsui-lovers-bridge", map: "taiwan", latitude: 25.1831345851, longitude: 121.4108333526,
        // Its piers' feet 3 m under the harbour's water.
        sink: 3,
        palette: [
            Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.tankSteel, Map3DPalette.bridge, Map3DPalette.steel, Map3DPalette.plaza,
            Map3DPalette.limestoneWarm, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.patinaGreen,
        ],
        // Lit at night (decision 2242): the tower, the cables and the white
        // edges of the walkway, dark itself.
        floodlit: [0],
        source: .packed(Map3DTamsuiLoversBridgeMesh.self),
        // The boardwalk's shops, whose roof its southern stairs come down to.
        keeps: [(-19.36, -96.85)],
        size: (42.70, 180.89, 52.00),
        clearsProps: true)
}
