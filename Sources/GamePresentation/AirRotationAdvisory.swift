import GameCore

// Decision 1407: a read-only reckoner for one aircraft flying several legs
// in a row. It answers three questions about a rotation a player (or a
// later rule) proposes, without changing how GameCore flies an air route
// (``AirRoute``, decision 758), its saves or its golden scenarios:
//
// 1. How long each aircraft size needs on the ground between two legs
//    (``AirRotationAdvisory/TurnaroundProfile``): the shortest physical
//    turnaround and the scheduled one, whose difference is the slack a
//    late arrival can use up.
// 2. How a late arrival carries to the legs after it
//    (``AirRotationAdvisory/evaluateRotation(_:size:service:initialDelayMinutes:)``):
//    the next departure is late by `max(0, arrivalDelay − slack)`, slack
//    being the scheduled turn less the shortest one (AhmadBeygi, Cohn and
//    Lapp 2008, §3.2.2; the same rule in the Hong Kong Polytechnic
//    University's airline scheduling module). Whole minutes, no floating
//    point.
// 3. Whether each take-off and landing, once late, still falls inside its
//    airport's hours (``AirRotationAdvisory/AirportOperatingWindow``): the
//    catalogue's `firstHour`/`lastHour` (``AirportCatalog``), narrowed to
//    the minute where the catalogue's own notes give a curfew to the minute
//    (Kaohsiung's to 06:30), with Hong Kong's night noise hours as a note.
//
// GameCore's ``AirRoute/turnaroundMinutes`` (45) is the narrow-body's
// scheduled turn here; ``AirRoute/groundMinutes`` (30) is taxiing,
// climbing out and coming in, part of each flight, and never slack.

public enum AirRotationAdvisory {
    /// How much is done on the ground between two legs.
    public enum ServiceLevel: String, CaseIterable, Hashable, Sendable {
        /// A quick turn: no cleaning or catering, little fuel, both doors
        /// (the low-cost carriers' turn, the manufacturers' minimum
        /// servicing).
        case quick
        /// A full turn: everyone off and on, fuel, catering, cleaning,
        /// water and toilets.
        case full
    }

    /// The minutes an aircraft size needs between landing and leaving
    /// again (decision 1407's table).
    public struct TurnaroundProfile: Hashable, Sendable {
        public let size: AircraftSize
        /// The shortest quick turn: below it the aircraft cannot leave.
        public let minimumMinutes: Int64
        /// The shortest full-service turn.
        public let minimumFullServiceMinutes: Int64
        /// The turn a timetable gives it, buffer included.
        public let scheduledMinutes: Int64

        /// The shortest turn of `service`.
        public func minimumMinutes(for service: ServiceLevel) -> Int64 {
            switch service {
            case .quick: minimumMinutes
            case .full: minimumFullServiceMinutes
            }
        }

        /// The minutes of a scheduled turn a late arrival can use up.
        public func slackMinutes(for service: ServiceLevel = .quick) -> Int64 {
            max(0, scheduledMinutes - minimumMinutes(for: service))
        }

        /// The profile of `size`. Narrow-body 25/38/45: Ryanair's 25 and the
        /// older A320's 25 quick and 38 full, EUROCONTROL's median
        /// scheduled turn of a medium aircraft (45). Wide-body 34/62/90:
        /// the A350-900's minimum and full servicing, EUROCONTROL's
        /// median scheduled turn of a heavy one (90). Regional 20/20/30:
        /// the E190's some 20 minutes and ten of buffer. Commuter
        /// 15/15/20: this project's estimate, a nineteen-seater being a
        /// fifth of a regional jet's load.
        public static func of(_ size: AircraftSize) -> TurnaroundProfile {
            switch size {
            case .commuter:
                TurnaroundProfile(size: size, minimumMinutes: 15, minimumFullServiceMinutes: 15, scheduledMinutes: 20)
            case .regional:
                TurnaroundProfile(size: size, minimumMinutes: 20, minimumFullServiceMinutes: 20, scheduledMinutes: 30)
            case .narrowBody:
                TurnaroundProfile(size: size, minimumMinutes: 25, minimumFullServiceMinutes: 38, scheduledMinutes: 45)
            case .wideBody:
                TurnaroundProfile(size: size, minimumMinutes: 34, minimumFullServiceMinutes: 62, scheduledMinutes: 90)
            }
        }
    }

