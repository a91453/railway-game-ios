@testable import GamePresentation

/// The trains whose recipes mark their own glass face by face (decision
/// 615, decision 450's later note and the trains after them), one train a
/// line in each list. `.gitattributes` merges this file with `merge=union`,
/// so two branches that each add a train keep both lines, as the trains'
/// and landmarks' registries do (decisions 782, 895): every line ends with
/// a comma, and nothing else goes between the brackets.
/// `Map3DTrainOwnGlassListTests` checks that no line came in twice.
///
/// A new train that marks its own glass adds a line to ``prefixes``; a
/// studio car checked face by face (`Map3DTrainOwnGlassTests`) adds one
/// to ``studioCars``; a car whose dark faces were never taken for glass
/// adds one to ``darkNeverGlass``.
enum Map3DTrainOwnGlassList {
    /// The name prefixes of the pack's recipes that may mark their own
    /// glass (`Map3DTrainMaterialTests`): a cabin or a studio train.
    static let prefixes: [String] = [
        "cablecar-cabin-", // Decision 615: a cable car cabin.
        "set-mtr", // Decision 450's later note: the studio's Hong Kong trains.
        "set-finlandIntercity", // Decision 864.
        "set-finlandNight", // Decision 900.
        "set-fukuoka", // Decision 893.
        "set-emu900-head", // Decision 904: the EMU900's cab.
        "set-emu900-tail", // Decision 904.
        "set-puyuma", // Decision 905.
        "set-taroko", // Decision 906.
        "temu1000-", // Decision 906.
        "set-EMU100", // Decision 930.
        "set-MONORAIL", // Decision 930.
        "set-MAGLEV", // Decision 930.
        "set-SKYRAIL", // Decision 930.
        "set-hkPeakTram", // Decision 930.
        "set-kumamotoTram", // Decision 1041 (continued).
        "set-nagasakiTram", // Decision 1116.
        "set-kagoshimaTram", // Decision 1116.
        "set-kyushuTamatebako", // Decision 1116.
        "set-kyushuYufuinNoMori", // Decision 1116.
        "set-kyushuAsoboy", // Decision 1116.
        "set-SUMMER-head", // Decision 930.
        "set-SUMMERFar-head", // Decision 930.
        "set-STEAM-car", // Decision 957: the steam train's wooden coaches.
        "set-STEAM-tail", // Decision 957.
        "set-STEAMFar-car", // Decision 957.
        "set-STEAMFar-tail", // Decision 957.
        "set-redCommuter", // Decision 956: the Keikyu New 1000, near and far.
        "set-keikyuNew1000", // Decision 986: the same cars at 18 m.
        "set-kyushuN700", // Decisions 977 and 2276: the Kyushu Shinkansen's N700 series, near and far.
        "set-n700s-", // Decision 979: the N700S.
        "set-n700st-", // N700ST-PAINT: the N700S in the N700ST's paint.
        "set-highSpeed", // Decision 2260: the 700T, near and far.
        "set-series700-", // Decision 989: the 700 series in its own paint.
        "set-kyushu800", // Decisions 978 and 2269: the Kyushu Shinkansen's 800 series, near and far.
        "set-n700sKamome", // Decision 998 (continued): the N700S Kamome; decision 1327, near and far.
        "set-kyushu885", // Decision 1028 (continued): the Relay Kamome's 885 series; decision 1327, near and far.
        "set-kyushu787", // Decision 1028 (continued): and its 787 series; decision 1323, near and far.
        "set-dieselExpress", // Decision 1099: the DR3100 and DR3150, near and far.
        "set-dieselRailcar", // Decision 1099: the 45DR1000, near and far.
        "set-emu900", // Decision 1106: the EMU900's middle cars, near and far.
        "set-emu800", // Decision 1106: the studio's EMU800, near and far.
        "set-kyushu815", // Decision 1152: the 815 series, near and far.
        "set-kyushuKiha185", // Decision 1152 (continued): the KiHa 185 series, near and far.
        "set-kyushuKiha200", // Decision 1164: the KiHa 200 series, near and far.
        "set-kyushuKiha220", // Decision 1164: the KiHa 220, near and far.
        "set-kyushu883", // Decision 1152: the 883 series, near and far.
        "set-jrWest223", // Decision 1274: the 223 series 2000, near and far.
        "set-hankyu2300", // Decision 1274: the Hankyu 2300 series, near and far.
        "set-osakaMetro30000", // Decision 1274: the Osaka Metro 30000 series, near and far.
        "set-jrWest225", // Decision 1291: the 225 series 100, near and far.
        "set-keihan8000", // Decision 1291: the Keihan 8000 series, near and far.
        "set-hanshin1000", // Decision 1291: the Hanshin 1000 series, near and far.
        "set-shinkansen500", // Decision 1291: the 500 series 7000, near and far.
        "set-jrWest271", // Decision 1291: the 271 series, near and far.
        "set-jrWest281", // Decision 1294: the 281 series, near and far.
        "set-jrWest323", // Decision 1294: the 323 series, near and far.
        "set-kintetsu80000", // Decision 1294: the Kintetsu 80000 series, near and far.
        "set-nankai50000", // Decision 1294: the Nankai 50000 series, near and far.
        "set-emu700", // Decision 1106: the studio's EMU700, near and far.
        "set-danhaiLRT", // Decision 1122: the studio's Danhai light rail, near and far.
        "set-ankengLRT", // Decision 1122: the studio's Ankeng light rail, near and far.
        "set-klrtCAF", // Decision 1132: the studio's Kaohsiung CAF Urbos 3, near and far.
        "set-klrtCitadis", // Decision 1132: and its Citadis 305, near and far.
        "set-wenhuVAL256", // Decision 1123: the studio's Wenhu line VAL256, near and far.
        "set-wenhu370", // Decision 1123: and its 370 (VAL256 APM), near and far.
        "set-taoyuanAirport", // Decision 1124: the studio's Airport MRT 1000 and 2000, near and far.
        "set-BLUE", // Decision 1130: the studio's Breezy Blue coaches, near and far.
        "set-R200CK", // Decision 1130: the studio's R200, near and far (the freight sets share its model).
        "set-pushPullE1000", // Decision 1131: the studio's E1000 and PPT1000, near and far.
        "set-pushPull-car", // Decision 1131: the studio's PPT1000 behind the E500s.
        "set-pushPullFar-car", // Decision 1131.
        "set-R100CK-head", // Decision 1131: the studio's R100, near and far.
        "set-R100CKFar-head", // Decision 1131.
        "set-E500CK", // Decision 1137: the studio's E500 and Chu-Kuang coaches, near and far.
        "set-STAR", // Decision 1137: the same E500 and coaches in the Formosa Star's pink.
        "set-MINGRI", // Decision 1137: and in the Ming-Ri's charcoal.
        "set-pushPull-head", // Decision 1137: the E500 at each end of the push-pull set.
        "set-pushPullFar-head", // Decision 1137.
        "set-E200CK-car", // Decision 1137: the Chu-Kuang coaches behind the E200, R100 and CT273.
        "set-E200CK-tail", // Decision 1137.
        "set-E200CKFar-car", // Decision 1137.
        "set-E200CKFar-tail", // Decision 1137.
        "set-R100CK-car", // Decision 1137.
        "set-R100CK-tail", // Decision 1137.
        "set-R100CKFar-car", // Decision 1137.
        "set-R100CKFar-tail", // Decision 1137.
        "set-SUMMER-car", // Decision 1137.
        "set-SUMMER-tail", // Decision 1137.
        "set-SUMMERFar-car", // Decision 1137.
        "set-SUMMERFar-tail", // Decision 1137.
        "set-emu3000", // Decision 1140: the studio's EMU3000, near and far.
        "set-greenTram", // Decision 1347: the studio's green tram, near and far.
        "green-tram-", // Decision 1347: its sections and whole tram for scene authors.
        "set-jrWest321", // Decision 1442: the 321 series, near and far.
        "set-jrWest207", // Decision 1442: the 207 series refurbished, near and far.
        "set-kintetsu5200",
        "set-kintetsu2610", // Decision 1588: the Kintetsu 2610 series, near and far.
        "set-kintetsu5820",
        "set-kintetsu8A",
        "set-osakaMetro400", // Decision 1440: the Osaka Metro 400 series, near and far.
        "set-osakaMetro66", // Decision 1440: the Osaka Metro 66 series, near and far.
        "set-hankyu1000", // Decision 1450: the Hankyu 1000 series, near and far.
        "set-kitaOsaka9000", // Decision 1455: the Kita-Osaka Kyuko 9000 series, near and far.
        "set-kyotoSubway20", // Decision 1453: the Kyoto Municipal Subway 20 series, near and far.
        "set-hanshin5700", // Decision 1457: the Hanshin 5700 series, near and far.
        "set-nankai8300", // Decision 1461: the Nankai 8300 series, near and far.
        "set-osakaMetro22", // Decision 1464: the Osaka Metro 22 series, near and far.
        "set-osakaMetro23", // Decision 1464: the Osaka Metro 23 series, near and far.
        "set-hankyu8000", // Decision 1465: the Hankyu 8000 series, near and far.
        "set-kintetsu9020", // Decision 1470: the Kintetsu 9020 series, near and far.
        "set-osakaMetro25", // Decision 1469: the Osaka Metro 25 series, near and far.
        "set-hankyu1300", // Decision 1468: the Hankyu 1300 series, near and far.
        "set-kitaOsaka8000", // Decision 1467: the Kita-Osaka Kyuko 8000 series POLESTAR, near and far.
        "set-hankyu9000", // Decision 1466: the Hankyu 9000 series, near and far.
        "set-osakaMetro30000A", // Decision 1474: the Osaka Metro 30000A series, near and far.
        "set-osakaMetro20", // Decision 1475: the Osaka Metro 20 series, near and far.
        "set-aonami1000", // Decision 1553: the Aonami 1000 series, near and far.
        "set-nagoya2000", // Decision 1552: the Meijo Line 2000 series.
        "set-nagoyaN1000", // Decision 1551: the Higashiyama Line, near and far.
        "set-nagoya5050", // Decision 1587: the Higashiyama Line 5050, near and far.
        "set-hanshin8000", // Decision 1473: the Hanshin 8000 series, near and far.
        "set-jrcentral313", // Decision 1567: the JR Central 313 series, near and far.
        "set-meitetsu2000", // Decision 1555: Mu-Sky, near and far.
        "set-meitetsu3500", // Decision 1600: the Meitetsu 3500 series, near and far.
        "set-meitetsu2200", // Decision 1602: the Meitetsu 2200 series, near and far.
        "set-jreastE233_0", // Decision 1696: the JR East E233-0, near and far.
        "set-jreastE233_1000", // Decision 1695: the JR East E233 series 1000, near and far.
        "set-jreastE235", // Decision 1691: the JR East E235 series 0, near and far.
        "set-jreastE233_3000", // Decision 1697: the JR East E233-3000, near and far.
        "set-tokyoMetro1000", // Decision 1710: the Tokyo Metro 1000 series, near and far.
        "set-tokyoMetro2000", // Decision 1718: the Tokyo Metro 2000 series, near and far.
        "set-keio5000", // Decision 1726: the Keio 5000 series, near and far.
        "set-keikyu2100", // Decision 1733: the Keikyu 2100 series, near and far.
        "set-odakyu5000", // Decision 1742: the Odakyu 5000 series, near and far.
        "set-tokyu2020", // Decision 1757: the Tokyu 2020 series, near and far.
        "set-jrcentral315", // Decision 1550: the JR Central 315 series, near and far.
        "set-kyushuKawasemiYamasemi", // Decision 1773: JR Kyushu Kawasemi Yamasemi, near and far.
        "set-kyushu783", // Decision 1793: JR Kyushu 783 series Hyper Saloon, near and far.
        "set-keihan3000", // Decision 1810: Keihan 3000 series (2nd-gen), near and far.
        "set-keihan13000", // Decision 1813: Keihan 13000 series (20-bandai), near and far.
        "set-nankai12000", // Decision 1817: Nankai 12000 series, near and far.
        "set-n700a", // Decision 1843: Shinkansen N700A, near and far.
        "set-kagoshimaTram9500", // Decision 1843: Kagoshima City Tram 9500 type, near and far.
        "set-kumamotoTram1200", // Decision 1843: Kumamoto City Tram 1200 / 1350 type, near and far.
        "set-nagasakiTram300", // Decision 1843: Nagasaki Electric Tramway 200 / 211 / 300 type, near and far.
        "set-kyushu305", // Decision 1843: JR Kyushu 305 series, near and far.
        "set-metroC381", // Decision 2245.
        "c381-", // Decision 2245.
        "set-alishanEvi", // Decision 2450: Evi, near and far.
    ]

