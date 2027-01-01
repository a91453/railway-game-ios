import Foundation
import GameCore
import Map3DTrackLayout

// Decision 479: a real line bought with its real depot. The Sanying
// Line's trains stood overnight on the main track at stations between its
// ends, and each morning the first trains waited behind them; the real
// line keeps its trains in the Sanxia depot, beside the line between
// Hengxi and Longpu, and at its two ends. The line is bought with the
// depot where the real one is: a wye off the track toward the terminal,
// where the real leads leave it, a lead down to the real yard, and a
// siding with a platform for each train that does not stand at an end
// overnight. The depot is the line's (decision 221): its trains run in
// and out of it empty, so the real timetable's positioning runs to and
// from the stations between go.
//
// The real leads leave the line toward the terminal only, and the real
// trains change ends in the depot; the game's trains do not reverse on
// their way, so the wye's second arm, toward the junction, and the two
// crossovers that bring a train from the other track to the wye and back
// are the game's own.
//
// Decision 489: the Danhai Light Rail's Green Mountain Line ends its day
// with all thirteen trains at Kanding, where the line runs on past the
// station into the Danhai depot; the game's ends lay at most seven
// tracks, so it was not on sale. It is bought with that depot: a lead on
// from the line's end past Kanding, turning into the real yard, and a
// siding for each train the real depot stables overnight.

/// A real depot a line is bought with: where its leads leave the line and
/// where its yard runs, from OpenStreetMap (ODbL).
struct RealLineDepotSite: Sendable {
    let line: String
    let english: String
    let chinese: String
    /// Where the leads leave the line.
    let junction: (latitude: Double, longitude: Double)
    /// The yard's near end and its far end.
    let yard: (start: (latitude: Double, longitude: Double), end: (latitude: Double, longitude: Double))
    let sidings: Int
    /// Decision 489: the end station the leads go on from, past the
    /// line's end, as the real line runs on into its depot; `nil` for
    /// leads leaving the line between its ends. A line with such a depot
    /// is not bought without it: its end has no room for its trains.
    let beyond: String?
    /// Decision 489: a light rail's yard, its sidings either side of the
    /// lead on short turnouts (``RealLineDepotLayout/Ladder/lightRail``),
    /// as tight as its real one; otherwise the depot tool's ladder.
    let compact: Bool
    /// Decision 602: a yard laid as its real one fans out
    /// (``RealLineDepotLayout/Fan``): its lead along the real leads, its
    /// sidings along the real stabling tracks; `nil` for a ladder.
    var fan: Fan? = nil
    /// Decision 621: a yard laid along the line off the wye, as its real
    /// one lies (``RealLineDepotLayout/Strip``); `nil` for one fanned
    /// along a lead.
    var strip: Strip? = nil
    /// Decision 1030: for a depot beside the line, the end station (by
    /// its name in the timetable) whose trains it stables overnight, as a
    /// depot past that end would: Tomiai's, 8 km from Kumamoto, where
    /// Kumamoto to Shin-Minamata's day starts and ends. `nil`: a depot
    /// beside the line stables only the trains standing overnight at the
    /// stations between the ends, as before.
    var stablesFor: String? = nil
    /// Decision 1119: how far the crossovers either side of a depot's
    /// wye beside the line move over to the other track, where it is not
    /// a main line's ramp (``HighSpeedDemo/rampLength``, 100 m): a street
    /// tram's 40 m (``RealBranchLine/secondTrackRamp``), as its second
    /// track's ramps are laid, so the wye fits the 400 m between two of
    /// its stops. `nil`: the main line's, as the depots of before.
    var crossoverRamp: Double? = nil
    /// Decision 1119: whether the side of the line its yard lies is read
    /// where the line passes the yard, not along the line's way at the
    /// junction: Shinden's yard lies east of the line beside it, which
    /// bends west between the junction and the yard, so that, read at the
    /// junction, the yard lay west of it and the lead would have crossed
    /// the line. `false`: read at the junction, as the depots of before.
    var sidedAtTheYard = false
    /// Decision 1279 (HAKATA-SHINKANSEN-DOUBLE-THROAT): how many cars its
    /// sidings hold, where they hold trains longer than the line's own:
    /// the Hakata General Depot's the Sanyo Shinkansen's 16-car sets
    /// (some 400 m), beside the Kyushu Shinkansen's 8-car ones. `nil`: as
    /// long as the line's platforms, as the depots of before.
    var sidingCars: Int? = nil
    /// Decision 1360: whether both main tracks have a node a train's
    /// length past the crossover beyond its wye, toward the end it stables
    /// for (``stablesFor``), so a train waiting there for that end's throat
    /// stands clear of the crossover. Without it the last place to wait
    /// was the crossover's own end, and a waiting train's body lay over
    /// the crossover a train from that end takes into the depot (the
    /// Hualien depot, 1.3 km from Hualien: the two waited for each other
    /// all night). `false`: as the depots of before.
    var standsClearOfItsCrossover = false
    /// Decision 1449: whether the line's end tracks were counted with
    /// this depot beside the line taking in the trains an end has no
    /// further run for (`extract_metro_runs.DEPOT_BESIDE`, decision 1427),
    /// so that, like a line with a depot past its end (``beyond``), it is
    /// not bought without it: without the depot the timetable's
    /// positioning runs stay, and the Hanshin Main Line's evening ones,
    /// leaving each end after the last train through, stood six trains at
    /// once on its five tracks at Osaka-Umeda and at Motomachi
    /// (24:16–24:56). `false`: as the depots of before.
    var endsCountedWithIt = false
    /// Decision 1694: its real tracks, for a depot laid on them
    /// (``RealLineDepotLayout/lay(_:traced:real:along:at:from:lineHeight:first:length:ground:in:)``):
    /// one turnout off the line where the real lead leaves it, the lead
    /// along the real one, and a train on the far end of each real
    /// stabling track of ``RealLineDepotTrace/berths``. ``junction`` and
    /// ``yard`` are then the trace's own, and ``sidings`` its berths.
    /// `nil`: a yard of the game's own shape, as the depots of before.
    var traced: RealLineDepotTrace? = nil
    /// Decision 1740: whether each of its real stabling tracks (a traced
    /// depot's, ``traced``) is one siding as long as the track runs clear
    /// of the others, holding as many trains as stand one behind another
    /// there (decision 1725, `GameWorld.stablingSlots(platform:length:)`),
    /// as the real yards' tracks hold two sets or more. `false`: a siding
    /// one train long at each track's far end, as the depots of before.
    var tandem = false
    /// Decision 1767: whether its real lead (``traced``) leaves the line at
    /// the throat of the end station it stables for, on the double track
    /// there, where the crossovers either side of a depot's turnout find
    /// no room between the station's loops and the second track's ramp
    /// (Taitung's, 240 m past the station; Hualien's, 200 m short of it):
    /// one turnout where the real one stands, off the track on the lead's
    /// side, and none either side. Decision 1991: but one crossover past
    /// it, away from the yard, where one fits
    /// (``RealLineDepotLayout/throatCrossover(at:way:onFirst:ramp:isDouble:isClear:)``).
    /// `false`: as the depots of before.
    var throatTurnout = false
    /// Decision 2416: how much further from its switch than others', in
    /// metres, the crossover past it stands on its real tracks beside a
    /// double track, where another line leaves the line at its usual place:
    /// Hineno's, past the Kansai Airport Line's turnouts, which had no room
    /// there. Between the switch and it the line's own crossovers may stand:
    /// there the airport line's trains cross to their own side of the line.
    /// 0: at its usual place, as the depots of before.
    var farCrossoverFurther = 0.0

    /// Decision 602: where a fanned yard's lead runs and how its sidings
    /// split. The lead goes on from the line's end through `leads` (the
    /// real leads' way, in order) to `throat`, where it runs the way the
    /// real stabling tracks do (``yard``'s start to its end, which here
    /// are the middle of their near ends and of their far ends); the
    /// sidings fan out from there, `towardShed` of them to the side the
    /// real stabling tracks lie (from the throat) and the rest, but the
    /// one straight on, to the other.
    ///
    /// `second`: the real second lead, as each of the line's two tracks
    /// runs on past the end station into a lead of its own (the author:
    /// "why is there only one way out?"): a point on it, which tells the
    /// side it lies, and where it joins the first (or, where it reaches
    /// the yard by another way, the point the game's joins the first
    /// short of the throat). It is laid beside the first lead from past
    /// the end station's loops to there, as the line's second track is
    /// (``RealWorldDemo/TrackPlan/init(beside:at:offsets:following:)``).
    struct Fan: Sendable {
        let leads: [(latitude: Double, longitude: Double)]
        let throat: (latitude: Double, longitude: Double)
        let towardShed: Int
        var second: (on: (latitude: Double, longitude: Double), joins: (latitude: Double, longitude: Double))? = nil
        /// Decision 602 (continued): the real platform of the end station
        /// the depot stands beyond, where the line as drawn stops short of
        /// it and the station's point is another line's.
        var platform: (latitude: Double, longitude: Double)? = nil
    }

    /// The Sanxia depot (三峽機廠, way 619043484): the crossover of its
    /// leads (way 1156270818), its sidings' near ends (ways 1136774767 and
    /// 1136774768, the yard tracks 1320105944 and 1320105945) and their far
    /// ends. The real depot holds 33 trains; the game's sidings hold one
    /// each, as many as the trains not standing at an end overnight.
    static let sanxia = RealLineDepotSite(
        line: "sanying:LB", english: "Sanxia Depot", chinese: "三峽機廠",
        junction: (24.937315, 121.388084),
        yard: ((24.936919, 121.385823), (24.934964, 121.383852)),
        sidings: 4, beyond: nil, compact: false
    )

    /// The Danhai depot (淡海機廠, way 651032395) of the Danhai Light
    /// Rail, past Kanding: where the line's two tracks end and its leads
    /// begin (ways 605463606 and 658195694), and the middle of its yard
    /// tracks' near ends and of their far ends (the eleven through its
    /// shed, ways 690355135 to 690377825; `tools/rail-depots`). The real
    /// depot stables nine of the Green Mountain Line's thirteen trains
    /// overnight (the rest at Hongshulin); the game's sidings hold one
    /// each.
    static let danhai = RealLineDepotSite(
        line: "ntdlrt:V", english: "Danhai Depot", chinese: "淡海機廠",
        junction: (25.202117, 121.435233),
        yard: ((25.202594, 121.434160), (25.203085, 121.432866)),
        sidings: 9, beyond: "崁頂", compact: true
    )

    /// Decision 535 (PR W): the Muzha depot (木柵機廠, landuse way
    /// 71266521) of the Wenhu Line, past Taipei Zoo: where the line's two
    /// tracks end and its leads begin (ways 194634022 and 194633990).
    /// Decision 602: laid as the real yard lies (`tools/rail-depots`): the
    /// lead along the real north lead (ways 307449196 and 194633991)
    /// north-east by the Jingmei River and round into the way of the real
    /// stabling tracks
    /// (the twelve through the shed, ways 1342641748 to 1342641759, some
    /// 195 m long, 4 m apart, running south-east; ``yard`` is the middle
    /// of their north-west ends and of their south-east ends), the
    /// sidings fanning out from where that lead turns, most of them
    /// toward the shed. Its sidings hold the 22 trains the real timetable
    /// leaves at Taipei Zoo overnight, one each, so the yard is wider than
    /// the real shed and its tracks shorter; it stays within the depot's
    /// ground, clear of the river (decisions 549 continued and 552 had laid
    /// a ladder some 380 m east, over the river).
    static let muzha = RealLineDepotSite(
        line: "trtc:BR", english: "Muzha Depot", chinese: "木柵機廠",
        junction: (24.998574, 121.579812),
        yard: ((25.001307, 121.585648), (25.000244, 121.587180)),
        sidings: 22, beyond: "動物園", compact: true,
        fan: Fan(
            leads: [(24.998946, 121.580409), (25.000240, 121.582551), (25.000499, 121.583398), (25.000805, 121.583812)],
            throat: (25.001270, 121.585081), towardShed: 12,
            // The real south lead (way 307449195) reaches the shed's south
            // side on its own; the game's joins the first 85 m short of
            // the throat (on way 194633991).
            second: (on: (24.999391, 121.581198), joins: (25.001141, 121.584254))
        )
    )

    /// Decision 535 (PR W): the Neihu depot (內湖機廠, landuse way
    /// 499801370) of the Wenhu Line, past Taipei Nangang Exhibition
    /// Center: where the line's two tracks end past its platform and its
    /// leads begin (ways 310746644 and 310746645). Decision 602: laid as
    /// the real yard lies (`tools/rail-depots`): the lead along the real
    /// leads (ways 127958010 and 198181448) east, north-east and round
    /// north-west into the way of the real stabling tracks (the sixteen
    /// through the shed, ways 1316259201 to 1316259216, some 148 m long,
    /// 4 m apart; ``yard`` is the middle of their south-east ends and of
    /// their north-west ends), the sidings fanning out where the real ones
    /// do. Its sidings hold the 22 trains the real timetable leaves at
    /// Nangang Exhibition Center overnight, one each (the depot tool's
    /// ladder had run on north-west for over a kilometre).
    static let neihu = RealLineDepotSite(
        line: "trtc:BR", english: "Neihu Depot", chinese: "內湖機廠",
        junction: (25.055245, 121.618427),
        yard: ((25.059395, 121.620393), (25.060406, 121.619446)),
        sidings: 22, beyond: "南港展覽館", compact: false,
        fan: Fan(
            leads: [(25.055384, 121.619030), (25.056119, 121.619469), (25.056682, 121.620048), (25.057162, 121.620983), (25.057809, 121.621873), (25.058070, 121.621785)],
            throat: (25.058581, 121.621212), towardShed: 13,
            // The real second lead (way 499750991) joins the first where
            // way 198181448 begins toward the shed.
            second: (on: (25.056145, 121.619426), joins: (25.057583, 121.621691)),
            // The Wenhu Line's own platform (OSM node 3501186380, between
            // its stop positions 7093644633 and 7093644634), some 90 m
            // east of the point `trtc.json` shares with the Bannan Line;
            // the drawn line (`track_lines.geojson`) ends 86 m short of it.
            platform: (25.055316, 121.617896)
        )
    )

