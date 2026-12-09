import GameCore

// Read-only operational telemetry exports for the Android HUD (decision 1246).
// Keeps GameCore simulation and save formats untouched while giving Android
// low-frequency snapshots of world finances, lines, stop queues, station flow,
// PIDS upcoming arrivals, and 3D scene station positions.

public let economySummaryStride = 16
public let lineInfoStride = 20
public let lineStopStride = 6
public let stationDetailStride = 16
public let stationArrivalStride = 8

private func worldDayIndex(_ seconds: Int64) -> Int64 {
    let daySeconds = GameTime.secondsPerDay
    let quotient = seconds / daySeconds
    return (seconds < 0 && seconds % daySeconds != 0) ? quotient - 1 : quotient
}

private func ceilingDivide(_ numerator: Int64, by divisor: Int64) -> Int64 {
    guard divisor > 0, numerator > 0 else { return 0 }
    return (numerator + divisor - 1) / divisor
}

private func stationScenePositions(_ box: WorldBox) -> [Float] {
    if let cached = box.cachedStationSceneXYZ, cached.count == box.world.stations.count * 3 {
        return cached
    }
    var positions: [Float] = []
    positions.reserveCapacity(box.world.stations.count * 3)
    for station in box.world.stations {
        let sx = Float((Double(station.point.x) - box.sceneOrigin.x) / Double(WorldCoordinate.unitsPerMetre))
        let sz = Float((Double(station.point.y) - box.sceneOrigin.y) / Double(WorldCoordinate.unitsPerMetre))
        let sy = Scene3DBuilder.groundHeightMetres(
            world: box.world,
            worldX: Double(station.point.x),
            worldY: Double(station.point.y)
        )
        positions.append(sx)
        positions.append(sy)
        positions.append(sz)
    }
    box.cachedStationSceneXYZ = positions
    return positions
}

/// Single source of truth for whether `line` is actively operating at `now`:
/// requires its service window to cover `now`, plus non-zero headway/train plan
/// for headway-based lines (suspended headway lines clear both to `.none`).
func isLineOperatingNow(_ line: ServiceLine, at now: GameTime) -> Bool {
    guard line.window.contains(minuteOfDay: now.minuteOfDay) else { return false }
    if line.hasRuns {
        return true
    }
    return line.trainsInService.peak > 0
        || line.trainsInService.offPeak > 0
        || line.trainsInService.low > 0
        || line.targetHeadways.peak != nil
        || line.targetHeadways.offPeak != nil
        || line.targetHeadways.low != nil
}

private func timetableHeadwayMinutes(for box: WorldBox, line: ServiceLine, level: ServiceLevel?) -> Int64? {
    if line.hasRuns {
        let outboundCount = line.runs.count { run in
            if let way = run.way {
                return way == .inner
            }
            return run.from < run.to
        }
        let dominantWayCount = max(outboundCount, line.runs.count - outboundCount)
        guard dominantWayCount > 1 else {
            return line.runs.isEmpty ? nil : GameTime.minutesPerDay
        }
        let departures = line.runs.compactMap { $0.times.first?.departure }
        guard let earliest = departures.min(), let latest = departures.max() else {
            return nil
        }
        let span = max(0, latest - earliest)
        let secondsBetween = ceilingDivide(span, by: Int64(dominantWayCount - 1))
        let minutes = ceilingDivide(secondsBetween, by: GameTime.secondsPerMinute)
        return max(ServiceLine.minimumHeadwayMinutes, minutes)
    }

    guard let level else { return nil }
    let lineKey = line.id.rawValue
    if let cached = box.cachedLineHeadway[lineKey],
       cached.level == level,
       cached.assignedCount == line.assignedTrains.count {
        return cached.minutes
    }
    let computed = box.world.lineHeadway(line.id, at: level)
    box.cachedLineHeadway[lineKey] = (level: level, assignedCount: line.assignedTrains.count, minutes: computed)
    return computed
}