    /// Every studio car checked face by face (`Map3DTrainOwnGlassTests`):
    /// each line gives a train's cars near (`far` false) and far (`far`
    /// true); a train drawn near only gives none far.
    static let studioCars: [@Sendable (_ far: Bool) -> [Map3DModelPack.Model?]] = [
        { far in Map3DMTRUrbanLine.Unit.allCases.map { Map3DMTRUrbanLine.model($0, far: far) } },
        { far in Map3DMTRTuenMaLine.Unit.allCases.map { Map3DMTRTuenMaLine.model($0, far: far) } },
        { far in Map3DMTRAirportLine.Unit.allCases.map { Map3DMTRAirportLine.model($0, far: far) } },
        { far in Map3DMTREastRailLine.Unit.allCases.map { Map3DMTREastRailLine.model($0, far: far) } },
        { far in Map3DMTRSouthIslandLine.Unit.allCases.map { Map3DMTRSouthIslandLine.model($0, far: far) } },
        { far in Map3DMTRDisneylandLine.Unit.allCases.map { Map3DMTRDisneylandLine.model($0, far: far) } },
        { far in [Map3DFinlandDoubleDeck.model(far: far)] }, // Decision 864: the Finnish double-deck coach.
        { far in [Map3DFinlandControlCar.model(far: far)] }, // Decision 900: the control car.
        { far in [Map3DFinlandSleeper.model(far: far)] }, // Decision 900: the sleeping car.
        { far in Map3DFukuokaAirportLine.Unit.allCases.map { Map3DFukuokaAirportLine.model($0, far: far) } }, // Decision 893.
        { far in Map3DFukuokaKaizukaLine.Unit.allCases.map { Map3DFukuokaKaizukaLine.model($0, far: far) } }, // Decision 893.
        { far in Map3DFukuokaNanakumaLine.Unit.allCases.map { Map3DFukuokaNanakumaLine.model($0, far: far) } }, // Decision 893.
        { far in Map3DSteamCoach.Unit.allCases.map { Map3DSteamCoach.model($0, far: far) } }, // Decision 957: the steam train's wooden coaches.
        { far in [Map3DRedCommuter.cab(far: far), Map3DRedCommuter.middle(far: far)] }, // Decision 956: the Keikyu New 1000.
        { far in Map3DKyushuN700.Unit.allCases.map { Map3DKyushuN700.model($0, far: far) } }, // Decision 2276.
        { far in far ? [] : Map3DN700S.Unit.allCases.map { Map3DN700S.model($0) } }, // Decision 979: near only.
        { far in far ? [] : Map3DN700S.Unit.allCases.map { Map3DN700ST.model($0) } }, // N700ST-PAINT: near only.
        { far in Map3DKyushu800.Unit.allCases.map { Map3DKyushu800.model($0, far: far) } }, // Decision 2269.
        { far in Map3DN700SKamome.Unit.allCases.map { Map3DN700SKamome.model($0, far: far) } }, // Decision 1327: near and far.
        { far in Map3DKyushu885.Unit.allCases.map { Map3DKyushu885.model($0, far: far) } }, // Decision 1327: near and far.
        { far in Map3DKyushu787.Unit.allCases.map { Map3DKyushu787.model($0, far: far) } }, // Decision 1323: the 787 series, near and far.
        { far in [Map3DKumamotoTram.model(far: far)] }, // Decision 1041 (continued): the Kumamoto tram.
        { far in Map3DTRADiesel.Unit.allCases.map { Map3DTRADiesel.model($0, far: far) } }, // Decision 1099: the DR3100 and 45DR1000.
        { far in Map3DNagasakiTram.Unit.allCases.map { Map3DNagasakiTram.model($0, far: far) } }, // Decision 1116: the Nagasaki trams.
        { far in Map3DKagoshimaTram.Unit.allCases.map { Map3DKagoshimaTram.model($0, far: far) } }, // Decision 1116: the Kagoshima trams.
        { far in Map3DKyushuTamatebako.Unit.allCases.map { Map3DKyushuTamatebako.model($0, far: far) } }, // Decision 1116.
        { far in Map3DKyushuYufuinNoMori.Unit.allCases.map { Map3DKyushuYufuinNoMori.model($0, far: far) } }, // Decision 1116.
        { far in Map3DKyushuAsoboy.Unit.allCases.map { Map3DKyushuAsoboy.model($0, far: far) } }, // Decision 1116.
        { far in [Map3DEMU800.Role.ed, .ema, .ep].map { Map3DEMU800.studioCar($0, far: far, named: Map3DEMU800.studioName($0, far: far)) } }, // Decision 1106: the EMU800.
        { far in [Map3DEMU700.Role.emc, .ep, .em].map { Map3DEMU700.studioCar($0, far: far, named: Map3DEMU700.studioName($0, far: far)) } }, // Decision 1106: the EMU700.
        { far in [Map3DDanhaiLRT.model(far: far), Map3DAnkengLRT.model(far: far)] }, // Decision 1122: the New Taipei light rails.
        { far in [Map3DKaohsiungCAF.model(far: far), Map3DKaohsiungCitadis.model(far: far)] }, // Decision 1132: the Kaohsiung light rails.
        { far in [Map3DWenhuVAL256.model(.a, far: far), Map3DWenhuVAL256.model(.b, far: far), Map3DWenhuAPM256.model(.a, far: far), Map3DWenhuAPM256.model(.b, far: far)] }, // Decision 1123: the Wenhu line.
        { far in Map3DTaoyuanAirport.Unit.allCases.map { Map3DTaoyuanAirport.model($0, far: far) } }, // Decision 1124: the Airport MRT.
        { far in Map3DBreezyBlueCoaches.Role.allCases.map { Map3DBreezyBlueCoaches.model($0, far: far) } }, // Decision 1130: the Breezy Blue coaches.
        { far in [Map3DR200.model(far: far)] }, // Decision 1130: the R200.
        { far in [Map3DE1000.model(far: far), Map3DPPPassenger.model(.ppt1000, far: far)] }, // Decision 1131: the E1000 and PPT1000.
        { far in Map3DR100.Livery.allCases.map { Map3DR100.model(livery: $0, far: far) } }, // Decision 1131: the R100.
        { far in [Map3DE500.model(far: far), Map3DChuKuangPassenger.model(far: far)] }, // Decision 1137: the E500 and the Chu-Kuang coach.
        { far in Map3DEMU3000.Unit.allCases.map { Map3DEMU3000.model($0, far: far) } }, // Decision 1140: the EMU3000.
        { far in Map3DKyushu815.Unit.allCases.map { Map3DKyushu815.model($0, far: far) } }, // Decision 1152: the 815 series.
        { far in Map3DKyushu883.Unit.allCases.map { Map3DKyushu883.model($0, far: far) } }, // Decision 1152: the 883 series.
        { far in Map3DJRWest223.Unit.allCases.map { Map3DJRWest223.model($0, far: far) } }, // Decision 1274: the 223 series 2000.
        { far in Map3DHankyu2300.Unit.allCases.map { Map3DHankyu2300.model($0, far: far) } }, // Decision 1274: the Hankyu 2300 series.
        { far in Map3DOsakaMetro30000.Unit.allCases.map { Map3DOsakaMetro30000.model($0, far: far) } }, // Decision 1274: the Osaka Metro 30000.
        { far in Map3DJRWest225.Unit.allCases.map { Map3DJRWest225.model($0, far: far) } }, // Decision 1291: the 225 series 100.
        { far in Map3DKeihan8000.Unit.allCases.map { Map3DKeihan8000.model($0, far: far) } }, // Decision 1291: the Keihan 8000 series.
        { far in Map3DHanshin1000.Unit.allCases.map { Map3DHanshin1000.model($0, far: far) } }, // Decision 1291: the Hanshin 1000 series.
        { far in Map3DShinkansen500.Unit.allCases.map { Map3DShinkansen500.model($0, far: far) } }, // Decision 1291: the 500 series 7000.
        { far in Map3DJRWest271.Unit.allCases.map { Map3DJRWest271.model($0, far: far) } }, // Decision 1291: the 271 series.
        { far in Map3DJRWest281.Unit.allCases.map { Map3DJRWest281.model($0, far: far) } }, // Decision 1294: the 281 series.
        { far in Map3DJRWest323.Unit.allCases.map { Map3DJRWest323.model($0, far: far) } }, // Decision 1294: the 323 series.
        { far in Map3DKintetsu80000.Unit.allCases.map { Map3DKintetsu80000.model($0, far: far) } }, // Decision 1294: the Kintetsu 80000.
        { far in Map3DNankai50000.Unit.allCases.map { Map3DNankai50000.model($0, far: far) } }, // Decision 1294: the Nankai 50000.
        { far in [Map3DKyushuKiha185.model(far: far)] }, // Decision 1152 (continued): the KiHa 185 series.
        { far in Map3DKyushuKiha200.Unit.allCases.map { Map3DKyushuKiha200.model($0, far: far) } }, // Decision 1164: the KiHa 200 and 220.
        { far in Map3DGreenTram.Section.allCases.map { Map3DGreenTram.model($0, far: far) } }, // Decision 1347: the green tram's sections.
        { far in Map3DKintetsu5200.Unit.allCases.map { Map3DKintetsu5200.model($0, far: far) } },
        { far in Map3DKintetsu2610.Unit.allCases.map { Map3DKintetsu2610.model($0, far: far) } }, // Decision 1588.
        { far in Map3DKintetsu5820.Unit.allCases.map { Map3DKintetsu5820.model($0, far: far) } },
        { far in Map3DKintetsu8A.Unit.allCases.map { Map3DKintetsu8A.model($0, far: far) } },
        { far in Map3DOsakaMetro400.Unit.allCases.map { Map3DOsakaMetro400.model($0, far: far) } }, // Decision 1440: the Osaka Metro 400.
        { far in Map3DOsakaMetro66.Unit.allCases.map { Map3DOsakaMetro66.model($0, far: far) } }, // Decision 1440: the Osaka Metro 66.
        { far in Map3DHankyu1000.Unit.allCases.map { Map3DHankyu1000.model($0, far: far) } }, // Decision 1450: the Hankyu 1000 series.
        { far in Map3DKitaOsaka9000.Unit.allCases.map { Map3DKitaOsaka9000.model($0, far: far) } }, // Decision 1455: the Kita-Osaka 9000 series.
        { far in Map3DKyotoSubway20.Unit.allCases.map { Map3DKyotoSubway20.model($0, far: far) } }, // Decision 1453: the Kyoto Subway 20 series.
        { far in Map3DHanshin5700.Unit.allCases.map { Map3DHanshin5700.model($0, far: far) } }, // Decision 1457: the Hanshin 5700 series.
        { far in Map3DNankai8300.Unit.allCases.map { Map3DNankai8300.model($0, far: far) } }, // Decision 1461: the Nankai 8300 series.
        { far in Map3DOsakaMetro22.Unit.allCases.map { Map3DOsakaMetro22.model($0, far: far) } }, // Decision 1464: the Osaka Metro 22 series.
        { far in Map3DOsakaMetro23.Unit.allCases.map { Map3DOsakaMetro23.model($0, far: far) } }, // Decision 1464: the Osaka Metro 23 series.
        { far in Map3DHankyu8000.Unit.allCases.map { Map3DHankyu8000.model($0, far: far) } }, // Decision 1465: the Hankyu 8000 series.
        { far in Map3DKintetsu9020.Unit.allCases.map { Map3DKintetsu9020.model($0, far: far) } }, // Decision 1470: the Kintetsu 9020 series.
        { far in Map3DOsakaMetro25.Unit.allCases.map { Map3DOsakaMetro25.model($0, far: far) } }, // Decision 1469: the Osaka Metro 25 series.
        { far in Map3DHankyu1300.Unit.allCases.map { Map3DHankyu1300.model($0, far: far) } }, // Decision 1468: the Hankyu 1300 series.
        { far in Map3DKitaOsaka8000.Unit.allCases.map { Map3DKitaOsaka8000.model($0, far: far) } }, // Decision 1467: the Kita-Osaka Kyuko 8000 series.
        { far in Map3DHankyu9000.Unit.allCases.map { Map3DHankyu9000.model($0, far: far) } }, // Decision 1466: the Hankyu 9000 series.
        { far in Map3DOsakaMetro30000A.Unit.allCases.map { Map3DOsakaMetro30000A.model($0, far: far) } }, // Decision 1474: the Osaka Metro 30000A series.
        { far in Map3DOsakaMetro20.Unit.allCases.map { Map3DOsakaMetro20.model($0, far: far) } }, // Decision 1475: the Osaka Metro 20 series.
        { far in Map3DAonami1000.Unit.allCases.map { Map3DAonami1000.model($0, far: far) } }, // Decision 1553.
        { far in Map3DNagoya2000.Unit.allCases.map { Map3DNagoya2000.model($0, far: far) } }, // Decision 1552.
        { far in Map3DNagoyaN1000.Unit.allCases.map { Map3DNagoyaN1000.model($0, far: far) } }, // Decision 1551.
        { far in Map3DNagoya5050.Unit.allCases.map { Map3DNagoya5050.model($0, far: far) } }, // Decision 1587.
        { far in Map3DHanshin8000.Unit.allCases.map { Map3DHanshin8000.model($0, far: far) } }, // Decision 1473: the Hanshin 8000 series.
        { far in Map3DJRCentral313.Unit.allCases.map { Map3DJRCentral313.model($0, far: far) } }, // Decision 1567: the JR Central 313 series.
        { far in Map3DMeitetsu2000.Unit.allCases.map { Map3DMeitetsu2000.model($0, far: far) } }, // Decision 1555: Mu-Sky.
        { far in Map3DMeitetsu3500.Unit.allCases.map { Map3DMeitetsu3500.model($0, far: far) } }, // Decision 1600: the Meitetsu 3500 series.
        { far in Map3DMeitetsu2200.Unit.allCases.map { Map3DMeitetsu2200.model($0, far: far) } }, // Decision 1602.
        { far in Map3DJREastE2330.Unit.allCases.map { Map3DJREastE2330.model($0, far: far) } }, // Decision 1696.
        { far in Map3DJREastE2331000.Unit.allCases.map { Map3DJREastE2331000.model($0, far: far) } }, // Decision 1695.
        { far in Map3DJREastE235.Unit.allCases.map { Map3DJREastE235.model($0, far: far) } }, // Decision 1691.
        { far in Map3DJREastE2333000.Unit.allCases.map { Map3DJREastE2333000.model($0, far: far) } }, // Decision 1697.
        { far in Map3DTokyoMetro1000.Unit.allCases.map { Map3DTokyoMetro1000.model($0, far: far) } }, // Decision 1710.
        { far in Map3DTokyoMetro2000.Unit.allCases.map { Map3DTokyoMetro2000.model($0, far: far) } }, // Decision 1718.
        { far in Map3DKeio5000.Unit.allCases.map { Map3DKeio5000.model($0, far: far) } }, // Decision 1726.
        { far in Map3DKeikyu2100.Unit.allCases.map { Map3DKeikyu2100.model($0, far: far) } }, // Decision 1733.
        { far in Map3DOdakyu5000.Unit.allCases.map { Map3DOdakyu5000.model($0, far: far) } }, // Decision 1742.
        { far in Map3DTokyu2020.Unit.allCases.map { Map3DTokyu2020.model($0, far: far) } }, // Decision 1757.
        { far in Map3DJRCentral315.Unit.allCases.map { Map3DJRCentral315.model($0, far: far) } }, // Decision 1550: the JR Central 315 series.
        { far in Map3DKyushuKawasemiYamasemi.Unit.allCases.map { Map3DKyushuKawasemiYamasemi.model($0, far: far) } }, // Decision 1773.
        { far in Map3DKyushu783.Unit.allCases.map { Map3DKyushu783.model($0, far: far) } }, // Decision 1793.
        { far in Map3DKeihan3000.Unit.allCases.map { Map3DKeihan3000.model($0, far: far) } }, // Decision 1810.
        { far in Map3DKeihan13000.Unit.allCases.map { Map3DKeihan13000.model($0, far: far) } }, // Decision 1813.
        { far in Map3DNankai12000.Unit.allCases.map { Map3DNankai12000.model($0, far: far) } }, // Decision 1817.
        { far in Map3DN700A.Unit.allCases.map { Map3DN700A.model($0, far: far) } }, // Decision 1843.
        { far in [Map3DKagoshimaTram9500.model(far: far)] }, // Decision 1843.
        { far in [Map3DKumamotoTram1200.model(far: far)] }, // Decision 1843.
        { far in [Map3DNagasakiTram300.model(far: far)] }, // Decision 1843.
        { far in Map3DKyushu305.Unit.allCases.map { Map3DKyushu305.model($0, far: far) } }, // Decision 1843.
        { far in Map3DC381.Unit.allCases.map { Map3DC381.model($0, far: far) } }, // Decision 2245.
        { far in [Map3DAlishanEvi.model(.middle, far: far), Map3DAlishanEvi.model(.tail, far: far)] }, // Decision 2450: the locomotive has no window lit.
    ]

