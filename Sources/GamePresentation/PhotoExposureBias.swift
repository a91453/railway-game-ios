import Foundation
import GameCore

/// Decision 2315: the photo mode's exposure compensation, −2 to +2 EV in
/// thirds of a stop, as a camera's own dial. It changes only the light one
/// frame borrows (``PhotoModeLight/Frame``), never the game's.
public struct PhotoExposureBias: Equatable, Hashable, Sendable {
    /// The dial's ends, in thirds of a stop.
    public static let range: ClosedRange<Int> = -6...6
    /// The light as it is.
    public static let zero = PhotoExposureBias(steps: 0)
    /// Every stop of the dial, the darkest first.
    public static let all = range.map(PhotoExposureBias.init(steps:))

    /// Thirds of a stop from 0 EV, always within ``range``.
    public let steps: Int

    /// `steps` thirds of a stop, held at the dial's ends.
    public init(steps: Int) {
        self.steps = min(max(steps, Self.range.lowerBound), Self.range.upperBound)
    }

    public var ev: Float { Float(steps) / 3 }

    /// How many times the light: twice for each stop.
    public var gain: Float { powf(2, ev) }

    /// `change` thirds of a stop brighter (or, under 0, darker), held at
    /// the dial's ends.
    public func adjusted(by change: Int) -> PhotoExposureBias {
        // Held first, so no `change` overflows.
        let most = Self.range.upperBound - Self.range.lowerBound
        return PhotoExposureBias(steps: steps + min(max(change, -most), most))
    }

    /// The dial's figure, the same in every language: "+0.7 EV", "0 EV",
    /// "-1.3 EV".
    public var text: String {
        guard steps != 0 else { return "0 EV" }
        let tenths = (abs(steps) * 10 + 1) / 3
        return "\(steps < 0 ? "-" : "+")\(tenths / 10).\(tenths % 10) EV"
    }

    // MARK: - The light

    /// The light on a white roof (the sun straight on it and the sky's,
    /// ``Map3DLighting/sunLight`` and ``Map3DLighting/skyLight`` before the
    /// day's boost and the weather) up to which the dial is exact. Over
    /// the brightest hour's own 1.07, so 0 EV is never touched.
    static let shoulder: Float = 1.3
    /// What that light comes near and never passes: noon at +2 EV is
    /// bright, with the colours of its shaded sides still there.
    static let ceiling: Float = 2.6

    private static func whiteRoof(_ lighting: Map3DLighting) -> Float {
        lighting.sunStrength * 0.16 + lighting.ambient * 0.5
    }

    /// How many times brighter `lighting` is drawn: ``gain``, bent over
    /// from ``shoulder`` toward ``ceiling`` as film does, so each third of
    /// a stop still adds a little.
    func appliedGain(on lighting: Map3DLighting) -> Float {
        let light = Self.whiteRoof(lighting), wanted = light * gain
        guard gain > 1, light > 0, wanted > Self.shoulder else { return gain }
        let bend = max(Self.shoulder, light), room = Self.ceiling - bend
        guard room > 0 else { return 1 }
        return (bend + room * (1 - expf((bend - wanted) / room))) / light
    }

    /// `lighting` as this exposure draws it: the sun, the light from the
    /// sky and the ground, and the sky's own colours. A sky colour stops
    /// where its brightest channel is full, all three together, so its hue
    /// stays. The hour, the city's lights, the shadows' way, the moon and
    /// the weather are left as they are. ``zero`` gives `lighting` itself.
    public func exposed(_ lighting: Map3DLighting) -> Map3DLighting {
        guard self != .zero else { return lighting }
        let gain = appliedGain(on: lighting)
        func channels(_ colour: PopTravel.RGB) -> SIMD3<Float> { Map3DLighting.rgb(colour) * 255 }
        func scaled(_ colour: PopTravel.RGB) -> SIMD3<Float> {
            let own = channels(colour)
            return own * min(gain, 255 / max(own.max(), 1))
        }
        /// The brightness of white tinted `share` toward a colour, as
        /// ``Map3DLighting/skyLight`` and ``Map3DLighting/groundLight`` tint it.
        func tint(_ colour: SIMD3<Float>, _ share: Float) -> Float {
            1 + (colour.sum() / (3 * 255) - 1) * share
        }
        var keyed = Map3DLighting.Keyed(hour: lighting.hour)
        keyed.zenith = scaled(lighting.zenith)
        keyed.sky = scaled(lighting.sky)
        keyed.sun = channels(lighting.sun)
        // The sky's colour also tints its light: the ambient light makes up
        // for the change, and the ground's colour (drawn nowhere itself)
        // for that, so both lights change by the gain alone.
        let share = tint(channels(lighting.sky), 0.3) / tint(keyed.sky, 0.3)
        let white = SIMD3<Float>(repeating: 255)
        keyed.ground = ((channels(lighting.ground) + white) / share - white).clamped(lowerBound: .zero, upperBound: white)
        keyed.ambient = lighting.ambient * gain * share
        keyed.sunStrength = lighting.sunStrength * gain
        keyed.night = lighting.night
        var photo = Map3DLighting(keyed: keyed, hour: lighting.hour, sunDirection: lighting.sunDirection,
                                  skySun: lighting.skySun, skyMoon: lighting.skyMoon)
        photo.weather = lighting.weather
        photo.moonLit = lighting.moonLit
        photo.moonSunward = lighting.moonSunward
        photo.aurora = lighting.aurora
        return photo
    }
}
