import GameCore

// Decision 1351: read-only freight fill-up and next-delivery ETA estimates
// (distilled from legacy E07 inventory feedback). Pure integer presentation
// queries over GameWorld's freight facilities, line consists and schedules;
// GameCore rules and save format are unchanged.

/// Compact duration formatting for freight fill-up and delivery estimates.
public enum FreightForecastDuration {
    /// Formats `minutes` (>= 1) as a compact phrase such as "45 min", "3 h 20 min"
    /// or "2 d 4 h" (and the Chinese / Japanese equivalents).
    public static func text(minutes: Int64, in language: DisplayLanguage) -> String {
        let clamped = max(1, minutes)
        if clamped < 60 {
            return language.text("\(clamped) min", "\(clamped) 分鐘")
        }
        if clamped < GameTime.minutesPerDay {
            let hours = clamped / 60
            let rem = clamped % 60
            if rem == 0 {
                return language.text("\(hours) h", "\(hours) 小時")
            }
            return language.text("\(hours) h \(rem) min", "\(hours) 小時 \(rem) 分")
        }
        let days = clamped / GameTime.minutesPerDay
        let hours = (clamped % GameTime.minutesPerDay) / 60
        if hours == 0 {
            return language.text("\(days) d", "\(days) 天")
        }
        return language.text("\(days) d \(hours) h", "\(days) 天 \(hours) 小時")
    }
}

/// Read-only fill-up and delivery ETA forecast for one station's freight yard
/// (decision 1351).
public struct FreightYardForecast: Equatable, Sendable {
    public let station: StationID
    /// Cargo currently waiting at the yard, in tons.
    public let stock: Int64
    /// Remaining storage room before spilling, in tons.
    public let remainingCapacity: Int64
    /// Estimated daily production from nearby industry and port, in tons/day.
    public let dailySupplyTons: Int64
    /// Estimated daily haulage capacity of scheduled freight lines calling here
    /// and at least one other freight yard, in tons/day.
    public let dailyHaulageTons: Int64
    /// Estimated minutes until the yard reaches ``Freight/stockLimit`` (`0`
    /// when already full, `nil` when there is no net inflow).
    public let minutesUntilFull: Int64?
    /// Estimated minutes until the next scheduled freight delivery out of this
    /// yard, or `nil` when no scheduled freight train serves it.
    public let nextDeliveryMinutes: Int64?

    public var isFull: Bool {
        stock >= Freight.stockLimit
    }

    public init(
        station: StationID,
        stock: Int64,
        remainingCapacity: Int64,
        dailySupplyTons: Int64,
        dailyHaulageTons: Int64,
        minutesUntilFull: Int64?,
        nextDeliveryMinutes: Int64?
    ) {
        self.station = station
        self.stock = stock
        self.remainingCapacity = remainingCapacity
        self.dailySupplyTons = dailySupplyTons
        self.dailyHaulageTons = dailyHaulageTons
        self.minutesUntilFull = minutesUntilFull
        self.nextDeliveryMinutes = nextDeliveryMinutes
    }

    /// A single concise summary line of remaining space, fill-up ETA and next
    /// delivery ETA.
    public func summaryText(in language: DisplayLanguage) -> String {
        if isFull {
            if let eta = nextDeliveryMinutes {
                let etaText = FreightForecastDuration.text(minutes: eta, in: language)
                return language.text(
                    "Yard full (0 t free); next delivery in about \(etaText).",
                    "貨場已滿（剩 0 噸空間）；下班送達預估約 \(etaText)。"
                )
            }
            return language.text(
                "Yard full (0 t free); assign a scheduled freight train to clear it.",
                "貨場已滿（剩 0 噸空間）；請派定班貨運列車清運。"
            )
        }
        if let fullMin = minutesUntilFull {
            let fullText = FreightForecastDuration.text(minutes: fullMin, in: language)
            if let eta = nextDeliveryMinutes {
                let etaText = FreightForecastDuration.text(minutes: eta, in: language)
                return language.text(
                    "Room for \(remainingCapacity) t · full in about \(fullText) · next delivery in about \(etaText).",
                    "還可放 \(remainingCapacity) 噸 · 預估約 \(fullText) 滿倉 · 下班送達約 \(etaText)。"
                )
            }
            return language.text(
                "Room for \(remainingCapacity) t · full in about \(fullText) without freight service.",
                "還可放 \(remainingCapacity) 噸 · 無貨運清運約 \(fullText) 後滿倉。"
            )
        }
        if let eta = nextDeliveryMinutes {
            let etaText = FreightForecastDuration.text(minutes: eta, in: language)
            return language.text(
                "Room for \(remainingCapacity) t · haulage keeps pace · next delivery in about \(etaText).",
                "還可放 \(remainingCapacity) 噸 · 運能充足不滿倉 · 下班送達約 \(etaText)。"
            )
        }
        return language.text(
            "Room for \(remainingCapacity) t · no cargo inflow yet.",
            "還可放 \(remainingCapacity) 噸 · 目前無進貨。"
        )
    }
}

