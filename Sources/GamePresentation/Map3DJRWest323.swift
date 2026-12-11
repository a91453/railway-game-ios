import Foundation
import Map3DMeshData

/// Decision 1294 (KANSAI-4-FLAGSHIP-TRAINS-INTEGRATE): JR West's 323
/// series, the Osaka Loop Line's eight-car LS sets, built from the real
/// car's measurements and photographs by the local studio (the private
/// assets repository's
/// `game-art-previews/docs/art/jp-train-jr-west-323-2026-12/revision-2`,
/// its `tools/build.py`; reviewed twice) and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
///
/// The real cars' size: 20.00 m over their couplers, 2.95 m wide, on the
/// 1,067 mm gauge, three pairs of doors a side; single-arm pantographs on
/// car 2 (two), car 5 and car 8. Stainless steel with the loop line's
/// orange beside each door and in the waist band, yellow door edges and
/// car 4's women-only pink. No company mark, emblem, destination,
/// lettering or number is drawn.
public enum Map3DJRWest323 {
    /// The cars the game draws, each with its cab (if it has one) at +x;
    /// a middle car's +x end the end towards car 1.
    public enum Unit: String, CaseIterable, Sendable {
        /// Car 1, the KuHa 322.
        case cab = "jr-west-323-cab"
        /// Car 8, the KuMoHa 323 (turned round at the back), its pantograph.
        case cabPantograph = "jr-west-323-cab-panto"
        /// Cars 3, 6 and 7.
        case middle = "jr-west-323-mid"
        /// Car 4, the women-only car, its pink beside the doors.
        case middleWomen = "jr-west-323-mid-women"
        /// Car 5, one pantograph.
        case middlePantograph = "jr-west-323-mid-panto"
        /// Car 2, two pantographs.
        case middleTwoPantographs = "jr-west-323-mid-2panto"

        public var isCab: Bool { self == .cab || self == .cabPantograph }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "jrWest323"

    /// How many cars its trains have: the fixed eight.
    public static let cars = 8

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: bodySilver, roofSilver,
    /// orange, womenPink, yellowDoor, mask, charcoal, steel, dark, glass,
    /// headlamp, taillamp. The studio matched each to an existing colour
    /// from its photographs (revision 1's and 2's README): the MTR's
    /// front and roof silvers, the Chu-Kuang orange, the crates' pink, the
    /// platform edge's yellow, the roof slate for the mask (the
    /// coordinator's pick), the MTR's charcoal under the floor, steel,
    /// dark, the trains' glass and the game's two lamps: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrRoofSilver, Map3DPalette.chuKuangOrange, Map3DPalette.crates[0],
        Map3DPalette.platformEdge, Map3DPalette.roofSlate, Map3DPalette.mtrCharcoal, Map3DPalette.steel,
        Map3DPalette.dark, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night.
    static let glassIndex = 9

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (eight cars)
    /// and its cars' triangles (1,300 to 4,528) and length (20.00 m).
    static let registration = Map3DTrainRegistration(
        id: "jrWest323",
        sets: [Map3DTrainSet.jrWest323(), .jrWest323(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR West 323 series", "JR 西日本 323 系", .japan, cars: cars, fixed: true, gauge: 1.067),
        ],
        triangles: 1_250...4_600, length: 19.95...20.05)
}

extension Map3DTrainSet {
    /// Decision 1294: the 323 series (``Map3DJRWest323``), always its
    /// eight cars whatever the train's count: car 1 leading, car 2 with
    /// its two pantographs, car 3, the women-only car 4 (``Cars/centre``),
    /// car 5 with its pantograph (``Cars/fourth``), cars 6 and 7, and car
    /// 8 with its pantograph turned round at the back (decision 541's
    /// ``cycleFromFront``). The front's white lamps and the back's red
    /// ones lit (``litEnd(_:leading:)``). The Osaka Loop Line's trains,
    /// once it is on sale.
    static func jrWest323(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DJRWest323.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.pantograph, .middle, .centre, .fourth, .middle, .middle],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DJRWest323.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DJRWest323.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DJRWest323.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.cab), leading: true), middle: model(.middle),
                        tail: litEnd(model(.cabPantograph).turned, leading: false), single: nil,
                        pantograph: model(.middleTwoPantographs), centre: model(.middleWomen),
                        fourth: model(.middlePantograph))
        }
    }
}

extension Map3DJRWest323 {
    static var encoded: [String: String] { Map3DMeshData.Map3DJRWest323Mesh.encoded }
}
