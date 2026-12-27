import Foundation
import Map3DMeshData

/// TRA EMU3000 Tze-Chiang, twelve cars. Decision 1140: the local studio's
/// ED3000 cab car, EM3000 trailer and EP3000 pantograph car, reviewed by
/// another family, written in with `tools/train-models/glb_to_swift.py`
/// (``encoded``), in place of the drawn recipe; decision 1305: the
/// studio's second round (the cab's crown, nose and lower lamps after the
/// real train, its red shoulder band); decision 2286: all three cars made
/// again (a round black crown up to the roof's height, cut-in windows and
/// lamps, a steel grey roof under white coolers, a wider red band). Metres, x/front, y/left, z/up,
/// wheel tread at z=0. Coupler pitches are sourced (21.35 m a cab car,
/// 20.3 m the others).
public enum Map3DEMU3000 {
    public enum Unit: String, CaseIterable, Sendable {
        case ed, em, ep3, et, em6, ep7, ep10, tail
        public var id: String { "emu3000-" + rawValue }
        public var isCab: Bool { self == .ed || self == .tail }
        public var pitch: Float { isCab ? 21.35 : 20.3 }
        public var hasPantograph: Bool { self == .ep3 || self == .ep7 || self == .ep10 }
        /// Decision 1140: the studio's car it is (`ed`, `em` or `ep`), and
        /// whether it is turned: the tail is the ED turned, the EP10 the EP
        /// turned (its pantograph at the back end); the ET and EM6 are the EM.
        var studioCar: (file: String, turned: Bool) {
            switch self {
            case .ed: return ("ed", false)
            case .tail: return ("ed", true)
            case .em, .et, .em6: return ("em", false)
            case .ep3, .ep7: return ("ep", false)
            case .ep10: return ("ep", true)
            }
        }
    }
    public static let sequence: [Unit] = [.ed,.em,.ep3,.em,.et,.em6,.ep7,.em,.em,.ep10,.em,.tail]
    public static let bodyColor = Map3DPalette.shopAwnings[3]
    /// Decision 1305: the red band at the roof's shoulder over the cars'
    /// ends, as the real train's (the studio's second round; decision
    /// 1046's pale grey before it); the game's teal line is a paint. The
    /// Puyuma's band red, the Tze-Chiang's, ΔE 4.8 from the studio's
    /// ``Map3DPalette/mtrRed``: that red is the Christmas ornaments', and
    /// a paint turns every shade of its colour.
    public static let accentColor = Map3DTEMU2000.band
    /// Decision 1046: the real train's black face and trim (decision 1140:
    /// the studio's near window frames too); the game's slate is a paint.
    public static let maskColor = Map3DPalette.emu3000Black
    public static let hardwareColor = Map3DColor.shaded(Map3DPalette.tankStand, 0.42)
    /// Decision 1140: the studio trains' glass, marked pane by pane.
    public static let glassColor = Map3DTrainStyle.glass
    public static let steelColor = Map3DPalette.tankStand
    public static let lampColor = Map3DPalette.tunnelLamp

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: body, mask, accent,
    /// hardware, glass, steel, headlamp, taillamp, cab_glass (decision 1140:
    /// the studio's photo-matched colours are the recipe's, the glass the
    /// studio trains'; decision 2286: the cab's glass, the same colour, is
    /// a slot of its own, and the roof is `steel`, no longer `body`).
    static let meshPalette: [UInt32] = [
        bodyColor, maskColor, accentColor, hardwareColor, glassColor, steelColor, lampColor, Map3DPalette.lantern, glassColor,
    ]
    static let glassIndex = 4
    /// Decision 2286: the cab's own glass and the lamp recesses' floors.
    static let cabGlassIndex = 8
    /// Decision 1305: the cab cars' glass from 6.2 m before their middle
    /// on is the cab's (its windscreen, the driver's teardrop side windows,
    /// the cab doors' glass and the lamp recesses' floors), dark at night
    /// as the studio's night view draws it; the saloon's and its doors'
    /// windows end before it.
    static let cabGlassFrom: Float = 6.2
    /// How far from a lamp end the night's lit windows stop
    /// (``Map3DTrainLights/cabReach(for:)``): the cab car's half length
    /// less ``cabGlassFrom``.
    static let cabReach: Float = Unit.ed.pitch / 2 - cabGlassFrom

