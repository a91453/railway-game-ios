import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1162: the map's ground is not drawn over a landmark's floor.
/// Bungo-Mori's roundhouse's yard stands level on the highest drawn ground
/// under it (its stalls, pit and tracks were up to 0.8 m under it;
/// Changhua's is `Map3DChanghuaRoundhouseTests`'); and a landmark added from
/// now on (a model brought into the game) whose ground rises half a metre
/// or more over its floor turns this red until it is fixed or written
/// into ``sunkByDesign`` with its reason.
final class Map3DLandmarkGroundTests: XCTestCase {
    /// How far the ground may rise over a floor before it counts as drawn
    /// over it (the placement audit's half metre).
    static let sunk: Float = 0.5
    /// The steps the ground is read at (1 m) against those the rules read
    /// it at (2 m).
    static let between: Float = 0.05

    /// The landmarks (no station) whose drawn ground rises half a metre or
    /// more over their floor, as measured on 2026-12-04 with the
    /// roundhouses fixed: a bridge, whose ends stand in the banks; a
    /// building set into its hillside (decision 913's `sink`), its floor
    /// on the ground at its middle; a landmark on a base as tall as it
    /// may be (LANDMARK-PLINTH-B2, ``Map3DPlacementAuditLandmarksTests/stillSunk``).
    /// Taipei's seven that stood on the lowest ground at their corners
    /// left it with decision 1162's later note (LANDMARK-GROUND), each on
    /// its yard; the Grand Hotel stays, set into Yuanshan's slope. A
    /// landmark leaves this list when it is fixed; none joins it without
    /// its reason.
    static let sunkByDesign: Set<String> = Set([
        // Bridges: their ends stand in the banks.
        "yamaguchi-kanmon-bridge-shimonoseki", "yamaguchi-kanmon-bridge-moji", "jp-bridges-tenmon", "rovaniemi-candle-bridge",
        "yamaguchi-kintai-bridge", "tw-bitan-bridge", "nagasaki-meganebashi", "jp-bridges-tsujun", "tw-guandu-bridge",
        "tw-pengwan-bridge", "jp-dazaifu-taiko-bridge", "miyazaki-takachiho-bridge-east", "miyazaki-takachiho-bridge-west",
        "nagasaki-dejima-omotemon", "kansai-kyoto-togetsukyo",
        // Decision 2162: Ounaskosken silta stands on the river as surveyed,
        // its four ends' ramps down in the banks 9 to 15 m over that.
        "fi-landmark-ounaskosken-silta",
        // Set into their hillside (`sink`), the floor on the ground at the middle.
        "hk-ocean-park-theatre", "nagasaki-oura-church", "nagasaki-inasa-observatory", "yamaguchi-akama-shrine", "hk-peak-tower",
        "nagasaki-glover-house", "oita-usa-jingu",
        "nagasaki-peace-fountain", "yamaguchi-rurikoji-pagoda", "nagasaki-peace-statue", "miyazaki-aoshima-shrine",
        "hk-ocean-park-arctic-blast", "hk-park-paths-trees-west", "hk-park-paths-trees-east", "hk-park-castle-grounds",
        "tw-dragon-tiger-pagodas",
        // Decision 2282, Sun Moon Lake's Wenwu Temple, up 24 m of its
        // hillside: its foot is held at 796.45 m, 25.55 m under where this
        // measure takes its floor to be, and the ground over its courts is
        // cut away by its `terraces`, which this measure does not read. As
        // the map draws it the ground is over none of its paving
        // (`Map3DWenwuTempleTests`).
        "tw-wenwu-temple",
        // Decision 2317: the Ruisan coal washery over the Keelung River's
        // gorge (`sink` 13.75 m, its yard on the ground at the middle), its
        // foot under the river's bed; the ground over its yard and the gorge
        // is cut away by its `terraces`, which this measure does not read
        // (`Map3DDecision2317LandmarksTests`).
        "tw-landmark-houtong-ruisan-coal-plant",
        // Decision 2399: this measure takes the ground at the middle for
        // Taitung Railway Art Village's floor (`sink` 4 m), 441 m across; at
        // its north-west end the ground is up to 1.76 m over that, cut away
        // over its lawns by its `terraces`, which this measure does not read
        // (`Map3DDecision2399LandmarksTests`).
        "tw-landmark-taitung-railway-art-village",
        // Decision 2296: this measure takes the ground at the middle for
        // their floor. The National Taiwan Museum of Fine Arts (`sink`
        // 2.5 m) stands on ground up to 2.03 m over that, cut away along its
        // paving by its `terraces`, which this measure does not read; the
        // Intercontinental Baseball Stadium (`sink` 3.5 m) on ground up to
        // 1.49 m over it, under a plaza and a field 2.45 m up. As the map
        // draws them the ground is over none of their paving
        // (`Map3DTaichungMuseumStadiumHuashanTests`).
        "tw-landmark-ntmofa", "tw-landmark-taichung-intercontinental-baseball",
        // Decision 2390: the same measure of four of Taichung's: the
        // airport's terminal (`sink` 3.6 m) on ground up to 1.00 m over that
        // at its middle, its lowest floor still 0.48 m over what is drawn;
        // the twin shopping centres (`sink` 2 m) up to 1.00 m, the ground
        // inside their walls and 4 m under every floor; the Lin family's
        // mansion (`sink` 4.58 m) up to 1.33 m, cut away along its courts by
        // its `terraces`; the Gaomei Wetlands (`sink` 2 m) up to 0.93 m
        // where the bank rises, under its walks and against the foot of its
        // seawall (`Map3DDecision2390LandmarksTests`).
        "tw-landmark-taichung-airport-rmq", "tw-landmark-taichung-east-twin-mall", "tw-landmark-wufeng-lin-mansion",
        "tw-landmark-gaomei-wetlands",
        // Decision 2395: the Lin Family Garden (`sink` 3 m), measured here
        // before its ground is laid: the map lays it level at 7.5 m, 1.11 m
        // under its yards; the Pingtung Academy (`sink` 0.7 m) on ground up
        // to 0.53 m over that at its middle, 0.08 m under its yards as it is
        // drawn; and the Taoyuan Martyrs' Shrine (`sink` 13.28 m) on its
        // hillside, cut away along its courts and stairs by its `terraces`
        // (`Map3DDecision2395LandmarksTests`).
        "tw-landmark-lin-family-garden", "tw-landmark-pingtung-academy", "tw-landmark-taoyuan-martyrs-shrine",
        // Decision 2396: the same measure of four more: the Blue House in Wan
        // Chai (on 3 m of footings) on ground up to 1.65 m over that at its
        // middle, where the hill begins behind it, inside its walls; Hong
        // Kong's Heritage Museum (3 m) up to 0.83 m, 2.6 m under every floor;
        // Miyazaki Shrine (`sink` 3 m) up to 1.00 m, 0.25 m under its paving;
        // Kasuga Taisha up to 5.46 m, where its courts climb the hill, cut
        // away along them by its `terraces`
        // (`Map3DDecision2396LandmarksTests`).
        "hk-landmark-blue-house-wanchai", "hk-landmark-hk-heritage-museum", "jp-landmark-miyazaki-jingu", "jp-landmark-kasuga-taisha",
        // Decision 2300: measured here before its ground is laid: the map
        // lays the park under Nagai's stadium (`sink` 2.5 m) level at 9 m,
        // and none of it is over its floors
        // (`Map3DDecision2300LandmarksTests`).
        "jp-landmark-nagai-stadium",
        // Decision 2394, four on slopes (`sink` 3 m, Ginkaku-ji's 7 m),
        // measured here before their ground is laid at its surveyed corners
        // and against the ground at their middle, not their floor
        // (`baseHeight`): the railway museum at Mojiko and Heian Shrine, one
        // level each on ground that climbs 2 to 3 m; Ginkaku-ji before the
        // mountain is off its garden; and the aqueduct at Nanzen-ji, whose
        // eastern end is in the hill as the real one's is. As the map draws
        // it the ground is over none of their paving or floors
        // (`Map3DDecision2394LandmarksTests`).
        "jp-landmark-kyushu-railway-history-museum", "jp-landmark-heian-shrine", "jp-landmark-ginkakuji", "jp-landmark-nanzenji-aqueduct",
        // Decision 2211, the Fo Guang Shan Buddha Memorial Center (`sink`
        // 2 m), measured here before its ground is laid: the map lays one
        // level under all ten, the plaza's 60.5 m, and none of it is over
        // their paving (`Map3DFoGuangShanTests`).
        "fgs-big-buddha", "fgs-main-hall", "fgs-pagoda-1", "fgs-pagoda-2", "fgs-pagoda-3", "fgs-pagoda-4", "fgs-pagoda-5",
        "fgs-pagoda-6", "fgs-pagoda-7", "fgs-pagoda-8",
        // The Grand Hotel (decision 1162's later note): its entrance on the
        // ground, its back in Yuanshan's slope, which falls 13.1 m under it.
        "grandHotel",
        // Decision 1274, Kansai's three on their slopes (`sink`), measured
        // 2026-12-09: Osaka Castle's keep, whose stone base (17 m) takes
        // the 2.9 m its terrace rises to the south-east, the keep itself
        // 8 m clear of it; Kiyomizu-dera (decision 2069), measured here on
        // the ground before its corners are the surveyed ones and the ravine
        // under its stage is cut (`Map3DKyotoKiyomizuDeraTests` looks at the
        // ground it stands on); Fushimi Inari
        // (decision 2076, `sink` 15.26 m), 412 m up its hill: this measure
        // reads the ground before the surveyed one is laid and the courts
        // are cut, and takes the ground at the middle for the floor of halls
        // that stand 29 m apart in height. As the map draws it the ground is
        // over none of its paving (`Map3DFushimiInariTests`).
        "kansai-osaka-castle-keep", "kansai-kiyomizu-dera", "kansai-fushimi-inari",
        // Decision 1444, Abeno Harukas (`sink` 3 m): the GSI DEM falls
        // 2.62 m across its 18,800 m² plan; its floor on the ground at its
        // middle, the map's ground rises 1.13 m over it at its highest
        // edge, where its walls and podium run on 3 m into the ground.
        "kansai-abeno-harukas",
        // Decision 1290, Hong Kong International Airport's terminals, all on
        // one floor 7.2 m up (`baseHeight`, so no seam between two steps):
        // in the game the airfield's levels (decision 1056) lay the ground
        // under them at 6.9 to 7.6 m (`Map3DHKAirportTests`); read here
        // without those levels, the surface model is up to 8 m. The east
        // hall's east front stands against the departures forecourt (the
        // surface model up to 15.6 m), as the real one does.
        "hk-airport-t1-east-hall", "hk-airport-t1-south-wing", "hk-airport-t1-spine", "hk-airport-north-satellite",
        "hk-airport-t1-nw-wing", "hk-airport-t1-sw-wing",
        // Decision 1925, the National Palace Museum (`sink` 4 m): built into
        // Waishuangxi's hillside, which on the map's ground rises 14.9 m
        // from its east corner to its back. Its foot is in the ground all
        // round, the hill behind it 1.8 m under its eaves.
        "tw-landmark-national-palace-museum",
        // Decision 1935, Zhinan Temple's Lingxiao Hall (`sink` 14.5 m): on a
        // hillside that falls up to 22 m under it. Its court stands 5 m
        // over the ground at the middle, clear of the hill before the hall;
        // the hall's back is in the hill, as the real one's is.
        "tpe-temple-zhinan",
        // Decision 1935, Chung Tai Chan Monastery (`sink` 3.42 m, leaning
        // with its ground): the ground at its northern wing is 2.2 m over
        // the ground at its middle, which this test takes for its floor;
        // the floor there is higher too, and none of its paving is under it
        // (`Map3DChungTaiChanMonasteryTests`).
        "tw-landmark-chung-tai-chan-monastery",
        // Decision 1934, the Shihsanhang Museum (`sink` 0.8 m): this
        // measure takes the ground at its middle for its floor, and the map
        // rises 0.63 m over that at the foot of its roof steps, south. Its
        // floor is 0.2 m higher, so 0.43 m of the lowest step is covered
        // (`Map3DHsinchuEastGateTests`). No `plinth`: that would fill the
        // plaza its walls open round.
        "tw-landmark-shihsanhang-museum",
        // Decision 1940, the Lanyang Museum (`sink` 8.49 m) and Eluanbi
        // Lighthouse (`sink` 4.33 m), both leaning with their ground: this
        // measure takes the ground at their middle for their floor, and
        // the museum's western end and the fort's north-eastern corner
        // stand higher than that, their floors with them. The ground is
        // not over their doors (`Map3DLanyangMuseumTests`).
        "tw-landmark-lanyang-museum", "tw-landmark-eluanbi-lighthouse",
        // Decision 1943, Huiji Temple (`sink` 5 m) on Zhishanyan's slope and
        // the British consul's residence at Takow (2.5 m) on its hill: the
        // map rises 1.8 m and 2.4 m at their backs over the ground at their
        // middle, which this measure takes for their floor. The temple's
        // courts and the residence's main floor are clear of it
        // (`Map3DEternalGoldenCastleTests`).
        "tpe-temple-huiji", "tw-landmark-british-consulate-takow",
        // Decision 1965, Rovaniemi's five (`sink` 1.05 to 15.7 m): this
        // measure takes the ground at their middle for their floor. Arktikum,
        // the Aalto Center and Korundi lean with their ground, their floors
        // with them; Pilke's lower lobby is under its street, whose entrance
        // is on the ground; the ski jumps climb their hill from the judges'
        // tower, the ground 13 m higher at the large hill's. As the map draws
        // it, the ground is over none of their entrances or floors but that
        // lobby's (`Map3DRovaniemiLandmarksTests`).
        "rovaniemi-glass-gallery", "fi-landmark-rovaniemi-aalto-center", "fi-landmark-rovaniemi-pilke",
        "fi-landmark-rovaniemi-korundi", "fi-landmark-rovaniemi-ounasvaara-ski-jump",
        // Decision 2147, the Santa Claus village (`sink` 4 m, at its surveyed
        // 163.26 m): this measure reads the ground before its corners are put
        // at their surveyed heights. As the map draws it the ground is over
        // none of its line, windows or doors
        // (`Map3DRovaniemiArcticVillageTests`).
        "rovaniemi-arctic-village",
        // Decision 1963, Hanshin Koshien Stadium (`sink` 0.65 m): this
        // measure reads the ground before it is levelled, which rises
        // 0.69 m from its middle to its northern stands, and takes the
        // ground at its middle for its floor. Its field is 0.4 m higher
        // and, on the ground the map draws, clear of it everywhere
        // (`Map3DHanshinKoshienStadiumTests`).
        "jp-landmark-hanshin-koshien-stadium",
        // Decision 2116, the rugby stadium of Hanazono (`sink` 2.6 m): this
        // measure reads the ground before it is levelled, which rises 1.8 m
        // from its middle to its north-eastern corner, the bank its east
        // stand is built on. As the map draws it the ground is 0.2 m over
        // the middle's at most and under all of its paving and turf
        // (`Map3DHanazonoRugbyStadiumTests`).
        "jp-landmark-hanazono-rugby-stadium",
        // Decision 2053, Minatogawa Shrine in Kobe (`sink` 3.50 m, its bases
        // 4 m deep): the map climbs from its middle to its northern end, and
        // this measure takes the ground at its middle for its floor. Its
        // main hall stands on a floor of its own as much higher, and the
        // ground is over none of its paving or steps
        // (`Map3DMinatogawaShrineTests`).
        "jp-landmark-minatogawa-shrine",
        // Decision 2160, Nakatsu Castle in Oita (`sink` 4.84 m, to stand by
        // its moats' water): this measure takes the ground at its middle for
        // its floor and reads the ground before it is levelled and before
        // the moats and the pond are cut out of it, which rises 0.94 m over
        // that at the park's edge. As the map draws it the ground is over
        // none of its paving, lawns or water (`Map3DNakatsuCastleTests`).
        "jp-landmark-nakatsu-castle",
        // Decision 1975, Kyocera Dome Osaka (`sink` 1.8 m): this measure
        // reads the ground before it is levelled, 1.6 m higher under its
        // southern edge than at its middle, which it takes for its floor.
        // As the map draws it the ground is 0.6 m over that at most, on the
        // dome's plain foot wall (`Map3DKyoceraDomeOsakaTests`).
        "jp-landmark-kyocera-dome-osaka",
        // Decision 2022, the Phoenix Hall of Byodoin (`sink` 1.3 m) on its
        // island: this measure reads the ground before it is levelled,
        // which rises 1.76 m from its middle towards the hill to the
        // south-west. As the map draws it the ground is level, 0.44 m or
        // more under the island's white sand
        // (`Map3DByodoinPhoenixHallTests`).
        "jp-landmark-byodoin-phoenix-hall",
        // Decision 2025, Todaiji's Great Buddha Hall (`sink` 1.69 m), level
        // on ground that climbs 3 m across it. Where that lies over its
        // terrace, its steps and its approach the map cuts it away
        // (`terraces`), which this measure does not read
        // (`Map3DTodaijiDaibutsudenTests`).
        "jp-landmark-todaiji-daibutsuden",
        // Decision 2019, the Umekoji roundhouse (`sink` 2.65 m): this measure
        // reads the ground before it is levelled, which rises 1.45 m from its
        // middle to the shed's north-eastern end. As the map draws it the
        // ground is 0.37 m over the middle's at most, under the yard and the
        // shed's sills (`Map3DUmekojiRoundhouseTests`).
        "jp-landmark-umekoji-roundhouse",
        // Decision 1987, Sofukuji and Suwa Shrine in Nagasaki: nine terraces
        // and a 230 m approach up two hillsides. Where the ground lies over
        // their paving the map cuts it away (`terraces`), which this measure
        // does not read (`Map3DNagasakiTemplesTests`).
        "jp-landmark-sofukuji-nagasaki", "jp-landmark-chinzei-suwa-shrine",
        // Decision 2517, Taichung's convention center (`sink` 2.2 m): this
        // measure reads the ground before it is laid level at 112 m, up to
        // 1.16 m over that at its middle. And the old distillery (3.93 m),
        // 266 m along a gentle slope up to 1.0 m over the ground at its
        // middle, which this measure takes for its floors. As the map draws
        // it the ground is 0.24 m and 0.09 m or more under all of theirs
        // (`Map3DDecision2517LandmarksTests`).
        "tw-landmark-taichung-convention-center", "tw-landmark-taichung-distillery",
        // Decision 2524, Keelung Tower (`sink` 1.64 m), at the foot of a
        // cliff: this measure reads the ground before it is laid level at
        // 8 m, where the hill's side is 8.3 m over that at its middle. As
        // the map draws it the ground is under its lowest pane and all of
        // its floors (`Map3DDecision2524LandmarksTests`).
        "tw-landmark-keelung-tower",
        // Decision 2539, the Shilin Residence (`sink` 1.91 m), at the foot of
        // a hill: this measure reads the ground before it is laid level at
        // 18.8 m. As the map draws it the ground is under all of its floors
        // (`Map3DDecision2539LandmarksTests`).
        "tw-landmark-shilin-residence",
        // Decision 2061, Tofukuji in Kyoto (`sink` 13.81 m) on both sides of
        // a ravine: this measure reads the ground before the surveyed one
        // is laid and the ravine and courts are cut, and takes the ground at
        // the middle for the floor of halls that stand 6 m apart in height.
        // As the map draws it the ground is over none of their steps
        // (`Map3DTofukujiTests`).
        "jp-landmark-tofukuji",
        // Decision 2112, the red brick distillery at Shimamoto (`sink`
        // 5.60 m), 194 m up a levelled site between two hillsides: this
        // measure reads the ground before the surveyed one is laid, a slope
        // that rises up to 12.77 m over the model's floor. As the map
        // draws it the ground is over none of its lawns, paving or windows
        // (`Map3DYamazakiDistilleryTests`).
        "jp-landmark-yamazaki-distillery",
        // Decision 2088, Iwashimizu Hachimangu (`sink` 12.29 m), 300 m along
        // the top of Mount Otoko: this measure reads the ground before the
        // surveyed one is laid and the courts are cut, and takes the ground
        // at the middle, on the approach, for the floor of halls that stand
        // 7 m over it. As the map draws it the ground is over none of its
        // paving (`Map3DIwashimizuHachimanguTests`).
        "jp-landmark-iwashimizu-hachimangu",
        // Decision 2155, Horyuji's western precinct (`sink` 1.69 m): this
        // measure reads the ground before the surveyed one is laid and cut
        // level, which rises 9 m from one corner of the court to the other.
        // As the map draws it the ground is over none of its gravel, floors
        // and steps (`Map3DHoryujiSaiinTests`).
        "jp-landmark-horyuji-saiin",
        // Decision 2233, Saidaiji's precinct (`sink` 3.68 m, a box 245 by
        // 156 m): this measure reads the ground before the surveyed one is
        // laid, which rises 2 m from its middle to its north-western corner,
        // and takes the ground at its middle for its floor. Its western
        // courts are higher too, and as the map draws it the ground is 0.2 m
        // or more under all of its courts, paths and steps
        // (`Map3DSaidaijiNaraTests`).
        "jp-landmark-saidaiji-nara",
        // Decision 1974, Fort San Domingo (`sink` 1.55 m) on its hillside
        // over Tamsui: this measure reads the ground before it is levelled,
        // which rises 1.64 m from its middle to its north-eastern corner,
        // and takes the ground at its middle for its floor. The fort's floor
        // is 2.45 m higher than that and its yard's 0.45 m; on the ground the
        // map draws both are clear of it (`Map3DTaoyuanMainLibraryTests`).
        "tw-fort-san-domingo",
        // Decision 2031, Wakayama Castle's keep (`sink` 11 m) on
        // Torafusuyama: this measure reads the ground before it is levelled, a ridge
        // 0.77 m higher under one of its walls than at its middle, and takes
        // the ground at its middle for its floor. As the map draws it the hilltop
        // is level and all the paving is clear of it
        // (`Map3DWakayamaCastleTests`).
        "jp-landmark-wakayama-castle",
        // Decision 2118, Kumamoto Castle's keeps (`sink` 6.10 m), Uto turret
        // (6.33 m) and long wall (5.50 m): the map slopes 2.8, 0.6 and 2.2 m
        // up from their middles, and this measure takes the ground at their
        // middle for their floor. What the ground covers there is the stone
        // walls' feet: the keeps' entrance steps and gate, the turret's doors
        // and the long wall's plaster are clear of it everywhere
        // (`Map3DKumamotoCastleTests`).
        "kumamoto-castle-keep", "kumamoto-castle-uto-yagura", "kumamoto-nagabei",
        // Decision 2086, the big wheel on its hill by Hirakata-koen (`sink`
        // 4.4 m): its level square is cut into the hill to the south, where
        // the ground is 4.8 m over it, and stands out of it to the north
        // (`Map3DHirakataParkFerrisWheelTests`).
        "jp-landmark-hirakata-park-ferris-wheel",
        // Decision 1961, the National Taiwan Museum (`sink` 1 m): read here
        // before the ground is levelled, it rises 0.7 m to its east wing,
        // whose stone base is 2 m tall; as drawn, 0.5 m. Kaohsiung's
        // National Stadium (`sink` 1.25 m): the heights file has its own
        // stands in it, up to 5 m over its middle, which levelling takes out
        // (decision 737): as drawn the ground is under all of its pitch
        // (`Map3DKaohsiungNationalStadiumTests`).
        "tw-landmark-national-taiwan-museum", "tw-landmark-kaohsiung-national-stadium",
        // Decision 2133, the Hong Kong Railway Museum (`sink` 7.75 m under a
        // terrace at one height over the sea, `baseHeight`): this measure
        // reads the ground before its corners are fixed at the surveyed
        // heights (`Map3DHKRailwayMuseum.ground`), up to 1.65 m over that
        // terrace. The ground the map draws is over none of it, before and
        // after the line beside it is bought (`Map3DHKRailwayMuseumTests`).
        "hk-landmark-railway-museum",
        // Decision 2073, Ikuta Shrine in Kobe (`sink` 5.2 m, how deep its
        // bases go): the map climbs 2.4 m from its middle to the north end
        // of its wood, and this measure takes the ground at its middle for
        // its floor. What stands there has its floor as much higher, and the
        // ground is over none of its paving or steps (`Map3DIkutaShrineTests`).
        "jp-landmark-ikuta-shrine",
        // Decision 2004, the former Taichung Prefectural Hall (`sink` 1.24 m,
        // leaning with its ground): the ground is 0.9 m higher at the north
        // wing's end than at its middle, which this measure takes for its
        // floor; the floor there is higher too, and the ground the map draws
        // is over none of its court (`Map3DTaichungPrefecturalHallTests`).
        "tw-landmark-taichung-prefectural-hall",
        // Decision 2041, Sumiyoshi Taisha (`sink` 6.75 m, its bases 8 m deep):
        // the map rises 1.8 m from its middle to its eastern end, and this
        // measure takes the ground at its middle for its floor. Its court is
        // 1.25 m higher and clear of the ground everywhere; where its
        // approach goes down to the pond the map cuts the ground away
        // (`Map3DSumiyoshiTaishaTests`).
        "jp-landmark-sumiyoshi-taisha",
        // Decision 2059, the Heijo Palace's Former Audience Hall and south
        // gate (`sink` 5.63 m): this measure takes the ground at the middle
        // of the two for their floor, and the hall stands 116 m north of it,
        // where the ground is up to 2.4 m higher, its floor with it. As the map
        // draws it the ground is over no step of either
        // (`Map3DHeijoDaigokudenTests`).
        "jp-landmark-heijo-daigokuden",
        // Decision 2122, Izumi Shrine in Suizenji Jojuen (`sink` 2.34 m):
        // this measure reads the ground before its court is levelled at the
        // surveyed 9.62 m, 0.63 m up from the water's cell at its middle to
        // the north. As the map draws it the ground is over none of its
        // paving, and cut away over its steps (`Map3DSuizenjiGardenTests`).
        "suizenji-shrine",
        // Decision 2158, the Meganebashi of Isahaya Park (`sink` 3.84 m), a
        // bridge in its pond: this measure reads the ground before its
        // corners are the surveyed ones and the pond is cut. As the map
        // draws it the ground is over none of its steps, water or banks
        // (`Map3DIsahayaMeganebashiTests`).
        "jp-landmark-isahaya-meganebashi",
        // Decision 2077, Kyoto's racecourse (`sink` 5.25 m, a box 368 by
        // 278 m): this measure reads the ground before it is levelled, up to
        // 0.77 m higher than at its middle, which it takes for its floor. On
        // the ground the map draws, cut away in its sunken parade ring
        // (`terraces`), none is over a step or a floor of it
        // (`Map3DKyotoRacecourseTests`).
        "jp-landmark-kyoto-racecourse",
        // Decision 2132, Kemijärvi's church and bell tower (`sink` 4.35 m,
        // leaning with their ground): this measure reads the ground before it
        // is levelled, which rises 1.06 m from their middle to the church's
        // western end, and takes the ground at the middle for their floor. The
        // church's is higher too, and as the map draws it the ground is over
        // none of their path, steps or doors (`Map3DKemijarviChurchTests`).
        "fi-landmark-kemijarvi-church",
        // Decision 2247, three on their hills: Chi Lin Nunnery (`sink`
        // 5.92 m), Oka Castle's ruins (22.81 m) and the Coastal Defence
        // Museum (34.87 m): this measure reads the ground before its corners
        // are the surveyed ones and the valley under the museum's bridge is
        // cut, and takes the ground at the middle for the floor of courts
        // and baileys metres apart in height. As the map draws it the ground
        // is over none of their floors (`Map3DDecision2247LandmarksTests`).
        "hk-chi-lin-nunnery", "jp-landmark-oka-castle-ruins", "hk-landmark-coastal-defence-museum",
        // Decision 2243, Wong Tai Sin Temple (`sink` 5.14 m), 23 terraces up
        // a hillside: this measure takes the ground at its middle for the
        // floor of all of them, 7.5 m apart in height. Where the ground lies
        // over their paving the map cuts it away (`terraces`), which this
        // measure does not read (`Map3DWongTaiSinTests`).
        "hk-wong-tai-sin",
        // Decision 2253, The Center (`sink` 4.3 m): this measure takes the
        // ground at its middle for the floor of all of it, and its podium
        // stands on a street that climbs from one end to the other, its
        // stone foot as much taller. The Bank of China Tower (`sink` 6.28 m):
        // this measure reads the ground before its corners are fixed at the
        // real climb (`Map3DHKBankOfChinaTower.ground`), and the ground over
        // its two water courts is cut away (`terraces`). As the map draws it
        // the ground is over no deck, court or stair of either
        // (`Map3DHKCentralTowersTests`). Two IFC (`sink` 2.25 m): this measure
        // reads the ground 0.504 m over its middle's, before it is levelled;
        // as drawn it is at most 0.48 m over its 0, under its doorstep's top.
        "hk-landmark-the-center", "hk-landmark-bank-of-china-tower", "hk-landmark-two-ifc",
        // Decision 2262, the Tian Tan Buddha (`sink` 24.18 m), Po Lin
        // Monastery (3.25 m) and its stone arch (3.09 m) down one hillside:
        // this measure reads the ground before its corners are the terrain
        // file's, and takes the ground at each one's middle for the floor of
        // all of it: of the 268 steps that climb 29 m to the Buddha, and of
        // the monastery's courts and its upper terrace 5.3 m over them. Set
        // into the hill on purpose are the stairs' retaining walls, the feet
        // of the refectory, of the two northern guest houses and of the
        // south-eastern wall, and the arc of stone posts. Where the ground
        // lies over their paving the map cuts it away (`terraces`), which
        // this measure does not read (`Map3DTianTanBuddhaTests`).
        "hk-tiantan-buddha", "hk-po-lin-hall", "hk-po-lin-paifang",
        // Decision 2270, Che Kung Temple, its courts at the heights they
        // were measured at at the foot of a hill (`baseHeight` 15 m, `sink`
        // 14.80 m): this measure stands it on the ground at its middle and
        // reads the hill behind it before it is cut away. As the map draws
        // it (`terraces`) the ground is over none of its paving, before and
        // after the Tuen Ma Line is bought (`Map3DCheKungTempleTests`).
        "hk-che-kung-temple",
        // Decision 2280, Huis Ten Bosch's tower and houses (`sink` 3 m) on
        // the raised terrace of the resort: this measure takes the ground at
        // their middle for their floor, which is the terrace's top, 2.15 m
        // over that. The ground is nowhere over it
        // (`Map3DFerryTerminalsAndHuisTenBoschTests`).
        "jp-landmark-huis-ten-bosch",
        // Decision 2299, Nina Tower (`sink` 2 m) and Tsang Tai Uk (`sink`
        // 16.35 m): this measure takes the ground at their middle for their
        // floor, when the tower's lies 1.18 m over it, and reads the hill
        // behind the village before it is cut away. As the map draws them
        // (`terraces`) the ground is over none of their paving, before and
        // after the lines beside them are bought
        // (`Map3DHongKongTowerVillagesPortTests`).
        "hk-landmark-nina-tower", "hk-landmark-tsang-tai-uk",
        // Decision 2321, Tamsui's Lover's Bridge (`sink` 3 m) and Suita's
        // brewery (`sink` 6 m): this measure reads the bridge's northern
        // quay before it is levelled with the water, and the slope the
        // brewery's halls stand across, 4.8 m from end to end. As the map
        // draws them the ground is 0.29 m or more under the bridge's paving
        // and stairs, and 2.6 m or more under every pane of the brewery, which
        // has no yard of its own (`Map3DDecision2321LandmarksTests`).
        "tw-landmark-tamsui-lovers-bridge", "jp-landmark-suita-brewery",
        // Decision 2328, the Kyoto Railway Museum's hall (`sink` 3.6 m) and
        // Tsuno Shrine (`baseHeight`): the street at the hall's edge is 0.6 m
        // over the floor at its middle, inside its walls and under every
        // pane; the shrine's middle is taken for the floor of courts metres
        // apart in height, before the hill is cut away. As the map draws
        // them the ground is over none of the shrine's paving, before and
        // after the lines beside them are bought
        // (`Map3DDecision2328LandmarksTests`).
        "jp-landmark-kyoto-railway-museum-main-hall", "jp-landmark-tsuno-shrine",
        // Decision 2332, Fung Ying Seen Koon (`baseHeight`): eighteen courts
        // up 29 m of its hillside, one of whose heights is taken for the
        // floor of them all, before the hill is cut away. As the map draws
        // it the ground is over none of its paving, before and after the
        // East Rail Line is bought (`Map3DDecision2332LandmarksTests`).
        "hk-landmark-fung-ying-seen-koon",
        // Decision 2340: the 921 Earthquake Museum (`sink` 10 m) and Ruisui's
        // Tropic of Cancer marker (2.2 m) on their slopes: the ground over
        // the museum's lawns and halls and over the marker's lowest step is
        // cut away by their `terraces`, which this measure does not read. As
        // the map lays it the ground is over none of their floors
        // (`Map3DDecision2340LandmarksTests`).
        "tw-landmark-921-earthquake-museum", "tw-landmark-ruisui-tropic-of-cancer-marker",
        // Decision 2366: Taichung's City Hall, 256 m long, and City Council
        // (`sink` 1.6 m each) on a gentle slope, which this measure reads in
        // whole metres. As the map draws it, levelled, the ground is under
        // every floor of theirs wherever the game begins
        // (`Map3DDecision2366LandmarksTests`).
        "tw-landmark-taichung-city-hall", "tw-landmark-taichung-city-council",
        // Decision 2420: the Flagstaff House, whose terrace in Hong Kong Park
        // is surveyed ground (`Map3DHKFlagstaffHouse.ground`), which this
        // measure does not set: it reads the map's own 64 m slope there, up
        // to 32.7 m over the sea. As the map draws it the ground is 0.35 m
        // under its lowest floor, before and after the lines by it are laid
        // (`Map3DDecision2420LandmarksTests`).
        "hk-landmark-flagstaff-house",
        // Decision 2414: Hong Kong's Western Market (`sink` 1.8 m): this
        // measure reads the ground before it is levelled, 6 m higher at one
        // end of the block than at the other. As the map draws it, level,
        // the ground is over none of it, the Island Line laid or not
        // (`Map3DDecision2414LandmarksTests`).
        "hk-landmark-western-market",
        // Decision 2473: this measure takes the ground at the middle for their
        // floor. The National Museum of Taiwan Literature (`sink` 1.95 m)
        // stands on a street sloping a metre; as the map draws it the ground
        // is 0.1 m or more under its forecourt wherever the game begins. The
        // Main Building of the University of Hong Kong is built up a
        // hillside, its two southern courts cut out of it by its `terraces`,
        // which this measure does not read; as the map draws it the ground is
        // over the lowest steps of its northern stairs only
        // (`Map3DDecision2473LandmarksTests`).
        "tw-landmark-national-museum-taiwan-literature", "hk-landmark-hku-main-building",
        // Decision 2477: this measure takes the ground at the middle for their
        // floor. Taichung's library, museumbrary and shopping centre stand
        // on sites sloping one to three metres; the sugar company's office
        // is by a lake whose shore is levelled only as the map draws it. As
        // the map draws it the ground is over no paving of theirs, but for
        // the lowest steps of the library's flights
        // (`Map3DDecision2477LandmarksTests`).
        "tw-landmark-taichung-nlpi", "tw-landmark-taichung-imperial-sugar-factory", "tw-landmark-taichung-green-museumbrary",
        "tw-landmark-taichung-intercontinental-mall",
        // Decision 2492: this measure takes the ground at the middle for their
        // floor. The farm museum of Rovaniemi stands on a river bank, each of
        // its houses on the ground under it; St Andrew's Church on a hillside
        // half a metre higher at its east end; Taichung's shopping centre on a
        // site sloping a metre. As the map draws it the ground is over none of
        // their floors, but for the museum's doorsteps and the ledge at the
        // foot of the shopping centre (`Map3DDecision2492LandmarksTests`).
        "fi-landmark-rovaniemi-heritage-museum", "hk-landmark-st-andrews-church", "tw-landmark-taichung-fuxing-mall",
        // Decision 2498: this measure takes the ground at the middle for its
        // floor. Lordi Square's site slopes 0.6 m, its paving with it; as the
        // map draws it the paving is 0.19 m or more over the ground and the
        // grass everywhere (`Map3DDecision2498SquareTests`).
        "fi-landmark-lordi-square",
        // Decision 2497: this measure takes the ground at the middle for their
        // floor. The Former Kowloon British School and the Kowloon Mosque
        // stand on the slope of Kowloon Park, their footings and steps down
        // it, and Mei Ho House against a hillside, the court behind it cut
        // out by its `terraces`, which this measure does not read. As the map
        // draws it the ground is over the lowest steps of the first two only
        // (`Map3DDecision2497LandmarksTests`).
        "hk-landmark-former-kowloon-british-school", "hk-landmark-kowloon-mosque", "hk-landmark-mei-ho-house",
        // Decision 2519: Murray House, the Museum of Medical Sciences and the
        // Yamen of the Kowloon Walled City, each on surveyed ground (their
        // `ground`), which this measure does not set: it reads the map's own
        // slopes there. As the map draws it the ground is over none of their
        // floors, the real lines laid or not
        // (`Map3DDecision2519LandmarksTests`).
        "hk-landmark-murray-house", "hk-landmark-medical-museum", "hk-landmark-kowloon-walled-city-yamen",
        // Decision 2528: the Lo Pan Temple on surveyed ground too, a level
        // terrace on a hillside (`Map3DDecision2528LandmarksTests`).
        "hk-landmark-lo-pan-temple",
        // Decision 2533: the Former French Mission Building, whose terrace
        // stands in the slope of Battery Path, and The Helena May, King Yin
        // Lei and St Mary's Church on surveyed ground, which this measure does
        // not set. As the map draws it the ground is over none of their floors,
        // the real lines laid or not (`Map3DDecision2533LandmarksTests`).
        "hk-landmark-former-french-mission", "hk-landmark-helena-may", "hk-landmark-king-yin-lei", "hk-landmark-st-marys-church",
        // Decision 2536: this measure takes the ground at the middle for its
        // floor. Nankunshen's middle is its open forecourt, its gateway and
        // its last hall 130 m either way, among ponds. As the map draws it
        // the ground is over none of its paving
        // (`Map3DDecision2536LandmarksTests`).
        "tw-landmark-nankunshen-daitian-temple",
        // Decision 2545: the Old Wan Chai Post Office and Haw Par Mansion, on
        // ground levelled as surveyed, which this measure does not set; the
        // Former North Kowloon Magistracy, cut into its hillside by its
        // `terraces`, which this measure does not read; and the Museum of
        // History (`sink` 2 m) and the Old Yau Ma Tei Police Station (`sink`
        // 0.77 m), whose ground falls 1.4 m and 0.16 m across them, this
        // measure taking the ground at the middle for their floor. As the map
        // draws them the ground is over none of their floors
        // (`Map3DDecision2545LandmarksTests`).
        "hk-landmark-old-wanchai-post-office", "hk-landmark-haw-par-mansion", "hk-landmark-museum-of-history",
        "hk-landmark-north-kowloon-magistracy", "hk-landmark-old-yau-ma-tei-police-station",
        // Decision 2550: Tung Lin Kok Yuen, whose rear stands up Shan Kwong
        // Road and whose porch is 7 m lower; Lin Fa Kung, cut into its hillside
        // by its terraces; and St Teresa's, whose ground rises 2 m from its
        // porch to its apse. With the ground as the scene draws it only their
        // outermost steps and ledges are under it
        // (`Map3DDecision2550LandmarksTests`).
        "hk-landmark-tung-lin-kok-yuen", "hk-landmark-lin-fa-kung", "hk-landmark-st-teresas-church",
        // Decision 2561: Kinkaku-ji, Ryoan-ji and Tenryu-ji, each at the foot
        // of its hill on surveyed ground (their `ground`), which this measure
        // does not set: it reads the map's own slopes there, up to 2.33, 0.63
        // and 3.00 m over their `baseHeight`. As the map draws it the ground is
        // over none of their floors, shores and gravel
        // (`Map3DDecision2561LandmarksTests`). Daigo-ji and Shimogamo Shrine of
        // the same decision are not under it even so.
        "jp-landmark-kinkakuji", "jp-landmark-ryoanji", "jp-landmark-tenryuji",
        // Decision 2571: the Tang Chung Ling Ancestral Hall, whose courts step
        // up with its ground; Kau Yan Church and King's College, cut into the
        // hill of Sai Ying Pun by their terraces, the college's ground 11 m
        // higher at Bonham Road than at its rear; Maryknoll Convent School on
        // its grass banks; and the Tin Hau Temple, whose rear hall stands into
        // the hill behind it. As the map draws it the ground is over none of
        // their floors, only over their outermost steps and the foot of those
        // banks (`Map3DDecision2571LandmarksTests`).
        "hk-landmark-tang-chung-ling-ancestral-hall", "hk-landmark-kau-yan-church", "hk-landmark-maryknoll-convent-school",
        "hk-landmark-kings-college", "hk-landmark-tin-hau-temple-causeway-bay",
        // Decision 2579: its base stands 7 m down in the hillside, its
        // forecourt cut out of it (`Map3DDecision2579LandmarksTests` holds its ground).
        "hk-landmark-university-hall",
        // Decision 2578: the Hau Wong Temple, whose side stairs come down into
        // the slope of Junction Road, and Béthanie, on a stone base down the
        // hillside of Pok Fu Lam. As the map draws it the ground is over none of
        // their floors, only over the lowest steps of the temple's stairs
        // (`Map3DDecision2578LandmarksTests`).
        "hk-landmark-hau-wong-temple-kowloon-city", "hk-landmark-bethanie",
        // Decision 2589: Tai Fu Tai Mansion and the Datun District Office, whose
        // buried bases go 0.4 m and 2 m under their lowest floors. As the map
        // draws it the ground is over none of their floors
        // (`Map3DDecision2589LandmarksTests`).
        "hk-landmark-tai-fu-tai-mansion", "tw-landmark-taichung-datun-district-office",
    ]).union(Map3DPlacementAuditLandmarksTests.stillSunk)

