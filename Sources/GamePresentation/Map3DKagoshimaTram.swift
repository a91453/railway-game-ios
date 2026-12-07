import Foundation
import Map3DMeshData

/// Decision 1116: the Kagoshima City Tram's three low-floor trams, the
/// 1000, 7500 and 7000 types, as the local studio modelled them from
/// photographs (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/kagoshima-tram-fleet-2026-12/revision-2`,
/// its `tools/build.py`; lessons in `docs/studio/lessons/kagoshima-tram-fleet.md`),
/// written here by `tools/train-models/glb_to_swift.py` (``encoded``).
/// Decision 1119's Kagoshima lines run them (``lineKey``,
/// ``unit(number:)``; KAGOSHIMA-TRAM-MODEL), and the garage shows them.
///
/// The real trams: the 1000 14.00 m in three sections, the 7500 14.40 m
/// in two, the 7000 18.00 m in five, about 2.45 m wide, the roof 3.75 m
/// up and the pantograph raised to 4.50 m, on the 1,435 mm gauge; white
/// and yellow, the 7500 with a green waist band. A cab at each end, so
/// each model is the same turned round. No company mark, lettering,
/// number or destination text is drawn.
public enum Map3DKagoshimaTram {
    /// The three types, each a set of its own.
    public enum Unit: String, CaseIterable, Sendable {
        case type1000 = "kagoshima-tram-1000"
        case type7500 = "kagoshima-tram-7500"
        case type7000 = "kagoshima-tram-7000"

        /// The key of its set (``Map3DTrainSet``).
        public var key: String {
            switch self {
            case .type1000: "kagoshimaTram1000"
            case .type7500: "kagoshimaTram7500"
            case .type7000: "kagoshimaTram7000"
            }
        }

        /// Its length (metres), its model's over its couplers.
        var length: Float {
            switch self {
            case .type1000: 14.0
            case .type7500: 14.4
            case .type7000: 18.0
            }
        }

        /// Its English and Chinese names in the garage.
        var names: (String, String) {
            switch self {
            case .type1000: ("Kagoshima City Tram 1000 type", "鹿兒島市電 1000 形")
            case .type7500: ("Kagoshima City Tram 7500 type", "鹿兒島市電 7500 形")
            case .type7000: ("Kagoshima City Tram 7000 type", "鹿兒島市電 7000 形")
            }
        }
    }

    /// KAGOSHIMA-TRAM-MODEL (decision 1119's later note): the key a
    /// Kagoshima line's trains are drawn by (``Map3DRealTrains``), each
    /// train then one of the three types by its number
    /// (``Map3DTrainSet/variant(of:number:locked:)``).
    public static let lineKey = Unit.type1000.key

    /// The type a Kagoshima train numbered `number` is drawn as: two in
    /// four the 1000 (the low-floor type the operator has most of), one
    /// the 7000, one the 7500: the game's own split.
    public static func unit(number: Int) -> Unit {
        switch ((number % 4) + 4) % 4 {
        case 1: .type7000
        case 3: .type7500
        default: .type1000
        }
    }

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: white, silver, mask, dark,
    /// glass, headlamp, taillamp, yellow, green. The studio's colours as
    /// they are: the tile white, the Hong Kong trains' roof silver and
    /// charcoal, the palette's dark, the trains' glass, the lamps, and the
    /// two new colours sampled from the photographs, the yellow and the
    /// 7500's green.
    static let meshPalette: [UInt32] = [
        Map3DPalette.tileWhite, Map3DPalette.mtrRoofSilver, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DPalette.tunnelLamp, Map3DPalette.lantern, Map3DPalette.kagoshimaYellow,
        Map3DPalette.kagoshimaGreen,
    ]

    /// The palette index of the studio's glass material: its faces, and
    /// only they, are the windows the game lights at night.
    static let glassIndex = 4

    /// `unit`'s tram, a cab at each end; `far`, the light version drawn
    /// from 500 m out. `nil` if its mesh does not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: the three types' sets, near and far, a showcase row
    /// each, and their models' triangles and lengths.
    static let registration = Map3DTrainRegistration(
        id: "kagoshimaTram",
        sets: Unit.allCases.flatMap { [Map3DTrainSet.kagoshimaTram($0), .kagoshimaTram($0, far: true)] },
        showcase: Unit.allCases.map {
            Map3DShowcase.Entry($0.key, $0.names.0, $0.names.1, .japan, cars: 1, fixed: true, gauge: 1.435)
        },
        triangles: 1_600...4_700, length: 13.95...18.05)
}

extension Map3DPalette {
    /// Decision 1116: the Kagoshima trams' yellow (the 7502's lit skirt,
    /// the 1000's face, the 7000's lower band, toned down to the trains'
    /// gamut), sampled by the studio; the owner asked for the
    /// photographs' colours on 2026-12-03 (rule 56).
    public static let kagoshimaYellow = Map3DColor.rgb(0xE9C735)
    /// Decision 1116: the Kagoshima 7500's green waist band (the 7501's
    /// and 7502's).
    public static let kagoshimaGreen = Map3DColor.rgb(0x3FAB58)
}

extension Map3DTrainSet {
    /// Decision 1116: a Kagoshima tram (``Map3DKagoshimaTram``), one model
    /// a train, the lamp lenses at both its ends lit. Before its mesh
    /// decodes, a plain car of its length.
    static func kagoshimaTram(_ unit: Map3DKagoshimaTram.Unit, far: Bool = false) -> Map3DTrainSet {
        let key = unit.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, fixedCars: 1, far: far ? nil : key + "Far") {
            let car = litLenses(Map3DKagoshimaTram.model(unit, far: far)
                ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: true).model(named: unit.rawValue), front: true)
            return Cars(head: car, middle: nil, tail: nil, single: litLenses(car, front: false))
        }
    }
}

extension Map3DKagoshimaTram {
    static var encoded: [String: String] { Map3DMeshData.Map3DKagoshimaTramMesh.encoded }
}