    /// Decision 535 (continued, ANKENGDEPOT): the Ankeng depot (安坑機廠,
    /// landuse way 724086719) of the Ankeng LRT, past Shuangcheng: a strip
    /// some 300 m long west of the line's run on past the station. The real
    /// leads leave the line's end, loop round west and north and come into
    /// the stabling tracks from their north end, the yard lying back beside
    /// the line; the game's lead does not turn back on itself, so it leaves
    /// at the real crossover past the station (ways 1137758430 and
    /// 1137758431, their middle) and curves round into the depot, its yard
    /// running on from the real stabling tracks' north ends (their middle,
    /// ways 1140796066 to 1140796072 and 1140796074 to 1140796078) toward
    /// a point level with the depot's north end, some 60 m east of its
    /// northernmost node, so that the yard as laid lies the way the real
    /// stabling tracks do, in the depot's north-west half
    /// (`tools/rail-depots`). The real timetable stands six of the seven
    /// trains at Shuangcheng overnight and one at Shisizhang; seven
    /// sidings, as the real depot holds them all, one spare.
    static let ankeng = RealLineDepotSite(
        line: "ntalrt:K", english: "Ankeng Depot", chinese: "安坑機廠",
        junction: (24.943964, 121.488158),
        yard: ((24.944371, 121.486844), (24.945657, 121.487100)),
        sidings: 7, beyond: "雙城", compact: true
    )

    /// Decision 556: the Luzhu depot (蘆竹機廠) of the Taoyuan Airport
    /// MRT, beside the line between Shanbi and Kengkou, south of it. Its
    /// real yard (the yard tracks round 25.083, 121.270, ways 497336750 to
    /// 497400702, 499772313 to 499814055, 603083920 and 603083921;
    /// `tools/rail-depots`) lies some 100 to 350 m off the line, its leads
    /// leaving it toward Kengkou; the game's leave at a point on the line
    /// east of the yard (way 111203717), so the wye stands clear of
    /// Shanbi's and Kengkou's platforms, its yard laid westward through
    /// the real one. Its sidings hold the trains the real timetable leaves
    /// overnight at the stations from Sanchong to the airport, one each,
    /// as far as they go; the rest stand in the Qingpu depot.
    ///
    /// Decision 829: the real yard has more stabling tracks, 23 (17 of
    /// some 119 m and 6 of some 152 m, among ways 1576463688 to
    /// 1576463746; `tools/rail-depots/tymc_yard_tracks.py`), and Qingpu's
    /// 15. Laid with as many, or with 18 here, more trains went in and
    /// out and more of the first runs of the morning went without a
    /// train under the simple rules (the decision has the numbers), so
    /// both keep the sidings they had.
    static let luzhu = RealLineDepotSite(
        line: "tymc:A", english: "Luzhu Depot", chinese: "蘆竹機廠",
        junction: (25.081437, 121.278549),
        yard: ((25.082700, 121.272200), (25.082200, 121.268600)),
        sidings: 16, beyond: nil, compact: false
    )

    /// Decision 556: the Qingpu depot (青埔機廠, landuse way 461638223),
    /// the Taoyuan Airport MRT's main depot, beside the line east of it
    /// between Hengshan and Linghang. Its stabling tracks (ways 499824857
    /// to 499824866 and 499831993 to 499832001) run south-east beside the
    /// line from round 25.0263, 121.2200 to 25.0243, 121.2215, its leads
    /// leaving the line where it runs past (ways 497402819, 497405855,
    /// 497405856, 542844200); the game's leave it further north (way
    /// 479042997, 25.0278, 121.2171), clear of Linghang's platforms,
    /// the yard laid from the stabling tracks' north-west ends to their
    /// south-east ends. Its sidings either side of the lead on short
    /// turnouts (``compact``), as its real ladders are short: on the
    /// depot tool's one-sided ladder the yard ran some 900 m on and
    /// crossed the line where it bends toward it past Linghang.
    static let qingpu = RealLineDepotSite(
        line: "tymc:A", english: "Qingpu Depot", chinese: "青埔機廠",
        junction: (25.027806, 121.217032),
        yard: ((25.026300, 121.220050), (25.024350, 121.221500)),
        sidings: 12, beyond: nil, compact: true
    )

    /// Decision 535 (continued, KLRT): the Kaohsiung Light Rail depot
    /// (輕軌機廠: the workshop, way 445644637, and its yard tracks, ways
    /// 501281474 to 501281484, 1153379542 to 1153379546 and 1342616485)
    /// of the Circular Light Rail, inside the ring beside the line between
    /// Lizihnei and Kaisyuan Ersheng, west of it.
    /// Decision 621: laid as the real yard lies (`tools/rail-depots`,
    /// osmtoday's whole extract of 2026-11-07): a strip some 60 m wide
    /// along the line's west track, from the real south lead's junction
    /// (the node of ways 1561884684, 1561884686 and 501281475, some 155 m
    /// past Lizihnei) some 650 m on, past Light Rail Depot Station. The
    /// wye stays, its first arm at that junction, so a train leaves the
    /// yard either way round the ring short of the station; its sidings
    /// in two banks one after the other between the running track and
    /// the line, each siding open at both ends as the real north bank's
    /// are. The real north lead (way 1561884685) is not laid: a train
    /// would leave by it past the station and have to turn round there.
    /// ``yard`` is the real south bank's ends (ways 1153379542 to
    /// 1153379546). Its sidings hold the trains the timetable needs at
    /// once, the 20 of a rest day, one each; all of them stand there
    /// overnight.
    static let klrt = RealLineDepotSite(
        line: "krtc:C", english: "Light Rail Depot", chinese: "輕軌機廠",
        junction: (22.605961, 120.325089),
        yard: ((22.607947, 120.325549), (22.610101, 120.326153)),
        sidings: 20, beyond: nil, compact: true,
        strip: Strip(banks: 2)
    )

    /// Decision 1607: the Beitun Depot (北屯機廠, landuse way 343357875)
    /// of the Taichung Metro Green Line, past Beitun Main Station: its
    /// north lead (ways 1088472256 and 879106305) leaves the end of the
    /// line northbound, turns east round the north edge of the depot
    /// (way 506315943), and fans south-southwest into its 20 yard tracks
    /// (ways 506315946 to 506315965, north midpoint 24.190499, 120.710920
    /// to south midpoint 24.188674, 120.709969). The real timetable stands
    /// all 18 trainsets overnight at Beitun Main (`STABLED_AT`), one per
    /// siding (`Fan`), while excess evening sets arriving at THSR
    /// Taichung return straight to Beitun Depot (`BACK_EARLY`).
    static let beitun = RealLineDepotSite(
        line: "tmrt:TG", english: "Beitun Depot", chinese: "北屯機廠",
        junction: (24.189186, 120.708858),
        yard: ((24.190499, 120.710920), (24.188674, 120.709969)),
        sidings: 18, beyond: "北屯總站", compact: true,
        fan: Fan(
            leads: [(24.190327, 120.708676), (24.191658, 120.708754), (24.191900, 120.709950)],
            throat: (24.191250, 120.710850),
            towardShed: 9
        )
    )

    /// Decision 1640: Kaohsiung Metro's two Red Line yards. The south
    /// shed (OSM ways 1316259219–1316259236) lies east of the airport
    /// approach. The north shed (1316259179–1316259187) lies west of
    /// the line between Ciaotou and Gangshan.
    static let kaohsiungSouth = RealLineDepotSite(
        line: "krtc:KR", english: "Kaohsiung South Depot", chinese: "高雄捷運南機廠",
        junction: (22.573997, 120.333707),
        yard: ((22.583310, 120.332566), (22.584464, 120.331815)),
        sidings: 13, beyond: nil, compact: true, stablesFor: "小港", standsClearOfItsCrossover: true
    )

    static let kaohsiungNorth = RealLineDepotSite(
        line: "krtc:KR", english: "Kaohsiung North Depot", chinese: "高雄捷運北機廠",
        junction: (22.768100, 120.306700),
        yard: ((22.773364, 120.303610), (22.774093, 120.303379)),
        sidings: 12, beyond: nil, compact: true, stablesFor: "岡山車站", standsClearOfItsCrossover: true
    )

    /// Decision 1640: the Circular Line's yard north of the Dapinglin
    /// approach to Shisizhang (OSM lead 555370218, ways 663361068–85).
    static let shisizhang = RealLineDepotSite(
        line: "trtc:Y", english: "Shisizhang Depot", chinese: "十四張機廠",
        junction: (24.982636, 121.534700),
        yard: ((24.983361, 121.531667), (24.985068, 121.529324)),
        sidings: 15, beyond: nil, compact: true, stablesFor: "大坪林", standsClearOfItsCrossover: true
    )

    /// Decision 1617: the Daliao Depot (大寮機廠) of the Kaohsiung Metro
    /// Orange Line, past Daliao: the line's two tracks run on from the end
    /// of Daliao's platform south-south-east into its leads (OSM), the
    /// second lead beside the first until they join 411 m on, to the
    /// throat at the yard's north end, where the stabling tracks run
    /// south-south-east (``yard``: the middle of their north ends and of
    /// their south ends, 140 m apart). The real timetable stands all 12
    /// trainsets overnight at Daliao (`STABLED_AT`), one per siding
    /// (`Fan`), and spare evening sets at Hamasen go straight back
    /// (`BACK_EARLY`).
    static let daliao = RealLineDepotSite(
        line: "krtc:KO", english: "Daliao Depot", chinese: "大寮機廠",
        junction: (22.621439, 120.391004),
        yard: ((22.615760, 120.395494), (22.614695, 120.396222)),
        sidings: 12, beyond: "大寮", compact: true,
        fan: Fan(
            leads: [(22.620806, 120.391477), (22.619243, 120.392784), (22.617949, 120.393684), (22.617021, 120.394457), (22.616538, 120.395275)],
            throat: (22.616355, 120.395580),
            towardShed: 6,
            second: (on: (22.621174, 120.391368), joins: (22.617770, 120.393756))
        )
    )

    /// Decision 829: the Wong Chuk Hang Depot (黃竹坑車廠, the building way
    /// 454129803), the South Island Line's, under the podium south of
    /// Wong Chuk Hang station (`tools/rail-depots/hk_depot_site.py`,
    /// osmtoday's whole extract of Hong Kong, 2026-11-17). OpenStreetMap
    /// maps the building, not the tracks inside it: the real leads leave
    /// the viaduct by its third track east of the station (ways
    /// 462266216, 648423547; from 22.248362, 114.170898); the game's wye
    /// leaves the line some 130 m further east on that viaduct, toward
    /// Ocean Park, clear of the turnouts either side of Wong Chuk Hang's
    /// platforms, and its yard runs through the building from south of
    /// the station to its south-west corner. The MTR
    /// publishes no stabling capacity; its sidings hold the line's ten
    /// trains, one each, as the real depot keeps the whole fleet.
    static let wongChukHang = RealLineDepotSite(
        line: "hkmtr:SIL", english: "Wong Chuk Hang Depot", chinese: "黃竹坑車廠",
        junction: (22.248350, 114.172200),
        yard: ((22.247700, 114.168900), (22.246245, 114.166520)),
        sidings: 10, beyond: nil, compact: true
    )

    /// Decision 829: the Siu Ho Wan Depot (港鐵小蠔灣車廠, way 26321752),
    /// north of the Tung Chung Line between Sunny Bay and Tung Chung,
    /// where the real Tung Chung Line, Airport Express and Disneyland
    /// Resort Line trains stand. Its west lead leaves the line at node
    /// 2291194538 (ways 219993904, 219994031); ``yard`` is the middle of
    /// the west ends and of the east ends of its four long covered
    /// stabling tracks (ways 453753728 to 453753731, 524 m). Of its 73
    /// yard tracks 39 are 250 m or longer; the game's sidings hold the
    /// Tung Chung Line's twelve trains, one each.
    static let siuHoWan = RealLineDepotSite(
        line: "hkmtr:TCL", english: "Siu Ho Wan Depot", chinese: "小蠔灣車廠",
        junction: (22.303002, 113.976749),
        yard: ((22.306620, 113.980458), (22.309116, 113.984772)),
        sidings: 12, beyond: nil, compact: true
    )

    /// Decision 898: the Hashimoto depot (橋本車両基地, way 965734835) of
    /// Fukuoka's Nanakuma Line, laid past Hashimoto, the line's end, on
    /// from its track there. The real yard lies some 400 m south of the
    /// station, its leads (ways 826154325, 707246450 and 826154326, in
    /// tunnel) leaving the line some 90 m east of the platforms, within
    /// the end station's own turnouts, where the game's wye and its
    /// crossovers (400 m of line) do not fit; a wye east of the station,
    /// where they do, is across the Muromi River from the yard, and its
    /// lead would climb to the yard through the river's bed
    /// (`tools/rail-depots/fukuoka_depot_site.py`, osmtoday's whole
    /// extract of Kyushu, 2026-11-20). So ``junction`` and ``yard`` are
    /// the game's own, straight on north-west of the station. The Fukuoka
    /// City Subway publishes no stabling plan; its sidings hold the
    /// trains Hashimoto's own tracks have no room for overnight, one
    /// each.
    static let hashimoto = RealLineDepotSite(
        line: "fksubway:N", english: "Hashimoto Depot", chinese: "橋本車輛基地",
        // Decision 1226: aligned collinearly along the GSI-calibrated Nanakuma
        // Line west tangent out of Hashimoto (312.35°, 240–505 m NW of station).
        junction: (33.556305, 130.319446),
        yard: ((33.556669, 130.318968), (33.557909, 130.317335)),
        sidings: 19, beyond: "橋本", compact: true
    )

