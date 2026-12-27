import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 318: the trains that were drawn as boxes, with models built
/// from the scene kit's train recipes, one per car.
final class Map3DTrainSetTests: XCTestCase {
    /// Decision 554: the Hai-Feng and Shan-Lan, near and far.
    static let tourism: Set = ["HAIFENG", "HAIFENGFar", "SHANLAN", "SHANLANFar"]
    /// Decision 496: the real light rails' sets, near and far.
    static let lightRails: Set = ["danhaiLRT", "danhaiLRTFar", "ankengLRT", "ankengLRTFar", "klrtCAF", "klrtCAFFar",
                                  "klrtCitadis", "klrtCitadisFar"]
    /// Decision 558: the Wenhu line's two fleets, near and far.
    /// Decision 1122: the studio's New Taipei light rails.
    static let newTaipeiLRT: Set = ["danhaiLRT", "danhaiLRTFar", "ankengLRT", "ankengLRTFar"]
    static let wenhu: Set = ["wenhuVAL256", "wenhuVAL256Far", "wenhu370", "wenhu370Far"]
    static let taoyuanAirport: Set = ["taoyuanAirport1000", "taoyuanAirport1000Far", "taoyuanAirport2000", "taoyuanAirport2000Far"]
    private var pack: Map3DModelPack { .standard }
    /// The recipes, their lamps lit as drawn (decision 449 lights a
    /// running car's in the pack only at its train's ends).
    private var recipes: Map3DModelPack { .unbaked }

    /// Decision 539's freight sets and decision 837's (the empty and stone
    /// trains), all behind the R200.
    static let lowFreight: Set<String> = [Map3DFreightWagons.emptyKey, Map3DFreightWagons.emptyKey + "Far",
                                          Map3DFreightWagons.bulkKey, Map3DFreightWagons.bulkKey + "Far"]
    /// Decision 1033's cement train, behind the R200 too, its wagons as
    /// tall as a container wagon's load.
    static let freight: [String] = ["FREIGHT", "FREIGHTFar", Map3DFreightWagons.cementKey, Map3DFreightWagons.cementKey + "Far",
                                    Map3DFreightWagons.mixedKey, Map3DFreightWagons.mixedKey + "Far"]
        + lowFreight.sorted()

