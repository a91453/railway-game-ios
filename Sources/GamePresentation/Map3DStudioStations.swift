import Foundation
import GameCore
import Map3DMeshData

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

/// Decision 945 (continued): Hsinchu's 1913 national-monument station, from
/// the local studio (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/tw-stations-hsinchu-taichung-2026-12/revision-3`,
/// #863; lessons in `docs/studio/lessons/tw-stations-hsinchu-taichung.md`),
/// replacing both the kit's `hsinchu` recipe and the procedural `hsinchuTRA`
/// exterior: grey washed-stucco masonry with pale stone quoins, steep green
/// Mansard roof, central helmeted four-faced clock tower, arched bottle-column
/// portico, right heritage wing, and front cast-iron veranda (no lettering).
enum Map3DHsinchuStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// stuccoWall, stoneTrim, plinthDark, roofGreen, towerMetal, towerDome,
    /// canopyRoof, windowFrame, paneDark, dark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.trackPaving, Map3DPalette.concrete, Map3DPalette.arcade, Map3DPalette.trackLawn,
        Map3DPalette.tankSteel, Map3DPalette.steel, Map3DPalette.roofSlate, Map3DPalette.terrazzo,
        Map3DPalette.shadedGlass, Map3DPalette.dark,
    ]

    /// The model, near or `far`; `nil` if its mesh does not decode.
    static func model(far: Bool = false) -> Map3DModelPack.Model? {
        Map3DStudioStation.hsinchu.model(far: far)
    }
}

/// Decision 945 (continued): Old Taichung's 1917 Tatsuno-style red-brick
/// national-monument station (with its 1949 left brick wing), from the same
/// studio ticket (`#863`), replacing the kit's `taichung` recipe and the
/// procedural old-station block inside `taichungTRA` (while keeping the 2016
/// elevated hall): red brick with pale terrazzo horizontal bands, steep slate
/// hipped roof, symmetrical Baroque pediments, central verdigris clock spire,
/// and front colonnade canopy (no lettering).
enum Map3DTaichungOldStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// redBrick, whiteBand, stoneGrey, roofSlate, verandaRoof, towerSpire,
    /// clockFace, paneDark, dark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.hallWalls[3], Map3DPalette.terrazzo, Map3DPalette.concrete, Map3DPalette.roofSlate,
        Map3DPalette.ballast, Map3DPalette.gymGreen, Map3DPalette.sidewalk, Map3DPalette.shadedGlass,
        Map3DPalette.dark,
    ]

    /// The model, near or `far`; `nil` if its mesh does not decode.
    static func model(far: Bool = false) -> Map3DModelPack.Model? {
        Map3DStudioStation.taichungOld.model(far: far)
    }
}

/// Decision 945 (continued): Dongshan's 2008 elevated melon-canopy station on
/// the Yilan Line, from the local studio (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/tw-stations-dongshan-chishang-2026-12/revision-2`,
/// #861; lessons in `docs/studio/lessons/tw-stations-dongshan-chishang.md`):
/// an 80 × 22 × 15.2 m elevated through-track structure with ten C-shaped
/// steel arch ribs, scalloped white tensile membrane canopy, V-shaped concrete
/// viaduct piers, and a detached brick ground hall below; tracks and trains
/// pass straight through `X ±40, Y ±6.5, Z 7.55–12.60 m` (encoded with
/// `--centimetres`, `perMetre: 100`).
enum Map3DDongshanStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// membraneWhite, archSteel, archDark, concrete, deckPaving, hallBrick,
    /// dark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.sidewalk, Map3DPalette.steel, Map3DPalette.roofSlate, Map3DPalette.concrete,
        Map3DPalette.portal, Map3DPalette.redBrick, Map3DPalette.dark,
    ]

    static let halfLength: Float = 40
    static let halfWidth: Float = 11
    static let endPierAlong: Float = 42
    /// Design deck surface height (`Z = 7.50 m`) and soffit (`Z = 6.00 m`) in model space.
    static let designDeckTop: Float = 7.5
    static let designSoffit: Float = 6.0
    /// Sits 5 cm below the game's viaduct bed (`bedDrop = 0.35 m`) so ballast and rails sit cleanly without Z-fighting.
    static let deckDrop: Float = 0.4

    /// Vertically stretches Dongshan's V-piers to match an elevated track's
    /// `railTop` above ground while keeping the detached ground hall at `Z = 0..4.2 m`
    /// and lifting the viaduct deck + melon canopy rigidly as a unit.
    static func stretchedZ(for vertex: Map3DVertex, railTop: Float) -> Float {
        let targetDeckTop = max(railTop - deckDrop, 6.5)
        let delta = targetDeckTop - designDeckTop
        let ay = abs(vertex.y)
        // Detached ground station hall: X ±14, Y ±5.8, Z 0..4.2 m.
        if vertex.z <= 4.5 && ay < 6.2 { return vertex.z }
        // V-shaped concrete piers: |Y| ∈ [6.75, 7.65], Z 0..6.10 m (10 cm embedded in deck soffit).
        if vertex.z <= 6.15 && ay >= 6.5 && ay <= 7.9 {
            return vertex.z * ((designSoffit + delta) / designSoffit)
        }
        // Deck slab, corbels, parapets, handrails, C-ribs, lattice, and tensile membrane.
        return vertex.z + delta
    }

    /// Appends Dongshan's near or far mesh into `mesh` centered on the elevated
    /// track at `origin` with right-handed basis `(forward, left, up)`.
    static func append(_ model: Map3DModelPack.Model, to mesh: inout Map3DMesh, at origin: Map3DPoint,
                       forward: Map3DPoint, left: Map3DPoint, railTop: Float) {
        let vertices = model.vertices
        for start in stride(from: 0, to: vertices.count, by: 3) {
            let a = vertices[start], b = vertices[start + 1], c = vertices[start + 2]
            func transform(_ v: Map3DVertex) -> Map3DPoint {
                let pz = stretchedZ(for: v, railTop: railTop)
                return origin + forward * v.x + left * v.y + Map3DPoint.up * pz
            }
            let p0 = transform(a), p1 = transform(b), p2 = transform(c)
            let normal = (p1 - p0).cross(p2 - p0).normalized ?? Map3DPoint.up
            mesh.appendTriangle([
                Map3DVertex(p0, normal: normal, color: a.color, layer: a.layer),
                Map3DVertex(p1, normal: normal, color: b.color, layer: b.layer),
                Map3DVertex(p2, normal: normal, color: c.color, layer: c.layer),
            ])
        }
    }
}

/// Decision 945 (continued): Chishang's 2017 "harvest granary" timber station
/// on the Taitung Line, from the same studio ticket (`#861`), in place of the
/// kit's generic `regional` building: long pale-silver metal pitched roof with
/// stepped clerestory ridges, grey rooftop monitor box, curved glulam timber
/// gable porch with round clock face, open glazed timber hall on the left, and
/// dark vertical timber-clad granary volume on the right (no lettering).
enum Map3DChishangStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// roofMetal, monitorGrey, glulamWood, woodClad, woodDark, concrete,
    /// paneDark, dark, paneSky.
    static let meshPalette: [UInt32] = [
        Map3DPalette.tinRoofs[2], Map3DPalette.tankStand, Map3DPalette.timber, Map3DPalette.trunk,
        Map3DPalette.timberSiding, Map3DPalette.concrete, Map3DPalette.shadedGlass, Map3DPalette.dark,
        Map3DPalette.tinAwnings[3],
    ]
}

/// Tainan's 1936 station, from the local studio
/// (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/tw-stations-tainan-chiayi-2026-12/revision-3`,
/// #883; lessons in `docs/studio/lessons/tw-stations-tainan-chiayi.md`),
/// replacing the kit's `tainan` recipe and the procedural 1936 block of the
/// second batch's Tainan study (the underground station's entrance stays):
/// the white stepped two-storey body, 51.0 × 27.0 × 14.2 m, its higher
/// centre with seven tall arched windows and a clock, the porch's three
/// arches between two bullseye windows under a canopy with rounded
/// corners, thirteen arched windows on the platform side (no lettering).
///
/// Where it stands (decision 1756): not beside the platforms as the kit's
/// buildings do, but on OpenStreetMap's outline of the real building
/// (relation 6477070), where the second batch's study puts it
/// (``StationKitBuilder/tainan1936(_:)``); the kit draws no building at a
/// station the study stands for. The line's track is under the ground
/// there, so nothing of it meets a track.
enum Map3DTainanStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// wallWhite, trimStone, plinthGrey, roofConcrete, clockFace, paneSky,
    /// entryDark, frameDark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.tankWhite, Map3DPalette.limestoneWarm, Map3DPalette.trackPaving, Map3DPalette.concrete,
        Map3DPalette.tileWhite, Map3DPalette.paneSky, Map3DPalette.shadedGlass, Map3DPalette.dark,
    ]
}