    /// Decision 1030 (KYUSHU-SHINKANSEN-MINAMATA) & decision 1082
    /// (KYUSHU-SHINKANSEN-KAGOSHIMA): the Kyushu Shinkansen's main depot,
    /// JR Kyushu's Kumamoto General Rolling Stock Depot (熊本総合車両所,
    /// landuse way 732086837) at Tomiai, beside the line east of it 8.45 km
    /// south of Kumamoto, as the High Speed Rail's Wuri depot is
    /// (``thsrWuri``). Its lead leaves the line at (32.716903, 130.673816)
    /// and runs 1.47 km south to the yard, whose thirteen 288 m stabling
    /// tracks run from round 32.7038, 130.6722 to 32.7012, 130.6717
    /// (`tools/fukuoka-map/kyushu-shinkansen/depot.json`, osmtoday's whole
    /// extract of Kyushu). Decision 1082 retires the temporary yard past
    /// Kumamoto (decision 975) so Kumamoto keeps its real 2面4線 platforms
    /// and Kumamoto's overnight sets stand here (ten sidings, within the
    /// real thirteen: seven for the Kyushu Shinkansen's Kumamoto sets and
    /// three for Sanyo–Kyushu Mizuho/Sakura through sets).
    static let tomiai = RealLineDepotSite(
        line: "kyushushinkansen:KS", english: "Kumamoto General Depot", chinese: "熊本綜合車輛所",
        junction: (32.716903, 130.673816),
        yard: ((32.703771, 130.672198), (32.701221, 130.671665)),
        sidings: 10, beyond: nil, compact: false
    )

    /// Decision 1082 (KYUSHU-SHINKANSEN-KAGOSHIMA): Sendai Sidings
    /// (川內留置線, former 川内新幹線車両センター, landuse way 190517677),
    /// beside the line on its west side south of Sendai station. Its lead
    /// (way 605846374) leaves the ground main line 638 m south of Sendai at
    /// (31.807888, 130.314118) and runs south-southeast to its eight 336 m
    /// stabling tracks (`tools/fukuoka-map/kyushu-shinkansen/sendai_depot.json`).
    /// Kagoshima-Chuo has no stabling yard of its own, so Sendai Sidings
    /// stables Kagoshima-Chuo's and Sendai's overnight trains (six sidings:
    /// one for Sendai's morning Tsubame 301 and five for Kagoshima-Chuo).
    static let sendai = RealLineDepotSite(
        line: "kyushushinkansen:KS", english: "Sendai Sidings", chinese: "川內留置線",
        junction: (31.807888, 130.314118),
        yard: ((31.802778, 130.315464), (31.799914, 130.316574)),
        sidings: 5, beyond: nil, compact: false, stablesFor: "鹿兒島中央"
    )

    /// Decision 1279 (HAKATA-SHINKANSEN-DOUBLE-THROAT): the Hakata General
    /// Rolling Stock Depot (博多総合車両所), at the end of the Hakata-Minami
    /// Line, whose lead (ways 549393292 and 549393290, 博多南線) leaves the
    /// Kyushu Shinkansen's track 7.1 km south of Hakata, where the ways
    /// tagged 博多南線・九州新幹線 part (33.5267169, 130.4338370), and runs
    /// south beside it to the stabling tracks, which run from round
    /// 33.5197, 130.4366 to 33.5139, 130.4385 (ways 111062757 and the
    /// others, some 650 m each; OpenStreetMap, ODbL, osmtoday's whole
    /// extract of Kyushu). It stables the sets that stand at Hakata
    /// overnight: the Kyushu Shinkansen's one and the Sanyo Shinkansen's
    /// three, which before stood on Hakata's platforms; five sidings of a
    /// 16-car set's length (some 400 m)
    /// (of the real 21 arrival and departure tracks), each holding a
    /// 16-car set, one spare. The Hakata-Minami Line's passengers and its
    /// station are a later ticket's (docs/decisions/1279.md §3).
    static let hakataGeneral = RealLineDepotSite(
        line: "kyushushinkansen:KS", english: "Hakata General Rolling Stock Depot", chinese: "博多綜合車輛所",
        junction: (33.5267169, 130.4338370),
        yard: ((33.5197, 130.4366), (33.5139, 130.4385)),
        sidings: 5, beyond: nil, compact: false, stablesFor: "博多", sidingCars: 16
    )

    /// KS-OLD-SAVE-SOUTH (decision 1082's later note): the yard past
    /// Kumamoto of the Kyushu Shinkansen sold to Kumamoto on a game's map
    /// laid before decision 1070 (``RealBranchLine/endsAt``), as decision
    /// 975 laid it (decision 993 §12 moved it to here): on from the line's
    /// track past Kumamoto along the real line's way south (way 705285309),
    /// its sidings holding the line's eight trains, one each. Decision
    /// 1082 retired it from the whole line, whose sets stand at Tomiai.
    static let kumamotoBefore1082 = RealLineDepotSite(
        line: "kyushushinkansen:KS to 熊本", english: "Kumamoto Depot", chinese: "熊本車輛基地",
        junction: (32.7875640, 130.6868657),
        yard: ((32.7870680, 130.6866147), (32.7845830, 130.6853787)),
        sidings: 8, beyond: "熊本", compact: true
    )

    /// KS-OLD-SAVE-SOUTH: Kumamoto to Shin-Minamata's depot on that map
    /// (decision 1030), the real one at Tomiai as ``tomiai``, its sidings
    /// holding that line's three sets, one each, which start and end
    /// their day at Kumamoto.
    static let tomiaiBefore1082 = RealLineDepotSite(
        line: RealBranchLine.kyushuShinkansenToShinMinamata, english: "Kumamoto General Depot", chinese: "熊本綜合車輛所",
        junction: (32.716903, 130.673816),
        yard: ((32.703771, 130.672198), (32.701221, 130.671665)),
        sidings: 3, beyond: nil, compact: false, stablesFor: "熊本"
    )

    /// Decision 1041 (KUMAMOTO-TRAM): the Kumamoto City Tram's Ōe depot
    /// (大江車庫), Line A's, beside the line north of it some 100 m east
    /// of Kōtsūkyoku-mae, behind the transport bureau. Its sidings (ways
    /// 1086686019 to 1086686021) leave the line's north track at node
    /// 9956968390 and run north-north-east some 140 m
    /// (`tools/rail-depots/kumamoto_tram_depot_site.py`, osmtoday's whole
    /// extract of Kyushu, 2026-11-25). The game's wye and its two
    /// crossovers take some 400 m of line clear of the stops, and the
    /// real junction is 100 m from Kōtsūkyoku-mae's; so ``junction`` is
    /// moved 220 m east along the line, to the middle of the 440 m to
    /// Misotenjin-mae, and the lead runs from there to the real yard.
    /// The operator's timetable starts the morning's trains at
    /// Kōtsūkyoku-mae and Misotenjin-mae, either side of it, and every one
    /// of the line's trains stands there overnight
    /// (`extract_metro_runs.STABLED_AT`). The operator publishes no
    /// stabling plan; its sidings hold the line's trains, one each.
    static let oe = RealLineDepotSite(
        line: "kumamotocity:A", english: "Ōe Depot", chinese: "大江車庫",
        junction: (32.796223, 130.721983),
        yard: ((32.797900, 130.720080), (32.798650, 130.720280)),
        sidings: 22, beyond: nil, compact: true
    )

    /// Decision 1041 (KUMAMOTO-TRAM): the Kumamoto City Tram's
    /// Kami-Kumamoto depot (上熊本車庫), Line B's, at its end. The real
    /// yard (ways 413212655 to 413212664, the longest 139 m) lies west of
    /// the line's last 150 m, its spurs (ways 413212658, 413212665 to
    /// 413212667) leaving the line just short of the stop
    /// (`tools/rail-depots/kumamoto_tram_depot_site.py`): a train runs
    /// into it from the terminus backwards, which the game's trains do
    /// not do. So, as Hashimoto's (``hashimoto``), the game's leads go on
    /// past the end, and ``junction`` and ``yard`` are the game's own. The
    /// drawn line ends 48 m past the stop, short of its loops' 60 m
    /// (``RealLineLayout/streetTram``), and a yard there turned the lead
    /// back on itself; so the junction is 100 m on from the stop, along
    /// the line's last bearing (18°), and the yard lies north-east of it,
    /// its near end 110 m on, clear of the JR and Shinkansen viaducts
    /// 40 m west (OSM ways 190982786, 530022189; the Kumamoto Electric
    /// Railway's ground track it crosses is not in the game). Every one of
    /// Line B's trains stands there overnight
    /// (`extract_metro_runs.STABLED_AT`); its sidings hold them, one each.
    static let kamiKumamoto = RealLineDepotSite(
        line: "kumamotocity:B", english: "Kami-Kumamoto Depot", chinese: "上熊本車庫",
        junction: (32.817981, 130.699599),
        yard: ((32.818767, 130.700300), (32.819277, 130.700906)),
        sidings: 9, beyond: "上熊本", compact: true
    )

    /// Decision 1102 (NAGASAKI-TRAM): the Nagasaki Electric Tramway's
    /// Urakami depot (浦上車庫), Route 1's, beside the line west of it
    /// between Urakami-shako and Iwayabashi. Its yard tracks (ways
    /// 253888925 to 253888941, the longest 159 m) run north-south between
    /// the line and the Urakami River, some 30 to 60 m off the line, and
    /// their leads (ways 253888925 and 253888939) leave the line's west
    /// track 30 and 80 m north of the stop
    /// (`tools/rail-depots/nagasaki_tram_depot_site.py`, osmtoday's whole
    /// extract of Kyushu, 2026-12-01). The game's wye and its two
    /// crossovers take some 400 m of line clear of the stops, which none
    /// of the stretches either side of Urakami-shako has (310 m to
    /// Iwayabashi, 175 m to Ōhashi); so, as Ōe's (``oe``), ``junction`` is
    /// moved to the nearest stretch long enough, 160 m south of Ōhashi on
    /// the 465 m to Heiwa-kōen, and the lead runs north from there to the
    /// yard, ``yard`` its tracks' south ends to their north ends, moved
    /// some 40 m west (129.8607, the real tracks 129.8611 to 129.8618) so
    /// that the lead leaves on the line's west side rather than across
    /// it (``mayLeaveTheFirstTrack``). The
    /// timetable (laid out from the operator's first and last trams,
    /// `build_nagasaki_tram.py`) starts the morning's trams here and ends
    /// the night's here, and every one of the route's trams stands here
    /// overnight (`extract_metro_runs.STABLED_AT`); its sidings hold them,
    /// one each.
    static let urakami = RealLineDepotSite(
        line: "nagasakitram:1", english: "Urakami Depot", chinese: "浦上車庫",
        junction: (32.776493, 129.861607),
        yard: ((32.780350, 129.860700), (32.781200, 129.860700)),
        sidings: 14, beyond: nil, compact: true
    )

    /// Decision 1102 (NAGASAKI-TRAM): the Nagasaki Electric Tramway's
    /// Hotarujaya depot (蛍茶屋車庫), Route 3's, at its end. The real
    /// line's two tracks run on past the stop some 150 m east-south-east
    /// (ways 1409539349 to 1409539354) into the depot's shed, of which
    /// OpenStreetMap has no tracks. So, as Kami-Kumamoto's
    /// (``kamiKumamoto``), the game's leads go on past the end along the
    /// line's last bearing (114°), ``junction`` 100 m on from the stop and
    /// the yard from 200 m on. Every one of Route 3's trams stands there
    /// overnight (`extract_metro_runs.STABLED_AT`): 6 when it is bought
    /// after Route 1, as it is sold, and 10 when it was bought first (an
    /// old game's order, `SharedStationLayoutTests`); its sidings hold the
    /// 10, one each.
    static let hotarujaya = RealLineDepotSite(
        line: "nagasakitram:3", english: "Hotarujaya Depot", chinese: "螢茶屋車庫",
        junction: (32.751054, 129.894538),
        yard: ((32.750687, 129.895516), (32.750358, 129.896395)),
        sidings: 10, beyond: "螢茶屋", compact: true
    )

    /// Decision 1119 (KAGOSHIMA-TRAM): the Kagoshima City Tram's depot
    /// (交通局電車整備工場), beside the line at Shinden (Kōtsūkyoku-mae),
    /// Route 2's. Its yard tracks run south-east from beside the stop
    /// (ways round 708496495, the longest some 130 m) east of the line,
    /// and its lead (way 708496495) leaves the line at node 5682400835, at
    /// the stop (`tools/rail-depots/kagoshima_tram_depot_site.py`,
    /// osmtoday's whole extract of Kyushu, 2026-12-02). The game's wye and
    /// its two crossovers take some 400 m of line clear of the stops,
    /// which none of the stretches round Shinden has (222 m to
    /// Shiritsu-byōin-mae, 292 m to Tōso); so, as Ōe's and Urakami's
    /// (``oe``, ``urakami``), ``junction`` is moved to the nearest
    /// stretch long enough, 130 m south of Nakasu-dōri on the 400 m to
    /// Shiritsu-byōin-mae, with the crossovers over a street tram's 40 m
    /// (``crossoverRamp``), and the lead runs south from there, east of
    /// the line, to the yard (``sidedAtTheYard``). The game's ladder of 18
    /// sidings takes some 400 m, where the real yard's is 130 m, and the
    /// line wraps round the real yard on its west and south (Tōso lies
    /// south of it), so ``yard`` starts 140 m east of the real yard's
    /// north-west end and runs on south-east along its tracks' way
    /// (143°): at the real one's place its outer sidings crossed the line
    /// and its lead, arriving along the yard, bowed west over it. The
    /// operator's
    /// timetable starts the morning's Route 2 trams at Shinden and ends
    /// the night's there, and every one of them stands here overnight
    /// (`extract_metro_runs.STABLED_AT`): 13 when it is bought after
    /// Route 1, as it is sold, one a siding. The whole route from
    /// Kagoshima-ekimae (`metro_runs.json`'s `kagoshimatram:2`, for a
    /// game without Route 1, which the list never sells) runs 21, more
    /// than the yard's 18 sidings.
    static let kagoshimaKotsukyoku = RealLineDepotSite(
        line: "kagoshimatram:2", english: "Kōtsūkyoku Depot", chinese: "交通局車庫",
        junction: (31.577286, 130.542458),
        yard: ((31.572547, 130.542497), (31.571821, 130.543136)),
        sidings: 18, beyond: nil, compact: true, crossoverRamp: 40 * RealLineAcquisition.metre, sidedAtTheYard: true
    )