private func nextEtaSeconds(
    for train: Train,
    to stationID: StationID,
    nowSeconds: Int64,
    latenessSeconds: Int64
) -> (eta: Int64, atStation: Bool)? {
    guard !train.isDeadheading,
          let execution = train.execution,
          !train.timetable.isEmpty
    else { return nil }

    let period = train.timetablePeriod ?? 0
    let stopCount = train.timetable.count
    let effectiveDelay = max(0, latenessSeconds)

    switch execution {
    case .waitingAtStop(let stopIndex, let cycle):
        guard train.timetable.indices.contains(stopIndex) else { return nil }
        if train.timetable[stopIndex].station == stationID {
            return (eta: 0, atStation: true)
        }
        return findForwardStopEta(
            timetable: train.timetable,
            startOffset: 1,
            fromStop: stopIndex,
            cycle: cycle,
            period: period,
            stopCount: stopCount,
            stationID: stationID,
            nowSeconds: nowSeconds,
            delay: effectiveDelay
        )

    case .travellingToStop(let nextStop, let cycle):
        guard train.timetable.indices.contains(nextStop) else { return nil }
        return findForwardStopEta(
            timetable: train.timetable,
            startOffset: 0,
            fromStop: nextStop,
            cycle: cycle,
            period: period,
            stopCount: stopCount,
            stationID: stationID,
            nowSeconds: nowSeconds,
            delay: effectiveDelay
        )
    }
}

private func findForwardStopEta(
    timetable: [ScheduledStop],
    startOffset: Int,
    fromStop: Int,
    cycle: Int64,
    period: Int64,
    stopCount: Int,
    stationID: StationID,
    nowSeconds: Int64,
    delay: Int64
) -> (eta: Int64, atStation: Bool)? {
    let totalChecks = period > 0 ? stopCount : max(0, stopCount - fromStop)
    guard totalChecks > startOffset else { return nil }
    for step in startOffset..<totalChecks {
        let rawIndex = fromStop + step
        let wraps = rawIndex >= stopCount
        let index = wraps ? (rawIndex % stopCount) : rawIndex
        if timetable[index].station == stationID {
            let effectiveCycle = cycle + (wraps ? 1 : 0)
            let scheduled = timetable[index].arrival.seconds + (effectiveCycle > 0 ? effectiveCycle * period : 0)
            let predicted = scheduled + delay
            return (eta: max(0, predicted - nowSeconds), atStation: false)
        }
    }
    return nil
}

private struct LineTotals {
    var fareRevenueCents: Int64 = 0
    var totalCostCents: Int64 = 0
    var boardings: Int64 = 0
    var trips: Int64 = 0
    var lateTrips: Int64 = 0
    var peakLoad: Int64 = 0

    var punctualityPermille: Int64? {
        trips > 0 ? (trips - lateTrips) * 1_000 / trips : nil
    }

    mutating func add(_ tally: LineTally) {
        fareRevenueCents += tally.fareRevenue.amount
        totalCostCents += tally.totalCost.amount
        boardings += tally.boardings
        trips += tally.trips
        lateTrips += tally.lateTrips
        peakLoad = max(peakLoad, tally.peakLoad)
    }
}

private func aggregateLineTally(records: LineRecords?, day: Int64, includePending: Bool) -> LineTotals {
    var total = LineTotals()
    guard let records else { return total }
    for entry in records.days where entry.day == day {
        total.add(entry.tally)
    }
    if includePending {
        total.add(records.pending)
    }
    return total
}