/// Chiayi's 1933 station, from the same studio ticket (#883), replacing the
/// kit's `chiayi` recipe and the procedural block of the second batch's
/// Chiayi study: the ivory-tiled hall, 64.7 × 22.7 × 14.0 m, raised between
/// two flat wings, its green low-pitched roof and ochre parapet bands, five
/// arched windows front and back with a clock over the middle one, the
/// entrance in its terracotta Beitou-tile frame under a flat slate canopy
/// (no lettering).
///
/// Where it stands (decision 1756): on OpenStreetMap's outline of the real
/// building (way 286891391), where the second batch's study puts it
/// (``StationKitBuilder/chiayi1933(_:)``), some 95 m down the line from the
/// station's own point (the platforms' middle), as the real one is. The
/// kit draws no building at a station the study stands for, so it is never
/// stood beside the platforms' middle.
enum Map3DChiayiStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// wallCream, trimOchre, trimTerracotta, roofGreen, canopySlate,
    /// plinthGrey, paneSky, entryDark, frameDark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.limestoneWarm, Map3DPalette.slatGold, Map3DPalette.terracottaTile, Map3DPalette.trackLawn,
        Map3DPalette.slateRoofTile, Map3DPalette.concrete, Map3DPalette.paneSky, Map3DPalette.shadedGlass,
        Map3DPalette.dark,
    ]
}

/// Beimen's 1912 station of the Alishan Forest Railway in Chiayi (北門驛, a
/// city monument), from the local studio (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/tw-stations-alishan-beimen-fenqihu-2026-12/revision-3`,
/// #916; lessons in `docs/studio/lessons/tw-stations-alishan-beimen-fenqihu.md`;
/// research in `docs/research/TW-6-CLASSIC-STATIONS-2026-12-01.md` §5),
/// replacing the kit's `timber` recipe and the procedural block of the
/// second batch's Beimen study: the single-storey house of green-painted
/// cypress weatherboards on its low concrete plinth, 16.5 × 9.8 × 6.2 m,
/// under a hipped roof of dark Japanese tiles, the small gabled porch at
/// its front, pale-framed sash windows, and on the platform side a lean-to
/// canopy on five slender posts (no lettering).
enum Map3DBeimenStation {
    /// The mesh's palette, in the order given to `glb_to_swift.py`:
    /// wallGreen, framePale, timberTrim, roofTile, concreteBase, paneSky.
    static let meshPalette: [UInt32] = [
        Map3DPalette.patinaGreen, Map3DPalette.cityOfficeWalls[4], Map3DPalette.timberSiding, Map3DPalette.slateRoofTile,
        Map3DPalette.concrete, Map3DPalette.paneSky,
    ]
}

/// Decision 1549: Guanshan's old station, with a peach porch below the
/// white gable and a green timber canopy facing the platforms.
///
/// Where it stands (decision 1756): as the building of the game's one
/// Guanshan station, beside the platforms the line is laid with, which are
/// today's station's. The real old house (OpenStreetMap way 407749113,
/// kept beside the line) is some 118 m up the line from there, so in the
/// game it stands where today's station building is, not where the old
/// one is.
enum Map3DGuanshanOldStation {
    /// GLB order: greenClapboard, gableWhite, porchPeach, roofGrey,
    /// plinthConcrete, canopyRail, woodTrim, paneDark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.bracketGreen, Map3DPalette.wallCream, Map3DPalette.taipeiTempleSoffitWarm,
        Map3DPalette.cityRoofs[1].color, Map3DPalette.concrete, Map3DPalette.roofSlate,
        Map3DPalette.timber, Map3DPalette.tymetroDark,
    ]
}

/// Decision 1549: Fuli's white clock tower and two granary halls.
enum Map3DFuliStation {
    /// GLB order: towerWhite, granaryWood, louverWood, canopyConcrete,
    /// plinthConcrete, breezeBlock, frameDark, paneSky, brickAccent.
    static let meshPalette: [UInt32] = [
        Map3DPalette.wallCream, Map3DPalette.limestoneWarm, Map3DPalette.trunk,
        Map3DPalette.trackPad, Map3DPalette.concrete, Map3DPalette.cityRoofs[1].color,
        Map3DPalette.tymetroDark, Map3DPalette.paneSky, Map3DPalette.redBrick,
    ]
}

/// Decision 1563: Yuli's 2016 station, with a sloping concrete facade
/// and circular skylights above the glazed gallery.
enum Map3DYuliStation {
    /// GLB order: concreteWall, soffitWood, silverClad, roofGrey,
    /// plinthConcrete, brickAccent, columnBrown, frameDark, paneSky.
    static let meshPalette: [UInt32] = [
        Map3DPalette.shopInterior, Map3DPalette.washing[4], Map3DPalette.tankSteel,
        Map3DPalette.cityRoofs[1].color, Map3DPalette.concrete, Map3DPalette.heritageBrick,
        Map3DPalette.cityRoofs[2].color, Map3DPalette.tymetroDark, Map3DPalette.paneSky,
    ]
}

/// Decision 1583: Ruisui's 2016 station, under an S-shaped metal roof
/// with a clerestory ribbon, on four pairs of sage V columns.
enum Map3DRuisuiStation {
    /// GLB order: roofMetal, fasciaSteel, canopySoffit, stoneWall,
    /// vColumnSage, plinthConcrete, mullionSilver, shutterSilver,
    /// frameDark, paneSky (the far model has no mullionSilver).
    static let meshPalette: [UInt32] = [
        Map3DPalette.tymetroRoof, Map3DPalette.tymetroHardware, Map3DPalette.tankSteel,
        Map3DPalette.cityRoofs[1].color, Map3DPalette.taipeiTempleRoofGreen, Map3DPalette.concrete,
        Map3DPalette.concreteWalls[2], Map3DPalette.tymetroSilver, Map3DPalette.tymetroDark,
        Map3DPalette.paneSky,
    ]
}

/// Decision 1583: Guangfu's 2016 station, two arched wings with timber
/// louvres between brick piers behind a colonnade of grey columns.
enum Map3DGuangfuStation {
    /// GLB order: roofMetal, fasciaWhite, canopySoffit, wallCream,
    /// brickPier, louverWood, columnGrey, plinthConcrete, frameDark,
    /// paneSky.
    static let meshPalette: [UInt32] = [
        Map3DPalette.tymetroRoof, Map3DPalette.concreteWalls[2], Map3DPalette.tankSteel,
        Map3DPalette.limestoneWarm, Map3DPalette.shopInterior, Map3DPalette.trunk,
        Map3DPalette.cityRoofs[1].color, Map3DPalette.concrete, Map3DPalette.tymetroDark,
        Map3DPalette.paneSky,
    ]
}

/// Decision 1638: Fenglin's brick tobacco barn, gabled porch and north
/// wing from the local studio (lessons in `docs/studio/lessons/tw-station-fenglin.md`).
enum Map3DFenglinStation {
    /// GLB order: roofOlive, fasciaCream, wallCream, brickRed, louverWood,
    /// canopySoffit, columnGrey, plinthConcrete, frameDark, paneSky.
    static let meshPalette: [UInt32] = [
        Map3DPalette.patinaGreen, Map3DPalette.limestoneWarm, Map3DPalette.wallCream,
        Map3DPalette.redBrick, Map3DPalette.timberSiding, Map3DPalette.tankSteel,
        Map3DPalette.cityRoofs[1].color, Map3DPalette.concrete, Map3DPalette.tymetroDark,
        Map3DPalette.paneSky,
    ]
}