    /// Decision 1119 (KAGOSHIMA-TRAM): Route 1's yard past Taniyama, its
    /// end. Route 1's real trams come out of the depot at Shinden
    /// (``kagoshimaKotsukyoku``) by the Kōrimoto–Nakagōri link, which the
    /// game does not lay, and its morning's first trams start at both
    /// ends; so, as Hotarujaya's (``hotarujaya``), the game's leads go on
    /// past the end along the line's last bearing (243°), ``junction``
    /// 100 m on from the stop and the yard from 200 m on, a yard of the
    /// game's own. Every one of Route 1's trams stands there overnight
    /// (`extract_metro_runs.STABLED_AT`); its sidings hold them, one each.
    static let taniyama = RealLineDepotSite(
        line: "kagoshimatram:1", english: "Taniyama Yard", chinese: "谷山車庫",
        junction: (31.529716, 130.522466),
        yard: ((31.529306, 130.521527), (31.528895, 130.520588)),
        sidings: 28, beyond: "谷山", compact: true
    )

    /// Decision 1272 (KITAKYUSHU-KOKURA-MONORAIL-STAGE2): the Kitakyushu
    /// Monorail's Kikugaoka depot (企救丘総合基地, OpenStreetMap's area
    /// 687710735) past Kikugaoka, its end (`tools/fukuoka-map/`
    /// `kitakyushu-monorail/depot.json`, decision 1259 §3). Its real leads
    /// run on east from the ends of Kikugaoka's platforms (ways 1551301989
    /// and 1551301990) to the depot's viaduct (687710745) and down a
    /// spiral to the yard, north-east of the station. The game's leads
    /// leave where the real ones do (``junction``, the second lead's end
    /// at the platforms) and its yard runs from the foot of the viaduct
    /// north-east along it, as the real yard lies, with no spiral: a yard
    /// of the game's own on the real one's ground. Every one of the nine
    /// sets stands there overnight (`extract_metro_runs.STABLED_AT`), one
    /// a siding; none at Kokura, as the real ones (decision 1259 §3).
    static let kikugaoka = RealLineDepotSite(
        line: "kitakyushumonorail:KM", english: "Kikugaoka Depot", chinese: "企救丘總合基地",
        junction: (33.819634, 130.877631),
        yard: ((33.819152, 130.879156), (33.821525, 130.880819)),
        sidings: 9, beyond: "企救丘", compact: true
    )

    /// THSR-SALE (decision 993): the High Speed Rail's depot past Nangang,
    /// its north end, on from its track there along the real line's way
    /// east, where the real Nangang sidings (南港留置線)
    /// lie. Its sidings hold the ten sets that stand at the north end
    /// overnight (`tools/real-timetables/extract_thsr_runs.py`), one each.
    static let thsrNangang = RealLineDepotSite(
        line: "thsr_sched:THSR", english: "Nangang Sidings", chinese: "南港留置線",
        junction: (25.053905, 121.612000),
        yard: ((25.054150, 121.615000), (25.054500, 121.619500)),
        sidings: 10, beyond: "南港", compact: true
    )

    /// THSR-SALE (decision 993): the High Speed Rail's Wuri depot
    /// (高鐵烏日基地, landuse way 88380574), beside the line south-east of
    /// Taichung.
    /// Its leads (高鐵烏日基地側線, ways 102655872, 103309102) leave the line
    /// some 1.4 km south of Taichung station, at (24.0988, 120.6147) on
    /// way 199770401, and run south-east to the yard, whose stabling
    /// tracks (ways 88380577, 88380580, 500427290 to 500427305) run from
    /// round 24.0924, 120.6252 to 24.0909, 120.6291 (osmtoday.com's
    /// extract of 2026-11-25). The sets that turn back at Taichung (17 a
    /// day) stand there, not 180 km away at Zuoying.
    static let thsrWuri = RealLineDepotSite(
        line: "thsr_sched:THSR", english: "Wuri Depot", chinese: "烏日基地",
        junction: (24.098800, 120.614700),
        yard: ((24.092400, 120.625200), (24.090900, 120.629100)),
        sidings: 10, beyond: nil, compact: false
    )

    /// Decision 1806: the High Speed Rail's Zuoying Depot (左營機廠,
    /// OpenStreetMap landuse=railway way 118104839), moved off the legacy
    /// south-west crossing onto its real north-east site strictly east of
    /// the THSR mainline (zero TRA crossing, unlocking TRA Xinzuoying's
    /// return to surface). Leaves the east (northbound) track 1.85 km NE of
    /// Zuoying Station — leaving clear train-length separation past its
    /// crossover north of Zuoying's 4-level throat — and stables the thirty
    /// southern overnight sets inside way 118104839.
    static let thsrZuoying = RealLineDepotSite(
        line: "thsr_sched:THSR", english: "Zuoying Depot", chinese: "左營機廠",
        junction: (22.699400, 120.319900),
        yard: ((22.697182, 120.320082), (22.691809, 120.315361)),
        sidings: 30, beyond: nil, compact: true, stablesFor: "左營", standsClearOfItsCrossover: true
    )

    /// Decision 1093: the Yilan Line's north-end depot past Badu, running
    /// south-west along the Western Trunk Line toward Qidu Marshalling Yard
    /// (七堵調車場). Its sidings hold the ten sets standing overnight at
    /// Badu (`tools/real-timetables/extract_yilan_runs.py`), one each.
    static let yilanBadu = RealLineDepotSite(
        line: RealBranchLine.yilanLine, english: "Qidu Yard (Badu)", chinese: "七堵調車場（八堵側）",
        junction: (25.106020, 121.725510),
        yard: ((25.104500, 121.725000), (25.101200, 121.724000)),
        sidings: 12, beyond: "八堵", compact: true
    )

    /// Decision 1093: the Yilan Line's mid-line stabling yard north of
    /// Yilan station, beside the flat ground stretch between Yilan and
    /// Sicheng (clear of the Lanyang River bridge south of Yilan). Holds
    /// the seven sets stabled overnight at Yilan.
    static let yilanDepot = RealLineDepotSite(
        line: RealBranchLine.yilanLine, english: "Yilan Yard", chinese: "宜蘭機務分段",
        junction: (24.770671, 121.761706),
        yard: ((24.770000, 121.764000), (24.766500, 121.764500)),
        sidings: 10, beyond: nil, compact: true
    )

    /// Decision 1093: the Yilan Line's southern stabling yard beside the
    /// flat surface stretch south of Su'aoxin (clear of Dongshan viaduct
    /// to the north and Su'ao Harbor to the east). Holds the five sets
    /// stabled overnight at Su'aoxin.
    static let yilanSuaoxin = RealLineDepotSite(
        line: RealBranchLine.yilanLine, english: "Su'aoxin Yard", chinese: "蘇澳新調車場",
        junction: (24.601497, 121.835010),
        yard: ((24.601200, 121.837200), (24.599000, 121.837500)),
        sidings: 10, beyond: nil, compact: true
    )

    /// Decision 1360: the North-Link Line's Hualien depot (花蓮機務段),
    /// beside the line north of Hualien station, east of it, as the real
    /// one lies (OpenStreetMap, ODbL: its stabling tracks, ways 593232491,
    /// 593232494 and 593232496, from 24.001164, 121.606370 south-west, and
    /// its turntable, way 593232551, at 23.998554, 121.604315). The leads
    /// leave the line 1.33 km north of the station, on the line's drawn
    /// way, so the wye and its crossovers stand clear of Hualien's loops
    /// and the second track's ramp short of them; the yard runs south-west
    /// from the real stabling tracks' north end, parallel to the line and
    /// 130 m east of it all its way, clear of the line's track. Its 16
    /// sidings hold the ten sets that stand at Hualien overnight
    /// (`tools/real-timetables/extract_north_link_runs.py`) with room to
    /// spare, each as long as a fourteen-car train.
    static let hualien = RealLineDepotSite(
        line: RealBranchLine.northLinkLine, english: "Hualien Depot", chinese: "花蓮機務段",
        junction: (24.003697, 121.606057),
        yard: ((24.001164, 121.606370), (23.997709, 121.604689)),
        sidings: 16, beyond: nil, compact: true, stablesFor: "花蓮", sidingCars: 14, standsClearOfItsCrossover: true
    )

    /// Decision 1363: the Taitung Line's Taitung depot (臺東機務分段),
    /// beside the line north of Taitung station, east of it, as the real
    /// one lies (OpenStreetMap, ODbL: its `landuse=railway` area, way
    /// 256661401, from 22.7984 to 22.8047 north and up to 170 m east of
    /// the line, its stabling tracks, ways 598402040, 598402041 and
    /// 598402059 among them, and its turntable, way 598402070, at 22.800352,
    /// 121.123350). The leads leave the line 725 m north of the station,
    /// past Taitung's loops and the second track's ramp, and 1.0 km short
    /// of the Shanli tunnel's portal (way 700495282 from 22.809335,
    /// 121.122751); the yard runs north from 200 m past the junction,
    /// parallel to the line and 130 m east of it, inside the real depot's
    /// ground, clear of the line's track. The yard lies on the first
    /// track's side (``mayLeaveTheFirstTrack``). Its 12 sidings hold the
    /// nine sets that stand at Taitung overnight
    /// (`tools/real-timetables/extract_taitung_runs.py`), with room for the
    /// three of Yuli where its sidings cannot be laid.
    static let taitung = RealLineDepotSite(
        line: RealBranchLine.taitungLine, english: "Taitung Depot", chinese: "臺東機務分段",
        junction: (22.801500, 121.123350),
        yard: ((22.803300, 121.124850), (22.806500, 121.124900)),
        sidings: 12, beyond: nil, compact: true, stablesFor: "臺東", standsClearOfItsCrossover: true
    )

    /// Decision 1363: the Taitung Line's Yuli sidings (玉里留置線), beside
    /// the line south of Yuli station, east of it. The real sidings lie
    /// either side of the main track through the station (OpenStreetMap,
    /// ODbL: ways 646361650, 646361672 and 646361674 among them, from
    /// 23.3367 to 23.3290); the game's leave the line 0.8 km south of the
    /// station, on the double stretch from Dongli, clear of Yuli's loops,
    /// of its turn-back crossover south of it and of the Kecheng bridge
    /// (客城鐵橋, way 681884741, north end 23.322048), and the yard runs
    /// north toward the station, parallel to the line and 110 m east of it,
    /// on the first track's side (``mayLeaveTheFirstTrack``). Its four
    /// sidings hold the three sets that stand at Yuli overnight.
    static let yuli = RealLineDepotSite(
        line: RealBranchLine.taitungLine, english: "Yuli Sidings", chinese: "玉里留置線",
        junction: (23.324500, 121.310600),
        yard: ((23.326000, 121.311900), (23.329000, 121.312280)),
        sidings: 4, beyond: nil, compact: true
    )

    /// Decision 1643: the real depot (OpenStreetMap, ODbL, way 574913676)
    /// is south of Chaozhou on single track. Put its two-way junction on
    /// the surface between the viaducts instead (ways 227649752, 530255710),
    /// with the yard parallel to the tracks on their east side.
    static let chaozhou = RealLineDepotSite(
        line: RealBranchLine.pingtungLine, english: "Chaozhou Depot", chinese: "潮州基地",
        junction: (22.569840, 120.538060),
        yard: ((22.570950, 120.539520), (22.573450, 120.539790)),
        sidings: 12, beyond: nil, compact: true, sidingCars: 12
    )

    /// Decision 1601: the South-Link Line's Fangliao sidings (枋寮留置線),
    /// past Fangliao, the line's west end, where the Pingtung Line runs
    /// on north-west. The real sidings lie inside the station's ground
    /// (OpenStreetMap, ODbL: ways 101917170, 101917171, 101917177,
    /// 798047351 and 1054705378, with the turntable 1054705380, on the
    /// station land 101917164), and its head shunt runs north over the
    /// Beishi Creek bridge (way 101917168, 22.3706 to 22.3710) as far as
    /// 22.3726 (way 1054715526). A single-track line cannot take a depot
    /// between its stations, so the game's leaves past the end
    /// (``beyond``): the junction stands on the real track 5.6 m off way
    /// 101917167, south of the bridge and 0.27 km north-west of the station,
    /// and the yard runs on north-west, parallel to the Pingtung Line
    /// (way 966439376, bearing about -35 degrees) and 57 to 93 m east of
    /// it, where the real head shunt goes. Its six sidings hold the five
    /// sets that stand at Fangliao overnight
    /// (`tools/real-timetables/extract_south_link_runs.py`); the four of
    /// Taitung stand on Taitung's own four tracks, Taitung Depot being
    /// the Taitung Line's (decision 1363).
    static let fangliao = RealLineDepotSite(
        line: RealBranchLine.southLinkLine, english: "Fangliao Sidings", chinese: "枋寮留置線",
        junction: (22.370268, 120.593767),
        yard: ((22.372319, 120.592807), (22.374541, 120.591144)),
        sidings: 6, beyond: "枋寮", compact: true
    )