    /// The minutes of a day.
    public static let minutesPerDay: Int64 = 1_440
    /// The margin a rotation's last landing should leave before its
    /// airport closes, so a late day ends on the ground rather than in a
    /// cancellation: twice the 7–16 minutes real turns overrun their
    /// schedule, rounded (this project's estimate).
    public static let curfewMarginMinutes: Int64 = 30

    /// The delay a late arrival carries to the next departure of the same
    /// aircraft: what the scheduled turn's slack over the shortest one
    /// does not absorb. A scheduled turn shorter than the shortest adds
    /// its shortfall, since the aircraft cannot leave sooner.
    public static func propagatedDelay(arrivalDelayMinutes: Int64, scheduledTurnMinutes: Int64, minimumTurnMinutes: Int64) -> Int64 {
        max(0, max(0, arrivalDelayMinutes) - (scheduledTurnMinutes - minimumTurnMinutes))
    }

    /// When an airport's flights may land and leave: minutes after local
    /// midnight, both ends allowed.
    public struct AirportOperatingWindow: Hashable, Sendable {
        /// The catalogue's key (``AirportCatalog``), `tpe1`, `khh`.
        public let key: String
        /// The catalogue's hours, unchanged.
        public let catalogFirstHour: Int
        public let catalogLastHour: Int
        /// The first and last minutes flights may land or leave in.
        public let openMinute: Int64
        public let closeMinute: Int64
        /// Night hours an airport with no curfew still flies quieter in
        /// (fewer runways, noise routes); `nil` when it has none.
        public let quietHours: QuietHours?

        /// Minutes after midnight, running over midnight when the start
        /// is later than the end.
        public struct QuietHours: Hashable, Sendable {
            public let start: Int64
            public let end: Int64
        }

        /// Whether it is open all day.
        public var isAllDay: Bool {
            openMinute == 0 && closeMinute == AirRotationAdvisory.minutesPerDay
        }

        /// Whether a flight at minute `minute` of the rotation (any day)
        /// keeps its hours.
        public func allows(_ minute: Int64) -> Bool {
            let clock = AirRotationAdvisory.clock(minute)
            return (openMinute...closeMinute).contains(clock) || minutesPastClose(minute) == 0
        }

        /// The minutes since it last closed, on the clock: 0 at the close.
        public func minutesPastClose(_ minute: Int64) -> Int64 {
            AirRotationAdvisory.clock(AirRotationAdvisory.clock(minute) - closeMinute)
        }

        /// The minutes until it next opens, on the clock: 0 at the opening.
        public func minutesBeforeOpen(_ minute: Int64) -> Int64 {
            AirRotationAdvisory.clock(openMinute - AirRotationAdvisory.clock(minute))
        }

        /// Whether minute `minute` falls in its quiet night hours.
        public func isQuiet(_ minute: Int64) -> Bool {
            guard let quietHours else { return false }
            let clock = AirRotationAdvisory.clock(minute)
            return quietHours.start <= quietHours.end
                ? clock >= quietHours.start && clock < quietHours.end
                : clock >= quietHours.start || clock < quietHours.end
        }

        /// The hours of the catalogue's place `key` (and `tpe`, Taoyuan as
        /// a destination, for its first terminal); `nil` for a key the
        /// catalogue does not hold.
        public static func of(_ key: String) -> AirportOperatingWindow? {
            all.first { $0.key == (key == "tpe" ? "tpe1" : key) }
        }

        /// Every place of the catalogue, in its order.
        public static let all: [AirportOperatingWindow] = (AirportCatalog.places + AirportCatalog.overseasPlaces).map { place in
            let minutes = refinedMinutes[place.key]
            return AirportOperatingWindow(
                key: place.key, catalogFirstHour: place.firstHour, catalogLastHour: place.lastHour,
                openMinute: minutes?.open ?? Int64(place.firstHour) * 60,
                closeMinute: minutes?.close ?? Int64(place.lastHour) * 60,
                quietHours: quietMinutes[place.key]
            )
        }

        /// The hours to the minute where the catalogue's notes give them
        /// and its whole hours round them outward: Kaohsiung's curfew to
        /// 06:30; Kumamoto's, Yamaguchi Ube's and Miyazaki's 07:30 to
        /// 21:30; Iwakuni Kintaikyo's and Oita's 07:30 to 22:30; Iki's
        /// 08:30 to 19:00.
        static let refinedMinutes: [String: (open: Int64, close: Int64)] = [
            "khh": (390, 1_440),
            "kmj": (450, 1_290), "ubj": (450, 1_290), "kmi": (450, 1_290),
            "iwk": (450, 1_350), "oit": (450, 1_350),
            "iki": (510, 1_140),
        ]

