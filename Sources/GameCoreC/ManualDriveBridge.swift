import GameCore

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

// Decision 2451: driving a train by hand through the C interface: whether a
// train can be driven, everything a run is taken over with, where the track
// kept clear for it ends, settling what it came to, and the figures of the
// driving display. GameCore decides all of it (`DrivenRunTakeOver`,
// `DrivenRunTrack`, `DriverReadout`, `settleDrivenRun`); how the train moves
// under the handle is the app's (`ManualDriveEngine.kt`), every frame.
//
// The JSON is `TelemetryJSON`: whole numbers only, keys in byte order.
// Lengths and speeds are micrometres (and a second): a world unit is 15,625
// of them, so what the world counts in units crosses unrounded, and
// Android's strict reader needs no fractions. Grades are thousand-millionths.

/// The buffer ``settleDrivenRun(_:_:_:_:_:)`` asks for, in bytes: longer than
/// any answer (`RG_DRIVEN_RUN_SETTLEMENT_CAPACITY`).
public let drivenRunSettlementCapacity: Int32 = 1_024

/// The track read past a taken-over train's tail, for the cars drawn on it:
/// two of the longest, 25 m each.
private let trackBehindTail = 50 * WorldCoordinate.unitsPerMetre

private func trainID(_ number: Int64) -> TrainID? { Int(exactly: number).map(TrainID.init(rawValue:)) }

/// `metres` (or m/s) in whole micrometres.
private func micrometres(_ metres: Double) -> TelemetryJSON { .int(Int64((metres * 1_000_000).rounded())) }

private func micrometres(units: Int64) -> TelemetryJSON { .int(units * (1_000_000 / WorldCoordinate.unitsPerMetre)) }

private func spans(_ ranges: [ClosedRange<Double>]) -> TelemetryJSON {
    .array(ranges.map { .array([micrometres($0.lowerBound), micrometres($0.upperBound)]) })
}

private func json(_ performance: TrainPerformance) -> TelemetryJSON {
    var members: [(String, TelemetryJSON)] = [
        ("acceleration", .int(performance.acceleration)), ("braking", .int(performance.braking)), ("topSpeed", .int(performance.topSpeed)),
    ]
    // Left out when there is none, as a save writes them.
    if let rate = performance.alternativeAcceleration { members.append(("alternativeAcceleration", .int(rate))) }
    if let rate = performance.alternativeBraking { members.append(("alternativeBraking", .int(rate))) }
    if let coast = performance.coast {
        members.append(("coast", .object([("deceleration", .int(coast.deceleration)), ("speedRatio", .int(coast.speedRatio))])))
    }
    return .object(members)
}

// MARK: - Taking over

/// 1 when train `trainID` can be driven by hand (it is on the track and runs
/// to a timetable), 0 otherwise.
@c(rg_can_manual_drive)
public func canManualDrive(_ handle: UnsafeMutableRawPointer?, _ trainNumber: Int64) -> Int32 {
    guard let box = WorldBox.from(handle), let id = trainID(trainNumber) else { return 0 }
    return box.world.canManualDrive(id) ? 1 : 0
}