    /// Decision 1300: JR West's Suita General Rolling Stock Depot
    /// Morinomiya Branch (吹田総合車両所森ノ宮支所, OSM `landuse=railway`
    /// way 360576803), beside the Osaka Loop Line (`jrwest:O`) east of it
    /// between Morinomiya and Osakajokoen (centre 34.685633, 135.534747;
    /// bounds 34.681799..34.689467, 135.533951..135.535543; 32 stabling
    /// tracks >= 140 m, e.g. ways 132622511, 132622510, 132679645,
    /// 132679647, mean ends N 34.687802, 135.534843 to S 34.684142,
    /// 135.534810, length 407.5 m; ODbL 1.0). The real north lead (ways
    /// 132622501 / 132622502) leaves south of Kyobashi and crosses the
    /// Second Neya River; the game's wye leaves on the dry flat ground
    /// stretch between Osakajokoen and Morinomiya so the lead stays clear
    /// of the river and both stations' platforms, laid as a two-bank strip
    /// yard (``RealLineDepotLayout/Strip``) along the real depot east of
    /// the ring, as ``klrt`` is (decision 621). Its 22 sidings hold the
    /// 22 eight-car 323 series sets (LS01–LS22) that run the ring's day
    /// and stand here overnight.
    static let morinomiya = RealLineDepotSite(
        line: "jrwest:O", english: "Morinomiya Depot", chinese: "森ノ宮支所",
        junction: (34.686000, 135.534210),
        yard: ((34.687802, 135.534843), (34.684142, 135.534810)),
        sidings: 22, beyond: nil, compact: true,
        strip: Strip(banks: 2)
    )

    /// Decision 1301: JR Central's Torikai Rolling Stock Depot (鳥飼車両基地,
    /// OSM `landuse=railway` way 85807345, centre 34.778211, 135.573805,
    /// bounds 34.770600..34.785823, 135.564407..135.583202; ODbL 1.0),
    /// north-west of the Tokaido Shinkansen (`tokaidoshinkansen:TK`) in Settsu
    /// between Shin-Osaka and Kyoto, along the dry embankment gap between
    /// viaduct ways 665118963 and 665119177 (clear of Kanzaki, Ai and Yodo
    /// rivers and > 2 km from all conventional railways). Its 1,435 mm yard
    /// tracks (ways 665119051, 665118989, 665119093, 665118928, 665118996,
    /// 665119001, 665119017, 665119003, 665118931, 665118933) run NE parallel
    /// to the main line; its 8 sixteen-car sidings (400 m each) stable the
    /// Tokaido Shinkansen's Shin-Osaka (3) and Kyoto (2) overnight sets plus
    /// spare berths for Shin-Osaka through-service sets.
    static let torikai = RealLineDepotSite(
        line: "tokaidoshinkansen:TK", english: "Torikai Depot", chinese: "鳥飼車輛基地",
        junction: (34.773800, 135.569180),
        yard: ((34.776297, 135.570794), (34.781961, 135.577818)),
        sidings: 8, beyond: nil, compact: false, stablesFor: "新大阪", sidingCars: 16
    )

    /// Decision 1301: JR Central's Osaka Inspection & Maintenance Depot
    /// Shin-Osaka Branch / Hakata-side 4 pull-back sidings (大阪仕業検査車両所
    /// 新大阪支所／博多方引上線, OSM 1,435 mm `service=yard` ways 1021548579–
    /// 1021548582, 428–459 m; ODbL 1.0), west of Shin-Osaka along the Sanyo
    /// Shinkansen (`sanyoshinkansen:SYK`). Placed on the dry north-west side
    /// of the line ~1.06 km SW of Shin-Osaka, clear of Shin-Osaka's platforms
    /// and ramps, Osaka Metro Midosuji Line, Hankyu Kyoto Main Line, JR Kyoto
    /// Line, and strictly separated from JR West's 1,067 mm Miyahara Depot
    /// (way 111469783) on the south side. Its 4 sixteen-car sidings stable
    /// the Sanyo Shinkansen's Shin-Osaka overnight sets (2) with 2 spares.
    static let shinOsakaSidings = RealLineDepotSite(
        line: "sanyoshinkansen:SYK", english: "Shin-Osaka Sidings", chinese: "新大阪引上線",
        junction: (34.728692, 135.484708),
        yard: ((34.731337, 135.484200), (34.728995, 135.477335)),
        sidings: 4, beyond: nil, compact: false, stablesFor: "新大阪", sidingCars: 16
    )

    /// Decision 1303: JR West's Suita General Rolling Stock Depot
    /// Hineno Branch (吹田総合車両所日根野支所, OSM `landuse=railway` way
    /// 360576809, stabling tracks `1..24` ways 157351412..157351441;
    /// ODbL 1.0), south-east of the JR Hanwa Line (`jrwest:R`) between
    /// Hineno and Nagataki (~740 m south-west of Hineno and ~660 m north-east
    /// of Nagataki, well past the Kansai Airport Line bridge turn-off).
    /// Its 18 compact sidings fan away south-east onto the dry yard ground
    /// and stable the 18 intermediate overnight 223/225 series sets.
    static let hineno = RealLineDepotSite(
        line: "jrwest:R", english: "Hineno Depot", chinese: "日根野支所",
        junction: (34.385450, 135.325350),
        yard: ((34.383700, 135.324900), (34.380800, 135.322050)),
        sidings: 18, beyond: nil, compact: true
    )

    // Decision 1333: compact yards beside the two lines, based on
    // OSM railway land 391419537 and 161661566 (ODbL 1.0). Decision 1427:
    // the Hanshin Main Line runs 20 sets, counted by the game's dwell and
    // five minutes at each end (`extract_kansai_runs.GAME_DWELL_LINES`),
    // and the twelve not standing at an end overnight stand here, one
    // siding each; a set the sidings had no room for stood on the main
    // track at a station between, with no run to take it away (the
    // depot's own runs replace the timetable's positioning runs), and the
    // line stood still all day. Decision 1449: its ends' five tracks
    // were counted with it (``endsCountedWithIt``), so the line is not
    // bought without it.
    static let amagasaki = RealLineDepotSite(
        line: "hanshin:HS", english: "Amagasaki Depot", chinese: "尼崎車庫",
        junction: (34.71728, 135.42255),
        yard: ((34.71655, 135.42205), (34.71594, 135.42490)),
        sidings: 12, beyond: nil, compact: true, sidingCars: 8, endsCountedWithIt: true
    )

    /// Decision 1675 (OVERSEAS-TIMETABLE-DEPOT-CONVERGENCE): the Hanshin
    /// Main Line's second depot, its real Ishiyagawa Depot (石屋川車庫)
    /// between Ishiyagawa and Shinzaike, 6 km from Motomachi. With the
    /// Amagasaki Depot alone (23 km from Motomachi) the six trains that
    /// stand overnight between Shinzaike and Kobe-Sannomiya stood in
    /// Amagasaki, and every empty run for a Motomachi departure crossed
    /// most of the line: 12 runs left late in the morning under the
    /// realistic rules, and under the simple ones 3 were not sent and 61
    /// left late. The real yard (OSM railway land 110025493 and its
    /// thirteen stabling tracks, ways 1319830205 to 1319830217, ODbL
    /// 1.0; `tools/rail-depots/README.md`) stands on a viaduct against
    /// the south side of the main tracks; the game's ladder needs room
    /// off the line, so its junction is 250 m west of Ishiyagawa and
    /// its yard runs parallel some 95 m south of the line, 40 to 100 m
    /// south of the real one. Eight sidings (of the real thirteen): the six
    /// overnight trains and two for trains coming off the morning peak
    /// (with six, a full yard sent Amagasaki's empty trains to Motomachi
    /// again, and the simple rules' peak gap there was 6 min longer than
    /// before; seven, eight and ten measured alike).
    static let ishiyagawa = RealLineDepotSite(
        line: "hanshin:HS", english: "Ishiyagawa Depot", chinese: "石屋川車庫",
        junction: (34.712686, 135.247397),
        yard: ((34.711541, 135.246633), (34.710726, 135.243971)),
        sidings: 8, beyond: nil, compact: true
    )

    static let saidaiji = RealLineDepotSite(
        line: "kintetsu:A", english: "Saidaiji Depot", chinese: "西大寺檢車區",
        junction: (34.69220, 135.78600),
        yard: ((34.69010, 135.78580), (34.68680, 135.78565)),
        sidings: 14, beyond: nil, compact: true, stablesFor: "大阪難波"
    )

    /// The real depots line `line` is bought with (decision 535: the
    /// Wenhu Line has one past each end; its continuation, the Ankeng LRT
    /// one past Shuangcheng; decision 556, the Taoyuan Airport MRT two
    /// beside the line; decision 1082, the Kyushu Shinkansen Tomiai and
    /// Sendai beside the line).
    /// The ramp of its crossovers either side of its wye
    /// (``RealLineDepotLayout/marks(at:ramp:)``).
    var rampLength: Double { crossoverRamp ?? HighSpeedDemo.rampLength }

    /// Every depot a line is bought with.
    static let all: [RealLineDepotSite] = [
        sanxia, danhai, muzha, neihu, ankeng, luzhu, qingpu, klrt, beitun, daliao,
        kaohsiungSouth, kaohsiungNorth, shisizhang,
        wongChukHang, siuHoWan, hashimoto, tomiai, sendai, hakataGeneral, kumamotoBefore1082, tomiaiBefore1082, oe, kamiKumamoto, urakami, hotarujaya,
        kagoshimaKotsukyoku, taniyama, kikugaoka, morinomiya, torikai, shinOsakaSidings, hineno, amagasaki, ishiyagawa, saidaiji,
        thsrNangang, thsrWuri, thsrZuoying,
        yilanBadu, yilanDepot, yilanSuaoxin,
        hualien, taitung, yuli, fangliao, chaozhou,
    ]

    /// Decision 1694: the depots laid on their real tracks
    /// (``traced``), each in place of the depot of its line and name in
    /// ``all`` where the laying has them on
    /// (``RealLineLaying/depotsOnRealTracks``).
    static let onRealTracks: [RealLineDepotSite] = [
        chaozhouOnRealTracks, ankengOnRealTracks, daliaoOnRealTracks, beitunOnRealTracks, hakataGeneralOnRealTracks,
        torikaiOnRealTracks, kaohsiungSouthOnRealTracks, kaohsiungNorthOnRealTracks,
        neihuOnRealTracks, muzhaOnRealTracks, danhaiOnRealTracks,
        taitungOnRealTracks, hualienOnRealTracks,
        sanxiaOnRealTracks,
        hinenoOnRealTracks, saidaijiOnRealTracks,
        qingpuOnRealTracks, luzhuOnRealTracks, tomiaiOnRealTracks, sendaiOnRealTracks,
        klrtOnRealTracks, shisizhangOnRealTracks, thsrWuriOnRealTracks, thsrZuoyingOnRealTracks, thsrYanchaoOnRealTracks,
        yilanDepotOnRealTracks, yilanSuaoxinOnRealTracks,
    ]

    /// Decision 1700: those of ``onRealTracks`` every purchase lays, with
    /// the laying's switch off too: a depot past its line's end whose real
    /// lead runs on from the end station, so that every train runs
    /// straight in, measured no worse than the yard of the game's own it
    /// takes the place of. Decision 1714: Daliao's and Beitun's too.
    /// Decision 1730: and Hakata General's, off the Kyushu Shinkansen's
    /// second track, measured no worse under either rules on `main`
    /// since (docs/decisions/1730.md §2). Decision 1740 laid the Wenhu
    /// Line's two, Neihu and Muzha, two and three to a track, and
    /// Danhai's. Decision 1754: those three too, a purchase they are
    /// refused with laid with the line's own yards instead
    /// (``RealLineLaying/laysRealDepots``; docs/decisions/1754.md).
    /// Decision 1990: and Kumamoto General's at Tomiai, measured no worse
    /// under either rules without Sendai Sidings' real tracks beside it
    /// (docs/decisions/1990.md).
    /// Decision 1985: seven more of Taiwan's measured again, none added:
    /// the Red Line's two, the light rail's and Shisizhang run worse under
    /// either rules; the High Speed Rail's three run fewer trains late, but
    /// one more waits for another at once (docs/decisions/1985.md).
    /// Decision 2416: and Hineno's, whose line's timetable now starts and
    /// ends its trains at Hineno station: its real lead opens that way only.
    /// Decision 2548: and the High Speed Rail's three, Wuri, Zuoying and the
    /// Yanchao Main Workshop, which ``all`` has no place for, so it is laid
    /// beside the line's own (docs/decisions/2548.md). Zuoying's and Yanchao's
    /// go together: neither holds the line's southern sets without the other.
    static let boughtOnRealTracks: [RealLineDepotSite] = [
        ankengOnRealTracks, daliaoOnRealTracks, beitunOnRealTracks, hakataGeneralOnRealTracks,
        neihuOnRealTracks, muzhaOnRealTracks, danhaiOnRealTracks, tomiaiOnRealTracks,
        hinenoOnRealTracks,
        thsrWuriOnRealTracks, thsrZuoyingOnRealTracks, thsrYanchaoOnRealTracks,
    ]

    /// Decision 1858: those of ``boughtOnRealTracks`` laid only where the
    /// world has block sections. Their real tracks stand several trains to
    /// a track behind one shared lead, and without block sections a train
    /// holds its whole way, so only one at a time runs in or out and the
    /// morning's runs leave late; there the line has its own yard
    /// (``all``), a track to each train.
    static let onRealTracksWithBlockSectionsOnly: Set<String> = ["內湖機廠", "木柵機廠", "淡海機廠"]

    /// The depots a purchase of the line whose runs are `line` lays: those
    /// of ``boughtOnRealTracks`` (`onRealTracks`, of ``onRealTracks``) in
    /// place of their own in ``all``, and after them those of them ``all`` has
    /// no place for (decision 2548: the High Speed Rail's Yanchao Main
    /// Workshop). Without the world's `blockSections`, those of
    /// ``onRealTracksWithBlockSectionsOnly`` stay their own unless
    /// `onRealTracks` asks for them. A depot added to a line bought before it had
    /// one (``RealLineDepotAddition``) is still ``sites(of:onRealTracks:)``'s:
    /// that line's track past its end is not the real one's.
    static func bought(with line: String, onRealTracks: Bool, blockSections: Bool = true) -> [RealLineDepotSite] {
        let laid = onRealTracks ? Self.onRealTracks : boughtOnRealTracks.filter {
            blockSections || !onRealTracksWithBlockSectionsOnly.contains($0.chinese)
        }
        let base = all.filter { $0.line == line }.map { site in
            laid.first { $0.line == site.line && $0.chinese == site.chinese } ?? site
        }
        let existing = Set(base.map(\.chinese))
        return base + laid.filter { $0.line == line && !existing.contains($0.chinese) }
    }

