import Foundation

// Decision 1136 (ROOF-VARIETY): a Taiwanese real building's roof drawn in
// its outline, not only in its colour. Decision 764 gave some roofs the
// colour of what covers them (a blue sheet-steel room over the whole roof,
// red tiles on a low house) on a flat top; here the room stands on the
// roof (頂樓加蓋, its sheet under one slope or two) and the tiles are
// pitched. The shares and shapes of the rooftop room follow the
// Taipei basin pack's rooftop additions (`Railway/slop-taipei-reference-
// clean`, `taipei-buildings.js`, `taipeiRooftopAdditions`: a room over the
// whole roof, one in three under two slopes, the sheet 9–14° and its rise
// at most 2.2 m). No new colour: each is one the city already uses.

/// Decision 1136: the roofs of a Taiwanese map's real buildings.
enum Map3DTaiwanRoofs {
    /// Decision 764's red tiles, on low houses only: pitched.
    static let tile = Map3DPalette.cityRoofs[5].color
    /// Decision 764's dark grey sheet steel: pitched on a house of one
    /// floor (a farmhouse's or a shed's roof).
    static let sheet = Map3DPalette.cityRoofs[1].color
    /// Decision 764's blue sheet-steel room over the whole roof: drawn as
    /// that room (``Map3DScene/Builder/addRooftopRoom``).
    static let wholeRoom = Map3DPalette.cityRoofs[4].color

    /// A rooftop room's sheet: blue, green, steel blue, galvanised grey or
    /// rust brown (the reference's red, green, grey-blue, galvanised and
    /// rust, in the city's own colours).
    static let roomSheets: [UInt32] = [
        wholeRoom, Map3DPalette.cityRoofs[3].color, Map3DPalette.hallRoofs[3], Map3DPalette.tinRoofs[2], Map3DPalette.tinRoofs[4],
    ]
    /// How far a rooftop room stands in from the walls, metres.
    static let roomInset: Float = 0.2
    /// A rooftop room's walls, 2.5 to 3.1 m (the reference's).
    static let roomHeight: (low: Float, more: Float) = (2.5, 0.6)
    /// The share of rooftop rooms under two slopes (雙斜), the rest under one.
    static let gableShare: Float = 0.35
    /// The sheet's slope (radians, 9–14°) and its highest rise over the walls.
    static let sheetPitch: (low: Float, more: Float) = (0.16, 0.08)
    static let sheetRise: Float = 2.2

    /// The share of decision 235's sheet-steel rooms on a house's roof
    /// (one roof in four) that cover the whole of it where it fits
    /// (``roomCovers``), not its back half: the reference's full-roof
    /// addition (its issue #100), on half of them.
    static let wholeShare: Float = 0.5

    /// Whether a building's roof stands under a room over the whole of it:
    /// a house of two to six floors whose outline nearly fills its box,
    /// at least 4 m by 6 m (a narrow 透天's).
    static func roomCovers(kind: Map3DScene.Builder.RealKind, storeys: Int, single: Bool, fill: Float,
                           box: (length: Float, width: Float)) -> Bool {
        let house = kind == .shophouse || kind == .house || (kind == .flats && storeys <= 6)
        return house && (2...6).contains(storeys) && single && fill >= Map3DNordic.pitchedFill
            && box.width >= 4 && box.length >= 6 && box.length < 30 && box.width < 16
    }
}

