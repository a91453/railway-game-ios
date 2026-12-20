import GameCore

/// Decision 1631. Each estimate is for one cut in one passenger service.
/// Different cuts are independent alternatives, never a combined dispatch.
public struct TrackClosureBusBridgeAdvisor: Equatable, Sendable {
    private typealias Engine = TaiwanRailDisasterBusBridgeEngine
    private typealias C = TaiwanRailDisasterBusBridgeConstants

    public struct Estimate: Identifiable, Equatable, Sendable {
        public let id: String
        public let corridor: String
        let request: DisasterBusBridgeRequest
        let bridge: TaiwanRailDisasterBusBridgeEngine.BridgeEvaluation
        let turnback: TaiwanRailDisasterBusBridgeEngine.TurnbackPlan?
        let settlement: TaiwanRailDisasterBusBridgeEngine.SettlementResult
        let firstStation: String
        let secondStation: String?
        let isTaiwan: Bool

        fileprivate init?(
            request: DisasterBusBridgeRequest, corridor: String, metres: Int,
            turnback: DisasterBusBridgeTurnbackRequest?, firstStation: String, secondStation: String?, isTaiwan: Bool
        ) {
            guard let bridge = try? Engine.evaluate(request) else { return nil }
            // One emergency charter for the first hour, both directions.
            let charter = DisasterBusBridgeSettlementRequest(
                corridorID: request.corridorID,
                operators: [.init(operatorID: "charter", buses: bridge.fleet.dispatchedBuses)],
                tripsOperated: 2 * bridge.fleet.tripsPerHour, tripMeters: metres,
                serviceSecPerBus: C.secondsPerHour, emergencyCallout: true,
                requestedPassengerExtraFareNtd: C.passengerExtraFareNtd)
            guard let settlement = try? Engine.settle(charter) else { return nil }
            id = request.corridorID
            self.corridor = corridor
            self.request = request
            self.bridge = bridge
            self.turnback = turnback.flatMap { try? Engine.turnback($0) }
            self.settlement = settlement
            self.firstStation = firstStation
            self.secondStation = secondStation
            self.isTaiwan = isTaiwan
        }
    }

    public let isDrill: Bool
    public let estimates: [Estimate]

    /// Decision 1655: snapshot the value world on the main actor and run line-gap
    /// analysis off it with structured task cancellation.
    @concurrent public static func snapshot(world: GameWorld, language: DisplayLanguage) async -> Self? {
        guard !Task.isCancelled else { return nil }
        return Self(world: world, language: language)
    }

    public init?(world: GameWorld, language: DisplayLanguage) {
        guard !Task.isCancelled else { return nil }
        let passengerLines = world.lines.filter { !$0.isFreight && $0.stops.count >= 2 }
        guard !passengerLines.isEmpty else { return nil }
        let taiwan = Self.isTaiwanMap(world)
        let edges = world.closedTrack + world.closingTrack
        isDrill = edges.isEmpty
        if isDrill {
            guard let example = Self.drill(
                highSpeed: passengerLines.contains(where: \.isHighSpeed),
                passengerLines: passengerLines, world: world, isTaiwan: taiwan, in: language
            ) else { return nil }
            estimates = [example]
            return
        }

        // As in TrackClosureImpact, restore the baseline on a private value
        // copy only. Compare integer legs, not the network-wide daily total.
        var baseline = world
        for edge in edges {
            guard !Task.isCancelled else { return nil }
            do { try baseline.openTrack(edge) } catch { return nil }
        }
        var results: [Estimate] = []
        for line in passengerLines {
            guard !Task.isCancelled else { return nil }
            guard let parts = world.lineDrivenParts(line.id), !parts.broken.isEmpty,
                  let open = baseline.lineDrivenParts(line.id) else { continue }
            let gaps = Self.gaps(open: open, current: parts, ring: line.isRing)
            guard !gaps.isEmpty else { continue }
            let headway = baseline.lineHeadway(line.id, at: .peak)
            let pairs = headway.map { max(1, 60 / max(1, Int($0))) } ?? (line.isHighSpeed ? 6 : 2)
            for gap in gaps {
                guard !Task.isCancelled else { return nil }
                if let estimate = Self.live(gap, line: line, parts: parts, pairs: pairs, world: world, isTaiwan: taiwan) {
                    results.append(estimate)
                }
            }
        }
        guard !Task.isCancelled, !results.isEmpty else { return nil }
        estimates = results
    }