    /// The depots the line whose runs are `line` is bought with;
    /// `onRealTracks`, those of ``onRealTracks`` in place of their own, plus
    /// any real-only depots declared in ``onRealTracks``.
    static func sites(of line: String, onRealTracks: Bool = false) -> [RealLineDepotSite] {
        let base = all.filter { $0.line == line }.map { site in
            guard onRealTracks else { return site }
            return Self.onRealTracks.first { $0.line == site.line && $0.chinese == site.chinese } ?? site
        }
        guard onRealTracks else { return base }
        let existing = Set(base.map(\.chinese))
        return base + Self.onRealTracks.filter { $0.line == line && !existing.contains($0.chinese) }
    }

    /// Decision 556: whether its sidings fan out away from the line, not
    /// toward its junction: the Taoyuan Airport MRT's yards run almost
    /// alongside it, and fanned toward the junction the Qingpu yard's
    /// crossed the line's own track. Decision 1301: Kansai's Shinkansen
    /// yards (`torikai` and `shinOsakaSidings`) also run parallel north-west
    /// of their main lines and fan away from the main line (keeping clear of
    /// the main line and of 1,067 mm Miyahara Depot to the south).
    var fansAwayFromLine: Bool { line == RealBranchLine.pingtungLine || line == "tymc:A" || line == "tokaidoshinkansen:TK" || line == "sanyoshinkansen:SYK" || line == "jrwest:R" || line == "hanshin:HS" || line == "kintetsu:A" || chinese == "左營機廠" }

    /// Decision 829: whether its wye may leave the line's first track,
    /// where its yard lies on that side of the line; the depots of before
    /// are laid only on the second track's side, as they were.
    /// THSR-SALE (decision 993): and the High Speed Rail's Wuri depot,
    /// east of the line.
    /// Decision 1030 / 1082: and Tomiai's (east) and Sendai's (west) on the
    /// Kyushu Shinkansen.
    /// KS-OLD-SAVE-SOUTH: and Tomiai's of the old map's Kumamoto to
    /// Shin-Minamata, as decision 1030 had it.
    /// Decision 1041: and the Ōe depot, north of Line A.
    /// Decision 1102: and the Urakami depot, west of Route 1.
    /// Decision 1093: and the Yilan Line's yards at Yilan and Su'aoxin,
    /// east of the line.
    var mayLeaveTheFirstTrack: Bool {
        line.hasPrefix("hkmtr:") || line == "thsr_sched:THSR" || line == "kyushushinkansen:KS"
            || line == RealBranchLine.kyushuShinkansenToShinMinamata || line == "kumamotocity:A" || line == "nagasakitram:1"
            || line == RealBranchLine.yilanLine || line == RealBranchLine.pingtungLine || line == "kintetsu:A"
            || line == "krtc:KR" || line == "trtc:Y"
            // Decision 1363: the Taitung depot and the Yuli sidings, east
            // of the line, on its first track's side going up it from
            // Taitung.
            || line == RealBranchLine.taitungLine
    }

    func name(in language: DisplayLanguage) -> String {
        switch line {
        case "hanshin:HS":
            english == "Ishiyagawa Depot" ? language.text("Ishiyagawa Depot", "石屋川車庫") : language.text("Amagasaki Depot", "尼崎車庫")
        case "kintetsu:A": language.text("Saidaiji Depot", "西大寺檢車區")
        // Decision 1360: written out, so its Japanese is in the table.
        case RealBranchLine.northLinkLine: language.text("Hualien Depot", "花蓮機務段")
        // Decision 1363: the Taitung Line's two, written out alike.
        case RealBranchLine.taitungLine:
            english == "Yuli Sidings" ? language.text("Yuli Sidings", "玉里留置線") : language.text("Taitung Depot", "臺東機務分段")
        // Decision 1601: the South-Link Line's, written out alike.
        case RealBranchLine.southLinkLine: language.text("Fangliao Sidings", "枋寮留置線")
        case RealBranchLine.pingtungLine: language.text("Chaozhou Depot", "潮州基地")
        // Decision 2548: the High Speed Rail's four, written out alike.
        case RealBranchLine.taiwanHighSpeedRail:
            switch english {
            case "Nangang Sidings": language.text("Nangang Sidings", "南港留置線")
            case "Wuri Depot": language.text("Wuri Depot", "烏日基地")
            case "Yanchao Main Workshop": language.text("Yanchao Main Workshop", "燕巢總機廠")
            default: language.text("Zuoying Depot", "左營機廠")
            }
        default: language.text(english, chinese)
        }
    }
}

/// How a depot's track lies along a double line's path, `j` along it where
/// the leads leave.
enum RealLineDepotLayout {
    static let metre = RealLineAcquisition.metre
    /// How far along the line each arm of the wye runs, and how far off it
    /// the wye's foot stands.
    static let armReach = 70 * metre
    /// The lead's grade down to the yard: under GameCore's 4 %.
    /// TRACK-GRADE-CAP (decision 1045, later): the steepest a depot's
    /// lead and wye may climb, steeper than a main line's 2.5 %: a short
    /// track a train takes slowly in and out of the yard, under the 3.5 %
    /// Japan's technical standard allows a line only electric trains run
    /// on, and a yard kept near the ground at a real depot's place.
    static let grade = 0.03
    /// Decision 1767: how far from a depot's platforms its own ``grade``
    /// holds, the placement audit's reach (R4); beyond it a depot's track
    /// keeps its line's ruling grade.
    static let depotGradeReach = 800 * metre
    /// TRACK-GRADE-CAP: how far within ``grade`` of a node's height
    /// another may stand `over` away: a unit less, for the rounding of
    /// both heights to whole units (a 15 m lead was 30.3 ‰).
    static func climb(over distance: Double, limit: Double = grade) -> Double { max(0, limit * distance - 1) }
    /// Decision 549 (continued): how much further along its way a yard
    /// may move for its lead to climb clear over water.
    static let furthestYardShift = 240 * metre
    /// How far a wye's arm's curve runs on along each of its ends' ways.
    static let armHandle = 0.55 * armReach
    /// Decision 1846: how long a wye's arm is along its track, from its
    /// turnout at `point`, leaving it along `way`, to the wye's foot,
    /// arriving along `lead`: its curve in sixteen straights, a touch
    /// shorter than the track.
    static func armLength(from point: WorldVector, leaving way: WorldVector, to foot: WorldVector, arriving lead: WorldVector) -> Double {
        let out = point + way * armHandle, back = foot - lead * armHandle
        let points = (0...16).map { step -> WorldVector in
            let t = Double(step) / 16, u = 1 - t
            return point * (u * u * u) + out * (3 * u * u * t) + back * (3 * u * t * t) + foot * (t * t * t)
        }
        return zip(points, points.dropFirst()).reduce(0) { $0 + ($1.1 - $1.0).length }
    }
    /// Straight between a crossover and a turnout of the wye.
    static let gap = RealWorldDemo.shortestEdge

    /// The main track's nodes: the crossover to the first track before the
    /// wye (two), the wye's arms, the crossover from the first track after
    /// it (two), in order along the path.
    /// Decision 1119: `ramp` the crossovers' (``RealLineDepotSite/crossoverRamp``).
    static func marks(at j: Double, ramp: Double = HighSpeedDemo.rampLength) -> [Double] {
        return [j - gap - ramp, j - gap, j, j + 2 * armReach, j + 2 * armReach + gap, j + 2 * armReach + gap + ramp]
    }

    /// Decision 2386: a station by a depot's turnouts, along the line: its
    /// whole stretch, its platforms', and its loops (from where each leaves
    /// the line to where it rejoins it, on which side and off which track).
    struct Throat {
        let span: ClosedRange<Double>, platforms: ClosedRange<Double>
        let loops: [(a: Double, b: Double, offset: Double, onSecond: Bool)]
    }

    /// Decision 2386: those marks for a lead that leaves the line at `j` on
    /// its `side` (above 0 the first track's), clear of `stations`; `nil`
    /// where they are not. A station's whole stretch is kept clear, but where
    /// its loops all lie on the other side of the line from the lead (Hineno's
    /// two, for the airport line: they made its stretch 106 m longer toward
    /// the depot, over the crossover beside the real switch, and no depot was
    /// laid) only its platforms are, with a whole edge between the marks and
    /// where a loop joins the line. An end of a crossover nearer than that is
    /// moved onto the loop's own, away from the switch, and shares its node.
    /// With `further` (``RealLineDepotSite/farCrossoverFurther``) the
    /// crossover past the switch that much further from it.
    static func marks(at j: Double, ramp: Double = HighSpeedDemo.rampLength, side: Double, clearOf stations: [Throat], further: Double = 0) -> [Double]? {
        var marks = marks(at: j, ramp: ramp)
        if further > 0 {
            for index in [4, 5] { marks[index] += further }
            // Nothing of a real lead is past its switch: next to the crossover.
            marks[3] = marks[4] - gap
        }
        for station in stations where station.span.overlaps(marks[0]...marks[marks.count - 1]) {
            guard !station.loops.isEmpty, station.loops.allSatisfy({ $0.onSecond == (side > 0) && $0.offset * side < 0 }) else { return nil }
            let joins = station.loops.flatMap { [$0.a, $0.b] }
            for index in marks.indices where index < 2 || index > 3 {
                let mark = marks[index]
                marks[index] = joins.filter { abs($0 - mark) < gap && abs($0 - j) >= abs(mark - j) }.min { abs($0 - mark) < abs($1 - mark) } ?? mark
            }
            let margin = RealWorldDemo.platformMargin
            guard !((station.platforms.lowerBound - margin)...(station.platforms.upperBound + margin)).overlaps(marks[0]...marks[marks.count - 1]),
                  zip(marks, marks.dropFirst()).allSatisfy({ $1 - $0 >= gap }),
                  marks.allSatisfy({ mark in joins.allSatisfy { $0 == mark || abs($0 - mark) >= gap } }) else { return nil }
        }
        return marks
    }

    /// How a yard's sidings leave the lead: siding 0 is the lead straight
    /// on, and each other siding leaves the one inside it on its side
    /// (`parent`) `turnout` along the yard, `reach` before it is
    /// `offset` sidings' spacing off the lead.
    struct Ladder {
        let reach: Double
        let straight: Double
        let bothSides: Bool

        /// As the depot tool lays them (``DepotYard``): all to one side.
        static let depotTool = Ladder(reach: Double(DepotYard.reach), straight: Double(DepotYard.straight), bothSides: false)
        /// Decision 489: a light rail's, either side in turn, on turnouts
        /// 25 m long (a curve of some 30 m radius) 15 m apart.
        static let lightRail = Ladder(reach: 25 * metre, straight: 15 * metre, bothSides: true)

        func offset(_ k: Int) -> Int {
            guard bothSides else { return k }
            return k % 2 == 1 ? (k + 1) / 2 : -(k / 2)
        }

        func parent(_ k: Int) -> Int {
            guard bothSides else { return k - 1 }
            return k <= 2 ? 0 : k - 2
        }

        func turnout(_ k: Int) -> Double {
            let level = Double(abs(offset(k)))
            // The second side's turnouts a straight after the first's.
            let first = offset(k) < 0 ? 2 * straight : straight
            return first + (level - 1) * (reach + straight)
        }
    }
}

extension RealLineAcquisition {
    /// Decision 479: a depot bought with the line, its sidings among the
    /// pieces: its name, where it stands, and the start of each siding's
    /// platform, `length` long.
    public struct Depot: Hashable, Sendable, Codable {
        public let name: String
        public let at: PlanPoint
        public let platforms: [PieceAt]
        public let length: Int64
        /// Decision 1740: each siding's platform's own length, where its
        /// trains stand one behind another along it (a tandem depot's,
        /// ``RealLineDepotSite/tandem``); `nil`: every one `length` long,
        /// a train's, as the depots of before (and in the logs of before).
        public var lengths: [Int64]? = nil

        /// Decision 1740: platform `index`'s length.
        func length(of index: Int) -> Int64 { lengths?[index] ?? length }

        /// Decision 1740: where its trains `train` long (`Train.length`)
        /// stand overnight: each platform's start and the slot along it
        /// (decision 1725, `GameWorld.stablingSlots(platform:length:)`),
        /// every platform's slot 0 (at its far end) first, then every
        /// one's slot 1 and on, so the trains a depot has fewer of than
        /// room spread one to a siding. A depot of before: each platform
        /// once, with no slot.
        func berths(train: Int64) -> [(at: PieceAt, slot: Int?)] {
            guard let lengths else { return platforms.map { ($0, nil) } }
            let slots = lengths.map { GameWorld.stablingSlots(platform: $0, length: train) }
            return (0..<(slots.max() ?? 0)).flatMap { slot in
                platforms.indices.filter { slot < slots[$0] }.map { (platforms[$0], slot) }
            }
        }
    }
}

