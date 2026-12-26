import Map3DMeshData

/// Decision 2247: the Hong Kong Museum of the War of Resistance and Coastal
/// Defence (香港抗戰及海防博物館) in the Lei Yue Mun Fort of 1887 at Shau
/// Kei Wan: the redoubt in its moat on the hilltop under a white
/// four-peaked tent, the annexe beside it, the gun batteries to the south,
/// and at the foot of the cliff the reception hall and the lift tower, whose
/// high footbridge crosses to the hill. The local studio's model, on
/// OpenStreetMap's outlines (© OpenStreetMap contributors, ODbL 1.0) and the
/// Lands Department's 5 m terrain model, with no lettering or emblem.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 4.0 --centre`. The
/// studio measured from 22.282250, 114.235150 and its heights from 12 m over
/// Hong Kong's datum, the level of the reception hall; it is registered at
/// the middle of its footprint, 22.38 m east and 24.96 m south of that.
enum Map3DHKCoastalDefence {
    static let latitude = 22.2820257, longitude = 114.2353674

    /// The 64 m corners under it, fitted to the Lands Department's terrain:
    /// as the map had it the hilltop was 6 to 14 m too low, so the fort
    /// stood on a tall bare base, and the foot of the cliff 12 m too high,
    /// over the reception hall's roof. Those the sea holds are left.
    static let ground = Map3DSurveyedGround(id: "hk-landmark-coastal-defence-museum", latitude: latitude, longitude: longitude, corners: [
        (-114.4, 124.5, 17.0), (-50.4, 124.5, 59.0),
        (-114.4, 60.5, 9.0), (-50.4, 60.5, 48.0), (13.6, 60.5, 53.9),
        (-50.4, -3.5, 29.0), (13.6, -3.5, 45.3), (77.6, -3.5, 42.6),
        (13.6, -67.5, 44.0), (77.6, -67.5, 46.4), (141.6, -67.5, 33.0),
        (77.6, -131.5, 44.8), (141.6, -131.5, 41.0),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "hk-landmark-coastal-defence-museum", map: "hongkong",
        latitude: latitude, longitude: longitude,
        // The studio's 12 m is 4 m over the model's foot; the fitted ground
        // at its middle, on the hill, is 42.9 m.
        sink: 34.87,
        // Its materials' names are the palette's own.
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.embankment, Map3DPalette.shopInterior, Map3DPalette.concrete,
            Map3DPalette.limestoneWarm, Map3DPalette.platform, Map3DPalette.paved, Map3DPalette.rail, Map3DPalette.bridge,
            Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.patinaGreen, Map3DPalette.signBracket, Map3DPalette.tankSteel,
            Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.paneSky, Map3DPalette.ground, Map3DPalette.roof,
        ],
        // paneSky: the halls' windows.
        glass: [17],
        encoded: encoded,
        // A house east of the fort that is not of it.
        keeps: [(east: 99.8, north: -34.3)],
        size: (186.36, 185.79, 61.57),
        terraces: valley)

    /// The valley under the footbridge, from the reception hall's floor in
    /// the west to the foot of the cliff the bridge lands on. The hill falls
    /// 35 m within 25 m there, which corners 64 m apart cannot follow, so
    /// the ground is cut down to the terrain model: its heights over the
    /// model's foot every 6 m, from the south-western corner, row by row
    /// north. Round its edge and beside the streets they are over the ground,
    /// where nothing is cut.
    private static let valleyCorner = (x: Float(-112), y: Float(24)), valleyStep: Float = 6, valleyColumns = 16
    private static let valleyHeights: [Float] = [
        8.1, 8.9, 9.8, 10.6, 11.5, 12.3, 14, 17.7, 21.4, 25, 28.7, 30.8, 32.3, 33.8, 35.4, 36.9,
        7.1, 7.9, 8.8, 5.5, 10.4, 12.2, 15.8, 17.5, 20, 21.6, 23.2, 25.9, 29.4, 33.5, 37.1, 38.7,
        6, 6.9, 3.9, 8.5, 10.3, 14, 15.8, 17, 19.8, 22.2, 25.8, 29.4, 32.6, 36.5, 38.9, 39.8,
        5, 2.8, 4.5, 7, 9.8, 13.4, 15.2, 17.5, 20.5, 23.8, 28.5, 32, 35.2, 39.2, 40.1, 40.6,
        4, 4.2, 4.1, 4.4, 5.8, 9.2, 15.2, 20, 23, 26.9, 31.7, 34.2, 37.5, 5.2, 40.9, 41.4,
        2.9, 4.1, 4.1, 4.2, 4.2, 6.4, 13.9, 20.2, 22, 23.2, 23.2, 21.6, 25.2, 5.2, 5.2, 42.2,
        2.8, 4, 4, 4, 4, 4.6, 10.4, 15.1, 14, 11.5, 8.6, 6.9, 5.2, 5.2, 6, 43.1,
        3.6, 4, 4, 4, 4, 4, 4.9, 4.9, 5.8, 5.2, 5, 4.8, 5.2, 5.2, 6, 44.1,
        4.4, 3.9, 4, 4, 4.2, 4.5, 4.9, 4.9, 5, 5.5, 7.1, 8.8, 5.2, 5.2, 44.5, 45.1,
        5.1, 4.7, 5.9, 4.4, 4.5, 4.9, 4.9, 4.9, 4.9, 15, 23.9, 30.9, 28, 18.9, 45.6, 46.1,
        5.9, 6.4, 9.2, 4.9, 4.9, 4.9, 4.9, 4.9, 4.9, 32.1, 42.4, 44.9, 43.9, 46.1, 41.2, 47.2,
        6.6, 9.1, 13.2, 4.9, 4.9, 4.9, 4.9, 4.9, 4.9, 40.6, 44.5, 46, 46.5, 47.1, 47.6, 48.2,
        7.4, 10.5, 14.7, 18.2, 4.9, 4.9, 11.7, 33.7, 37.7, 41.6, 45.5, 47, 47.6, 47.5, 47.8, 49.2,
        8.1, 11.8, 15.4, 19.1, 22.9, 26.9, 30.8, 34.7, 38.7, 42.6, 46.6, 48, 48.6, 49.1, 49.7, 44.3,
    ]

    private static let valley: [Map3DLandmarkTerrace] = {
        let rows = valleyHeights.count / valleyColumns
        func at(_ column: Int, _ row: Int) -> (x: Float, y: Float, z: Float) {
            (valleyCorner.x + Float(column) * valleyStep, valleyCorner.y + Float(row) * valleyStep, valleyHeights[row * valleyColumns + column])
        }
        return (0..<(rows - 1)).flatMap { row in
            (0..<(valleyColumns - 1)).flatMap { column -> [Map3DLandmarkTerrace] in
                let low = at(column, row), high = at(column + 1, row + 1)
                return [Map3DLandmarkTerrace([low, at(column + 1, row), high], surface: .lawn),
                        Map3DLandmarkTerrace([low, high, at(column, row + 1)], surface: .lawn)]
            }
        }
    }()
}

extension Map3DHKCoastalDefence {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKCoastalDefenceMesh.encoded }
}
