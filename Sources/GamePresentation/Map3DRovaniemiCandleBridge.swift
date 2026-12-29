import Map3DMeshData

/// The Lumberjack's Candle Bridge (Jätkänkynttilä), Rovaniemi's cable-stayed
/// road bridge over the Kemijoki, decision 2317 in the place of decision
/// 907's: the two round columns, one higher than the other, on the
/// south-eastern (Ounasvaara) side with the lamps sunk under their caps,
/// eight pairs of white stays toward the town and eight back to the
/// abutment, the green-ribbed girder and four piers with their icebreaking
/// noses, from the author's studio's model. Its outline, its place and its
/// pylon's © OpenStreetMap contributors, ways 788810046 and 1486916369, ODbL
/// 1.0; its banks checked against the National Land Survey of Finland's 3D
/// buildings, CC BY 4.0; its stays from photographs.
///
/// Converted with `glb_to_swift.py --turn 155.5 --raise 2`: turned as
/// OpenStreetMap's outline. Its foundations go 2 m under the river, which is
/// 9.5 m under its road; the road is set level with the banks' roads
/// (BRIDGE-LANDMARK-DECK).
enum Map3DRovaniemiCandleBridge {
    static let registration = Map3DLandmarkRegistration(
        id: "rovaniemi-candle-bridge", map: "rovaniemi",
        // The middle of OpenStreetMap's outline.
        latitude: 66.5029052, longitude: 25.7422479,
        deck: 11.5,
        palette: [
            Map3DPalette.concrete, Map3DPalette.paved, Map3DPalette.ground, Map3DPalette.tankSteel, Map3DPalette.steel, Map3DPalette.bridge,
            Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.slatGold, Map3DPalette.playerRoof, Map3DPalette.patinaGreen,
            // The road and nothing else.
            Map3DPalette.arcade,
        ],
        // Lit at night (decision 2242): the columns, and the lamps in them.
        floodlit: [1], glowing: [9],
        source: .packed(Map3DRovaniemiCandleBridgeMesh.self),
        // 320 m by 25.5 m turned 155.5°, the higher column 56.5 m over the river.
        size: (301.76, 155.90, 58.50))
}
