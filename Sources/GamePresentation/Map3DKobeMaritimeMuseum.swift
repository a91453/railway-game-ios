import Map3DMeshData

/// Decision 1975: the Kobe Maritime Museum (神戸海洋博物館, 1987) in Meriken
/// Park, 142 m east of Kobe Port Tower (``Map3DKobePortTower``): its three
/// white sails of open steel lattice, the middle one's prow out over the
/// entrance to the south, the green copper roofs and the white colonnade
/// under them, the terrace, and the green three-cornered porch. Modelled by
/// the local studio on OpenStreetMap's outline (way 99456485, ODbL) and
/// photographs, and written here by `tools/landmarks/glb_to_swift.py
/// --turn 0 --raise 0.50 --centre --slope=0,0 --feet-deeper 0.5`
/// (``encoded``). A registered landmark (decision 895).
enum Map3DKobeMaritimeMuseum {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-kobe-maritime-museum", map: "kansai",
        // The studio's origin, the middle of the building's outline, is
        // 34.6829164, 135.1882401; the prow reaches 10.7 m past the porch,
        // so the model's middle is 1.07 m west and 8.71 m south of it, in
        // the game's own metres.
        latitude: 34.68283788, longitude: 135.18822837,
        // Its foot is 1 m under its floor, and its floor 0.25 m over the
        // ground at its middle: the porch's paving, 0.12 m higher, is clear
        // of the park's green, which the map draws 0.21 m over the ground.
        sink: 0.75,
        // Its materials' names are the palette's own; the last two are its
        // upright windows.
        palette: [Map3DPalette.ground, Map3DPalette.railTop, Map3DPalette.terrazzo, Map3DPalette.concrete, Map3DPalette.platform,
                  Map3DPalette.timber, Map3DPalette.arcade, Map3DPalette.signBracket, Map3DPalette.patinaGreen,
                  Map3DPalette.slateRoofTile, Map3DPalette.paneSky],
        glass: [9, 10], floodlit: [0, 1],
        encoded: encoded,
        // 50.8 m over its floor to the middle sail's tip.
        size: (114.93, 96.63, 51.80))
}

extension Map3DKobeMaritimeMuseum {
    static var encoded: [String: String] { Map3DMeshData.Map3DKobeMaritimeMuseumMesh.encoded }
}
