import Map3DMeshData

/// Decision 2162: Ounaskosken silta, Rovaniemi's double-deck bridge over the
/// Kemijoki: the single electrified track to Kemijärvi on top of a pale
/// steel truss of six spans, the road's two lanes inside it, a path on
/// brackets either side, on five piers of rough stone with ice noses
/// upstream. Modelled by the local studio on OpenStreetMap's outline and
/// lines (way 895030156 and the ways on it, ODbL), the National Land Survey
/// of Finland's 2 m elevation model (CC BY 4.0) and photographs, and written
/// here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 4.0`
/// (``encoded``). A registered landmark (decision 895) the railway runs on
/// (``railDeck``): the game lays the track, the masts and the wires, the
/// model everything under them.
enum Map3DOunaskoskenSilta {
    /// Its track: OpenStreetMap's way 114708519, the rails 15.0 m over the
    /// river, 15 cm over the ballast of the model's upper deck.
    static let railDeck = Map3DLandmarkRailDeck(
        way: 114_708_519, from: (66.495655, 25.733145), to: (66.496357, 25.741713),
        rail: 19.0, foot: riverLevel - sink)

    /// The river's surface, metres over the sea (N2000): the model's 0.
    static let riverLevel: Float = 74.40
    /// How far under the river its piers and abutments reach.
    static let sink: Float = 4.0

    static let registration = Map3DLandmarkRegistration(
        id: "fi-landmark-ounaskosken-silta", map: "rovaniemi",
        // The middle of the river bridge, the studio's origin: 0.30 m east and
        // 0.27 m south of the footprint's middle.
        latitude: 66.496004, longitude: 25.737376,
        // On the river as surveyed, not on the drawn ground, so that its
        // upper deck is where the track is laid.
        baseHeight: riverLevel, sink: sink,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.paved, Map3DPalette.rail,
                  Map3DPalette.shopInterior, Map3DPalette.slateRoofTile, Map3DPalette.steel],
        floodlit: [7],
        encoded: encoded,
        // 16.00 m over the river to the top of the railings, and its feet.
        size: (398.49, 85.53, 20.00),
        railDeck: railDeck)
}

extension Map3DOunaskoskenSilta {
    static var encoded: [String: String] { Map3DMeshData.Map3DOunaskoskenSiltaMesh.encoded }
}
