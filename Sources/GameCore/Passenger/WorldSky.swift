// Today's sky over the map and what it leaves of the rail's grip, for the
// screens and for a run driven by hand. Decision 2451: moved here from
// GamePresentation's `MapWeather` (decision 182), `Map3DRegionLook`
// (decision 799) and `ManualDrive.Rail` (decision 1234), so that the C
// interface reads them by the same rule. No rule of the world reads them.

/// What the sky does today (decision 182).
public enum WorldSky: Hashable, Sendable {
    case clear
    case rain
    case thunderstorm
    /// A typhoon blows over the map, whatever the day's weather.
    case typhoon
}

/// Decision 1234: the grip the weather leaves the rail for a run driven by
/// hand, by the names the C interface tells them by.
public enum RailCondition: String, CaseIterable, Hashable, Sendable {
    case dry
    /// A day of rain.
    case wet
    /// A thunderstorm, or a typhoon over the map.
    case storm
    /// Rain on a map under snow.
    case snow

    /// The rail's grip under `sky`, on a map under snow or not: dry under a
    /// clear sky, wet in rain, worse in a thunderstorm or a typhoon, and
    /// worst when it falls on a map under snow.
    public init(sky: WorldSky, snow: Bool) {
        switch sky {
        case .clear: self = .dry
        case .rain: self = snow ? .snow : .wet
        case .thunderstorm, .typhoon: self = snow ? .snow : .storm
        }
    }
}

extension GeoAnchor {
    /// Whether the ground round here is under snow (decision 799): north of
    /// 60° N (Rovaniemi is at 66.5°; Taiwan and Hong Kong are south of 26°).
    public var isUnderSnow: Bool { latitude >= 600_000_000 }
}

extension GameWorld {
    /// The typhoons blowing over the map today; none for a world without
    /// weather.
    public var typhoonsToday: [Typhoon] {
        let today = clock.now.seconds / GameTime.secondsPerDay
        return typhoons(onDay: today).filter { $0.isActive(onDay: today) }
    }

    /// Today's sky: a typhoon blowing today first, else the day's weather;
    /// clear for a world without weather.
    public var skyToday: WorldSky {
        guard disruptions != nil else { return .clear }
        guard typhoonsToday.isEmpty else { return .typhoon }
        return switch weather(onDay: clock.now.seconds / GameTime.secondsPerDay) {
        case .clear: .clear
        case .rain: .rain
        case .thunderstorm: .thunderstorm
        }
    }

    /// Decision 1234: the rail's grip today.
    public var railCondition: RailCondition {
        RailCondition(sky: skyToday, snow: geoAnchor?.isUnderSnow ?? false)
    }
}