        /// Hong Kong flies all night with no curfew, but 23:00 to 07:00 on
        /// its night routes and runway directions (the Civil Aviation
        /// Department's and the Airport Authority's noise pages).
        static let quietMinutes: [String: QuietHours] = [
            "hkg": QuietHours(start: 1_380, end: 420),
        ]
    }

    /// One leg of a rotation. Each time is the local clock of the airport
    /// it happens at, in minutes from midnight of the rotation's first
    /// day, so a later day's minutes run past 1,440.
    public struct RotationLeg: Hashable, Sendable {
        /// The catalogue's keys of the airports it leaves and lands at.
        public let origin: String
        public let destination: String
        public let departureMinute: Int64
        public let arrivalMinute: Int64
        /// Delay the leg makes itself, in the air or on its own ground.
        public let addedDelayMinutes: Int64

        public init(origin: String, destination: String, departureMinute: Int64, arrivalMinute: Int64, addedDelayMinutes: Int64 = 0) {
            self.origin = origin
            self.destination = destination
            self.departureMinute = departureMinute
            self.arrivalMinute = arrivalMinute
            self.addedDelayMinutes = addedDelayMinutes
        }
    }

    /// When a flight happens.
    public enum Phase: String, Hashable, Sendable {
        case departure
        case arrival
    }

    /// What a rotation's check found. `leg` is the leg's index.
    public enum RotationIssue: Hashable, Sendable {
        /// The leg's times run backwards or before the rotation's day.
        case invalidTimes(leg: Int)
        /// The catalogue holds no such airport.
        case unknownAirport(leg: Int, key: String)
        /// The leg does not leave from where the one before landed.
        case disconnectedAirport(leg: Int, arrivedAt: String, departsFrom: String)
        /// The scheduled turn before the leg is shorter than the shortest.
        case infeasibleTurnaround(leg: Int, scheduledMinutes: Int64, minimumMinutes: Int64)
        /// The scheduled turn before the leg is just the shortest: any late
        /// arrival carries whole.
        case noBuffer(leg: Int)
        /// A take-off or landing, once late, falls outside its airport's
        /// hours.
        case curfewBreach(leg: Int, airport: String, phase: Phase, minuteOfDay: Int64, minutesPastClose: Int64, minutesBeforeOpen: Int64)
        /// A take-off or landing falls in its airport's quiet night hours.
        case quietHours(leg: Int, airport: String, phase: Phase, minuteOfDay: Int64)
        /// The last landing keeps its airport's hours by less than
        /// ``AirRotationAdvisory/curfewMarginMinutes``.
        case thinCurfewMargin(leg: Int, airport: String, minutesBeforeClose: Int64)

        /// Whether the rotation cannot be flown as planned.
        public var blocksRotation: Bool {
            switch self {
            case .invalidTimes, .unknownAirport, .disconnectedAirport, .infeasibleTurnaround, .curfewBreach: true
            case .noBuffer, .quietHours, .thinCurfewMargin: false
            }
        }
    }

    /// One leg once the delays before it are carried.
    public struct LegOutcome: Hashable, Sendable {
        public let leg: RotationLeg
        /// The scheduled turn before it and the shortest; 0 for the first.
        public let scheduledTurnMinutes: Int64
        public let minimumTurnMinutes: Int64
        /// The minutes of the turn's slack the arrival's delay used up.
        public let absorbedMinutes: Int64
        public let departureDelayMinutes: Int64
        public let arrivalDelayMinutes: Int64

        public var actualDepartureMinute: Int64 { leg.departureMinute + departureDelayMinutes }
        public var actualArrivalMinute: Int64 { leg.arrivalMinute + arrivalDelayMinutes }
    }

    /// A rotation's legs and what was found.
    public struct RotationResult: Hashable, Sendable {
        public let size: AircraftSize
        public let service: ServiceLevel
        public let legs: [LegOutcome]
        public let issues: [RotationIssue]

