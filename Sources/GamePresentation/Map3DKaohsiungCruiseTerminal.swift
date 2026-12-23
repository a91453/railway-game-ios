import Map3DMeshData

/// Decision 1910: the Kaohsiung Port Cruise Terminal (高雄港旅運中心,
/// 70 m) on the harbour's edge beside the light rail's Cruise Terminal
/// stop: the leaning tower of dark fins, the long wave of its roof with
/// two silver bands, the white arcade towards the city and the glass east
/// end raised over the drives. Modelled by the local studio on
/// OpenStreetMap's outline (ODbL), its shape read from photographs, and
/// written here by `tools/landmarks/glb_to_swift.py --turn 0`
/// (``encoded``). Decision 895: a registered landmark.
enum Map3DKaohsiungCruiseTerminal {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-kaohsiung-cruise-terminal", map: "taiwan",
        latitude: 22.6108641, longitude: 120.2936978,
        // finSteel, slotDark, skinSlate, deepSlate, frameSlate, roofGrey,
        // bandSilver, archWhite, deckStone, copingPale, paneDeep,
        // baseGrey: all existing slots.
        palette: [Map3DPalette.steel, Map3DPalette.tymetroDark, Map3DPalette.roofSlate, Map3DPalette.slateRoofTile,
                  Map3DPalette.tymetroHardware, Map3DPalette.tymetroRoof, Map3DPalette.tankSteel, Map3DPalette.tankWhite,
                  Map3DPalette.concrete, Map3DPalette.concreteWalls[0], Map3DPalette.tymetroDark, Map3DPalette.arcade],
        // The slots between the fins too: the real tower's windows are
        // behind them, and without them it is black at night.
        glass: [1, 10],
        encoded: encoded,
        // The rectangle along the building (259 m by 73 m, its length 26.4
        // degrees south of east): the light rail runs along its north
        // side, 12 m off that rectangle and inside the box east and north.
        body: [(-130.96, 33.28), (101.10, -81.87), (133.72, -16.12), (-98.33, 99.03)],
        // The ground falls 1.1 m to the quay, so it stands on a base; in
        // the drives' own grey, for the map draws no road where the real
        // drive passes under the east end, and the base is the road there.
        plinth: Map3DPalette.road(.service),
        size: (261.58, 111.86, 70))
}

extension Map3DKaohsiungCruiseTerminal {
    static var encoded: [String: String] { Map3DMeshData.Map3DKaohsiungCruiseTerminalMesh.encoded }
}
