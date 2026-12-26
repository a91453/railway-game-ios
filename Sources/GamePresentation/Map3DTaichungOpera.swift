import Map3DMeshData

/// The National Taichung Theater (臺中國家歌劇院, decision 928), since decision
/// 1948 the local studio's round 3: walls of raw concrete cut by curved
/// openings, their glass and its bars two metres behind them, 22 breathing
/// holes, the garden on the roof round its two stage towers, and the plaza
/// to the south-east with its round fountain. Its plan is OpenStreetMap's
/// (the building's way 222636759, its long side bearing 32°, and the
/// fountain's way 889455387, ODbL), its heights read from photographs, and
/// it is written here by `tools/landmarks/glb_to_swift.py --turn 0
/// --raise 0.25 --centre --slope=0.0097,0.0085 --feet-deeper 1`
/// (``encoded``).
enum Map3DTaichungOpera {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-taichung-opera", map: "taiwan",
        // The studio's origin is 24.1629319, 120.6405109, by the building's
        // middle; the footprint's with the plaza 21.66 m east and 9.23 m
        // south of it.
        latitude: 24.16284899, longitude: 120.64072416,
        // The map's ground falls 2.3 m from its northern corner to its
        // western one: the model leans with it, 1 cm a metre (its upright
        // parts upright), its ground floor 0.1 m over the ground at the
        // middle, and the foot of its walls 1 m deeper.
        sink: 2.17,
        // wall, panel, glass, band, mullion, shade, foyer_lit, deck, lawn,
        // shrub, path, plaza, slate (the plaza's guiding strips) and water:
        // all existing slots.
        palette: [Map3DPalette.paved, Map3DPalette.tankSteel, Map3DPalette.paneSky, Map3DPalette.tunnelLining,
                  Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.tunnelLamp, Map3DPalette.cityRoof,
                  Map3DPalette.crown, Map3DPalette.embankment, Map3DPalette.terrazzo, Map3DPalette.platform,
                  Map3DPalette.officeWalls[2], Map3DPalette.water],
        glass: [2], floodlit: [0], glowing: [6],
        encoded: encoded,
        // The turned building and its plaza; the stage tower 36.5 m
        // over its ground floor.
        size: (167.69, 158.77, 39.20))
}

extension Map3DTaichungOpera {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaichungOperaMesh.encoded }
}
