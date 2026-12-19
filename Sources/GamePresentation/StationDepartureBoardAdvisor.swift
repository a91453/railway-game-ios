import GameCore

/// Decision 1628. The station's own calls, in game seconds. The corridor
/// engine supplies the board rules, never a substitute timetable.
public struct StationDepartureBoardAdvisor: Equatable, Sendable {
    public struct Row: Identifiable, Equatable, Sendable {
        public let id: String
        public let direction: ShinkansenDirection
        public let service: String
        public let trainNumber: Int
        public let numberText: String
        public let destination: String
        public let departureHHMM: String
        public let scheduledSeconds: Int64
        public let expectedSeconds: Int64
        public let platform: String
        public let status: ShinkansenBoardStatus
        public let statusText: String
    }

    public let station: StationID
    public let title: String
    public let down: String
    public let up: String
    public let empty: String
    private let westbound: [Row]
    private let eastbound: [Row]

    public func rows(_ direction: ShinkansenDirection) -> [Row] {
        direction == .westbound ? westbound : eastbound
    }

    public var initialDirection: ShinkansenDirection {
        westbound.isEmpty && !eastbound.isEmpty ? .eastbound : .westbound
    }

    /// Snapshot the value world on the main actor. Keep the timetable scan,
    /// platform routing and translations off it, with structured cancellation.
    @concurrent public static func snapshot(
        world: GameWorld, station: StationID, region: RegionID?, language: DisplayLanguage
    ) async -> Self? {
        Self(world: world, station: station, region: region, language: language)
    }

    public init?(world: GameWorld, station: StationID, region: RegionID? = nil, language: DisplayLanguage) {
        guard let stop = world.station(id: station), stop.operationMode != .closed,
              !stop.isDepot, !stop.isSignal else { return nil }
        let corridor = world.geoAnchor != nil && region != nil && Self.node(stop.name)?.region == region
        var reader = Reader(world: world, station: station, now: world.clock.now.seconds, corridor: corridor)
        reader.read()
        guard !Task.isCancelled, corridor || reader.highSpeed else { return nil }
        self.station = station
        title = corridor || reader.shinkansen
            ? language.text("Shinkansen departures", "新幹線發車資訊")
            : language.text("High-speed rail departures", "高鐵發車資訊")
        down = language.text("Downbound", "下行")
        up = language.text("Upbound", "上行")
        empty = language.text("No departures in this direction in the next three hours.", "此方向未來三小時沒有班次。")
        let platforms = world.trackPlatforms(of: station)
        westbound = reader.rows(.westbound, platforms: platforms, language: language)
        eastbound = reader.rows(.eastbound, platforms: platforms, language: language)
    }

    /// Decision 1655: cheap pre-check matching ``init?(world:station:region:language:)``
    /// so non-high-speed stations skip background scans as the game clock runs.
    public static func mayApply(world: GameWorld, station: StationID, region: RegionID? = nil) -> Bool {
        guard let stop = world.station(id: station), stop.operationMode != .closed,
              !stop.isDepot, !stop.isSignal else { return false }
        if world.geoAnchor != nil && region != nil && Self.node(stop.name)?.region == region {
            return true
        }
        for line in world.lines where !line.isFreight && line.stops.contains(station) {
            if line.isHighSpeed { return true }
            let real = world.acquisitions.first { $0.line == line.id }?.realLine ?? ""
            if Self.isJapaneseShinkansen(real) || real == RealBranchLine.taiwanHighSpeedRail { return true }
            if line.assignedTrains.contains(where: { id in
                guard let train = world.train(id: id) else { return false }
                return train.type?.isHighSpeed == true && train.execution != nil && !train.isDeadheading
            }) { return true }
        }
        return world.trains.contains { train in
            train.type?.isHighSpeed == true && !train.isDeadheading && train.execution != nil
                && train.timetable.contains(where: { $0.station == station })
                && world.assignedLine(of: train.id) == nil
        }
    }

    private static func isJapaneseShinkansen(_ real: String) -> Bool {
        real.hasPrefix("sanyoshinkansen:") || real.hasPrefix("tokaidoshinkansen:")
            || real.hasPrefix("kyushushinkansen:")
    }

    private static func node(_ name: String) -> ShinkansenCorridorNode? {
        ShinkansenCorridor.nodes.first {
            $0.name.ja == name || $0.name.zhHant == name || $0.name.en == name
        }
    }

    private struct Service {
        let direction: ShinkansenDirection
        let number: Int
        let kind: ShinkansenServiceClass?
        let japanese: Bool
        let express: Bool
    }

    private struct Call {
        let id: String
        let service: Service
        let line: ServiceLine?
        let train: TrainID?
        let previous: StationID?
        let destination: StationID
        let scheduled: Int64
        let expected: Int64
    }

