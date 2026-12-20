import Foundation
import Map3DMeshData

/// Decision 1116: three of JR Kyushu's sightseeing trains, as the local
/// studio modelled them from photographs (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/`: `kyushu-ibusuki-tamatebako-2026-12/revision-1`,
/// `kyushu-yufuin-no-mori-2026-12/revision-2` (decision 1689: its
/// `revision-3` in its place) and `kyushu-asoboy-2026-12/revision-1`
/// (decision 1328: its `revision-2` in its place),
/// each its `tools/build.py`; lessons in `docs/studio/lessons/` under the
/// same names), written here by `tools/train-models/glb_to_swift.py`
/// (each enum's ``encoded``). The lines they run on (the Ibusuki
/// Makurazaki, Kyudai and Hohi lines) are not on the game's Japan map, so
/// they stand in the garage only. No company mark, lettering or number is
/// drawn. Each car is drawn with its own lamps lit at the train's ends
/// (``Map3DTRADiesel/litEnds(_:front:back:)``), so a car in the middle
/// shows none.
public enum Map3DKyushuTamatebako {
    /// The two KiHa 47 cars, each with its cab at +x; the second's livery
    /// is the first's turned round (white on the sea side, black on the
    /// hills'), so it runs turned round at the back.
    public enum Unit: String, CaseIterable, Sendable {
        case first = "kyushu-tamatebako-kiha47-1"
        case second = "kyushu-tamatebako-kiha47-2"
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "kyushuTamatebako"

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: white, black, gold, roof,
    /// glass, hardware, dark, taillamp, headlamp. The studio's colours as
    /// they are: the tile white, the new black of the hill side (the
    /// photographs' charcoal black), the slat gold of the line under the
    /// windows, the roof slate, the trains' glass, the steel, the charcoal
    /// of the bogies, and the lamps.
    static let meshPalette: [UInt32] = [
        Map3DPalette.tileWhite, Map3DPalette.tamatebakoBlack, Map3DPalette.slatGold, Map3DPalette.roofSlate,
        Map3DTrainStyle.glass, Map3DPalette.steel, Map3DPalette.mtrCharcoal, Map3DPalette.lantern, Map3DPalette.tunnelLamp,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night.
    static let glassIndex = 4

    /// `unit`'s car, near or `far`. `nil` if its mesh does not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its sets, near and far, its showcase row (two cars)
    /// and its cars' triangles (3,428 near, 1,676 far) and lengths.
    static let registration = Map3DTrainRegistration(
        id: "kyushuTamatebako",
        sets: [Map3DTrainSet.kyushuTamatebako(), .kyushuTamatebako(far: true)],
        showcase: [Map3DShowcase.Entry(key, "JR Kyushu Ibusuki no Tamatebako", "JR 九州指宿之玉手箱", .japan, cars: 2, fixed: true,
                                       gauge: 1.067)],
        triangles: 1_600...3_500, length: 21.25...21.35)
}

public enum Map3DKyushuYufuinNoMori {
    /// Its cars: the cab car (at each end, the back one turned round),
    /// the middle car and the buffet car in the middle of the five.
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "kyushu-yufuin-kiha72-cab"
        case middle = "kyushu-yufuin-kiha72-mid"
        case buffet = "kyushu-yufuin-kiha72-buffet"
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "kyushuYufuinNoMori"

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: body, gold, glass, dark,
    /// steel, under, headlamp, taillamp, cab_glass. The studio's colours
    /// as they are: the new forest green of the body (sampled from the
    /// photographs), the gold line, the trains' glass (the studio's
    /// tinted glass was the Hong Kong trains' charcoal, a grey the game
    /// does not light as a window), the palette's dark and steel, the
    /// slate of the boxes under the floor, and the lamps; decision 1689:
    /// the cab's two-tier front and side windows and the crew doors'
    /// windows in the trains' glass again, as their own index.
    static let meshPalette: [UInt32] = [
        Map3DPalette.yufuinGreen, Map3DPalette.gold, Map3DTrainStyle.glass, Map3DPalette.dark,
        Map3DPalette.steel, Map3DPalette.slateRoofTile, Map3DPalette.tunnelLamp, Map3DPalette.lantern,
        Map3DTrainStyle.glass,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night.
    static let glassIndex = 2

    /// Decision 1689: the palette index of the cab's glass, the same
    /// colour as the saloon's but left out of the glass, so the driver's
    /// windows stay dark at night.
    static let cabGlassIndex = 8

    /// `unit`'s car, near or `far`. `nil` if its mesh does not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its sets, near and far, its showcase row (five cars)
    /// and its cars' triangles (decision 1689: 1,224 to 4,746) and
    /// lengths (the cab car 22.48 m, the others 21.30 m).
    static let registration = Map3DTrainRegistration(
        id: "kyushuYufuinNoMori",
        sets: [Map3DTrainSet.kyushuYufuinNoMori(), .kyushuYufuinNoMori(far: true)],
        showcase: [Map3DShowcase.Entry(key, "JR Kyushu Yufuin no Mori", "JR 九州由布院之森", .japan, cars: 5, fixed: true,
                                       gauge: 1.067)],
        triangles: 1_200...4_800, length: 21.25...22.55)
}

public enum Map3DKyushuAsoboy {
    /// Its cars: the cab car (at each end, the back one turned round),
    /// the middle car and the third car (its doors toward the front).
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "kyushu-asoboy-kiha183-cab"
        case middle = "kyushu-asoboy-kiha182-mid"
        case third = "kyushu-asoboy-kiha182-kuro"
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "kyushuAsoboy"

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: white, black, yellow,
    /// roof, glass, hardware, dark, taillamp, headlamp, cab_glass, door.
    /// The studio's colours as they are, each the existing colour nearest
    /// the photographs: the tile white, the rubber black, the crossing's
    /// yellow, the roof silver, the trains' glass, the steel, the
    /// charcoal, and the lamps; decision 1328: the trains' dark
    /// (``Map3DPalette/dark``, next to the glass in colour) for the
    /// upstairs cab's windows and the tile white again for the door panels
    /// (no new colour).
    static let meshPalette: [UInt32] = [
        Map3DPalette.tileWhite, Map3DEMU800.rubber, Map3DPalette.crossingHatch, Map3DPalette.mtrRoofSilver,
        Map3DTrainStyle.glass, Map3DPalette.steel, Map3DPalette.mtrCharcoal, Map3DPalette.lantern, Map3DPalette.tunnelLamp,
        Map3DPalette.dark, Map3DPalette.tileWhite,
    ]