extension RealLineDepotLayout {
    /// The depot's pieces, from piece `first` on, and the depot: the wye
    /// off the second track (piece 1) at `marks[2]` and `marks[3]` (see
    /// ``marks(at:ramp:)``), its foot the arms' reach off the line between
    /// them, the lead from there down to the real yard, and the sidings
    /// fanning out along it, each with a platform `length` long at the
    /// same place. `nil` where the lead cannot get down at its grade.
    ///
    /// Decision 829: with `onFirst`, off the first track (piece 0, the
    /// plan given as `second`), its foot on that track's side of the line.
    /// Decision 1363: `secondPiece` the piece of the stretch of the second
    /// track it stands beside, on a line of more than one (piece 1 on
    /// every line of one).
    static func lay(
        _ site: RealLineDepotSite, points: [WorldVector], along path: WorldPath, at j: Double, second: RealWorldDemo.TrackPlan,
        onFirst: Bool = false, secondPiece: Int = 1, quad: QuadLead? = nil, marks: [(main: Int, second: Int)], first: Int, length: Int64,
        lineGrade: Double = RealWorldDemo.rulingGrade, ground: (WorldVector) -> Double,
        water: (WorldVector) -> Bool = { _ in false }, in language: DisplayLanguage
    ) -> (pieces: [RealLineAcquisition.Piece], depot: RealLineAcquisition.Depot)? {
        guard marks.count == 6, points.count == 3, site.sidings > 0 else { return nil }
        // Decision 1307: on a four-track line, off the outermost track of
        // the depot's lane on the yard's side (`second` its plan, beside
        // the first at each of its nodes).
        func node(_ mark: (main: Int, second: Int)) -> (point: WorldVector, direction: WorldVector, height: Int64) {
            let index = onFirst || quad != nil ? mark.main : mark.second
            return (WorldVector(second.nodes[index].point), second.nodes[index].direction.unit, second.heights[index])
        }
        func at(_ mark: (main: Int, second: Int)) -> RealLineAcquisition.NodeAt {
            if let quad { return RealLineAcquisition.NodeAt(piece: quad.piece, node: mark.main) }
            return RealLineAcquisition.NodeAt(piece: onFirst ? 0 : secondPiece, node: onFirst ? mark.main : mark.second)
        }
        let up = node(marks[2]), down = node(marks[3])
        let middle = j + armReach
        let foot = path.point(at: middle) + path.tangent(at: middle).normal * Self.footOffset(onFirst: onFirst, quad: quad)
        let lead = (points[1] - foot).unit
        // The foot's height within the grade of both turnouts, as near
        // the ground as that lets it (the chord, shorter than the track,
        // keeps the grade under); the yard's as ``yard`` sets it.
        // The Red Line's long approaches extend outside both yards.
        // Keep their turnout arms within the main line's ruling grade.
        // Decision 1767: so does a wye farther than ``depotGradeReach``
        // from the middle of its yard's platforms (Tomiai's, 2.2 km up its
        // 1.4 km lead: its arm fell 28 ‰ on the Kyushu Shinkansen's 25 ‰),
        // at the line's ruling grade (`lineGrade`). Where the ground lies
        // within it, the foot stands where it did.
        let (start, far) = extent(of: site, length: length)
        let platforms = points[1] + (points[2] - points[1]).unit * ((start + far) / 2)
        func footHeight(_ armGrade: Double) -> Int64? {
            let arms = [(from: up, over: (foot - up.point).length), (from: down, over: (foot - down.point).length)]
            let low = arms.map { Double($0.from.height) - climb(over: $0.over, limit: armGrade) }.max()!
            let high = arms.map { Double($0.from.height) + climb(over: $0.over, limit: armGrade) }.min()!
            guard low <= high else { return nil }
            return Int64(max(low, min(high, ground(foot))).rounded())
        }
        // Decision 1846: and only where an arm laid at the depot's grade is
        // over the line's along its track, which turns and so is longer
        // than its chord: Tomiai's fell 2.9 m in 106 m, Siu Ho Wan's, 900 m
        // from its platforms, in 122 m, 24 ‰ on the Tung Chung Line's 25,
        // and its foot had been laid half a metre higher for nothing.
        func isOverLineGrade(_ height: Int64) -> Bool {
            [(up, up.direction), (down, down.direction.reversed)].contains { node, way in
                abs(Double(height - node.height)) > lineGrade * armLength(from: node.point, leaving: way, to: foot, arriving: lead)
            }
        }
        let isFar = (foot - platforms).length > depotGradeReach
        var laidHeight = footHeight(site.line == "krtc:KR" ? min(grade, lineGrade) : grade)
        if isFar, laidHeight.map(isOverLineGrade) ?? true { laidHeight = footHeight(min(grade, lineGrade)) }
        guard let footHeight = laidHeight else { return nil }

        // The wye: an arm leaving the second track along the line from
        // each turnout, both reaching the foot along the lead.
        let handle = armHandle
        let footNode = RealLineAcquisition.NodeAt(piece: first, node: 1)
        let pieces = [
            piece(
                [coordinate(up.point, up.height), coordinate(foot, footHeight)],
                [cubic(up.point, leaving: up.direction, foot, arriving: lead, handle: handle)],
                start: at(marks[2])
            ),
            piece(
                [coordinate(down.point, down.height), coordinate(foot, footHeight)],
                [cubic(down.point, leaving: down.direction.reversed, foot, arriving: lead, handle: handle)],
                start: at(marks[3]), end: footNode
            ),
        ]
        guard let laid = yard(
            site, points: points, foot: foot, height: footHeight, at: footNode, leaving: lead,
            toward: site.fansAwayFromLine ? path.point(at: path.nearest(points[1]).along) - points[1] : path.tangent(at: j),
            first: first + pieces.count, length: length, ground: ground, water: water, in: language
        ) else { return nil }
        return (pieces + laid.pieces, laid.depot)
    }

    /// Decision 1307: the track of a four-track line a depot's wye
    /// leaves: its piece and how far it stands from the line's way.
    struct QuadLead: Hashable, Sendable {
        let piece: Int
        let offset: Double
    }

    /// Decision 1307: the track of the four-track line `spec` a depot's
    /// wye leaves, on the yard's side (`onFirst`, the right, as the
    /// first track is; else the left): its lane's
    /// (``QuadTrackSpec/depotLane``) track there, which must be the
    /// outermost between the stations, a lead crossing no other track.
    /// Its piece is `pieces`' for that lane and way; `nil` where the lane
    /// is not outermost on that side or has no piece.
    static func quadLead(of spec: QuadTrackSpec, onFirst: Bool, pieces: [QuadTrackLaying.Track: Int]) -> QuadLead? {
        let tracks = spec.plain.tracks
        guard let outer = onFirst ? tracks.max(by: { $0.offset < $1.offset }) : tracks.min(by: { $0.offset < $1.offset }),
              outer.lane == spec.depotLane, let piece = pieces[QuadTrackLaying.Track(lane: outer.lane, up: outer.up)] else { return nil }
        return QuadLead(piece: piece, offset: outer.offset)
    }

    /// How far a depot's wye's foot stands from the line's way: the
    /// arms' reach past the first track (`onFirst`) or the second; on a
    /// four-track line (decision 1307), past the track it leaves
    /// (``quadLead(of:onFirst:pieces:)``), outward.
    static func footOffset(onFirst: Bool, quad: QuadLead? = nil) -> Double {
        if let quad { return quad.offset + (quad.offset >= 0 ? armReach : -armReach) }
        return onFirst ? armReach : -HighSpeedDemo.trackOffset - armReach
    }

    /// Where along a yard of `site` its platforms `length` long start and
    /// end: past the outermost siding's bend, clear of its node.
    static func extent(of site: RealLineDepotSite, length: Int64) -> (start: Double, far: Double) {
        let count = site.sidings
        let ladder = site.compact ? Ladder.lightRail : Ladder.depotTool
        let start = (count > 1 ? (1..<count).map { ladder.turnout($0) + ladder.reach }.max()! : ladder.straight) + RealWorldDemo.platformMargin
        return (start, start + Double(length) + RealWorldDemo.platformMargin)
    }

    /// Decision 549 (continued): the ground a yard of `site` laid past a
    /// line's end (``lay(_:beyond:first:length:ground:water:in:)``) may
    /// stand on, every `step` either side of the real yard's way
    /// (`points`, ``RealLineDepotSite``'s junction and yard) from `back`
    /// short of its near end, as far as it may be moved along it: the
    /// offer reads it in before it lays the yard, which otherwise reads
    /// no ground (and no height over the water) past the real yard.
    /// Decision 602: a fanned yard's, from `throat`, the real stabling
    /// tracks' way, either side as wide as its wider side.
    static func groundSamples(beyond points: [WorldVector], site: RealLineDepotSite, length: Int64, back: Double, step: Double, throat: WorldVector? = nil) -> [PlanPoint] {
        guard site.beyond != nil else { return [] }
        if site.fan != nil, let throat, points.count == 3 {
            let way = (points[2] - points[1]).unit, origin = throat - way * back
            let along = back + Fan.ramp + Fan.extent(of: site, length: length).far
            let sides = Fan.sides(of: site)
            let across = Double(max(sides.toward, sides.away) + 1) * Fan.spacing
            return (0...Int(along / step)).flatMap { a in
                (-Int(across / step) - 1...Int(across / step) + 1).map { c in
                    (origin + way * (Double(a) * step) + way.normal * (Double(c) * step)).plan
                }
            }
        }
        return groundSamples(of: points, site: site, length: length, back: back, step: step)
    }

    /// Decision 556: ``groundSamples(beyond:site:length:back:step:)`` of
    /// a yard beside the line too, its ladder fanning either way.
    static func groundSamples(of points: [WorldVector], site: RealLineDepotSite, length: Int64, back: Double, step: Double) -> [PlanPoint] {
        guard points.count == 3 else { return [] }
        let ladder = site.compact ? Ladder.lightRail : Ladder.depotTool
        let way = (points[2] - points[1]).unit, origin = points[1] - way * back
        let along = back + ladder.straight + furthestYardShift + extent(of: site, length: length).far
        let widest = (0..<max(1, site.sidings)).map { abs(ladder.offset($0)) }.max() ?? 0
        let across = Double(widest + 1) * Double(DepotYard.spacing)
        return (0...Int(along / step)).flatMap { a in
            (-Int(across / step) - 1...Int(across / step) + 1).map { c in
                (origin + way * (Double(a) * step) + way.normal * (Double(c) * step)).plan
            }
        }
    }

    /// Decision 489: the depot's pieces, from piece `first` on, and the
    /// depot, its yard straight on from the line's end node `end` (its
    /// point, height and the line's way there, out past the end, which
    /// the line has turned into the real yard's).
    /// Decision 602: a site with a ``RealLineDepotSite/fan`` is fanned
    /// out from the end, most of its sidings toward `shed`.
    static func lay(
        _ site: RealLineDepotSite, beyond end: (at: RealLineAcquisition.NodeAt, point: WorldVector, height: Int64, way: WorldVector),
        shed: WorldVector? = nil, first: Int, length: Int64, ground: (WorldVector) -> Double, water: (WorldVector) -> Bool = { _ in false },
        in language: DisplayLanguage
    ) -> (pieces: [RealLineAcquisition.Piece], depot: RealLineAcquisition.Depot)? {
        guard site.sidings > 0 else { return nil }
        if site.fan != nil, let shed {
            return fanned(site, from: end, shed: shed, first: first, length: length, ground: ground, water: water, in: language)
        }
        let ladder = site.compact ? Ladder.lightRail : Ladder.depotTool
        let yard = end.point + end.way * ladder.straight
        return self.yard(
            site, points: [end.point, yard, yard + end.way * ladder.reach], foot: end.point, height: end.height, at: end.at, leaving: end.way,
            toward: end.way, first: first, length: length, ground: ground, water: water, in: language
        )
    }

    /// The lead from `foot` (its height, its node `at`), leaving it along
    /// `leaving`, down to the real yard, and the sidings fanning out along
    /// it toward the side `toward` (the line's way at the junction) points
    /// away from, each with a platform `length` long at the same place:
    /// pieces from `first` on, and the depot.
    private static func yard(
        _ site: RealLineDepotSite, points: [WorldVector], foot: WorldVector, height footHeight: Int64, at footNode: RealLineAcquisition.NodeAt,
        leaving lead: WorldVector, toward: WorldVector, first: Int, length: Int64, ground: (WorldVector) -> Double,
        water: (WorldVector) -> Bool, in language: DisplayLanguage
    ) -> (pieces: [RealLineAcquisition.Piece], depot: RealLineAcquisition.Depot)? {
        let way = (points[2] - points[1]).unit
        let count = site.sidings
        let ladder = site.compact ? Ladder.lightRail : Ladder.depotTool
        let spacing = Double(DepotYard.spacing), reach = ladder.reach
        // The sidings fan out toward the junction.
        let fan = way.normal.dot(toward) < 0 ? way.normal : way.normal.reversed
        let (start, far) = extent(of: site, length: length)
        // The yard within the grade of the foot, as near the ground as
        // that lets it. Decision 549 (continued): and clear over any water
        // under its lead and sidings, as the line's own track is
        // (``TrackRise/waterClearance``), the yard moved on along its way,
        // a lead's length at a time, until the lead's grade reaches that
        // high; where no place within ``furthestYardShift`` does, where it
        // was (and GameCore refuses the track over the water). The Muzha
        // depot's sidings cross the Jingmei River.
        func placed(_ shift: Double) -> (yard: WorldVector, height: Double, clear: Bool) {
            let yard = points[1] + way * shift
            let reach = Self.climb(over: (yard - foot).length)
            let low = Double(footHeight) - reach, high = Double(footHeight) + reach
            let step = TrackRise.spacing
            let ends = [(foot, yard)] + (0..<count).map { siding in
                (0...1).map { yard + way * (Double($0) * far) + fan * (Double(ladder.offset(siding)) * spacing) }
            }.map { ($0[0], $0[1]) }
            let wet = ends.flatMap { a, b in
                (0...Int((b - a).length / step)).map { a + (b - a).unit * (Double($0) * step) }
            }.filter(water)
            let needed = wet.map { ground($0) + TrackRise.waterClearance }.max() ?? -.infinity
            let height = max(low, min(high, max(ground(yard), needed)))
            return (yard, height, height >= needed)
        }
        var chosen = placed(0)
        for shift in stride(from: TrackRise.spacing, through: Self.furthestYardShift, by: TrackRise.spacing) where !chosen.clear {
            let moved = placed(shift)
            if moved.clear { chosen = moved }
        }
        let yard = chosen.yard, yardHeight = Int64(chosen.height.rounded())
        func at(_ distance: Double, _ siding: Int) -> WorldVector { yard + way * distance + fan * (Double(ladder.offset(siding)) * spacing) }

        // The sidings leaving each one, in order along it.
        let children = (0..<count).map { k in (1..<max(1, count)).filter { ladder.parent($0) == k } }

        // The lead and the first siding straight on from it; each other
        // siding off the one inside it, as `ladder` lays them.
        let third = (yard - foot).length / 3
        var pieces: [RealLineAcquisition.Piece] = []
        var sidingStarts: [RealLineAcquisition.PieceAt] = []
        // Where each siding's turnout stands on the siding it leaves.
        var branches: [Int: RealLineAcquisition.NodeAt] = [:]
        for siding in 0..<count {
            var points: [WorldCoordinate], curves: [TrackCurve], from: RealLineAcquisition.NodeAt, before: Double
            if siding == 0 {
                points = [coordinate(foot, footHeight), coordinate(yard, yardHeight)]
                curves = [cubic(foot, leaving: lead, yard, arriving: way, handle: third)]
                from = footNode
                before = (yard - foot).length
            } else {
                let turnout = ladder.turnout(siding)
                let branch = at(turnout, ladder.parent(siding)), bend = at(turnout + reach, siding)
                let scale = 4_096.0
                let tangent = PlanVector(dx: Int64((way.x * scale).rounded()), dy: Int64((way.y * scale).rounded()))
                guard let curve = NetworkBuilding.curve(from: branch.plan, leaving: tangent, to: bend.plan, leaving: tangent.reversed),
                      let node = branches[siding] else { return nil }
                points = [coordinate(branch, yardHeight), coordinate(bend, yardHeight)]
                curves = [curve]
                from = node
                before = (bend - branch).length - (turnout + reach)
            }
            for child in children[siding] {
                branches[child] = RealLineAcquisition.NodeAt(piece: first + siding, node: points.count)
                points.append(coordinate(at(ladder.turnout(child), siding), yardHeight))
                curves.append(.straight)
            }
            points.append(coordinate(at(far, siding), yardHeight))
            curves.append(.straight)
            pieces.append(piece(points, curves, start: from))
            sidingStarts.append(RealLineAcquisition.PieceAt(piece: first + siding, distance: before + start))
        }
        let offsets = (0..<count).map(ladder.offset)
        let station = at((start + far) / 2, 0) + fan * (Double(offsets.max()! + offsets.min()!) * spacing / 2)
        return (pieces, RealLineAcquisition.Depot(name: site.name(in: language), at: station.plan, platforms: sidingStarts, length: length))
    }

