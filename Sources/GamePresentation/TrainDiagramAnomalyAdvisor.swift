import GameCore

/// Decision 1620. A localized snapshot for the diagram and its open sheet.
/// The engine's contracts stay internal to GamePresentation.
public struct TrainDiagramAnomalyReport: Equatable, Sendable {
    public enum Severity: Equatable, Sendable {
        case normal, advisory, warning, critical

        init(_ value: TimetableAnomalySeverity) {
            switch value {
            case .normal: self = .normal
            case .advisory: self = .advisory
            case .warning: self = .warning
            case .critical: self = .critical
            }
        }
    }

    public struct Item: Identifiable, Equatable, Sendable {
        public let id: String
        let kind: TimetableAnomalyKind
        public let severity: Severity
        public let impactSec: Int
        public let title: String
        public let detail: String
    }

    public struct Compensation: Identifiable, Equatable, Sendable {
        public let id: TrainID
        public let summary: String
        public let refundPercent: Int
        public let penaltyPoints: Int
    }

    public let severity: Severity
    public let badge: String
    public let title: String
    public let anomalies: [Item]
    public let compensationTitle: String
    public let compensation: [Compensation]
    public let compensationRules: String?
    public let thresholdsTitle: String
    public let thresholds: String
}

public enum TrainDiagramAnomalyAdvisor {
    private typealias Engine = TimetableAnomalyRerouteEngine
    private typealias Report = TrainDiagramAnomalyReport

    /// The call being approached (or currently occupied), in the same cycle
    /// as Trip.lines. Actual times refer to this call and the preceding one.
    struct Sample: Sendable {
        let running: TrainDiagram.Running
        let scheduledArrival: Int64
        var lastDeparture: Int64?
        var arrived: Int64?
        var heldBetweenStops = false
        var express = false
    }

    public static func report(for diagram: TrainDiagram, in world: GameWorld,
                              language: DisplayLanguage) -> TrainDiagramAnomalyReport {
        let line = world.line(id: diagram.line)
        let samples = diagram.running.compactMap { running -> Sample? in
            guard let train = world.train(id: running.train), !train.isDeadheading,
                  let execution = train.execution, let times = train.times,
                  train.timetable.indices.contains(execution.stop) else { return nil }
            let shift = execution.cycle * (train.timetablePeriod ?? 0)
            let due = train.timetable[execution.stop].arrival.seconds + shift
            var sample = Sample(running: running, scheduledArrival: due, lastDeparture: times.departure?.seconds)
            switch execution {
            case .waitingAtStop:
                sample.arrived = times.arrival.seconds
            case .travellingToStop:
                // A delay carried out of a station alone is not a stall.
                // Without a running curve, use lateness as a proxy for a hold.
                sample.heldBetweenStops = times.run == nil || train.movement.rate == 0
            }
            sample.express = isExpress(train.type, highSpeedLine: line?.isHighSpeed == true)
            return sample
        }
        return report(samples: samples, trips: diagram.trips, lastRow: diagram.stations.count - 1,
                      isRing: line?.isRing == true, freight: line?.isFreight == true,
                      region: RailDiscoveryRegion.detect(for: world), language: language)
    }

    static func isExpress(_ type: TrainType?, highSpeedLine: Bool) -> Bool {
        guard let type else { return highSpeedLine }
        return highSpeedLine || type.isHighSpeed || (type.family == .railway && type.fareClass > 1_000)
    }

    static func delayRegion(_ region: RailDiscoveryRegion?) -> TimetableDelayRegion {
        switch region {
        case .taiwan, nil: .taiwan
        case .kyushu, .kansai: .japan
        case .hongKong: .hongKong
        case .rovaniemi: .finland
        }
    }

    static func category(in region: TimetableDelayRegion, express: Bool) -> TimetableDelayServiceCategory {
        switch region {
        case .taiwan: express ? .taiwanIntercity : .urbanMetro
        case .japan: express ? .japanExpress : .urbanMetro
        case .hongKong: .urbanMetro
        case .finland: .finlandRail
        }
    }

    /// A shared destination in one direction and service pattern. Compare
    /// departures on the same leg directly. Across legs, compare arrivals
    /// at the same end shifted by each train's live delay, as the chart does.
    private struct Approach {
        let sample: Sample
        let service: Int
        let outbound: Bool
        let end: Int
        let due: Int64
        let expected: Int64
        let from: Int
        let departure: Int64
        let turnaround: Int64?