/// Read-only delivery ETA and yard fill-up forecast for one freight line
/// (decision 1351).
public struct FreightLineForecast: Equatable, Sendable {
    public let line: LineID
    public let trainCount: Int
    /// Mean cargo capacity per assigned train, in tons.
    public let perTrainCapacity: Int64
    /// Effective scheduled headway in minutes, or `nil` when unscheduled.
    public let headwayMinutes: Int64?
    /// Approximate one-way journey time in minutes.
    public let oneWayMinutes: Int64
    /// Total cargo currently waiting at freight yards along this line, in tons.
    public let waitingAtStops: Int64
    /// Total free yard space across freight yards along this line, in tons.
    public let totalRoomAtStops: Int64
    /// Estimated daily haulage capacity of this line, in tons/day.
    public let dailyHaulageTons: Int64
    /// Estimated minutes until the next delivery along this line, or `nil`
    /// when unscheduled, without trains, or lacking two freight yards.
    public let nextDeliveryMinutes: Int64?
    /// Soonest estimated fill-up time across yards on this line (`0` if any
    /// yard is already full; `nil` if all yards stay balanced).
    public let soonestFullYardMinutes: Int64?

    public init(
        line: LineID,
        trainCount: Int,
        perTrainCapacity: Int64,
        headwayMinutes: Int64?,
        oneWayMinutes: Int64,
        waitingAtStops: Int64,
        totalRoomAtStops: Int64,
        dailyHaulageTons: Int64,
        nextDeliveryMinutes: Int64?,
        soonestFullYardMinutes: Int64?
    ) {
        self.line = line
        self.trainCount = trainCount
        self.perTrainCapacity = perTrainCapacity
        self.headwayMinutes = headwayMinutes
        self.oneWayMinutes = oneWayMinutes
        self.waitingAtStops = waitingAtStops
        self.totalRoomAtStops = totalRoomAtStops
        self.dailyHaulageTons = dailyHaulageTons
        self.nextDeliveryMinutes = nextDeliveryMinutes
        self.soonestFullYardMinutes = soonestFullYardMinutes
    }

    /// A single concise summary line for the freight line panel.
    public func summaryText(in language: DisplayLanguage) -> String {
        if let eta = nextDeliveryMinutes {
            let etaText = FreightForecastDuration.text(minutes: eta, in: language)
            if let fullMin = soonestFullYardMinutes {
                if fullMin == 0 {
                    return language.text(
                        "A yard on this line is full · next delivery in about \(etaText) (\(perTrainCapacity) t/train).",
                        "沿線已有貨場滿倉 · 下班送達約 \(etaText)（單列 \(perTrainCapacity) 噸）。"
                    )
                }
                let fullText = FreightForecastDuration.text(minutes: fullMin, in: language)
                return language.text(
                    "Next delivery in about \(etaText) (\(perTrainCapacity) t/train) · earliest yard full in about \(fullText).",
                    "下班送達約 \(etaText)（單列 \(perTrainCapacity) 噸）· 沿線最快約 \(fullText) 滿倉。"
                )
            }
            return language.text(
                "Next delivery in about \(etaText) (\(perTrainCapacity) t/train) · yards stay clear.",
                "下班送達約 \(etaText)（單列 \(perTrainCapacity) 噸）· 沿線貨場運能充足。"
            )
        }
        if let fullMin = soonestFullYardMinutes {
            if fullMin == 0 {
                return language.text(
                    "A yard on this line is full; schedule freight trains to deliver cargo.",
                    "沿線已有貨場滿倉；請排班並派貨運列車送達。"
                )
            }
            let fullText = FreightForecastDuration.text(minutes: fullMin, in: language)
            return language.text(
                "No scheduled delivery yet · earliest yard full in about \(fullText).",
                "尚未排班送達 · 沿線最快約 \(fullText) 滿倉。"
            )
        }
        return language.text(
            "No scheduled freight delivery yet.",
            "尚未排班貨運送達。"
        )
    }
}

