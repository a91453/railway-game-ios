import Foundation
import Map3DMeshData

/// Decision 1294 (KANSAI-4-FLAGSHIP-TRAINS-INTEGRATE): Nankai's 50000
/// series "Rapi:t", the Namba to Kansai Airport limited express in its
/// six-car sets. Decision 2190: all four cars made again by the local
/// studio, near and far, in the same size, doors and formation: a smooth
/// helmet of a nose measured from photographs, its wide windscreen, three
/// ribs a side with their lamps in deep cups, the gills and louvres over
/// it, oval windows really set into the sides, and the studio's standard
/// narrow-gauge bogies and pantographs. Written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
///
/// The real cars' size: the cab cars 21.75 m and the others 20.50 m over
/// their couplers, 2.85 m wide, on the 1,067 mm gauge, the round
/// streamlined nose and oval windows, two pantographs (raised to 4.95 m)
/// each on cars 2 and 5; car 6 the Super Seat car. Deep blue all over with
/// silver window frames. No company mark, emblem, lettering, destination
/// or number is drawn.
public enum Map3DNankai50000 {
    /// The cars the game draws, each with its cab (if it has one) at +x;
    /// a middle car's +x end the end towards car 1 unless turned.
    public enum Unit: String, CaseIterable, Sendable {
        /// Car 1, the KuHa 50700.
        case cab = "nankai-50000-cab"
        /// Car 6, the KuHa 50500 Super Seat car (turned round at the back).
        case cabSuper = "nankai-50000-cab-super"
        /// Cars 3 and 4 (car 4 turned round).
        case middle = "nankai-50000-mid"
        /// Cars 2 and 5 (car 5 turned round), their pantographs.
        case middlePantograph = "nankai-50000-mid-panto"

        public var isCab: Bool { self == .cab || self == .cabSuper }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "nankai50000"

    /// How many cars its trains have: the six-car set.
    public static let cars = 6

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: bodyBlue, door, silver,
    /// steel, dark, glass, headlamp, taillamp, rail, insulator, cab_glass.
    /// The studio matched each to an existing colour from its photographs:
    /// the player's rim blue for the body and the doors, the MTR's roof
    /// silver, steel, dark, the trains' glass and the game's two lamps;
    /// decision 2190: the rails' steel for the bogies' springs and the
    /// pantographs' joints, concrete for the insulators and the trains'
    /// glass again for the cab's: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.playerRim, Map3DPalette.playerRim, Map3DPalette.mtrRoofSilver, Map3DPalette.steel,
        Map3DPalette.dark, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
        Map3DPalette.rail, Map3DPalette.concrete, Map3DTrainStyle.glass,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night.
    static let glassIndex = 5

    /// Decision 2190: the palette index of the windscreen's, the cab's side
    /// windows' and the crew doors' glass: glass by day, dark at night
    /// (``cabReach``).
    static let cabGlassIndex = 10

    /// How far from a lamp end the night's lit windows stop
    /// (``Map3DTrainLights/cabReach(for:)``): the crew doors are behind the
    /// 4.9 m nose, their windows from 5.11 m ahead of the car's middle on,
    /// the saloon's first window ending 4.20 m ahead of it. The line falls
    /// between them, 4.675 m ahead (decision 2190).
    static let cabReach: Float = 6.2

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex,
                                               cabGlass: cabGlassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (six cars)
    /// and its cars' triangles (1,384 to 10,526, decision 2190) and
    /// lengths (20.50 and 21.75 m).
    static let registration = Map3DTrainRegistration(
        id: "nankai50000",
        sets: [Map3DTrainSet.nankai50000(), .nankai50000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Nankai 50000 series Rapi:t", "南海 50000 系 Rapi:t", .japan, cars: cars, fixed: true,
                                gauge: 1.067),
        ],
        triangles: 1_300...10_600, length: 20.45...21.8)
}

extension Map3DTrainSet {
    /// Decision 1294: the 50000 series (``Map3DNankai50000``), always its
    /// six cars whatever the train's count: car 1 leading, car 2 with its
    /// pantographs, car 3, car 4 turned round (``Cars/centre``), car 5
    /// with its pantographs turned round (``Cars/fourth``), and the Super
    /// Seat car 6 turned round at the back (decision 541's
    /// ``cycleFromFront``), as the studio laid them. The front's white
    /// lamps and the back's red ones lit (``litEnd(_:leading:)``). Not yet
    /// on a line: Nankai's lines are not on sale.
    static func nankai50000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DNankai50000.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.pantograph, .middle, .centre, .fourth],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DNankai50000.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DNankai50000.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DNankai50000.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let middle = model(.middle), pantograph = model(.middlePantograph)
            return Cars(head: litEnd(model(.cab), leading: true), middle: middle,
                        tail: litEnd(model(.cabSuper).turned, leading: false), single: nil,
                        pantograph: pantograph, centre: middle.turned, fourth: pantograph.turned)
        }
    }
}

extension Map3DNankai50000 {
    static var encoded: [String: String] { Map3DMeshData.Map3DNankai50000Mesh.encoded }
}