        var sortKey: (Int, Int, Int, Int64, TrainID) {
            (service, end, outbound ? 1 : 0, expected, sample.running.train)
        }
    }

    private static func approach(_ sample: Sample, trips: [TrainDiagram.Trip],
                                 lastRow: Int, isRing: Bool) -> Approach? {
        for trip in trips {
            for points in trip.lines {
                guard let call = points.firstIndex(where: { $0.time == sample.scheduledArrival }),
                      call > 0, let from = Int(exactly: points[call - 1].place),
                      let to = Int(exactly: points[call].place), from != to else { continue }
                let outbound = to > from
                var end = to
                var arrival = call
                var departure = call
                for index in points.indices.dropFirst(call + 1) {
                    guard let row = Int(exactly: points[index].place) else { return nil }
                    if row != end {
                        if (row > end) != outbound { break }
                        end = row
                        arrival = index
                    }
                    departure = index
                }
                let due = points[arrival].time
                let (estimate, overflow) = due.addingReportingOverflow(sample.running.lateSeconds)
                guard !overflow else { return nil }
                let atEnd = arrival == call
                let expected = atEnd ? sample.arrived ?? estimate : estimate
                // Only a continued trip in the opposite direction proves
                // this train works the departure. Never pair unassigned runs.
                let turns = !isRing && (end == 0 || end == lastRow) && departure + 1 < points.count
                return Approach(sample: sample, service: trip.service, outbound: outbound, end: end,
                                due: due, expected: expected, from: from, departure: points[call - 1].time,
                                turnaround: turns ? points[departure].time - due : nil)
            }
        }
        return nil
    }

    static func report(samples: [Sample], trips: [TrainDiagram.Trip], lastRow: Int,
                       isRing: Bool = false, freight: Bool = false, region: RailDiscoveryRegion?,
                       language: DisplayLanguage) -> TrainDiagramAnomalyReport {
        let copy = DiagramAnomalyCopy(language: language)
        let area = delayRegion(region)
        var byTrain: [TrainID: [TrainDiagram.Trip]] = [:]
        for trip in trips where !trip.isEmptyRun {
            if let train = trip.train { byTrain[train, default: []].append(trip) }
        }
        var found: [Engine.DetectedAnomaly] = []
        var items: [Report.Item] = []
        var refunds: [Report.Compensation] = []
        var approaches: [Approach] = []

        func check(_ observation: TimetableAnomalyObservation, names: String, measuredDepartures: Bool = false) {
            guard let hit = try? Engine.detect(observation) else { return }
            found.append(hit)
            let severity = Report.Severity(Engine.severity(of: [hit]))
            items.append(Report.Item(id: "\(hit.kind.rawValue)-\(hit.subjectID)", kind: hit.kind,
                                     severity: severity, impactSec: hit.impactSec,
                                     title: "\(copy.status(severity)) · \(names)",
                                     detail: copy.detail(hit, measuredDepartures: measuredDepartures)))
        }

        for sample in samples {
            let train = sample.running
            let id = String(train.train.rawValue)
            if sample.heldBetweenStops {
                check(.stall(id, stallSec: Int(train.lateSeconds), isInStation: sample.arrived != nil), names: train.name)
            }
            if !freight, train.isLate, let refund = compensation(for: sample, region: area, copy: copy) {
                refunds.append(refund)
            }
            guard let leg = approach(sample, trips: byTrain[train.train] ?? [], lastRow: lastRow, isRing: isRing) else { continue }
            approaches.append(leg)
            if let dwell = leg.turnaround {
                // Relative times keep the engine's inputs bounded even in
                // old worlds and credit an early arrival with extra dwell.
                let start = min(leg.expected, leg.due)
                check(.turnaround(id, arrivalSec: Int(leg.expected - start),
                                  minimumTurnaroundSec: Int(ServiceDwell.terminalMinimum),
                                  nextDepartureSec: Int(leg.due - start + dwell)), names: train.name)
            }
        }

        approaches.sort { $0.sortKey < $1.sortKey }
        for (a, b) in zip(approaches, approaches.dropFirst()) {
            guard a.service == b.service, a.end == b.end, a.outbound == b.outbound else { continue }
            let first = a.sample.running
            let second = b.sample.running
            let planned: Int64
            let measured: Int64
            let measuredDepartures: Bool
            if a.from == b.from, let left = a.sample.lastDeparture, let next = b.sample.lastDeparture {
                planned = abs(b.departure - a.departure)
                measured = abs(next - left)
                measuredDepartures = true
            } else {
                planned = abs(b.due - a.due)
                measured = b.expected - a.expected
                measuredDepartures = false
            }
            check(.bunching("\(first.train.rawValue)-\(second.train.rawValue)",
                            scheduledHeadwaySec: Int(planned), measuredHeadwaySec: Int(measured)),
                  names: "\(first.name) · \(second.name)", measuredDepartures: measuredDepartures)
        }
        let severity = Report.Severity(Engine.severity(of: found))
        return Report(severity: severity, badge: copy.badge(severity, count: items.count, refunds: refunds.count),
                      title: copy.title, anomalies: items, compensationTitle: copy.compensationTitle(area, empty: refunds.isEmpty),
                      compensation: refunds, compensationRules: freight ? nil : copy.rules(area),
                      thresholdsTitle: copy.thresholdsTitle, thresholds: copy.thresholds)
    }