// MARK: - GameWorld Freight Forecast Queries

extension GameWorld {
    /// Effective scheduled headway (minutes) for `line`, reading its real
    /// timetable runs when present or its headway schedule otherwise.
    private func effectiveFreightHeadwayMinutes(for line: ServiceLine) -> Int64? {
        if !line.runs.isEmpty {
            let activeRuns: [LineRun] = if let hours = line.runHours {
                line.runs.filter { hours.contains($0) }
            } else {
                line.runs
            }
            guard !activeRuns.isEmpty else { return nil }
            return max(1, GameTime.minutesPerDay / Int64(activeRuns.count))
        }
        if let level = serviceLevel(of: line.id, at: clock.now),
           let headway = lineHeadway(line.id, at: level),
           headway > 0
        {
            return headway
        }
        let fallback = [ServiceLevel.peak, .offPeak, .low]
            .compactMap { lineHeadway(line.id, at: $0) }
            .filter { $0 > 0 }
            .min()
        return fallback
    }

    /// Active operating minutes per day for `line.window`.
    private func activeMinutesPerDay(for window: ServiceWindow) -> Int64 {
        switch window {
        case .allDay:
            return GameTime.minutesPerDay
        case .hours(let open, let close):
            return Int64(max(0, min(Int(GameTime.minutesPerDay), close - open)))
        }
    }

    /// Computes haulage capacity and next delivery ETA for one freight line
    /// from its assigned consists, schedule frequency and journey length.
    private func freightLineDispatchEstimate(for line: ServiceLine) -> (
        perTrainCapacity: Int64,
        headwayMinutes: Int64?,
        oneWayMinutes: Int64,
        dailyHaulageTons: Int64,
        nextDeliveryMinutes: Int64?
    ) {
        let assigned = line.assignedTrains
        let totalCapacity = assigned.reduce(Int64(0)) { $0 + Self.freightCapacity(cars: train(id: $1)?.cars ?? 0) }
        let perTrainCapacity = assigned.isEmpty ? 0 : totalCapacity / Int64(assigned.count)
        let headway = effectiveFreightHeadwayMinutes(for: line)
        let oneWay = lineJourney(line.id).map { max(1, ($0.roundTripMinutes + 1) / 2) } ?? 0
        let distinctYardStops = Set(line.stops.filter { freightFacility(at: $0) != nil })
        guard !assigned.isEmpty, perTrainCapacity > 0, let headway, headway > 0, distinctYardStops.count >= 2 else {
            return (perTrainCapacity, headway, oneWay, 0, nil)
        }
        let activeMinutes = activeMinutesPerDay(for: line.window)
        guard activeMinutes > 0 else {
            return (perTrainCapacity, headway, oneWay, 0, nil)
        }
        let departuresPerDay = max(1, activeMinutes / headway)
        let dailyHaulage = departuresPerDay * perTrainCapacity
        let waitMinutes: Int64
        if let last = line.lastDispatch, clock.now.seconds >= last.seconds {
            let elapsedMinutes = (clock.now.seconds - last.seconds) / GameTime.secondsPerMinute
            let remainder = elapsedMinutes % headway
            waitMinutes = max(1, headway - remainder)
        } else {
            waitMinutes = headway
        }
        let nextDelivery = waitMinutes + oneWay
        return (perTrainCapacity, headway, oneWay, dailyHaulage, nextDelivery)
    }