    /// Every set's cars are in the pack: a car's length and width, on the
    /// rail, up to a lowered pantograph's height, in their own colours (none
    /// takes the line's but the metro's band), lit at the right end.
    func testEverySetsCarsAreInThePack() throws {
        // Decision 461: the generic metro car the C381 key drew before.
        let lineColoured: Set = ["metroGeneric", "wenhu"]
        // Decision 430: the Chu-Kuang sets, near and far.
        // Decision 483: and the Ming-Ri (decision 1137: an E500 and the
        // Chu-Kuang coaches in its colours).
        let chuKuang: Set = ["E200CK", "E500CK", "R100CK", "R200CK", "SUMMER", "E200CKFar", "E500CKFar", "R100CKFar", "R200CKFar", "SUMMERFar",
                             "MINGRI", "MINGRIFar", "STAR", "STARFar"]  // Decision 953: the Formosa Star's too.
        for set in Map3DTrainSet.all {
            var names = [set.headName]
            for name in [set.middleName, set.tailName, set.singleName, set.pantographName, set.tenderName, set.middleBackName, set.pantographBackName] where pack.index(of: name) != nil { names.append(name) }
            for name in names {
                let model = pack.models[try XCTUnwrap(pack.index(of: name), name)]
                // Decision 782: a registered train's, its own.
                // Decision 837: but a head it borrows (``Map3DTrainSet/headOf``)
                // is the hand-written set's, measured as that one's.
                let registered = name == set.headName && set.headOf != nil ? nil : Map3DTrainRegistry.registration(ofSet: set.key)
                // Decision 331: a tram car is two of its sections; decision
                // 1347: the studio's, 2,540 to 3,144 near and 1,156 to 1,508 far.
                let triangles = registered?.triangles ?? (set.key == "greenTram" ? 2_540...3_144
                    : set.key == "greenTramFar" ? 1_156...1_508
                    // Decision 1137: the studio's coach, 3,988 triangles near
                    // and 1,260 far (decision 430: #1306's was 6,476 and
                    // 4,008); decision 1302: its third round, 4,028 and
                    // 1,732; the last coach 24 more, for its two lamps.
                    : [set.middleName, set.tailName].contains(name) && chuKuang.contains(set.key)
                        ? (set.key.hasSuffix("Far") ? (name == set.tailName ? 1_756...1_756 : 1_732...1_732)
                                                    : (name == set.tailName ? 4_052...4_052 : 4_028...4_028))
                    : ["greenCommuter", "threeCarUrban", "fiveSectionLRT", "sevenSectionLRT"].contains(set.key) ? 2_000...6_000
                    // Decision 399: a steam locomotive, eight to ten thousand.
                    // Decision 930: the Midsummer Formosa's CT273, 5,370 near
                    // and 1,654 far; its tender 2,044 and 664.
                    : name == set.headName && set.key == "SUMMER" ? 5_370...5_370
                    : name == set.headName && set.key == "SUMMERFar" ? 1_654...1_654
                    : name == set.headName && set.key == "STEAM" ? 8_000...10_500
                    // Decision 408: #1201's 700T was eight to nine thousand a
                    // cab and five to six a middle car, so drawn near only
                    // (until decision 988, below);
                    // its E200, five to six thousand (the N700S-G was
                    // here until decision 979; the N700S in its place is a
                    // registered train).
                    : name == set.headName && ["E500CK", "MINGRI", "STAR", "pushPull", "pushPullE1000"].contains(set.key) ? 4_000...10_000
                    // Decision 1131: the studio's PPT1000, 3,132 near;
                    // decision 1302: its second round, 3,204.
                    : name == set.middleName && ["pushPull", "pushPullE1000"].contains(set.key) ? 3_200...3_210
                    // Decision 1140: the studio's EMU3000 (far: the generic
                    // ceiling); decision 2286: made again, 7,378 a cab
                    // and 3,656 to 3,664 the others near.
                    : set.key == "emu3000" ? ([set.headName,set.tailName].contains(name) ? 7_378...7_378:3_656...3_664)
                    // Decision 1106: the studio's EMU800 near units, 3,584 a cab and 2,720 to 3,436 the others;
                    // #1312's EMU500, 4,500 a cab (and the EM) and 2,800 to 2,950 the others.
                    : set.key == "emu800" ? ([set.headName, set.tailName].contains(name) ? 3_584...3_584 : 2_720...3_436)
                    // Decision 904: the studio's cab, 4,682 (its later note,
                    // revision-3); decision 1106: its middle cars, 3,640 the
                    // EM and 4,208 the EP.
                    : set.key == "emu900" ? ([set.headName, set.tailName].contains(name) ? 4_682...4_682 : 3_640...4_208)
                    // Decision 1106: the studio's EMU700, 4,506 a cab and 3,652 to 4,192 the others near, its far cab 1,996.
                    : set.key == "emu700" ? ([set.headName, set.tailName].contains(name) ? 4_506...4_506 : 3_652...4_192)
                    : set.key == "emu700Far" && [set.headName, set.tailName].contains(name) ? 1_996...1_996
                    : set.key == "emu500" ? (name == set.middleName || name == set.middleBackName || [set.headName, set.tailName].contains(name) ? 4_400...4_700 : 2_800...2_950)
                    // Decision 988: the 700T is the owner's old 700 series, 2,212
                    // a cab car and 1,600 to 1,684 the others (after bogie-refresh-2026-11).
                    : ["highSpeed", "highSpeedFar"].contains(set.key) ? Map3DTHSR700T.triangles
                    // Decision 461: #1323's C371 cab, 5,358; decision 2246: 5,810
                    // with the shared bogies, and the C341's 4,522 (3,894 before).
                    // The C381 cab uses its own studio mesh (5,470 triangles).
                    : set.key == "metroC371" && [set.headName, set.tailName].contains(name) ? 5_800...5_900
                    : set.key == "metroC381" && [set.headName, set.tailName].contains(name) ? 5_400...5_600
                    : set.key == "metroC341" && [set.headName, set.tailName].contains(name) ? 4_500...4_600
                    // Decision 466: #1422's Sanying cabs, 4,306 each.
                    : set.key == "sanying" ? 4_200...4_400
                    // Decision 2306: the studio's new Taroko, 6,766 a cab and 4,184
                    // to 4,484 the others near, 1,876 to 2,506 far.
                    : ["taroko", "tarokoFar"].contains(set.key) ? 1_800...6_800
                    // Decision 2301: the studio's second Puyuma, 6,690 a cab and
                    // 3,956 to 4,080 the others near, 1,624 to 2,848 far.
                    : ["puyuma", "puyumaFar"].contains(set.key) ? 1_600...6_700
                    // Decision 483: #1454's Kaohsiung cabs, 5,790 each; #1437's Taichung Green cabs, 4,804.
                    : set.key == "kaohsiung" && [set.headName, set.tailName].contains(name) ? 5_700...5_900
                    : set.key == "taichungGreen" ? 4_700...4_900
                    // Decision 1122: the studio's Danhai and Ankeng half trains
                    // (revision-4), 2,530 to 2,826 near and 1,080 to 1,186 far.
                    : Self.newTaipeiLRT.contains(set.key) ? 1_000...2_900
                    // Decision 1132: the studio's Kaohsiung half trains, 3,070 to
                    // 3,386 near and 1,260 to 1,644 far.
                    : Self.lightRails.contains(set.key) ? 1_200...3_500
                    : name == set.headName && ["R100CK", "R100CKFar"].contains(set.key) ? 100...15_000
                    // Decision 541: the Blue Train's two R100s, 14,636 near and
                    // 6,932 far; decision 1130: the studio's coaches 3,692 to
                    // 3,932 near, 1,580 to 1,676 far.
                    : ["BLUE", "BLUEFar"].contains(set.key) ? 1_500...15_000
                    // Decision 825: the E200 drawn from photographs, 5,784
                    // near (5,296 since decision 1143) and 1,132 far; decision
                    // 1146 (rounded corners and roof, hub caps gone): 4,894 and 1,218;
                    // decision 2246 (the shared bogies): 5,418 and 1,590.
                    : name == set.headName && set.key == "E200CK" ? 4_800...6_000
                    : name == set.headName && set.key == "E200CKFar" ? 1_500...1_600
                    // Decision 1130: the studio's R200, 3,836 near and 1,724 far;
                    // decision 1302: its second round, 5,364 and 2,548.
                    : name == set.headName && (["R200CK", "R200CKFar"] + Self.freight).contains(set.key) ? 2_500...5_400
                    // Decision 554: #1539's EMC and EM, 8,076 near and 3,420 far;
                    // decision 1143: 5,660 and 2,788.
                    : Self.tourism.contains(set.key) && [set.headName, set.tailName].contains(name) ? 2_700...5_700
                    // Decision 531: the DL-38 drawn from photographs, 7,712 near and 2,316 far;
                    // decision 1143: 6,536 and 2,172.
                    : name == set.headName && ["ALISHAN", "ALISHANFar"].contains(set.key) ? 2_000...7_000
                    // Decision 1123: the studio's Wenhu line cars, 3,378 to
                    // 3,734 near and 1,516 to 1,764 far.
                    : Self.wenhu.contains(set.key) ? 1_500...3_750
                    // Decision 1124: the studio's Airport MRT cars (its
                    // revision-2), 4,430 and 4,438 a cab (the DMB 3,882) and
                    // 3,544 the others near, 1,576 to 1,990 far.
                    : Self.taoyuanAirport.contains(set.key) ? 1_500...4_500
                    // Decision 1099: the studio's 45DR1000, 4,404 near
                    // and 1,964 far.
                    : ["dieselRailcar", "dieselRailcarFar"].contains(set.key) ? 1_900...4_500 : 100...4_100)
                XCTAssertTrue(triangles.contains(model.triangleCount), "\(name): \(model.triangleCount) triangles")
                // #900's 700T is 24 m, its Wenhu car 12.6 m, #988's urban
                // EMU 15 m; drawn at the train's car length.
                // Decision 338, later: an articulated LRT's car from cut to cut.
                // Decision 399: the steam locomotives 14.8 and 15.4 m, their
                // tenders 9 and 9.5 m, the four-car metro's cars 12.3 m and
                // the seven-section car's 7.6 to 8.3 m, as they are.
                // Decision 408: the 700T's cars 25.2 to 25.5 m (decision 979:
                // the N700S's 25 m is its registration's),
                // Decision 988: the owner's old 700 series as the 700T, 25 m,
                // its cab cars the real 27 m; no far set.
                let alishan = ["ALISHAN", "ALISHANFar"].contains(set.key)
                let length: ClosedRange<Float> = registered?.length ?? (["highSpeed", "highSpeedFar"].contains(set.key) ? 24.9...27.1
                    // Decision 433: and #1323's C341 units, 23.6 and 23.7 m with their couplers.
                    // Decision 461: and its C371 and C381 units, 23.6 and 23.9 m; the
                    // 610's 16.7 and 17.6 m.
                    // Decision 906: the studio's Taroko, each car its real length.
                    : ["taroko", "tarokoFar"].contains(set.key) ? 20.4...22.1
                    : ["metroC341", "metroC341Far", "metroC371", "metroC371Far", "metroC381", "metroC381Far"].contains(set.key) ? 23...24.5
                    : ["circular610", "circular610Far"].contains(set.key) ? 16.5...17.7 : set.key == "wenhu" ? 12...13.5
                    // Decision 558: #1742's Wenhu line cars, 13.78 m with their couplers.
                    : Self.wenhu.contains(set.key) ? 13.7...13.85
                    : set.key == "threeCarUrban" ? 15...16 : set.key == "sevenSectionLRT" ? 14...16
                    // Decision 930: the CT273 13.40 m and its tender 6.88 m.
                    : name == set.headName && ["SUMMER", "SUMMERFar"].contains(set.key) ? 13.39...13.41
                    : name == set.tenderName && ["SUMMER", "SUMMERFar"].contains(set.key) ? 6.87...6.89
                    : name == set.headName && set.key == "STEAM" ? 14.5...15.5
                    : name == set.tenderName ? 8.9...9.6 : set.key == "fourCarMetro" ? 12.3...12.8
                    : set.key == "blueSeven" ? 7.5...8.4
                    : name == set.headName && ["R100CK", "R100CKFar"].contains(set.key) ? 15.79...15.81
                    // Decision 539: the R200 20.01 m, its container wagons 14.2 m.
                    // Decision 837: and the empty and stone trains'.
                    : name == set.headName && Self.freight.contains(set.key) ? 20.0...20.02
                    : ["FREIGHT", "FREIGHTFar"].contains(set.key) ? 14.1...14.3
                    // Decision 541: the Blue Train's head unit, two R100s back to back.
                    : name == set.headName && ["BLUE", "BLUEFar"].contains(set.key) ? 31.58...31.62
                    // Decision 496: the Citadis is 33.4 m, a half 16.7 m.
                    : ["klrtCitadis", "klrtCitadisFar"].contains(set.key) ? 16.5...17.3
                    // Decision 531: the Alishan train's DL-38 8.9 m and coaches 13 m.
                    : alishan ? (name.hasSuffix("-head") ? 8.8...9.0 : 12.9...13.1) : 17...22.5)
                XCTAssertTrue(length.contains(model.length), "\(name): \(model.length) m long")
                // Decision 531: the 762 mm gauge's cars 2.2 to 2.3 m wide, the
                // coaches' grab bars 2.32 m.
                // Decision 893: the Nanakuma line's small linear-motor cars, 2.49 m wide and 3.145 m high.
                let nanakuma = ["fukuokaNanakumaLine", "fukuokaNanakumaLineFar"].contains(set.key)
                // Decision 930: the maglev car 3.70 m wide over the arms that wrap its guideway.
                let maglev = ["MAGLEV", "MAGLEVFar"].contains(set.key)
                // Decision 957: the steam train's wooden coaches, 2.38 m wide.
                let steamCoach = ["STEAM", "STEAMFar"].contains(set.key) && [set.middleName, set.tailName].contains(name)
                // Decision 1041 (continued): the Kumamoto low-floor tram, 2.40 m
                // wide, its pantograph raised to 5.10 m.
                let kumamoto = [Map3DKumamotoTram.key, Map3DKumamotoTram.key + "Far"].contains(set.key)
                // Decision 1116: the Nagasaki trams 2.30 m wide, the Kagoshima trams 2.44 to 2.47 m.
                // Decision 1843: Kagoshima 9500 (2.470 m), Kumamoto 1200 (2.306 m), Nagasaki 300 (2.260 m).
                let nagasaki = Map3DNagasakiTram.Unit.allCases.contains { [$0.key, $0.key + "Far"].contains(set.key) }
                let nagasaki300 = [Map3DNagasakiTram300.key, Map3DNagasakiTram300.key + "Far"].contains(set.key)
                let kumamoto1200 = [Map3DKumamotoTram1200.key, Map3DKumamotoTram1200.key + "Far"].contains(set.key)
                let kagoshima = Map3DKagoshimaTram.Unit.allCases.contains { [$0.key, $0.key + "Far"].contains(set.key) }
                    || [Map3DKagoshimaTram9500.key, Map3DKagoshimaTram9500.key + "Far"].contains(set.key)
                // Decision 1123: the Wenhu line's rubber-tyred cars, 2.54 and 2.56 m wide.
                let wenhu = Self.wenhu.contains(set.key)
                let muSky = registered?.id == Map3DMeitetsu2000.key
                if muSky {
                    let cab = name == set.headName || name == set.tailName
                    XCTAssertEqual(model.length, cab ? 19.415 : 19.600, accuracy: 0.002, name)
                    XCTAssertEqual(model.maximum.y - model.minimum.y, 2.700, accuracy: 0.001, name)
                }
                // Decision 1602: the 2200 series' five meshes, each its own length.
                let meitetsu2200 = registered?.id == Map3DMeitetsu2200.key
                if meitetsu2200 {
                    let length: Float = name == set.headName ? 19.415 : name == set.fourthName ? 19.600
                        : name == set.tailName ? 18.630 : 18.830
                    XCTAssertEqual(model.length, length, accuracy: 0.002, name)
                    XCTAssertEqual(model.maximum.y - model.minimum.y, 2.700, accuracy: 0.001, name)
                }
                // Decision 1551 & 1552: Nagoya N1000 (2.548 m) & 2000 (2.546 m, 3.430 m high) third-rail cars.
                // Decision 1587: the 5050 (2.546 m).
                // Decision 1710: Tokyo Metro 1000 series (Ginza Line small-profile third-rail car, 2.550 m wide).
                let nagoya2000 = [Map3DNagoya2000.key, Map3DNagoya2000.key + "Far"].contains(set.key)
                let nagoyaSubwaySmall = nagoya2000 || [Map3DNagoyaN1000.key, Map3DNagoyaN1000.key + "Far",
                                                       Map3DNagoya5050.key, Map3DNagoya5050.key + "Far"].contains(set.key)
                let tokyoMetro1000 = [Map3DTokyoMetro1000.key, Map3DTokyoMetro1000.key + "Far"].contains(set.key)
                XCTAssertTrue((alishan ? 2.1...2.35 : nanakuma ? 2.45...2.55 : maglev ? 3.65...3.75 : steamCoach ? 2.36...2.40
                               : kumamoto ? 2.39...2.41 : kumamoto1200 ? 2.29...2.32 : nagasaki ? 2.29...2.31 : nagasaki300 ? 2.25...2.27
                               : kagoshima ? 2.43...2.48 : wenhu ? 2.53...2.57
                               : nagoyaSubwaySmall ? 2.54...2.55 : tokyoMetro1000 ? 2.54...2.56 : 2.6...3.5).contains(model.maximum.y - model.minimum.y), "\(name): \(model.maximum.y - model.minimum.y) m wide")
                XCTAssertEqual(model.minimum.z, 0, accuracy: 0.1, "\(name) stands on the rail")
                // The low-floor tram is lower than a train.
                let height: ClosedRange<Float> = name == set.headName && ["E500CK", "STAR", "MINGRI", "E500CKFar", "STARFar", "MINGRIFar", "pushPull", "pushPullFar", "pushPullE1000", "pushPullE1000Far"].contains(set.key) ? 5.2...5.5
                    : ["greenTram", "greenTramFar", "fiveSectionLRT", "sevenSectionLRT"].contains(set.key) ? 3.2...4.6
                    // Decision 1122: the studio's Danhai and Ankeng cars, their
                    // pantographs raised to 4.65 m (the back half, with none, 3.60 m).
                    : Self.newTaipeiLRT.contains(set.key) ? 3.5...4.7
                    // Decision 957: and its wooden coaches 3.40 m to their ventilators.
                    : ["STEAM", "STEAMFar"].contains(set.key) ? 3.38...4.7
                    // Decision 408: #1201's E200 and the 700T's pantographs (decision 422: far too;
                    // decision 989: the 700 series', the 700T's own).
                    : ["E200CK", "E200CKFar", "highSpeed", "highSpeedFar", "n700s", Map3DN700A.key, Map3DN700A.key + "Far", Map3DN700ST.key, Map3DN700SKamome.key, Map3DN700SKamome.key + "Far", Map3DSeries700.key, "emu3000", "emu3000Far"].contains(set.key) ? 3.4...4.9
                    // Decision 432: and the EMU800's and EMU500's pantographs, 5.2 and 5.0 m;
                    // decision 435: and the EMU900's, 5.18 m.
                    // Decision 554: and #1539's EP's, 5.0 m.
                    // Decision 560: and #1730's EMU700's EP, 4.98 m.
                    : ["emu800", "emu800Far", "emu500", "emu500Far", "emu900", "emu900Far", "emu700", "emu700Far"].contains(set.key) || Self.tourism.contains(set.key) ? 3.4...5.3
                    // Decision 1152: the 883 series' pantograph cars, raised to 4.92 m.
                    : [Map3DKyushu883.key, Map3DKyushu883.key + "Far"].contains(set.key) ? 3.6...5.0
                    // Decision 1327: the 885 series' pantograph cars, raised to 4.85 m.
                    : [Map3DKyushu885.key, Map3DKyushu885.key + "Far"].contains(set.key) ? 3.6...4.9
                    // Decision 2169: the 500 series' pantograph cars 2 and 7, raised to 4.74 m.
                    : [Map3DShinkansen500.key, Map3DShinkansen500.key + "Far"].contains(set.key) ? 3.6...4.9
                    // Decision 2292: Hong Kong's airport railway, 3.7 m to the roof, the raised pantograph's strip at 4.85 m.
                    : [Map3DMTRAirportLine.expressKey, Map3DMTRAirportLine.expressKey + "Far",
                       Map3DMTRAirportLine.tungChungKey, Map3DMTRAirportLine.tungChungKey + "Far"].contains(set.key) ? 3.6...4.9
                    // Decision 2269: the 800 series' pantograph cars 2 and 5, raised to 4.90 m.
                    : [Map3DKyushu800.key, Map3DKyushu800.key + "Far"].contains(set.key) ? 3.6...4.9
                    // Decision 2276: the Kyushu N700's pantograph cars 2 and 7, raised to 4.58 m.
                    : [Map3DKyushuN700.key, Map3DKyushuN700.key + "Far"].contains(set.key) ? 3.6...4.6
                    // Decision 2190: the Nankai 50000's cars 2 and 5, their two pantographs raised to 4.95 m.
                    : [Map3DNankai50000.key, Map3DNankai50000.key + "Far"].contains(set.key) ? 3.6...5.0
                    // Decision 1323: the 787 series' pantograph cars, raised to 4.85 m.
                    : [Map3DKyushu787.key, Map3DKyushu787.key + "Far"].contains(set.key) ? 3.6...4.9
                    // Decision 1274: the Hankyu 2300's pantograph cars, their two pantographs raised to 4.77 m.
                    : [Map3DHankyu2300.key, Map3DHankyu2300.key + "Far"].contains(set.key) ? 3.6...4.8
                    // Decision 1450: the Hankyu 1000's cars 2 and 6, their two pantographs raised to 4.77 m.
                    : [Map3DHankyu1000.key, Map3DHankyu1000.key + "Far"].contains(set.key) ? 3.6...4.8
                    // Decision 1465: the Hankyu 8000's cars 1 and 7, their two diamond pantographs raised to 4.77 m.
                    : [Map3DHankyu8000.key, Map3DHankyu8000.key + "Far"].contains(set.key) ? 3.6...4.8
                    // Decision 1466: the Hankyu 9000's cars 1 and 7, their two single-arm pantographs raised to 4.77 m.
                    : [Map3DHankyu9000.key, Map3DHankyu9000.key + "Far"].contains(set.key) ? 3.6...4.8
                    // Decision 1468: the Hankyu 1300's cars 2 and 6, their two single-arm pantographs raised to 4.77 m.
                    : [Map3DHankyu1300.key, Map3DHankyu1300.key + "Far"].contains(set.key) ? 3.6...4.8
                    // Decision 1567: the 313 series raises one pantograph to 4.50 m on cars 1, 4 and 7.
                    : [Map3DJRCentral313.key, Map3DJRCentral313.key + "Far"].contains(set.key) ? 3.6...4.6
                    // Decision 1553: Aonami 1000, CU731 at 4.005 m and raised PT7134 at 4.500 m.
                    : [Map3DAonami1000.key, Map3DAonami1000.key + "Far"].contains(set.key) ? 3.9...4.6
                    // Decision 1550: the 315 series raises one pantograph to 4.50 m on cars 2, 3, 6 and 7.
                    : [Map3DJRCentral315.key, Map3DJRCentral315.key + "Far"].contains(set.key) ? 3.6...4.6
                    // Decision 1453: the Kyoto Subway 20's cars 2 and 5, their two pantographs raised to 4.65 m.
                    : [Map3DKyotoSubway20.key, Map3DKyotoSubway20.key + "Far"].contains(set.key) ? 3.6...4.7
                    // Decision 1457: the Hanshin 5700's cars 2 and 3, their pantographs raised to 4.65 m.
                    // Decision 1473: the Hanshin 8000's middle pantograph cars, raised to 4.65 m.
                    : [Map3DHanshin5700.key, Map3DHanshin5700.key + "Far", Map3DHanshin8000.key, Map3DHanshin8000.key + "Far"].contains(set.key) ? 3.6...4.7
                    // Decision 1461: the Nankai 8300's cab cars, their pantographs raised to 4.65 m.
                    // Decision 1817: the Nankai 12000's cab cars (`cab` and `cab4`), their pantographs raised to 4.65 m.
                    // Decision 1843: JR Kyushu 305 series motor cars (`panto`), twin pantographs raised to 4.65 m.
                    : [Map3DNankai8300.key, Map3DNankai8300.key + "Far",
                       Map3DNankai12000.key, Map3DNankai12000.key + "Far",
                       Map3DKyushu305.key, Map3DKyushu305.key + "Far"].contains(set.key) ? 3.6...4.7
                    // Decision 2306: the Taroko's cars 3 and 6, their single-arm pantographs raised to 4.84 m.
                    : [Map3DTEMU1000.key, Map3DTEMU1000.key + "Far"].contains(set.key) ? 4.0...4.85
                    // Decision 1555: Mu-Sky's raised pantographs on cars 3 and 4.
                    : muSky ? 3.9...4.6
                    // Decision 1602: the 2200 series' raised pantographs on cars 1, 4 and 6.
                    : meitetsu2200 ? 3.9...4.6
                    // Decision 1291: the Keihan 8000's car 1 and car 7, their two pantographs raised to 4.70 m.
                    : [Map3DKeihan8000.key, Map3DKeihan8000.key + "Far"].contains(set.key) ? 3.6...4.8
                    // Decision 2240: the 281 series' cars 2 and 5, their WPS27D pantographs raised to 4.95 m.
                    : [Map3DJRWest281.key, Map3DJRWest281.key + "Far"].contains(set.key) ? 3.5...5.0
                    // Decision 2301: the Puyuma's cars 3 and 6, their single-arm pantographs raised to 4.83 m.
                    : [Map3DTEMU2000.key, Map3DTEMU2000.key + "Far"].contains(set.key) ? 4.0...4.85
                    // Decision 1294: the Kintetsu 80000's pantograph cars, raised to 4.87 m (decision 2228).
                    : [Map3DKintetsu80000.key, Map3DKintetsu80000.key + "Far"].contains(set.key) ? 3.6...4.95
                    // Decision 1554: both middle cars carry a PT48 raised to 4.70 m.
                    // Decision 1588: the 2610's cars 2 and 4 raise PT42s to 4.70 m, cars 1 and 3 reach 4.03 m.
                    : [Map3DKintetsu5200.key, Map3DKintetsu5200.key + "Far",
                       Map3DKintetsu2610.key, Map3DKintetsu2610.key + "Far"].contains(set.key) ? 3.9...4.8
                    // Decision 1441: the Kintetsu 5820 and 8A's pantograph cars, raised to 4.70 m.
                    // Decision 1470: the Kintetsu 9020's Mc pantograph car, twin pans raised to 4.70 m.
                    : [Map3DKintetsu5820.key, Map3DKintetsu5820.key + "Far", Map3DKintetsu8A.key, Map3DKintetsu8A.key + "Far",
                       Map3DKintetsu9020.key, Map3DKintetsu9020.key + "Far"].contains(set.key) ? 3.6...4.8
                    // Decision 531: the forest railway's low cars, 3.05 and 3.22 m.
                    : alishan ? 3.0...3.3
                    : nanakuma ? 3.1...3.2
                    : nagoya2000 ? 3.42...3.44
                    : kumamoto ? 5.05...5.15
                    // Decision 864: the Finnish double-deck coaches, 5.2 m (decision 900: the control car and the sleepers too).
                    // Decision 930: the night train's restaurant car a single-deck one, 3.97 m.
                    : name == set.pantographName && set.key.hasPrefix("finlandNight") ? 3.9...4.0
                    : name != set.headName && set.key.hasPrefix("finland") ? 5.1...5.3
                    // Decision 1951: their locomotives, the back pantograph raised to the 6.1 m wire.
                    : set.key.hasPrefix("finland") ? 6.08...6.12
                    // Decision 930: a straddling car with the skirts that reach
                    // down beside its beam, 5.08 m, and a suspended car with its
                    // bogies' housing on its roof, 4.72 m, each standing on the rail.
                    : ["MONORAIL", "MONORAILFar"].contains(set.key) ? 5.0...5.2
                    : ["SKYRAIL", "SKYRAILFar"].contains(set.key) ? 4.6...4.8
                    // Mixed scenic freight: the low-sided timber gondola stands 2.68 m.
                    : name == set.fourthName && [Map3DFreightWagons.mixedKey, Map3DFreightWagons.mixedKey + "Far"].contains(set.key) ? 2.6...2.8
                    // Decision 837: a bare flat wagon (its hand brake and tail
                    // lamp the highest) and the hopper wagons of stone (3.21 m,
                    // its later note), lower than a container wagon.
                    : name != set.headName && Self.lowFreight.contains(set.key) ? 1.1...3.3 : 3.4...4.6
                XCTAssertTrue(height.contains(model.maximum.z), "\(name): \(model.maximum.z) m tall")
                if lineColoured.contains(set.key) {
                    XCTAssertTrue(model.vertices.contains { $0.color >> 24 == 0 }, "\(name): the band is the line's colour")
                } else {
                    XCTAssertTrue(model.vertices.allSatisfy { $0.color >> 24 == 0xFF }, "\(name) keeps its own colours")
                }
                XCTAssertTrue(model.vertices.allSatisfy { abs(Map3DPoint($0.nx, $0.ny, $0.nz).length - 1) < 1e-3 }, name)
            }
            let middle = (recipes.models[try XCTUnwrap(pack.index(of: set.headName))].minimum.x
                + recipes.models[try XCTUnwrap(pack.index(of: set.headName))].maximum.x) / 2
            let head = recipes.models[try XCTUnwrap(pack.index(of: set.headName))]
            if ["R100CK", "R100CKFar"].contains(set.key) {
                // R100 carries real lens colours at both physical ends.
                // Runtime end lamps, rather than recipe glow, choose the lit end.
                let index = try XCTUnwrap(pack.index(of: set.headName))
                let lights = try XCTUnwrap(pack.lights[index])
                XCTAssertFalse(lights.lamps(atFront: true).head.isEmpty)
                XCTAssertFalse(lights.lamps(atFront: false).head.isEmpty)
            } else {
                XCTAssertTrue(head.vertices.contains { $0.glows && $0.x > middle + 4 }, "\(set.key): the head's lamps at the front")
                XCTAssertFalse(head.vertices.contains { $0.glows && $0.x < middle - 4 }, "\(set.key): none at its back")
            }
            if let tail = pack.index(of: set.tailName).map({ recipes.models[$0] }) {
                XCTAssertTrue(tail.vertices.contains { $0.glows && $0.x < -4 }, "\(set.key): the tail's lamps at the back")
                XCTAssertFalse(tail.vertices.contains { $0.glows && $0.x > 4 }, "\(set.key): none at its front")
            }
            if let single = pack.index(of: set.singleName).map({ recipes.models[$0] }) {
                XCTAssertTrue(single.vertices.contains { $0.glows && $0.x > 4 } && single.vertices.contains { $0.glows && $0.x < -4 },
                              "\(set.key): a railcar alone has a cab at each end")
            }
        }
    }

