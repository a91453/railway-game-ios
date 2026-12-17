import GameCore

// Decision 1490 (SHINKANSEN-CORRIDOR-DEPARTURE-BOARD-SPEC): the engine of
// the corridor's LED departure board, over the values of
// `ShinkansenDepartureBoardSpec.swift`. Pure and deterministic: whole
// seconds from the start of service day 0 (a time past midnight keeps
// counting, only its "HH:MM" wraps), no clock, no randomness, the same
// runs in any order give the same board.
//
// A run's times: between neighbouring stations the corridor's standard
// seconds (``ShinkansenCorridor/segmentRunSeconds``), plus
// ``stopAccelerationSeconds`` leaving a stop and ``stopBrakingSeconds``
// arriving at one, and the template's dwell at each intermediate stop. A
// delay moves every later time by the same seconds (the board does not
// guess how much a late train makes up).

public enum ShinkansenDepartureBoardEngine {
    /// What a stop costs in running time: slowing down into it…
    public static let stopBrakingSeconds = 45
    /// …and getting back up to speed out of it.
    public static let stopAccelerationSeconds = 45
    /// How long a train that has left stays on the board, as "Departed".
    public static let departedGraceSeconds = 60
    /// How long before leaving a train shows "Departing".
    public static let departingWindowSeconds = 120

    // MARK: - Train numbers

    /// Whether `trainNumber` may run `direction`: down (westbound) trains
    /// are odd, up (eastbound) trains are even, and numbers start at 1.
    public static func validateTrainNumberParity(trainNumber: Int, direction: ShinkansenDirection) -> Bool {
        trainNumber > 0 && trainNumber % 2 == direction.trainNumberParity
    }

    // MARK: - Run times

    /// The run's stops from its origin on and the portals it crosses, with
    /// the run `delaySeconds` late (its own ``ShinkansenScheduledRun/delaySeconds``
    /// is not read); `nil` when `delaySeconds` is negative.
    public static func estimateStopTimes(for run: ShinkansenScheduledRun, delaySeconds: Int) -> ShinkansenRunEstimate? {
        guard delaySeconds >= 0, let originIndex = ShinkansenCorridor.index(of: run.originStationID) else { return nil }
        let template = run.template
        let stops = template.stops(running: run.direction)
        guard let lastID = stops.last, let lastIndex = ShinkansenCorridor.index(of: lastID) else { return nil }
        let stopSet = Set(stops)
        // A Mizuho or Sakura leaves Hakata, its last corridor stop, for
        // Kagoshima-Chuo: a departure there, not an end.
        let runsOn = run.direction == .westbound && template.westThroughDestination != nil
        let step = run.direction == .westbound ? 1 : -1
        let nodes = ShinkansenCorridor.nodes

        var estimates: [ShinkansenStopEstimate] = []
        var crossings: [ShinkansenPortalCrossingEstimate] = []
        var leaving = run.originDepartureSeconds
        estimates.append(stop(nodes[originIndex], arrival: nil, departure: leaving, delay: delaySeconds))

        var index = originIndex
        while index != lastIndex {
            let next = index + step
            let segment = min(index, next)
            let base = ShinkansenCorridor.segmentRunSeconds[segment]
            let fromStops = stopSet.contains(nodes[index].id)
            let toStops = stopSet.contains(nodes[next].id)
            let start = leaving + (fromStops ? stopAccelerationSeconds : 0)

            for mark in ShinkansenCorridor.portalMarks
            where ShinkansenCorridor.index(of: mark.eastNodeID) == segment {
                let length = nodes[segment + 1].operatingMetres - nodes[segment].operatingMetres
                let along = run.direction == .westbound
                    ? mark.operatingMetres - nodes[index].operatingMetres
                    : nodes[index].operatingMetres - mark.operatingMetres
                let at = start + base * along / length
                crossings.append(ShinkansenPortalCrossingEstimate(
                    portalID: mark.portalID, fromRegion: nodes[index].region, toRegion: nodes[next].region,
                    scheduledSeconds: at, expectedSeconds: at + delaySeconds))
            }

            let arrival = start + base + (toStops ? stopBrakingSeconds : 0)
            if next == lastIndex && !runsOn {
                estimates.append(stop(nodes[next], arrival: arrival, departure: nil, delay: delaySeconds))
                leaving = arrival
            } else if toStops {
                let departure = arrival + template.dwell(at: nodes[next].id)
                estimates.append(stop(nodes[next], arrival: arrival, departure: departure, delay: delaySeconds))
                leaving = departure
            } else {
                leaving = arrival
            }
            index = next
        }
        return ShinkansenRunEstimate(run: run, stops: estimates, portalCrossings: crossings)
    }