private func collectStationArrivals(world: GameWorld, station: Station) -> [(
    trainId: Int64,
    lineIndex: Int64,
    destStationIndex: Int64,
    etaSeconds: Int64,
    latenessSeconds: Int64,
    loadPermille: Int64,
    cars: Int64,
    isAtStation: Int64
)] {
    let stationIndexByID = Dictionary(
        uniqueKeysWithValues: world.stations.enumerated().map { ($0.element.id, Int64($0.offset)) }
    )
    let lineIndexByID = Dictionary(
        uniqueKeysWithValues: world.lines.enumerated().map { ($0.element.id, Int64($0.offset)) }
    )
    let ridersByTrain = Dictionary(
        uniqueKeysWithValues: world.riders.map { ($0.train, $0.count) }
    )
    let nowSeconds = world.clock.now.seconds

    var results: [(
        trainId: Int64,
        lineIndex: Int64,
        destStationIndex: Int64,
        etaSeconds: Int64,
        latenessSeconds: Int64,
        loadPermille: Int64,
        cars: Int64,
        isAtStation: Int64
    )] = []

    for train in world.trains {
        let lateness = world.lateness(of: train.id) ?? 0
        guard let next = nextEtaSeconds(
            for: train,
            to: station.id,
            nowSeconds: nowSeconds,
            latenessSeconds: lateness
        ) else { continue }

        let lineID = world.assignedLine(of: train.id)
        let lineIdx = lineID.flatMap { lineIndexByID[$0] } ?? -1
        let destIdx = train.timetable.last.flatMap { stationIndexByID[$0.station] } ?? -1
        let riderCount = ridersByTrain[train.id] ?? 0
        let capacity = max(1, train.ratedCapacity)
        let loadPermille = (riderCount * 1000) / capacity

        results.append((
            trainId: Int64(train.id.rawValue),
            lineIndex: lineIdx,
            destStationIndex: destIdx,
            etaSeconds: next.eta,
            latenessSeconds: max(0, lateness),
            loadPermille: loadPermille,
            cars: Int64(train.cars),
            isAtStation: next.atStation ? 1 : 0
        ))
    }

    results.sort {
        if $0.isAtStation != $1.isAtStation { return $0.isAtStation > $1.isAtStation }
        if $0.etaSeconds != $1.etaSeconds { return $0.etaSeconds < $1.etaSeconds }
        return $0.trainId < $1.trainId
    }
    return results
}

/// Writes `economySummaryStride` `Int64` operational summary metrics into `out`.
@c(rg_world_economy_summary)
public func rg_world_economy_summary(
    _ world: UnsafeMutableRawPointer?,
    _ out: UnsafeMutablePointer<Int64>?,
    _ count: Int32
) -> Int32 {
    guard let box = WorldBox.from(world), let out, count > 0 else { return 0 }
    let w = box.world
    let today = worldDayIndex(w.clock.now.seconds)
    let (currentReport, prevReport) = w.financeReport(.day)

    let todayRev = currentReport.fareRevenue.amount
        + currentReport.freightRevenue.amount
        + currentReport.propertyRevenue.amount
        + w.accounts.pending.fareRevenue.amount
    let todayCost = currentReport.totalCost.amount
        + currentReport.propertyCost.amount
        + currentReport.interestCost.amount
        + currentReport.taxCost.amount

    let prevRev = prevReport.fareRevenue.amount
        + prevReport.freightRevenue.amount
        + prevReport.propertyRevenue.amount
    let prevCost = prevReport.totalCost.amount
        + prevReport.propertyCost.amount
        + prevReport.interestCost.amount
        + prevReport.taxCost.amount

    let ridersInTransit = w.riders.reduce(0) { $0 + $1.count }
    let waitingTotal = w.passengers.reduce(0) { $0 + $1.waitingCount }
    let todayTrips = w.accounts.days
        .filter { $0.day == today }
        .reduce(Int64(0)) { $0 + $1.fareTrips }
        + w.accounts.pending.fareTrips
    let prevTrips = w.accounts.days
        .filter { $0.day == today - 1 }
        .reduce(Int64(0)) { $0 + $1.fareTrips }
    let passengerStations = Int64(w.stations.count { !$0.isDepot && !$0.isSignal })
    let depots = Int64(w.stations.count { $0.isDepot })

    let values: [Int64] = [
        w.economy.balance.amount,
        w.economy.unlimitedFunds ? 1 : 0,
        w.accounts.mode == .management ? 1 : 0,
        w.accounts.loan.amount,
        todayRev,
        todayCost,
        prevRev,
        prevCost,
        ridersInTransit,
        waitingTotal,
        todayTrips,
        prevTrips,
        Int64(w.lines.count),
        passengerStations,
        depots,
        Int64(w.trains.count),
    ]

    let n = min(Int(count), values.count)
    for i in 0..<n {
        out[i] = values[i]
    }
    return Int32(n)
}