/// Decision 1638: Zhiben's ribbed brick hall and timber entrance truss
/// from the local studio (lessons in `docs/studio/lessons/tw-station-zhiben.md`).
enum Map3DZhibenStation {
    /// GLB order: brickRed, ribCream, parapetStone, timberPost, timberDark,
    /// canopyRoof, columnGrey, plinthConcrete, frameDark, paneSky.
    static let meshPalette: [UInt32] = [
        Map3DPalette.redBrick, Map3DPalette.wallCream, Map3DPalette.limestoneWarm,
        Map3DPalette.trunk, Map3DPalette.timberSiding, Map3DPalette.tankSteel,
        Map3DPalette.cityRoofs[1].color, Map3DPalette.concrete, Map3DPalette.tymetroDark,
        Map3DPalette.paneSky,
    ]
}

/// Decision 1650: Fangliao's dark timber arched porch, blue-and-white
/// vertical louvre upper facade, left glass stair tower, symmetric single-
/// storey brick wings, and platform-side flat canopy from the local studio
/// (lessons in `docs/studio/lessons/tw-station-fangliao.md`).
enum Map3DFangliaoStation {
    /// GLB order: wallPeach, wallTrim, porchWood, louverBlue, louverWhite,
    /// roofConcrete, roofPad, frameDark, paneSky.
    static let meshPalette: [UInt32] = [
        Map3DPalette.houseWalls[6].color, Map3DPalette.limestoneWarm, Map3DPalette.timberSiding,
        Map3DPalette.hallRoofs[3], Map3DPalette.shopAwnings[3], Map3DPalette.concrete,
        Map3DPalette.portal, Map3DPalette.tymetroDark, Map3DPalette.paneSky,
    ]
}

/// Decision 1650: Chaozhou's elevated through-track station on the Pingtung
/// Line from the local studio (lessons in `docs/studio/lessons/tw-station-chaozhou.md`):
/// a 97.36 × 67.16 × 18.80 m viaduct structure with three stepped wavy metal
/// roofs on warm-cream V-trusses, east ship-bow porthole concrete wall and
/// sweeping steel louvre screen, curved glazed front canopy on round columns,
/// recessed ground concourse, and west two-storey wing; tracks and platforms
/// pass straight through `X ±48.68, Y -16.00..+29.00, Z 7.55–13.00 m`
/// (encoded with `--centimetres`, `perMetre: 100`).
enum Map3DChaozhouStation {
    /// GLB order: wallConcrete, wallLight, roofMetal, trussSteel,
    /// louvreGrey, deckDark, frameDark, paneSky.
    static let meshPalette: [UInt32] = [
        Map3DPalette.shutterGrey, Map3DPalette.concrete, Map3DPalette.tinRoofs[2],
        Map3DPalette.mtrCream, Map3DPalette.steel, Map3DPalette.roofSlate,
        Map3DPalette.tymetroDark, Map3DPalette.paneSky,
    ]

    static let halfLength: Float = 48.68
    /// Lateral centre of the elevated track/platform corridor (`Y ∈ [-16.00, +29.00]`).
    static let trackCenterY: Float = 6.5
    /// Half-width of the viaduct deck exclusion zone around ``trackCenterY``.
    static let pierHalfWidth: Float = 24.7
    static let endPierAlong: Float = 50.68
    /// Model `+X` compass bearing (`5.4°` NNE), keeping `-Y` facing east onto Xinyi Rd.
    static let preferredForward = Map3DPoint(0.0941, 0, -0.9956)
    static let designDeckTop: Float = 7.5
    static let deckDrop: Float = 0.4

    /// Vertically stretches Chaozhou's piers, canopy columns and west ground wall
    /// to match an elevated track's `railTop` while keeping the under-viaduct 1F
    /// concourse (`Z ≤ 4.50 m`) grounded and lifting the deck, porthole wall,
    /// front canopy and three stepped wave roofs rigidly as a unit.
    static func stretchedZ(for vertex: Map3DVertex, railTop: Float) -> Float {
        let targetDeckTop = max(railTop - deckDrop, 6.5)
        let delta = targetDeckTop - designDeckTop
        // Under-viaduct 1F concourse & mall: Y ∈ [-17.90, +27.60], Z = 0..4.50 m.
        if vertex.y >= -18.0 && vertex.y <= 28.5 && vertex.z <= 4.55 { return vertex.z }
        // Ground pier/column/wall bases and west 1F windows & slim awning (Z ≤ 3.58 m).
        if vertex.z <= 3.65 { return vertex.z }
        return vertex.z + delta
    }
}

/// Decision 1650: Pingtung's elevated through-track station on the Pingtung
/// Line from the local studio (lessons in `docs/studio/lessons/tw-station-pingtung.md`):
/// a 100.00 × 39.50 × 21.50 m viaduct core with ten pointed A-frame cable-stayed
/// masts above a curved silver roof, cantilevered dark solar louvre overhang,
/// twin dark slate vertical towers flanking a two-storey glazed lobby, and a
/// four-crest wavy front canopy on four turquoise inverted-cone tree columns;
/// tracks and platforms pass straight through `X ±50.00, Y -9.00..+18.50,
/// Z 7.55–13.50 m` (encoded with `--centimetres`, `perMetre: 100`).
enum Map3DPingtungStation {
    /// GLB order: towerSlate, wallConcrete, roofSilver, trussSteel,
    /// solarPanel, treeGreen, trimSilver, frameDark, paneSky.
    static let meshPalette: [UInt32] = [
        Map3DPalette.slateRoofTile, Map3DPalette.concrete, Map3DPalette.tankSteel,
        Map3DPalette.steel, Map3DPalette.roofSlate, Map3DPalette.klrtGreen,
        Map3DPalette.shutterGrey, Map3DPalette.tymetroDark, Map3DPalette.paneSky,
    ]

    static let halfLength: Float = 50.0
    /// Lateral centre of the elevated track/platform corridor (`Y ∈ [-9.00, +18.50]`).
    static let trackCenterY: Float = 4.75
    /// Half-width of the viaduct deck exclusion zone around ``trackCenterY``.
    static let pierHalfWidth: Float = 14.3
    static let endPierAlong: Float = 52.0
    /// Model `+X` compass bearing (`277.6°` WNW), keeping `-Y` facing north onto Zhongshan Rd.
    static let preferredForward = Map3DPoint(-0.9912, 0, -0.1323)
    static let designDeckTop: Float = 7.5
    static let deckDrop: Float = 0.4

    /// Vertically stretches Pingtung's viaduct piers, lobby piers/glazing and
    /// slate towers to match an elevated track's `railTop` while keeping the
    /// under-viaduct 1F concourse (`Z ≤ 4.80 m`) and the front wavy canopy plus
    /// four turquoise tree columns at plaza height (`Z ≤ 7.15 m`), lifting the
    /// viaduct deck, curved roofs, solar overhang and ten A-frame masts rigidly.
    static func stretchedZ(for vertex: Map3DVertex, railTop: Float) -> Float {
        let targetDeckTop = max(railTop - deckDrop, 6.5)
        let delta = targetDeckTop - designDeckTop
        // Front wavy entrance canopy and four turquoise tree columns stay at plaza height.
        if abs(vertex.x) <= 22.30 && vertex.y <= -12.75 && vertex.z <= 7.20 { return vertex.z }
        // Under-viaduct 1F concourse (Z ≤ 4.80 m), 1F doors/spandrels, and pier/tower bases.
        if vertex.z <= 4.85 { return vertex.z }
        return vertex.z + delta
    }
}

/// Decision 1663: Taimali's warm red-brown brick station on the South-Link
/// Line from the local studio (lessons in `docs/studio/lessons/tw-station-taimali.md`):
/// a 56.80 × 20.90 × 9.60 m stepped two-storey brick hall with seven-bay
/// shallow-arch scalloped cream eaves and eight grey stone corbels front and
/// back, a four-bay projecting front porch over five wide steps, three white
/// louvres on the upper-left wing, symmetric single-storey wings, and a
/// platform-side flat canopy reaching `Y = +5.80 m` (with near-only railings).
enum Map3DTaimaliStation {
    /// GLB order: wallBrick, wallBrickTrim, eaveCream, louverWhite,
    /// roofConcrete, corbelStone, roofSlate, frameDark, paneSky.
    static let meshPalette: [UInt32] = [
        Map3DPalette.heritageBrick, Map3DPalette.redBrick, Map3DPalette.limestoneWarm,
        Map3DPalette.shopAwnings[3], Map3DPalette.concrete, Map3DPalette.portal,
        Map3DPalette.slateRoofTile, Map3DPalette.tymetroDark, Map3DPalette.paneSky,
    ]
}

