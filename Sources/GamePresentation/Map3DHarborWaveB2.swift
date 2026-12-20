import Foundation
import Map3DMeshData

/// Decision 1667: studio Wave B2-A (harbor working fleet: motor dinghy,
/// offshore trawler, and harbor workboat; 3 models, 6 GLBs) and Wave B2-B
/// (harbor gantry crane, modular quay pier, and 4 coastal camp pieces:
/// dome tent, ridge tent, unlit firepit, and picnic table set; 6 models,
/// 8 GLBs), encoded via `tools/train-models/glb_to_swift.py` at
/// `perMetre = 1000` with a single shared 14-slot ``Map3DPalette`` table
/// (zero custom colours, all vertices ``Map3DVertex/plain``).
///
/// Native coordinates: +x seaward / bow / tent front, +y port / along-shore,
/// +z up, metres. Every standalone asset rests on z = 0:
/// - boats sit at `waterLevel - waterline` (motor dinghy 0.32 m,
///   offshore trawler 0.75 m, workboat 0.60 m);
/// - `harbor-pier-module` has its deck at z = 2.00 m (origin placed at
///   `quayTop - 2.00`) and tiles along y every 14.00 m;
/// - `harbor-gantry-crane` sits on `quayTop` with rail centres at
///   x = ±6.40 m and its seaward boom reaching +26.00 m (+12.00 m past
///   the pier fenders at +14.00 m);
/// - all four camp assets stand independently on z = 0 with zero glowing
///   vertices (unlit firewood in `coastal-camp-firepit`), and
///   `coastal-camp-table-set` preserves its `(0, 0, 0.70)` tabletop.
public enum Map3DHarborWaveB2 {
    /// Model keys in ``encoded``; far variants append ``farSuffix``.
    public static let motorDinghyName = "coastal-motor-dinghy"
    public static let offshoreTrawlerName = "coastal-offshore-trawler"
    public static let workboatName = "coastal-workboat"
    public static let gantryCraneName = "harbor-gantry-crane"
    public static let pierModuleName = "harbor-pier-module"
    public static let campDomeTentName = "coastal-camp-dome-tent"
    public static let campRidgeTentName = "coastal-camp-ridge-tent"
    public static let campFirepitName = "coastal-camp-firepit"
    public static let campTableSetName = "coastal-camp-table-set"
    public static let farSuffix = "-far"

    /// All 9 near model keys (3 Wave B2-A boats + 6 Wave B2-B harbor/camp pieces).
    public static let nearNames: [String] = [
        motorDinghyName, offshoreTrawlerName, workboatName,
        gantryCraneName, pierModuleName,
        campDomeTentName, campRidgeTentName, campFirepitName, campTableSetName,
    ]

    /// The 5 base keys that provide a `-far` LOD mesh.
    public static let farBaseNames: [String] = [
        motorDinghyName, offshoreTrawlerName, workboatName,
        gantryCraneName, pierModuleName,
    ]

    /// All 14 encoded GLB keys in sorted order.
    public static let allEncodedNames: [String] = (nearNames + farBaseNames.map { $0 + farSuffix }).sorted()

    /// Draft above keel in metres: place each boat's origin at
    /// `waterLevel - waterline`.
    public static let motorDinghyWaterline: Float = 0.32
    public static let offshoreTrawlerWaterline: Float = 0.75
    public static let workboatWaterline: Float = 0.60

    /// Modular pier & gantry crane alignment constants (metres).
    public static let pierModuleDeckHeight: Float = 2.00
    public static let pierModuleSpanY: Float = 14.00
    public static let pierModuleHalfWidthX: Float = 14.00
    public static let gantryCraneRailHalfGaugeX: Float = 6.40

    /// Picnic table top height in metres.
    public static let campTabletopHeight: Float = 0.70