    /// The types that were boxes now have their models; decision 930:
    /// maglev, skyrail and monorail too.
    func testTheTypesThatWereBoxes() {
        // Decision 399: and the steam train.
        for code in ["E200CK", "E500CK", "R100CK", "R200CK", "BLUE", "MINGRI", "STAR", "SUMMER", "STEAM", "MAGLEV", "SKYRAIL", "MONORAIL"] {
            XCTAssertNotNil(pack.models(forType: code), code)
        }
    }

    /// Decision 399: the sets drawn at their own lengths. The Midsummer
    /// Formosa and the steam train: the locomotive, its tender against it
    /// and the coaches 0.6 m apart, the last one lit; the linear-motor
    /// metro's cars 12.3 m apart; four light metro cars the seven-section
    /// car, seven units whatever its count. The rest stay 20 m a car.
    /// Decision 430: the Midsummer Formosa's coaches are #1306's, 20 m each.
    func testTheSetsDrawnAtTheirOwnLengths() throws {
        func layout(_ key: String, _ count: Int) throws -> [(String, Float, Float)] {
            try XCTUnwrap(pack.layout(forType: key, count: count), key).map { (pack.models[$0.model].name, $0.length, $0.gap) }
        }
        let summer = try layout("SUMMER", 4)
        XCTAssertEqual(summer.map(\.0), ["set-SUMMER-head", "set-SUMMER-tender", "set-SUMMER-car", "set-SUMMER-car", "set-SUMMER-tail"])
        for (car, (length, gap)) in zip(summer, zip([13.4, 6.88, 20, 20, 20] as [Float], [0, 0.6, 0.6, 0.6, 0] as [Float])) {
            XCTAssertEqual(car.1, length, accuracy: 0.01, car.0)
            XCTAssertEqual(car.2, gap, accuracy: 1e-6, car.0)
        }
        XCTAssertEqual(try layout("STEAM", 1).map(\.0), ["set-STEAM-head", "set-STEAM-tender"], "a locomotive alone keeps its tender")
        XCTAssertEqual(try layout("STEAM", 2).map(\.0), ["set-STEAM-head", "set-STEAM-tender", "set-STEAM-tail"])
        let four = try layout("L", 4)
        XCTAssertEqual(four.map(\.0), ["set-fourCarMetro-head", "set-fourCarMetro-car", "set-fourCarMetro-car", "set-fourCarMetro-tail"])
        // #1081's 12.3 m pitch: the middle cars' bounds are their pitch,
        // the cab cars' reach on to their couplers.
        XCTAssertEqual(four[1].1, 12.32, accuracy: 0.01)
        XCTAssertTrue(four.allSatisfy { $0.2 == 0 })
        let seven = try layout("C", 4)
        XCTAssertEqual(seven.map(\.0), ["set-blueSeven-head"] + Array(repeating: "set-blueSeven-car", count: 5) + ["set-blueSeven-tail"])
        XCTAssertEqual(seven.reduce(0) { $0 + $1.1 }, Map3DSevenCarBlue.formation().length, accuracy: 0.01, "as long as #1094's whole car")
        let steam = try layout("STEAM", 3)
        XCTAssertEqual(steam[0].1 + steam[0].2 + steam[1].1, Map3DDuplexSteam.formation().length, accuracy: 0.01,
                       "the locomotive and tender as #1118 couples them")
        for key in ["", "C"] { XCTAssertNil(pack.layout(forType: key, count: 3), key) }
        // R100 uses its native metre length; its dedicated integration tests
        // cover all counts and preserve the existing coach payloads.
        XCTAssertNotNil(pack.layout(forType: "R100CK", count: 3))
        // Decision 461: the player's metro is the C381's units at their own lengths.
        XCTAssertEqual(try layout("A", 3).map(\.0), ["set-metroC381-head", "set-metroC381-car", "set-metroC381-tail"])
        // Only half as far as other cars: the steam locomotives are eight
        // to ten thousand triangles.
        XCTAssertEqual(Map3DTrainSet.reach(of: "SUMMER"), Map3DTrainSet.tramReach)
        XCTAssertEqual(Map3DTrainSet.reach(of: "STEAM"), Map3DTrainSet.tramReach)
        // Decision 461: the L's set while the pack is locked is the C381, whose far set takes over from 500 m.
        XCTAssertEqual(Map3DTrainSet.reach(of: "L"), Map3DTrainSet.tramReach)
        XCTAssertEqual(Map3DTrainSet.reach(of: "fourCarMetro"), Map3DTrains.modelReach)
        // The locomotive's headlamp lit at its smokebox's lens (decision
        // 930: the CT273's own lens, on top of its smokebox).
        let head = recipes.models[try XCTUnwrap(pack.index(of: "set-SUMMER-head"))]
        let lamp = head.vertices.filter(\.glows)
        XCTAssertFalse(lamp.isEmpty)
        XCTAssertTrue(lamp.allSatisfy { abs($0.x - 5.435) < 0.02 && abs($0.z - 3.44) < 0.14 && abs($0.y) < 0.14 })
    }

