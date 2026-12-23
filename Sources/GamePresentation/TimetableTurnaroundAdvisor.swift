import GameCore

/// Decision 1621. The minimum and its breakdown describe normal work.
/// The decision also tries a standby driver and a shorter clean if needed.
public struct TimetableTurnaroundSummary: Equatable, Sendable {
    public let decision: TurnaroundDecisionResult
    public let minimumSec: Int
    public let relaySavingSec: Int
    public let title: String
    public let statusText: String
    public let conclusion: String
    public let windowText: String
    public let minimumText: String
    public let clearanceText: String
    public let parallelText: String
    public let relayText: String
}

public enum TimetableTurnaroundAdvisor {
    private typealias Engine = TerminusTurnaroundCrewEngine
    private typealias Spec = TerminusTurnaroundCrewSpec

    public static func stockClass(for type: TrainType?) -> TerminusTurnaroundStockClass {
        guard let type else { return .urbanCommuter }
        switch type.spec.family {
        case .metro, .special: return .urbanCommuter
        case .highSpeed: return .limitedExpress // 1543's team clean, no separate high-speed profile.
        case .railway:
            switch type {
            case .keikyuNew1000, .jrEastCommuter: return .urbanCommuter
            case .emu800, .dr1000, .alishan, .steam: return .traLocal
            default: return .traReserved
            }
        }
    }

    public static func summary(
        world: GameWorld, trainID: TrainID, language: DisplayLanguage
    ) -> TimetableTurnaroundSummary? {
        guard let train = world.train(id: trainID), !train.isDeadheading else { return nil }
        let line = world.assignedLine(of: trainID).flatMap { world.line(id: $0) }
        guard line?.isRing != true, line?.isFreight != true else { return nil }

        // Assignment does not erase an older personal timetable.
        let stops = line != nil && train.execution == nil ? [] : train.timetable
        let next = train.execution?.stop ?? 0
        // Skip a dispatch reversal and signal-only switchbacks.
        let turn = stops.indices.dropFirst(max(next, line == nil ? 0 : 1)).first { index in
            let stop = stops[index]
            return stop.reverses && world.station(id: stop.station)?.isSignal != true
        }
        let index = turn ?? stops.indices.last
        let call = index.map { stops[$0] }
        let station: StationID
        if let call {
            station = call.station
        } else if let line {
            let pattern = world.assignedPattern(of: trainID)
            guard let end = pattern.flatMap({ line.patterns[$0].calls.last }) ?? line.stops.indices.last else { return nil }
            station = line.stops[end]
        } else {
            return nil
        }
        guard let terminal = world.station(id: station), !terminal.isDepot, !terminal.isSignal else { return nil }

        let dwell: Int64
        if let call {
            let (seconds, overflow) = call.departure.seconds.subtractingReportingOverflow(call.arrival.seconds)
            guard !overflow else { return nil }
            dwell = seconds
        } else {
            dwell = 0
        }
        let scheduled: Int64
        let estimated: Bool
        if let line, dwell == 0 {
            // LineJourney ends with a zero dwell. Mirror terminalDwellSeconds
            // without routing a journey on each tick of the editor.
            scheduled = max(ServiceLine.terminalDwellMinutes * GameTime.secondsPerMinute, world.dwellSeconds(of: line))
            estimated = true
        } else {
            scheduled = dwell
            estimated = turn == nil
        }

        let delay: Int64
        let actual: TrackPlatform?
        if case .waitingAtStop(let current, let cycle)? = train.execution, current == index,
           let call, let times = train.times {
            // lateness(of:) measures departure while waiting. Use arrival here,
            // including the shift of a repeating timetable's current cycle.
            guard let difference = arrivalDelay(actual: times.arrival.seconds, scheduled: call.arrival.seconds,
                                                cycle: cycle, period: train.timetablePeriod) else { return nil }
            delay = difference
            actual = world.trackPlatformsAlongWholeTrain(trainID).first { $0.station == station }
        } else {
            delay = world.lateness(of: trainID) ?? 0
            actual = nil
        }
        let platform = actual?.length ?? world.trackPlatforms(of: station).lazy.map(\.length).max() ?? 0
        return summary(type: train.type, cars: train.cars, scheduledTurnaroundSec: Int(clamping: scheduled),
                       arrivalDelaySec: Int(clamping: delay),
                       platformLengthM: Int(clamping: platform / WorldCoordinate.unitsPerMetre),
                       language: language, stationName: terminal.name, estimated: estimated)
    }

