import Map3DMeshData

/// Fukuoka Tower (福岡タワー, 234 m) at Momochihama, since decision 1902 the
/// local studio's model in place of the earlier version's: the
/// three-sided shaft of mirror glass with a pale slot up the middle of
/// each southern face, the lift shaft in its dark recess on the north
/// one, three storeys of dark windows under the slanting crown (150.70 m
/// down to 128.16 m), the mast on its platform and the round-roofed
/// entrance hall at its foot. Made on OpenStreetMap's outline (way
/// 772670439, ODbL), its shape and colours read from photographs, and
/// written here by `tools/landmarks/glb_to_swift.py --turn 0 --centre`
/// (``encoded``). Decision 895: a registered landmark.
enum Map3DFukuokaTower {
    static let registration = Map3DLandmarkRegistration(
        id: "fukuoka-tower", map: "fukuoka",
        // The middle of the model's footprint, the entrance hall's with
        // the shaft's: 10.10 m east and 0.06 m north of the shaft's own
        // (33.5933004, 130.3514730).
        latitude: 33.5933009, longitude: 130.3515820,
        // mirrorPane, floorBand, slotPane, blindPane, deckPane,
        // soffitDark, deckLine, groundPane, recessSlate, braceGrey,
        // shaftSilver, trimWhite, crownRoof, mastSteel, slotBlend (the
        // far model's slots: their panes and floor lines in one colour,
        // the near model's nearest to the two's mean) and trussSteel.
        palette: [Map3DPalette.paneSky, Map3DPalette.playerRim, Map3DPalette.cityOfficeWalls[4], Map3DPalette.glazing,
                  Map3DPalette.tymetroDark, Map3DPalette.tymetroDark, Map3DPalette.tankSteel, Map3DPalette.tymetroHardware,
                  Map3DPalette.slateRoofTile, Map3DPalette.cityOfficeWalls[5], Map3DPalette.tymetroSilver, Map3DPalette.tileWhite,
                  Map3DPalette.cityOfficeWalls[4], Map3DPalette.steel, Map3DPalette.tymetroSilver, Map3DPalette.tymetroSteel],
        // FUKUOKA-TOWER-GLASS: its glass banded by its floors rather than
        // its mullions (``Map3DVertex/floorLines``), as its bands of
        // mirror panes; lit at night as the rest.
        bandedGlass: [0, 2, 3, 4, 14],
        encoded: encoded,
        // The shaft (23.2 m by 22.4 m) and the entrance hall south-east
        // of it.
        size: (44.35, 26.04, 234.0))
}

extension Map3DFukuokaTower {
    static var encoded: [String: String] { Map3DMeshData.Map3DFukuokaTowerMesh.encoded }
}