/// Decision 1663: Dawu's asymmetric stepped tiled station on the South-Link
/// Line from the local studio (lessons in `docs/studio/lessons/tw-station-dawu.md`):
/// a 23.24 × 12.60 × 12.80 m grey-white tiled station with a three-storey
/// mustard-ochre semi-circular glazed stair tower and double-rail circular
/// parapet railing on the right, a rear-right equipment tower housing twin
/// steel water tanks, a deep green marble entrance porch and upper fascia
/// band, mustard-ochre shallow-arch window hoods, and a platform-side
/// four-bay five-column gallery reaching `Y = +5.80 m`.
enum Map3DDawuStation {
    /// GLB order: wallTileLight, wallTileBand, ochreTower, ochreTrim,
    /// marbleGreen, plinthConcrete, tankSteel, roofSlate, frameDark,
    /// paneSky.
    static let meshPalette: [UInt32] = [
        Map3DPalette.hallWalls[0], Map3DPalette.hallWalls[2], Map3DPalette.slatGold,
        Map3DPalette.taipeiTempleRidgeGold, Map3DPalette.bracketGreen, Map3DPalette.concrete,
        Map3DPalette.tankSteel, Map3DPalette.slateRoofTile, Map3DPalette.tymetroDark,
        Map3DPalette.paneSky,
    ]
}

/// Decision 1768: Changhua's 2019–2020 refurbished station on the Western
/// Trunk Line from the local studio (lessons in `docs/studio/lessons/tw-station-changhua.md`):
/// a 73.72 × 25.86 × 12.80 m hall with eleven white bow-arch canopies over
/// a recessed storefront arcade, a central glazed box with a dark diagrid
/// rising to 12.80 m between two four-bay glass-block wings under green flat
/// roofs, and a platform-side corridor canopy reaching `Y = +5.80 m`
/// (encoded with `--centimetres`, `perMetre: 100`).
enum Map3DChanghuaStation {
    /// GLB order: canopyWhite, wallConcrete, wallLight, glassBlock,
    /// diagridSteel, roofGreen, roofPad, frameDark, paneSky.
    static let meshPalette: [UInt32] = [
        Map3DPalette.tileWhite, Map3DPalette.concrete, Map3DPalette.concreteWalls[2],
        Map3DPalette.shedWalls[1], Map3DPalette.slateRoofTile, Map3DPalette.patinaGreen,
        Map3DPalette.portal, Map3DPalette.tymetroDark, Map3DPalette.paneSky,
    ]
}

/// Decision 1768: Yuanlin's 2014 elevated through-track station on the
/// Western Trunk Line from the local studio (lessons in `docs/studio/lessons/tw-station-yuanlin.md`):
/// the 100 m core of a 100.00 × 27.20 × 17.50 m viaduct hall, eight pairs
/// of white forked columns each side springing into continuous arches and
/// nine white tube arches across silver wing roofs, a central skylight slot,
/// and a twin-crest silver entrance canopy with a brick-red band on the east
/// front; tracks and platforms pass straight through `X ±50.00,
/// Y -10.50..+10.50, Z 7.55–13.50 m` (encoded with `--centimetres`,
/// `perMetre: 100`).
enum Map3DYuanlinStation {
    /// GLB order: archWhite, roofSilver, viaductWall, viaductBeam,
    /// canopyRed, screenGreen, trackSlate, frameDark, paneSky.
    static let meshPalette: [UInt32] = [
        Map3DPalette.tileWhite, Map3DPalette.tankSteel, Map3DPalette.concrete,
        Map3DPalette.limestoneWarm, Map3DPalette.containers[0], Map3DPalette.patinaGreen,
        Map3DPalette.roofSlate, Map3DPalette.tymetroDark, Map3DPalette.paneSky,
    ]

    static let halfLength: Float = 50.0
    /// Lateral centre of the elevated track/platform corridor (`Y ∈ [-10.50, +10.50]`).
    static let trackCenterY: Float = 0
    /// Half-width of the viaduct deck exclusion zone: the viaduct's side walls at `|Y| = 12.85 m`.
    static let pierHalfWidth: Float = 12.85
    static let endPierAlong: Float = 52.0
    /// Model `+X` compass bearing (`0.3°`, north), keeping `-Y` facing east onto the front plaza.
    static let preferredForward = Map3DPoint(0.0052, 0, -1.0)
    static let designDeckTop: Float = 7.5
    static let deckDrop: Float = 0.4

    /// Vertically stretches Yuanlin's forked columns, square piers and
    /// viaduct side walls to match an elevated track's `railTop` while
    /// keeping the under-viaduct hall, its glazing and lintels and the east
    /// entrance canopy (`Z ≤ 5.20 m`) at street level, lifting the deck,
    /// parapets, arches and wing roofs rigidly as a unit.
    static func stretchedZ(for vertex: Map3DVertex, railTop: Float) -> Float {
        let targetDeckTop = max(railTop - deckDrop, 6.5)
        let delta = targetDeckTop - designDeckTop
        if vertex.z <= 5.25 { return vertex.z }
        return vertex.z + delta
    }
}

/// Decision 1768: Douliu's 2008 bridge-type station on the Western Trunk
/// Line from the local studio (lessons in `docs/studio/lessons/tw-station-douliu.md`):
/// a 38.48 × 66.08 × 16.20 m concourse spanning the tracks, a shallow
/// barrel-vault hall and a twin-arc crowned corner tower on the north-west
/// front, seven horizontal sun-shade louvres front and back, teal curtain
/// walls, and a two-flight glazed ramp bridge with a taupe brick wall on the
/// south-east rear. The tracks stay on the ground and pass under the
/// concourse through `X ±19.24, Y -11.50..+21.20, Z 0–6.50 m`; nothing is
/// stretched and nothing fills under the span (encoded with `--centimetres`,
/// `perMetre: 100`).
enum Map3DDouliuStation {
    /// GLB order: wallTaupe, curtainTeal, trussWhite, roofMetal,
    /// wallLight, roofSlate, plinthGrey, frameDark, paneSky.
    static let meshPalette: [UInt32] = [
        Map3DPalette.taipeiTempleOpeningWarm, Map3DPalette.gymGreen, Map3DPalette.tileWhite,
        Map3DPalette.tankSteel, Map3DPalette.concreteWalls[2], Map3DPalette.mtrSilver,
        Map3DPalette.concrete, Map3DPalette.tymetroDark, Map3DPalette.paneSky,
    ]

    static let halfLength: Float = 19.24
    /// Lateral centre of the ground track/platform corridor under the span (`Y ∈ [-11.50, +21.20]`).
    static let trackCenterY: Float = 4.85
    /// Half-width of the corridor around ``trackCenterY``.
    static let pierHalfWidth: Float = 16.35
    static let endPierAlong: Float = 21.24
    /// Model `+X` compass bearing (`235.7°` SW, towards Dounan), keeping `-Y` facing north-west onto the front plaza.
    static let preferredForward = Map3DPoint(-0.8261, 0, 0.5635)
}

/// Decision 1768: Xinying's 1976 front station on the Western Trunk Line
/// from the local studio (lessons in `docs/studio/lessons/tw-station-xinying.md`):
/// a 76.20 × 19.43 × 15.20 m hall whose central seven-bay projecting
/// concrete frame holds dark pebble-dash bands and ribbon windows, a
/// two-storey north-east wing, a single-storey south-west arcade with a
/// pebble-dash block behind it, six plain sign panels on the frame, an
/// entrance canopy inside a recessed porch, a white lift tower rising to
/// 15.20 m, and a platform side reaching `Y = +5.80 m` (encoded with
/// `--centimetres`, `perMetre: 100`).
enum Map3DXinyingStation {
    /// GLB order: frameConcrete, pebbleDark, wallLight, towerWhite,
    /// roofGreen, roofPad, canopySlate, frameDark, paneSky.
    static let meshPalette: [UInt32] = [
        Map3DPalette.concrete, Map3DPalette.arcade, Map3DPalette.concreteWalls[2],
        Map3DPalette.tileWhite, Map3DPalette.patinaGreen, Map3DPalette.portal,
        Map3DPalette.slateRoofTile, Map3DPalette.tymetroDark, Map3DPalette.paneSky,
    ]
}

