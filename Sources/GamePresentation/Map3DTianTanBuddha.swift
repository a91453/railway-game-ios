import Map3DMeshData

/// Decision 938: the Tian Tan Buddha (天壇大佛) at Ngong Ping, Lantau,
/// where the Ngong Ping cable car ends. Decision 2262: the studio's second
/// model: the seated bronze Buddha on his lotus over three round terraces,
/// the six Devas on the lowest of them, and his 268 steps down the hillside
/// to the piazza, facing north-east. Laid to OpenStreetMap's outlines (the
/// terraces way 45659816, the statue way 396857659, the stairs ways
/// 224759250 and 1445426652) and measured against the Lands Department's 3D
/// Visualisation Map.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.60`: the model is
/// already turned to the map and centred on the middle of its box, which is
/// half way down the stairs.
enum Map3DTianTanBuddha {
    static let latitude = 22.2543115, longitude = 113.9053546

    /// The 64 m corners under the Buddha, the monastery and its gate at the
    /// heights of the map's own terrain file. The scene's levelling (decision
    /// 737) lays them up to 3 m off it, the summit lower and the foot of the
    /// hill higher, which would bury a twelfth of the steps. The one beside
    /// the second landing is 0.7 m under the file's 468, for the ground to
    /// lie under the far model's coarser steps too, and the three along the
    /// lane before the monastery are 0.3 m under its surveyed level, 442.6 m,
    /// where the file's 442 to 444 lie across it.
    static let ground = Map3DSurveyedGround(id: "hk-ngong-ping", latitude: latitude, longitude: longitude, corners: [
        (197.7, 199.7, 442.3), (261.7, 199.7, 445), (325.7, 199.7, 456),
        (69.7, 135.7, 441), (133.7, 135.7, 442), (197.7, 135.7, 442.3), (261.7, 135.7, 443), (325.7, 135.7, 457),
        (-122.3, 71.7, 453), (-58.3, 71.7, 452), (5.7, 71.7, 455), (69.7, 71.7, 444), (133.7, 71.7, 441), (197.7, 71.7, 442.3),
        (261.7, 71.7, 443), (325.7, 71.7, 453),
        (-122.3, 7.7, 471), (-58.3, 7.7, 474), (5.7, 7.7, 467.3), (69.7, 7.7, 454),
        (-122.3, -56.3, 477), (-58.3, -56.3, 479), (5.7, -56.3, 473), (69.7, -56.3, 462),
        (-122.3, -120.3, 467), (-58.3, -120.3, 467), (5.7, -120.3, 465), (69.7, -120.3, 460),
    ])

    static let registration = Map3DLandmarkRegistration(
        id: "hk-tiantan-buddha", map: "hongkong",
        latitude: latitude, longitude: longitude,
        // The studio's zero, 447.00 m over the datum, is 2.60 m over the
        // model's foot, and the ground at its middle, half way down the
        // stairs, 21.58 m over that zero.
        sink: 24.18,
        // Its materials' names are the palette's own; it has no glass (the
        // hair and the windows are one colour).
        palette: [
            Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.arcade, Map3DPalette.patinaGreen, Map3DPalette.timber,
            Map3DPalette.platform, Map3DPalette.terrazzo, Map3DPalette.concrete, Map3DPalette.portal, Map3DPalette.heritageBrick,
        ],
        // Decision 2242: his robe, his face and hands (arcade, the buried
        // foot's colour too) and the six Devas; the terraces stay dark.
        floodlit: [0, 2, 4],
        encoded: encoded,
        // The small tower west of the stairs (way 700634968), inside its box.
        keeps: [(-0.05, 37.44)],
        // Along its stairs: the track keeps clear of this.
        body: [(-40.37, -75.74), (89.25, 23.25), (57.48, 64.84), (-72.14, -34.15)],
        size: (123.21, 130.45, 67.12),
        terraces: terraces,
        clearsProps: true)

    /// The lowest round terrace, 32.50 m over the model's foot, for the
    /// summit over its south-western side to be cut away.
    static let terraces: [Map3DLandmarkTerrace] = [
        Map3DLandmarkTerrace([
            (-20.22, -17.37), (-27.17, -13.91), (-35.30, -12.62), (-43.42, -13.91), (-50.75, -17.65), (-56.57, -23.46), (-60.31, -30.80),
            (-61.60, -38.92), (-60.31, -47.05), (-56.57, -54.38), (-50.75, -60.20), (-43.42, -63.94), (-35.30, -65.22), (-27.17, -63.94),
            (-19.84, -60.20), (-14.02, -54.38), (-10.28, -47.05), (-9.00, -38.92), (-10.28, -30.80), (-14.02, -23.46), (-15.09, -22.13),
        ].map { ($0.0, $0.1, 32.50) }),
    ]
}

extension Map3DTianTanBuddha {
    static var encoded: [String: String] { Map3DMeshData.Map3DTianTanBuddhaMesh.encoded }
}
