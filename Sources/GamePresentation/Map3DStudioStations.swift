import Foundation
import GameCore

/// Decision 929: Pingxi's station, from the local studio
/// (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/tw-stations-pingxi-rinan-2026-11/revision-3`,
/// #304; lessons in `docs/studio/lessons/tw-stations-pingxi-rinan.md`),
/// in place of the kit's brick `heritage` building it shared with a
/// dozen others: the small stone house on its hillside, the timber deck
/// and stairs in front with their dark railings, the five boards on its
/// front as blocks of colour (no name or word on any). The real station
/// stands on a slope; the game's ground is flat, so the deck and stairs
/// stand on it at the heights the model has.
enum Map3DPingxiStation {
    /// The railings' wood: the frames' dark wood, a colour of the palette
    /// (decision 891).
    static let railWood = Map3DPalette.cityRoofs[2].color

    /// The mesh's palette, in the order given to `glb_to_swift.py`: stone,
    /// glazing, trim, concrete, roofDark, woodDark, dark, grille, deck,
    /// railWood (the model's colour table).
    static let meshPalette: [UInt32] = [
        Map3DPalette.stone, Map3DPalette.glazing, Map3DPalette.tileWhite, Map3DPalette.concrete,
        Map3DPalette.cityRoofs[1].color, Map3DPalette.cityRoofs[2].color, Map3DPalette.dark, Map3DPalette.arcade,
        Map3DPalette.counters[1], railWood,
    ]
}

/// Decision 929: Rinan's station, from the same studio ticket: the timber
/// station of the Coast Line under its tiled roof with the cross gable,
/// the gallery on posts round it, dark panes, braces of the kit's gold.
enum Map3DRinanStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// wallCream, trim, plinth, dark, roofTile, woodDark, glazing, brace.
    /// Its panes are the dark ones (the photographs' are), not Pingxi's.
    static let meshPalette: [UInt32] = [
        Map3DPalette.hallWalls[4], Map3DPalette.tileWhite, Map3DPalette.bridge, Map3DPalette.dark,
        Map3DPalette.arcade, Map3DPalette.cityRoofs[2].color, Map3DDepotFacilities.glass, Map3DPalette.gold,
    ]
}

extension Map3DPalette {
    /// Decision 937: the grey-pink stone of the low house by Shifen's
    /// entrance, measured on the studio's photograph (in shade, so the
    /// stone itself may be lighter). The palette had no pink between its
    /// greys and its reds: the nearest, `arcade`, is a plain grey.
    static let stonePink = Map3DColor.rgb(0x786565)
    /// Decision 932: the dark brown boards of a timber station's walls, the
    /// second batch's Chiayi-style siding's colour
    /// (`Map3DStationExteriorBatch2`), given a name so Checheng's walls can
    /// use it (decision 891: a colour of the palette, not a new one).
    static let timberSiding = Map3DColor.rgb(0x4E392F)
}

/// Decision 932: Jingtong's station, the Pingxi Line's terminus, from the
/// local studio (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/tw-stations-jingtong-checheng-2026-11/revision-2`,
/// #348; lessons in `docs/studio/lessons/tw-stations-jingtong-checheng.md`),
/// in place of the Alishan line's `timber` recipe: white boarded walls
/// under a dark grey tiled gable roof, a narrow brown awning along the
/// front with five white lozenge boards above it (blocks of colour, no
/// word on any), a lower open porch at one end, a lean-to gallery on white
/// posts on the platform side, a red brick plinth.
enum Map3DJingtongStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// wallWhite, trim, roofTile, woodDark, brickBase, glazingDark, dark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.tankWhite, Map3DPalette.tileWhite, Map3DPalette.arcade, Map3DPalette.cityRoofs[2].color,
        Map3DContainerWagon.rust, Map3DDepotFacilities.glass, Map3DPalette.dark,
    ]
}

/// Decision 932: Checheng's station, the Jiji Line's terminus, from the
/// same studio ticket: a long house of dark brown boards under a red-brown
/// tiled gable roof, a raised monitor roof with a louvred band along the
/// middle of its ridge, a grey sheet-roofed gallery on a row of dark posts
/// with braces on the platform side, a plain timber board under the eaves
/// (no word on it).
enum Map3DChechengStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// timberWall, woodDark, roofTerracotta, metalRoof, concrete,
    /// timberBoard, glazingDark, dark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.timberSiding, Map3DPalette.cityRoofs[2].color, Map3DPalette.cityRoofs[5].color, Map3DPalette.steel,
        Map3DPalette.concrete, Map3DPalette.timber, Map3DDepotFacilities.glass, Map3DPalette.dark,
    ]
}