    private static func compensation(for sample: Sample, region: TimetableDelayRegion,
                                     copy: DiagramAnomalyCopy) -> Report.Compensation? {
        let train = sample.running
        let category = category(in: region, express: sample.express)
        let minutes = train.lateMinutes
        guard let tier = try? Engine.refundTier(for: category, delayMin: minutes) else { return nil }
        // The diagram has no individual ticket. Only use the share, base
        // and points, never present a made-up fare or a monetary amount.
        let incident = TimetableDelayIncident(region: region, category: category, delayMin: minutes,
                                              wholeFareMinor: 0, expressSurchargeMinor: 0)
        guard let result = try? Engine.compensate(incident) else { return nil }
        let percent = result.refundPermille * 100 / TimetableAnomalyRerouteConstants.permilleDenominator
        let text = copy.refund(minutes: minutes, threshold: tier.lowerMin, percent: percent,
                               base: result.base, points: result.reputationPenaltyPoints)
        return Report.Compensation(id: train.train, summary: "\(train.name) · \(text)",
                                   refundPercent: percent, penaltyPoints: result.reputationPenaltyPoints)
    }
}

private struct DiagramAnomalyCopy {
    typealias C = TimetableAnomalyRerouteConstants
    let language: DisplayLanguage

    func localized(_ zh: String, _ en: String, _ ja: String) -> String {
        switch language {
        case .traditionalChinese: zh
        case .english: en
        case .japanese: ja
        }
    }

    var title: String { localized("運行診斷", "Service diagnostics", "運行診断") }
    var thresholdsTitle: String { localized("判斷門檻", "Alert thresholds", "判定基準") }

    func status(_ severity: TrainDiagramAnomalyReport.Severity) -> String {
        switch severity {
        case .normal: localized("運行正常", "Normal", "平常運転")
        case .advisory: localized("提醒", "Advisory", "注意")
        case .warning: localized("警示", "Warning", "警戒")
        case .critical: localized("嚴重異常", "Critical", "重大異常")
        }
    }

    func badge(_ severity: TrainDiagramAnomalyReport.Severity, count: Int, refunds: Int) -> String {
        if count > 0 { return "\(status(severity)) · \(count)" }
        if refunds > 0 { return localized("誤點風險", "Delay risk", "遅延リスク") + " · \(refunds)" }
        return status(.normal)
    }

    func detail(_ hit: TimetableAnomalyRerouteEngine.DetectedAnomaly, measuredDepartures: Bool) -> String {
        let seconds = hit.impactSec
        switch hit.kind {
        case .headwayBunching:
            if measuredDepartures {
                return localized("串車，實際發車間距比表定短 \(seconds) 秒",
                                 "Bunching. Departures were \(seconds) s closer than scheduled.",
                                 "団子運転。発車間隔が所定より\(seconds)秒短縮")
            }
            return localized("串車，預估到達間距比表定短 \(seconds) 秒",
                             "Bunching. Arrivals estimated \(seconds) s closer than scheduled.",
                             "団子運転。到着間隔が所定より約\(seconds)秒短縮する見込み")
        case .prolongedSectionStall:
            return localized("疑似區間停滯，已誤點 \(seconds) 秒",
                             "Possible stop between stations. \(seconds) s late.",
                             "駅間停車の可能性。\(seconds)秒の遅れ")
        case .terminalTurnaroundShortfall:
            return localized("終點站折返時間估計不足 \(seconds) 秒",
                             "Terminal turnaround short by an estimated \(seconds) s.",
                             "終着駅での折り返し時間が約\(seconds)秒不足")
        case .missedTransferCascade:
            return localized("轉乘時間不足 \(seconds) 秒", "Connection short by \(seconds) s.", "乗り換え時間が\(seconds)秒不足")
        }
    }