    /// Decision 1655: CountryLookup defaults to TW outside its coverage, so
    /// check Taiwan's geographic bounds alongside the country code.
    private static func isTaiwanMap(_ world: GameWorld) -> Bool {
        guard let anchor = world.geoAnchor else { return false }
        return (215_000_000...265_000_000).contains(anchor.latitude)
            && (1_180_000_000...1_225_000_000).contains(anchor.longitude)
            && CountryLookup.country(at: anchor) == "TW"
    }

    private static func sampleSection(of line: ServiceLine, in world: GameWorld) -> (from: String, to: String)? {
        let stops = line.stops
        guard stops.count >= 2 else { return nil }
        let preferred = stops.count >= 4 ? stops.count / 2 - 1 : 0
        let indices = [preferred] + (0..<(stops.count - 1)).filter { $0 != preferred }
        for index in indices {
            if let from = world.station(id: stops[index]), let to = world.station(id: stops[index + 1]) {
                return (from.name, to.name)
            }
        }
        return nil
    }

    /// The two complete, road-open exercises from decision 1564. Keep their
    /// inputs together, never read the audit's expected strings for display.
    /// Decision 1655: keep Taiwan corridor names on Taiwan maps only; use a
    /// live section from the current network (or neutral fallback) elsewhere.
    private static func drill(
        highSpeed: Bool, passengerLines: [ServiceLine], world: GameWorld, isTaiwan: Bool, in language: DisplayLanguage
    ) -> Estimate? {
        let cases = TaiwanRailDisasterBusBridgeSpec.standardAuditCases
        guard case .bridge(let request)? = cases.first(where: { $0.id == (highSpeed ? "C07" : "C03") })?.input,
              case .turnback(let turnback)? = cases.first(where: { $0.id == (highSpeed ? "C08" : "C04") })?.input,
              request.corridorID == turnback.corridorID else { return nil }
        let first: String
        let second: String
        let corridor: String
        if isTaiwan {
            first = highSpeed ? language.text("Miaoli", "苗栗") : language.text("Fenglin", "鳳林")
            second = highSpeed ? language.text("Taichung", "台中") : language.text("Yuli", "玉里")
            let railway = highSpeed ? language.text("Taiwan High Speed Rail", "台灣高鐵")
                                    : language.text("Taiwan Railway", "台鐵")
            corridor = "\(railway) · \(first) ↔ \(second)"
        } else {
            let sampleLine = (highSpeed ? passengerLines.first(where: \.isHighSpeed) : nil) ?? passengerLines.first
            if let sampleLine, let section = Self.sampleSection(of: sampleLine, in: world) {
                first = section.from
                second = section.to
                corridor = "\(sampleLine.name) · \(first) ↔ \(second)"
            } else {
                first = language.text("Station A", "甲站")
                second = language.text("Station B", "乙站")
                let railway = highSpeed
                    ? language.text("High-speed rail sample", "高鐵示範路線")
                    : language.text("Trunk rail sample", "幹線鐵路示範")
                corridor = "\(railway) · \(first) ↔ \(second)"
            }
        }
        return Estimate(request: request, corridor: corridor,
                        metres: turnback.blockedToMeters - turnback.blockedFromMeters,
                        turnback: turnback, firstStation: first, secondStation: second, isTaiwan: isTaiwan)
    }

    private struct Gap {
        let from: Int
        var to: Int
        var metres: Int
    }

    /// Combine consecutive lost legs (e.g. both sides of a closed platform).
    /// Ignore legs already broken before the closure and surviving parallel routes.
    private static func gaps(open: LineDrivenParts, current: LineDrivenParts, ring: Bool) -> [Gap] {
        let broken = Set(current.broken)
        var gaps: [Gap] = []
        for journey in open.journeys {
            for leg in journey.legs where ring || leg.from < leg.to {
                guard broken.contains(.init(from: leg.from, to: leg.to))
                        || (!ring && broken.contains(.init(from: leg.to, to: leg.from))) else { continue }
                let metres = max(1, Int(leg.path.distance / WorldCoordinate.unitsPerMetre))
                if var last = gaps.last, last.to == leg.from, last.from != leg.to {
                    last.to = leg.to
                    last.metres += metres
                    gaps[gaps.count - 1] = last
                } else {
                    gaps.append(Gap(from: leg.from, to: leg.to, metres: metres))
                }
            }
        }
        return gaps
    }

