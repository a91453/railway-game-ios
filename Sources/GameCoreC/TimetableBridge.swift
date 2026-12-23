import GameCore

// Decision 1870: one line's timetable by time of day, read and set from C.
//
// Reading gives a UTF-8 JSON snapshot (schema 1) under decision 1736's
// buffer convention (`AdvisorTelemetryBridge.swift`). Setting goes through
// the commands GameWorld already has (`setLineTargetHeadways`,
// `setLineTrainsInService`) on a copy of the world, so a refused change
// leaves the world as it was. No rule of GameCore's is repeated here.

/// ``worldLineSetPeriodHeadways(_:_:_:_:_:)``: leave this period as it is.
public let rgHeadwayKeep: Int32 = -1
/// ``worldLineSetPeriodHeadways(_:_:_:_:_:)``: no target; the trains in
/// service share the round trip.
public let rgHeadwayAutomatic: Int32 = 0
/// The longest headway the Android app sets, as ``worldLineSetHeadway(_:_:_:)``.
public let rgHeadwayMaximumMinutes: Int64 = 60

/// Which level the line runs at in each minute of the day, `nil` where its
/// window is shut, as stretches `[start, end)`. A stretch over midnight is
/// one, with an `end` past 1,440.
private func serviceStretches(of line: ServiceLine, in world: GameWorld) -> [(start: Int, end: Int, level: ServiceLevel)] {
    let day = Int(GameTime.minutesPerDay)
    var stretches: [(start: Int, end: Int, level: ServiceLevel)] = []
    for minute in 0..<day where line.window.contains(minuteOfDay: minute) {
        let level = world.serviceDay.level(atMinuteOfDay: minute)
        if let last = stretches.last, last.level == level, last.end == minute {
            stretches[stretches.count - 1].end = minute + 1
        } else {
            stretches.append((minute, minute + 1, level))
        }
    }
    if stretches.count > 1, let first = stretches.first, let last = stretches.last,
       first.start == 0, last.end == day, first.level == last.level {
        stretches[stretches.count - 1].end = day + first.end
        stretches.removeFirst()
    }
    return stretches
}

/// Line `lineIndex`'s timetable by time of day, or `nil` for no world or an
/// index out of range. For a line with a real timetable, how many of its
/// runs set off in each period today; for any other, the headway it aims at
/// (`null`: automatic), the one it keeps and the trains that takes.
public func lineTimetableJSON(_ handle: UnsafeMutableRawPointer?, lineIndex: Int) -> String? {
    guard let box = WorldBox.from(handle), box.world.lines.indices.contains(lineIndex) else { return nil }
    let world = box.world
    let line = world.lines[lineIndex]
    let now = world.clock.now
    let stretches = serviceStretches(of: line, in: world)

    var runsToday: [ServiceLevel: Int64] = [:]
    if line.hasRuns {
        // The clock never goes below 0, so this rounds down.
        let weekday = StationDemand.weekday(ofDay: now.seconds / GameTime.secondsPerDay)
        for run in line.runs where run.days & (1 << weekday) != 0 && line.sends(run) {
            guard let departure = run.times.first?.departure else { continue }
            let minute = GameTime(seconds: departure).minuteOfDay
            runsToday[world.serviceDay.level(atMinuteOfDay: minute), default: 0] += 1
        }
    }

    let periods: [TelemetryJSON] = ServiceLevel.allCases.map { level in
        .object([
            ("level", .string(level.rawValue)),
            ("hours", .array(stretches.filter { $0.level == level }.map {
                .object([("startMinute", .int(Int64($0.start))), ("endMinute", .int(Int64($0.end)))])
            })),
            ("targetHeadwayMinutes", .optional(line.hasRuns ? nil : line.targetHeadways[level])),
            ("headwayMinutes", .optional(line.hasRuns ? nil : world.lineHeadway(line.id, at: level))),
            ("trainsNeeded", .optional(line.hasRuns ? nil : world.lineTrainsInService(line.id, at: level))),
            ("runsToday", .optional(line.hasRuns ? runsToday[level, default: 0] : nil)),
        ])
    }
    return TelemetryJSON.object([
        ("schema", .int(advisorTelemetrySchema)),
        ("lineId", .int(Int64(line.id.rawValue))),
        ("lineIndex", .int(Int64(lineIndex))),
        ("hasFixedTimetable", .bool(line.hasRuns)),
        ("isPaused", .bool(box.suspendedLineSnapshots[line.id] != nil)),
        ("currentLevel", .optional(world.serviceLevel(of: line.id, at: now)?.rawValue)),
        ("minHeadwayMinutes", .int(ServiceLine.minimumHeadwayMinutes)),
        ("maxHeadwayMinutes", .int(rgHeadwayMaximumMinutes)),
        ("assignedTrains", .int(Int64(line.trains.count))),
        ("periods", .array(periods)),
    ]).text
}

