// The built-in catalog of train types (decision 225): each type's numbers as
// one row of data, where they were a `switch` for each number before. A type
// is known by its code, the string saves, golden scenarios and replays store
// (`"A"`, `"HSR"`); a row is never removed and a code never changes, since a
// save may hold any of them. Adding a type is adding a row (and its name in
// GamePresentation): the save format does not change.
//
// Where the numbers come from:
//
// - The reference's nine types are the owner's `Ci/` reference
//   (`Ci/reference_snapshot/lib/app__q_c234188b7c397f91.js`): `TRAIN_TYPES`
//   rates each type's car in persons (`ppc`): A 310, B 260, C 200, L 243,
//   D 230, APM 138, maglev 240, sky rail 140, monorail 224;
//   `LINE_TRAIN_TYPE_MAIN` is A, B and C, `LINE_TRAIN_TYPE_EXTRA` the rest.
// - The reference has no doors: its boarding is instant and its dwell fixed.
//   The door count of each type is this project's (gap), as the four doors
//   of the standard car already were (``ServiceDwell/doorsPerCar``): wide-body
//   metro cars five, standard and light ones four, linear-motor and maglev
//   cars three, people movers, sky rail, monorail and the long-distance types
//   two.
// - The steam train (decision 153) is this project's: the references have no
//   steam train or 19th-century car. It is the era type of the Liu Mingchuan
//   Railway challenge, which only an era offers.
// - The high-speed set (decision 168) comes from the reference's HSR options
//   (`HSR_TRAIN_CARS_CAPACITY` 650, 1,200 and 1,283 persons for 8, 16 and 17
//   cars: set totals, where this model rates each car, so a car is rated 80,
//   640 and 1,280 for 8 and 16 cars) and its rule that a high-speed train
//   never overloads (`metroTrainUsesOperationalOverload` is false for
//   `lineKind === "hsr"`): it takes what it is rated for, not 1.1 times.
// - The Taiwan Railway's EMU3000 (decision 169), the express the 3D city
//   view draws, is in neither reference. A car is rated 45 persons: the set's
//   rated 538 (the Wikipedia page of the type, which gives the cars' seats
//   and their total as the set's `編組定員`; Taiwan News repeats the 538) over
//   its 12 cars, 44.8 rounded. Two doors a side, as the owner's fleet
//   catalogue counts them from photographs (`fleet/catalog.json`,
//   `emu3000-mid`: 「每節每側 2 門在客室兩端」, marked inferred) and as the
//   city view draws them. It runs as the owner's `PERF_RULES` have the
//   EMU3000 express run (``TrainPerformance/emu3000``: 135 km/h).
// - The prices and running-cost weights (decision 180) are this project's
//   (gap): the references have no price list for rolling stock.
// - The car lengths (decision 227) are coupler pitches, a middle car's: the
//   EMU3000's 20.3 m is the owner's fleet catalogue (`fleet/catalog.json`,
//   `emu3000-mid` `pitchM`); the high-speed set's 25 m the 700T's middle
//   car; A 22 m, B 19.5 m and C 19 m China's standard metro car types
//   (GB 50157) the reference's types are named after; L 16.5 m the
//   linear-motor metros (Osaka, Guangzhou); D 20 m, the APM's 12.5 m, sky
//   rail's 12 m, maglev and monorail 15 m and the steam train's four-wheeled
//   coach 8 m are estimates from cars of their kind.
// - The Taiwan Railway's models of decision 252, each with the performance
//   of the same name (`RunningCurve.swift` says where each comes from):
//   - The EMU100: a car is rated 45, its five-car set's 224 (Chinese
//     Wikipedia's 編組定員) over 5, 44.8 rounded; one door a side (its
//     page: each car one set of folding doors); 20.09 m a car.
//   - A Chu-Kuang train is a locomotive and its coaches, which this model
//     has as one set whose cars are the coaches (gap: a locomotive that
//     couples and uncouples is later); the locomotive is in the first car's
//     price. A coach is rated 50, the Chinese Wikipedia's 22,000 seats in
//     2006 over its 441 coaches, 49.9 rounded; two doors a side (the coaches
//     built or rebuilt since 1995); 20.0 m a coach, the owner's fleet
//     catalogue (`fleet/catalog.json`, `juguang` `pitchM`).
//   - The Hai-Feng is an EMU500 rebuilt for sightseeing: the EMU500's
//     rebuilt car, 44 seats, three doors a side and 20.33 m (Chinese
//     Wikipedia); its own seats are not published.
// - The Blue Train (藍皮解憂號, decision 286) is the owner's reference
//   (`Railway/taiwan-rail-reference-clean/source/data/tra_special_trains.json`
//   `namedTrains` `blue-train`; `rail-3d/integration/formations.js` `blue`:
//   an estimated locomotive and four coaches; the garage model `blue` is
//   the R135, an R100-class diesel). As the Chu-Kuang trains, one set whose
//   cars are the coaches, the locomotive in the first car's price, and the
//   R100 Chu-Kuang's performance (estimated: four coaches are lighter than
//   eight, so it runs a little slower than the real train would). The old
//   coaches' seats are not published (gap): a coach is rated 50 as a
//   Chu-Kuang coach is, two doors a side (one at each end), 20.0 m.
// - The Shan-Lan (山嵐號, decision 286, later) is the Hai-Feng's sister,
//   the same EMU500 rebuild (`namedTrains` `shanlan`; `formations.js`
//   `shanlan`: four cars, official): the Hai-Feng's numbers.
// - The Ming-Ri (鳴日號, decision 286, later) is luxury coaches behind an
//   E500 (`namedTrains` `mingri`; `formations.js` `mingri`: an estimated
//   locomotive and five 20 m coaches; the garage model `mingri` an
//   electric locomotive). As the Chu-Kuang trains, one set whose cars are
//   the coaches, the locomotive in the first car's price. Chinese
//   Wikipedia: E500s haul it since 2025, 110 km/h, and its 16 coaches seat
//   415 (business 33, lounge 27, dining 14), 26 a coach rounded; two doors
//   a side (the garage model `mingricoach`). It starts as the E500
//   Chu-Kuang would with five coaches (``TrainPerformance/mingRi``). Its
//   prices are this project's: the E500 Chu-Kuang's and $100,000 and
//   $20,000 a coach more, and a running weight 200 more for its kitchen
//   and attendants.
// - The Formosa Star (環島之星, decision 286, later, third) is six
//   Chu-Kuang coaches behind an E500 (`namedTrains` `star`: trains 1 and 2
//   round the island daily, sold as a package tour; `formations.js` `star`:
//   an estimated E500 and six 20 m coaches; its `FORMATIONS.md`: 10500 and
//   10600 Chu-Kuang coaches, E500 haulage from 2025). Newtalk (2019-02-22):
//   four business coaches of 33 seats, a lounge of 27 and a dining car of
//   14, 173 in six, 29 a coach rounded; two doors a side as the Chu-Kuang.
//   It starts as the E500 Chu-Kuang would with six coaches
//   (``TrainPerformance/formosaStar``). Its prices are this project's,
//   halfway between the E500 Chu-Kuang's and the Ming-Ri's.
// - The Midsummer Formosa (仲夏寶島號, decision 286, later, fourth) is six
//   Chu-Kuang coaches behind the CT273 steam locomotive (`namedTrains`
//   `steam`: summer runs between Yuli and Taitung, three in 2026; the
//   garage model `ct273`; `formations.js` has none). The coaches are
//   ordinary Chu-Kuang coaches: rated 50, two doors a side, 20.0 m. The
//   CT273 is a JNR C57 (``TrainPerformance/midsummerFormosa``). It is
//   not the era's steam train above. Its prices are this project's: a
//   cheap locomotive to buy, dear to run (coal, water and its crew).
// - A sightseeing type (decision 286) adds half a star to a sight one of
//   its trains calls near (``Tourism/starsPerSightseeingTrain``): the Blue
//   Train, the Hai-Feng and the Shan-Lan; the Ming-Ri a whole star
//   (``Tourism/starsPerLuxuryTrain``), the Formosa Star three quarters
//   (``Tourism/starsPerRoundIslandTrain``), the Midsummer Formosa a star
//   and a quarter (``Tourism/starsPerSteamTrain``). The most any train
//   calling there adds is what counts.
// - The Alishan Forest Railway's train (阿里山林鐵, decision 515) is the
//   owner's reference (`Railway/taiwan-rail-reference-clean`: the garage
//   scene `alishan` and `docs/garage-alishan-prototype-20260910.md`, a
//   DL38 diesel and two `alicoach` coaches; `docs/afr-push-pull-0913.md`,
//   the DL25 and its pushing and pulling): as the Chu-Kuang trains, one set
//   whose cars are the coaches, the locomotive in the first car's price. It
//   runs as `PERF_RULES` have the forest railway run
//   (``TrainPerformance/forestRailway``). The coaches' seats and length
//   are not in the reference (gap): a coach is rated 40 and 13.0 m long,
//   estimates for the 762 mm gauge's small coaches, with a door at each
//   end of each side. Its prices are this project's: a small diesel and
//   small coaches, dear to run on the mountain. It is the only type that
//   climbs mountain track (``TrainTypeSpec/climbsMountains``).
// - The gauges (decision 970, `TrackGauge.swift`): every Taiwan Railway
//   model and the era's steam train (the Liu Mingchuan Railway was laid at
//   1,067 mm, as the Taiwan Railway still is) run on 1,067 mm track; the
//   high-speed set, the 700T, on 1,435 mm at the Shinkansen's loading
//   gauge (THSR's cars are 3.38 m wide, as the Shinkansen's); the Alishan
//   Forest Railway's on 762 mm; Taipei Metro's C381 on 1,435 mm. The
//   reference's types (A, B, C, L, D, APM) are China's standard metro car
//   sizes with no real train behind them, and the game runs them on every
//   metro it sells, Fukuoka's 1,067 mm Kūkō Line too, so they have no
//   gauge: they run on any ordinary track but the forest railway's. The
//   guideway trains have none either (decision 951's rule is theirs).
// - The Keikyu New 1000 (京急新1000形, decision 986), the commuter EMU the
//   3D map already drew a train of no type as (decision 956), is a type of
//   its own so that its cars stand the real 18 m apart and a train of them
//   fits its platform car for car: a train of no type stands its cars 20 m
//   apart. The Japanese Wikipedia's page of the type (京急1000形電車 (2代),
//   read 2026-11-25): 18,000 mm long, 1,435 mm gauge, 120 km/h in service,
//   3.5 km/h a second to start and 4.0 of service braking
//   (``TrainPerformance/keikyuNew1000``); the aluminium cars the model is
//   (the red body with the white window band) are rated 122 a cab car and
//   130 a middle car, an eight-car set's 1,024 over 8, so 128 a car. Three
//   doors a side, as the model has. Its prices are this project's (gap):
//   the EMU800's, a commuter EMU's.
// - JR East's commuter EMU (decision 1855), so that its cars stand the real
//   20.0 m apart and fifteen of them have a 300 m platform: as the B type's
//   19.5 m they had 292.5 m. The Japanese Wikipedia's pages of the E235 and
//   E233 series (read 2026-12-23): 20,000 mm over couplers
//   (連結面間距離), 1,067 mm gauge; four doors a side; the E235-0's eleven
//   cars are rated 1,724, 156.7 a car, 157 rounded. It has no performance
//   of its own yet, so it runs as the train is set to, as the B type does
//   (the series run to 90–120 km/h by line: each line's, when Tokyo's lines
//   are wired). Its prices are this project's (gap): the EMU800's, a
//   commuter EMU's. No Tokyo map is open, so no menu offers it (`eraOnly`
//   and no era names it).
// - The fare classes and load limits (decision 1138, which says where each
//   number comes from): what a rider of the type pays against the network's
//   fare, and how full a train of it gets against its rating, both in
//   thousandths. The Taiwan Railway's fares by the kilometre before 2025
//   were NT$1.46 on a local train, 1.75 on a Chu-Kuang and 2.27 on a
//   Tze-Chiang: 1.20 and 1.55 times the local's. The all-reserved expresses
//   (the EMU3000, the Taroko, the Puyuma) sell no standing tickets and the
//   sightseeing and mountain trains sell seats, so they take what they are
//   rated for; the commuter trains of the railway (the EMU800, the Keikyu
//   New 1000, the DR1000) crowd to half as much again. The reference's
//   types keep its 1.1 and the network's fare, and the high-speed set its
//   own fares (decisions 168 and 325).
// - The families (metro, railway, high speed, special) are decision 224's
//   catalogue of types; a high-speed set is the type whose family is high
//   speed.