/// Copies `[sx, sy, sz]` scene coordinates (metres from sceneOrigin) for each station.
@c(rg_world_stations_scene_pos)
public func rg_world_stations_scene_pos(
    _ world: UnsafeMutableRawPointer?,
    _ out: UnsafeMutablePointer<Float>?,
    _ floatCount: Int32
) -> Int32 {
    guard let box = WorldBox.from(world), let out, floatCount >= 3 else { return 0 }
    let positions = stationScenePositions(box)
    let stationCount = min(box.world.stations.count, Int(floatCount) / 3)
    let floatsToCopy = stationCount * 3
    for i in 0..<floatsToCopy {
        out[i] = positions[i]
    }
    return Int32(stationCount)
}

/// Number of service lines in `world`.
@c(rg_world_line_count)
public func rg_world_line_count(_ world: UnsafeMutableRawPointer?) -> Int32 {
    guard let box = WorldBox.from(world) else { return 0 }
    return Int32(box.world.lines.count)
}

/// Writes `lineInfoStride` `Int64` metrics and UTF-8 `name`/`code` for line `index`.
@c(rg_world_line_info)
public func rg_world_line_info(
    _ world: UnsafeMutableRawPointer?,
    _ index: Int32,
    _ out: UnsafeMutablePointer<Int64>?,
    _ outCount: Int32,
    _ nameOut: UnsafeMutablePointer<CChar>?,
    _ nameCap: Int32,
    _ codeOut: UnsafeMutablePointer<CChar>?,
    _ codeCap: Int32
) -> Int32 {
    guard let box = WorldBox.from(world) else { return -1 }
    let w = box.world
    let i = Int(index)
    guard w.lines.indices.contains(i) else { return -1 }
    let line = w.lines[i]
    let now = w.clock.now
    let today = worldDayIndex(now.seconds)

    let trainByID = Dictionary(uniqueKeysWithValues: w.trains.map { ($0.id, $0) })
    let ridersByTrain = Dictionary(uniqueKeysWithValues: w.riders.map { ($0.train, $0.count) })

    var activeTrains: Int64 = 0
    var lateTrains: Int64 = 0
    var maxLateness: Int64 = 0
    var currentRiders: Int64 = 0

    for trainID in line.assignedTrains {
        currentRiders += ridersByTrain[trainID] ?? 0
        if let train = trainByID[trainID], train.execution != nil, !train.isDeadheading {
            activeTrains += 1
        }
        if let lateness = w.lateness(of: trainID) {
            if lateness > GameWorld.punctualSeconds {
                lateTrains += 1
            }
            if lateness > maxLateness {
                maxLateness = lateness
            }
        }
    }

    var waitingAlongLine: Int64 = 0
    for stationPassenger in w.passengers where stationPassenger.waiting.contains(where: { $0.line == line.id }) {
        for group in stationPassenger.waiting where group.line == line.id {
            waitingAlongLine += group.count
        }
    }

    let level = w.serviceLevel(of: line.id, at: now)
    let headwayMinutes = timetableHeadwayMinutes(for: box, line: line, level: level) ?? -1
    let levelCode: Int64 = switch level {
    case .peak?: 0
    case .offPeak?: 1
    case .low?: 2
    case nil: -1
    }

    let lineRecords = w.lineAccounts?.lines.first { $0.line == line.id }
    let todayTally = aggregateLineTally(records: lineRecords, day: today, includePending: true)
    let yesterdayTally = aggregateLineTally(records: lineRecords, day: today - 1, includePending: false)

    let punctualityPermille: Int64
    if let pToday = todayTally.punctualityPermille {
        punctualityPermille = pToday
    } else if let pPrev = yesterdayTally.punctualityPermille {
        punctualityPermille = pPrev
    } else {
        punctualityPermille = -1
    }

    let isOpenNow = isLineOperatingNow(line, at: now)
    var flags: Int64 = 0
    if line.isRing { flags |= 1 }
    if line.isFreight { flags |= 2 }
    if line.isHighSpeed { flags |= 4 }
    if line.hasRuns { flags |= 8 }
    if isOpenNow { flags |= 16 }

    let values: [Int64] = [
        Int64(line.id.rawValue),
        Int64(line.color?.rgb ?? -1),
        flags,
        Int64(line.stops.count),
        Int64(line.assignedTrains.count),
        activeTrains,
        lateTrains,
        maxLateness,
        headwayMinutes,
        currentRiders,
        waitingAlongLine,
        todayTally.boardings,
        todayTally.fareRevenueCents,
        todayTally.totalCostCents,
        yesterdayTally.boardings,
        yesterdayTally.fareRevenueCents,
        yesterdayTally.totalCostCents,
        punctualityPermille,
        Int64(line.runs.count),
        levelCode,
    ]

    if let out, outCount > 0 {
        let n = min(Int(outCount), values.count)
        for idx in 0..<n {
            out[idx] = values[idx]
        }
    }

    _ = write(line.code?.text ?? "", to: codeOut, capacity: Int(codeCap))
    return Int32(write(line.name, to: nameOut, capacity: Int(nameCap)))
}