    private struct Reader {
        let world: GameWorld
        let station: StationID
        let now: Int64
        let corridor: Bool
        var shinkansen = false
        var highSpeed = false
        var calls: [Call] = []

        mutating func read() {
            var independent = Set(world.trains.lazy.filter { [station] train in
                train.type?.isHighSpeed == true && !train.isDeadheading && train.execution != nil
                    && train.timetable.contains(where: { $0.station == station })
            }.map(\.id))
            for line in world.lines {
                guard !Task.isCancelled else { return }
                if !independent.isEmpty { independent.subtract(line.assignedTrains) }
                guard !line.isFreight, line.stops.contains(station) else { continue }
                let ids = line.assignedTrains
                let real = world.acquisitions.first { $0.line == line.id }?.realLine ?? ""
                let japanese = StationDepartureBoardAdvisor.isJapaneseShinkansen(real)
                let fast = japanese || line.isHighSpeed || real == RealBranchLine.taiwanHighSpeedRail
                guard fast || ids.contains(where: { id in
                    guard let train = world.train(id: id) else { return false }
                    return train.type?.isHighSpeed == true && train.execution != nil && !train.isDeadheading
                }) else { continue }
                shinkansen = shinkansen || japanese
                highSpeed = true
                let route = Route(line: line, real: real, japanese: japanese || corridor, world: world)
                if fast { readRuns(route) }
                for (index, id) in ids.enumerated() {
                    guard let train = world.train(id: id), !train.isDeadheading,
                          fast || train.type?.isHighSpeed == true else { continue }
                    readTrain(train, route: route, ordinal: index)
                }
            }
            // A player may start a passenger timetable without assigning a line.
            guard !independent.isEmpty else { return }
            for (index, train) in world.trains.enumerated() where independent.contains(train.id) {
                highSpeed = true
                readTrain(train, route: nil, ordinal: index)
            }
        }

        /// Unsent runs only. Keep the service day across midnight, and
        /// never mark an unclaimed or still boarding train as departed.
        mutating func readRuns(_ route: Route) {
            let line = route.line
            let today = max(0, now / GameTime.secondsPerDay)
            for (index, run) in line.runs.enumerated() where line.sends(run) {
                guard !Task.isCancelled else { return }
                let stops = run.calls(stopCount: line.stops.count)
                guard let at = stops.dropLast().firstIndex(where: { line.stops[$0] == station }),
                      let first = run.times.first else { continue }
                for day in max(0, today - 2)...(today + 1) {
                    guard (line.runDays[index] ?? -1) < day,
                          run.days & (1 << StationDemand.weekday(ofDay: day)) != 0,
                          day <= (Int64.max - LineRun.latestSecond) / GameTime.secondsPerDay else { continue }
                    let midnight = day * GameTime.secondsPerDay
                    let late = max(0, now - (midnight + first.departure))
                    let scheduled = midnight + run.times[at].departure
                    guard late <= LineRun.latestDispatch, scheduled <= Int64.max - late,
                          scheduled + late - now <= DepartureBoard.horizonSeconds else { continue }
                    calls.append(Call(
                        id: "r\(line.id.rawValue)|\(day)|\(index)", service: route.services[index],
                        line: line, train: nil, previous: at > 0 ? line.stops[stops[at - 1]] : nil,
                        destination: line.stops[run.to], scheduled: scheduled, expected: scheduled + late))
                }
            }
        }

        mutating func readTrain(_ train: Train, route: Route?, ordinal: Int) {
            guard let execution = train.execution else { return }
            let late = max(0, world.lateness(of: train.id) ?? 0)
            let period = train.timetablePeriod ?? 0
            let sent = route?.sentRun(of: train)
            let timetable = train.timetable
            for at in timetable.indices.dropLast() where timetable[at].station == station {
                guard let trip = train.trip(leaving: at) else { continue }
                let down = route.map {
                    ($0.line.direction(of: train, leavingStopAt: at) == .outbound) == $0.outboundIsDown
                } ?? (trip.lowerBound == 0)
                let direction: ShinkansenDirection = down ? .westbound : .eastbound
                let service = sent?.service ?? Service(
                    direction: direction, number: Self.number(ordinal, direction), kind: nil,
                    japanese: route?.japanese ?? corridor, express: false)
                let base = timetable[at].departure.seconds
                let firstCycle = execution.cycle
                let cycles = period > 0 ? DepartureBoard.rowsPerDirection : 0
                for offset in 0...cycles {
                    guard firstCycle <= Int64.max - Int64(offset) else { break }
                    let cycle = firstCycle + Int64(offset)
                    guard period == 0 || cycle <= (Int64.max - base) / period else { break }
                    let planned = base + cycle * period
                    // A late dispatch may already have pushed the live timetable forward.
                    let scheduled = sent.map { $0.midnight + $0.run.times[at].departure } ?? planned
                    let expected: Int64
                    if offset == 0 && at < execution.stop {
                        guard at == execution.stop - 1, let left = train.times?.departure,
                              now - left.seconds <= ShinkansenDepartureBoardEngine.departedGraceSeconds else { continue }
                        expected = left.seconds
                    } else {
                        guard planned <= Int64.max - late else { break }
                        expected = max(now, planned + late)
                        guard expected - now <= DepartureBoard.horizonSeconds else { break }
                    }
                    calls.append(Call(
                        id: sent?.id ?? "t\(train.id.rawValue)|\(cycle)|\(at)", service: service,
                        line: route?.line, train: train.id, previous: at > 0 ? timetable[at - 1].station : nil,
                        destination: timetable[trip.upperBound].station, scheduled: scheduled, expected: expected))
                }
            }
        }