/// A family of train types: the catalogue's tabs (decision 224). A type is a
/// high-speed set when its family is ``highSpeed`` (decision 168).
public enum TrainFamily: CaseIterable, Hashable, Sendable {
    case metro, railway, highSpeed, special
}

/// Where a type is offered (decisions 153, 168 and 169).
public enum TrainTypeOffer: Hashable, Sendable {
    /// One of the reference's main types (`LINE_TRAIN_TYPE_MAIN`).
    case referenceMain
    /// One of the reference's other types (`LINE_TRAIN_TYPE_EXTRA`).
    case referenceExtra
    /// One of this project's, offered with the reference's in a world
    /// without an era.
    case added
    /// Offered only by an era that names it (or, while none does, nowhere:
    /// JR East's, decision 1855).
    case eraOnly
}

/// One type of train car, as the catalog lists it (decision 225).
public struct TrainTypeSpec: Hashable, Sendable {
    /// The type's code: what saves store.
    public let code: String
    public let family: TrainFamily
    public let offer: TrainTypeOffer
    /// Passengers a car is rated for.
    public let ratedCapacityPerCar: Int64
    /// Doors on a car's platform side.
    public let doorsPerCar: Int64
    /// Whether a train of the type took up to 1.1 times what it is rated
    /// for before decision 1138 (`METRO_TRAIN_OPERATIONAL_LOAD_FACTOR`),
    /// as a train saved before it still does; ``loadLimit`` since.
    public let overloads: Bool
    /// How a train of the type runs, when the type has its own way.
    public let performance: TrainPerformance?
    /// What a rider who boards a train of the type pays, in thousandths of
    /// the trip's fare (decision 1138): 1,000 for a metro or commuter
    /// train, more for an express or a sightseeing train.
    public let fareClass: Int64
    /// How many passengers a train of the type takes at most, in
    /// thousandths of what it is rated for (decision 1138): 1,000 for a
    /// train that sells only its seats, 1,100 the reference's, more for a
    /// commuter train.
    public let loadLimit: Int64
    /// What it costs to buy and to run (decision 180).
    public let pricing: RollingStockPricing
    /// How far apart its cars stand, centre to centre, in world units, in a
    /// world with real car lengths (decision 227): the type's real coupler
    /// pitch, a middle car's.
    public let carLength: Int64
    /// What a sight one of its trains calls near gains, in hundredths of a
    /// star (decision 286): ``Tourism/starsPerSightseeingTrain`` for a
    /// sightseeing train, ``Tourism/starsPerLuxuryTrain`` for the Ming-Ri,
    /// ``Tourism/starsPerRoundIslandTrain`` for the Formosa Star,
    /// ``Tourism/starsPerSteamTrain`` for the Midsummer Formosa, none for
    /// the rest.
    public let sightseeingStars: Int
    /// Whether it is a sightseeing train (decision 286).
    public var isSightseeing: Bool { sightseeingStars > 0 }
    /// Whether a train of the type may run on mountain track (decision
    /// 515, ``TrackEdge/mountain``): a mountain train's.
    public let climbsMountains: Bool
    /// The track system a train of the type runs on (decision 951,
    /// ``TrackEdge/system``): ordinary track for all but the three
    /// guideway trains.
    public let trackSystem: TrackSystem
    /// The wheels and body of the real train it is (decision 970,
    /// ``TrackCompatibility/runs(_:onGauge:)``); `nil` for a type of no
    /// real model (the reference's) and the guideway trains.
    public let gauge: TrainGauge?

