import GameCore

// What the player sees of the curve speed limits (ARCHITECTURE decision
// 217): no signs on the map, but the followed or selected train says when
// it is held to a curve's limit or braking for one, and the drawing loupe
// says how fast the radius under the finger may be run.

extension CurveLimitReading {
    /// "Curve limit 60 km/h" or "Curve ahead: 60 km/h".
    public func text(in language: DisplayLanguage) -> String {
        ahead
            ? language.text("Curve ahead: \(speed) km/h", "前方彎道 \(speed) km/h")
            : language.text("Curve limit \(speed) km/h", "彎道限速 \(speed) km/h")
    }
}

extension TrackCurvature {
    /// "Up to 105 km/h" for a curve of `radius` world units, or `nil` for
    /// one with no limit (or none at all).
    public static func speedText(_ radius: Double?, in language: DisplayLanguage) -> String? {
        guard let radius, radius.isFinite else { return nil }
        let metres = Int64(radius / Double(WorldCoordinate.unitsPerMetre))
        guard let speed = CurveSpeedLimit.speed(radiusMetres: metres) else { return nil }
        return language.text("up to \(speed) km/h", "可跑 \(speed) km/h")
    }
}

extension NetworkPreview {
    /// "Radius 320 m · up to 75 km/h" with the curve limits on, or just the
    /// radius (see ``radiusText(in:)``).
    ///
    /// Decision 826: with ``marks`` worked out, the speed is GameCore's
    /// lowest posted limit along the stretch, the one its colour on the map
    /// shows, rather than the radius's own.
    public func radiusText(in language: DisplayLanguage, curveSpeedLimits: Bool) -> String {
        let radius = tightestRadius
        let speed: String? = marks.map { marks in
            marks.lowestSpeed.map { language.text("up to \($0) km/h", "可跑 \($0) km/h") }
        } ?? TrackCurvature.speedText(radius, in: language)
        guard curveSpeedLimits, let speed else {
            return TrackCurvature.radiusText(radius, in: language)
        }
        return "\(TrackCurvature.radiusText(radius, in: language)) · \(speed)"
    }
}
