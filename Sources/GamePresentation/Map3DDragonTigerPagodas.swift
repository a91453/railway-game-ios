import Map3DMeshData

/// Decision 927: the Dragon and Tiger Pagodas (龍虎塔) on Lotus Pond,
/// Zuoying, Kaohsiung. Since decision 2198 the local studio's second model,
/// the whole of it over the water: two ten-sided towers of seven storeys
/// on one platform, the coiling dragon before the north one and the tiger
/// before the south, a way through each from its mouth, the zigzag bridge
/// west to the shore and the walk behind the towers, all on square piers.
/// Its plan is OpenStreetMap's (ways 81161400, 81161399 and those round
/// them, ODbL), its heights read from photographs, and it is written here
/// by `tools/landmarks/glb_to_swift.py` (``encoded``; decision 2198 has the
/// command). Its far model has the bridge too, and the same box.
enum Map3DDragonTigerPagodas {
    /// The middle of the whole model, bridge and all: the studio's origin.
    static let latitude = 22.6805354, longitude = 120.2922164

    /// The pond under it, at the height the map draws the rest of the pond.
    /// The map knows water by its 64 m cells, which lie differently in each
    /// game: where one by the shore was land, the bank rose through the
    /// bridge's deck, or under the middle, and the piers hung in the air.
    static let site = Map3DLevelledSite(id: "tw-dragon-tiger-pagodas", latitude: latitude, longitude: longitude,
                                        west: -39.08, east: 39.08, south: -25.12, north: 25.12, height: 8)

    static let registration = Map3DLandmarkRegistration(
        id: "tw-dragon-tiger-pagodas", map: "taiwan",
        latitude: latitude, longitude: longitude,
        // The pond's surface is 1.5 m over the foot of its piers.
        sink: 1.50,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.embankment, Map3DPalette.heritageBrick,
                  Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.plaza, Map3DPalette.signBracket,
                  Map3DPalette.slatGold, Map3DPalette.terracottaTile, Map3DPalette.timber],
        floodlit: [3, 6, 8],
        encoded: encoded,
        // The tips of the spires 31.5 m over the water.
        size: (78.16, 50.23, 33.00))
}

extension Map3DDragonTigerPagodas {
    static var encoded: [String: String] { Map3DMeshData.Map3DDragonTigerPagodasMesh.encoded }
}
