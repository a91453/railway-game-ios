import Map3DMeshData

/// Decision 2061: Tofukuji in Kyoto, by the JR Nara Line: the Sanmon, the
/// main hall, the monks' hall, the founder's hall in its garden, and the
/// Tsutenkyo, the covered bridge from the main hall over the ravine of the
/// Sengyokukan to the founder's hall, from the studio's model (outlines
/// © OpenStreetMap contributors, ODbL 1.0; heights from the Geospatial
/// Information Authority of Japan's elevation tiles).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 13.00 --centre`. The
/// studio measured from 34.9762, 135.7736 and its heights from 48.84 m over
/// the sea; it is registered at the middle of its footprint, 11.04 m east
/// and 71.66 m north of that.
enum Map3DTofukuji {
    static let latitude = 34.9768437, longitude = 135.7737210

    /// The precinct's 64 m corners, fitted to the elevation tiles: as the
    /// map had them there was no ravine, and the founder's hall stood 5 m
    /// over the ground.
    static let ground = Map3DSurveyedGround(id: "jp-landmark-tofukuji", latitude: latitude, longitude: longitude, corners: [
        (-43.7, 193.5, 48.30), (20.3, 193.5, 52.05), (84.3, 193.5, 51.73),
        (-43.7, 129.5, 47.11), (20.3, 129.5, 55.31), (84.3, 129.5, 56.44),
        (-43.7, 65.5, 44.86), (20.3, 65.5, 48.33), (84.3, 65.5, 53.70),
        (-43.7, 1.5, 49.04), (20.3, 1.5, 49.96), (84.3, 1.5, 50.34),
        (-43.7, -62.5, 48.91), (20.3, -62.5, 49.16), (84.3, -62.5, 50.27),
        (-43.7, -126.5, 48.79), (20.3, -126.5, 48.47), (84.3, -126.5, 54.19),
        (-43.7, -190.5, 48.44), (20.3, -190.5, 49.77), (84.3, -190.5, 54.40),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-tofukuji", map: OverseasMap.kansai.packFolder,
        latitude: latitude, longitude: longitude,
        // The studio's 48.84 m is 13 m over the model's foot; the fitted
        // ground at its middle is that much more or less.
        sink: 13.81,
        // wood, dark, void, cedar, tile, ridge, white, stone, concrete, sheet.
        palette: [Map3DPalette.trunk, Map3DPalette.arcade, Map3DPalette.signBracket, Map3DPalette.timber, Map3DPalette.slateRoofTile,
                  Map3DPalette.rail, Map3DPalette.paved, Map3DPalette.limestoneWarm, Map3DPalette.concrete, Map3DPalette.steel],
        floodlit: [6],
        encoded: encoded,
        // The neighbours whose middles lie between its halls or under its
        // eaves, by their OpenStreetMap ways.
        keeps: [
            (87.0, -10.1),  // 223970372
            (-27.1, -2.6),  // 223970381
            (-13.5, -3.7),  // 223970395
            (-69.6, -48.8),  // 223970398
            (5.0, 2.1),  // 223970453
            (79.5, -21.1),  // 766621625
            (-5.5, 146.1),  // 766621631
            (5.0, 153.6),  // 766621635
            (1.8, 157.9),  // 766621636
            (5.7, 149.7),  // 770974005
            (36.1, 156.2),  // 770974008
            (20.9, 162.3),  // 770974009
            (34.3, 162.9),  // 770974011
            (21.0, 38.9),  // 775457963
            (33.4, 110.3),  // 897964335
        ],
        size: (152.18, 314.02, 38.56),
        terraces: ravine + stream + courts.flatMap { $0 })

    // MARK: The ravine

    /// The ground of the Sengyokukan's ravine between the two streets,
    /// from the elevation tiles: its points, metres east and north of the
    /// middle and over the model's foot, and its triangles.
    private static let bed: [Float] = [
        -69.0, 19.3, 14.3, -78.0, 47.3, 12.7, -77.0, 77.3, 11.3, -71.0, 83.3, 11.5, 46.0, 93.3, 21.0, 56.0, 91.3, 21.5,
        72.0, 84.3, 21.4, 78.0, 23.3, 18.4, 70.2, 34.6, 16.9, 72.8, 36.1, 16.9, 65.4, 43.0, 11.2, 68.0, 44.5, 11.2,
        59.7, 50.3, 5.6, 61.9, 52.4, 5.6, 52.9, 57.2, 3.8, 55.1, 59.4, 3.8, 46.0, 62.4, 3.5, 46.5, 65.4, 3.5,
        37.5, 61.3, 3.2, 36.4, 64.0, 3.2, 28.6, 57.6, 3.0, 27.4, 60.3, 3.0, 19.6, 53.8, 3.4, 18.5, 56.6, 3.4,
        10.4, 50.6, 3.4, 9.4, 53.4, 3.4, 0.8, 48.1, 2.1, 0.3, 51.1, 2.1, -9.3, 48.2, 1.8, -8.8, 51.2, 1.8,
        -18.9, 50.7, 1.6, -17.9, 53.5, 1.6, -27.8, 55.4, 1.3, -26.1, 57.9, 1.3, -36.0, 60.1, 1.0, -34.7, 62.8, 1.0,
        -44.4, 64.1, 0.7, -43.7, 67.1, 0.7, -53.7, 65.7, 0.4, -53.5, 68.7, 0.4, -63.5, 66.9, 0.2, -62.8, 69.8, 0.2,
        -72.9, 69.4, 9.8, -72.2, 72.3, 9.8, 17.0, 44.3, 13.7, -30.0, 39.3, 12.2, -22.0, 73.3, 11.3, 66.0, 35.3, 9.1,
        45.0, 40.3, 14.3, 8.0, 43.3, 6.2, 18.0, 39.3, 14.3, 21.0, 44.3, 13.8, -11.0, 70.3, 11.8, 34.0, 72.3, 4.6,
        8.0, 39.3, 9.1, 17.0, 36.3, 13.9, 47.0, 76.3, 6.2, 63.0, 42.3, 7.2, 71.0, 27.3, 13.3, 61.0, 83.3, 18.6,
        60.0, 72.3, 7.8, 45.0, 87.3, 17.7, -68.0, 78.3, 9.1, -61.0, 44.3, 9.0, 2.0, 61.3, 10.4, 69.0, 35.3, 11.7,
        -4.0, 37.3, 10.1, 11.0, 33.3, 14.1, 70.0, 33.3, 12.6, 73.0, 70.3, 18.2, 41.0, 86.3, 17.3, 63.0, 64.3, 7.3,
        -70.0, 76.3, 6.7, 63.0, 24.3, 13.8, 12.0, 41.3, 8.3, -39.0, 76.3, 8.1, -34.0, 77.3, 10.8, 28.0, 44.3, 10.5,
        25.0, 42.3, 13.9, 25.0, 44.3, 13.9, 37.0, 42.3, 14.2, -73.0, 54.3, 9.8, -71.0, 50.3, 7.7, 62.0, 47.3, 5.4,
        68.0, 30.3, 10.7, -64.0, 37.3, 12.9, -67.0, 46.3, 10.5, 50.0, 86.3, 15.9, 8.0, 76.3, 11.6, 7.0, 76.3, 12.9,
        65.0, 42.3, 8.1, 66.0, 81.3, 18.8, 69.0, 75.3, 14.4, 27.0, 42.3, 11.8, 25.0, 41.3, 13.9, -40.0, 57.3, 4.5,
        -35.0, 48.3, 5.8, 73.0, 76.3, 18.9, 27.0, 52.3, 5.2, -71.0, 72.3, 6.7, -72.0, 47.3, 9.0, 71.0, 77.3, 16.6,
        -32.0, 71.3, 5.6, 64.0, 43.3, 7.1, 14.0, 51.3, 5.6, -10.0, 62.3, 9.3, -72.0, 73.3, 7.6, -72.0, 75.3, 9.1,
        71.0, 35.3, 14.2, 45.0, 56.3, 7.8, -43.0, 47.3, 8.2, -52.0, 59.3, 4.6, -63.0, 50.3, 7.1, -70.0, 53.3, 6.9,
        11.0, 47.3, 6.5, 8.0, 47.3, 3.8, 26.0, 41.3, 12.5, 25.0, 40.3, 14.0, 64.0, 29.3, 13.2, 69.0, 27.3, 11.8,
        70.0, 23.3, 15.2, 72.0, 23.3, 14.1, -35.0, 55.3, 4.2, 6.0, 74.3, 11.2, 11.0, 58.3, 5.0, 13.0, 54.3, 2.5,
        9.0, 64.3, 9.1, 18.0, 62.3, 4.7, 24.0, 73.3, 8.5, 26.0, 75.3, 8.2, 26.0, 67.3, 4.4, -32.0, 51.3, 5.2,
        71.0, 79.3, 19.0, 72.0, 78.3, 17.6, -15.0, 71.3, 10.2, -14.0, 71.3, 11.6,
    ]
    private static let bedTriangles: [Int] = [
        42, 81, 40, 28, 45, 66, 92, 60, 71, 58, 121, 7, 120, 121, 58, 60, 15, 71, 17, 15, 60, 69, 92, 71, 15, 13, 71, 13, 15, 12,
        13, 69, 71, 69, 13, 11, 83, 13, 12, 13, 83, 11, 112, 111, 40, 45, 110, 85, 111, 110, 95, 81, 113, 40, 113, 112, 40, 75, 76, 3,
        105, 64, 52, 0, 67, 66, 83, 48, 57, 48, 83, 12, 30, 45, 28, 92, 91, 60, 47, 90, 57, 9, 58, 7, 9, 69, 11, 15, 14, 12,
        48, 14, 109, 14, 48, 12, 43, 106, 2, 110, 63, 85, 63, 86, 85, 86, 63, 112, 63, 111, 112, 63, 110, 111, 96, 110, 45, 110, 96, 95,
        113, 82, 112, 82, 86, 112, 82, 100, 86, 82, 113, 81, 82, 81, 1, 100, 82, 1, 62, 75, 3, 62, 39, 75, 72, 62, 3, 111, 38, 40,
        135, 105, 52, 126, 123, 64, 52, 123, 89, 64, 123, 52, 20, 22, 98, 80, 48, 109, 118, 48, 73, 118, 84, 47, 118, 47, 57, 48, 118, 57,
        29, 30, 28, 29, 28, 27, 64, 29, 27, 105, 29, 64, 31, 105, 33, 31, 29, 105, 29, 31, 30, 69, 97, 92, 132, 91, 92, 132, 133, 6,
        83, 103, 11, 103, 83, 57, 90, 103, 57, 68, 84, 58, 9, 68, 58, 84, 68, 47, 16, 15, 17, 16, 14, 15, 14, 16, 109, 43, 99, 106,
        99, 72, 106, 99, 42, 40, 99, 43, 42, 72, 107, 106, 107, 72, 3, 30, 131, 45, 131, 96, 45, 62, 41, 39, 38, 41, 40, 41, 38, 39,
        41, 62, 72, 41, 99, 40, 99, 41, 72, 38, 37, 39, 39, 37, 75, 124, 126, 64, 126, 124, 127, 22, 51, 98, 77, 80, 98, 84, 119, 58,
        119, 120, 58, 118, 119, 84, 119, 73, 120, 119, 118, 73, 97, 101, 92, 101, 97, 133, 101, 132, 92, 132, 101, 133, 130, 128, 127, 56, 61, 70,
        56, 17, 60, 10, 90, 11, 103, 10, 11, 10, 103, 90, 68, 65, 47, 65, 90, 47, 90, 65, 11, 19, 16, 17, 32, 131, 30, 32, 31, 33,
        31, 32, 30, 96, 122, 95, 131, 122, 96, 32, 122, 131, 36, 38, 111, 36, 37, 38, 36, 111, 95, 37, 36, 35, 102, 46, 76, 102, 76, 75,
        102, 35, 33, 46, 102, 33, 37, 102, 75, 102, 37, 35, 134, 46, 33, 46, 134, 135, 105, 134, 33, 135, 134, 105, 124, 23, 127, 51, 79, 98,
        79, 77, 98, 4, 88, 70, 123, 88, 89, 88, 123, 126, 88, 126, 127, 128, 88, 127, 91, 59, 60, 59, 56, 60, 108, 68, 9, 108, 9, 11,
        65, 108, 11, 21, 19, 130, 21, 130, 127, 23, 21, 127, 18, 20, 98, 16, 18, 109, 19, 18, 16, 18, 80, 109, 80, 18, 98, 19, 53, 130,
        53, 56, 70, 56, 53, 17, 53, 19, 17, 34, 122, 32, 35, 34, 33, 34, 32, 33, 122, 34, 95, 34, 36, 95, 36, 34, 35, 44, 51, 22,
        104, 44, 22, 23, 125, 22, 125, 104, 22, 125, 23, 124, 56, 87, 61, 59, 87, 56, 87, 4, 61, 8, 65, 68, 108, 8, 68, 8, 108, 65,
        129, 128, 130, 53, 129, 130, 129, 53, 70, 88, 129, 70, 129, 88, 128, 44, 74, 50, 55, 74, 67, 50, 74, 55, 79, 93, 77, 93, 79, 78,
        77, 93, 80, 87, 5, 4, 5, 87, 59, 67, 54, 66, 74, 54, 67, 49, 54, 74, 54, 49, 66, 114, 44, 104, 114, 74, 44, 114, 49, 74,
        94, 116, 78, 116, 93, 78, 116, 94, 117, 80, 116, 117, 114, 115, 49, 125, 24, 104, 24, 114, 104, 24, 115, 114, 26, 115, 27, 115, 26, 49,
        49, 26, 66, 28, 26, 27, 26, 28, 66, 115, 25, 27, 24, 25, 115, 25, 64, 27, 25, 124, 64, 25, 125, 124, 25, 24, 125, 21, 23, 22,
        21, 22, 20, 18, 21, 20, 21, 18, 19,
    ]
    /// Across the stream from bank to bank: the left bank's point, the
    /// right bank's, and the water's height.
    private static let banks: [Float] = [
        70.2, 34.6, 72.8, 36.1, 17.2, 65.4, 43.0, 68.0, 44.5, 11.5, 59.7, 50.3, 61.9, 52.4, 5.9, 52.9, 57.2, 55.1, 59.4, 4.1, 46.0, 62.4, 46.5, 65.4, 3.8,
        37.5, 61.3, 36.4, 64.0, 3.5, 28.6, 57.6, 27.4, 60.3, 3.3, 19.6, 53.8, 18.5, 56.6, 3.7, 10.4, 50.6, 9.4, 53.4, 3.7, 0.8, 48.1, 0.3, 51.1, 2.4,
        -9.3, 48.2, -8.8, 51.2, 2.1, -18.9, 50.7, -17.9, 53.5, 1.9, -27.8, 55.4, -26.1, 57.9, 1.6, -36.0, 60.1, -34.7, 62.8, 1.3, -44.4, 64.1, -43.7, 67.1, 1.0,
        -53.7, 65.7, -53.5, 68.7, 0.7, -63.5, 66.9, -62.8, 69.8, 0.5,
    ]

    private static var ravine: [Map3DLandmarkTerrace] {
        stride(from: 0, to: bedTriangles.count, by: 3).map { at in
            Map3DLandmarkTerrace(bedTriangles[at..<(at + 3)].map { (bed[$0 * 3], bed[$0 * 3 + 1], bed[$0 * 3 + 2]) }, surface: .bank)
        }
    }

    private static var stream: [Map3DLandmarkTerrace] {
        stride(from: 0, to: banks.count - 5, by: 5).flatMap { at -> [Map3DLandmarkTerrace] in
            let a = banks[at..<(at + 5)].map { $0 }, b = banks[(at + 5)..<(at + 10)].map { $0 }
            let left = (a[0], a[1], a[4]), right = (a[2], a[3], a[4]), on = (b[0], b[1], b[4]), across = (b[2], b[3], b[4])
            return [Map3DLandmarkTerrace([left, right, across], surface: .stream), Map3DLandmarkTerrace([left, across, on], surface: .stream)]
        }
    }

    // MARK: The courts

    /// The ground in front of and behind the three halls at the foot of
    /// their stone bases, where the 64 m ground would bury the steps.
    private static let courts: [[Map3DLandmarkTerrace]] = [
        court([(-16.6, -138.2), (22.5, -139.9), (23.0, -128.2), (-16.1, -126.5)], floor: 12.68, joined: 2),  // the south of the Sanmon
        court([(-16.1, -126.5), (23.0, -128.2), (23.5, -116.5), (-15.6, -114.8)], floor: 12.80, joined: 0),  // its north
        court([(-16.7, -74.6), (29.9, -76.6), (30.8, -56.6), (-15.8, -54.6)], floor: 13.05, joined: 2),  // the south of the main hall
        court([(-15.8, -54.6), (30.8, -56.6), (31.6, -36.6), (-14.9, -34.6)], floor: 13.52, joined: 0),  // its north
        court([(10.9, 143.3), (47.6, 135.9), (49.3, 144.5), (12.6, 151.8)], floor: 18.28, joined: 2),  // the south of the founder's hall
        court([(12.6, 151.8), (49.3, 144.5), (51.0, 153.0), (14.3, 160.3)], floor: 18.60, joined: 0),  // its north
    ]

    /// How far a court's edge slopes up to the ground beside it, and how
    /// high, metres.
    private static let edge: (reach: Float, rise: Float) = (3, 1.5)

    /// A court of four corners (counter-clockwise) at `floor` over the
    /// model's foot, and the slopes round it but at its side `joined` (from
    /// that corner to the next), where the hall and the other court are.
    private static func court(_ ring: [(x: Float, y: Float)], floor: Float, joined: Int) -> [Map3DLandmarkTerrace] {
        func out(_ side: Int) -> (x: Float, y: Float) {
            let a = ring[side], b = ring[(side + 1) % 4], length = ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot()
            let reach = side == joined ? 0 : edge.reach
            return ((b.y - a.y) / length * reach, -(b.x - a.x) / length * reach)
        }
        let rim = (0..<4).map { corner -> (x: Float, y: Float, z: Float) in
            let before = out((corner + 3) % 4), after = out(corner)
            return (ring[corner].x + before.x + after.x, ring[corner].y + before.y + after.y, floor + edge.rise)
        }
        let foot = ring.map { (x: $0.x, y: $0.y, z: floor) }
        return [Map3DLandmarkTerrace(foot, surface: .gravel)] + (0..<4).filter { $0 != joined }.map { side in
            let next = (side + 1) % 4
            return Map3DLandmarkTerrace([foot[side], foot[next], rim[next], rim[side]], surface: .gravel)
        }
    }
}

extension Map3DTofukuji {
    static var encoded: [String: String] { Map3DMeshData.Map3DTofukujiMesh.encoded }
}
