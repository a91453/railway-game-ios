import Map3DMeshData

/// Decision 1929: Taipei Children's Amusement Park (臺北市立兒童新樂園) in
/// Shilin: the raised deck with the Fruit Ferris Wheel (27 cabins, 45 m to
/// its top), the Magic Star coaster, the Galaxy monorail and its station
/// and the big tent roof; the visitor centre, the gate's white roof, the
/// Ocean Carousel, the treasure ship, the volcano, the drop tower and the
/// sky walkway round the garden. Modelled by the local studio inside
/// OpenStreetMap's outline (way 296123001, ODbL), its heights read from
/// photographs, and written here by `tools/landmarks/glb_to_swift.py` laid
/// on the slope of its ground (decision 1929 has the command)
/// (``encoded``). Decision 895: a registered landmark.
enum Map3DTaipeiChildrensAmusementPark {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taipei-children-amusement-park", map: "taiwan",
        // The studio's origin is 25.0972488, 121.514969; the footprint's
        // middle 5.65 m east and 4.55 m north of it.
        latitude: 25.09728967, longitude: 121.51502505,
        // The map's ground falls 4 m from its west to its east: the model
        // leans with it, 1.3 cm a metre (its upright parts upright), its
        // garden 0.5 m over the ground at the middle and its own walls and
        // posts 1.5 m deeper, into the ground. No `plinth`: that is a base
        // over the open garden and its paths too.
        sink: 3,
        // base, tile, cream, paving, windowGlass, membrane, trim,
        // wheelSteel, pane, trackYellow, lime, red, blue, skyBlue, aqua,
        // peach, lawn, green, gold, rock, timber, violet: all existing
        // slots.
        palette: [Map3DPalette.arcade, Map3DPalette.houseWalls[5].color, Map3DPalette.terrazzo, Map3DPalette.limestoneWarm,
                  Map3DPalette.paneSky, Map3DPalette.cityOfficeWalls[4], Map3DPalette.cityRoof, Map3DPalette.tankSteel,
                  Map3DPalette.officeWalls[0], Map3DPalette.player, Map3DPalette.crown, Map3DPalette.cityRoofs[5].color,
                  Map3DPalette.cityRoofs[4].color, Map3DPalette.hallRoofs[3], Map3DPalette.water, Map3DPalette.houseWalls[6].color,
                  Map3DPalette.park, Map3DPalette.cityRoofs[3].color, Map3DPalette.gold, Map3DPalette.cityRoofs[2].color,
                  Map3DPalette.timber, Map3DPalette.tunnelLining],
        glass: [4], glowing: [9, 13, 14],
        encoded: encoded,
        // 45 m over its garden.
        size: (270.30, 184.10, 48.12))
}

extension Map3DTaipeiChildrensAmusementPark {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaipeiChildrensAmusementParkMesh.encoded }
}
