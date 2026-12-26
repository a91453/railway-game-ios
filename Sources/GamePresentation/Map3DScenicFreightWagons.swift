import Foundation
import Map3DMeshData

/// Scenic freight wagons (`FUSE-WORK-TRAINS`): the local studio's three
/// classic freight cars (the private assets repository's
/// `game-art-previews/docs/art/freight-scenic-wagons-2026-11/revision-2`, #822;
/// lessons in `docs/studio/lessons/freight-scenic-wagons.md`):
/// - deep-blue cylindrical tank car (`freight-tank-car`, 13.60 m),
/// - rust-brown boxcar with sliding doors (`freight-boxcar`, 11.80 m),
/// - dark-grey low-sided gondola carrying timber (`freight-gondola`, 13.20 m).
///
/// One palette colour a triangle, written by `tools/train-models/glb_to_swift.py`
/// (``encoded``, +x the front, +y left, +z up, the rail at 0, 1,067 mm gauge).
/// None has glass or lamps, so they run as middle wagons behind the R200
/// locomotive while the tail wagon carries the red tail marker lamp. No logos,
/// lettering, car numbers or hazard placards.
enum Map3DScenicFreightWagons {
    enum Kind: String, CaseIterable, Sendable {
        case tank
        case boxcar
        case gondola
    }

    /// The colours of the meshes' palette indices, in `--materials` order:
    /// tankBlue, boxRust, doorDark, steel, frame, bogie, metal, handwheel,
    /// timber, trunk, dark.
    static let meshPalette: [UInt32] = [
        Map3DContainerWagon.blue, Map3DContainerWagon.rust, Map3DPalette.timberSiding,
        Map3DPalette.steel, Map3DContainerWagon.frame, Map3DContainerWagon.bogie,
        Map3DContainerWagon.metal, Map3DPalette.tankWhite, Map3DPalette.timber,
        Map3DPalette.trunk, Map3DPalette.dark,
    ]

    /// The GLB stem for each scenic wagon kind.
    static func file(_ kind: Kind) -> String {
        switch kind {
        case .tank: "freight-tank-car"
        case .boxcar: "freight-boxcar"
        case .gondola: "freight-gondola"
        }
    }

    /// `kind`'s scenic freight wagon, its front at +x, no glass and no lamps;
    /// falls back to the bare flat wagon if its mesh does not decode.
    static func model(_ kind: Kind, far: Bool = false) -> Map3DModelPack.Model {
        let name = file(kind) + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let mesh = Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, smooth: true)
        else { return Map3DFreightWagons.model(.empty, far: far) }
        return mesh
    }
}

extension Map3DTrainSet {
    /// Mixed scenic freight train: the R200 diesel locomotive and the three
    /// studio scenic wagons (tank car, boxcar, timber gondola) cycling from
    /// the front, with the container wagon carrying the red tail marker lamp
    /// at the back.
    static func freightMixed(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DFreightWagons.mixedKey
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.middle, .centre, .fourth], cycleFromFront: true,
                             ownLengths: true, far: far ? nil : key + "Far", headOf: far ? "R200CKFar" : "R200CK") {
            Cars(head: Map3DR200.leading(far: far),
                 middle: Map3DScenicFreightWagons.model(.tank, far: far),
                 tail: Map3DContainerWagon.model(.tail, far: far),
                 single: nil,
                 centre: Map3DScenicFreightWagons.model(.boxcar, far: far),
                 fourth: Map3DScenicFreightWagons.model(.gondola, far: far))
        }
    }
}

extension Map3DScenicFreightWagons {
    static var encoded: [String: String] { Map3DMeshData.Map3DScenicFreightWagonMesh.encoded }
}