    /// Shared 14-slot palette in `glb_to_swift.py --materials` order.
    /// Every slot resolves to an existing ``Map3DPalette`` colour (zero custom RGBs).
    public static let meshPalette: [UInt32] = [
        Map3DPalette.tileWhite,       // 0  hullWhite: hulls, legs, crane beams, dome ribs (#EDEFF0)
        Map3DPalette.schoolWalls,     // 1  wallCream: wheelhouse, machinery house, tent gable & awning (#EFE5CF)
        Map3DPalette.limestoneWarm,   // 2  deckSand: boat decks, pier deck strips, tabletop, log ends (#DDD2BE)
        Map3DPalette.concrete,        // 3  concrete: pier deck slab, pile caps, light stones (#CFCBC2)
        Map3DPalette.arcade,          // 4  stoneDark: pier piles, rail grooves, dark stones, winch bases (#6F6A64)
        Map3DPalette.kyushuNavy,      // 5  harborNavy: sheer bands, workboat hull, trolley, tent doors (#214168)
        Map3DPalette.canopy,          // 6  harborBlue: trawler sheer band, fish crates, ridge tent roof (#2F6DB5)
        Map3DPalette.patinaGreen,     // 7  harborGreen: workboat forward deckhouse, dome tent canopy (#6D8E82)
        Map3DPalette.containers[0],   // 8  hullBottom: antifouling hulls, lifebuoys, crane warning bands (#B65C4E)
        Map3DPalette.steel,           // 9  steel: masts, A-frames, stay rods, bollards, tent poles & legs (#8A9099)
        Map3DPalette.mtrCharcoal,     // 10 rubberDark: outboards, fenders, bogies, tent floors, charcoal bed (#464B51)
        Map3DPalette.paneSky,         // 11 windowPane: daylight wheelhouse and crane cab glazing (#7A93A6)
        Map3DPalette.timber,          // 12 timber: dinghy benches, camp firewood logs & picnic benches (#9A7657)
        Map3DPalette.slatGold,        // 13 safetyYellow: safety stripes, funnel rings, container spreader (#A8904A)
    ]

    /// Decodes the encoded mesh `name` in ``meshPalette`` (`perMetre = 1000`,
    /// all vertices ``Map3DVertex/plain``); returns `nil` if decoding fails.
    public static func model(_ name: String, named id: String? = nil) -> Map3DModelPack.Model? {
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: id ?? name, palette: meshPalette)
    }

    /// Decodes the near or `-far` variant of `baseName`.
    public static func model(_ baseName: String, far: Bool, named id: String? = nil) -> Map3DModelPack.Model? {
        let key = far ? baseName + farSuffix : baseName
        return model(key, named: id ?? key)
    }

    /// Origin z-elevation for `harbor-pier-module` so its 2.00 m deck meets `quayTop`.
    public static func pierOriginZ(quayTop: Float) -> Float { quayTop - pierModuleDeckHeight }

    /// Origin z-elevation for `harbor-gantry-crane` so its bogie wheels rest on `quayTop`.
    public static func craneOriginZ(quayTop: Float) -> Float { quayTop }

    /// Origin z-elevation for a boat so its keel rests `waterline` metres below `waterLevel`.
    public static func boatOriginZ(waterLevel: Float, waterline: Float) -> Float { waterLevel - waterline }

    /// Pre-decoded models for repeated scene assembly.
    public static let motorDinghy = model(motorDinghyName)
    public static let offshoreTrawler = model(offshoreTrawlerName)
    public static let workboat = model(workboatName)
    public static let gantryCrane = model(gantryCraneName)
    public static let pierModule = model(pierModuleName)
    public static let campDomeTent = model(campDomeTentName)
    public static let campRidgeTent = model(campRidgeTentName)
    public static let campFirepit = model(campFirepitName)
    public static let campTableSet = model(campTableSetName)

    /// Pre-decoded `-far` variants keyed by their base model name.
    public static let far: [String: Map3DModelPack.Model] = {
        var models: [String: Map3DModelPack.Model] = [:]
        for name in farBaseNames {
            if let decoded = model(name + farSuffix) {
                models[name] = decoded
            }
        }
        return models
    }()
}

extension Map3DHarborWaveB2 {
    static var encoded: [String: String] { Map3DMeshData.Map3DHarborWaveB2Mesh.encoded }
}