    /// The run's stops and crossings with its own delay.
    public static func estimateStopTimes(for run: ShinkansenScheduledRun) -> ShinkansenRunEstimate? {
        estimateStopTimes(for: run, delaySeconds: run.delaySeconds)
    }

    private static func stop(
        _ node: ShinkansenCorridorNode, arrival: Int?, departure: Int?, delay: Int
    ) -> ShinkansenStopEstimate {
        ShinkansenStopEstimate(
            stationID: node.id, region: node.region,
            scheduledArrivalSeconds: arrival, scheduledDepartureSeconds: departure,
            expectedArrivalSeconds: arrival.map { $0 + delay }, expectedDepartureSeconds: departure.map { $0 + delay })
    }

    // MARK: - The board

    /// The board of `stationID` for trains running `direction` at
    /// `nowSeconds`: the runs that leave the station (a run ending here is
    /// not a departure), not those gone for more than
    /// ``departedGraceSeconds``, soonest expected first (the train number,
    /// then the class, breaking ties), at most `limit` rows.
    public static func buildDepartureBoard(
        atStationID stationID: String,
        direction: ShinkansenDirection,
        nowSeconds: Int,
        runs: [ShinkansenScheduledRun],
        limit: Int,
        language: ShinkansenBoardLanguage
    ) -> [ShinkansenBoardRow] {
        guard limit > 0, ShinkansenCorridor.node(id: stationID) != nil else { return [] }
        var candidates: [(estimate: ShinkansenRunEstimate, at: Int)] = []
        for run in runs where run.direction == direction {
            guard let estimate = estimateStopTimes(for: run),
                  let at = estimate.stops.firstIndex(where: { $0.stationID == stationID }),
                  let expected = estimate.stops[at].expectedDepartureSeconds,
                  nowSeconds <= expected + departedGraceSeconds
            else { continue }
            candidates.append((estimate, at))
        }
        candidates.sort { lhs, rhs in
            let left = lhs.estimate.stops[lhs.at].expectedDepartureSeconds ?? 0
            let right = rhs.estimate.stops[rhs.at].expectedDepartureSeconds ?? 0
            if left != right { return left < right }
            if lhs.estimate.run.trainNumber != rhs.estimate.run.trainNumber {
                return lhs.estimate.run.trainNumber < rhs.estimate.run.trainNumber
            }
            return lhs.estimate.run.serviceClass.order < rhs.estimate.run.serviceClass.order
        }
        return candidates.prefix(limit).map { row(of: $0.estimate, at: $0.at, nowSeconds: nowSeconds, language: language) }
    }

    /// Also used for a live station call (decision 1628), whose timetable
    /// already gives the exact seconds, including dwell and short turns.
    static func departure(
        scheduled: Int, expected: Int, nowSeconds: Int
    ) -> (hhmm: String, delayMinutes: Int, status: ShinkansenBoardStatus) {
        let delayMinutes = max(0, expected - scheduled) / 60
        let status: ShinkansenBoardStatus
        if nowSeconds > expected {
            status = .departed
        } else if expected - nowSeconds <= departingWindowSeconds {
            status = .departing
        } else if delayMinutes > 0 {
            status = .delayed(minutes: delayMinutes)
        } else {
            status = .onTime
        }
        return (hhmm(scheduled), delayMinutes, status)
    }

