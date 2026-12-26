import Map3DMeshData

/// Decision 2058: the shopping building at Umeda in Osaka with the red big
/// wheel on its roof (HEP FIVE, 1998): the 75 m wheel of 52 cabins, 106 m
/// at its top, its foot down in the gap between the two halves of the
/// building, the white walls with the windows stepping down the north one,
/// the drum on the roof and the twin glass lifts at the west door, from the
/// studio's model (the outline © OpenStreetMap contributors, way 161451126,
/// ODbL 1.0; the wheel's size as the Osaka tourism bureau gives it, the
/// rest from photographs; the ground from the Geospatial Information
/// Authority of Japan's elevation data). No sign, name or logo is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.00 --centre`: the
/// studio measured from 34.70402, 135.50044; it is registered at the middle
/// of its own footprint, 13.93 m west and 6.00 m north of that.
enum Map3DHepFiveFerrisWheel {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-hep-five-ferris-wheel", map: OverseasMap.kansai.packFolder,
        latitude: 34.7040741, longitude: 135.5002873,
        sink: 2,
        // red, deep, white, cap, slate, grey, cream, deck, stone, steel,
        // glass, pane (the lifts').
        palette: [Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.tankSteel, Map3DPalette.paved,
                  Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.terrazzo, Map3DPalette.trunk, Map3DPalette.concrete,
                  Map3DPalette.portal, Map3DPalette.signBracket, Map3DPalette.paneSky],
        glass: [10, 11], floodlit: [0],
        encoded: encoded,
        // The building close by its south side, 2.8 m off (way 162157816).
        keeps: [(30.7, -23.6)],
        // Its long north wall runs along the Osaka Loop Line's viaduct, 27°
        // to the map: the box round it east and north reaches over the
        // tracks. The game lays the line 3.2 m from that wall (the real one
        // is 9 m off), nearer than the 4 m a landmark asks for, so this
        // side of the rectangle is 2.06 m inside the wall: it still gives
        // way to any track within 1.9 m of it, more than half a train.
        body: [(-44.45, -60.54), (74.55, 0.74), (51.37, 45.76), (-67.63, -15.53)],
        size: (114.95, 83.98, 108.00))
}

extension Map3DHepFiveFerrisWheel {
    static var encoded: [String: String] { Map3DMeshData.Map3DHepFiveFerrisWheelMesh.encoded }
}
