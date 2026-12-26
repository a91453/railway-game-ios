// Sakurajima Ferry Kagoshima Port Terminal (櫻島渡輪鹿兒島港側航廈), the 1997
// two-storey waterfront terminal with its landside triangular A-frame glass
// entrance hall, twin curved concourses and seaside boarding bridges on the
// Fukuoka map. Modelled by the local studio from photographs and OSM way
// 173461592 (the private assets repository's
// `game-art-previews/docs/art/kagoshima-harbor-civic-landmarks-2026-12/revision-2`;
// lessons in `docs/studio/lessons/kagoshima-harbor-civic-landmarks.md`), turned
// 52.4° clockwise (+x along 142.4°, -y facing the south-west landside plaza)
// and written by `tools/landmarks/glb_to_swift.py --centre --turn -52.4` (``encoded``).

import Map3DMeshData

/// Sakurajima Ferry Terminal (Kagoshima Port side).
enum Map3DKagoshimaSakurajimaFerryTerminal {
    /// slate, tankSteel, tileWhite, dark, portal, redBrick, concrete, copper:
    /// all existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.cityRoofs[1].color,
        Map3DPalette.tankSteel,
        Map3DPalette.tileWhite,
        Map3DPalette.dark,
        Map3DPalette.portal,
        Map3DPalette.redBrick,
        Map3DPalette.concrete,
        Map3DPalette.gymGreen,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kagoshima-sakurajima-ferry-terminal", map: "fukuoka",
        // OSM way 173461592 minimum-bounding-box centre (31.5964958,
        // 130.5627230) plus `--centre` shift (+4.56 m east, +2.87 m north).
        latitude: 31.5965218, longitude: 130.5627711,
        palette: palette,
        glass: [3], floodlit: [2],
        encoded: encoded,
        size: (84.61, 100.36, 14.50))
}

extension Map3DKagoshimaSakurajimaFerryTerminal {
    static var encoded: [String: String] { Map3DMeshData.Map3DKagoshimaSakurajimaFerryTerminalMesh.encoded }
}
