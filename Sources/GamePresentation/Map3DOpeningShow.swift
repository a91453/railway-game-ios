import Foundation
import GameCore

/// Decision 2173: the opening's fireworks, ten seconds over the place the
/// camera looks at, by day too: when a festival mission is done, or when
/// the player presses its card's button. The flowers are the New Year's
/// (``Map3DNewYearFireworks``), drawn the same way; which go up, where and
/// in what colours is written here, so every show is the same one.
///
/// A picture only: nothing of the game's rules reads it and nothing is
/// saved. None with the settings' "Festive decorations" off or with Reduce
/// Motion on.
public struct Map3DOpeningShow: Sendable {
    /// How long it lasts, seconds: the last star is out by then.
    public static let seconds: Double = 10

    /// When it began, seconds since the reference date.
    let begins: Double
    /// The ground it goes up from, and how large it is beside the New
    /// Year's: the farther the camera, the larger, so it fills the same
    /// share of the picture.
    let base: Map3DPoint
    let scale: Float

    /// The camera's distance at which it is the New Year's own size.
    static let ownSizeDistance: Float = 1_000
    static let leastScale: Float = 0.15
    /// Seen from beside a train or from its cab, it goes up this far
    /// ahead, this large.
    static let closeBy: Float = 220
    static let ahead: Float = 450
    static let aheadScale: Float = 0.55
    /// How bright it is by day; at night 1.
    static let dayLight: Float = 0.9

    /// Begins at `date` where `camera` looks. `ground` is the height under
    /// a point of the scene.
    public init(at date: Date, camera: Map3DCamera, ground: (_ x: Float, _ z: Float) -> Float) {
        begins = date.timeIntervalSinceReferenceDate
        let eye = camera.eye, target = camera.target
        let level = Map3DPoint(target.x - eye.x, 0, target.z - eye.z), reach = level.length
        // Nearly level and close by, as when following a train: ahead.
        if camera.distance < Self.closeBy, reach > abs(eye.y - target.y) {
            let at = eye + level * (Self.ahead / reach)
            base = Map3DPoint(at.x, ground(at.x, at.z), at.z)
            scale = Self.aheadScale
        } else {
            base = Map3DPoint(target.x, ground(target.x, target.z), target.z)
            scale = max(camera.distance / Self.ownSizeDistance, Self.leastScale)
        }
    }

    /// Whether every star is out at `date`.
    public func isOver(at date: Date) -> Bool {
        let seconds = date.timeIntervalSinceReferenceDate - begins
        return seconds < 0 || seconds >= Self.seconds
    }

    /// The stars at `date` seen from `eye` in a light whose
    /// ``Map3DLighting/night`` is `night`; `light` halves each flower's.
    public func stars(at date: Date, night: Float, light: Bool = false, eye: Map3DPoint) -> [Map3DNewYearFireworks.Star] {
        guard !isOver(at: date) else { return [] }
        let seconds = date.timeIntervalSinceReferenceDate - begins
        let shown = Self.dayLight + (1 - Self.dayLight) * Map3DNewYearFireworks.darkness(night)
        var stars: [Map3DNewYearFireworks.Star] = []
        for shell in Self.shells where seconds >= shell.waits && seconds < shell.ends {
            Map3DNewYearFireworks.add(shell, at: seconds - shell.waits, over: base, shown: shown, light: light, eye: eye, scale: scale, to: &stars)
        }
        return Array(stars.prefix(Map3DNewYearFireworks.mostStars(light: light)))
    }

    /// What goes up: when, where from the middle and how high (metres at
    /// its own size), in the opening's gold, red and cream with the sky's blue.
    static let shells: [Map3DNewYearFireworks.Shell] = {
        let gold = Map3DPalette.fireworkGold, red = Map3DPalette.fireworkRed, cream = Map3DPalette.fireworkCream
        let blue = Map3DPalette.fireworkBlue, orange = Map3DPalette.fireworkOrange
        typealias Row = (flower: Map3DNewYearFireworks.Flower, waits: Double, climbs: Double, east: Float, south: Float, height: Float, colours: (UInt32, UInt32))
        let rows: [Row] = [
            (.peony, 0, 1, 0, 0, 200, (gold, red)),
            (.ring, 0.9, 1, -80, 20, 170, (red, cream)),
            (.peony, 1.6, 1, 85, -15, 185, (blue, cream)),
            (.ring, 2.5, 1, 15, 40, 235, (gold, red)),
            (.peony, 3.1, 1, -95, -25, 210, (red, gold)),
            (.willow, 3.8, 1.1, 60, 25, 250, (gold, gold)),
            (.peony, 4.6, 1, -20, -40, 165, (orange, blue)),
            (.willow, 4.8, 1.1, -65, 10, 240, (gold, gold)),
            // The last three together.
            (.peony, 6.4, 0.9, -90, 0, 190, (red, gold)),
            (.peony, 6.6, 0.9, 90, 0, 190, (blue, cream)),
            (.peony, 6.7, 0.9, 0, 0, 245, (gold, cream)),
        ]
        return rows.enumerated().map { number, row in
            Map3DNewYearFireworks.Shell(
                flower: row.flower, seed: Map3DNewYearFireworks.mix(0x2173 &+ UInt64(number)), east: row.east, south: row.south, height: row.height,
                radius: min(row.height * 0.5, 115) * (row.flower == .willow ? 0.85 : 1), waits: row.waits, climbs: row.climbs, from: 4,
                colours: (outer: row.colours.0, inner: row.colours.1)
            )
        }
    }()
}