    private static func live(_ gap: Gap, line: ServiceLine, parts: LineDrivenParts,
                             pairs: Int, world: GameWorld, isTaiwan: Bool) -> Estimate? {
        guard let from = world.station(id: line.stops[gap.from]),
              let to = world.station(id: line.stops[gap.to]),
              gap.metres <= C.maximumInputValue else { return nil }

        // Size the service for the busier end. Only count queues for this
        // line going across the cut. Daily origins proxy new arrivals.
        func waiting(at station: StationID, across: Set<StationID>) -> Int? {
            var count = 0
            for group in world.waitingPassengers(at: station)
                where group.line == line.id && across.contains(group.destination) {
                guard group.count <= Int64(C.maximumInputValue - count) else { return nil }
                count += Int(group.count)
            }
            return count
        }
        // A ring has no terminal beyond either end. Count only riders
        // between the two endpoints, not everyone on the intact arc.
        let towardEnd: Set<StationID> = line.isRing ? [to.id] : Set(line.stops[gap.to...])
        let towardStart: Set<StationID> = line.isRing ? [from.id] : Set(line.stops[...gap.from])
        guard let firstQueue = waiting(at: from.id, across: towardEnd),
              let secondQueue = waiting(at: to.id, across: towardStart) else { return nil }
        let daily = max(world.stationDemand(of: from.id)?.dailyTrips ?? 0,
                        world.stationDemand(of: to.id)?.dailyTrips ?? 0)
        let id = "line-\(line.id.rawValue)-\(gap.from)"
        let seconds = Engine.ceilDiv(gap.metres, 10) // road follows rail at 36 km/h
        let request = DisasterBusBridgeRequest(
            corridorID: id, railOperator: line.isHighSpeed ? .thsr : .tra, roadOpen: true,
            outboundSec: seconds, turnLoadSec: C.defaultTurnLoadSec,
            returnSec: seconds, turnUnloadSec: C.defaultTurnUnloadSec,
            targetHeadwaySec: line.isHighSpeed ? 300 : 600, availableBuses: line.isHighSpeed ? 12 : 18,
            busCapacityPax: C.defaultBusCapacityPax, standingPax: C.standingPaxAllowed,
            strandedPax: max(firstQueue, secondQueue), arrivalRatePerHour: Engine.ceilDiv(Int(daily), 24),
            alternate: .noAlternate, alternateSparePaxPerHour: 0)

        // Only a surviving round trip proves the train can turn back.
        // Rebase chainage when only the far side survives (1564 requires a north side).
        let roundTrips = parts.journeys.filter { !$0.isRing }
        let left = roundTrips.first { $0.legs.map(\.to).max() == gap.from }
        let right = roundTrips.first { $0.legs.first?.from == gap.to }
        func side(_ journey: LineJourney, at metres: Int) -> DisasterBusBridgeTurnbackSide {
            // The contract limits station tokens to 16 characters. Show the
            // player's full station name separately, even for very long names.
            .init(station: metres == 0 ? "near" : "far", chainageMeters: metres, turnbackTracks: 1,
                  runSec: max(1, Int(journey.roundTripSeconds / 2 - journey.terminalDwellSeconds)),
                  turnaroundSec: Int(journey.terminalDwellSeconds))
        }
        let turnback = (left ?? right).map { first in
            DisasterBusBridgeTurnbackRequest(
                corridorID: id, blockedFromMeters: 0, blockedToMeters: gap.metres,
                north: side(first, at: 0), south: left == nil ? nil : right.map { side($0, at: gap.metres) },
                scheduledPairsPerHour: pairs, availableTrainsets: line.assignedTrains.count)
        }
        return Estimate(request: request, corridor: "\(line.name) · \(from.name) ↔ \(to.name)",
                        metres: gap.metres, turnback: turnback, firstStation: left == nil ? to.name : from.name,
                        secondStation: turnback?.south == nil ? nil : to.name, isTaiwan: isTaiwan)
    }
}