        static func number(_ ordinal: Int, _ direction: ShinkansenDirection) -> Int {
            ordinal * 2 + 2 - direction.trainNumberParity
        }

        func rows(_ direction: ShinkansenDirection, platforms: [TrackPlatform], language: DisplayLanguage) -> [Row] {
            let ordered = calls.filter { $0.service.direction == direction }.sorted {
                ($0.expected, $0.service.number, $0.id) < ($1.expected, $1.service.number, $1.id)
            }
            var seen = Set<TrainID>()
            return ordered.prefix(DepartureBoard.rowsPerDirection).map { call in
                let next = call.expected >= now && (call.train.map { seen.insert($0).inserted } ?? false)
                let platform = platformNumber(call, routed: next, platforms: platforms)
                let destination = world.station(id: call.destination)?.name ?? ""
                return row(call: call, destination: destination, platform: platform, now: now, language: language)
            }
        }

        func platformNumber(_ call: Call, routed: Bool, platforms: [TrackPlatform]) -> Int? {
            if platforms.count == 1 { return 1 }
            if routed, let train = call.train,
               let track = Map3DNextDeparture.routedPlatform(of: train, at: station, in: world),
               let index = platforms.firstIndex(of: track) { return index + 1 }
            guard let line = call.line, let previous = call.previous else { return nil }
            let preferences = line.routePreferences + line.patterns.flatMap(\.routePreferences)
            guard let route = preferences.first(where: {
                line.stops.indices.contains($0.from) && line.stops.indices.contains($0.to)
                    && line.stops[$0.from] == previous && line.stops[$0.to] == station && platforms.contains($0.platform)
            }) else { return nil }
            return platforms.firstIndex(of: route.platform).map { $0 + 1 }
        }
    }

    /// LineRun stores no public train number. Number each pattern in both
    /// directions before filtering by station, day, dispatch or time.
    private struct Route {
        let line: ServiceLine
        let japanese: Bool
        let outboundIsDown: Bool
        let services: [Service]

        init(line: ServiceLine, real: String, japanese: Bool, world: GameWorld) {
            self.line = line
            self.japanese = japanese
            let indices = japanese ? line.stops.compactMap { id in
                world.station(id: id).flatMap { node($0.name) }.flatMap { ShinkansenCorridor.index(of: $0.id) }
            } : []
            let down: Bool
            if let first = indices.first, let last = indices.last, first != last {
                down = first < last
            } else {
                down = real != ShinkansenThroughRuns.realLineID && real != KansaiShinkansenThroughRuns.realLineID
                    && real != "sanyoshinkansen:SY"
            }
            outboundIsDown = down
            var counts: [ShinkansenDirection: [ShinkansenServiceClass: Int]] = [:]
            services = line.runs.enumerated().map { index, run in
                let direction: ShinkansenDirection = run.isOutbound == down ? .westbound : .eastbound
                if japanese, let kind = Self.kind(real: real, stops: line.stops.count, run: run) {
                    let ordinal = counts[direction]?[kind] ?? 0
                    counts[direction, default: [:]][kind] = ordinal + 1
                    if let number = Self.number(for: kind, ordinal: ordinal, direction: direction) {
                        return Service(direction: direction, number: number, kind: kind, japanese: true, express: false)
                    }
                }
                return Service(direction: direction, number: Reader.number(index, direction), kind: nil,
                               japanese: japanese, express: !run.passes.isEmpty || run.lane == .express)
            }
        }