    /// Decision 1550: use exact names here because the 315's mid-panto
    /// shares the mid prefix but has extra dark faces picked up by colour.
    static let darkNeverGlassExact: Set<String> = [
        "jrcentral-315-cab", "jrcentral-315-cab-far",
        "jrcentral-315-mid", "jrcentral-315-mid-far",
        "c381-dm", "c381-t", "c381-m", "c381-rear", // Decision 2245.
        "c381-dm-far", "c381-t-far", "c381-m-far", "c381-rear-far", // Decision 2245.
    ]

    /// The studio cars whose dark faces were never taken for glass, so
    /// that marking their own glass lights no fewer panes than guessing by
    /// colour (`Map3DTrainOwnGlassTests.testOnlyTheWindowsLightAtNight`),
    /// by name prefix. The Tuen Ma line's are navy; the Keikyu New 1000's
    /// (decision 956) dark is its underframe's and gangways'; so is the
    /// Kyushu Shinkansen's N700's (decision 977), the N700S's (decision
    /// 979) and the 800's (decision 978: its cab mask and car ends too);
    /// the 885's and the 787's (decision 1028, continued) are their masks,
    /// lamp housings, bogies and floors; the Kumamoto tram's (decision
    /// 1041, continued) its cab windows' frames, wiper and wheels; the
    /// 45DR1000's far car's (decision 1099) its frames, grilles and bogies;
    /// the Kagoshima trams' far cars' and the Yufuin no Mori's (decision
    /// 1116) their frames, masks, gangways and bogies; the Wenhu line's
    /// VAL256's (decision 1123) its frames, masks and rubber tyres; the
    /// Breezy Blue rotating-seat car's (decision 1130) its underframe and
    /// bogies, its windows' frames steel; the PPT1000's (decision 1131)
    /// its underframe, bogies and gangways.
    static let darkNeverGlass: [String] = [
        "evi-", // Decision 2450: Evi's blacks and greys are no shade of glass, its cab glass at the lamps' end.
        "mtr-tuen-ma",
        "keikyu-new1000",
        "kyushu-n700",
        "n700s-",
        "n700st-",
        "kyushu-800",
        "kyushu-885",
        "kyushu-787",
        "kumamoto-tram",
        "tra-45dr1000-far",
        "kagoshima-tram-1000-far",
        "kagoshima-tram-7500-far",
        "kagoshima-tram-7000-far",
        "kyushu-yufuin-",
        "trtc-wenhu-val256-",
        "tra-breezy-blue-coach-rotating-seat",
        "pp-ppt1000",
        "emu3000-", // Decision 1140: the EMU3000's dark is its black face, frames and hardware.
        "kyushu-815-", // Decision 1152: the 815's dark is its mask, gangways, bogies and floor.
        "kyushu-kiha185-", // Decision 1152 (continued): the KiHa 185's dark is its roof, window frames, bogies and floor.
        "kyushu-kiha200-", // Decision 1164: the KiHa 200's dark is its window frames, brow, gangway, bogies and floor.
        "kyushu-kiha220-", // Decision 1164: the KiHa 220's dark is its window frames, gangways, bogies and floor.
        "kyushu-883-", // Decision 1152: the 883's dark is its frames, brow, bogies and floor.
        "jr-west-223-2000-", // Decision 1274: the 223's dark is its mask, door seams, window frames, floor, bogies and gangways.
        "hankyu-2300-", // Decision 1274: the 2300's dark is its recesses, door seams, lamp boxes, floor, wheels and gangways.
        "osaka-metro-30000-", // Decision 1274: the 30000's dark is its window reveals, door seams, lamp boxes, floor and bogies.
        "jr-west-225-100-", // Decision 1291: the 225's dark is its frames, lamp housings, door seams, floor, bogies and gangways.
        "keihan-8000-", // Decision 1291: the 8000's dark is its mask, window frames, door seams, gangways, floor and bogies.
        "hanshin-1000-", // Decision 1291: the 1000's dark is its mask, headlamp pod, couplers, gangways, floor and reveals.
        "shinkansen-500-", // Decision 1291: the 500's dark is its canopy frame, wheels, floor, gangway covers and reveals.
        "jr-west-271-", // Decision 1291: the 271's dark is its lower nose, lamp wells, door seams, gangways, wheels and floor.
        "jr-west-281-", // Decision 1294: the 281's dark is its mask, lamp wells, door frames, bogies, floor and gangways.
        "jr-west-323-", // Decision 1294: the 323's dark is its waist line, lamp housings, door seams, coupler recess, floor and gangways.
        "kintetsu-80000-", // Decision 1294: the 80000's dark is its mask, window band, frames, gangways, coupler recess and wheels.
        "nankai-50000-", // Decision 1294: the 50000's dark is its ribs, louvres, lamp rims, door frames, crew door windows and floor.
        "kintetsu-5820-",
        "kintetsu-8a-",
        "hankyu-1000-", // Decision 1450: the 1000's dark is its recesses, back walls, equipment, wheels and gangways.
        "hankyu-8000-cab-far", // Decision 1465: far Hankyu 8000 cars omit the window-height charcoal strips kept on near cars.
        "hankyu-8000-mid-far",
        "hankyu-8000-mid-panto-far",
        "hankyu-8000-cab-nopanto-far",
        "hankyu-1300-", // Decision 1468: Hankyu 1300 uses silver window frames and keeps its dark charcoal hardware off side windows, so colour matching lights no extra dark glass.
        "osaka-metro-20-", // Decision 1475: Osaka Metro 20 keeps its dark charcoal hardware off side windows, so colour matching lights no extra dark glass.
        "aonami-1000-", // Decision 1553: no charcoal at saloon window height is mistaken for glass in either mesh pair.
        "nagoya-2000-", // Decision 1552: colour matching adds no dark faces on either car at either distance.
        "tokyometro-1000-", // Decision 1710: no dark or charcoal face is guessed as glass on either car at either distance.
        "tokyometro-2000-", // Decision 1718: no dark or charcoal face is guessed as glass on either car at either distance.
        "keio-5000-", // Decision 1726: no dark or charcoal face is guessed as glass on any car at either distance.
        "keikyu-2100-", // Decision 1733: no dark or charcoal face is guessed as glass on any car at either distance.
        "odakyu-5000-", // Decision 1742: no dark or charcoal face is guessed as glass on any car at either distance.
        "tokyu-2020-", // Decision 1757: no dark or charcoal face is guessed as glass on any car at either distance.
        "kyushu-kawasemi-", // Decision 1773: no dark or charcoal face is guessed as glass at either distance.
        "kyushu-yamasemi-", // Decision 1773: no dark or charcoal face is guessed as glass at either distance.
        "jrkyushu-783-", // Decision 1793: no dark or charcoal face is guessed as glass on any car at either distance.
        "keihan-3000-", // Decision 1810: no dark or charcoal face is guessed as glass on any car at either distance.
        "keihan-13000-", // Decision 1813: no dark or charcoal face is guessed as glass on any car at either distance.
        "nankai-12000-", // Decision 1817: no dark or charcoal face is guessed as glass on any car at either distance.
        "n700a-", // Decision 1843: no dark or charcoal face is guessed as glass on any car at either distance.
        "kagoshima-9500", // Decision 1843: no dark or charcoal face is guessed as glass at either distance.
        "kumamoto-1200", // Decision 1843: no dark or charcoal face is guessed as glass at either distance.
        "nagasaki-300", // Decision 1843: no dark or charcoal face is guessed as glass at either distance.
        "jrkyushu-305-", // Decision 1843: no dark or charcoal face is guessed as glass on any car at either distance.
    ]
}
