import Foundation

// Decision 2313: each region's street lights in the colour of light they
// really have. Until then every street of every map had the one warm white
// (``Map3DProp/lampLight``). The colours are display colours: the warm
// white the maps already had stands for 3000 K, and the other two are that
// colour times how a black body's red, green and blue at their temperature
// differ from its at 3000 K, the brightest channel kept at 255.

/// Decision 2313: the light a street light gives.
public enum Map3DLampLight: CaseIterable, Sendable {
    /// A 3000 K LED: ``Map3DProp/lampLight``, the light every map had.
    case warmLED
    /// A 4500 K LED: a cool white.
    case coolLED
    /// A 2100 K high-pressure sodium lamp, orange, on a stretch of road
    /// whose lights have not been changed yet.
    case sodium

    /// Its correlated colour temperature.
    public var kelvin: Int {
        switch self {
        case .warmLED: 3000
        case .coolLED: 4500
        case .sodium: 2100
        }
    }

    /// Its light on the ground, dry or wet (its pool, and
    /// ``Map3DWetSurface/lampReflection(_:wet:snow:)``).
    public var colour: UInt32 {
        switch self {
        case .warmLED: Map3DProp.lampLight
        case .coolLED: Map3DPalette.lampCoolWhite
        case .sodium: Map3DPalette.lampSodiumPool
        }
    }

    /// The lit head's colour: the warm white's the look's yellow (as the
    /// studio's models have it), the sodium lamp's a deeper orange than its
    /// pool, the cool LED's its light's.
    public var head: UInt32 {
        switch self {
        case .warmLED: Map3DLook.colour(Map3DProp.lampLight)
        case .coolLED: colour
        case .sodium: Map3DPalette.lampSodiumHead
        }
    }

    /// The light of a street light placed with ``head`` as its tint (how
    /// ``Map3DScene`` places them); any other tint's, the warm white.
    init(of instance: Map3DInstance) {
        self = Self.allCases.first { light in
            func channel(_ shift: UInt32) -> Float { Float((light.head >> shift) & 0xFF) / 255 }
            return instance.stripe == (channel(0), channel(8), channel(16))
        } ?? .warmLED
    }
}

extension Map3DStreetRegion {
    /// Decision 2313: the light most of its street lights give: a 3000 K
    /// LED in Taiwan, Hong Kong and Finland, a 4500 K one in Japan.
    public var mainLampLight: Map3DLampLight { self == .japan ? .coolLED : .warmLED }

    /// Decision 2313: the share of its stretches of road still lit by
    /// sodium lamps: a tenth in Taiwan and Hong Kong; in Japan a tenth of
    /// the expressways and trunk roads and a twenty-fifth of the others;
    /// none in Finland.
    func sodiumShare(_ kind: Map3DBaseMap.RoadKind) -> Float {
        switch self {
        case .taiwan, .hongKong: 0.10
        case .japan: kind == .motorway || kind == .trunk ? 0.10 : 0.04
        case .finland: 0
        }
    }

    /// How long a stretch of one light is, as a power of two of half
    /// metres: 128 m, some four street lights.
    static let lampStretchBits: Int32 = 8

    /// Decision 2313: the light of the street light of a road of `kind`
    /// standing at `place`, in half metres of the map: the same for every
    /// light of that kind of road in a 128 m square, so an old stretch is
    /// orange from end to end, and the same however the scene is cut or
    /// drawn again.
    func lampLight(_ kind: Map3DBaseMap.RoadKind, at place: (x: Int32, z: Int32)) -> Map3DLampLight {
        let draw = map3DRandom(place.x >> Self.lampStretchBits, place.z >> Self.lampStretchBits, salt: 2_313 &+ Int32(kind.rawValue))
        return draw < sodiumShare(kind) ? .sodium : mainLampLight
    }
}

/// Decision 2313: the lit underside of a street light's model, in the
/// model's space, to lay a light of another colour under it. The models
/// themselves are not changed (they are locked bit for bit), so a light
/// that is not the warm white gets this face, a hand's breadth under its
/// own and a little wider.
struct Map3DLampLens: Equatable, Sendable {
    let minimum: (x: Float, y: Float)
    let maximum: (x: Float, y: Float)
    let height: Float

    static let below: Float = 0.03
    static let wider: Float = 0.04

    init?(_ model: Map3DModelPack.Model?) {
        guard let lit = model?.vertices.filter({ $0.layer == Map3DVertex.glowing }), !lit.isEmpty else { return nil }
        minimum = (lit.map(\.x).min()! - Self.wider, lit.map(\.y).min()! - Self.wider)
        maximum = (lit.map(\.x).max()! + Self.wider, lit.map(\.y).max()! + Self.wider)
        height = lit.map(\.z).min()! - Self.below
    }

    static func == (a: Self, b: Self) -> Bool { a.minimum == b.minimum && a.maximum == b.maximum && a.height == b.height }

    static let street = Map3DLampLens(Map3DProp.lamp.model())
    static let japanesePole = Map3DLampLens(Map3DJapanStreet.model(.poleLamp))

    /// The face as `instance` stands, its corners in the scene.
    func corners(of instance: Map3DInstance) -> [Map3DPoint] {
        let t = instance.transform
        return [(minimum.x, minimum.y), (maximum.x, minimum.y), (maximum.x, maximum.y), (minimum.x, maximum.y)].map { x, y in
            Map3DPoint(t[0] * x + t[4] * y + t[8] * height + t[12], t[1] * x + t[5] * y + t[9] * height + t[13],
                       t[2] * x + t[6] * y + t[10] * height + t[14])
        }
    }
}