/// Train `trainNumber`'s run to its next stop, taken over now, or `nil` while
/// it stands at a stop, is under 300 m from its next one, or is no train.
/// The track is kept with the world for ``manualDriveClearEnd(_:_:_:_:)``.
func manualDriveTakeOverJSON(_ box: WorldBox, _ trainNumber: Int64, assists: Bool, protects: Bool) -> String? {
    let world = box.world
    guard let id = trainID(trainNumber), let found = world.drivenRunTakeOver(of: id, behind: trackBehindTail), let leg = found.track.leg
    else { return nil }
    let train = found.train, track = found.track
    box.drivenRunTrack = track
    let perMetre = Double(WorldCoordinate.unitsPerMetre)
    return TelemetryJSON.object([
        ("schema", .int(advisorTelemetrySchema)),
        ("trainId", .int(trainNumber)),
        ("lineId", .optional(world.assignedLine(of: id)?.rawValue)),
        ("atSecond", .int(world.clock.now.seconds)),
        ("departureSecond", .optional(train.times?.departure?.seconds)),
        ("stop", .int(Int64(leg.stop))),
        ("cycle", .int(leg.cycle)),
        // Decision 2511: past that stop.
        ("hasMoreStops", .bool(found.hasMoreStops)),
        ("nextDepartureSecond", .optional(found.nextDeparture?.seconds)),
        ("assists", .bool(assists)),
        ("protects", .bool(protects)),
        // The train.
        ("trainType", .optional(train.type?.rawValue)),
        ("performance", json(train.performance)),
        ("cars", .int(Int64(train.cars))),
        ("carPitchMicrometres", micrometres(units: train.carPitch)),
        ("lengthMicrometres", micrometres(units: train.length)),
        ("speedMicrometresPerSecond", micrometres(found.speedKMH / 3.6)),
        // The track: x, y, height of each point in world units, tail end first.
        ("points", .array(track.coordinates.flatMap { [.int($0.x), .int($0.y), .int($0.z)] })),
        ("distanceMicrometres", .array(track.distances.map { micrometres($0 / perMetre) })),
        ("originMicrometres", micrometres(track.origin / perMetre)),
        ("sceneOriginMicrometres", .array([micrometres(box.sceneOrigin.x / perMetre), micrometres(box.sceneOrigin.y / perMetre)])),
        // From here on, measured from the take-over.
        ("stopMicrometres", micrometres(track.stopMetres)),
        ("bridges", spans(track.bridgeSpans)),
        ("tunnels", spans(track.tunnelSpans)),
        // Those the cars behind the head are in, so none above 0.
        ("tunnelsBehind", spans(TrainWay.tunnelRangesBehind(of: train, in: world, beyond: trackBehindTail))),
        ("surfaces", spans(track.surfaceSpans)),
        ("turnouts", .array(track.turnoutMetres.map(micrometres))),
        ("limits", .array(found.limits.map {
            .object([
                ("startMicrometres", micrometres(units: $0.start)), ("endMicrometres", micrometres(units: $0.end)), ("speedKmh", .int($0.speed)),
            ])
        })),
        ("gradeStepMicrometres", micrometres(DrivenRunTrack.gradeStepMetres)),
        ("gradeBillionths", .array(found.grades.map { .int(Int64(($0 * 1_000_000_000).rounded())) })),
        ("rail", .string(found.rail.rawValue)),
        ("scheduledSeconds", .int(found.scheduled)),
        ("timetableMicrometresPerSecond", .array(found.timetableSpeeds.map(micrometres))),
        ("clearEndMicrometres", track.clearEnd(in: world).map(micrometres) ?? .null),
    ]).text
}

/// A run taken over, as UTF-8 JSON under decision 1736's buffer convention.
/// `assists` and `protects` (the stopping assist, ATS-P) are the driver's
/// settings, told back with it.
@c(rg_manual_drive_take_over)
public func manualDriveTakeOver(
    _ handle: UnsafeMutableRawPointer?, _ trainNumber: Int64, _ assists: Int32, _ protects: Int32,
    _ out: UnsafeMutablePointer<CChar>?, _ capacity: Int32
) -> Int32 {
    let json = WorldBox.from(handle).flatMap { manualDriveTakeOverJSON($0, trainNumber, assists: assists != 0, protects: protects != 0) }
    return emitTelemetry(json, to: out, capacity: capacity)
}

/// How many metres from its take-over the track kept clear for the run last
/// taken over ends (``DrivenRunTrack/clearEnd(in:)``). NaN when it is clear
/// to the stop, and whenever the world does not say: also when that run was
/// not train `trainNumber`'s to stop `stop` of its trip `cycle`.
@c(rg_manual_drive_clear_end)
public func manualDriveClearEnd(_ handle: UnsafeMutableRawPointer?, _ trainNumber: Int64, _ stop: Int32, _ cycle: Int64) -> Double {
    guard let box = WorldBox.from(handle), let track = box.drivenRunTrack, track.train == trainID(trainNumber),
          let leg = track.leg, leg.stop == Int(stop), leg.cycle == cycle else { return .nan }
    return track.clearEnd(in: box.world) ?? .nan
}

// MARK: - Settling

private func refusal(_ reason: String) -> TelemetryJSON {
    .object([("schema", .int(advisorTelemetrySchema)), ("isSettled", .bool(false)), ("reason", .string(reason))])
}

private func json(_ settlement: DrivenRunSettlement) -> TelemetryJSON {
    let marks = settlement.marks, record = settlement.record
    return .object([
        ("schema", .int(advisorTelemetrySchema)),
        ("isSettled", .bool(true)),
        ("marks", .object([
            ("position", .int(Int64(marks.position))), ("time", .int(Int64(marks.time))), ("handling", .int(Int64(marks.handling))),
            ("total", .int(Int64(marks.total))), ("grade", .string(marks.grade.rawValue)),
        ])),
        ("riders", .int(settlement.riders)),
        ("bonusCents", .int(settlement.bonus.amount)),
        ("keepsAccounts", .bool(settlement.keepsAccounts)),
        ("isBest", .bool(settlement.isBest)),
        ("isCapped", .bool(settlement.isCapped)),
        ("record", .object([
            ("runs", .int(record.runs)), ("arrivals", .int(record.arrivals)), ("best", .int(Int64(record.best))),
            ("earnedCents", .int(record.earned.amount)), ("last", .int(record.last)), ("assisted", .int(record.assisted)),
        ])),
    ])
}