/// Writes `lineStopStride` metrics per stop along line `line_index`.
@c(rg_world_line_stops)
public func rg_world_line_stops(
    _ world: UnsafeMutableRawPointer?,
    _ lineIndex: Int32,
    _ out: UnsafeMutablePointer<Int64>?,
    _ outCount: Int32,
    _ maxStops: Int32
) -> Int32 {
    guard let box = WorldBox.from(world), let out, outCount > 0, maxStops > 0 else { return 0 }
    let w = box.world
    let li = Int(lineIndex)
    guard w.lines.indices.contains(li) else { return 0 }
    let line = w.lines[li]

    let stationIndexByID = Dictionary(
        uniqueKeysWithValues: w.stations.enumerated().map { ($0.element.id, Int64($0.offset)) }
    )
    let trainByID = Dictionary(uniqueKeysWithValues: w.trains.map { ($0.id, $0) })
    let lineTrains = line.assignedTrains.compactMap { trainByID[$0] }
    let nowSeconds = w.clock.now.seconds

    let passengerByStation = Dictionary(
        uniqueKeysWithValues: w.passengers.map { ($0.station, $0) }
    )

    let capacityStops = min(Int(maxStops), Int(outCount) / lineStopStride)
    let count = min(line.stops.count, capacityStops)

    for stopPos in 0..<count {
        let stationID = line.stops[stopPos]
        let stationIdx = stationIndexByID[stationID] ?? -1
        let sp = passengerByStation[stationID]
        let waitingTotal = sp?.waitingCount ?? 0
        let waitingForLine = sp?.waiting.filter { $0.line == line.id }.reduce(Int64(0)) { $0 + $1.count } ?? 0

        var trainsAtStop: Int64 = 0
        var soonestEta: Int64 = -1
        for train in lineTrains {
            let lateness = w.lateness(of: train.id) ?? 0
            if let next = nextEtaSeconds(
                for: train,
                to: stationID,
                nowSeconds: nowSeconds,
                latenessSeconds: lateness
            ) {
                if next.atStation {
                    trainsAtStop += 1
                }
                if soonestEta < 0 || next.eta < soonestEta {
                    soonestEta = next.eta
                }
            }
        }

        let otherLines = Int64(w.lines.count { other in
            other.id != line.id && other.stops.contains(stationID)
        })

        let base = stopPos * lineStopStride
        out[base] = stationIdx
        out[base + 1] = waitingForLine
        out[base + 2] = waitingTotal
        out[base + 3] = trainsAtStop
        out[base + 4] = soonestEta
        out[base + 5] = otherLines
    }

    return Int32(count)
}

