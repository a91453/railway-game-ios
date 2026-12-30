import GameCore

/// Decision 686: the track a hand-driven run (``ManualDrive``) goes along,
/// read from the world once when the run is taken over: from behind the
/// train's tail, under its body, and on the way it is to go to its next
/// stop and a little past it. The 3D map lays the followed train on it
/// where the player has driven it; the world's train is not touched.
///
/// Decision 2451: the track and everything read of it are GameCore's
/// ``DrivenRunTrack``, which the C interface reads too; this adds only how
/// trains are drawn on it.
public struct ManualDriveTrack: Sendable {
    let way: DrivenRunTrack
    let trail: TrainMotion.Trail

    /// The track of `train` in `world`, which has `remaining` world units
    /// of its run left to its stopping point; `nil` for a train not on the
    /// track.
    public init?(train: Train, in world: GameWorld, remaining: Int64) {
        guard let way = DrivenRunTrack(train: train, in: world, remaining: remaining, behind: TrainTrackReach.behind(for: train)) else { return nil }
        self.init(way)
    }

    init(_ way: DrivenRunTrack) {
        self.way = way
        trail = TrainMotion.Trail(way.coordinates.map(TrainMotion.Point.init))
    }

    public var train: TrainID { way.train }
    /// Metres from the take-over to the stopping point.
    public var stopMetres: Double { way.stopMetres }
    /// Bridges, tunnels, track on the ground and turnouts along the run, in
    /// metres from the take-over (decisions 1180 and 1243).
    public var bridgeSpans: [ClosedRange<Double>] { way.bridgeSpans }
    public var tunnelSpans: [ClosedRange<Double>] { way.tunnelSpans }
    public var surfaceSpans: [ClosedRange<Double>] { way.surfaceSpans }
    public var turnoutMetres: [Double] { way.turnoutMetres }

    /// ``DrivenRunTrack/isOnBridge(at:)``.
    public func isOnBridge(at metres: Double) -> Bool { way.isOnBridge(at: metres) }

    /// ``DrivenRunTrack/isInTunnel(at:)``.
    public func isInTunnel(at metres: Double) -> Bool { way.isInTunnel(at: metres) }

    /// ``DrivenRunTrack/isOnSurface(at:)``.
    public func isOnSurface(at metres: Double) -> Bool { way.isOnSurface(at: metres) }

    /// ``DrivenRunTrack/crossedTurnout(from:to:)``.
    public func crossedTurnout(from previousMetres: Double, to currentMetres: Double) -> Bool {
        way.crossedTurnout(from: previousMetres, to: currentMetres)
    }

    /// ``DrivenRunTrack/clearEnd(in:)``.
    func clearEnd(in world: GameWorld) -> Double? { way.clearEnd(in: world) }

    /// ``DrivenRunTrack/along(metres:)``.
    func along(metres: Double) -> Double { way.along(metres: metres) }

    /// ``DrivenRunTrack/coordinate(at:)``.
    func coordinate(at distance: Double) -> WorldCoordinate { way.coordinate(at: distance) }

    /// `run` (the world's train as it glides) laid `metres` into the hand
    /// driven run instead: standing there, its body back along the track.
    func run(replacing run: TrainMotion.Run, metres: Double) -> TrainMotion.Run {
        let head = along(metres: metres)
        let tail = max(0, head - run.length - Double(TrainTrackReach.behind))
        let behind = TrainMotion.Trail(trail.points(from: tail, to: head).reversed())
        var heading = run.heading
        if let direction = trail.direction(at: head) { heading = direction }
        return TrainMotion.Run(
            train: run.train, look: run.look, isHighSpeed: run.isHighSpeed, livery: run.livery, trail: behind, lag: 0,
            length: run.length, carPitch: run.carPitch, heading: heading,
            aheadTrail: TrainMotion.Trail(trail.points(from: head, to: head + Double(TrainTrackReach.ahead))),
            bodyEnd: behind.length, freightLoad: run.freightLoad
        )
    }

    /// The track's points, with their heights, under and round a train
    /// `length` world units long whose head is `metres` into the run: its
    /// two ends and its head, and every point of the track between
    /// (``DrivenRunTrack/body(from:to:head:)``).
    func body(metres: Double, length: Double) -> [WorldCoordinate] {
        let head = along(metres: metres)
        return way.body(from: max(0, head - length - Double(TrainTrackReach.behind)),
                        to: min(trail.length, head + Double(TrainTrackReach.ahead)), head: head)
    }
}

extension TrainMotion {
    /// Decision 686: these trains with `track`'s train drawn `metres` into
    /// its hand-driven run; the same when it is not among them.
    public func driving(on track: ManualDriveTrack, metres: Double) -> TrainMotion {
        guard let index = runs.firstIndex(where: { $0.train == track.train }) else { return self }
        var runs = runs
        runs[index] = track.run(replacing: runs[index], metres: metres)
        return replacing(runs: runs)
    }
}

extension Map3DTrains.Heights {
    /// Decision 686: these heights with `track`'s train's taken from the
    /// track where it is drawn, `metres` into its hand-driven run.
    public func driving(on track: ManualDriveTrack, metres: Double, length: Double) -> Map3DTrains.Heights {
        replacing(body: track.body(metres: metres, length: length), of: track.train)
    }
}