/// Decision 937: Shanjia's station, from the local studio
/// (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/tw-stations-shanjia-shifen-2026-11/revision-2`;
/// lessons in `docs/studio/lessons/tw-stations-shanjia-shifen.md`), in
/// place of the kit's brick `heritage` building: the old ochre station
/// under its grey tiled roof with the timber porch in front, and behind
/// it, its back on the platform line, the new dark grey building with its
/// stepped eaves and the clock tower of green glass (no figures on the
/// clock, no word on any board).
enum Map3DShanjiaStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// stoneBase, wallDark, roofDark, glazing, trim, glassGreen,
    /// wallOchre, roofTile, porchRoof, wood.
    static let meshPalette: [UInt32] = [
        Map3DPalette.stone, Map3DPalette.cityRoofs[1].color, Map3DPalette.dark, Map3DDepotFacilities.glass,
        Map3DPalette.tileWhite, Map3DPalette.gymGreen, Map3DPalette.plaza, Map3DPalette.steel,
        Map3DPalette.arcade, Map3DPalette.counters[1],
    ]
}

/// Decision 937: Shifen's station, from the same studio ticket: the long
/// light grey station with the red brick gateway at its entrance and the
/// low stone house beside it, a red-edged canopy on steel posts with
/// forked braces along the platform side, white boards along the roof
/// (blocks of colour, no word on any).
enum Map3DShifenStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// concrete, wallLight, wallDark, glazing, trim, roofDark, canopyRed,
    /// steel, brick, wallPink.
    static let meshPalette: [UInt32] = [
        Map3DPalette.concrete, Map3DPalette.concreteWalls[2], Map3DPalette.cityRoofs[1].color, Map3DDepotFacilities.glass,
        Map3DPalette.tileWhite, Map3DPalette.dark, Map3DScene.Builder.barrierRed, Map3DPalette.steel,
        Map3DPalette.templeRidge, Map3DPalette.stonePink,
    ]
}

/// Decision 945: Hexing's station on the Neiwan Line, from the local studio
/// (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/tw-stations-hexing-neiwan-2026-11/revision-3`,
/// #381; lessons in `docs/studio/lessons/tw-stations-hexing-neiwan.md`), in
/// place of the kit's `halt`: the white boarded house under its dark grey
/// tiled L-shaped roof, red posts and frames, a blue plinth, four blue
/// boards on its front gable (blocks of colour, no word on any), a lean-to
/// on red posts along the platform side.
enum Map3DHexingStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// wallWhite, trimRed, fasciaDark, roofTile, skirtBlue, signBlue,
    /// glazingDark, dark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.tankWhite, Map3DContainerWagon.rust, Map3DPalette.cityRoofs[2].color, Map3DPalette.arcade,
        Map3DPalette.hallRoofs[0], Map3DPalette.hallRoofs[0], Map3DDepotFacilities.glass, Map3DPalette.dark,
    ]
}

/// Decision 945: Neiwan's station, the Neiwan Line's terminus, from the
/// same studio ticket: the pale green tiled flat-roofed house with the
/// white square tower stepping out in front, the flat canopy on two posts
/// before the dark timber doors, the wavy steel and glass canopy of 2024
/// beside it, green window frames (the tower's front a plain white wall,
/// without its relief).
enum Map3DNeiwanStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// tileGreen, towerWhite, frameGreen, timberSiding, concrete, steel,
    /// canopyGlass, glazingDark, dark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.park, Map3DPalette.tankWhite, CableParts.Paint.green, Map3DPalette.timberSiding,
        Map3DPalette.concrete, Map3DPalette.steel, Map3DPalette.glazing, Map3DDepotFacilities.glass, Map3DPalette.dark,
    ]
}

/// Decision 945 (continued): Ershui's station, the Jiji Line's junction
/// on the West Coast Line, from the local studio
/// (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/tw-stations-ershui-shuili-2026-11/revision-2`,
/// #807; lessons in `docs/studio/lessons/tw-stations-ershui-shuili.md`),
/// in place of the kit's `regional` building: the 1933 flat-roofed
/// concrete station with its raised clerestory hall between two lower
/// wings, warm ochre plinth and horizontal bands, and four white columns
/// under the front portico (no roof sign, no lettering).
enum Map3DErshuiStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// terrazzo, ochreTrim, columnWhite, roofGrey, concrete, glazingDark,
    /// dark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.terrazzo, Map3DPalette.crates[5], Map3DPalette.sidewalk, Map3DPalette.arcade,
        Map3DPalette.concrete, Map3DDepotFacilities.glass, Map3DPalette.dark,
    ]
}

/// Decision 945 (continued): Shuili's station on the Jiji Line, from the
/// same studio ticket, in place of the kit's `halt`: the two-storey pale
/// pink-beige symmetrical house with its stepped gable topped in red brick
/// coping over a grey triangular pediment, red brick shoulder panels and
/// plinth, ten white-mullioned upper windows, and a low pitched front
/// canopy on four square posts (no lettering).
enum Map3DShuiliStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// pinkWall, redBrick, gableGrey, terrazzo, columnWhite, roofGrey,
    /// concrete, glazingDark, dark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.houseWalls[2].color, Map3DPalette.redBrick, Map3DPalette.portal, Map3DPalette.terrazzo,
        Map3DPalette.sidewalk, Map3DPalette.arcade, Map3DPalette.concrete, Map3DDepotFacilities.glass, Map3DPalette.dark,
    ]
}

