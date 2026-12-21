import Foundation
import Map3DMeshData

/// Decision 1773: JR Kyushu's sightseeing limited express "Kawasemi Yamasemi"
/// (かわせみ やませみ), a fixed two-car KiHa 47 diesel railcar set on the
/// 1,067 mm narrow gauge with no pantographs: each car 21.300 m over couplers,
/// 2.900 m wide and 4.040 m tall to the roof crest (3.950 m over the air
/// conditioners).
///
/// Car 1 "Kawasemi" (KiHa 47 8087) wears deep royal indigo throughout its
/// body, roof arc, air-conditioner shrouds and front cowcatcher frame; Car 2
/// "Yamasemi" (KiHa 47 9051) wears deep pine green and runs turned round at
/// the rear so the two single-cab cars couple back to back. Both cars carry
/// a roof-top twin-bird gold crest, four headlamps (upper pair plus inner
/// lower pair) with two outer red tail lamps, a white-framed front observation
/// window, six saloon landscape windows above a thin gold waist line, and
/// one rear-end double passenger door a side.
public enum Map3DKyushuKawasemiYamasemi {
    /// The two KiHa 47 cars, each with its cab at +x before Car 2 turns round.
    public enum Unit: String, CaseIterable, Sendable {
        /// Car 1 "Kawasemi" (KiHa 47 8087), deep royal indigo, leading.
        case first = "kyushu-kawasemi-kiha47-1"
        /// Car 2 "Yamasemi" (KiHa 47 9051), deep pine green, turned round at the tail.
        case second = "kyushu-yamasemi-kiha47-2"
    }

    public static let key = "kyushuKawasemiYamasemi"
    public static let cars = 2

    /// In mesh order: kawasemiBlue, yamasemiGreen, gold, slatGold, whiteFrame,
    /// roofSlate, steel, rail, charcoal, dark, cab_glass, glass, headlamp,
    /// taillamp — every slot mapped to an existing palette colour (zero custom
    /// colours).
    static let meshPalette: [UInt32] = [
        Map3DPalette.chuKuangNavy, Map3DPalette.bracketGreen, Map3DPalette.gold, Map3DPalette.slatGold,
        Map3DPalette.tileWhite, Map3DPalette.roofSlate, Map3DPalette.steel, Map3DPalette.rail,
        Map3DPalette.mtrCharcoal, Map3DPalette.dark, Map3DTrainStyle.glass, Map3DTrainStyle.glass,
        Map3DPalette.tunnelLamp, Map3DPalette.lantern,
    ]

    /// Cab windscreen, gangway door window, destination box, driver side and
    /// crew door glass share ``Map3DTrainStyle/glass`` but stay dark at night.
    static let cabGlassIndex = 10

    /// Only passenger saloon and passenger-door glass lights at night
    /// (9 panes a side, 18 per car).
    static let glassIndex = 11

    static var encoded: [String: String] { Map3DMeshData.Map3DKyushuKawasemiYamasemiMesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "kyushuKawasemiYamasemi",
        sets: [Map3DTrainSet.kyushuKawasemiYamasemi(), .kyushuKawasemiYamasemi(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR Kyushu Kawasemi Yamasemi", "JR 九州 翡翠 山翡翠", .japan,
                                cars: cars, fixed: true, gauge: 1.067),
        ],
        triangles: 1_500...3_500, length: 21.25...21.35)
}

extension Map3DTrainSet {
    /// Decision 1773: always the two KiHa 47 cars back to back whatever count
    /// a service carries — Car 1 "Kawasemi" (indigo) leading with its four
    /// warm headlamps lit and Car 2 "Yamasemi" (forest green) turned round at
    /// the tail with its two outer red tail lamps lit.
    static func kyushuKawasemiYamasemi(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKyushuKawasemiYamasemi.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, fixedCars: Map3DKyushuKawasemiYamasemi.cars,
                             far: far ? nil : key + "Far") {
            typealias Train = Map3DKyushuKawasemiYamasemi
            func car(_ unit: Train.Unit) -> Map3DModelPack.Model {
                Train.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: true).model(named: unit.rawValue + (far ? "-far" : ""))
            }
            return Cars(head: Map3DTRADiesel.litEnds(car(.first), front: true, back: false), middle: nil,
                        tail: Map3DTRADiesel.litEnds(car(.second).turned, front: false, back: true), single: nil)
        }
    }
}