    init(
        code: String, family: TrainFamily, offer: TrainTypeOffer, capacity: Int64, doors: Int64, overloads: Bool,
        performance: TrainPerformance?, firstDollars: Int64, carDollars: Int64, operatingPermille: Int64, carMetres: (Int64, Int64),
        sightseeingStars: Int = 0, climbsMountains: Bool = false, trackSystem: TrackSystem = .conventional, gauge: TrainGauge? = nil,
        fareClass: Int64 = Train.standardFareClass, loadLimit: Int64? = nil
    ) {
        self.code = code
        self.family = family
        self.offer = offer
        ratedCapacityPerCar = capacity
        doorsPerCar = doors
        self.overloads = overloads
        self.performance = performance
        pricing = RollingStockPricing(firstDollars: firstDollars, carDollars: carDollars, operatingPermille: operatingPermille)
        carLength = Self.worldUnits(metres: carMetres.0, tenths: carMetres.1)
        self.sightseeingStars = sightseeingStars
        self.climbsMountains = climbsMountains
        self.trackSystem = trackSystem
        self.gauge = gauge
        self.fareClass = fareClass
        self.loadLimit = loadLimit ?? Train.legacyLoadLimit(overloads: overloads)
    }

    /// `metres.tenths` metres in world units (64 a metre), to the nearest.
    static func worldUnits(metres: Int64, tenths: Int64) -> Int64 {
        ((metres * 10 + tenths) * WorldCoordinate.unitsPerMetre + 5) / 10
    }
}