    /// The palette index of the glass: the saloon's windows, the
    /// downstairs panorama's and the doors', lit at night.
    static let glassIndex = 4

    /// Decision 1328: the palette index of the upstairs cab's windows,
    /// left out of the glass (and so not in the glass's colour, which
    /// every studio car marks as glass), so they stay dark at night as the
    /// real driver's are: they stand 4.05–5.6 m back from the nose, among
    /// the saloon's lit windows and just under the lit windows' top, so no
    /// reach from a lamp end could keep them dark and the saloon's lit.
    static let cabGlassIndex = 9

    /// Decision 1328: the palette index of the door panels, the white
    /// again, kept as its own index so that a door's faces can be told
    /// from the wall's.
    static let doorIndex = 10

    /// Decision 1328: how far from a lamp end the night's lit windows stop
    /// (``Map3DTrainLights/cabReach(for:)``): the cab is upstairs, so the
    /// downstairs panorama's side windows, 0.99 m from the nose, are the
    /// passengers' and lit, as the studio's night view draws them.
    static let cabReach: Float = 0.9

    /// `unit`'s car, near or `far`. `nil` if its mesh does not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its sets, near and far, its showcase row (four cars)
    /// and its cars' triangles (decision 1328: 1,268 to 4,516) and lengths
    /// (the cab car 21.70 m, the others 21.30 m).
    static let registration = Map3DTrainRegistration(
        id: "kyushuAsoboy",
        sets: [Map3DTrainSet.kyushuAsoboy(), .kyushuAsoboy(far: true)],
        showcase: [Map3DShowcase.Entry(key, "JR Kyushu ASO BOY!", "JR 九州 ASO BOY!", .japan, cars: 4, fixed: true,
                                       gauge: 1.067)],
        triangles: 1_200...4_600, length: 21.25...21.75)
}

extension Map3DPalette {
    /// Decision 1116: the Ibusuki no Tamatebako's black hill side (the
    /// photographs' charcoal black, a little lighter than they are, to
    /// stay over the trains' least lightness); the owner asked for the
    /// photographs' colours on 2026-12-03 (rule 56).
    public static let tamatebakoBlack = Map3DColor.rgb(0x22252A)
    /// Decision 1116: the Yufuin no Mori's forest green body, sampled by
    /// the studio from the photographs; the owner agreed to it on
    /// 2026-12-03 (rule 56).
    public static let yufuinGreen = Map3DColor.rgb(0x2F7563)
}

extension Map3DTrainSet {
    /// Decision 1116: the Ibusuki no Tamatebako's two cars, the first at
    /// the front and the second turned round at the back.
    static func kyushuTamatebako(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKyushuTamatebako.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, fixedCars: 2, far: far ? nil : key + "Far") {
            typealias Train = Map3DKyushuTamatebako
            func car(_ unit: Train.Unit) -> Map3DModelPack.Model {
                Train.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: true).model(named: unit.rawValue + (far ? "-far" : ""))
            }
            return Cars(head: Map3DTRADiesel.litEnds(car(.first), front: true, back: false), middle: nil,
                        tail: Map3DTRADiesel.litEnds(car(.second).turned, front: false, back: true), single: nil)
        }
    }