    /// Twelve-car real-world order; shorter game formations keep their selected count.
    public static func unit(at index: Int, count: Int) -> Unit {
        if count == 12, sequence.indices.contains(index) { return sequence[index] }
        if index == 0 { return .ed }
        if index == count-1 { return .tail }
        return index == 2 ? .ep3 : .em
    }
    public struct Placement: Sendable {
        public let unit: Unit
        public let x: Float
        /// Tail geometry is already turned; no second rotation at assembly time.
        public let rotation: Float = 0
    }
    public static var placements: [Placement] {
        let length = sequence.reduce(Float(0)) { $0+$1.pitch }
        var end = length/2
        return sequence.map { unit in
            let p = Placement(unit: unit, x: end-unit.pitch/2)
            end -= unit.pitch
            return p
        }
    }
    /// `unit`'s car, near or `far` (from 500 m out): the head's white
    /// headlamps lit at its front, the tail's red lamps at its back.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model {
        let (car, turned) = unit.studioCar
        let file = "tra-emu3000-" + car + (far ? "-far" : "")
        let name = unit.id + (far ? "-far" : "")
        guard let text = encoded[file], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let decoded = Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex, cabGlass: cabGlassIndex)
        else { preconditionFailure("\(file): its mesh does not decode") }
        let m = turned ? Self.turned(decoded) : decoded
        return Map3DTRADiesel.litEnds(m, front: unit == .ed, back: unit == .tail)
    }
    /// `m` turned end for end about the rail origin, its normals too.
    static func turned(_ m: Map3DModelPack.Model) -> Map3DModelPack.Model {
        Map3DModelPack.Model(name:m.name, vertices:m.vertices.map {
            Map3DVertex(Map3DPoint(-$0.x,-$0.y,$0.z), normal:Map3DPoint(-$0.nx,-$0.ny,$0.nz),color:$0.color,layer:$0.layer)
        }, minimum:Map3DPoint(-m.maximum.x,-m.maximum.y,m.minimum.z),maximum:Map3DPoint(-m.minimum.x,-m.minimum.y,m.maximum.z))
    }
    // Minimal runtime adapter. Shared generic builders stay independent of this recipe.
    /// Its set's key (``Map3DTrainSet``); the far set's is this and `Far`.
    static let setKey = "emu3000"
    static func trainSet(far: Bool = false) -> Map3DTrainSet {
        Map3DTrainSet(key:far ? setKey+"Far":setKey,pantographCars:[2,6,9],ownLengths:true,far:far ? nil:"emu3000Far") {
            Map3DTrainSet.Cars(head:model(.ed,far:far),middle:model(.em,far:far),tail:model(.tail,far:far))
        }
    }
    static func gameName(_ unit: Unit, far: Bool) -> String {
        let role: String
        switch unit {case .ed: role="head";case .em: role="car";case .ep3: role="panto";default:role=unit.rawValue}
        return "set-"+(far ? "emu3000Far":"emu3000")+"-"+role
    }
    static func gameModels(far: Bool) -> [Map3DModelPack.Model] {
        Unit.allCases.map { unit in
            let m=model(unit,far:far)
            return Map3DModelPack.Model(name:gameName(unit,far:far),vertices:m.vertices,minimum:m.minimum,maximum:m.maximum)
        }
    }

    public static func formation(far: Bool = false) -> Map3DModelPack.Model {
        var b = StationKitBuilder()
        for p in placements { b.add(model(p.unit, far: far),at:Map3DPoint(p.x,0,0)) }
        return .flat(named:"emu3000-formation"+(far ? "-far":""),from:b.mesh)
    }
}

extension Map3DEMU3000 {
    static var encoded: [String: String] { Map3DMeshData.Map3DEMU3000Mesh.encoded }
}