    /// A train's key: its type's when the type has a style or a set, else
    /// its performance's set (the Chu-Kuang presets are their types'), else
    /// its type's.
    func testATrainsKey() {
        XCTAssertEqual(Map3DTrainSet.key(type: nil, performance: .tiltingPuyuma), "puyuma")
        XCTAssertEqual(Map3DTrainSet.key(type: nil, performance: .tiltingTaroko), "taroko")
        XCTAssertEqual(Map3DTrainSet.key(type: nil, performance: .dieselRailcar), "dieselRailcar", "decision 952: its own curves")
        XCTAssertEqual(Map3DTrainSet.key(type: nil, performance: .dieselExpress), "dieselExpress")
        XCTAssertEqual(Map3DTrainSet.key(type: nil, performance: .r100ChuKuang), "R100CK")
        XCTAssertEqual(Map3DTrainSet.key(type: nil, performance: .standard), "")
        XCTAssertEqual(Map3DTrainSet.key(type: .emu3000, performance: .tiltingPuyuma), "EMU3000", "the type's style first")
        XCTAssertEqual(Map3DTrainSet.key(type: .blueTrain, performance: .r100ChuKuang), "BLUE")
        XCTAssertEqual(Map3DTrainSet.key(type: .mingRi, performance: .mingRi), "MINGRI")
        XCTAssertEqual(Map3DTrainSet.key(type: nil, performance: .mingRi), "MINGRI", "the performance's set")
        XCTAssertEqual(Map3DTrainSet.key(type: .formosaStar, performance: .formosaStar), "STAR")
        XCTAssertEqual(Map3DTrainSet.key(type: nil, performance: .formosaStar), "STAR", "the performance's set")
        XCTAssertEqual(Map3DTrainSet.key(type: .midsummerFormosa, performance: .midsummerFormosa), "SUMMER")
        XCTAssertEqual(Map3DTrainSet.key(type: nil, performance: .midsummerFormosa), "SUMMER", "the performance's set")
        XCTAssertEqual(Map3DTrainSet.key(type: .steam, performance: .steam), "STEAM")
        XCTAssertEqual(Map3DTrainSet.key(type: nil, performance: .metroC381), "metroC381")
        XCTAssertEqual(Map3DTrainSet.key(type: nil, performance: .metro), "metroC381", "a metro is a C381")
    }

