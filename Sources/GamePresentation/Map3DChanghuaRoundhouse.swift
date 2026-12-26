import Map3DMeshData

/// The Changhua Roundhouse (彰化扇形車庫, 1922), decision 2252: the whole
/// yard of the national monument, from the studio's model: the 12-stall
/// shed with its smokejacks, both wings, the turntable in its pit, the
/// visitors' observation deck, the guardhouse and the two oil tanks
/// (outlines © OpenStreetMap contributors, ways 220285047, 220285048,
/// 315751658, 307426277 and 307109026 to 307109028, ODbL 1.0; the heights
/// from photographs). It takes the place of decision 1154's shed and of
/// decision 441's turntable, and is registered as every remade landmark is.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 1.60 --centre`: the
/// studio's origin is the middle of the box round way 220285047
/// (24.0858608, 120.5401168); it is registered at the middle of its
/// footprint, ``middle`` of that. Its parked locomotives are
/// ``Map3DRoundhouseStock``'s.
enum Map3DChanghuaRoundhouse {
    /// The middle of its footprint, metres east and north of the studio's
    /// origin.
    static let middle: (x: Float, y: Float) = (-0.21, -10.47)
    /// The studio's 0, the ground it was built on, over its model's foot.
    static let datum: Float = 1.6

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-changhua-roundhouse", map: "taiwan", latitude: 24.0857663, longitude: 120.5401147,
        sink: datum,
        // wallOchre, wallBeige, wallWhite, roofWhite, roofGrey, roofSilver,
        // roofOchre, dadoGreen, frameBlue, windowGlass, bayShadow, steelDark,
        // accentOrange, pitFloor, concrete, ballast, timber, railSteel,
        // bridgeTrim.
        palette: [Map3DPalette.plaza, Map3DPalette.limestoneWarm, Map3DPalette.terrazzo, Map3DPalette.paved, Map3DPalette.steel,
                  Map3DPalette.cityRoof, Map3DPalette.slatGold, Map3DPalette.patinaGreen, Map3DPalette.paneSky,
                  Map3DPalette.slateRoofTile, Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.terracottaTile,
                  Map3DPalette.redBrick, Map3DPalette.concrete, Map3DPalette.ballast, Map3DPalette.trunk, Map3DPalette.rail,
                  Map3DPalette.bridge],
        glass: [9],
        // Decision 2242: the walls, the piers between the stalls and the
        // smokejacks; the roofs, the pit and the oil tanks stay dark.
        floodlit: [0, 1],
        encoded: Map3DMeshData.Map3DChanghuaRoundhouseMesh.encoded,
        // The motive power depot's office, storehouse A1 and three sheds
        // (ways 307329570, 307329571, 307329572, 307329575 and 307329576),
        // 1.2 to 4.5 m from its walls: buildings of their own.
        keeps: [(-27.8, 40.5), (-37.2, 23.8), (-44.1, 10.7), (-47.9, 3.7), (-16, -45.4)],
        // Its yard as it bends round the shed's back and the turntable: the
        // box round it would come nearer the main line at its east.
        body: [(-42.8, -39.5), (7.2, -39.5), (14.8, -37), (21.2, -30.4), (42.9, 19.4), (9.5, 39.6), (-10.4, 34.1), (-21.5, 29.4), (-42.8, 0)],
        size: (85.47, 78.86, 12.76),
        clearsProps: true)
}
