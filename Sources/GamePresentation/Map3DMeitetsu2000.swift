import Foundation
import Map3DMeshData

/// Decision 1555 & 1609 (revision 3): Meitetsu's four-car Mu-Sky airport express, on 1,067 mm gauge.
/// The two cab cars are 19.415 m over couplers and the middle cars 19.600 m.
/// Revision 3 adds elliptical cantrail shoulders, curved gangway diaphragms,
/// rounded saloon-door glass and cab side windows, and fish-belly SS-164C/SS-026C bogies.
public enum Map3DMeitetsu2000 {
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "meitetsu-2000-cab"
        case middle = "meitetsu-2000-mid"
        case middlePantograph = "meitetsu-2000-mid-panto"
        case cabPantograph = "meitetsu-2000-cab-panto"

        public var isCab: Bool { self == .cab || self == .cabPantograph }
    }

    public static let key = "meitetsu2000"
    public static let cars = 4
    /// Halfway between the back of the cab side window and the first passenger door.
    public static let cabReach: Float = 2.128

    /// In GLB material order. Cab glass (8) and passenger glass (9) share a
    /// colour. Only the passenger panes receive the night lighting layer.
    static let meshPalette: [UInt32] = [
        Map3DPalette.crates[4], Map3DPalette.mtrAirportBlue, Map3DPalette.mtrFrontSilver,
        Map3DPalette.mtrRoofSilver, Map3DPalette.roofSlate, Map3DPalette.steel,
        Map3DPalette.mtrCharcoal, Map3DPalette.dark, Map3DTrainStyle.glass,
        Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]
    static let glassIndex = 9

    static var encoded: [String: String] { Map3DMeshData.Map3DMeitetsu2000Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "meitetsu2000",
        sets: [Map3DTrainSet.meitetsu2000(), .meitetsu2000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Meitetsu Series 2000 Mu-Sky", "名鐵 2000 系 μSKY", .japan,
                                cars: cars, fixed: true, gauge: 1.067),
        ],
        triangles: 1_350...4_600, length: 19.35...19.65)
}

extension Map3DTrainSet {
    /// Cars 3 and 4 carry the pantographs. Only car 4 turns to face the rear.
    static func meitetsu2000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DMeitetsu2000.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.middle, .pantograph],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DMeitetsu2000.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DMeitetsu2000.Unit) -> Map3DModelPack.Model {
                Map3DMeitetsu2000.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.cab), leading: true), middle: model(.middle),
                        tail: litEnd(model(.cabPantograph).turned, leading: false), single: nil,
                        pantograph: model(.middlePantograph))
        }
    }
}