    /// The registered landmarks (no station) and how far the drawn ground
    /// under their foot rises over their floor: their foot, or for one
    /// set into a hillside its `sink` over that.
    /// A grove (decision 1165) is not stood on its foot but laid on the
    /// ground (``testTheGrovesLieOnTheGround``).
    static func registeredOver() throws -> [(id: String, over: Float)] {
        try Map3DPlacementAuditLandmarksTests.standings.get().filter { !$0.landmark.drapes }
            .map { ($0.landmark.id, $0.sunk - max($0.landmark.sink, 0)) }
    }

    /// Taipei's landmarks (decision 370): how far the drawn ground under
    /// their foot rises over it.
    static func taipeiOver() throws -> [(id: String, over: Float)] {
        try Map3DTaipeiLandmark.allCases.map { landmark in
            var (builder, _) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude,
                                                                            longitude: landmark.longitude, half: 400)
            let footing = builder.taipeiFooting(landmark, centre: .zero)
            let mesh = landmark.model(full: true).placed(origin: .zero, ground: footing.ground, rotation: landmark.rotation)
            let foot = try XCTUnwrap(mesh.vertices.map(\.y).min(), "\(landmark)")
            let high = mesh.vertices.filter { $0.y <= foot + 0.5 }.map { builder.drawnGround(x: $0.x, z: $0.z) }.max() ?? foot
            return ("\(landmark)", high - foot)
        }
    }

    /// Hong Kong's landmarks made before the registry (decision 791): how
    /// far the drawn ground under their foot rises over it, standing as
    /// ``Map3DScene/Builder/addHongKongLandmarks(frame:snapshot:)`` puts
    /// them (decision 798's later note, 2026-12-05: the Convention
    /// Centre's fix was the first of them brought in after decision 1162).
    static func hongKongOver() throws -> [(id: String, over: Float)] {
        try Map3DHongKongLandmark.allCases.map { landmark in
            var (builder, _) = try Map3DPlacementAuditLandmarksTests.scene(map: "hongkong", latitude: landmark.latitude,
                                                                            longitude: landmark.longitude, half: 400)
            let model = landmark.model(full: true)
            let body = LandmarkMesh.corners(Map3DHongKongLandmark.body(of: model), origin: .zero, rotation: 0)
            let footing = builder.landmarkFooting(of: model, body: body, centre: .zero, baseHeight: landmark.baseHeight, sink: 0,
                                                  deck: nil, registration: nil)
            let mesh = model.placed(origin: .zero, ground: footing.ground, rotation: 0)
            let foot = try XCTUnwrap(mesh.vertices.map(\.y).min(), "\(landmark)")
            let high = mesh.vertices.filter { $0.y <= foot + 0.5 }.map { builder.drawnGround(x: $0.x, z: $0.z) }.max() ?? foot
            return (landmark.rawValue, high - foot)
        }
    }

    /// Bungo-Mori: on the highest ground under its foot (1 m apart), its
    /// grass yard capped under its stalls, pit and tracks and reaching
    /// under the lowest.
    func testBungoMoriRoundhouseIsNotUnderTheGround() throws {
        let landmark = try XCTUnwrap(Map3DLandmarkRegistry.registration("jp-bungo-mori-roundhouse"))
        let standing = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.standings.get().first { $0.landmark.id == landmark.id })
        XCTAssertEqual(landmark.sink, 0)
        XCTAssertEqual(landmark.plinth, Map3DPalette.cover(.grass))
        XCTAssertTrue(standing.based)
        XCTAssertLessThan(standing.sunk, Self.between, "the ground over its floor")
        XCTAssertGreaterThan(standing.shown, 0.5, "the measure: its ground falls across it")
        XCTAssertGreaterThanOrEqual(standing.tucked, LandmarkMesh.plinthTuck - Self.between)
        // Its floor, the pit's and the tracks over its foot, where the
        // yard's cap is: none in its plane.
        let heights: [Float] = landmark.model(full: true).vertices.map(\.z)
        let floors = heights.filter { (z: Float) -> Bool in z > 0.001 && z < 0.3 }
        XCTAssertGreaterThanOrEqual(floors.min() ?? 1, 0.049, "the lowest floor over the yard's cap")
    }

    /// Decision 798's later note: Hong Kong's landmarks made before the
    /// registry stand on the highest ground under their foot, on a base
    /// down to the lowest, where the map's ground rose over their surveyed
    /// foot (the Convention Centre's by 2.0 m, Cheung Kong Center's by
    /// 5.9 m); none is under it now.
    func testHongKongLandmarksAreNotUnderTheGround() throws {
        let measured = try Self.hongKongOver()
        XCTAssertEqual(measured.count, Map3DHongKongLandmark.allCases.count)
        // Under the half metre a base is added from (LandmarkMesh.plinthLeast).
        for (id, over) in measured { XCTAssertLessThan(over, Self.sunk, id) }
        XCTAssertLessThan(try XCTUnwrap(measured.first { $0.id == Map3DHongKongLandmark.conventionCentre.rawValue }).over, Self.between)
    }

    /// Decision 1162's later note (LANDMARK-GROUND): the six left of Taipei's
    /// seven (Cijin's ferry terminal is registered since decision 2280) the
    /// ground was drawn over by 0.65 m to 2 m stand on the highest ground
    /// under their foot, each on a base that reaches under the lowest and
    /// is capped under its foot.
    func testTaipeiLandmarksStandOnTheirYards() throws {
        let fixed: [Map3DTaipeiLandmark] = [.kaohsiungMainStation, .kaohsiungMusicCenter, .taipei101, .chiangKaiShekMemorialHall,
                                            .taipeiMainStation, .ximenRedHouse]
        let over = try Self.taipeiOver()
        for landmark in fixed {
            XCTAssertLessThan(try XCTUnwrap(over.first { $0.id == "\(landmark)" }).over, Self.between, "\(landmark): the ground over its foot")
            var (builder, _) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude,
                                                                            longitude: landmark.longitude, half: 400)
            let footing = builder.taipeiFooting(landmark, centre: .zero)
            XCTAssertFalse(footing.bases.isEmpty, "\(landmark)")
            let model = landmark.model(full: true)
            let foot = try XCTUnwrap(model.footOutline()).z
            for base in footing.bases {
                XCTAssertEqual(base.colour, landmark.yard)
                XCTAssertLessThan(base.top, foot, "\(landmark): its cap under its foot")
                // Down to the lowest ground under it and into it.
                let r = landmark.rotation * .pi / 180, c = cos(r), s = sin(r)
                let low = try XCTUnwrap(LandmarkMesh.plinthSamples(base.ring, step: 1).map { p in
                    builder.drawnGround(x: p.x * c - p.y * s, z: -(p.x * s + p.y * c))
                }.min())
                XCTAssertLessThanOrEqual(footing.ground + base.bottom, low - LandmarkMesh.plinthTuck + Self.between, "\(landmark)")
                // And no tower: what shows of it.
                XCTAssertLessThanOrEqual(footing.ground + base.top - low, 2.1, "\(landmark)")
            }
        }
    }

    /// Kaohsiung Main Station's bases are under its two towers, not one
    /// under both: the canopy's plazas between them (decision 2003) are not
    /// under a slab.
    func testKaohsiungMainStationsBasesAreUnderItsParts() throws {
        let landmark = Map3DTaipeiLandmark.kaohsiungMainStation
        XCTAssertTrue(landmark.yardByPart)
        let parts = try XCTUnwrap(landmark.model(full: true).footConnectedParts())
        XCTAssertEqual(parts.rings.count, 2, "the offices and the hotel")
        var (builder, _) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude,
                                                                        longitude: landmark.longitude, half: 400)
        let footing = builder.taipeiFooting(landmark, centre: .zero)
        XCTAssertFalse(footing.bases.isEmpty)
        XCTAssertLessThanOrEqual(footing.bases.count, parts.rings.count)
        for base in footing.bases {
            let width = (base.ring.map(\.x).max() ?? 0) - (base.ring.map(\.x).min() ?? 0)
            let depth = (base.ring.map(\.y).max() ?? 0) - (base.ring.map(\.y).min() ?? 0)
            XCTAssertLessThan(max(width, depth), 110, "a tower's base, not the precinct's")
        }
        // The added faces are few beside the model's.
        var based = landmark.model(full: true)
        let before = based.indices.count
        for base in footing.bases { based.addPlinth(base.ring, top: base.top, bottom: base.bottom, colour: base.colour) }
        XCTAssertLessThan((based.indices.count - before) / 3, 1_500)
        print("LANDMARK-GROUND Kaohsiung Main Station: \(parts.rings.count) parts, \(footing.bases.count) bases, \((based.indices.count - before) / 3) triangles")
    }

    /// The Grand Hotel is set into Yuanshan's slope (decision 913's way):
    /// its entrance on the ground, the terrace wall under its downhill
    /// side no taller than a base may be, its back in the hill but its
    /// floors over the podium out of it at its middle.
    func testGrandHotelIsSetIntoItsHillside() throws {
        let landmark = Map3DTaipeiLandmark.grandHotel
        let entrance = try XCTUnwrap(landmark.hillsideEntrance)
        var (builder, _) = try Map3DPlacementAuditLandmarksTests.scene(map: "taiwan", latitude: landmark.latitude,
                                                                        longitude: landmark.longitude, half: 400)
        let footing = builder.taipeiFooting(landmark, centre: .zero)
        let r = landmark.rotation * .pi / 180, c = cos(r), s = sin(r)
        func ground(_ p: LandmarkMesh.P2) -> Float { builder.drawnGround(x: p.x * c - p.y * s, z: -(p.x * s + p.y * c)) }
        XCTAssertEqual(footing.ground, ground(entrance), accuracy: 0.01, "its entrance on the ground")
        let base = try XCTUnwrap(footing.bases.first)
        XCTAssertEqual(footing.bases.count, 1)
        let heights = LandmarkMesh.plinthSamples(base.ring, step: 2).map(ground)
        let low = try XCTUnwrap(heights.min()), high = try XCTUnwrap(heights.max())
        XCTAssertLessThanOrEqual(footing.ground - low, LandmarkMesh.plinthMost + 0.01, "the terrace wall")
        XCTAssertLessThanOrEqual(footing.ground + base.bottom, low - LandmarkMesh.plinthTuck + Self.between)
        // Before, on the lowest corner, the hill stood 13 m up its back.
        XCTAssertLessThan(high - footing.ground, 8, "its back in the hill")
        XCTAssertGreaterThan(high - footing.ground, Self.sunk, "the measure: it is in the hill")
        XCTAssertTrue(Self.sunkByDesign.contains("grandHotel"))
    }

    /// Decision 1165: each grove lies on the map's ground, near and far:
    /// its banks' tops over the ground by their lift at every corner and
    /// over it inside every triangle (where the ground's 64 m slopes
    /// fold), their bottoms under the lowest ground under them; every
    /// tree rooted in the ground, what the studio laid under its surveyed
    /// ground (a root, a crown's skirt) still under the map's, and what it
    /// laid half a metre or more over it still over the map's.
    func testTheGrovesLieOnTheGround() throws {
        let groves = Map3DLandmarkRegistry.landmarks.filter(\.drapes)
        XCTAssertEqual(Set(groves.map(\.id)), ["jp-shrines-yutoku-inari-grove", "oita-usa-jingu-grove", "tw-cien-pagoda-grove",
                                               "tpe-temple-zhinan-grove", "tw-wenwu-main-hall-grove", "yamaguchi-rurikoji-pagoda-grove",
                                               "jp-castles-karatsu-grove", "jp-shrines-munakata-grove"])
        for grove in groves {
            var (builder, _) = try Map3DPlacementAuditLandmarksTests.scene(map: grove.map, latitude: grove.latitude,
                                                                            longitude: grove.longitude, half: 300)
            for full in [true, false] {
                let model = grove.model(full: full), name = "\(grove.id)\(full ? "" : "-far")"
                let survey = LandmarkMesh.GroveSurvey(model, bank: Map3DLandmarkGroves.bank)
                // Munakata's woods are three banks; Karatsu's far trees 17.
                XCTAssertGreaterThanOrEqual(survey.banks.count, 3, name)
                XCTAssertGreaterThanOrEqual(survey.others.count, 15, name)
                let laid = builder.laidGrove(model, centre: .zero)
                func over(_ v: Map3DVertex) -> Float { v.y - builder.drawnGround(x: v.x, z: v.z) }
                // The trees' triangles, in the model's order, after the banks'.
                let trees = Set(survey.others.joined())
                let treeTriangles = stride(from: 0, to: model.indices.count - 2, by: 3).filter { trees.contains(Int(model.indices[$0])) }
                let banksEnd = laid.vertices.count - 3 * treeTriangles.count
                XCTAssertGreaterThan(banksEnd, 0, name)
                var lowestInside = Float.infinity
                for at in stride(from: 0, to: banksEnd - 2, by: 3) {
                    let (a, b, c) = (laid.vertices[at], laid.vertices[at + 1], laid.vertices[at + 2])
                    if a.color == Map3DLandmarkGroves.top {
                        XCTAssertTrue([a, b, c].allSatisfy { v in LandmarkMesh.bankLifts.contains { abs(over(v) - $0) < 0.01 } },
                                      "\(name): a bank's top at its lift over the ground")
                        for i in 0...6 {
                            for j in 0...(6 - i) {
                                let u = Float(i) / 6, w = Float(j) / 6
                                let x = a.x + (b.x - a.x) * u + (c.x - a.x) * w, z = a.z + (b.z - a.z) * u + (c.z - a.z) * w
                                let y = a.y + (b.y - a.y) * u + (c.y - a.y) * w
                                lowestInside = min(lowestInside, y - builder.drawnGround(x: x, z: z))
                            }
                        }
                    } else {
                        XCTAssertEqual(a.color, Map3DLandmarkGroves.earth, name)
                        for v in [a, b, c] {
                            let o = over(v)
                            if o < 0 { XCTAssertLessThanOrEqual(o, -1 + 0.001, "\(name): a bank's bottom under the ground") }
                        }
                    }
                }
                XCTAssertGreaterThanOrEqual(lowestInside, LandmarkMesh.bankLifts.min()! - 0.01, "\(name): the ground through a bank's top")
                var deepest = Float.infinity, rooted = 0
                var laidAt: [Int: Int] = [:]
                for (j, at) in treeTriangles.enumerated() {
                    for k in 0..<3 { laidAt[Int(model.indices[at + k])] = banksEnd + 3 * j + k }
                }
                for part in survey.others {
                    let was = part.map { i -> Float? in survey.ground(model.vertices[i].x, model.vertices[i].y).map { model.vertices[i].z - $0 } }
                    // A palm's crown over its trunk stands on nothing.
                    guard let first = was.compactMap({ $0 }).min(), first < 0 else { continue }
                    rooted += 1
                    let now = part.map { over(laid.vertices[laidAt[$0]!]) }
                    XCTAssertLessThan(now.min()!, -0.5, "\(name): a tree's root in the ground")
                    for (was, now) in zip(was, now) {
                        guard let was else { continue }
                        if was < -0.05 { XCTAssertLessThan(now, 0, "\(name): under the surveyed ground, under the map's") }
                        if was >= 0.5 {
                            XCTAssertGreaterThan(now, 0, "\(name): over the surveyed ground, over the map's")
                            deepest = min(deepest, now)
                        }
                    }
                }
                XCTAssertGreaterThanOrEqual(rooted, 15, name)
                print(String(format: "LANDMARK-GROVES %@: %d banks, %d trees, bank tops at least %.2f m over the ground, crowns %.2f m, %d triangles",
                             name, survey.banks.count, rooted, lowestInside, deepest, laid.indices.count / 3))
            }
        }
    }

    /// Every other landmark whose ground rises half a metre over its floor
    /// is one written down: a model brought into the game (decision 1162:
    /// the owner, 2026-12-04, 「下次接入3d要看地形」) is not left under the
    /// map's ground unnoticed.
    func testNoNewLandmarkIsUnderTheGround() throws {
        let measured = try Self.registeredOver() + Self.taipeiOver() + Self.hongKongOver()
        XCTAssertGreaterThan(measured.count, 100)
        let sunk = measured.filter { $0.over >= Self.sunk }
        for (id, over) in sunk where !Self.sunkByDesign.contains(id) {
            XCTFail("\(id): the map's ground \(over) m over its floor; stand it on the highest ground with a base (`plinth`), or write it into sunkByDesign with its reason")
        }
        print("LANDMARK-GROUND \(measured.count) landmarks, \(sunk.count) with the ground half a metre or more over their floor")
    }
}