extension Map3DScene.Builder {
    /// Decision 1136: a sheet-steel room over the whole of a flat roof at
    /// `top` (頂樓加蓋), `box` its outline's box: walls `roomHeight` high
    /// in a room's corrugated colours, under one slope falling across the
    /// shorter or the longer side, or one in ``Map3DTaiwanRoofs/gableShare``
    /// under two; 14 triangles either way, the same near and from afar.
    /// Decision 2523: from afar its walls apart from its sheet (`parts`).
    static func addRooftopRoom(_ mesh: inout Map3DMesh, top: Map3DPoint, along forward: Map3DPoint, length: Float, width: Float,
                               parts: RoofRoomParts = .all, r: (Int32) -> Float) {
        let inset = Map3DTaiwanRoofs.roomInset
        let length = length - 2 * inset, width = width - 2 * inset
        guard length > 1, width > 1, let along = Map3DPoint(forward.x, 0, forward.z).normalized else { return }
        let tall = rooftopRoomHeight(r)
        let sheet = pick(Map3DTaiwanRoofs.roomSheets, r(1102))
        let walls = pick(Map3DRealFacade.roomWalls, r(1103))
        let pitch = Map3DTaiwanRoofs.sheetPitch.low + Map3DTaiwanRoofs.sheetPitch.more * r(1104)
        if parts.contains(.walls) {
            mesh.addBox(base: top, forward: along, length: length, width: width, height: tall, top: sheet, side: walls,
                        frontPaint: metal, flankPaint: metal, capped: false)
        }
        let eaves = top + Map3DPoint(0, tall, 0)
        if r(1105) < Map3DTaiwanRoofs.gableShare {
            let rise = min(Map3DTaiwanRoofs.sheetRise, width / 2 * tanf(pitch))
            guard parts.contains(.sheet) else {
                mesh.addGables(base: eaves, forward: along, length: length, width: width, rise: rise, color: walls)
                return
            }
            mesh.addGableRoof(base: eaves, forward: along, length: length, width: width, rise: rise, overhang: 0.3, color: sheet,
                              gable: walls, paint: metal, gables: parts.contains(.walls))
            return
        }
        // One slope: falling across the room's width or along its length,
        // to one side or the other.
        let across = Map3DPoint(-along.z, 0, along.x)
        let lengthwise = r(1106) < 0.4
        let falls = (lengthwise ? along : across) * (r(1107) < 0.5 ? 1 : -1)
        let side = lengthwise ? across : along
        let span = lengthwise ? length : width, breadth = lengthwise ? width : length
        let rise = min(Map3DTaiwanRoofs.sheetRise, span * tanf(pitch))
        let up = Map3DPoint(0, rise, 0), overhang: Float = 0.3
        // The high wall's corners (facing back, away from the fall) and the
        // low one's, a and b left and right seen from the fall's side.
        let highA = eaves - falls * (span / 2) - side * (breadth / 2), highB = eaves - falls * (span / 2) + side * (breadth / 2)
        let lowA = eaves + falls * (span / 2) - side * (breadth / 2), lowB = eaves + falls * (span / 2) + side * (breadth / 2)
        // The sheet, out past the low wall as far as it falls there.
        let out = falls * overhang - Map3DPoint(0, rise * overhang / span, 0)
        if parts.contains(.sheet) {
            Self.addFacing(&mesh, [highA + up, highB + up, lowB + out, lowA + out], up: true, color: sheet, paint: metal)
        }
        guard parts.contains(.walls) else { return }
        // The high wall over the room's walls, and the two triangles at
        // the sheet's sides.
        Self.addFacing(&mesh, [highA, highB, highB + up, highA + up], toward: falls * -1, color: Map3DColor.shaded(walls, 0.86), paint: metal)
        Self.addFacing(&mesh, [highA, highA + up, lowA], toward: side * -1, color: Map3DColor.shaded(walls, 0.9))
        Self.addFacing(&mesh, [highB, lowB, highB + up], toward: side, color: Map3DColor.shaded(walls, 0.75))
    }

    /// How high the walls of the room ``addRooftopRoom(_:top:along:length:width:parts:r:)``
    /// lays with `r` stand.
    static func rooftopRoomHeight(_ r: (Int32) -> Float) -> Float {
        Map3DTaiwanRoofs.roomHeight.low + Map3DTaiwanRoofs.roomHeight.more * r(1101)
    }

    /// Decision 2523: a sheet-steel room on a roof in two: its walls (with
    /// what stands on them under the sheet's slope) and the sheet over it.
    struct RoofRoomParts: OptionSet {
        let rawValue: UInt8
        static let walls = RoofRoomParts(rawValue: 1), sheet = RoofRoomParts(rawValue: 2)
        static let all: RoofRoomParts = [.walls, .sheet]
    }

    /// A flat face through `corners`, turned to face up or `toward`.
    private static func addFacing(_ mesh: inout Map3DMesh, _ corners: [Map3DPoint], up: Bool = false, toward: Map3DPoint = .up,
                                  color: UInt32, paint: Map3DPaint? = nil) {
        guard corners.count >= 3 else { return }
        let normal = (corners[1] - corners[0]).cross(corners[2] - corners[0])
        let facing = up ? normal.y > 0 : normal.dot(toward) > 0
        mesh.addFacet(facing ? corners : corners.reversed(), color: color, paint: paint)
    }
}
