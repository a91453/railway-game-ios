import Map3DMeshData

/// The Suirokaku at Nanzen-ji in Kyoto (南禅寺水路閣), decision 2394: the brick
/// aqueduct of 1888 that carries the Lake Biwa Canal's branch over the
/// temple's grounds, 93.2 m long on fourteen arches, its channel open and
/// full of water, from the author's studio's model. Its line and place
/// © OpenStreetMap contributors, ODbL 1.0; its measures from the Agency for
/// Cultural Affairs' and the City of Kyoto's records; its fronts from
/// photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3`, no `--centre`: the
/// studio measured from 35.0112, 135.7941 and set the model on the middle
/// of its footprint, 67 m south of that.
enum Map3DNanzenjiAqueduct {
    static let latitude = 35.0105965, longitude = 135.7940772

    /// The 64 m corners round it, near the Geospatial Information Authority
    /// of Japan's elevation tiles: the map's ground stood 4 to 11 m over
    /// the paths under its arches. The two corners of each side lie in one
    /// plane with their neighbours', so the ground slopes evenly under the
    /// piers and climbs to the hill at its eastern end.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-nanzenji-aqueduct", latitude: latitude, longitude: longitude,
                                            corners: corners, land: land)

    private static let corners: [(east: Float, north: Float, height: Float)] = [
        (-108.4, 19.5, 65.00), (-44.4, 19.5, 67.20), (19.6, 19.5, 68.00), (83.6, 19.5, 79.50),
        (-108.4, -44.5, 70.70), (-44.4, -44.5, 72.90), (19.6, -44.5, 73.70), (83.6, -44.5, 85.20),
    ]

    /// The middles of the cells round those corners, land though the map's
    /// coarse water has any of them.
    private static let land: [(east: Float, north: Float)] = corners.flatMap { corner in
        [(-32, -32), (-32, 32), (32, -32), (32, 32)].map { (corner.east + $0.0, corner.north + $0.1) }
    }

    private static let baseHeight: Float = 70.4, sink: Float = 3

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-nanzenji-aqueduct", map: OverseasMap.kansai.packFolder, latitude: latitude, longitude: longitude,
        // The paths under it 70.4 m over the sea.
        baseHeight: baseHeight, sink: sink,
        palette: [
            Map3DPalette.heritageBrick, Map3DPalette.redBrick, Map3DPalette.terracottaTile, Map3DPalette.concrete,
            Map3DPalette.portal, Map3DPalette.water, Map3DPalette.tunnelWall, Map3DPalette.slateRoofTile,
        ],
        // Lit at night (decision 2242): the brick of its fronts and piers.
        // The small blind arches under its cornice and the arches' stone
        // are left dark, or the front is one flat light.
        floodlit: [0],
        source: .packed(Map3DNanzenjiAqueductMesh.self),
        body: [(-46.51, -3.54), (-46.64, 0.52), (46.51, 3.54), (46.64, -0.52)],
        size: (93.28, 7.08, 13.05),
        terraces: ground(under: canal),
        clearsProps: true)

    /// The ground over the canal that the real map has here, in the pieces
    /// between the 64 m corners: it runs on top of the aqueduct, not under
    /// its arches. The brook that does run under them, between 15 and 19 m
    /// east, is left.
    private static let canal: [(west: Float, east: Float)] = [(-48, -44.4), (-44.4, 15.4), (18.8, 19.6), (19.6, 48)]

    /// Those pieces, 10 m wide along the aqueduct's line (1.86 degrees north
    /// of east), 5 cm under the ground they lie in.
    private static func ground(under pieces: [(west: Float, east: Float)]) -> [Map3DLandmarkTerrace] {
        func corner(_ x: Float, _ side: Float) -> (x: Float, y: Float, z: Float) {
            let y = x * 0.03247 + side
            // The surveyed heights of the northern corners, and the slope
            // up to the southern ones.
            let (west, east): ((x: Float, z: Float), (x: Float, z: Float)) = switch x {
            case ..<(-44.4): ((-108.4, 65), (-44.4, 67.2))
            case ..<19.6: ((-44.4, 67.2), (19.6, 68))
            default: ((19.6, 68), (83.6, 79.5))
            }
            let north = west.z + (east.z - west.z) * (x - west.x) / (east.x - west.x)
            return (x, y, north + (19.5 - y) * 5.7 / 64 - (baseHeight - sink) - 0.05)
        }
        return pieces.map { Map3DLandmarkTerrace([corner($0.west, -5), corner($0.east, -5), corner($0.east, 5), corner($0.west, 5)], open: [0, 1, 2, 3], surface: .gravel) }
    }
}
