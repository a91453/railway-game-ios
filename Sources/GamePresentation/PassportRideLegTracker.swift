import Foundation
import GameCore

// Decision 2261: which rides the player takes on the 3D map count for the
// passport's local food (decision 2087). The 3D map gives ``observe(_:)`` what
// it shows as often as it likes; the tracker says when a ride between two
// stops ended, and with what ``RideLegQualification``. It holds no time or
// world of its own, so the same sightings always give the same rides.

public struct PassportRideLegTracker: Hashable, Sendable {
    /// A call the followed train stands at.
    public struct Stop: Hashable, Sendable {
        public let station: StationID
        public let point: PlanPoint
        /// Whether the doors have opened at this call, though they may have
        /// closed again.
        public let doorsOpened: Bool

        public init(station: StationID, point: PlanPoint, doorsOpened: Bool) {
            self.station = station
            self.point = point
            self.doorsOpened = doorsOpened
        }
    }

    /// What the 3D map shows at one moment.
    public struct Sighting: Hashable, Sendable {
        public let train: TrainID
        public let view: Map3DFollow.View
        /// `nil` between stops.
        public let stop: Stop?
        /// The player's time, not the game's.
        public let atEpochSec: Int64

        public init(train: TrainID, view: Map3DFollow.View, stop: Stop?, atEpochSec: Int64) {
            self.train = train
            self.view = view
            self.stop = stop
            self.atEpochSec = atEpochSec
        }

        /// Train `id` of `world`; `nil` where there is no such train.
        public init?(train id: TrainID, view: Map3DFollow.View, in world: GameWorld, atEpochSec: Int64) {
            guard let train = world.train(id: id) else { return nil }
            var stop: Stop?
            if case .waitingAtStop(let index, _)? = train.execution, train.timetable.indices.contains(index),
               let station = world.station(id: train.timetable[index].station) {
                stop = Stop(station: station.id, point: station.point,
                            doorsOpened: train.times.map { DwellPhase($0, at: world.clock.now) != .doorsOpening } ?? false)
            }
            self.init(train: id, view: view, stop: stop, atEpochSec: atEpochSec)
        }
    }

    /// A ride that ended at a station.
    public struct Arrival: Hashable, Sendable {
        public let station: StationID
        public let leg: RideLegQualification
        public let atEpochSec: Int64
    }

    private struct Ride: Hashable, Sendable {
        let train: TrainID
        /// The stop the player was last on the train at; `nil` for a ride
        /// taken up between stops.
        var origin: Stop?
        /// When the train was last seen there, or when the ride was taken up.
        var since: Int64
        /// Looking out of the window or from the cab ever since.
        var isInside: Bool
    }

    private var ride: Ride?

    public init() {}

    /// Takes in what the 3D map shows now, `nil` when it follows no train.
    /// Returns the ride that ended, once a stop, when the doors open there.
    /// A player who leaves the train, or changes to another, begins again.
    public mutating func observe(_ sighting: Sighting?) -> Arrival? {
        guard let sighting else {
            ride = nil
            return nil
        }
        let isInside = sighting.view == .window || sighting.view == .cab
        guard var current = ride, current.train == sighting.train else {
            ride = Ride(train: sighting.train, origin: sighting.stop, since: sighting.atEpochSec, isInside: isInside)
            return nil
        }
        defer { ride = current }
        if let stop = sighting.stop, stop.station == current.origin?.station {
            // Not left yet: only how it is left counts.
            current = Ride(train: sighting.train, origin: stop, since: sighting.atEpochSec, isInside: isInside)
            return nil
        }
        current.isInside = current.isInside && isInside
        guard let stop = sighting.stop, stop.doorsOpened else { return nil }
        let leg = RideLegQualification(
            isWindowOrCabView: current.isInside,
            boardedAtPreviousStop: current.origin != nil,
            isContinuous: true,
            doorsOpenedOnArrival: true,
            distanceM: current.origin.map { Self.metres(from: $0.point, to: stop.point) } ?? 0,
            elapsedSec: max(0, sighting.atEpochSec - current.since)
        )
        current = Ride(train: sighting.train, origin: stop, since: sighting.atEpochSec, isInside: isInside)
        return Arrival(station: stop.station, leg: leg, atEpochSec: sighting.atEpochSec)
    }

    /// `payload` with `arrival` in it: the station's page and its food, where
    /// the ride was a whole one and the station of `world` has a page.
    public static func record(_ arrival: Arrival, in world: GameWorld, railways: RealRailways,
                              to payload: PassportJournalSavePayload) -> PassportJournalSavePayload {
        guard arrival.leg.isQualified, let station = world.station(id: arrival.station),
              let real = StationStamps.realStations(of: [station], in: world, railways: railways).first else { return payload }
        return record(arrival, at: real, to: payload)
    }

    /// The same for the real station it is.
    static func record(_ arrival: Arrival, at real: StationStamps.RealStation,
                       to payload: PassportJournalSavePayload) -> PassportJournalSavePayload {
        // The region a stamp of it would be of.
        let stamp = StationStamp(key: real.key, chinese: real.chinese, english: real.english, system: real.system, earned: .distantPast)
        guard let place = PassportServiceStamp(stamp),
              let entry = DistrictStationPassportJournalSpec.stations.first(where: { $0.region == place.region && $0.stationKey == place.stationKey })
        else { return payload }
        return DistrictStationPassportJournalEngine.recordRide(payload, entryID: entry.id, leg: arrival.leg, atEpochSec: arrival.atEpochSec)
    }

    /// In a straight line, in whole metres.
    private static func metres(from a: PlanPoint, to b: PlanPoint) -> Int64 {
        let x = Double(b.x) - Double(a.x), y = Double(b.y) - Double(a.y)
        return Int64((x * x + y * y).squareRoot() / Double(WorldCoordinate.unitsPerMetre))
    }
}

/// The tracker at work under the 3D map: it watches the train `session`
/// follows, and writes the food a whole ride unlocks in the passport's file.
@MainActor
public final class PassportRideRecorder {
    private var tracker = PassportRideLegTracker()

    public init() {}

    /// Takes in the followed train as it is now, from the view the player
    /// chose; a `nil` view is no ride (the idle mode's). Called whenever the
    /// world or the view changes. Like the stamps (decision 353), the demo,
    /// the tutorial and the lessons collect nothing. Returns what became of
    /// the file when a whole ride ended, `nil` otherwise.
    @discardableResult
    public func observe(_ session: GameSession, view: Map3DFollow.View?, beside records: StationStampRecords,
                        at date: Date = Date()) -> StationPassportJournalStore.SaveStatus? {
        var sighting: PassportRideLegTracker.Sighting?
        if session.collectsStationStamps, let view, let train = session.followedTrain,
           let now = Int64(exactly: date.timeIntervalSince1970.rounded(.down)) {
            sighting = .init(train: train.id, view: view, in: session.world, atEpochSec: now)
        }
        guard let ride = tracker.observe(sighting), ride.leg.isQualified, let railways = session.railways else { return nil }
        // Only this ride: the store adds it to what the file holds.
        let unlocked = PassportRideLegTracker.record(ride, in: session.world, railways: railways, to: PassportJournalSavePayload())
        guard !unlocked.records.isEmpty else { return nil }
        return StationPassportJournalStore(beside: records).save(unlocked).status
    }
}
