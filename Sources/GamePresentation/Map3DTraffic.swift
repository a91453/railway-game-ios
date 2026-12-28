import Foundation

// Decision 2313: how many vehicles the 3D map's streets have, in four
// steps, and which of them are taxis in each region.

/// Decision 2313: how dense the streets' traffic is. The raw value is the
/// step's level beside ``normal``'s 40, the traffic the game has always
/// drawn: 16 is two fifths of it and 60 half as much again. A frame still
/// draws no more vehicles than the device's limit (``Map3DStreetLimits``).
public enum Map3DTrafficDensity: Int, CaseIterable, Sendable {
    /// No traffic of the streets' own; the player's buses still run.
    case none = 0
    case sparse = 16
    /// The default: the game's traffic as it was.
    case normal = 40
    case busy = 60

    /// How many times ``normal``'s vehicles a road has.
    public var multiplier: Float { Float(rawValue) / Float(Self.normal.rawValue) }

    // MARK: The setting (decision 2330)

    /// Where the player's choice is kept, on the device and never in a
    /// save: its raw value.
    public static let key = "map3D.trafficDensity"

    /// The choice kept in `defaults`: ``normal`` before the player picks
    /// one, or when what is kept is none of the four.
    public static func chosen(in defaults: UserDefaults = .standard) -> Map3DTrafficDensity {
        (defaults.object(forKey: key) as? Int).flatMap { Map3DTrafficDensity(rawValue: $0) } ?? .normal
    }

    /// The choice's name in Settings.
    public func name(in language: DisplayLanguage) -> String {
        switch self {
        case .none: language.text("Off", "關閉")
        case .sparse: language.text("Sparse", "稀疏")
        case .normal: language.text("Standard", "標準")
        case .busy: language.text("Heavy", "繁忙")
        }
    }

    public static func settingTitle(in language: DisplayLanguage) -> String {
        language.text("Street Traffic", "道路車流")
    }

    /// Under the setting.
    public static func settingFooter(in language: DisplayLanguage) -> String {
        language.text("Street traffic: how many cars and scooters drive along the city's streets. Your own buses always run.",
                      "道路車流：城市街道上有多少汽車和機車。你自己的公車照常行駛。")
    }
}

/// Decision 2313: the regions' taxis. Hong Kong's are a model of their own
/// (``Map3DHongKongVehicles``); Taiwan's, Japan's and Finland's are the one
/// saloon with a lit roof sign (``Map3DStreetModel/yellowTaxi``) in the
/// paint of the place.
enum Map3DTaxis {
    /// The share of the drawn vehicles, scooters counted, that are taxis on
    /// a street of `region`: in Taipei City (`taipei`) about 7%, in the
    /// rest of Taiwan 2%, in Hong Kong 17%, in Japan 4%, in Finland 3%.
    static func drawnShare(_ region: Map3DStreetRegion, taipei: Bool = false) -> Float {
        switch region {
        // An eighth of Taipei's cars, as before decision 2313.
        case .taiwan: taipei ? (1 - Map3DStreetScooters.drawnShare(region, taipei: true)) / 8 : 0.02
        case .hongKong: 0.17
        case .japan: 0.04
        case .finland: 0.03
        }
    }

    /// The same as a share of the cars alone, the scooters not counted.
    static func carShare(_ region: Map3DStreetRegion, taipei: Bool = false) -> Float {
        drawnShare(region, taipei: taipei) / (1 - Map3DStreetScooters.drawnShare(region, taipei: taipei))
    }

    /// Japan's taxis: black and the deep indigo of the newer cabs most,
    /// then white and green. (Their green number plate is too small for
    /// the model to have.)
    static let japanPaints: [UInt32] = [0x23262D, 0x23262D, 0x26355C, 0x26355C, 0xF2F3F1, 0x2F7D5B].map(Map3DColor.rgb)
    /// Finland's: any saloon with the sign on its roof, black, dark grey,
    /// silver and white.
    static let finlandPaints: [UInt32] = [0x23262D, 0x3A4150, 0xC3C8CF, 0xF2F3F1].map(Map3DColor.rgb)

    /// The paint of a taxi of `region` by a draw `pick` from 0 to 1; `nil`
    /// where its taxis are painted elsewhere (Taiwan's one yellow, Hong
    /// Kong's three).
    static func paint(_ region: Map3DStreetRegion, pick: Float) -> UInt32? {
        let paints: [UInt32]
        switch region {
        case .taiwan, .hongKong: return nil
        case .japan: paints = japanPaints
        case .finland: paints = finlandPaints
        }
        return paints[min(Int(pick * Float(paints.count)), paints.count - 1)]
    }
}

/// Decision 2313: the cars of Finland's streets: half of them SUVs, the
/// rest saloons, vans and a few taxis.
enum Map3DFinlandCars {
    /// Which car a draw `share` from 0 to 1 is: SUVs 50%, saloons 32%,
    /// vans 15%, taxis 3%.
    static func streetModel(_ share: Float) -> Map3DStreetModel {
        share < 0.50 ? .suv : share < 0.82 ? .car : share < 1 - Map3DTaxis.carShare(.finland) ? .van : .yellowTaxi
    }
}