    /// Which model each car is: a hauled set's locomotive, coaches and lit
    /// last coach; the push-pull set's power car at both ends; a railcar
    /// alone, or its two cab cars; the others' last car their head turned.
    func testEachCarsModel() throws {
        func names(_ key: String, _ count: Int) -> [String] {
            (0..<count).map { car in
                guard let index = pack.modelIndex(forType: key, carIndex: car, count: count) else { return "-" }
                return pack.models[index].name + (pack.isTurned(forType: key, carIndex: car, count: count) ? " turned" : "")
            }
        }
        XCTAssertEqual(names("R100CK", 4), ["set-R100CK-head", "set-R100CK-car", "set-R100CK-car", "set-R100CK-tail"])
        XCTAssertEqual(names("pushPull", 3), ["set-pushPull-head", "set-pushPull-car", "set-pushPull-head turned"])
        XCTAssertEqual(names("dieselExpress", 1), ["set-dieselRailcar-single"], "a DR1000 alone")
        XCTAssertEqual(names("dieselExpress", 2), ["set-dieselRailcar-head", "set-dieselRailcar-tail"])
        XCTAssertEqual(names("dieselExpress", 3), ["set-dieselExpress-head", "set-dieselExpress-car", "set-dieselExpress-tail"], "a DR3100 set")
        XCTAssertEqual(names("puyuma", 3), ["set-puyuma-head", "set-puyuma-car", "set-puyuma-tail"])
        // Decision 331, later: two cars of it are the green two-car EMU;
        // one car, or a typed flat-fronted EMU, stays the commuter.
        XCTAssertEqual(names("", 2), ["set-greenCommuter-head", "set-greenCommuter-tail"])
        XCTAssertEqual(names("", 1), ["commuter-cab"])
        // Decision 331, fourth: three cars of it are the three-car urban
        // EMU; four or more the owner's old red commuter car.
        XCTAssertEqual(names("", 3), ["set-threeCarUrban-head", "set-threeCarUrban-car", "set-threeCarUrban-tail"])
        XCTAssertEqual(names("", 4), ["set-redCommuter-head", "set-redCommuter-car", "set-redCommuter-car", "set-redCommuter-tail"])
        // Decision 930: the EMU100 is its own set.
        XCTAssertEqual(names("EMU100", 2), ["set-EMU100-head", "set-EMU100-tail"])
        // As #900 has them (the author, 2026-10-21): the 700T with its two
        // pantograph cars, the EMU3000, every metro size a C381 (decision
        // 461: #1323's, at its own lengths).
        XCTAssertEqual(names("HSR", 1), ["set-highSpeed-head"])
        // Decision 988: the back half's cars are the same cars turned round,
        // so the two pantographs face each other.
        XCTAssertEqual(names("HSR", 12), ["set-highSpeed-head", "set-highSpeed-car", "set-highSpeed-car", "set-highSpeed-panto",
                                          "set-highSpeed-car", "set-highSpeed-car", "set-highSpeed-carBack", "set-highSpeed-carBack",
                                          "set-highSpeed-pantoBack", "set-highSpeed-carBack", "set-highSpeed-carBack", "set-highSpeed-tail"])
        XCTAssertEqual(names("EMU3000", 3), ["set-emu3000-head", "set-emu3000-car", "set-emu3000-tail"])
        for code in ["A", "B", "D"] {
            XCTAssertEqual(names(code, 2), ["set-metroC381-head", "set-metroC381-tail"], code)
        }
        // Decision 399: the linear-motor metro is the four-car metro.
        XCTAssertEqual(names("L", 2), ["set-fourCarMetro-head", "set-fourCarMetro-tail"])
        // Decision 331: the light metro is the green tram (decision 338,
        // later: but two or three cars of it an articulated LRT; decision
        // 399: four the seven-section car).
        XCTAssertEqual(names("C", 1), ["set-greenTram-single"])
        XCTAssertEqual(names("C", 5), ["set-greenTram-head", "set-greenTram-car", "set-greenTram-car", "set-greenTram-car", "set-greenTram-tail"])
        // Decision 558: the people mover is the Wenhu line's 370.
        XCTAssertEqual(names("APM", 2), ["set-wenhu370-head", "set-wenhu370-tail"])
    }

