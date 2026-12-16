import GameCore

/// Decision 1622. A forecast for one passenger line, never a dispatch command.
public struct StationHolidayAdvisory: Equatable, Sendable {
    public let title: String
    public let service: String
    public let operations: String
}

public enum StationHolidayOperationsAdvisor {
    private typealias Engine = MultiRegionHolidayMultiplierEngine
    private typealias Registry = MultiRegionHolidayMultiplierRegistry

    /// One direction over the service day. Empty section times mean double track.
    struct Service: Sendable {
        let name: String
        let serviceClass: MultiRegionHolidayServiceClass
        let baseTrains: Int
        let firstMinute: Int
        let lastMinute: Int
        let singleTrackSeconds: [Int]
        let spareConsists: Int
        let turnbackSlots: Int
        let loadPermille: Int
        let stops: Int
    }

    public static func advisory(world: GameWorld, station: StationID, language: DisplayLanguage) -> StationHolidayAdvisory? {
        guard !Task.isCancelled, let map = RailDiscoveryRegion.detect(for: world),
              let region = region(for: map),
              world.station(id: station)?.operationMode.allowsService == true else { return nil }
        let today = world.clock.now.date
        // The map owns the forecast even if disruptions are off or set to
        // another country. Only the local value used for calendar queries changes.
        var calendar = world
        if calendar.disruptions?.country != map.countryCode {
            calendar.setDisruptions(Disruptions(level: .standard, country: map.countryCode))
        }
        let holidays = calendar.holidays(from: today.day, through: today.day + GameWorld.holidayNotice + 1)
        guard let event = event(region: region, today: today, holidays: holidays),
              let service = primaryService(in: world, at: station) else { return nil }
        return advisory(event: event, service: service, language: language)
    }

    static func region(for map: RailDiscoveryRegion) -> MultiRegionHolidayRegion? {
        switch map {
        case .taiwan: .taiwan
        case .hongKong: .hongKong
        case .kansai: .kansai
        case .kyushu: .tokyo // 1527's Japanese intercity travel profile.
        case .rovaniemi: nil
        }
    }

    struct Event {
        enum Occasion {
            case holiday(HolidayKind), newYearsEve, lunarEve, obon, weekend

            func title(_ language: DisplayLanguage) -> String {
                switch self {
                case .holiday(let kind): kind.title(in: language)
                case .newYearsEve: language.holidayText("跨年", "New Year’s Eve", "大晦日")
                case .lunarEve: language.holidayText("除夕", "Lunar New Year’s Eve", "旧正月の大晦日")
                case .obon: language.holidayText("盂蘭盆節", "Obon", "お盆")
                case .weekend: language.holidayText("週末", "Weekend", "週末")
                }
            }
        }

        let region: MultiRegionHolidayRegion
        let mode: MultiRegionHolidayMode
        let occasion: Occasion
        let daysAhead: Int64
    }

    /// GameCore supplies the movable Taiwan runs, including substitute days.
    /// Look one extra day into Hong Kong's calendar to find the lunar eve.
    static func event(region: MultiRegionHolidayRegion, today: GameDate, holidays: [HolidayRun]) -> Event? {
        for offset in 0...GameWorld.holidayNotice {
            let day = today.day + offset
            let date = GameCalendar.date(ofDay: day)
            let run = holidays.lazy.filter { $0.isActive(onDay: day) }.max { $0.boost < $1.boost }
            let mode: MultiRegionHolidayMode
            let occasion: Event.Occasion
            if date.month == 12 && date.day == 31 {
                occasion = .newYearsEve
                switch region {
                case .taiwan: mode = .twThreeDayHoliday
                case .hongKong: mode = .hkLunarNewYearOvernight
                case .tokyo: mode = .tokyoMajorEventSurge
                case .kansai: mode = .kansaiShogatsuFestival
                }
            } else if region == .hongKong && holidays.contains(where: { $0.holiday.kind == .springFestival && $0.start == day + 1 }) {
                occasion = .lunarEve
                mode = .hkLunarNewYearOvernight
            } else if (region == .tokyo || region == .kansai) && date.month == 8 && (13...16).contains(date.day) {
                occasion = .obon
                mode = region == .tokyo ? .tokyoObonGoldenWeek : .weekendRegular
            } else if let run {
                let kind = run.holiday.kind
                occasion = .holiday(kind)
                switch (region, kind) {
                case (.taiwan, .springFestival): mode = .twLunarNewYear
                case (.taiwan, _): mode = .twThreeDayHoliday
                case (.hongKong, .springFestival) where day == run.start: mode = .hkLunarNewYearOvernight
                case (.hongKong, .midAutumn): mode = .hkLunarNewYearOvernight
                case (.tokyo, .goldenWeek), (.tokyo, .newYear): mode = .tokyoObonGoldenWeek
                case (.kansai, .newYear): mode = .kansaiShogatsuFestival
                default: mode = .weekendRegular
                }
            } else if offset == 0 && StationDemand.isWeekend(day: day) {
                occasion = .weekend
                mode = .weekendRegular
            } else {
                continue
            }
            guard Engine.modeApplies(mode, in: region) else { continue }
            return Event(region: region, mode: mode, occasion: occasion, daysAhead: offset)
        }
        return nil
    }

