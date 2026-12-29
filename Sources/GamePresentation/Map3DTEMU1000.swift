import Foundation
import Map3DMeshData

/// The TEMU1000 (the Taroko): the operating set's cars and the static
/// studies' units. The models are the local studio's, kept in the private
/// assets repository and written in with `tools/train-models/glb_to_swift.py`
/// (``encoded``). Decision 2306: a nose without folds, the lamps and the
/// windscreen set back, two plug doors a side with nodes of their own,
/// raised single-arm pantographs. Decision 2370 reshaped the body: a
/// long low egg of a nose, 4.2 m from the full section to the tip, its
/// windscreen frame leaning back about 40 degrees; the upper head lamps in
/// a small round-topped housing at the real train's height; full shoulders,
/// 2.57 m wide at 3.45 m, either side of roof units 1.68 m wide; a dark
/// window band through the doors to the car ends, the real train's orange
/// band and two roof units a car, each car its real length. Model space:
/// +x the front, +y the left, +z up, metres, the rail at z 0, the origin
/// mid-car.
public enum Map3DTEMU1000 {
    public enum Unit: String, CaseIterable, Sendable { case leading, middle, pantograph, trailing }
    /// The operating set's key (its light one is `tarokoFar`).
    static let key = "taroko"
    /// Each car's length from coupler face to coupler face (eight cars
    /// 166.99 m).
    public static let cabLength: Float = 21.995
    public static let carLength: Float = 20.5
    public static let shell = Map3DPalette.tileWhite
    /// Decision 906: the real train's orange (the studio's sample from a
    /// sunlit photograph), the band's only colour.
    public static let band = Map3DPalette.temu1000Orange
    /// The game's own grey-green the band was until decision 906, kept
    /// for a livery the player may choose later.
    public static let greenBand = Map3DPalette.gymGreen
    /// The windscreen, corner windows and lamp housings (the studio's
    /// `mask`, the Hong Kong cars' near-black).
    public static let glass = Map3DMTRUrbanLine.meshPalette[5]
    public static let passengerGlass = Map3DColor.rgb(0x405560)

    /// The colours of the mesh's palette indices, in the order the
    /// studio's material names were given to `glb_to_swift.py` (the
    /// brief's §4): white, band, windowBand, glass, mask, roofSilver,
    /// roofCover, skirt, dark, headlamp, taillamp, cab_glass.
    /// Decision 2306: the last, the windscreen and the cab's side windows,
    /// is the passenger glass's colour in a slot of its own.
    static let meshPalette: [UInt32] = [
        shell, band, Map3DTEMU2000.dark, passengerGlass, glass, Map3DTEMU2000.silver, Map3DPalette.stone,
        Map3DPalette.tankSteel, Map3DPalette.dark, Map3DTrainStyle.headlamp, Map3DPalette.lantern, passengerGlass,
    ]
    static let glassIndex = 3
    static let cabGlassIndex = 11
    /// Decision 2306: the cab cars' glass from 6 m before their middle on
    /// is the cab's, dark at night: the last saloon glass, the front door's,
    /// ends at 4.22 m and the cab's side window begins at 7.76 m.
    static let cabGlassFrom: Float = 6
    /// How far from a lamp end the night's lit windows stop
    /// (``Map3DTrainLights/cabReach(for:)``).
    static let cabReach: Float = cabLength / 2 - cabGlassFrom

    public static func model(_ unit: Unit) -> Map3DModelPack.Model { model(unit, far: false) }

    /// `far`: the studio's light version drawn from 500 m out (decision
    /// 420). `lamps` (the operating set's cab cars): the head lamps (white)
    /// and tail lamps (red) glow, for decision 449's lights to find; the
    /// static studies draw them unlit. The trailing cab is the leading one
    /// turned round (x and y negated: no sine, the same to the bit on
    /// Linux and on a Mac).
    public static func model(_ unit: Unit, far: Bool, lamps: Bool = false) -> Map3DModelPack.Model {
        let file: String
        switch unit {
        case .leading, .trailing: file = "temu1000-leading"
        case .middle: file = "temu1000-middle"
        case .pantograph: file = "temu1000-pantograph"
        }
        let name = "temu1000-\(unit.rawValue)" + (far ? "-far" : "")
        guard let text = encoded[file + (far ? "-far" : "")], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let model = Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex,
                                                       cabGlass: cabGlassIndex, lamps: lamps ? [9, 10] : [])
        else { preconditionFailure("\(file): its mesh does not decode") }
        guard unit == .trailing else { return model }
        let turned = model.vertices.map { vertex -> Map3DVertex in
            var vertex = vertex
            (vertex.x, vertex.y, vertex.nx, vertex.ny) = (-vertex.x, -vertex.y, -vertex.nx, -vertex.ny)
            return vertex
        }
        return Map3DModelPack.Model(name: name, vertices: turned,
                                    minimum: Map3DPoint(-model.maximum.x, -model.maximum.y, model.minimum.z),
                                    maximum: Map3DPoint(-model.minimum.x, -model.minimum.y, model.maximum.z))
    }

    public static let order: [Unit] = [.trailing, .middle, .pantograph, .middle,
                                       .middle, .pantograph, .middle, .leading]

    /// Each car's length, ``order``'s.
    static func length(_ unit: Unit) -> Float { unit == .leading || unit == .trailing ? cabLength : carLength }

    /// The eight cars coupled, centred on the origin.
    public static func formation() -> Map3DModelPack.Model {
        var builder = StationKitBuilder()
        var x = -order.reduce(0) { $0 + length($1) } / 2
        for unit in order {
            let length = length(unit)
            builder.add(model(unit), at: Map3DPoint(x + length / 2, 0, 0))
            x += length
        }
        return .flat(named: "temu1000-formation", from: builder.mesh)
    }
}

extension Map3DPalette {
    /// Decision 906: the TEMU1000's orange band.
    public static let temu1000Orange = Map3DColor.rgb(0xEE8A22)
}

extension Map3DTEMU1000 {
    static var encoded: [String: String] { Map3DMeshData.Map3DTEMU1000Mesh.encoded }
}