    static func arrivalDelay(actual: Int64, scheduled: Int64, cycle: Int64, period: Int64?) -> Int64? {
        let (shift, shiftOverflow) = cycle.multipliedReportingOverflow(by: period ?? 0)
        guard !shiftOverflow else { return nil }
        let (due, dueOverflow) = scheduled.addingReportingOverflow(shift)
        guard !dueOverflow else { return nil }
        let (delay, delayOverflow) = actual.subtractingReportingOverflow(due)
        return delayOverflow ? nil : delay
    }

    /// A what-if for one arrival, without dispatching a driver or changing the timetable.
    public static func summary(
        type: TrainType?, cars: Int, scheduledTurnaroundSec: Int, arrivalDelaySec: Int,
        platformLengthM: Int, language: DisplayLanguage, stationName: String = "", estimated: Bool = false
    ) -> TimetableTurnaroundSummary? {
        guard (Train.minimumCars...Train.maximumCars).contains(cars), scheduledTurnaroundSec >= 0 else { return nil }
        let stock = stockClass(for: type)
        let profile = Spec.profile(for: stock)
        let length = Engine.trainLengthM(cars: cars, stockClass: stock)
        let walk = Engine.sameDriverEndChangeSec(trainLengthM: length)
        let minimum = Engine.requiredTurnaroundSec(deboardClearanceSec: profile.deboardClearanceSec,
                                                   endChangeSec: walk, cabinTurnaroundSec: profile.cabinFullSec)
        let saving = Engine.relaySavingSec(trainLengthM: length)
        // A timetable may extend to Int64.max. Both the window and the
        // worst-case outbound delay (minimum minus window) must fit.
        let (available, overflow) = scheduledTurnaroundSec.subtractingReportingOverflow(arrivalDelaySec)
        guard !overflow, available >= minimum - Int.max else { return nil }
        let decision = Engine.evaluate(TerminusTurnaroundInput(
            stockClass: stock, cars: cars, platformLengthM: platformLengthM,
            scheduledTurnaroundSec: scheduledTurnaroundSec, arrivalDelaySec: arrivalDelaySec,
            endChangePlan: .sameDriverWalk, standbyRelayCrew: 1, crewOnDutySec: 0, returnRunSec: 0,
            reliefCrewEtaSec: nil, faultHoldSec: 0, platformHoldLimitSec: .max,
            pocketSidingFree: false, reserveCars: 0
        ))

        func words(_ en: String, _ zh: String, _ ja: String) -> String {
            switch language {
            case .english: en
            case .traditionalChinese: zh
            case .japanese: ja
            }
        }
        func time(_ seconds: Int) -> String {
            durationText(seconds: Int64(seconds), in: language)
        }
        let status: String
        let conclusion: String
        let relay = decision.flags.contains(.crewRelaySwap) || decision.flags.contains(.crewReliefAssigned)
        let shorter = decision.flags.contains(.minorCleaningSkipped)
        let required = time(decision.requiredTurnaroundSec)
        switch decision.statusCode {
        case .onTime:
            status = words("Enough time", "餘裕足夠", "折り返し可能")
            let margin = time(available - minimum)
            conclusion = words("Time to spare · \(margin)", "折返餘裕 \(margin)", "余裕時間 \(margin)")
        case .recovered:
            status = words("Tight turnaround", "折返緊迫", "折り返し時間が短い")
            if relay {
                conclusion = words("With a relay driver, \(required) is enough.",
                                   "建議接力換班，\(required) 可準點折返。", "運転士を交代すれば \(required) で折り返せます。")
            } else {
                conclusion = words("A shorter clean allows a \(required) turnaround.",
                                   "建議縮短客室整備，\(required) 可準點折返。", "車内整備を短縮すれば \(required) で折り返せます。")
            }
        case .delayedOutbound:
            let minutes = (decision.outboundDelaySec - 1) / 60 + 1
            status = words("Return expected \(minutes) min late", "預估回程誤點 \(minutes) 分", "折り返し列車は約 \(minutes) 分遅れの見込み")
            if relay {
                conclusion = words("Even with a relay driver, allow \(required).",
                                   "即使接力換班仍需 \(required)。", "運転士を交代しても \(required) 必要です。")
            } else if shorter {
                conclusion = words("Even with a shorter clean, allow \(required).",
                                   "即使縮短客室整備仍需 \(required)。", "車内整備を短縮しても \(required) 必要です。")
            } else {
                conclusion = words("Allow more time or use a spare train.",
                                   "建議延長停留或改派備用編組。", "停車時間を延ばすか、予備編成を手配してください。")
            }
        case .reserveSubstituted, .returnRunCancelled:
            status = words("Return at risk", "回程有停駛風險", "折り返し運休のおそれ")
            conclusion = words("Consider a spare train.", "建議改派備用編組。", "予備編成の手配を検討してください。")
        case .rejected:
            if decision.flags.contains(.trainLongerThanPlatform) {
                status = words("Platform too short", "列車超過月台長度", "ホーム有効長不足")
                conclusion = words("Train \(length) m · Platform \(platformLengthM) m",
                                   "列車 \(length) 公尺 · 月台 \(platformLengthM) 公尺",
                                   "列車 \(length) m・ホーム \(platformLengthM) m")
            } else {
                status = words("No platform", "終點站沒有月台", "終着駅にホームがありません")
                conclusion = words("Provide a platform at least \(length) m long.",
                                   "需要至少 \(length) 公尺的月台。", "\(length) m 以上のホームが必要です。")
            }
        }

        let title = words("Terminus turnaround", "終點站折返整備", "終着駅での折り返し整備")
        let source = estimated ? words("Estimated stop", "估算停留", "想定停車時間") : words("Scheduled stop", "排定停留", "所定停車時間")
        var window = "\(source) \(time(scheduledTurnaroundSec))"
        if arrivalDelaySec != 0 {
            let difference = time(abs(arrivalDelaySec))
            let arrival = arrivalDelaySec > 0
                ? words("\(difference) late", "晚到 \(difference)", "\(difference)遅着")
                : words("\(difference) early", "早到 \(difference)", "\(difference)早着")
            let gap = time(abs(available))
            let remaining = available >= 0
                ? words("Available \(gap)", "可用 \(gap)", "残り\(gap)")
                : words("Past departure by \(gap)", "超過發車時間 \(gap)", "発車時刻を\(gap)超過")
            window += " · \(arrival) · \(remaining)"
        }
        let normal = time(minimum)
        let clear = time(profile.deboardClearanceSec)
        let change = time(walk)
        let clean = time(profile.cabinFullSec)
        let handoff = Spec.relayHandoffSec
        return TimetableTurnaroundSummary(
            decision: decision, minimumSec: minimum, relaySavingSec: saving,
            title: stationName.isEmpty ? title : "\(title) · \(stationName)", statusText: status, conclusion: conclusion,
            windowText: window,
            minimumText: words("Normal minimum \(normal)", "建議最短折返 \(normal)", "通常の最短折り返し時間 \(normal)"),
            clearanceText: words("First, passengers alight · \(clear)", "先下客淨空 \(clear)", "降車・安全確認 \(clear)"),
            parallelText: words("Then in parallel · Driver walk and cab setup \(change) · Cabin service \(clean)",
                                "接著同時進行 · 司機步行換端及整備駕駛室 \(change) · 客室整備 \(clean)",
                                "続いて並行作業・運転士の移動と運転台の準備 \(change)・車内整備 \(clean)"),
            relayText: words("Relay handoff \(handoff) s · Saves \(saving) s on changing ends",
                             "接力換班 \(handoff) 秒 · 換端可省 \(saving) 秒",
                             "運転士交代なら \(handoff) 秒・運転台の移動と準備を \(saving) 秒短縮")
        )
    }
}