    static func advisory(event: Event, service: Service, language: DisplayLanguage) -> StationHolidayAdvisory? {
        let input = MultiRegionHolidayCaseInput(
            region: event.region, mode: event.mode, serviceClass: service.serviceClass,
            trackKind: service.singleTrackSeconds.isEmpty ? .doubleTrack : .singleTrack,
            signalledHeadwaySec: Int(ServiceLine.minimumHeadwayMinutes * GameTime.secondsPerMinute),
            singleTrackSectionRunSec: service.singleTrackSeconds,
            windowSec: (service.lastMinute - service.firstMinute) * 60,
            baseTrains: service.baseTrains, baseLoadPermille: service.loadPermille,
            spareConsistsAvailable: service.spareConsists, neighborLoanConsists: 0,
            terminalTurnbackSlots: service.turnbackSlots, affectedStops: service.stops,
            lastTrainMinute: service.lastMinute, firstTrainMinute: service.firstMinute
        )
        // evaluate returns the audited key=value record, not a public result type.
        // Require all displayed fields. Never show an error or raw engine token.
        var fields: [Substring: Substring] = [:]
        for token in Engine.evaluate(input).split(separator: " ") {
            let pair = token.split(separator: "=", maxSplits: 1)
            if pair.count == 2 { fields[pair[0]] = pair[1] }
        }
        guard let rule = Registry.modeRule(event.mode),
              let multiplier = fields["ridership"].flatMap({ Int($0) }),
              let planned = fields["planned"].flatMap({ Int($0) }),
              let requested = fields["requested"].flatMap({ Int($0) }),
              let granted = fields["granted"].flatMap({ Int($0) }),
              let limit = fields["bottleneck"].flatMap({ MultiRegionHolidayBottleneck(rawValue: String($0)) }),
              let dwell = fields["dwell"].flatMap({ Int($0.dropLast()) }),
              let window = fields["window"].flatMap({ Int($0) }) else { return nil }

        let days = event.daysAhead
        let when = days == 0 ? language.holidayText("今日生效", "Today", "本日適用")
            : language.holidayText("\(days) 天後預告", days == 1 ? "In 1 day" : "In \(days) days", "\(days)日後の予告")
        let fraction = (multiplier % 1_000) / 10
        let factor = "\(multiplier / 1_000).\(fraction < 10 ? "0" : "")\(fraction)×"
        let trips = language.holidayText("旅客量 \(factor)", "Ridership \(factor)", "利用者数 \(factor)")
        let title = "\(event.occasion.title(language)) · \(when) · \(trips)"
        let base = language.holidayText("預估單向 \(planned) 班", planned == 1 ? "About 1 train each way" : "About \(planned) trains each way",
                                        "片道\(planned)本の見込み")
        var plan = "\(service.name) · \(base)"
        if requested > 0 {
            plan += language.holidayText("，建議加班 +\(requested) 班", ", suggested extras +\(requested)", "、増発案 +\(requested)本")
        }
        let reason: String?
        switch limit {
        case .demandMet: reason = nil
        case .blockHeadway: reason = language.holidayText("閉塞間隔", "block headway", "閉塞間隔")
        case .turnbackSlots: reason = language.holidayText("折返股道", "turnback tracks", "折り返し線")
        case .spareConsists: reason = language.holidayText("備用編組", "spare trains", "予備編成")
        }
        if let reason {
            plan += language.holidayText("（\(reason)上限 +\(granted) 班）", " (max +\(granted), \(reason))", "（\(reason)の上限 +\(granted)本）")
        }
        var details: [String] = []
        if dwell > 0 {
            details.append(language.holidayText("停站 +\(dwell) 秒", "Dwell +\(dwell) s", "停車 +\(dwell)秒"))
        }
        let delay = Int(GameTime.minutesPerDay) + service.firstMinute - window - service.lastMinute
        if rule.overnightPolicy == .overnightLoop {
            details.append(language.holidayText("跨夜運轉至首班車", "Overnight until first train", "始発まで終夜運転"))
        } else if delay > 0 {
            details.append(language.holidayText("延後收班 \(delay) 分", "Last train \(delay) min later", "終電を\(delay)分繰り下げ"))
        } else {
            details.append(language.holidayText("照常收班", "Usual last train", "終電は通常通り"))
        }
        return StationHolidayAdvisory(title: title, service: plan, operations: details.joined(separator: " · "))
    }
}

