import Foundation
import Map3DMeshData

/// Decision 1116: Nagasaki Electric Tramway's three low-floor trams, the
/// 3000, 5000 and 6000 types, as the local studio modelled them from
/// photographs (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/nagasaki-tram-lowfloor-2026-12/revision-2`,
/// its `tools/build.py`; lessons in `docs/studio/lessons/nagasaki-tram-lowfloor.md`),
/// written here by `tools/train-models/glb_to_swift.py` (``encoded``). They
/// take the place of the Kumamoto tram that stood in for them on the
/// Nagasaki lines (decision 1041's).
///
/// The real trams: the 3000 15.10 m in three sections, silver with a
/// wide aqua band over a thin blue one; the 5000 16.30 m in three
/// sections, the 5001's white and red; the 6000 12.20 m in one section,
/// spring green with a dark window band; all 2.30 m wide, the pantograph
/// raised to 4.50 m, on the 1,435 mm gauge. A cab at each end, so each
/// model is the same turned round. No company mark, lettering, number or
/// destination text is drawn.
public enum Map3DNagasakiTram {
    /// The three types, each a set of its own.
    public enum Unit: String, CaseIterable, Sendable {
        case type3000 = "nagasaki-tram-3000"
        case type5000 = "nagasaki-tram-5000"
        case type6000 = "nagasaki-tram-6000"

        /// The key of its set (``Map3DTrainSet``).
        public var key: String {
            switch self {
            case .type3000: "nagasakiTram3000"
            case .type5000: "nagasakiTram5000"
            case .type6000: "nagasakiTram6000"
            }
        }

        /// Its length (metres), its model's over its couplers.
        var length: Float {
            switch self {
            case .type3000: 15.1
            case .type5000: 16.3
            case .type6000: 12.2
            }
        }

        /// Its English and Chinese names in the garage.
        var names: (String, String) {
            switch self {
            case .type3000: ("Nagasaki tram 3000 type", "長崎電氣軌道 3000 形")
            case .type5000: ("Nagasaki tram 5000 type", "長崎電氣軌道 5000 形")
            case .type6000: ("Nagasaki tram 6000 type", "長崎電氣軌道 6000 形")
            }
        }
    }

    /// The key the Nagasaki lines' trains are given
    /// (``Map3DRealTrainsJapan``): each is then drawn as one of the three
    /// types by its number (``unit(number:)``).
    public static let lineKey = Unit.type5000.key

    /// The type a Nagasaki train numbered `number` is drawn as: one in
    /// four the 3000, two the 5000 (drawn in the 5001's standard paint),
    /// one the 6000: the game's own split.
    public static func unit(number: Int) -> Unit {
        switch ((number % 4) + 4) % 4 {
        case 0: .type3000
        case 3: .type6000
        default: .type5000
        }
    }

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: silver, white, roof, steel,
    /// dark, mask, glass, headlamp, taillamp, aqua, blue, red, spring. The
    /// Hong Kong trains' front silver and roof silver, the tile white, the
    /// palette's steel and dark, the charcoal window band, the trains'
    /// glass, the lamps, the Airport Express's blue, and the three new
    /// colours of the bands and the 6000's body.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.tileWhite, Map3DPalette.mtrRoofSilver, Map3DPalette.steel,
        Map3DPalette.dark, Map3DPalette.mtrCharcoal, Map3DTrainStyle.glass, Map3DPalette.tunnelLamp,
        Map3DPalette.lantern, Map3DPalette.nagasakiAqua, Map3DPalette.mtrAirportBlue, Map3DPalette.nagasakiRed,
        Map3DPalette.nagasakiSpring,
    ]

    /// The palette index of the studio's glass material: its faces, and
    /// only they, are the windows the game lights at night.
    static let glassIndex = 6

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
        id: "nagasakiTram",
        sets: Unit.allCases.flatMap { [Map3DTrainSet.nagasakiTram($0), .nagasakiTram($0, far: true)] },
        showcase: Unit.allCases.map {
            Map3DShowcase.Entry($0.key, $0.names.0, $0.names.1, .japan, cars: 1, fixed: true, gauge: 1.435)
        },
        triangles: 1_500...4_200, length: 12.15...16.35)
}

extension Map3DPalette {
    /// Decision 1116: the Nagasaki 3000's wide aqua band (the photographs'
    /// #65BBC6), which no colour of the palette is near; the owner agreed
    /// to it and the next four on 2026-12-03 (rule 56).
    public static let nagasakiAqua = Map3DColor.rgb(0x65BBC6)
    /// Decision 1116: the Nagasaki 5000's red (the 5001's band and roof edge).
    public static let nagasakiRed = Map3DColor.rgb(0xAC2637)
    /// Decision 1116: the Nagasaki 6000's spring green body.
    public static let nagasakiSpring = Map3DColor.rgb(0x86BE40)
}

extension Map3DTrainSet {
    /// Decision 1116: a Nagasaki tram (``Map3DNagasakiTram``), one model a
    /// train, the lamp lenses at both its ends lit (decision 449 then
    /// shows each frame's front and back ones). Before its mesh decodes, a
    /// plain car of its length.
    static func nagasakiTram(_ unit: Map3DNagasakiTram.Unit, far: Bool = false) -> Map3DTrainSet {
        let key = unit.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, fixedCars: 1, far: far ? nil : key + "Far") {
            let car = litLenses(Map3DNagasakiTram.model(unit, far: far)
                ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: true).model(named: unit.rawValue), front: true)
            return Cars(head: car, middle: nil, tail: nil, single: litLenses(car, front: false))
        }
    }
}

extension Map3DNagasakiTram {
    static var encoded: [String: String] { Map3DMeshData.Map3DNagasakiTramMesh.encoded }
}