    /// Decision 331: a tram car is two of the tram's sections, as long as
    /// the light metro's car once stretched to it; the cabs only at the
    /// train's two ends, the pantograph on the last car.
    func testTheLightMetroIsTheGreenTram() throws {
        func model(_ name: String) throws -> Map3DModelPack.Model { pack.models[try XCTUnwrap(pack.index(of: name), name)] }
        let section = Map3DGreenTram.model(.middle).triangleCount
        XCTAssertEqual(try model("set-greenTram-car").triangleCount, 2 * section)
        let head = try model("set-greenTram-head"), tail = try model("set-greenTram-tail")
        XCTAssertEqual(head.length, 2 * Map3DGreenTram.sectionLength + Map3DGreenTram.gap + 0.11, accuracy: 0.2)
        let carLength = Float(TrainType.c.spec.carLength) / Float(WorldCoordinate.unitsPerMetre) - Map3DTrains.carGap
        XCTAssertTrue((0.8...0.9).contains(carLength / head.length), "drawn \(carLength / head.length) times its length")
        XCTAssertLessThan(head.maximum.z, 3.4, "no pantograph on the head car")
        XCTAssertGreaterThan(tail.maximum.z, 4, "the pantograph on the last")
        XCTAssertFalse(try model("set-greenTram-car").vertices.contains(where: \.glows), "no lamps between")
        // Ten times a metro car's triangles, so drawn half as far.
        XCTAssertEqual(Map3DTrainSet.reach(of: "EMU3000"),Map3DTrainSet.tramReach)
        XCTAssertEqual(Map3DTrainSet.reach(of: "C"), 500)
        XCTAssertEqual(Map3DTrainSet.reach(of: "greenTram"), 500)
        for key in ["", "puyumaFar", "metroGeneric"] { XCTAssertEqual(Map3DTrainSet.reach(of: key), Map3DTrains.modelReach, key) }
        // Decision 825: the DR1000 and DR3100 have far sets (decision 511),
        // so they are drawn as them from 500 m, not as their near cars to 900 m.
        for key in ["dieselExpress", "dieselRailcar"] { XCTAssertEqual(Map3DTrainSet.reach(of: key), Map3DTrainSet.tramReach, key) }
        // Decision 461: the player's metro is the C381 now, its far set from 500 m.
        XCTAssertEqual(Map3DTrainSet.reach(of: "B"), Map3DTrainSet.tramReach)
        // Decision 426: the Puyuma, ten thousand triangles a set, like the Taroko.
        XCTAssertEqual(Map3DTrainSet.reach(of: "puyuma"), Map3DTrainSet.tramReach)
    }