    func compensationTitle(_ region: TimetableDelayRegion, empty: Bool) -> String {
        let name = switch region {
        case .taiwan: localized("台灣", "Taiwan", "台湾")
        case .japan: localized("日本", "Japan", "日本")
        case .hongKong: localized("香港", "Hong Kong", "香港")
        case .finland: localized("芬蘭", "Finland", "フィンランド")
        }
        let caption = empty
            ? localized("未達補償門檻", "No compensation due", "補償基準未満")
            : localized("退費與聲譽風險試算", "Estimated refund and reputation risk", "払い戻しと評判への影響の試算")
        return "\(name) · \(caption)"
    }

    func rules(_ region: TimetableDelayRegion) -> String {
        let tiers = TimetableAnomalyRerouteRegistry.refundTiers.filter { $0.category.regions.contains(region) }
        return tiers.map { tier in
            let service = switch tier.category {
            case .taiwanIntercity: localized("城際", "Intercity", "都市間列車")
            case .japanExpress: localized("特急", "Express", "特急")
            case .urbanMetro: localized("通勤", "Commuter", "通勤列車")
            case .finlandRail: localized("鐵路", "Rail", "鉄道")
            }
            let minutes = tier.lowerMin
            let delay = localized("滿 \(minutes) 分", "\(minutes)+ min", "\(minutes)分以上")
            let percent = tier.refundPermille * 100 / C.permilleDenominator
            return "\(service) · \(delay) · \(share(percent, base: tier.base))"
        }.joined(separator: "\n")
    }

    func share(_ percent: Int, base: TimetableRefundBase) -> String {
        switch base {
        case .wholeFare:
            localized("退票價 \(percent)%", "\(percent)% of the fare", "運賃の\(percent)%を払い戻し")
        case .expressSurcharge:
            localized("只退特急費 \(percent)%", "\(percent)% of the express surcharge only", "特急料金のみ\(percent)%を払い戻し")
        case .none:
            localized("開立誤點證明，不退費", "Delay certificate only, no refund", "遅延証明書のみ、払い戻しなし")
        }
    }

    func refund(minutes: Int, threshold: Int, percent: Int, base: TimetableRefundBase, points: Int) -> String {
        let share = self.share(percent, base: base)
        return localized("誤點 \(minutes) 分，達 \(threshold) 分門檻。\(share)，聲譽 −\(points)",
                         "\(minutes) min late (\(threshold) min threshold). \(share). Reputation −\(points)",
                         "\(minutes)分遅延（基準\(threshold)分）。\(share)。評判 −\(points)")
    }

    var thresholds: String {
        let gap = C.bunchingMinimumScheduledHeadwaySec
        let percent = C.bunchingHeadwayPermille * 100 / C.permilleDenominator
        let stall = C.stallWarningSec
        let critical = C.deadlockRedLineSec
        let turn = ServiceDwell.terminalMinimum
        return localized(
            "表定班距至少 \(gap) 秒，同向班距低於表定的 \(percent)% 即為串車。\n區間疑似停滯且誤點達 \(stall) 秒時警示，達 \(critical) 秒為嚴重異常。\n終點站折返至少需要 \(turn) 秒。",
            "Bunching occurs below \(percent)% of a scheduled gap of at least \(gap) s in the same direction.\nA possible stop between stations triggers a warning at \(stall) s late and becomes critical at \(critical) s.\nAllow at least \(turn) s to turn around.",
            "同方向の所定間隔が\(gap)秒以上で、その\(percent)%未満なら団子運転です。\n駅間停車が疑われる場合、遅れが\(stall)秒で警戒、\(critical)秒で重大異常です。\n折り返しには最低\(turn)秒必要です。")
    }
}