/// Decision 1770: Fengyuan's 2016 elevated through-track station on the
/// Mountain Line: the 120 m core of a 120.00 × 31.00 × 19.50 m viaduct hall
/// (26.80 m viaduct width matching OpenStreetMap way/442202088), ten pairs of
/// twin-column concrete towers on charcoal granite boots along both sides
/// (west front asymmetric pairs with protruding silver cap boxes atop the
/// shorter northern columns; east rear symmetric open H-frames), a ten-bay
/// sawtooth folded-plate roof with slanted pale-teal skylights and bold
/// exposed dark-grey steel trusses, and a 4.50 m deep four-peak origami
/// red-brown timber entrance canopy with grand stairs and a glass elevator
/// shaft on the west front; tracks and platforms pass straight through
/// `X ±60.00, Y -12.50..+12.50, Z 7.55–13.80 m` (encoded with `--centimetres`,
/// `perMetre: 100`).
enum Map3DFengyuanStation {
    /// GLB order: towerConcrete, towerCapSteel, trussDark, canopyTimber,
    /// wallPanel, baseGranite, trackSlate, skylightTeal, paneSky.
    static let meshPalette: [UInt32] = [
        Map3DPalette.concrete, Map3DPalette.mtrSilver, Map3DPalette.slateRoofTile,
        Map3DPalette.heritageBrick, Map3DPalette.concreteWalls[2], Map3DPalette.tymetroDark,
        Map3DPalette.roofSlate, Map3DPalette.patinaGreen, Map3DPalette.paneSky,
    ]

    static let halfLength: Float = 60.0
    /// Lateral centre of the elevated track/platform corridor (`Y ∈ [-12.50, +12.50]`).
    static let trackCenterY: Float = 0
    /// Half-width of the viaduct deck exclusion zone: the outer precast parapets at `|Y| = 13.40 m`.
    static let pierHalfWidth: Float = 13.4
    static let endPierAlong: Float = 62.0
    /// Model `+X` compass bearing (`206.9°` SSW, towards Taichung), keeping `-Y` (`-left`)
    /// facing WNW (`296.9°`) onto the west Zhongzheng Rd plaza, `+Y` (`+left`) facing ESE
    /// (`116.9°`) onto the east transit plaza, and each west twin-tower's shorter cap-box
    /// column (`-X`) north of its taller column (`+X`).
    static let preferredForward = Map3DPoint(-0.4524, 0, 0.8918)
    static let designDeckTop: Float = 7.5
    static let deckDrop: Float = 0.4

    /// Vertically stretches Fengyuan's twin-column towers, inner viaduct piers,
    /// concourse cap piers and glass elevator shaft to match an elevated
    /// track's `railTop` while keeping the street-level 1F concourse, grand
    /// stairs, tower boots and west four-peak origami canopy plus frame
    /// (`Z ≤ 5.70 m`) grounded, lifting the viaduct box (`Z ≥ 6.00 m`),
    /// parapets, sawtooth roof, skylights and steel trusses rigidly as a unit.
    static func stretchedZ(for vertex: Map3DVertex, railTop: Float) -> Float {
        let targetDeckTop = max(railTop - deckDrop, 6.5)
        let delta = targetDeckTop - designDeckTop
        if vertex.z <= 5.80 { return vertex.z }
        return vertex.z + delta
    }
}

/// Decision 1770: Miaoli's 2013 bridge-type station on the Mountain Line: an
/// 82.80 × 114.45 × 15.20 m ground-level concourse spanning the tracks
/// (`X -56.40..+26.40, Y -72.00..+42.45`, matching OpenStreetMap way/545658344),
/// with an east pleated silver main hall carrying six gold tung blossoms, nine
/// octagonal roof skylights, two white projecting oriel boxes, an open
/// southern colonnade and a 5.31 m northern low wing, a cross-track viewing
/// concourse bridge (`Z = 6.80 m` soffit), and a west station terrace under a
/// wine-red soffit canopy with a north-west ramp walkway. The tracks stay on
/// the ground and pass under the bridge through `Y -33.00..+18.00, Z 0–6.50 m`;
/// nothing is stretched and nothing fills under the span (encoded with
/// `--centimetres`, `perMetre: 100`).
enum Map3DMiaoliStation {
    /// GLB order: facadeSilverA, facadeSilverB, boxWhite, wallStone,
    /// flowerGold, soffitWine, roofTrim, frameDark, paneSky.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrSilver, Map3DPalette.tankSteel, Map3DPalette.tileWhite,
        Map3DPalette.concrete, Map3DPalette.slatGold, Map3DPalette.heritageBrick,
        Map3DPalette.portal, Map3DPalette.tymetroDark, Map3DPalette.paneSky,
    ]

    static let halfLength: Float = 41.4
    /// Lateral centre of the ground track/platform corridor under the span (`Y ∈ [-33.00, +18.00]`).
    static let trackCenterY: Float = -7.5
    /// Half-width of the corridor around ``trackCenterY``.
    static let pierHalfWidth: Float = 25.5
    static let endPierAlong: Float = 43.4
    /// Model `+X` compass bearing (`168.9°` SSE, towards Nanshi), keeping `+Y` (`+left`)
    /// facing ENE (`78.9°`) at the east tung-blossom main hall and `-Y` (`-left`) facing
    /// WSW (`258.9°`) at the west terrace.
    static let preferredForward = Map3DPoint(0.1925, 0, 0.9813)
}