    /// Decision 1335: the general four-car commuter is selected by
    /// count for an empty type code, and directly in the showcase.
    func testRedCommuterSwitchesAt500MetresWithOrWithoutATypeCode() throws {
        XCTAssertTrue(Map3DTrainSet.nearOnly.contains(Map3DRedCommuter.key))
        for code in ["", Map3DRedCommuter.key] {
            for (car, role) in ["head", "car", "car", "tail"].enumerated() {
                let near = try XCTUnwrap(pack.modelIndex(forType: code, carIndex: car, count: 4))
                let far = try XCTUnwrap(pack.index(of: "set-redCommuterFar-\(role)"))
                XCTAssertEqual(pack.model(near, forType: code, count: 4, at: 499), near)
                XCTAssertEqual(pack.model(near, forType: code, count: 4, at: 500), far)
                XCTAssertNotNil(pack.lights[far]?.windows)
                XCTAssertNil(pack.model(near, forType: code, count: 4, at: Map3DTrains.modelReach))
            }
        }
        for count in 1...3 {
            let near = try XCTUnwrap(pack.modelIndex(forType: "", carIndex: 0, count: count))
            XCTAssertEqual(pack.model(near, forType: "", count: count, at: 500), near)
        }
    }

    /// Decision 331, later: the green two-car EMU's cars are #961's two
    /// units as they are, the trailing unit's cab at its back, so no car
    /// is turned; drawn as far as the other trains.
    func testTwoCommuterCarsAreTheGreenEMU() throws {
        func model(_ name: String) throws -> Map3DModelPack.Model { pack.models[try XCTUnwrap(pack.index(of: name), name)] }
        let head = try model("set-greenCommuter-head"), tail = try model("set-greenCommuter-tail")
        // The units as they are, and two lamps (twelve triangles each).
        XCTAssertEqual(head.triangleCount, Map3DGreenCommuter.model(.leading).triangleCount + 24)
        XCTAssertEqual(tail.triangleCount, Map3DGreenCommuter.model(.trailing).triangleCount + 24)
        XCTAssertEqual(head.length, Map3DGreenCommuter.model(.leading).length, accuracy: 0.05)
        XCTAssertFalse(pack.isTurned(forType: "", carIndex: 1, count: 2))
        XCTAssertFalse(pack.isTurned(forType: "", carIndex: 3, count: 4), "four cars: the red commuter's own tail car")
        XCTAssertEqual(Map3DTrainSet.reach(of: "greenCommuter"), Map3DTrains.modelReach)
        XCTAssertTrue((2_000...6_000).contains(head.triangleCount), "\(head.triangleCount) triangles")
    }

    /// Decision 331, fourth: the three-car urban EMU's cars are #988's three
    /// units as they are, the cabs only at the train's two ends, so no car
    /// is turned; drawn as far as the other trains.
    func testThreeCommuterCarsAreTheUrbanEMU() throws {
        func model(_ name: String) throws -> Map3DModelPack.Model { recipes.models[try XCTUnwrap(pack.index(of: name), name)] }
        let head = try model("set-threeCarUrban-head"), middle = try model("set-threeCarUrban-car")
        let tail = try model("set-threeCarUrban-tail")
        // The units as they are, and two lamps (twelve triangles each) at
        // each cab, none on the middle car.
        XCTAssertEqual(head.triangleCount, Map3DThreeCarUrban.model(.leading).triangleCount + 24)
        XCTAssertEqual(middle.triangleCount, Map3DThreeCarUrban.model(.middle).triangleCount)
        XCTAssertEqual(tail.triangleCount, Map3DThreeCarUrban.model(.trailing).triangleCount + 24)
        XCTAssertFalse(middle.vertices.contains(where: \.glows), "no lamps between")
        XCTAssertEqual(head.length, Map3DThreeCarUrban.model(.leading).length, accuracy: 0.05)
        // The lamps stand clear of the raked cab face, over its lamp blocks.
        let lamps = head.vertices.filter(\.glows)
        XCTAssertGreaterThan(lamps.map(\.x).min() ?? 0, 7.48)
        XCTAssertEqual(Set(lamps.map { $0.y > 0 }).count, 2, "a lamp each side")
        XCTAssertFalse(pack.isTurned(forType: "", carIndex: 2, count: 3))
        XCTAssertEqual(Map3DTrainSet.reach(of: "threeCarUrban"), Map3DTrains.modelReach)
    }