private extension DisplayLanguage {
    func holidayText(_ chinese: String, _ english: String, _ japanese: String) -> String {
        switch self {
        case .traditionalChinese: chinese
        case .english: english
        case .japanese: japanese
        }
    }
}

private extension StationHolidayOperationsAdvisor {
    struct Schedule {
        let line: ServiceLine
        let trains: [TrainID]
        let runs: Int
        let first: Int
        let last: Int
        let spare: Int
        let journey: LineJourney?
    }

    static func primaryService(in world: GameWorld, at station: StationID) -> Service? {
        let schedules = world.lines.lazy.filter { !$0.isFreight && $0.stops.contains(station) }.compactMap { line in
            line.hasRuns ? timetable(line, at: station) : regular(line, at: station, in: world)
        }
        guard let schedule = schedules.max(by: {
            $0.runs == $1.runs ? $0.line.id > $1.line.id : $0.runs < $1.runs
        }) else { return nil }
        let line = schedule.line
        guard !Task.isCancelled, let start = line.stops.first, let end = line.stops.last else { return nil }
        let tracks = TrainDiagram.singleTrackSections(of: line.id, in: world)
        var seconds: [Int] = []
        if tracks.contains(true) {
            let journey = schedule.journey ?? world.lineJourney(line.id)
            for leg in journey?.legs ?? [] {
                let index = line.isRing && leg.to == 0 ? tracks.count - 1 : min(leg.from, leg.to)
                if tracks.indices.contains(index), tracks[index] { seconds.append(max(1, Int(leg.seconds))) }
            }
            // When the full journey cannot be routed, retain the single-track floor.
            if seconds.isEmpty { seconds = [1] }
        }
        let firstType = schedule.trains.first.flatMap { world.train(id: $0)?.type }
        let today = world.clock.now.date.day
        let previous = world.lineDays(line.id).last {
            $0.day < today && $0.tally.departures > 0 && !StationDemand.isWeekend(day: $0.day) && world.holiday(onDay: $0.day) == nil
        }
        return Service(
            name: line.name, serviceClass: serviceClass(type: firstType, highSpeed: line.isHighSpeed),
            baseTrains: schedule.runs, firstMinute: schedule.first, lastMinute: schedule.last,
            singleTrackSeconds: seconds, spareConsists: schedule.spare,
            turnbackSlots: min(world.trackPlatforms(of: start).count, world.trackPlatforms(of: end).count),
            loadPermille: Int(min(previous?.tally.peakLoad ?? 900, Train.loadLimits.upperBound)), stops: line.stops.count
        )
    }

