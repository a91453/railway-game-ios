import GameCore

/// Decisions 2290 and 2377: where the Taiwan High Speed Rail's tracks lie at
/// a station whose model is built round them, for the line as bought
/// (``RealLineAcquisition``): its first track is laid straight along the
/// station's platforms, and back on the line's published shape further out.
struct HighSpeedStationTracks: Sendable {
    static let metre = Double(WorldCoordinate.unitsPerMetre)

    /// The station's middle, its model's origin.
    let middle: (latitude: Double, longitude: Double)
    /// The way across the tracks, to the south-east, in the world's axes
    /// (x east, y south); along them, north-east, is square to it.
    let across: WorldVector, along: WorldVector
    /// The through track the line's first track is laid on, how far across
    /// from the middle; its second is beside it, to the south-east.
    let boughtTrack: Double
    /// Its loops, as ``RealBranchLine/realLoops(system:network:name:end:)``
    /// gives them: how far outside its through track each is (positive to
    /// the north-west, the line's right going south); none where they are
    /// any station's.
    let loops: [(Double, Int, Bool)]
    /// Along the tracks from the middle: straight to `straight`, on the
    /// shape from `back`; a point each ``step``.
    let straight: Double, back: Double
    static let step = 25 * metre

    /// Miaoli's (decision 2290). The real line's published shape has no
    /// point for five kilometres round the station and passes it some seven
    /// metres east of its tracks, further than a station landmark may be
    /// moved (``Map3DStationLandmark/maxShift``): the trains would have run
    /// through its eastern platform (``Map3DMiaoliHSRStation``). The line is
    /// laid over the real tracks there instead (OpenStreetMap's ways
    /// 593886860, 593886863, 706622453 and 706622454): 17.1, 10.6 and 5.6 m
    /// west and 0.9 m east of the station's middle, the two in the middle
    /// through tracks, each loop 1.5 m further out than those are apart.
    static let miaoli = HighSpeedStationTracks(
        middle: (24.605436, 120.825565), across: WorldVector(x: 23, y: 48).unit, along: WorldVector(x: 48, y: -23).unit,
        boughtTrack: -10.615 * metre, loops: [(6.5 * metre, 1, false), (-6.5 * metre, 1, true)],
        straight: 400 * metre, back: 1_200 * metre)

    /// Changhua's (decision 2377). The shape passes the station 3 m
    /// south-east of where its platforms leave room, and turns a little
    /// along them, so the trains would have run through the south-eastern
    /// one (``Map3DChanghuaHSRStation``). The loops are 8 m and 5 m out:
    /// each beside its platform's edge. The model's origin is in the hall
    /// beside the tracks.
    static let changhua = HighSpeedStationTracks(
        middle: (23.8743, 120.5747), across: WorldVector(x: 2, y: 3).unit, along: WorldVector(x: 3, y: -2).unit,
        boughtTrack: 39.76 * metre, loops: [(8 * metre, 1, false), (-5 * metre, 1, true)],
        straight: 400 * metre, back: 1_050 * metre)

    /// Chiayi's (decision 2377). The shape has no point for seven kilometres
    /// either side, and laid as a smooth way it passes 2 m further east than
    /// the straight line between them the station's model was built round
    /// (``Map3DChiayiHSRStation``), whose bridge to the hall keeps it where it
    /// is: the trains would have run along its eastern platform's edge. Its
    /// loops are the usual ones.
    static let chiayi = HighSpeedStationTracks(
        middle: (23.459199, 120.323273), across: WorldVector(x: 329.55, y: 15.28).unit, along: WorldVector(x: 15.28, y: -329.55).unit,
        boughtTrack: 52.01 * metre, loops: [], straight: 400 * metre, back: 1_200 * metre)

    static let all = [miaoli, changhua, chiayi]

    /// `path`, a line running south, with its track ``boughtTrack`` across
    /// from the station's middle; as it is if it does not run south past it,
    /// within 30 m of there.
    func aligned(_ path: WorldPath, frame: RealWorldFrame) -> WorldPath {
        let metre = Self.metre
        let origin = WorldVector(frame.worldPosition(latitude: middle.latitude, longitude: middle.longitude))
        let near = path.nearest(origin)
        guard abs((path.point(at: near.along) - origin).dot(across) - boughtTrack) < 30 * metre,
              (path.point(at: near.along - 300 * metre) - path.point(at: near.along + 300 * metre)).dot(along) > 590 * metre else { return path }
        // Points close together too: the shape may have none here.
        let more = (-50...50).map { near.along + Double($0) * Self.step }
        return WorldPath((path.distances + more.filter { $0 > 0 && $0 < path.length }).sorted().map { distance in
            let point = path.point(at: distance)
            guard abs(distance - near.along) <= back + 4 * Self.step else { return point }
            let from = point - origin
            let share = min(1, max(0, (back - abs(from.dot(along))) / (back - straight)))
            return point + across * ((boughtTrack - from.dot(across)) * (share * share * (3 - 2 * share)))
        })
    }
}