/// Decision 945 (continued): Ruifang's station, the Yilan / Pingxi / Shen'ao
/// Line junction, from the local studio (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/tw-stations-ruifang-2026-11/revision-2`,
/// #829; lessons in `docs/studio/lessons/tw-stations-ruifang.md`), in place
/// of the kit's `regional` building: the flat-roofed pink-brick station
/// flanked by two lower wings, four stepped vertical pebble-trim ribs rising
/// above the parapet, seven recessed high clerestory windows, and a
/// chamfered four-column portico on darker brown plinths under a wide front
/// canopy (no lettering or roof signs).
enum Map3DRuifangStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// pinkBrick, trunk, pebbleTrim, concrete, roof, dark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.redBrick, Map3DPalette.trunk, Map3DPalette.arcade,
        Map3DPalette.concrete, Map3DPalette.roof, Map3DPalette.dark,
    ]
}

/// Decision 929: the real stations whose building is the studio's own
/// model of it, by the catalog's id. The models' own space is the generic
/// station's (decision 899): metres, +x along the platforms, +y towards
/// them, +z up, the ground at z 0, the origin in the middle of the main
/// body's plan, the platform side clear from y 6 on (but eaves).
enum Map3DStudioStation: String, CaseIterable, Sendable {
    case pingxi = "station-tra_sched-a5dcd0a9"
    case rinan = "station-tra_sched-333125bf"
    /// Decision 937.
    case shanjia = "station-tra_sched-6dd93a9d"
    case shifen = "station-tra_sched-683ebb50"
    /// Decision 932.
    case jingtong = "station-tra_sched-b2e8d7d9"
    case checheng = "station-tra_sched-49f63912"
    /// Decision 945.
    case hexing = "station-tra_sched-23c52cff"
    case neiwan = "station-tra_sched-9d27c592"
    /// Decision 945 (continued).
    case ershui = "station-tra_sched-d598592a"
    case shuili = "station-tra_sched-7ee31358"
    case ruifang = "station-tra_sched-ed6aa4c3"

    /// How far behind the origin the platform side's clear line is.
    static let platformLine: Float = 6

    var name: String {
        switch self {
        case .pingxi: "station-pingxi"
        case .rinan: "station-rinan"
        case .shanjia: "station-shanjia"
        case .shifen: "station-shifen"
        case .jingtong: "station-jingtong"
        case .checheng: "station-checheng"
        case .hexing: "station-hexing"
        case .neiwan: "station-neiwan"
        case .ershui: "station-ershui"
        case .shuili: "station-shuili"
        case .ruifang: "station-ruifang"
        }
    }

    var meshPalette: [UInt32] {
        switch self {
        case .pingxi: Map3DPingxiStation.meshPalette
        case .rinan: Map3DRinanStation.meshPalette
        case .shanjia: Map3DShanjiaStation.meshPalette
        case .shifen: Map3DShifenStation.meshPalette
        case .jingtong: Map3DJingtongStation.meshPalette
        case .checheng: Map3DChechengStation.meshPalette
        case .hexing: Map3DHexingStation.meshPalette
        case .neiwan: Map3DNeiwanStation.meshPalette
        case .ershui: Map3DErshuiStation.meshPalette
        case .shuili: Map3DShuiliStation.meshPalette
        case .ruifang: Map3DRuifangStation.meshPalette
        }
    }

    /// The model, near or `far`; `nil` if its mesh does not decode.
    func model(far: Bool = false) -> Map3DModelPack.Model? {
        let name = name + (far ? "-far" : "")
        let text: String? = switch self {
        case .pingxi: Map3DPingxiStation.encoded[name]
        case .rinan: Map3DRinanStation.encoded[name]
        case .shanjia: Map3DShanjiaStation.encoded[name]
        case .shifen: Map3DShifenStation.encoded[name]
        case .jingtong: Map3DJingtongStation.encoded[name]
        case .checheng: Map3DChechengStation.encoded[name]
        case .hexing: Map3DHexingStation.encoded[name]
        case .neiwan: Map3DNeiwanStation.encoded[name]
        case .ershui: Map3DErshuiStation.encoded[name]
        case .shuili: Map3DShuiliStation.encoded[name]
        case .ruifang: Map3DRuifangStation.encoded[name]
        }
        guard let text, let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette)
    }
}

extension StationKitBuilder {
    /// Decision 929: `station`'s own model with its platform line at
    /// x `back`, towards −x, the kit's platform side, as
    /// ``genericStation(_:at:far:)`` lays the studio's.
    mutating func studioStation(_ station: Map3DStudioStation, back: Float = 7, far: Bool = false) {
        guard let model = station.model(far: far) else { return }
        add(model, at: Map3DPoint(back + Map3DStudioStation.platformLine, 0.25, 0), angle: -Float.pi / 2)
    }
}
