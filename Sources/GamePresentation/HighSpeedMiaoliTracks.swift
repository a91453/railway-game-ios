import GameCore

/// Decision 2290: where the Taiwan High Speed Rail's tracks lie at Miaoli.
/// The real line's published shape has no point for five kilometres round
/// the station and passes it some seven metres east of its tracks, further
/// than a station landmark may be moved (``Map3DStationLandmark/maxShift``):
/// the trains would have run through Miaoli's eastern platform
/// (``Map3DMiaoliHSRStation``). Both builders of the line, the one bought
/// (``RealLineAcquisition``) and the demo's (``HighSpeedDemo``), lay it over
/// the real tracks there instead (OpenStreetMap's ways 593886860, 593886863,
/// 706622453 and 706622454), and back on the shape within 1.2 km.
///
/// The four tracks are 17.1, 10.6 and 5.6 m west and 0.9 m east of the
/// station's middle, the two in the middle through tracks. Each builder lays
/// one of those two along the path it is given and the other beside it: the
/// bought line its first track, the western one; the demo its down track,
/// the eastern one.
enum HighSpeedMiaoliTracks {
    static let metre = Double(WorldCoordinate.unitsPerMetre)
    /// The station's middle, the model's origin.
    static let middle = (latitude: 24.605436, longitude: 120.825565)
    /// The way across the tracks, to the south-east, in the world's axes
    /// (x east, y south); along them, north-east, is square to it.
    static let across = WorldVector(x: 23, y: 48).unit, along = WorldVector(x: 48, y: -23).unit
    /// The through track each builder lays along its path, how far across.
    static let boughtTrack = -10.615 * metre, demoTrack = -5.615 * metre
    /// How far outside its through track each loop is: 1.5 m further than
    /// the through tracks are apart, as the real ones.
    static let loopOffset = 6.5 * metre
    /// How much further than its platforms the demo's loops and level track
    /// run either way: the timetable's stop, the middle of the game's
    /// platforms, is 27 m from the middle of the real ones, and those are
    /// 318 m long.
    static let demoRunOn = 75 * metre
    /// Along the tracks from the middle: on the real tracks to `straight`,
    /// on the shape from `back`; a point each `step`.
    static let straight = 400 * metre, back = 1_200 * metre, step = 25 * metre

    /// `path`, a line running south, with its track `track` across from the
    /// station's middle; as it is if it does not run south past the station.
    static func aligned(_ path: WorldPath, frame: RealWorldFrame, track: Double) -> WorldPath {
        let origin = WorldVector(frame.worldPosition(latitude: middle.latitude, longitude: middle.longitude))
        let near = path.nearest(origin)
        guard near.away < 30 * metre,
              (path.point(at: near.along - 300 * metre) - path.point(at: near.along + 300 * metre)).dot(along) > 590 * metre else { return path }
        // Points close together too: the shape may have none here.
        let more = (-50...50).map { near.along + Double($0) * step }
        return WorldPath((path.distances + more.filter { $0 > 0 && $0 < path.length }).sorted().map { distance in
            let point = path.point(at: distance)
            guard abs(distance - near.along) <= back + 4 * step else { return point }
            let from = point - origin
            let share = min(1, max(0, (back - abs(from.dot(along))) / (back - straight)))
            return point + across * ((track - from.dot(across)) * (share * share * (3 - 2 * share)))
        })
    }
}