/// Settles a run driven by hand (``GameWorld/settleDrivenRun(_:)``), given
/// as a `DrivenRun` of a save (`{"train", "outcome", "offset", ...}`), and
/// writes what came of it: the settlement, or `isSettled` false with a
/// `reason` (`"unknownTrain"`, `"invalidDrivenRun"`, or `"unreadable"` for no
/// such JSON). A refusal is final: it is not to be asked again.
///
/// Unlike the snapshots, this changes the world, so it is called once, with a
/// buffer of ``drivenRunSettlementCapacity``: -1, and the world as it was,
/// for no world or a smaller one.
@c(rg_settle_driven_run)
public func settleDrivenRun(
    _ handle: UnsafeMutableRawPointer?, _ run: UnsafePointer<UInt8>?, _ length: Int64, _ out: UnsafeMutablePointer<CChar>?, _ capacity: Int32
) -> Int32 {
    guard let box = WorldBox.from(handle), out != nil, capacity >= drivenRunSettlementCapacity else { return -1 }
    guard let run, length > 0, let driven = try? JSONDecoder().decode(DrivenRun.self, from: Data(bytes: run, count: Int(length)))
    else { return emitTelemetry(refusal("unreadable").text, to: out, capacity: capacity) }
    let answer: TelemetryJSON
    do {
        // Left as it was when it throws.
        answer = json(try box.world.settleDrivenRun(driven))
        box.invalidateSaveCache()
    } catch .unknownTrain {
        answer = refusal("unknownTrain")
    } catch {
        answer = refusal("invalidDrivenRun")
    }
    return emitTelemetry(answer.text, to: out, capacity: capacity)
}

// MARK: - The driving display

/// The figures of train `trainNumber`'s driving display (``DriverReadout``),
/// or `nil` for no such train.
func driverHUDJSON(_ world: GameWorld, _ trainNumber: Int64, language: String) -> String? {
    guard let readout = trainID(trainNumber).flatMap(world.driverReadout(of:)) else { return nil }
    let place: (kind: String, station: StationID)? = switch readout.place {
    case .next(let station, _)?: ("next", station)
    case .at(let station, _)?: ("at", station)
    case nil: nil
    }
    let prompt: TelemetryJSON = switch readout.prompt {
    case .approaching(let metres)?: .object([("kind", .string("approaching")), ("metres", .int(metres))])
    case .arrived(let lateness)?: .object([("kind", .string("arrived")), ("latenessSeconds", .int(lateness))])
    case nil: .null
    }
    return TelemetryJSON.object([
        ("schema", .int(advisorTelemetrySchema)),
        ("trainId", .int(trainNumber)),
        ("language", .string(language)),
        ("lineId", .optional(readout.line?.rawValue)),
        ("lineName", .optional(readout.lineName)),
        ("place", .optional(place?.kind)),
        ("stationId", .optional(place?.station.rawValue)),
        ("stationName", .optional(readout.stationName)),
        ("metresToNext", .optional(readout.metresToNext)),
        ("latenessSeconds", .optional(readout.lateness)),
        ("speedKmh", .int(readout.speed)),
        ("limitHereKmh", .optional(readout.limitHere)),
        ("limitAhead", readout.limitAhead.map { .object([("speedKmh", .int($0.speed)), ("metres", .int($0.metres))]) } ?? .null),
        ("prompt", prompt),
    ]).text
}

/// The driving display's figures as UTF-8 JSON under decision 1736's buffer
/// convention. A station and a line have one name each, the world's own, so
/// `language` changes no figure: it is told back for the words the app puts
/// round them.
@c(rg_driver_hud)
public func driverHUD(
    _ handle: UnsafeMutableRawPointer?, _ trainNumber: Int64, _ language: UnsafePointer<CChar>?, _ out: UnsafeMutablePointer<CChar>?, _ capacity: Int32
) -> Int32 {
    let language = language.map { String(cString: $0) } ?? ""
    return emitTelemetry(WorldBox.from(handle).flatMap { driverHUDJSON($0.world, trainNumber, language: language) }, to: out, capacity: capacity)
}