    /// Decision 338, later: a two-car light metro is #992's five-section
    /// LRT, a three-car one its seven-section LRT, each whole train cut
    /// into its cars on plain body; one car, or four and more, stay the
    /// green tram. The cars are as long as the cuts are apart, so stretched
    /// to the light metro's car the sections keep their proportions; the
    /// body at a cut is drawn on into the gap and closed.
    func testTwoOrThreeLightMetroCarsAreAnArticulatedLRT() throws {
        func names(_ key: String, _ count: Int) -> [String] {
            (0..<count).map { car in
                guard let index = pack.modelIndex(forType: key, carIndex: car, count: count) else { return "-" }
                return pack.models[index].name + (pack.isTurned(forType: key, carIndex: car, count: count) ? " turned" : "")
            }
        }
        func model(_ name: String) throws -> Map3DModelPack.Model { recipes.models[try XCTUnwrap(pack.index(of: name), name)] }
        XCTAssertEqual(names("C", 2), ["set-fiveSectionLRT-head", "set-fiveSectionLRT-tail"])
        XCTAssertEqual(names("C", 3), ["set-sevenSectionLRT-head", "set-sevenSectionLRT-car", "set-sevenSectionLRT-tail"])
        XCTAssertEqual(names("C", 1), ["set-greenTram-single"])
        XCTAssertEqual(names("C", 5), ["set-greenTram-head", "set-greenTram-car", "set-greenTram-car", "set-greenTram-car", "set-greenTram-tail"])
        XCTAssertEqual(names("L", 2), ["set-fourCarMetro-head", "set-fourCarMetro-tail"], "the linear-motor metro is no LRT")
        XCTAssertNil(pack.index(of: "set-fiveSectionLRT-car"), "only ever two cars")

        let carLength = Float(TrainType.c.spec.carLength) / Float(WorldCoordinate.unitsPerMetre) - Map3DTrains.carGap
        // Each car: its length (cut to cut, or to its nose), the stretch
        // to the light metro's car, and whether it is cut in front, behind.
        let five = Map3DFiveSectionLRT.formation(), seven = Map3DSevenSectionLRT.formation()
        let cars: [(String, Float, ClosedRange<Float>, Bool, Bool)] = [
            ("set-fiveSectionLRT-head", five.maximum.x, 1.07...1.09, false, true),
            ("set-fiveSectionLRT-tail", -five.minimum.x, 1.07...1.09, true, false),
            ("set-sevenSectionLRT-head", seven.maximum.x - 7.08, 1.16...1.19, false, true),
            ("set-sevenSectionLRT-car", 2 * 7.08, 1.28...1.31, true, true),
            ("set-sevenSectionLRT-tail", -seven.minimum.x - 7.08, 1.16...1.19, true, false),
        ]
        for (name, length, stretch, cutInFront, cutBehind) in cars {
            let car = try model(name)
            XCTAssertEqual(car.length, length, accuracy: 0.01, name)
            XCTAssertTrue(stretch.contains(carLength / car.length), "\(name): drawn \(carLength / car.length) times its length")
            // Past a cut, half the gap once stretched; nothing past a nose.
            let reach = Map3DTrains.carGap / 2 * car.length / carLength
            let front = car.vertices.map(\.x).max() ?? 0, back = car.vertices.map(\.x).min() ?? 0
            XCTAssertEqual(front - car.maximum.x, cutInFront ? reach : 0, accuracy: 0.01, name)
            XCTAssertEqual(car.minimum.x - back, cutBehind ? reach : 0, accuracy: 0.01, name)
            // Closed where it ends in the gap, across its whole body.
            for (end, facing, cut) in [(front, Float(1), cutInFront), (back, Float(-1), cutBehind)] where cut {
                let cap = car.vertices.filter { abs($0.x - end) < 1e-3 && $0.nx * facing > 0.99 }
                XCTAssertGreaterThan((cap.map(\.y).max() ?? 0) - (cap.map(\.y).min() ?? 0), 2.6, "\(name): closed across its width")
                XCTAssertGreaterThan(cap.map(\.z).max() ?? 0, 3.2, "\(name): closed up to its roof")
            }
        }
        // The lamps: white at the head's nose, red at the tail's, none
        // between; the pantograph only on the last car.
        for key in ["fiveSectionLRT", "sevenSectionLRT"] {
            let head = try model("set-\(key)-head"), tail = try model("set-\(key)-tail")
            let front = head.vertices.filter(\.glows), back = tail.vertices.filter(\.glows)
            XCTAssertTrue(front.contains { $0.color == Map3DTrainStyle.headlamp }, "\(key): white at the head")
            XCTAssertFalse(front.contains { $0.color == Map3DPalette.lantern }, key)
            XCTAssertTrue(back.contains { $0.color == Map3DPalette.lantern }, "\(key): red at the tail")
            XCTAssertFalse(back.contains { $0.color == Map3DTrainStyle.headlamp }, key)
            XCTAssertGreaterThan(front.map(\.x).min() ?? 0, head.maximum.x - 0.1, "\(key): at the nose, clear of its face")
            XCTAssertLessThan(back.map(\.x).max() ?? 0, tail.minimum.x + 0.1, key)
            XCTAssertEqual(Set(front.map { $0.y > 0 }).count, 2, "\(key): a lamp each side")
            XCTAssertEqual(front.count, 2 * 36, "\(key): two lamps of twelve triangles")
            XCTAssertLessThan(head.maximum.z, 3.5, "\(key): no pantograph on the head")
            XCTAssertGreaterThan(tail.maximum.z, 4.3, "\(key): the pantograph on the last car")
        }
        XCTAssertFalse(try model("set-sevenSectionLRT-car").vertices.contains(where: \.glows), "no lamps between")
        XCTAssertFalse(pack.isTurned(forType: "C", carIndex: 1, count: 2))
        XCTAssertFalse(pack.isTurned(forType: "C", carIndex: 2, count: 3))
        // Fewer triangles than the green tram's cars, so drawn as far.
        XCTAssertEqual(try model("set-fiveSectionLRT-head").triangleCount, 2_628)
        XCTAssertEqual(try model("set-fiveSectionLRT-tail").triangleCount, 2_756)
        XCTAssertEqual(try model("set-sevenSectionLRT-head").triangleCount, 2_444)
        XCTAssertEqual(try model("set-sevenSectionLRT-car").triangleCount, 2_720)
        XCTAssertEqual(try model("set-sevenSectionLRT-tail").triangleCount, 2_572)
        XCTAssertEqual(Map3DTrainSet.reach(of: "C"), Map3DTrainSet.tramReach)
    }

    /// Decision 338, later: a cut leaves the rest of the model as it was,
    /// and closes every piece it cuts through.
    func testACutKeepsTheModelAndClosesIt() {
        var builder = StationKitBuilder()
        builder.box(0, 0, 0, 4, 2, 2, 0xFF0000FF)
        let box = Map3DModelPack.Model.flat(named: "box", from: builder.mesh)
        let cut = box.cut(from: -1, to: 1, reach: (0.5, 0))
        XCTAssertEqual(cut.minimum.x, -1.5, accuracy: 1e-5)
        XCTAssertEqual(cut.maximum.x, 1, accuracy: 1e-5)
        // Every edge is two triangles': the cut box is closed.
        var edges: [String: Int] = [:]
        for start in stride(from: 0, to: cut.vertices.count, by: 3) {
            for i in 0..<3 {
                let a = cut.vertices[start + i].position, b = cut.vertices[start + (i + 1) % 3].position
                func key(_ p: Map3DPoint) -> String { String(format: "%.4f,%.4f,%.4f", p.x, p.y, p.z) }
                edges[key(a) + "-" + key(b), default: 0] += 1
                edges[key(b) + "-" + key(a), default: 0] -= 1
            }
        }
        XCTAssertGreaterThan(cut.vertices.filter { abs($0.x + 1.5) < 1e-5 && $0.nx < -0.99 }.count, 0, "closed behind")
        XCTAssertGreaterThan(cut.vertices.filter { abs($0.x - 1) < 1e-5 && $0.nx > 0.99 }.count, 0, "closed before")
        XCTAssertEqual(box.cut(from: -5, to: 5, reach: (0, 0)).vertices.count, box.vertices.count, "nothing to cut")
        // Every normal faces out.
        for start in stride(from: 0, to: cut.vertices.count, by: 3) {
            let t = cut.vertices[start..<start + 3].map(\.position)
            let centre = (t[0] + t[1] + t[2]) * (1.0 / 3)
            let n = Map3DPoint(cut.vertices[start].nx, cut.vertices[start].ny, cut.vertices[start].nz)
            XCTAssertGreaterThan(n.dot(centre - Map3DPoint(-0.25, 0, 1)), 0)
            XCTAssertGreaterThan(n.dot((t[1] - t[0]).cross(t[2] - t[0])), 0, "wound as it faces")
        }
    }

    /// The 3D map asks each train of the world for its key.
    func testTheMapAsksForTheKey() throws {
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        let world = try newGameLine(through: [towns[0], towns[1]])
        let heights = Map3DTrains.Heights(world: world)
        XCTAssertFalse(world.trains.isEmpty)
        for train in world.trains where train.position != nil {
            XCTAssertEqual(heights.type(of: train.id), Map3DTrainSet.key(type: train.type, performance: train.performance))
        }
    }

    /// The models are the same every time they are made.
    func testTheSetsAreTheSameEveryTime() {
        for set in Map3DTrainSet.all {
            XCTAssertEqual(set.models().map(\.vertices), set.models().map(\.vertices), set.key)
        }
    }
}
