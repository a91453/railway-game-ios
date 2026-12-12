/// Read-only perceived time for one journey (decision 1316). A slider supplies
/// the entire extra delay for this scenario, separate from the on-time ride
/// and ordinary wait. No part of this calculation feeds back into routing.
public struct PerceivedJourneyTime: Equatable, Sendable {
    /// The same walk can receive only one weight.
    public enum TransferWalk: Equatable, Sendable {
        case standard(seconds: Int)
        case airport(seconds: Int)
    }

    public struct Component: Equatable, Sendable {
        public let seconds: Int
        public let perceivedHundredths: Int

        fileprivate init?(_ seconds: Int, weight: Int) {
            let (value, overflow) = seconds.multipliedReportingOverflow(by: weight)
            guard seconds >= 0, !overflow else { return nil }
            self.seconds = seconds
            perceivedHundredths = value
        }
    }

    public let onTimeInVehicle: Component
    public let standardWalk: Component
    public let airportWalk: Component
    public let wait: Component
    public let extraDelay: Component
    public let elapsedSeconds: Int
    public let perceivedHundredths: Int
    public var perceivedSeconds: Int { Self.roundedSeconds(perceivedHundredths) }
    /// True when the inputs come from a plan's whole-minute estimates.
    public let isScenarioEstimate: Bool

    /// Pass disjoint durations in seconds. Negative values and any product
    /// or total outside Int's range return nil.
    public init?(onTimeInVehicleSeconds: Int, transferWalk: TransferWalk = .standard(seconds: 0),
                 waitSeconds: Int, extraDelaySeconds: Int = 0) {
        self.init(ride: onTimeInVehicleSeconds, walk: transferWalk, wait: waitSeconds,
                  delay: extraDelaySeconds, isScenarioEstimate: false)
    }

    /// A plan rounds the whole ride and the walk between stations up to
    /// minutes. A supplied walk replaces that estimate. A platform walk
    /// cannot be recovered from a change flag or the route-choice penalty.
    public init?(option: JourneyPlan.Option, transferWalk: TransferWalk? = nil, extraDelaySeconds: Int = 0) {
        func seconds(_ minutes: Int64) -> Int? {
            guard let minutes = Int(exactly: minutes) else { return nil }
            let (value, overflow) = minutes.multipliedReportingOverflow(by: 60)
            return overflow ? nil : value
        }
        guard let ride = seconds(option.rideMinutes), let wait = seconds(option.waitMinutes),
              let walk = transferWalk ?? seconds(option.walkMinutes).map(TransferWalk.standard) else { return nil }
        self.init(ride: ride, walk: walk, wait: wait, delay: extraDelaySeconds, isScenarioEstimate: true)
    }

    private init?(ride: Int, walk: TransferWalk, wait: Int, delay: Int, isScenarioEstimate: Bool) {
        let (standard, airport) = switch walk {
        case .standard(let seconds): (seconds, 0)
        case .airport(let seconds): (0, seconds)
        }
        guard let inVehicle = Component(ride, weight: 100),
              let standardWalk = Component(standard, weight: 139),
              let airportWalk = Component(airport, weight: 187),
              let waiting = Component(wait, weight: 137),
              let extraDelay = Component(delay, weight: 301) else { return nil }

        var elapsed = 0
        var total = 0
        for part in [inVehicle, standardWalk, airportWalk, waiting, extraDelay] {
            let (sum, overflow) = total.addingReportingOverflow(part.perceivedHundredths)
            guard !overflow else { return nil }
            total = sum
            // Each weight is at least 100, so the checked sum bounds elapsed.
            elapsed += part.seconds
        }
        self.onTimeInVehicle = inVehicle
        self.standardWalk = standardWalk
        self.airportWalk = airportWalk
        self.wait = waiting
        self.extraDelay = extraDelay
        self.elapsedSeconds = elapsed
        self.perceivedHundredths = total
        self.isScenarioEstimate = isScenarioEstimate
    }

    /// Signed differences. Positive means this journey takes or feels longer.
    public struct Difference: Equatable, Sendable {
        public let elapsedSeconds: Int
        public let perceivedHundredths: Int
        public var perceivedSeconds: Int { PerceivedJourneyTime.roundedSeconds(perceivedHundredths) }
        public let isScenarioEstimate: Bool
    }

    /// Compare a transfer with a direct ride, or a delayed trip with its
    /// on-time baseline. Subtract before rounding, even for a subsecond gap.
    public func difference(from baseline: Self) -> Difference {
        Difference(elapsedSeconds: elapsedSeconds - baseline.elapsedSeconds,
                   perceivedHundredths: perceivedHundredths - baseline.perceivedHundredths,
                   isScenarioEstimate: isScenarioEstimate || baseline.isScenarioEstimate)
    }

    // Nearest second, ties away from zero. Adding 50 to the total could overflow.
    private static func roundedSeconds(_ hundredths: Int) -> Int {
        let (whole, fraction) = hundredths.quotientAndRemainder(dividingBy: 100)
        return whole + (abs(fraction) >= 50 ? fraction.signum() : 0)
    }
}