/// Line `lineIndex`'s timetable by time of day as UTF-8 JSON, under decision
/// 1736's buffer convention.
@c(rg_world_line_timetable_json)
public func worldLineTimetableJSON(
    _ handle: UnsafeMutableRawPointer?, _ lineIndex: Int32, _ out: UnsafeMutablePointer<CChar>?, _ capacity: Int32
) -> Int32 {
    emitTelemetry(lineTimetableJSON(handle, lineIndex: Int(lineIndex)), to: out, capacity: capacity)
}

/// Sets the headway of a line's own service in each period: minutes
/// (`2...60`), ``rgHeadwayAutomatic`` or ``rgHeadwayKeep``.
///
/// Automatic takes the period's target away, and the trains set to be in
/// service then share the round trip. A period set to run none would stop
/// when its target goes, so it is given the line's trains, as a resumed line
/// is (``worldLineSetOperating(_:_:_:)``).
///
/// `rgStatusOk`, also when nothing changes; `rgStatusInvalidTarget` for no
/// such line or a headway out of range; `rgStatusLocked` for a line with a
/// real timetable, or a paused one (it resumes to the service it had). The
/// world changes only on `rgStatusOk`.
@c(rg_world_line_set_period_headways)
public func worldLineSetPeriodHeadways(
    _ handle: UnsafeMutableRawPointer?, _ lineIndex: Int32, _ peak: Int32, _ offPeak: Int32, _ low: Int32
) -> Int32 {
    guard let box = WorldBox.from(handle), box.world.lines.indices.contains(Int(lineIndex)) else { return rgStatusInvalidTarget }
    let line = box.world.lines[Int(lineIndex)]
    let allowed = ServiceLine.minimumHeadwayMinutes...rgHeadwayMaximumMinutes
    guard [peak, offPeak, low].allSatisfy({
        $0 == rgHeadwayKeep || $0 == rgHeadwayAutomatic || allowed.contains(Int64($0))
    }) else { return rgStatusInvalidTarget }
    guard !line.hasRuns, box.suspendedLineSnapshots[line.id] == nil else { return rgStatusLocked }

    var targets = line.targetHeadways
    var counts = line.trainsInService
    func apply(_ asked: Int32, _ target: WritableKeyPath<TargetHeadways, Int64?>, _ count: WritableKeyPath<TrainsInService, Int>, trains: Int) {
        guard asked != rgHeadwayKeep else { return }
        guard asked == rgHeadwayAutomatic else {
            targets[keyPath: target] = Int64(asked)
            return
        }
        guard targets[keyPath: target] != nil else { return }
        targets[keyPath: target] = nil
        // A ring's trains run in pairs, one each way round.
        let least = line.isRing ? 2 : 1
        if counts[keyPath: count] < least { counts[keyPath: count] = max(least, trains) }
    }
    let trains = min(line.trains.count, TrainsInService.maximum)
    apply(peak, \.peak, \.peak, trains: trains)
    apply(offPeak, \.offPeak, \.offPeak, trains: trains)
    apply(low, \.low, \.low, trains: (trains + 1) / 2)
    guard targets != line.targetHeadways || counts != line.trainsInService else { return rgStatusOk }

    var draft = box.world
    do {
        if counts != line.trainsInService { try draft.setLineTrainsInService(line.id, to: counts) }
        if targets != line.targetHeadways { try draft.setLineTargetHeadways(line.id, to: targets) }
    } catch {
        return rgStatusFailed
    }
    box.world = draft
    box.cachedLineHeadway.removeValue(forKey: line.id.rawValue)
    box.invalidateSaveCache()
    return rgStatusOk
}