    /// Estimates remaining capacity, fill-up ETA and next delivery ETA for the
    /// freight yard at `station`; `nil` when `station` has no freight yard.
    public func freightYardForecast(at station: StationID) -> FreightYardForecast? {
        guard let yard = freightFacility(at: station) else { return nil }
        let stock = yard.stock
        let remaining = max(0, Freight.stockLimit - stock)
        let supply = freightSupply(at: station)

        var totalHaulage: Int64 = 0
        var earliestDelivery: Int64?
        for line in lines where line.isFreight && line.stops.contains(station) {
            let estimate = freightLineDispatchEstimate(for: line)
            totalHaulage += estimate.dailyHaulageTons
            if let eta = estimate.nextDeliveryMinutes {
                earliestDelivery = earliestDelivery.map { min($0, eta) } ?? eta
            }
        }

        let minutesUntilFull: Int64?
        if stock >= Freight.stockLimit {
            minutesUntilFull = 0
        } else if supply > totalHaulage {
            let netDaily = supply - totalHaulage
            minutesUntilFull = (remaining * GameTime.minutesPerDay + netDaily - 1) / netDaily
        } else {
            minutesUntilFull = nil
        }

        return FreightYardForecast(
            station: station,
            stock: stock,
            remainingCapacity: remaining,
            dailySupplyTons: supply,
            dailyHaulageTons: totalHaulage,
            minutesUntilFull: minutesUntilFull,
            nextDeliveryMinutes: earliestDelivery
        )
    }

    /// Estimates next delivery ETA and earliest yard fill-up ETA for freight
    /// line `id`; `nil` when the line does not exist or is not a freight line.
    public func freightLineForecast(_ id: LineID) -> FreightLineForecast? {
        guard let line = line(id: id), line.isFreight else { return nil }
        let estimate = freightLineDispatchEstimate(for: line)
        var seen: Set<StationID> = []
        var waiting: Int64 = 0
        var room: Int64 = 0
        var soonestFull: Int64?
        for stop in line.stops where seen.insert(stop).inserted {
            guard let yardForecast = freightYardForecast(at: stop) else { continue }
            waiting += yardForecast.stock
            room += yardForecast.remainingCapacity
            if let full = yardForecast.minutesUntilFull {
                soonestFull = soonestFull.map { min($0, full) } ?? full
            }
        }
        return FreightLineForecast(
            line: id,
            trainCount: line.assignedTrains.count,
            perTrainCapacity: estimate.perTrainCapacity,
            headwayMinutes: estimate.headwayMinutes,
            oneWayMinutes: estimate.oneWayMinutes,
            waitingAtStops: waiting,
            totalRoomAtStops: room,
            dailyHaulageTons: estimate.dailyHaulageTons,
            nextDeliveryMinutes: estimate.nextDeliveryMinutes,
            soonestFullYardMinutes: soonestFull
        )
    }

    /// One-line company-wide freight bottleneck / delivery ETA summary for the
    /// Economy panel: highlights the soonest yard to fill up (or earliest
    /// scheduled delivery), or `nil` when there is nothing actionable to report.
    public func freightForecastSummaryText(in language: DisplayLanguage) -> String? {
        guard let state = freight, !state.facilities.isEmpty else { return nil }
        let forecasts = state.facilities.compactMap { facility -> (name: String, forecast: FreightYardForecast)? in
            guard let forecast = freightYardForecast(at: facility.station) else { return nil }
            let name = station(id: facility.station)?.name ?? ""
            return (name, forecast)
        }
        if let urgent = forecasts
            .filter({ $0.forecast.minutesUntilFull != nil })
            .min(by: { ($0.forecast.minutesUntilFull ?? .max) < ($1.forecast.minutesUntilFull ?? .max) })
        {
            return urgent.name + language.text(": ", "：") + urgent.forecast.summaryText(in: language)
        }
        if let active = forecasts
            .filter({ $0.forecast.nextDeliveryMinutes != nil })
            .min(by: { ($0.forecast.nextDeliveryMinutes ?? .max) < ($1.forecast.nextDeliveryMinutes ?? .max) })
        {
            return active.name + language.text(": ", "：") + active.forecast.summaryText(in: language)
        }
        return nil
    }
}