/// Decision 929: the real stations whose building is the studio's own
/// model of it, by the catalog's id. The models' own space is the generic
/// station's (decision 899): metres, +x along the platforms, +y towards
/// them, +z up, the ground at z 0, the origin in the middle of the main
/// body's plan, the platform side clear from y 6 on (but eaves) — except
/// through-track elevated stations (``isThroughTrack``), which straddle the
/// elevated tracks around y 0.
///
/// A model has no place of its own (decision 1756). The kit stands it
/// beside the middle of the station's laid platforms, on the side with the
/// least other track (``Map3DScene/Builder/besidePlatforms(depth:wide:platforms:middle:sides:)``),
/// preferring the real building's side when ``realHouseCoordinate`` is set
/// and clear of other tracks (decision 1772); a through-track station stands
/// over its track; and Hsinchu's, old Taichung's, Chiayi's, Tainan's and
/// Beimen's stand on OpenStreetMap's outlines of the real buildings, where
/// the exterior studies put them.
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
    case hsinchu = "station-tra_sched-da5483c7"
    case taichungOld = "station-tra_sched-0b0fb06e"
    case dongshan = "station-tra_sched-e85b9104"
    case chishang = "station-tra_sched-a34d8a41"
    case tainan = "station-tra_sched-b726cd9e"
    case chiayi = "station-tra_sched-5494e246"
    case beimen = "station-afr_sched-6504d927"
    /// Decision 1337: the three timber stations whose kit recipes kept
    /// their forecourts, fences and name boards (``keepsKitForecourt``).
    case zhuifen = "station-tra_sched-3acfda8b"
    case baoan = "station-tra_sched-7711185c"
    case jiji = "station-tra_sched-29dab41a"
    /// Decision 1549.
    case guanshanOld = "station-tra_sched-d399d60f"
    case fuli = "station-tra_sched-a040f676"
    /// Decision 1563.
    case yuli = "station-tra_sched-7d7ee06e"
    /// Decision 1583.
    case ruisui = "station-tra_sched-db8a829d"
    case guangfu = "station-tra_sched-25fe06cf"
    /// Decision 1638.
    case fenglin = "station-tra_sched-9a91e508"
    case zhiben = "station-tra_sched-db04a72b"
    /// Decision 1650.
    case fangliao = "station-tra_sched-971e757f"
    case chaozhou = "station-tra_sched-5c861937"
    case pingtung = "station-tra_sched-7106c6c3"
    /// Decision 1663.
    case taimali = "station-tra_sched-d5c25f67"
    case dawu = "station-tra_sched-90cbc82d"
    /// Decision 1768.
    case changhua = "station-tra_sched-31236ad5"
    case yuanlin = "station-tra_sched-7a9dd77a"
    case douliu = "station-tra_sched-d0fb15e0"
    case xinying = "station-tra_sched-37e750cd"
    /// Decision 1770.
    case fengyuan = "station-tra_sched-388c1855"
    case miaoli = "station-tra_sched-dfa4984b"

    /// How far behind the origin the platform side's clear line is for
    /// platform-side buildings.
    static let platformLine: Float = 6

    /// Decision 1772 & 1779: OpenStreetMap centre (latitude, longitude) of the
    /// real station building (from `tools/station-alignment/data/taiwan.json`,
    /// © OpenStreetMap contributors, ODbL 1.0) for kit-placed studio stations
    /// whose side of the tracks is aligned to the real building rather than
    /// the kit's default left-of-line tie-break. Stored as world coordinates
    /// so side selection stays invariant if track direction reverses.
    var realHouseCoordinate: (latitude: Double, longitude: Double)? {
        switch self {
        case .neiwan: (24.705329, 121.182542)      // OSM way 211932597
        case .ershui: (23.813210, 120.618057)      // OSM way 541688316
        case .shuili: (23.818511, 120.853377)      // OSM way 1004986902
        case .ruifang: (25.108706, 121.806200)     // OSM way 193622251 (front station)
        case .chishang: (23.126188, 121.219653)    // OSM way 299297063
        case .baoan: (22.932965, 120.231607)       // OSM way 440499083
        case .fuli: (23.179022, 121.248510)        // OSM way 747024863
        case .yuli: (23.331455, 121.311770)        // OSM way 646361636
        case .guangfu: (23.666462, 121.421193)     // OSM way 1434068725
        case .fenglin: (23.746213, 121.446886)     // OSM way 509776363
        case .fangliao: (22.368043, 120.595095)    // OSM way 101917176
        case .taimali: (22.618815, 121.004929)     // OSM way 547476105
        case .dawu: (22.365196, 120.900839)        // OSM way 369606389
        default: nil
        }
    }

    /// Decision 1779: whether a kit-placed studio station also slides along
    /// its laid platforms towards ``realHouseCoordinate`` when the aligned site
    /// clears every track (`blocked == 0` and every corner ≥ 2.2 m from any
    /// open track). Used for Ruifang, whose 1954 front station stands ~28 m
    /// west of the platforms' midpoint.
    var alignsAlongRealHouse: Bool {
        self == .ruifang
    }

    /// Decision 1779: whether the generic station-front shop street should be
    /// omitted because the studio station's real-side forecourt opens directly
    /// into mapped base-map residential streets (Neiwan Old Street, Ershui).
    var suppressesShopStreet: Bool {
        self == .neiwan || self == .ershui
    }

    /// Decision 1779: OpenStreetMap real station building footprints (bounding
    /// rectangle corners in `(latitude, longitude)`, from
    /// `tools/station-alignment/data/taiwan.json`, © OpenStreetMap contributors,
    /// ODbL 1.0) that lie outside the kit house's own footprint and must be
    /// registered in `houseFootprints` so `stationOutlines` suppresses the
    /// base-map building instead of drawing a second station beside the model.
    var excludedRealStationFootprints: [[(latitude: Double, longitude: Double)]] {
        switch self {
        case .ershui:
            [
                // OSM way 541688316 (28 × 13 m) and way 497078920 (23 × 10 m).
                [(23.813240, 120.617908), (23.813086, 120.618126), (23.813181, 120.618206), (23.813335, 120.617988)],
                [(23.813074, 120.618148), (23.812943, 120.618325), (23.813015, 120.618389), (23.813146, 120.618212)],
            ]
        case .dawu:
            [
                // OSM way 369606389 (23 × 13 m), ~20 m downhill from the platform-side model.
                [(22.365309, 120.900879), (22.365166, 120.900715), (22.365083, 120.900799), (22.365226, 120.900964)],
            ]
        default:
            []
        }
    }

    /// Whether the model is an elevated through-track canopy straddling the
    /// viaduct (`Y = 0` or offset ``ThroughTrackLayout/trackCenterY`` on track
    /// centreline) rather than a building beside the `Y = +6` platform line.
    var isThroughTrack: Bool {
        self == .dongshan || self == .chaozhou || self == .pingtung
            || self == .yuanlin || self == .douliu
            || self == .fengyuan || self == .miaoli
    }

    /// Whether the model's platform side is a straight wall short of the
    /// clear line (Tainan's and Chiayi's at y 4.5, no eaves), or a canopy
    /// short of it (Beimen's at y 4.8, Guanshan's, Fuli's, Yuli's,
    /// Ruisui's, Fangliao's, Taimali's, Dawu's, Changhua's and Xinying's
    /// at y 5.8, Guangfu's at
    /// y 5.75, Zhiben's at y 5.93). Fenglin's plinth reaches y 5.8. Draw
    /// the outer edge on the line.
    var backsOnThePlatforms: Bool {
        self == .tainan || self == .chiayi || self == .beimen
            || self == .guanshanOld || self == .fuli || self == .yuli
            || self == .ruisui || self == .guangfu || self == .fenglin || self == .zhiben
            || self == .fangliao || self == .taimali || self == .dawu
            || self == .changhua || self == .xinying
            || keepsKitForecourt
    }

    /// Dongshan (x ±40 m), Fenglin (x ±38.75 m), Chaozhou (x ±48.68 m),
    /// Pingtung (x ±50 m), Changhua (x ±36.86 m), Yuanlin (x ±50 m),
    /// Douliu (y ±33.04 m), Xinying (x ±38.10 m), Fengyuan (x ±60 m) and
    /// Miaoli (x −56.40..+26.40 m, y −72.00..+42.45 m) exceed the 32.7 m
    /// range of Int16 millimetres, so they use `--centimetres`.
    var perMetre: Float {
        switch self {
        case .dongshan, .fenglin, .chaozhou, .pingtung, .changhua, .yuanlin, .douliu, .xinying, .fengyuan, .miaoli: 100
        default: 1000
        }
    }

    /// Placement parameters of an elevated through-track studio station.
    struct ThroughTrackLayout: Sendable {
        let halfLength: Float
        let pierHalfWidth: Float
        let endPierAlong: Float
        /// Model-space `Y` coordinate aligned with the laid elevated track centreline.
        let trackCenterY: Float
        /// Preferred world `+X` bearing so an asymmetric station's `-Y` front faces its plaza.
        let preferredForward: Map3DPoint?
        /// Decision 1768: a concourse spanning tracks on the ground (Douliu's),
        /// standing on the ground over them, not lifted to a viaduct's deck.
        var groundLevel = false
    }

    var throughTrackLayout: ThroughTrackLayout? {
        switch self {
        case .dongshan:
            ThroughTrackLayout(halfLength: Map3DDongshanStation.halfLength,
                               pierHalfWidth: Map3DDongshanStation.halfWidth,
                               endPierAlong: Map3DDongshanStation.endPierAlong,
                               trackCenterY: 0, preferredForward: nil)
        case .chaozhou:
            ThroughTrackLayout(halfLength: Map3DChaozhouStation.halfLength,
                               pierHalfWidth: Map3DChaozhouStation.pierHalfWidth,
                               endPierAlong: Map3DChaozhouStation.endPierAlong,
                               trackCenterY: Map3DChaozhouStation.trackCenterY,
                               preferredForward: Map3DChaozhouStation.preferredForward)
        case .pingtung:
            ThroughTrackLayout(halfLength: Map3DPingtungStation.halfLength,
                               pierHalfWidth: Map3DPingtungStation.pierHalfWidth,
                               endPierAlong: Map3DPingtungStation.endPierAlong,
                               trackCenterY: Map3DPingtungStation.trackCenterY,
                               preferredForward: Map3DPingtungStation.preferredForward)
        case .yuanlin:
            ThroughTrackLayout(halfLength: Map3DYuanlinStation.halfLength,
                               pierHalfWidth: Map3DYuanlinStation.pierHalfWidth,
                               endPierAlong: Map3DYuanlinStation.endPierAlong,
                               trackCenterY: Map3DYuanlinStation.trackCenterY,
                               preferredForward: Map3DYuanlinStation.preferredForward)
        case .douliu:
            ThroughTrackLayout(halfLength: Map3DDouliuStation.halfLength,
                               pierHalfWidth: Map3DDouliuStation.pierHalfWidth,
                               endPierAlong: Map3DDouliuStation.endPierAlong,
                               trackCenterY: Map3DDouliuStation.trackCenterY,
                               preferredForward: Map3DDouliuStation.preferredForward,
                               groundLevel: true)
        case .fengyuan:
            ThroughTrackLayout(halfLength: Map3DFengyuanStation.halfLength,
                               pierHalfWidth: Map3DFengyuanStation.pierHalfWidth,
                               endPierAlong: Map3DFengyuanStation.endPierAlong,
                               trackCenterY: Map3DFengyuanStation.trackCenterY,
                               preferredForward: Map3DFengyuanStation.preferredForward)
        case .miaoli:
            ThroughTrackLayout(halfLength: Map3DMiaoliStation.halfLength,
                               pierHalfWidth: Map3DMiaoliStation.pierHalfWidth,
                               endPierAlong: Map3DMiaoliStation.endPierAlong,
                               trackCenterY: Map3DMiaoliStation.trackCenterY,
                               preferredForward: Map3DMiaoliStation.preferredForward,
                               groundLevel: true)
        default:
            nil
        }
    }

    /// Vertically stretches an elevated through-track vertex to match `railTop`.
    func stretchedZ(for vertex: Map3DVertex, railTop: Float) -> Float {
        switch self {
        case .dongshan: Map3DDongshanStation.stretchedZ(for: vertex, railTop: railTop)
        case .chaozhou: Map3DChaozhouStation.stretchedZ(for: vertex, railTop: railTop)
        case .pingtung: Map3DPingtungStation.stretchedZ(for: vertex, railTop: railTop)
        case .yuanlin: Map3DYuanlinStation.stretchedZ(for: vertex, railTop: railTop)
        case .fengyuan: Map3DFengyuanStation.stretchedZ(for: vertex, railTop: railTop)
        default: vertex.z
        }
    }

    /// Appends an elevated through-track station's near or far mesh into `mesh`
    /// at model `origin` with right-handed basis `(forward, left, up)`.
    func appendThroughTrack(_ model: Map3DModelPack.Model, to mesh: inout Map3DMesh, at origin: Map3DPoint,
                            forward: Map3DPoint, left: Map3DPoint, railTop: Float) {
        let vertices = model.vertices
        for start in stride(from: 0, to: vertices.count, by: 3) {
            let a = vertices[start], b = vertices[start + 1], c = vertices[start + 2]
            func transform(_ v: Map3DVertex) -> Map3DPoint {
                let pz = stretchedZ(for: v, railTop: railTop)
                return origin + forward * v.x + left * v.y + Map3DPoint.up * pz
            }
            let p0 = transform(a), p1 = transform(b), p2 = transform(c)
            let normal = (p1 - p0).cross(p2 - p0).normalized ?? Map3DPoint.up
            mesh.appendTriangle([
                Map3DVertex(p0, normal: normal, color: a.color, layer: a.layer),
                Map3DVertex(p1, normal: normal, color: b.color, layer: b.layer),
                Map3DVertex(p2, normal: normal, color: c.color, layer: c.layer),
            ])
        }
    }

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
        case .hsinchu: "station-hsinchu"
        case .taichungOld: "station-taichung-old"
        case .dongshan: "station-dongshan"
        case .chishang: "station-chishang"
        case .tainan: "station-tainan"
        case .chiayi: "station-chiayi"
        case .beimen: "station-beimen"
        case .zhuifen: "station-zhuifen"
        case .baoan: "station-baoan"
        case .jiji: "station-jiji"
        case .guanshanOld: "station-guanshan-old"
        case .fuli: "station-fuli"
        case .yuli: "station-yuli"
        case .ruisui: "station-ruisui"
        case .guangfu: "station-guangfu"
        case .fenglin: "station-fenglin"
        case .zhiben: "station-zhiben"
        case .fangliao: "station-fangliao"
        case .chaozhou: "station-chaozhou"
        case .pingtung: "station-pingtung"
        case .taimali: "station-taimali"
        case .dawu: "station-dawu"
        case .changhua: "station-changhua"
        case .yuanlin: "station-yuanlin"
        case .douliu: "station-douliu"
        case .xinying: "station-xinying"
        case .fengyuan: "station-fengyuan"
        case .miaoli: "station-miaoli"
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
        case .hsinchu: Map3DHsinchuStation.meshPalette
        case .taichungOld: Map3DTaichungOldStation.meshPalette
        case .dongshan: Map3DDongshanStation.meshPalette
        case .chishang: Map3DChishangStation.meshPalette
        case .tainan: Map3DTainanStation.meshPalette
        case .chiayi: Map3DChiayiStation.meshPalette
        case .beimen: Map3DBeimenStation.meshPalette
        case .zhuifen: Map3DZhuifenStation.meshPalette
        case .baoan: Map3DBaoanStation.meshPalette
        case .jiji: Map3DJijiStation.meshPalette
        case .guanshanOld: Map3DGuanshanOldStation.meshPalette
        case .fuli: Map3DFuliStation.meshPalette
        case .yuli: Map3DYuliStation.meshPalette
        case .ruisui: Map3DRuisuiStation.meshPalette
        case .guangfu: Map3DGuangfuStation.meshPalette
        case .fenglin: Map3DFenglinStation.meshPalette
        case .zhiben: Map3DZhibenStation.meshPalette
        case .fangliao: Map3DFangliaoStation.meshPalette
        case .chaozhou: Map3DChaozhouStation.meshPalette
        case .pingtung: Map3DPingtungStation.meshPalette
        case .taimali: Map3DTaimaliStation.meshPalette
        case .dawu: Map3DDawuStation.meshPalette
        case .changhua: Map3DChanghuaStation.meshPalette
        case .yuanlin: Map3DYuanlinStation.meshPalette
        case .douliu: Map3DDouliuStation.meshPalette
        case .xinying: Map3DXinyingStation.meshPalette
        case .fengyuan: Map3DFengyuanStation.meshPalette
        case .miaoli: Map3DMiaoliStation.meshPalette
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
        case .hsinchu: Map3DHsinchuStation.encoded[name]
        case .taichungOld: Map3DTaichungOldStation.encoded[name]
        case .dongshan: Map3DDongshanStation.encoded[name]
        case .chishang: Map3DChishangStation.encoded[name]
        case .tainan: Map3DTainanStation.encoded[name]
        case .chiayi: Map3DChiayiStation.encoded[name]
        case .beimen: Map3DBeimenStation.encoded[name]
        case .zhuifen: Map3DZhuifenStation.encoded[name]
        case .baoan: Map3DBaoanStation.encoded[name]
        case .jiji: Map3DJijiStation.encoded[name]
        case .guanshanOld: Map3DGuanshanOldStation.encoded[name]
        case .fuli: Map3DFuliStation.encoded[name]
        case .yuli: Map3DYuliStation.encoded[name]
        case .ruisui: Map3DRuisuiStation.encoded[name]
        case .guangfu: Map3DGuangfuStation.encoded[name]
        case .fenglin: Map3DFenglinStation.encoded[name]
        case .zhiben: Map3DZhibenStation.encoded[name]
        case .fangliao: Map3DFangliaoStation.encoded[name]
        case .chaozhou: Map3DChaozhouStation.encoded[name]
        case .pingtung: Map3DPingtungStation.encoded[name]
        case .taimali: Map3DTaimaliStation.encoded[name]
        case .dawu: Map3DDawuStation.encoded[name]
        case .changhua: Map3DChanghuaStation.encoded[name]
        case .yuanlin: Map3DYuanlinStation.encoded[name]
        case .douliu: Map3DDouliuStation.encoded[name]
        case .xinying: Map3DXinyingStation.encoded[name]
        case .fengyuan: Map3DFengyuanStation.encoded[name]
        case .miaoli: Map3DMiaoliStation.encoded[name]
        }
        guard let text, let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, perMetre: perMetre)
    }
}

