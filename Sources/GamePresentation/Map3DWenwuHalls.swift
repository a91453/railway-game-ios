// Decision 928 (continued): the three halls of Sun Moon Lake's Wenwu Temple
// (文武廟) standing in a row up the hillside: front hall (`tw-wenwu-front-hall`),
// middle hall / Wusheng Hall (`tw-wenwu-main-hall`, replacing the legacy
// `Map3DSunMoonLandmark` `wenwu-temple`), and rear hall (`tw-wenwu-rear-hall`).
// Modelled by the local studio (the private assets repository: front/rear
// `tw-landmark-wenwu-halls-2026-11/revision-3` #312, lessons
// `docs/studio/lessons/tw-wenwu-halls.md`; middle hall
// `tw-landmark-wenwu-main-hall-2026-12/revision-2` #884, lessons
// `docs/studio/lessons/tw-landmark-wenwu-main-hall.md`), already turned as the
// temple stands (-57.2°), and written here by
// `tools/landmarks/glb_to_swift.py --raise 2` (``encoded``): each hall's stone
// base reaches 2 m below its floor down the hillside, so each is sunk that far
// and its floor stands on the ground at its middle.

import Map3DMeshData

/// The front hall (the gate hall toward the lake), from photographs.
enum Map3DWenwuFrontHall {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-wenwu-front-hall", map: "taiwan",
        // OpenStreetMap's outline's middle (way 799608744).
        latitude: 23.8698184, longitude: 120.9274299,
        sink: 2,
        palette: Map3DWenwuRearHall.palette,
        floodlit: [1, 4, 5, 6],
        encoded: encoded,
        size: (37.72, 48.40, 20.20))
}

/// The middle hall (Wusheng Hall, 武聖殿), from photographs (`revision-2`, #884).
enum Map3DWenwuMainHall {
    /// stone, timber, templeRoof, templeWall, gold, terrazzo, bracketBand, dragonRamp.
    static let palette: [UInt32] = Map3DWenwuRearHall.palette + [Map3DPalette.slateRoofTile]

    static let registration = Map3DLandmarkRegistration(
        id: "tw-wenwu-main-hall", map: "taiwan",
        // OpenStreetMap's outline's middle (way 799608745).
        latitude: 23.869939, longitude: 120.927681,
        sink: 2,
        palette: palette,
        floodlit: [1, 4, 5, 6],
        encoded: encoded,
        size: (32.32, 35.28, 23.00))
}

/// The rear hall (Dacheng Hall, up the hill). The studio had no photograph
/// of it: its shape follows the front hall's and OpenStreetMap's outline
/// (not verified).
enum Map3DWenwuRearHall {
    /// stone, timber, templeRoof, templeWall, gold, terrazzo, bracketBand.
    static let palette: [UInt32] = [Map3DPalette.stone, Map3DPalette.timber, Map3DPalette.templeRoof, Map3DPalette.templeWall,
                                    Map3DPalette.gold, Map3DPalette.terrazzo, Map3DPalette.bracketGreen]

    static let registration = Map3DLandmarkRegistration(
        id: "tw-wenwu-rear-hall", map: "taiwan",
        // OpenStreetMap's outline's middle (way 799608746).
        latitude: 23.8700890, longitude: 120.9278931,
        sink: 2,
        palette: palette,
        floodlit: [1, 4, 5, 6],
        encoded: encoded,
        size: (39.85, 49.90, 18.55))
}

extension Map3DPalette {
    /// Decision 928: the dark green of a temple's painted bracket band
    /// under its eaves: the green the N700S already wrote for itself, now
    /// the palette's.
    static let bracketGreen = Map3DColor.rgb(0x1D4A44)
}

extension Map3DWenwuFrontHall {
    static var encoded: [String: String] { Map3DMeshData.Map3DWenwuFrontHallMesh.encoded }
}

extension Map3DWenwuMainHall {
    static var encoded: [String: String] { Map3DMeshData.Map3DWenwuMainHallMesh.encoded }
}

extension Map3DWenwuRearHall {
    static var encoded: [String: String] { Map3DMeshData.Map3DWenwuRearHallMesh.encoded }
}