    /// Use the busiest ordinary weekday, or a weekend for a weekend-only line.
    /// Count only trains that call here, but reserve stock for the entire line.
    static func timetable(_ line: ServiceLine, at station: StationID) -> Schedule? {
        guard !line.trains.isEmpty, let stop = line.stops.firstIndex(of: station) else { return nil }
        var outbound = [Int](repeating: 0, count: 7)
        var inbound = outbound
        for run in line.runs where line.sends(run) && run.calls(stopCount: line.stops.count).contains(stop) {
            for day in 0...6 where run.days & (1 << day) != 0 {
                if run.isOutbound { outbound[day] += 1 } else { inbound[day] += 1 }
            }
        }
        func count(_ day: Int) -> Int { max(outbound[day], inbound[day]) }
        var day = 1
        for candidate in 2...5 where count(candidate) > count(day) { day = candidate }
        if count(day) == 0 { day = count(6) > count(0) ? 6 : 0 }
        guard count(day) > 0 else { return nil }
        var changes: [(time: Int64, delta: Int)] = []
        for run in line.runs where line.sends(run) && run.days & (1 << day) != 0 {
            if let start = run.times.first, let end = run.times.last {
                changes.append((start.departure, 1))
                changes.append((end.arrival, -1))
            }
        }
        changes.sort { $0.time == $1.time ? $0.delta < $1.delta : $0.time < $1.time }
        guard let start = changes.first, let end = changes.last else { return nil }
        var active = 0, peak = 0
        for change in changes {
            active += change.delta
            peak = max(peak, active)
        }
        let shift = start.time >= GameTime.secondsPerDay ? GameTime.secondsPerDay : 0
        let first = Int((start.time - shift) / 60)
        let last = Int((end.time - shift) / 60)
        return Schedule(line: line, trains: line.trains, runs: count(day), first: first, last: max(first + 1, last),
                        spare: max(0, line.trains.count - peak), journey: nil)
    }

    /// Turn the service bands into one-way departures. An assigned consist
    /// can make several trips in one day. Patterns skipping this stop do not count.
    static func regular(_ line: ServiceLine, at station: StationID, in world: GameWorld) -> Schedule? {
        let first: Int, last: Int
        switch line.window {
        case .allDay: (first, last) = (0, 1440)
        case .hours(let open, let close): (first, last) = (open, close)
        }
        let bands = world.serviceDay.bands
        var runs = 0, spare = 0
        var trains: [TrainID] = []
        var journey: LineJourney?
        let services: [Int?] = [nil] + line.patterns.indices.map { $0 }
        for index in services {
            guard !Task.isCancelled else { return nil }
            let pattern = index.map { line.patterns[$0] }
            if let pattern, !pattern.calls.contains(where: { line.stops[$0] == station }) { continue }
            let fleet = pattern?.trains ?? line.trains
            guard !fleet.isEmpty, let trip = world.lineJourney(line.id, pattern: index) else { continue }
            if index == nil { journey = trip }
            let roundTrip = max(1, Int(trip.roundTripMinutes))
            let counts = pattern?.trainsInService ?? line.trainsInService
            let targets = pattern?.targetHeadways ?? line.targetHeadways
            var peak = 0
            for offset in stride(from: 0, to: last, by: 1440) {
                for i in bands.indices {
                    let start = max(first, offset + bands[i].start)
                    let end = min(last, offset + (i + 1 < bands.count ? bands[i + 1].start : 1440))
                    guard end > start else { continue }
                    let level = bands[i].level
                    let target = targets[level].map { Int($0) }
                    let directions = line.isRing ? 2 : 1
                    let needed = target.map { Engine.ceilDiv(roundTrip, $0) * directions } ?? counts[level]
                    let maximum = max(1, roundTrip / Int(ServiceLine.minimumHeadwayMinutes)) * directions
                    let active = min(needed, fleet.count, maximum)
                    guard active > 0 else { continue }
                    peak = max(peak, active)
                    let oneWay = line.isRing ? Engine.ceilDiv(active, 2) : active
                    let interval = max(Int(ServiceLine.minimumHeadwayMinutes), target ?? 0, Engine.ceilDiv(roundTrip, oneWay))
                    runs += Engine.ceilDiv(end - start, interval)
                }
            }
            if peak > 0 {
                trains += fleet
                spare += fleet.count - peak
            }
        }
        guard runs > 0 else { return nil }
        return Schedule(line: line, trains: trains, runs: runs, first: first, last: last, spare: spare, journey: journey)
    }
}

extension StationHolidayOperationsAdvisor {
    static func serviceClass(type: TrainType?, highSpeed: Bool) -> MultiRegionHolidayServiceClass {
        if highSpeed || type?.isHighSpeed == true { return .highSpeedRail }
        guard let type else { return .commuterLocal }
        if type.trackSystem.isGuideway || type == .apm { return .openAirLightRail }
        if type.family == .metro { return .urbanMetro }
        if type.family == .railway && type.fareClass > Train.standardFareClass { return .conventionalLimitedExpress }
        return .commuterLocal
    }
}