extension StationKitBuilder {
    /// Decision 929: `station`'s own model with its platform line at
    /// x `back`, towards −x, the kit's platform side, as
    /// ``genericStation(_:at:far:)`` lays the studio's.
    mutating func studioStation(_ station: Map3DStudioStation, back: Float = 7, far: Bool = false) {
        guard let model = station.model(far: far) else { return }
        let line = station.isThroughTrack || station.backsOnThePlatforms ? model.maximum.y : Map3DStudioStation.platformLine
        add(model, at: Map3DPoint(back + line, 0.25, 0), angle: -Float.pi / 2)
    }
}

extension Map3DScene.Builder {
    /// Decision 945 (continued), Decision 1650 & Decision 1770: an elevated
    /// through-track studio station (Dongshan, Chaozhou, Pingtung, Yuanlin,
    /// Fengyuan) planned straddling its elevated tracks and platforms;
    /// Decision 1768 & Decision 1770: or a concourse spanning its tracks on
    /// the ground (Douliu, Miaoli).
    struct PlacedThroughTrackStudioStation {
        let station: Map3DStudioStation
        /// Ground origin of the station's model space (`origin.y == railY - railTop`).
        /// Offset by `-left * trackCenterY` when the track corridor is asymmetric in model `Y`.
        let origin: Map3DPoint
        let forward: Map3DPoint
        let left: Map3DPoint
        let railTop: Float