        // Only identify patterns unambiguous in the game's Sanyo and
        // through schedules. A partial route keeps its actual terminus.
        static func kind(real: String, stops: Int, run: LineRun) -> ShinkansenServiceClass? {
            guard run.way == nil, abs(run.to - run.from) == stops - 1 else { return nil }
            let calls = run.isOutbound ? run.calls : Array(run.calls.reversed())
            return switch (real, stops, calls) {
            case ("sanyoshinkansen:SY", 7, [0, 1, 2, 3, 4, 5, 6]): .kodama
            case ("sanyoshinkansen:SY", 7, [0, 1, 4, 6]): .nozomi
            case (ShinkansenThroughRuns.realLineID, 5, [0, 3, 4]),
                 (ShinkansenThroughRuns.realLineID, 13, [0, 5, 11, 12]),
                 (ShinkansenThroughRuns.realLineID, 13, [0, 1, 5, 9, 11, 12]): .mizuho
            case (ShinkansenThroughRuns.realLineID, 5, [0, 1, 2, 3, 4]),
                 (ShinkansenThroughRuns.realLineID, 13, [0, 1, 5, 9, 10, 11, 12]),
                 (ShinkansenThroughRuns.realLineID, 13, [0, 1, 2, 3, 4, 5, 9, 10, 11, 12]): .sakura
            default: nil
            }
        }

        static func number(for kind: ShinkansenServiceClass, ordinal: Int, direction: ShinkansenDirection) -> Int? {
            guard let template = ShinkansenTrainTemplate.all.first(where: {
                $0.serviceClass == kind && $0.stopIDs.contains("hakata")
            }) else { return nil }
            var remaining = ordinal
            for range in template.numberRanges {
                for number in range where ShinkansenDepartureBoardEngine.validateTrainNumberParity(
                    trainNumber: number, direction: direction) {
                    if remaining == 0 { return number }
                    remaining -= 1
                }
            }
            return nil
        }

        /// Dispatch can move the first departure. Match the sent day and
        /// terminal arrival, which normally stay fixed, to retain the number.
        func sentRun(of train: Train) -> (service: Service, run: LineRun, midnight: Int64, id: String)? {
            guard let first = train.timetable.first, let last = train.timetable.last else { return nil }
            for (index, run) in line.runs.enumerated() {
                guard let day = line.runDays[index], day <= (Int64.max - LineRun.latestSecond) / GameTime.secondsPerDay,
                      let end = run.times.last,
                      line.stops[run.from] == first.station, line.stops[run.to] == last.station,
                      run.times.count == train.timetable.count,
                      last.arrival.seconds - end.arrival == day * GameTime.secondsPerDay else { continue }
                let calls = run.calls(stopCount: line.stops.count)
                guard zip(calls, train.timetable).allSatisfy({ line.stops[$0] == $1.station }) else { continue }
                return (services[index], run, day * GameTime.secondsPerDay, "r\(line.id.rawValue)|\(day)|\(index)")
            }
            return nil
        }
    }

    private static func row(
        call: Call, destination: String, platform: Int?, now: Int64, language: DisplayLanguage
    ) -> Row {
        let locale: ShinkansenBoardLanguage = switch language {
        case .english: .en
        case .traditionalChinese: .zhHant
        case .japanese: .ja
        }
        let timing = ShinkansenDepartureBoardEngine.departure(
            scheduled: Int(call.scheduled), expected: Int(call.expected), nowSeconds: Int(now))
        let statusText: String
        switch timing.status {
        case .delayed(let minutes):
            statusText = language.text("Delayed +\(minutes) min", "誤點 +\(minutes) 分")
        case .departing:
            statusText = language.text("Departing soon", "即將發車")
        case .departed, .onTime:
            statusText = timing.status.badge(in: locale)
        }
        let service = call.service
        let name: String
        if let kind = service.kind {
            name = kind.names.text(in: locale)
        } else if service.express {
            name = language.text("Express", "快車")
        } else {
            name = service.japanese ? language.text("Shinkansen", "新幹線") : language.text("High-speed", "高鐵")
        }
        let number = String(service.number)
        let suffix = ShinkansenBoardLexicon.trainNumberSuffix.text(in: locale)
        let terminal = service.japanese ? node(destination)?.name.text(in: locale) ?? destination : destination
        return Row(id: call.id, direction: service.direction, service: name, trainNumber: service.number,
                   numberText: suffix.isEmpty ? number : "\(number) \(suffix)",
                   destination: language.text("To \(terminal)", "往 \(terminal)"),
                   departureHHMM: timing.hhmm, scheduledSeconds: call.scheduled, expectedSeconds: call.expected,
                   platform: platform.map { language.text("Platform \($0)", "第 \($0) 月台") }
                       ?? language.text("Platform pending", "月台未定"),
                   status: timing.status, statusText: statusText)
    }
}