    /// Decision 602: a fanned yard's shape. The lead runs on `ramp` from
    /// the line's end (its grade takes the yard toward the ground), then
    /// sidings leave it: on each side the first by an S-curve `firstReach`
    /// long, `firstAfter` along, and the rest off a ladder track that turns
    /// out `angle` on curves of `radius`, each siding curving back off it
    /// into the yard's way; the second side's turnouts `sideGap` after the
    /// first's. All the sidings' platforms stand side by side past the
    /// last curve, as the real stabling tracks do.
    enum Fan {
        static let ramp = 30 * metre
        static let radius = 30 * metre
        static let angle = Double.pi / 6
        static let firstAfter = 8 * metre
        static let firstReach = 30 * metre
        static let sideGap = 16 * metre
        static let spacing = Double(DepotYard.spacing)

        /// How far a curve off the ladder (or onto it) runs along the
        /// yard, and how far it moves across it.
        static var arcAlong: Double { radius * sin(angle) }
        static var arcAcross: Double { radius * (1 - cos(angle)) }

        /// How many sidings each side, the one straight on not counted:
        /// toward the real stabling tracks and away.
        static func sides(of site: RealLineDepotSite) -> (toward: Int, away: Int) {
            let toward = min(max(site.fan?.towardShed ?? 0, 0), max(site.sidings - 1, 0))
            return (toward, max(site.sidings - 1 - toward, 0))
        }

        /// Where along the yard, from the ramp's end, siding `k` (from 1)
        /// of a side whose turnouts start `g` along leaves its ladder.
        static func ladderTurnout(_ k: Int, from g: Double) -> Double {
            g + arcAlong + (spacing * Double(k) - 2 * arcAcross) / tan(angle)
        }

        /// Where along the yard, from the ramp's end, the curves of a side
        /// with `count` sidings starting `g` along end.
        static func lastCurve(_ count: Int, from g: Double) -> Double {
            switch count {
            case 0: g
            case 1: g + firstAfter + firstReach
            default: ladderTurnout(count, from: g) + arcAlong
            }
        }

        /// The platforms' start and the sidings' far end, along the yard
        /// from the ramp's end.
        static func extent(of site: RealLineDepotSite, length: Int64) -> (start: Double, far: Double) {
            let (toward, away) = sides(of: site)
            let (first, second) = toward >= away ? (toward, away) : (away, toward)
            let start = max(lastCurve(first, from: 0), lastCurve(second, from: sideGap), sideGap + firstAfter) + RealWorldDemo.platformMargin
            return (start, start + Double(length) + RealWorldDemo.platformMargin)
        }

        /// The lead from the line's end at `junction`, leaving it along
        /// `way`, through the real leads (`leads`) to `throat`, arriving
        /// there along the yard's way `yardWay`: a smooth curve through
        /// them, every 4 m or so.
        static func lead(from junction: WorldVector, leaving way: WorldVector, through leads: [WorldVector], to throat: WorldVector, yardWay: WorldVector) -> [WorldVector] {
            let approach = throat - yardWay * (20 * metre)
            let points = [junction] + leads + [approach, throat]
            let tangents = points.indices.map { index -> WorldVector in
                if index == 0 { return way.unit }
                if index >= points.count - 2 { return yardWay.unit }
                return (points[index + 1] - points[index - 1]).unit
            }
            var curve: [WorldVector] = []
            for index in points.indices.dropLast() {
                let a = points[index], b = points[index + 1], chord = (b - a).length
                let steps = max(2, Int((chord / (4 * metre)).rounded(.up)))
                let ta = tangents[index] * chord, tb = tangents[index + 1] * chord
                for step in 1...steps {
                    let t = Double(step) / Double(steps), t2 = t * t, t3 = t2 * t
                    let h00 = 2 * t3 - 3 * t2 + 1, h10 = t3 - 2 * t2 + t, h01 = -2 * t3 + 3 * t2, h11 = t3 - t2
                    curve.append(a * h00 + ta * h10 + b * h01 + tb * h11)
                }
            }
            return [junction] + curve
        }
    }

    /// Decision 602: the depot's pieces, from piece `first` on, and the
    /// depot, its yard fanned out (``Fan``) from the line's end node `end`
    /// along its way there, most of its sidings toward `shed` (the middle
    /// of the real stabling tracks).
    private static func fanned(
        _ site: RealLineDepotSite, from end: (at: RealLineAcquisition.NodeAt, point: WorldVector, height: Int64, way: WorldVector),
        shed: WorldVector, first: Int, length: Int64, ground: (WorldVector) -> Double, water: (WorldVector) -> Bool, in language: DisplayLanguage
    ) -> (pieces: [RealLineAcquisition.Piece], depot: RealLineAcquisition.Depot)? {
        let way = end.way.unit, start = end.point + way * Fan.ramp
        let toward: Double = (shed - end.point).dot(way.normal) >= 0 ? 1 : -1
        let (towardCount, awayCount) = Fan.sides(of: site)
        let (platformStart, far) = Fan.extent(of: site, length: length)
        let spacing = Fan.spacing, arcAlong = Fan.arcAlong, arcAcross = Fan.arcAcross
        func at(_ along: Double, _ across: Double) -> WorldVector { start + way * along + way.normal * across }

        // The yard level, within the ramp's grade of the line's end, as
        // near the ground as that lets it, and clear over any water under
        // it as the line's own track is (``TrackRise/waterClearance``).
        let widest = Double(max(towardCount, awayCount) + 1) * spacing
        let wet = stride(from: 0, through: far, by: TrackRise.spacing).flatMap { along in
            stride(from: -widest, through: widest, by: TrackRise.spacing).map { at(along, $0) }
        }.filter(water)
        let needed = wet.map { ground($0) + TrackRise.waterClearance }.max() ?? -.infinity
        let climb = RealLineDepotLayout.climb(over: Fan.ramp)
        let height = Int64(max(Double(end.height) - climb, min(Double(end.height) + climb, max(ground(start), needed))).rounded())

        // Each side: its sign across the yard, its sidings, where its
        // turnouts start along the ramp's end; the side with more first.
        let sides: [(sign: Double, count: Int, from: Double)] = {
            let a = (sign: toward, count: towardCount), b = (sign: -toward, count: awayCount)
            let (one, two) = a.count >= b.count ? (a, b) : (b, a)
            return [(one.sign, one.count, 0), (two.sign, two.count, Fan.sideGap)]
        }()
        let handle = 4.0 / 3 * tan(Fan.angle / 4) * Fan.radius

        // The lead and the siding straight on: the ramp, then the
        // turnouts of the sidings off it, then on to the far end.
        var turnouts: [Double] = [0]
        for side in sides where side.count >= 1 {
            turnouts.append(side.from + Fan.firstAfter)
            if side.count >= 2 { turnouts.append(side.from) }
        }
        turnouts = Array(Set(turnouts)).sorted()
        var straightPoints = [coordinate(end.point, end.height)] + turnouts.map { coordinate(at($0, 0), height) }
        straightPoints.append(coordinate(at(far, 0), height))
        var pieces = [piece(straightPoints, Array(repeating: TrackCurve.straight, count: straightPoints.count - 1), start: end.at)]
        var platforms = [RealLineAcquisition.PieceAt(piece: first, distance: Fan.ramp + platformStart)]
        var offsets = [0.0]
        func onStraight(_ along: Double) -> RealLineAcquisition.NodeAt {
            RealLineAcquisition.NodeAt(piece: first, node: 1 + turnouts.firstIndex(of: along)!)
        }
        // A siding from `points` (its last on its curve's end, `along`
        // the yard) on to the far end, its platform with the others.
        func siding(_ points: [WorldVector], _ curves: [TrackCurve], along: Double, across: Double, start: RealLineAcquisition.NodeAt) {
            let all = points + [at(far, across)]
            let laid = piece(all.map { coordinate($0, height) }, curves + [.straight], start: start)
            let before = laid.distances[points.count - 1]
            platforms.append(RealLineAcquisition.PieceAt(piece: first + pieces.count, distance: before + platformStart - along))
            offsets.append(across)
            pieces.append(laid)
        }
        for side in sides {
            let sign = side.sign, g = side.from
            if side.count >= 1 {
                let a = g + Fan.firstAfter, b = a + Fan.firstReach
                siding(
                    [at(a, 0), at(b, sign * spacing)], [cubic(at(a, 0), leaving: way, at(b, sign * spacing), arriving: way, handle: Fan.firstReach / 2)],
                    along: b, across: sign * spacing, start: onStraight(a)
                )
            }
            guard side.count >= 2 else { continue }
            // The ladder: out along `angle`, past each siding's turnout,
            // and back into the yard's way as the outermost siding.
            let out = (way * cos(Fan.angle) + way.normal * (sign * sin(Fan.angle))).unit
            let corner = at(g + arcAlong, sign * arcAcross)
            let ladderPiece = first + pieces.count
            var ladder = [at(g, 0), corner]
            var curves = [cubic(at(g, 0), leaving: way, corner, arriving: out, handle: handle)]
            for k in 2...side.count {
                ladder.append(at(Fan.ladderTurnout(k, from: g), sign * (spacing * Double(k) - arcAcross)))
                curves.append(.straight)
            }
            let outer = Fan.ladderTurnout(side.count, from: g) + arcAlong, outerAcross = sign * spacing * Double(side.count)
            curves.append(cubic(ladder[ladder.count - 1], leaving: out, at(outer, outerAcross), arriving: way, handle: handle))
            ladder.append(at(outer, outerAcross))
            siding(ladder, curves, along: outer, across: outerAcross, start: onStraight(g))
            // The sidings between, each off its turnout on the ladder.
            for k in (2..<side.count).reversed() {
                let turnout = ladder[k], along = Fan.ladderTurnout(k, from: g) + arcAlong, across = sign * spacing * Double(k)
                siding(
                    [turnout, at(along, across)], [cubic(turnout, leaving: out, at(along, across), arriving: way, handle: handle)],
                    along: along, across: across, start: RealLineAcquisition.NodeAt(piece: ladderPiece, node: k)
                )
            }
        }
        let station = at((platformStart + far) / 2, (offsets.max()! + offsets.min()!) / 2)
        return (pieces, RealLineAcquisition.Depot(name: site.name(in: language), at: station.plan, platforms: platforms, length: length))
    }

    static func coordinate(_ point: WorldVector, _ height: Int64) -> WorldCoordinate {
        let plan = point.plan
        return WorldCoordinate(x: plan.x, y: plan.y, z: height)
    }

    static func cubic(_ a: WorldVector, leaving: WorldVector, _ b: WorldVector, arriving: WorldVector, handle: Double) -> TrackCurve {
        .cubic((a + leaving * handle).plan, (b - arriving * handle).plan)
    }

    static func piece(
        _ points: [WorldCoordinate], _ curves: [TrackCurve], start: RealLineAcquisition.NodeAt?, end: RealLineAcquisition.NodeAt? = nil
    ) -> RealLineAcquisition.Piece {
        var distances = [0.0]
        for (a, b) in zip(points, points.dropFirst()) {
            distances.append(distances[distances.count - 1] + (WorldVector(b.plan) - WorldVector(a.plan)).length)
        }
        let ground = curves.indices.flatMap { index -> [PlanPoint] in
            let surveyed = TrackGeometry(from: points[index], to: points[index + 1], curve: curves[index]).map(NetworkBuilding.groundCover(of:)) ?? []
            return [points[index].plan, points[index + 1].plan] + surveyed
        }
        return RealLineAcquisition.Piece(
            nodes: points, start: start, end: end, curves: curves, distances: distances, structure: .automatic, together: true, ground: ground
        )
    }
}
