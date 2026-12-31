import GameCore

/// Decision 2503: which side the doors open on at the stop a hand-driven
/// run goes to or stands at, for its driving card. The only source is
/// ``TrainDoorSideEngine``, on the same platform guides the drawn doors
/// open towards (``Map3DTrains/frame(_:progress:heights:in:models:eye:palette:lineColours:ringed:reach:buried:headlamp:christmas:opening:paints:second:lit:microAnim:steamTravel:streamedPlatforms:sight:keeping:)``):
/// where no platform is laid there is no side, and none is guessed.
/// Android's `ManualDriveDoorSides.kt` has the same rules.
///
/// Left and right are the driver's, facing the way the train runs. A car's
/// own ``Map3DInstance/doorSides`` are its model's: the last car's model is
/// turned round, so its left is the driver's right.
public enum ManualDriveDoorSides {
    /// One car on the rails, in scene metres: its end towards the way the
    /// train runs, and its other end.
    public struct Car: Equatable, Sendable {
        public let front: Map3DPoint
        public let back: Map3DPoint

        public init(front: Map3DPoint, back: Map3DPoint) {
            self.front = front
            self.back = back
        }
    }

    /// The driver's sides that any of `cars` opens its doors on.
    public static func sides(of cars: [Car], guides: [TrainDoorSideEngine.PlatformGuideGeometry]) -> Map3DTrainDoors.Sides {
        var sides: Map3DTrainDoors.Sides = []
        guard !guides.isEmpty else { return sides }
        for car in cars {
            // As the drawn trains: no car this short is laid.
            guard (car.front - car.back).length > 1 else { continue }
            sides.formUnion(TrainDoorSideEngine.sides(at: (car.front + car.back) * 0.5,
                                                      left: TrainDoorSideEngine.leftVector(from: car.back, to: car.front), guides: guides))
        }
        return sides
    }

    /// The cars of `run` at rest, where the 3D map draws them.
    static func cars(of run: TrainMotion.Run, heights: Map3DTrains.Heights, in scene: Map3DScene, models: Map3DModelPack?) -> [Car] {
        Map3DTrains.cars(of: run, progress: 1, heights: heights, models: models).cars.compactMap { car in
            guard let front = car.first, let back = car.last else { return nil }
            func end(_ point: TrainMotion.Point) -> Map3DPoint {
                var end = scene.point(worldX: point.x, worldY: point.y, height: point.z ?? heights.height(of: run.train, x: point.x, y: point.y))
                    + Map3DPoint(0, Map3DScene.railLift, 0)
                if let flush = scene.trackCover.embeddedRailY(at: end) { end.y = flush }
                return end
            }
            return Car(front: end(front), back: end(back))
        }
    }

    /// Where the train is asked about: a new one is worked out, the same
    /// one is not worked out again in every frame.
    struct Place: Equatable {
        let train: TrainID
        let station: StationID
        /// The hand-driven run's stop and trip, and the metres into it;
        /// `nil` for the world's own train at its stop.
        let stop: Int?
        let cycle: Int64?
        let metres: Double?
        /// The world's own train: its head, and the way it faces.
        let head: TrainMotion.Point?
        let heading: TrainMotion.Point?
        let hasModels: Bool
        let guides: [Map3DScene.PlatformGuide]
    }
}

extension GameSession {
    /// Decision 2503: reads ``manualDriveDoorSides`` anew, each frame the
    /// 3D map draws: at the stopping point within
    /// ``Map3DDriverHUD/approachMetres`` of it, where the player stopped
    /// once the run has ended at a stop, and at the stop the world's train
    /// waits at before the run. `motion` and `heights` are the world's own
    /// trains', not the one driven.
    public func readManualDriveDoorSides(
        in scene: Map3DScene, motion: TrainMotion, heights: Map3DTrains.Heights, models: Map3DModelPack? = nil,
        streamedPlatforms: Map3DTrainDoors.StreamedPlatforms = .init()
    ) {
        guard let run = manualDriveRun, let drawn = motion.runs.first(where: { $0.train == run.train }) else {
            return noteManualDriveDoors(at: nil) { [] }
        }
        func guides(of station: StationID) -> [Map3DScene.PlatformGuide] {
            streamedPlatforms.guides(of: station, besides: scene.platformGuides[station]) ?? []
        }
        if let stand = run.doorStand {
            guard let leg = stand.track.way.leg, let timetable = world.train(id: run.train)?.timetable, timetable.indices.contains(leg.stop) else {
                return noteManualDriveDoors(at: nil) { [] }
            }
            let station = timetable[leg.stop].station
            let place = ManualDriveDoorSides.Place(train: run.train, station: station, stop: leg.stop, cycle: leg.cycle, metres: stand.metres,
                                                   head: nil, heading: nil, hasModels: models != nil, guides: guides(of: station))
            noteManualDriveDoors(at: place) {
                ManualDriveDoorSides.cars(of: stand.track.run(replacing: drawn, metres: stand.metres),
                                          heights: heights.driving(on: stand.track, metres: stand.metres, length: stand.length), in: scene, models: models)
            }
        } else if run.driving == nil, run.heldStop == nil, let station = drawn.doorStop?.station {
            let head = drawn.head(at: 1)
            let place = ManualDriveDoorSides.Place(train: run.train, station: station, stop: nil, cycle: nil, metres: nil,
                                                   head: head?.point, heading: head?.heading, hasModels: models != nil, guides: guides(of: station))
            noteManualDriveDoors(at: place) { ManualDriveDoorSides.cars(of: drawn, heights: heights, in: scene, models: models) }
        } else {
            noteManualDriveDoors(at: nil) { [] }
        }
    }

    private func noteManualDriveDoors(at place: ManualDriveDoorSides.Place?, cars: () -> [ManualDriveDoorSides.Car]) {
        guard place != manualDriveDoorPlace else { return }
        manualDriveDoorPlace = place
        let sides = place.map { place in
            ManualDriveDoorSides.sides(of: place.guides.isEmpty ? [] : cars(), guides: place.guides.map { .init(line: $0.line, offset: $0.offset) })
        } ?? []
        // Observed by the driving card: told only when it changes.
        if sides != manualDriveDoorSides { manualDriveDoorSides = sides }
    }
}

extension ManualDriveRun {
    /// Decision 2503: where the driven train opens its doors: the stopping
    /// point near its stop, or where the player stopped; `nil` on the way,
    /// and for a run that ended without stopping.
    var doorStand: (track: ManualDriveTrack, metres: Double, length: Double)? {
        if let driving {
            let drive = driving.drive
            guard drive.isOver else {
                return drive.remaining <= Double(Map3DDriverHUD.approachMetres) ? (driving.track, drive.course.stop, driving.length) : nil
            }
            return drive.result?.outcome == .stopped ? (driving.track, drive.distance, driving.length) : nil
        }
        return heldStop.map { ($0.track, $0.metres, $0.length) }
    }
}