        var pierExclusion: ElevatedPierExclusion {
            let layout = station.throughTrackLayout
            let trackOrigin = origin + left * (layout?.trackCenterY ?? 0)
            return ElevatedPierExclusion(origin: trackOrigin, forward: forward, left: left,
                                         halfLength: layout?.halfLength ?? Map3DDongshanStation.halfLength,
                                         halfWidth: layout?.pierHalfWidth ?? Map3DDongshanStation.halfWidth,
                                         endPierAlong: layout?.endPierAlong ?? Map3DDongshanStation.endPierAlong)
        }

        func point(_ x: Float, _ y: Float, _ z: Float) -> Map3DPoint {
            origin + forward * x + left * y + Map3DPoint.up * z
        }
    }

    /// Plans an elevated through-track studio station straddling the elevated
    /// platforms `indices` (of ``PlatformState/laidPlatforms``).
    mutating func planThroughTrackStudioStation(_ station: Map3DStudioStation, indices: [Int]) -> PlacedThroughTrackStudioStation? {
        guard let layout = station.throughTrackLayout else { return nil }
        let laid = state.platforms.laidPlatforms
        let paths = indices.compactMap { index in Map3DStreetLife.Path(laid[index].line).map { (index: index, path: $0) } }
        guard !paths.isEmpty, let reference = paths.max(by: { $0.path.length < $1.path.length }) else { return nil }
        let here = reference.path.at(reference.path.length / 2)
        var railHeights: [Float] = [], minLateral: Float = .infinity, maxLateral: Float = -.infinity
        for (index, path) in paths {
            let platform = laid[index]
            guard let meeting = Self.meeting(of: path, across: here.right, through: here.point) else { continue }
            let same: Float = meeting.direction.dot(here.along) >= 0 ? 1 : -1
            let middle = meeting.lateral + platform.offset * same
            minLateral = min(minLateral, meeting.lateral, middle - platform.width / 2)
            maxLateral = max(maxLateral, meeting.lateral, middle + platform.width / 2)
            railHeights.append(meeting.height)
        }
        guard let minRail = railHeights.min(), let maxRail = railHeights.max(), minLateral < maxLateral else { return nil }
        let railY = (minRail + maxRail) / 2
        let centre = (minLateral + maxLateral) / 2
        let originXZ = here.point + here.right * centre
        let groundY = drawnGround(x: originXZ.x, z: originXZ.z)
        let rawRailTop = railY - groundY
        // Decision 1768: a concourse spanning tracks on the ground stands
        // on the drawn ground over them, nothing stretched, nothing under it.
        let railTop: Float
        if layout.groundLevel {
            guard rawRailTop < 5.5 else { return nil }
            railTop = rawRailTop
        } else {
            guard rawRailTop >= 5.5 else { return nil }
            railTop = min(max(rawRailTop, 6), 15)
        }
        var forward = here.along
        if let preferred = layout.preferredForward, forward.dot(preferred) < 0 {
            forward = -forward
        }
        let left = Map3DPoint.up.cross(forward)
        let modelXZ = originXZ - left * layout.trackCenterY
        let origin = Map3DPoint(modelXZ.x, railY - railTop, modelXZ.z)
        return PlacedThroughTrackStudioStation(station: station, origin: origin, forward: forward, left: left, railTop: railTop)
    }

    /// Draws an elevated through-track studio station (near and far) straddling
    /// its viaduct tracks and returns the cells under its footprint.
    mutating func addThroughTrackStudioStation(_ placed: PlacedThroughTrackStudioStation) -> Set<Map3DScene.ChunkKey> {
        guard let nearModel = placed.station.model(far: false),
              let farModel = placed.station.model(far: true) else { return [] }
        var near = Map3DMesh(), far = Map3DMesh()
        placed.station.appendThroughTrack(nearModel, to: &near, at: placed.origin,
                                          forward: placed.forward, left: placed.left, railTop: placed.railTop)
        placed.station.appendThroughTrack(farModel, to: &far, at: placed.origin,
                                          forward: placed.forward, left: placed.left, railTop: placed.railTop)
        Map3DLook.restyle(&near, keeping: keptColours, strength: Map3DStationKit.houseLook)
        Map3DLook.restyle(&far, keeping: keptColours, strength: Map3DStationKit.houseLook)
        let key = key(of: placed.origin)
        if !isCoarse(key) {
            ownColourNear[key, default: Map3DMesh()].append(near)
            state.stations.houseTriangleCount += near.triangleCount
        }
        ownColourFar[key, default: Map3DMesh()].append(far)
        let corners = [
            (nearModel.minimum.x, nearModel.minimum.y),
            (nearModel.maximum.x, nearModel.minimum.y),
            (nearModel.maximum.x, nearModel.maximum.y),
            (nearModel.minimum.x, nearModel.maximum.y),
        ].map { placed.point($0.0, $0.1, 0) }
        let cell = Double(Land.cellLength)
        func index(_ value: Float, _ origin: Double) -> Int { Int(((origin + Double(value) * Self.metre) / cell).rounded(.down)) }
        let columns = corners.map { index($0.x, originX) }, rows = corners.map { index($0.z, originY) }
        var cells = Set<Map3DScene.ChunkKey>()
        for row in rows.min()!...rows.max()! { for column in columns.min()!...columns.max()! { cells.insert(Map3DScene.ChunkKey(column: column, row: row)) } }
        state.stations.houseFootprints.append(corners)
        return cells
    }
}

extension Map3DBeimenStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DBeimenStationMesh.encoded }
}

extension Map3DChanghuaStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DChanghuaStationMesh.encoded }
}

extension Map3DChaozhouStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DChaozhouStationMesh.encoded }
}

extension Map3DChechengStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DChechengStationMesh.encoded }
}

extension Map3DChiayiStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DChiayiStationMesh.encoded }
}

extension Map3DChishangStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DChishangStationMesh.encoded }
}

extension Map3DDawuStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DDawuStationMesh.encoded }
}

extension Map3DDongshanStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DDongshanStationMesh.encoded }
}

extension Map3DDouliuStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DDouliuStationMesh.encoded }
}

extension Map3DErshuiStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DErshuiStationMesh.encoded }
}

extension Map3DFangliaoStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DFangliaoStationMesh.encoded }
}

extension Map3DFenglinStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DFenglinStationMesh.encoded }
}

extension Map3DFengyuanStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DFengyuanStationMesh.encoded }
}

extension Map3DFuliStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DFuliStationMesh.encoded }
}

extension Map3DGuangfuStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DGuangfuStationMesh.encoded }
}

extension Map3DGuanshanOldStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DGuanshanOldStationMesh.encoded }
}

extension Map3DHexingStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DHexingStationMesh.encoded }
}

extension Map3DHsinchuStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DHsinchuStationMesh.encoded }
}

extension Map3DJingtongStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DJingtongStationMesh.encoded }
}

extension Map3DMiaoliStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DMiaoliStationMesh.encoded }
}

extension Map3DNeiwanStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DNeiwanStationMesh.encoded }
}

extension Map3DPingtungStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DPingtungStationMesh.encoded }
}

extension Map3DPingxiStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DPingxiStationMesh.encoded }
}

extension Map3DRinanStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DRinanStationMesh.encoded }
}

extension Map3DRuifangStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DRuifangStationMesh.encoded }
}

extension Map3DRuisuiStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DRuisuiStationMesh.encoded }
}

extension Map3DShanjiaStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DShanjiaStationMesh.encoded }
}

extension Map3DShifenStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DShifenStationMesh.encoded }
}

extension Map3DShuiliStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DShuiliStationMesh.encoded }
}

extension Map3DTaichungOldStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaichungOldStationMesh.encoded }
}

extension Map3DTaimaliStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaimaliStationMesh.encoded }
}

extension Map3DTainanStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DTainanStationMesh.encoded }
}

extension Map3DXinyingStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DXinyingStationMesh.encoded }
}

extension Map3DYuanlinStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DYuanlinStationMesh.encoded }
}

extension Map3DYuliStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DYuliStationMesh.encoded }
}

extension Map3DZhibenStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DZhibenStationMesh.encoded }
}
