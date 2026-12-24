import Map3DMeshData

/// Decision 1963: Hanshin Koshien Stadium (阪神甲子園球場, 1924) in
/// Nishinomiya, the first ballpark of the Kansai map: its great silver roof
/// over the infield stands (銀傘), the open stands round the outfield, the
/// scoreboard with its clock, four floodlight towers, the black soil
/// infield, the brick walls under their ivy and the glass front hall. Home
/// plate is in the north, the scoreboard in the south. Modelled by the
/// local studio on OpenStreetMap's outlines (relation 9845926, ODbL), its
/// heights from Hyogo Prefecture's 1 m laser surface model (CC BY 4.0) and
/// photographs, and written here by `tools/landmarks/glb_to_swift.py
/// --turn 0 --raise 0.25 --centre --slope 0,0 --feet-deeper 0.75`
/// (``encoded``). A registered landmark (decision 895).
enum Map3DHanshinKoshienStadium {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-hanshin-koshien-stadium", map: "kansai",
        // The studio's origin, on the outfield, is 34.7213, 135.3616; the
        // footprint's middle 3.16 m east and 7.53 m north of it, in the
        // game's own metres.
        latitude: 34.72136786, longitude: 135.36163465,
        // Its foot is 1 m under the street, and the map's ground under it
        // falls 0.6 m from north to south: the street is set 0.35 m over
        // the ground at the middle, so the field, level as a field is,
        // is clear of the ground at its northern end.
        sink: 0.65,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.concrete, Map3DPalette.redBrick, Map3DPalette.embankment, Map3DPalette.crown, Map3DPalette.arcade,
                  Map3DPalette.patinaGreen, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.paved,
                  Map3DPalette.paneSky, Map3DPalette.slatGold],
        // The front hall and the boxes' windows under the roof.
        glass: [10],
        encoded: encoded,
        // The buildings joined to its west and east walls (OpenStreetMap's
        // ways 707987396 and 707987404).
        keeps: [(east: -115, north: 15), (east: 92.9, north: 45.1)],
        // 44.15 m over the street to the floodlights' top.
        size: (223.36, 225.18, 45.15))
}

extension Map3DHanshinKoshienStadium {
    static var encoded: [String: String] { Map3DMeshData.Map3DHanshinKoshienStadiumMesh.encoded }
}