    /// Decision 1116: the Yufuin no Mori's five cars: the cab car, a
    /// middle car, the buffet car, a middle car and the cab car turned
    /// round at the back.
    static func kyushuYufuinNoMori(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKyushuYufuinNoMori.key
        return Map3DTrainSet(key: far ? key + "Far" : key, centreCars: [2], ownLengths: true, fixedCars: 5,
                             far: far ? nil : key + "Far") {
            typealias Train = Map3DKyushuYufuinNoMori
            func car(_ unit: Train.Unit) -> Map3DModelPack.Model {
                Train.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit == .cab).model(named: unit.rawValue + (far ? "-far" : ""))
            }
            return Cars(head: Map3DTRADiesel.litEnds(car(.cab), front: true, back: false), middle: car(.middle),
                        tail: Map3DTRADiesel.litEnds(car(.cab).turned, front: false, back: true), single: nil,
                        centre: car(.buffet))
        }
    }

    /// Decision 1116: the ASO BOY!'s four cars: the cab car, the
    /// middle car, the third car and the cab car turned round at the back.
    static func kyushuAsoboy(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKyushuAsoboy.key
        return Map3DTrainSet(key: far ? key + "Far" : key, centreCars: [2], ownLengths: true, fixedCars: 4,
                             far: far ? nil : key + "Far") {
            typealias Train = Map3DKyushuAsoboy
            func car(_ unit: Train.Unit) -> Map3DModelPack.Model {
                Train.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit == .cab).model(named: unit.rawValue + (far ? "-far" : ""))
            }
            return Cars(head: Map3DTRADiesel.litEnds(car(.cab), front: true, back: false), middle: car(.middle),
                        tail: Map3DTRADiesel.litEnds(car(.cab).turned, front: false, back: true), single: nil,
                        centre: car(.third))
        }
    }
}

extension Map3DKyushuAsoboy {
    static var encoded: [String: String] { Map3DMeshData.Map3DKyushuAsoboyMesh.encoded }
}

extension Map3DKyushuTamatebako {
    static var encoded: [String: String] { Map3DMeshData.Map3DKyushuTamatebakoMesh.encoded }
}

extension Map3DKyushuYufuinNoMori {
    static var encoded: [String: String] { Map3DMeshData.Map3DKyushuYufuinNoMoriMesh.encoded }
}