extension TrackClosureBusBridgeAdvisor {
    public func title(in language: DisplayLanguage) -> String {
        isDrill
            ? language.text("Emergency bus bridge drill", "應變接駁預案試算")
            : language.text("Replacement buses and train turnbacks during a closure", "區間中斷公車接駁與雙端折返試算")
    }

    public func note(in language: DisplayLanguage) -> String {
        isDrill
            ? language.text("Practice only. No buses will be dispatched and no fees charged.",
                            "僅供演練，不會實際派車或扣款。")
            : language.text("Each estimate assumes open roads and covers one section. No trains are rescheduled or fees charged.",
                            "假設公路暢通，各區間分開試算，不會變更班次或扣款。")
    }
}

extension TrackClosureBusBridgeAdvisor.Estimate {
    public func fleetText(in language: DisplayLanguage) -> String {
        let fleet = bridge.fleet
        let need = fleet.requiredBuses.groupedText
        let available = fleet.dispatchedBuses.groupedText
        let capacity = fleet.hourlyCapacityPax.groupedText
        return language.text(
            "Coaches required \(need) · Available to dispatch \(available) · \(capacity) seats per hour each way",
            "需大客車 \(need) 輛，可派 \(available) 輛，單向每小時 \(capacity) 席")
    }

    public func guidanceText(in language: DisplayLanguage) -> String {
        let advice: String
        switch bridge.guidance {
        case .busBridgeOnly:
            advice = language.text("Direct passengers to the replacement buses.", "引導旅客搭乘接駁公車。")
        case .rerouteViaOtherTrunk:
            advice = isTaiwan
                ? language.text("Direct some passengers to Taiwan Railway express trains.", "引導部分旅客改搭台鐵自強號。")
                : language.text("Direct some passengers to parallel trunk express trains.", "引導部分旅客改搭替代幹線列車。")
        case .suspendOriginTicketing:
            advice = language.text("Pause ticket sales into the closed section.", "建議停售前往中斷區間的車票。")
        case .emergencyEvacWithRefund:
            advice = language.text("Evacuate passengers and offer full refunds.", "疏散旅客並全額退票。")
        }
        let waiting = request.strandedPax.groupedText
        let arrivals = request.arrivalRatePerHour.groupedText
        let queue = language.text("Waiting \(waiting) · Arriving per hour \(arrivals)",
                                  "滯留 \(waiting) 人，每小時預計再到 \(arrivals) 人")
        if bridge.refundsAll || bridge.afterDrainMin == 0 { return queue + "\n" + advice }
        let clearance: String
        if let minutes = bridge.afterDrainMin {
            clearance = language.text("Queue clears in \(minutes.groupedText) min.",
                                      "預計 \(minutes.groupedText) 分鐘後疏運完畢。")
        } else {
            clearance = language.text("The queue will not clear.", "仍無法疏運完畢。")
        }
        return queue + "\n" + advice + " " + clearance
    }

    public func turnbackText(in language: DisplayLanguage) -> String {
        guard let turnback else {
            return language.text("No section is available for a return trip.", "沒有可往返的折返區間。")
        }
        func description(_ station: String, _ side: TaiwanRailDisasterBusBridgeEngine.TurnbackSidePlan) -> String {
            let sets = side.trainsetsAssigned.groupedText
            let need = side.trainsetsNeeded.groupedText
            let pairs = side.pairsPerHour.groupedText
            return language.text(
                "Turn back at \(station) · \(sets) of \(need) trainsets · \(pairs) round trips per hour",
                "\(station) 折返 · 分配 \(sets) 組，需 \(need) 組 · 每小時 \(pairs) 對")
        }
        var rows = [description(firstStation, turnback.north)]
        if let secondStation, let south = turnback.south {
            rows.append(description(secondStation, south))
        }
        return rows.joined(separator: "\n")
    }

    public func settlementText(in language: DisplayLanguage, currency: DisplayCurrency = .active) -> String {
        let payment = Money(Int64(settlement.payableNtd) * 100).moneyText(in: currency)
        return language.text("First-hour payment to the bus operator · \(payment) · No extra fare for ticket holders",
                             "首小時客運業者結算 \(payment) · 持票旅客免補差額")
    }
}