        /// Whether nothing stops it flying as planned.
        public var isFeasible: Bool { !issues.contains { $0.blocksRotation } }
        /// The last landing's delay.
        public var finalArrivalDelayMinutes: Int64 { legs.last?.arrivalDelayMinutes ?? 0 }
        /// The minutes of delay the turns absorbed.
        public var totalAbsorbedMinutes: Int64 { legs.reduce(0) { $0 + $1.absorbedMinutes } }
    }

    /// `legs` flown by one aircraft of `size` in order, the first leaving
    /// `initialDelayMinutes` late.
    public static func evaluateRotation(_ legs: [RotationLeg], size: AircraftSize, service: ServiceLevel = .quick,
                                        initialDelayMinutes: Int64 = 0) -> RotationResult {
        let minimum = TurnaroundProfile.of(size).minimumMinutes(for: service)
        var outcomes: [LegOutcome] = []
        var issues: [RotationIssue] = []
        for (index, leg) in legs.enumerated() {
            if leg.departureMinute < 0 || leg.arrivalMinute < leg.departureMinute {
                issues.append(.invalidTimes(leg: index))
            }
            for key in [leg.origin, leg.destination] where AirportOperatingWindow.of(key) == nil {
                issues.append(.unknownAirport(leg: index, key: key))
            }
            var turn: Int64 = 0, turnMinimum: Int64 = 0, absorbed: Int64 = 0
            let departureDelay: Int64
            if let previous = outcomes.last {
                if previous.leg.destination != leg.origin {
                    issues.append(.disconnectedAirport(leg: index, arrivedAt: previous.leg.destination, departsFrom: leg.origin))
                }
                turn = leg.departureMinute - previous.leg.arrivalMinute
                turnMinimum = minimum
                if turn < minimum {
                    issues.append(.infeasibleTurnaround(leg: index, scheduledMinutes: turn, minimumMinutes: minimum))
                } else if turn == minimum {
                    issues.append(.noBuffer(leg: index))
                }
                departureDelay = propagatedDelay(arrivalDelayMinutes: previous.arrivalDelayMinutes,
                                                 scheduledTurnMinutes: turn, minimumTurnMinutes: minimum)
                absorbed = min(previous.arrivalDelayMinutes, max(0, turn - minimum))
            } else {
                departureDelay = max(0, initialDelayMinutes)
            }
            let outcome = LegOutcome(leg: leg, scheduledTurnMinutes: turn, minimumTurnMinutes: turnMinimum, absorbedMinutes: absorbed,
                                     departureDelayMinutes: departureDelay,
                                     arrivalDelayMinutes: departureDelay + max(0, leg.addedDelayMinutes))
            outcomes.append(outcome)
            check(outcome, index: index, issues: &issues)
        }
        if let last = outcomes.last, let window = AirportOperatingWindow.of(last.leg.destination), !window.isAllDay,
           window.allows(last.actualArrivalMinute) {
            let left = clock(window.closeMinute - clock(last.actualArrivalMinute))
            if left < curfewMarginMinutes {
                issues.append(.thinCurfewMargin(leg: outcomes.count - 1, airport: last.leg.destination, minutesBeforeClose: left))
            }
        }
        return RotationResult(size: size, service: service, legs: outcomes, issues: issues)
    }

    /// The hours checks of one leg's take-off and landing.
    private static func check(_ outcome: LegOutcome, index: Int, issues: inout [RotationIssue]) {
        let flights: [(String, Phase, Int64)] = [
            (outcome.leg.origin, .departure, outcome.actualDepartureMinute),
            (outcome.leg.destination, .arrival, outcome.actualArrivalMinute),
        ]
        for (key, phase, minute) in flights {
            guard let window = AirportOperatingWindow.of(key) else { continue }
            if !window.allows(minute) {
                issues.append(.curfewBreach(leg: index, airport: key, phase: phase, minuteOfDay: clock(minute),
                                            minutesPastClose: window.minutesPastClose(minute),
                                            minutesBeforeOpen: window.minutesBeforeOpen(minute)))
            } else if window.isQuiet(minute) {
                issues.append(.quietHours(leg: index, airport: key, phase: phase, minuteOfDay: clock(minute)))
            }
        }
    }

    /// `minute` on a day's clock, 0 to 1,439.
    static func clock(_ minute: Int64) -> Int64 {
        let remainder = minute % minutesPerDay
        return remainder < 0 ? remainder + minutesPerDay : remainder
    }
}