/// The built-in train types (decision 225).
public enum TrainTypeCatalog {
    /// Every type, in the order ``TrainType/allCases`` and the menus list
    /// them.
    public static let builtIn: [TrainTypeSpec] = [
        .init(code: "A", family: .metro, offer: .referenceMain, capacity: 310, doors: 5, overloads: true,
              performance: nil, firstDollars: 450_000, carDollars: 120_000, operatingPermille: 1_000, carMetres: (22, 0)),
        .init(code: "B", family: .metro, offer: .referenceMain, capacity: 260, doors: 4, overloads: true,
              performance: nil, firstDollars: 450_000, carDollars: 120_000, operatingPermille: 1_000, carMetres: (19, 5)),
        .init(code: "C", family: .metro, offer: .referenceMain, capacity: 200, doors: 4, overloads: true,
              performance: nil, firstDollars: 450_000, carDollars: 120_000, operatingPermille: 1_000, carMetres: (19, 0)),
        .init(code: "L", family: .metro, offer: .referenceExtra, capacity: 243, doors: 3, overloads: true,
              performance: nil, firstDollars: 270_000, carDollars: 75_000, operatingPermille: 700, carMetres: (16, 5)),
        .init(code: "D", family: .metro, offer: .referenceExtra, capacity: 230, doors: 5, overloads: true,
              performance: nil, firstDollars: 360_000, carDollars: 105_000, operatingPermille: 1_300, carMetres: (20, 0)),
        .init(code: "APM", family: .metro, offer: .referenceExtra, capacity: 138, doors: 2, overloads: true,
              performance: nil, firstDollars: 330_000, carDollars: 90_000, operatingPermille: 800, carMetres: (12, 5)),
        .init(code: "MAGLEV", family: .special, offer: .referenceExtra, capacity: 240, doors: 3, overloads: true,
              performance: nil, firstDollars: 1_800_000, carDollars: 450_000, operatingPermille: 1_800, carMetres: (15, 0),
              trackSystem: .maglev),
        .init(code: "SKYRAIL", family: .special, offer: .referenceExtra, capacity: 140, doors: 2, overloads: true,
              performance: nil, firstDollars: 510_000, carDollars: 150_000, operatingPermille: 1_000, carMetres: (12, 0),
              trackSystem: .suspended),
        .init(code: "MONORAIL", family: .special, offer: .referenceExtra, capacity: 224, doors: 2, overloads: true,
              performance: nil, firstDollars: 480_000, carDollars: 135_000, operatingPermille: 1_000, carMetres: (15, 0),
              trackSystem: .straddle),
        .init(code: "STEAM", family: .railway, offer: .eraOnly, capacity: 50, doors: 2, overloads: true,
              performance: .steam, firstDollars: 240_000, carDollars: 60_000, operatingPermille: 1_400, carMetres: (8, 0),
              gauge: .cape),
        .init(code: "HSR", family: .highSpeed, offer: .added, capacity: 80, doors: 2, overloads: false,
              performance: .highSpeed, firstDollars: 2_700_000, carDollars: 360_000, operatingPermille: 2_000, carMetres: (25, 0),
              gauge: .shinkansen),
        .init(code: "EMU3000", family: .railway, offer: .added, capacity: 45, doors: 2, overloads: true,
              performance: .emu3000, firstDollars: 780_000, carDollars: 165_000, operatingPermille: 1_200, carMetres: (20, 3),
              gauge: .cape,
             fareClass: 1_550, loadLimit: 1_000),
        // Decision 252.
        .init(code: "EMU100", family: .railway, offer: .added, capacity: 45, doors: 1, overloads: true,
              performance: .emu100, firstDollars: 600_000, carDollars: 135_000, operatingPermille: 1_100, carMetres: (20, 1),
              gauge: .cape,
             fareClass: 1_550),
        .init(code: "E200CK", family: .railway, offer: .added, capacity: 50, doors: 2, overloads: true,
              performance: .e200ChuKuang, firstDollars: 660_000, carDollars: 105_000, operatingPermille: 1_300, carMetres: (20, 0),
              gauge: .cape,
             fareClass: 1_200),
        .init(code: "E500CK", family: .railway, offer: .added, capacity: 50, doors: 2, overloads: true,
              performance: .e500ChuKuang, firstDollars: 900_000, carDollars: 105_000, operatingPermille: 1_200, carMetres: (20, 0),
              gauge: .cape,
             fareClass: 1_200),
        .init(code: "R100CK", family: .railway, offer: .added, capacity: 50, doors: 2, overloads: true,
              performance: .r100ChuKuang, firstDollars: 480_000, carDollars: 105_000, operatingPermille: 1_500, carMetres: (20, 0),
              gauge: .cape,
             fareClass: 1_200),
        .init(code: "R200CK", family: .railway, offer: .added, capacity: 50, doors: 2, overloads: true,
              performance: .r200ChuKuang, firstDollars: 840_000, carDollars: 105_000, operatingPermille: 1_400, carMetres: (20, 0),
              gauge: .cape,
             fareClass: 1_200),
        .init(code: "HAIFENG", family: .railway, offer: .added, capacity: 44, doors: 3, overloads: true,
              performance: .haiFeng, firstDollars: 720_000, carDollars: 150_000, operatingPermille: 1_300, carMetres: (20, 3),
              sightseeingStars: Tourism.starsPerSightseeingTrain, gauge: .cape,
             fareClass: 1_800, loadLimit: 1_000),
        // Decision 286.
        .init(code: "BLUE", family: .railway, offer: .added, capacity: 50, doors: 2, overloads: true,
              performance: .r100ChuKuang, firstDollars: 780_000, carDollars: 135_000, operatingPermille: 1_500, carMetres: (20, 0),
              sightseeingStars: Tourism.starsPerSightseeingTrain, gauge: .cape,
             fareClass: 1_800, loadLimit: 1_000),
        // Decision 286, later: the Hai-Feng's numbers.
        .init(code: "SHANLAN", family: .railway, offer: .added, capacity: 44, doors: 3, overloads: true,
              performance: .haiFeng, firstDollars: 720_000, carDollars: 150_000, operatingPermille: 1_300, carMetres: (20, 3),
              sightseeingStars: Tourism.starsPerSightseeingTrain, gauge: .cape,
             fareClass: 1_800, loadLimit: 1_000),
        // Decision 286, later: the E500 Chu-Kuang's prices and more.
        .init(code: "MINGRI", family: .railway, offer: .added, capacity: 26, doors: 2, overloads: true,
              performance: .mingRi, firstDollars: 1_200_000, carDollars: 165_000, operatingPermille: 1_400, carMetres: (20, 0),
              sightseeingStars: Tourism.starsPerLuxuryTrain, gauge: .cape,
             fareClass: 2_500, loadLimit: 1_000),
        // Decision 286, later (third): halfway between the E500 Chu-Kuang
        // and the Ming-Ri.
        .init(code: "STAR", family: .railway, offer: .added, capacity: 29, doors: 2, overloads: true,
              performance: .formosaStar, firstDollars: 1_125_000, carDollars: 135_000, operatingPermille: 1_300, carMetres: (20, 0),
              sightseeingStars: Tourism.starsPerRoundIslandTrain, gauge: .cape,
             fareClass: 2_000, loadLimit: 1_000),
        // Decision 286, later (fourth): the CT273 and six Chu-Kuang coaches.
        .init(code: "SUMMER", family: .railway, offer: .added, capacity: 50, doors: 2, overloads: true,
              performance: .midsummerFormosa, firstDollars: 1_050_000, carDollars: 105_000, operatingPermille: 1_650, carMetres: (20, 0),
              sightseeingStars: Tourism.starsPerSteamTrain, gauge: .cape,
             fareClass: 2_000, loadLimit: 1_000),
        // Decision 515: the Alishan Forest Railway's diesel and its coaches.
        .init(code: "ALISHAN", family: .railway, offer: .added, capacity: 40, doors: 2, overloads: true,
              performance: .forestRailway, firstDollars: 540_000, carDollars: 90_000, operatingPermille: 1_500, carMetres: (13, 0),
              climbsMountains: true, gauge: .forest,
             fareClass: 2_000, loadLimit: 1_000),
        // Decision 961: the seven real models that had a performance and
        // no type, each a type with its own performance (where each number
        // comes from is in `docs/decisions/961.md`).
        .init(code: "TAROKO", family: .railway, offer: .added, capacity: 47, doors: 1, overloads: true,
              performance: .tiltingTaroko, firstDollars: 840_000, carDollars: 180_000, operatingPermille: 1_300, carMetres: (21, 0),
              gauge: .cape,
             fareClass: 1_550, loadLimit: 1_000),
        .init(code: "PUYUMA", family: .railway, offer: .added, capacity: 47, doors: 1, overloads: true,
              performance: .tiltingPuyuma, firstDollars: 840_000, carDollars: 180_000, operatingPermille: 1_300, carMetres: (20, 7),
              gauge: .cape,
             fareClass: 1_550, loadLimit: 1_000),
        .init(code: "EMU800", family: .railway, offer: .added, capacity: 150, doors: 3, overloads: true,
              performance: .emu800, firstDollars: 540_000, carDollars: 120_000, operatingPermille: 1_000, carMetres: (20, 3),
              gauge: .cape,
             loadLimit: 1_500),
        .init(code: "PUSHPULL", family: .railway, offer: .added, capacity: 52, doors: 2, overloads: true,
              performance: .pushPull, firstDollars: 1_050_000, carDollars: 120_000, operatingPermille: 1_300, carMetres: (20, 3),
              gauge: .cape,
             fareClass: 1_550),
        .init(code: "DR3100", family: .railway, offer: .added, capacity: 52, doors: 2, overloads: true,
              performance: .dieselExpress, firstDollars: 600_000, carDollars: 135_000, operatingPermille: 1_500, carMetres: (20, 0),
              gauge: .cape,
             fareClass: 1_550),
        .init(code: "DR1000", family: .railway, offer: .added, capacity: 120, doors: 2, overloads: true,
              performance: .dieselRailcar, firstDollars: 300_000, carDollars: 120_000, operatingPermille: 1_400, carMetres: (20, 0),
              gauge: .cape,
             loadLimit: 1_500),
        .init(code: "C381", family: .metro, offer: .added, capacity: 310, doors: 4, overloads: true,
              performance: .metroC381, firstDollars: 450_000, carDollars: 120_000, operatingPermille: 1_000, carMetres: (22, 0),
              gauge: .standard),
        // Decision 986: the Keikyu New 1000, at its real 18 m.
        .init(code: "KEIKYU1000", family: .railway, offer: .added, capacity: 128, doors: 3, overloads: true,
              performance: .keikyuNew1000, firstDollars: 540_000, carDollars: 120_000, operatingPermille: 1_000, carMetres: (18, 0),
              gauge: .standard,
             loadLimit: 1_500),
        // Decision 1855: JR East's 20.0 m commuter cars, not offered yet.
        .init(code: "JREAST20", family: .railway, offer: .eraOnly, capacity: 157, doors: 4, overloads: true,
              performance: nil, firstDollars: 540_000, carDollars: 120_000, operatingPermille: 1_000, carMetres: (20, 0),
              gauge: .cape,
              loadLimit: 1_500),
    ]

    /// Each code's row. Building it traps on a code listed twice.
    static let rowByCode: [String: Int] = Dictionary(uniqueKeysWithValues: builtIn.enumerated().map { ($1.code, $0) })
}