/// Writes `stationDetailStride` operational metrics and `[sx, sy, sz]` scene coordinates for station `station_index`.
@c(rg_world_station_detail)
public func rg_world_station_detail(
    _ world: UnsafeMutableRawPointer?,
    _ stationIndex: Int32,
    _ out: UnsafeMutablePointer<Int64>?,
    _ outCount: Int32,
    _ sceneXYZOut: UnsafeMutablePointer<Float>?
) -> Int32 {
    guard let box = WorldBox.from(world) else { return 0 }
    let w = box.world
    let si = Int(stationIndex)
    guard w.stations.indices.contains(si) else { return 0 }
    let station = w.stations[si]
    let today = worldDayIndex(w.clock.now.seconds)

    if let sceneXYZOut {
        let positions = stationScenePositions(box)
        let base = si * 3
        if base + 2 < positions.count {
            sceneXYZOut[0] = positions[base]
            sceneXYZOut[1] = positions[base + 1]
            sceneXYZOut[2] = positions[base + 2]
        }
    }

    var kindFlags: Int64 = 0
    if station.isDepot { kindFlags |= 1 }
    if station.isSignal { kindFlags |= 2 }

    let opMode: Int64 = switch station.operationMode {
    case .normalFlow: 0
    case .flowControl: 1
    case .closed: 2
    }

    let platforms = Int64(w.trackPlatforms(of: station.id).count)
    let waiting = w.waitingPassengers(at: station.id).reduce(Int64(0)) { $0 + $1.count }
    let capacity = w.stationCapacity(of: station.id)
    let expansion = Int64(station.expansion?.rawValue ?? 0)
    let commerce = Int64(station.commerce?.rawValue ?? 0)

    let todayFlow = w.stationFlow(station.id, onDay: today)
    let yesterdayFlow = w.stationFlowYesterday(station.id)

    let servingLines = Int64(w.lines.count { line in
        line.stops.contains(station.id) || (station.isDepot && line.depots.contains(station.id))
    })

    let arrivalsCount = Int64(collectStationArrivals(world: w, station: station).count)

    let values: [Int64] = [
        Int64(station.id.rawValue),
        kindFlags,
        opMode,
        platforms,
        waiting,
        capacity,
        expansion,
        commerce,
        station.transferPoints,
        todayFlow?.boarded ?? 0,
        todayFlow?.alighted ?? 0,
        todayFlow?.transferred ?? 0,
        yesterdayFlow.boarded,
        yesterdayFlow.alighted,
        servingLines,
        arrivalsCount,
    ]

    if let out, outCount > 0 {
        let n = min(Int(outCount), values.count)
        for idx in 0..<n {
            out[idx] = values[idx]
        }
    }

    return 1
}

/// Writes indices into `world.lines` for every line calling at (or depoted at) `station_index`.
@c(rg_world_station_lines)
public func rg_world_station_lines(
    _ world: UnsafeMutableRawPointer?,
    _ stationIndex: Int32,
    _ outLineIndices: UnsafeMutablePointer<Int32>?,
    _ maxCount: Int32
) -> Int32 {
    guard let box = WorldBox.from(world), let outLineIndices, maxCount > 0 else { return 0 }
    let w = box.world
    let si = Int(stationIndex)
    guard w.stations.indices.contains(si) else { return 0 }
    let station = w.stations[si]

    var written = 0
    for (lineIdx, line) in w.lines.enumerated() {
        let callsHere = line.stops.contains(station.id)
            || (station.isDepot && line.depots.contains(station.id))
        if callsHere {
            if written >= Int(maxCount) { break }
            outLineIndices[written] = Int32(lineIdx)
            written += 1
        }
    }
    return Int32(written)
}

/// Writes up to `maxArrivals` upcoming train calls at `station_index`, sorted earliest ETA first.
@c(rg_world_station_arrivals)
public func rg_world_station_arrivals(
    _ world: UnsafeMutableRawPointer?,
    _ stationIndex: Int32,
    _ out: UnsafeMutablePointer<Int64>?,
    _ outCount: Int32,
    _ maxArrivals: Int32
) -> Int32 {
    guard let box = WorldBox.from(world), let out, outCount > 0, maxArrivals > 0 else { return 0 }
    let w = box.world
    let si = Int(stationIndex)
    guard w.stations.indices.contains(si) else { return 0 }
    let station = w.stations[si]

    let sorted = collectStationArrivals(world: w, station: station)
    let capacity = min(Int(maxArrivals), Int(outCount) / stationArrivalStride)
    let count = min(sorted.count, capacity)

    for idx in 0..<count {
        let row = sorted[idx]
        let base = idx * stationArrivalStride
        out[base] = row.trainId
        out[base + 1] = row.lineIndex
        out[base + 2] = row.destStationIndex
        out[base + 3] = row.etaSeconds
        out[base + 4] = row.latenessSeconds
        out[base + 5] = row.loadPermille
        out[base + 6] = row.cars
        out[base + 7] = row.isAtStation
    }

    return Int32(count)
}