    private static func row(
        of estimate: ShinkansenRunEstimate, at index: Int, nowSeconds: Int, language: ShinkansenBoardLanguage
    ) -> ShinkansenBoardRow {
        let run = estimate.run
        let here = estimate.stops[index]
        let scheduled = here.scheduledDepartureSeconds ?? 0
        let expected = here.expectedDepartureSeconds ?? scheduled
        let departure = departure(scheduled: scheduled, expected: expected, nowSeconds: nowSeconds)

        let through = run.direction == .westbound ? run.template.westThroughDestination : nil
        var callingAt = estimate.stops[(index + 1)...].compactMap {
            ShinkansenCorridor.node(id: $0.stationID)?.name.text(in: language)
        }
        if let through { callingAt.append(through.text(in: language)) }
        let lastName = estimate.stops.last.flatMap { ShinkansenCorridor.node(id: $0.stationID) }?.name
        let destination = (through ?? lastName)?.text(in: language) ?? ""
        let regions = estimate.portalCrossings
            .filter { $0.scheduledSeconds > scheduled }
            .map(\.toRegion)

        return ShinkansenBoardRow(
            language: language,
            serviceClass: run.serviceClass,
            trainNumber: run.trainNumber,
            serviceDisplayName: run.serviceClass.displayName(number: run.trainNumber, in: language),
            destinationDisplayName: destination,
            departureHHMM: departure.hhmm,
            scheduledDepartureSeconds: scheduled,
            expectedDepartureSeconds: expected,
            carCount: run.template.carCount,
            carCountDisplay: ShinkansenBoardLexicon.carCount(run.template.carCount, in: language),
            delayMinutes: departure.delayMinutes,
            status: departure.status,
            statusBadge: departure.status.badge(in: language),
            callingAtDisplayList: callingAt,
            crossesRegions: regions)
    }

    /// "06:05" for seconds from the start of service day 0; a time past
    /// midnight wraps ("00:12"), a negative one counts back from midnight.
    public static func hhmm(_ seconds: Int) -> String {
        let minutes = ((seconds / 60) % 1_440 + 1_440) % 1_440
        return twoDigits(minutes / 60) + ":" + twoDigits(minutes % 60)
    }

    private static func twoDigits(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }

    // MARK: - Language purity

    /// Kana: hiragana, katakana, their phonetic extensions and half-width
    /// katakana. Never in Traditional Chinese.
    static func isKana(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3040...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9F: true
        default: false
        }
    }

    /// Japanese forms of characters Traditional Chinese writes otherwise
    /// (浜 for 濱, 号 for 號…): a Japanese name copied into Chinese.
    static let japaneseOnlyForms = Set("浜横静豊戸姫広国徳関児発遅両号狭駅".unicodeScalars)
    /// The Traditional forms of the same characters: a Chinese name copied
    /// into Japanese.
    static let traditionalOnlyForms = Set("濱橫靜豐戶姬廣國德關兒發誤輛號狹準".unicodeScalars)

    /// What is wrong with `text` as `language`, empty when nothing is:
    /// Japanese has no Traditional-only forms and no Latin letters,
    /// Traditional Chinese has no kana and no Japanese-only forms, English
    /// is printable ASCII.
    public static func languageProblems(in text: String, language: ShinkansenBoardLanguage) -> [String] {
        var problems: [String] = []
        for scalar in text.unicodeScalars {
            switch language {
            case .ja:
                if traditionalOnlyForms.contains(scalar) {
                    problems.append("ja: Traditional Chinese form \(scalar) in \"\(text)\"")
                } else if scalar.properties.isAlphabetic && scalar.isASCII {
                    problems.append("ja: Latin letter \(scalar) in \"\(text)\"")
                }
            case .zhHant:
                if isKana(scalar) {
                    problems.append("zh-Hant: kana \(scalar) in \"\(text)\"")
                } else if japaneseOnlyForms.contains(scalar) {
                    problems.append("zh-Hant: Japanese form \(scalar) in \"\(text)\"")
                }
            case .en:
                if !(0x20...0x7E).contains(scalar.value) {
                    problems.append("en: non-ASCII \(scalar) in \"\(text)\"")
                }
            }
        }
        return problems
    }

    /// What is wrong with every text of `row` as `language`, empty when
    /// it is pure.
    public static func validateLanguagePurity(row: ShinkansenBoardRow, language: ShinkansenBoardLanguage) -> [String] {
        let texts = [row.serviceDisplayName, row.destinationDisplayName, row.departureHHMM,
                     row.carCountDisplay, row.statusBadge] + row.callingAtDisplayList
        return texts.flatMap { languageProblems(in: $0, language: language) }
    }
}
