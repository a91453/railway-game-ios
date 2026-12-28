import GameCore

// Decision 732: the 3D map's streets follow the place the map is of. Until
// then every street was Taiwan's (traffic on the right, the animated
// little green man and its countdown, the scooter boxes, red kerbs), on
// Hong Kong's map (decision 697) too. Hong Kong drives on the left, its
// signals show red and amber together before green, and its pedestrian
// signals are a standing red man and a walking green one that flashes
// before red, with no countdown (the Transport Department's Road Users'
// Code, chapters 2 and 8; a countdown is only on trial at a few crossings,
// LCQ13 of 23 July 2025). Only what is drawn changes: GameCore has no road
// traffic of its own, and the region comes from the map, so no save
// records it.

/// Whose streets the 3D map draws.
public enum Map3DStreetRegion: Sendable, Equatable {
    case taiwan
    case hongKong
    /// Decision 802: Finland's (Rovaniemi's map, decision 789): traffic on
    /// the right as Taiwan's, white lines between its two ways (yellow
    /// until the Road Traffic Act of 2020), no paint on its kerbs, no
    /// scooters, and signals that show red and amber before green.
    case finland
    /// FUKUOKA-STREETS: Japan's (Fukuoka's map, decision 854): traffic on
    /// the left as Hong Kong's, white lines between its two ways (yellow
    /// only where overtaking is barred), no paint on its kerbs, few
    /// scooters, signals hung over the lanes from an arm as Taiwan's that
    /// go green, amber, red with no red and amber together, pedestrian
    /// signals of a standing and a walking figure with no countdown,
    /// utility poles along the lanes and vending machines everywhere
    /// (Road Traffic Act and its signal order, 道路交通法施行令 第2条).
    case japan

    /// The region of `world`'s map: Hong Kong for a map anchored in Hong
    /// Kong (the map pack's, ``OverseasMap/hongKong``), Finland for one
    /// anchored there, else Taiwan (a map with no anchor, the generated
    /// ones, too). Decision 802: ``Map3DRegionLook``'s.
    public init(world: GameWorld) {
        self = Map3DRegionLook(world: world).streets
    }

    /// The region round `anchor` (``Map3DRegionLook/init(anchor:)``).
    init(anchor: GeoAnchor) {
        self = Map3DRegionLook(anchor: anchor).streets
    }

    /// Whether its road traffic keeps to the left.
    public var keepsLeft: Bool { self == .hongKong || self == .japan }

    /// Which way across a road its traffic keeps from the middle, as a
    /// multiple of the way to the right: 1 in Taiwan, −1 in Hong Kong.
    public var trafficSide: Float { keepsLeft ? -1 : 1 }

    /// Whether its roads have scooter boxes and two-stage turn boxes
    /// (decision 447's 機車停等區 and 機車待轉區): Taiwan's alone.
    var hasScooterBoxes: Bool { self == .taiwan }

    /// Whether its kerbs are painted red where no stopping is allowed
    /// (decision 447): Taiwan's. Hong Kong's are yellow.
    var hasRedKerbs: Bool { self == .taiwan }

    /// Whether its lanes have a painted green walkway (decision 447,
    /// continued): Taipei's, not Hong Kong's.
    var hasPaintedWalkways: Bool { self == .taiwan }

    /// Whether the lines between its two ways of traffic are yellow
    /// (decision 241): Taiwan's. Hong Kong's are white.
    var hasYellowCentreLines: Bool { self == .taiwan }

    /// Whether its pedestrian signals count down and walk the figure
    /// (decision 445): Taiwan's. Hong Kong's green man stands still and
    /// flashes, with no countdown.
    public var animatesPedestrianSignals: Bool { self == .taiwan }

    /// Whether its signals show red and amber together before green.
    /// Decision 802: Finland's too.
    public var hasRedAmber: Bool { self == .hongKong || self == .finland }

    /// Decision 802: whether its kerbs are painted where no stopping or
    /// waiting is allowed (decision 447): Taiwan's red and yellow, Hong
    /// Kong's yellow. Finland's are bare.
    var hasKerbLines: Bool { self == .taiwan || self == .hongKong }

    /// Decision 802: whether scooters ride its streets (decision 259):
    /// not Finland's, under snow.
    var hasScooters: Bool { self == .taiwan || self == .hongKong }

    /// Decision 802: whether its taxis are Taiwan's yellow (the last of
    /// ``Map3DStreetLife/carPaints``). Decision 2313: Japan's and
    /// Finland's are the same saloon in their own paints (``Map3DTaxis``).
    var hasYellowTaxis: Bool { self == .taiwan }

    /// Decision 802: the pavement beside its roads. Taiwan's and Hong
    /// Kong's the palette's white; Finland's the lots' pale grey paving,
    /// which stands off the snow as the white would not.
    var sidewalk: UInt32 { self == .finland ? Map3DPalette.paved : Map3DPalette.sidewalk }

    /// Decision 743: whether its garbage trucks come round in the evening
    /// playing music (decision 437): Taiwan's.
    public var hasEveningGarbageTrucks: Bool { self == .taiwan }

    /// Decision 743: whether its bus stops have Taiwan's red and green
    /// post boxes beside them (decision 467): Taiwan's.
    var hasTaiwanPostBoxes: Bool { self == .taiwan }

    /// Decision 918: whether rows of the orange public hire bicycles stand
    /// by its bus stops: Taiwan's. Elsewhere only ordinary bicycles do.
    var hasPublicBicycles: Bool { self == .taiwan }

    /// Decision 846: whether its signals stand on posts at the kerb, the
    /// head upright (``Map3DHongKongSignal``): Hong Kong's and Finland's.
    /// Taiwan's hang over the lanes from an arm (decision 355).
    var standsSignalsAtKerb: Bool { self == .hongKong || self == .finland }

    /// Decision 846: whether its pedestrian signals have a countdown's box
    /// beside the lights (decision 445): Taiwan's. Hong Kong's and
    /// Finland's are the two lights alone
    /// (``Map3DPedestrianSignal/plainStopName``).
    var hasCountdownBoxes: Bool { animatesPedestrianSignals }

    /// Decision 846: whether its roundabouts have signals. Taiwan's big
    /// roundabouts mostly do (Taichung's, Chiayi's); Hong Kong's and
    /// Finland's traffic gives way to the ring, with no lights, no stop
    /// line and no pedestrian signals.
    var signalsRoundabouts: Bool { self == .taiwan }

    /// Decision 846: whether Taiwan's concrete utility poles with their
    /// crossarms and transformer (decision 244's ``Map3DProp/pole``) stand
    /// along its lanes: not Finland's, whose town lines are under ground.
    var hasUtilityPoles: Bool { self != .finland }

    /// Decision 846: whether vending machines stand by its bus stops
    /// (decision 355): Taiwan's and Hong Kong's, not Finland's.
    var hasVendingMachines: Bool { self != .finland }

    /// Decision 846's later note: whether its streets stand Finland's own
    /// furniture (``Map3DFinlandStreet``): its signals, pedestrian signals,
    /// street lights, bus stops' signs, and the pedestrian crossing's sign
    /// where a crossing has no signal.
    var hasFinnishFurniture: Bool { self == .finland }

    /// Decision 921: whether its traffic signals are Japan's own
    /// (``Map3DJapanSignal``), hung over the lanes from an arm as Taiwan's
    /// but reaching right from the left kerb.
    var hasJapaneseSignals: Bool { self == .japan }

    /// Decision 923: whether its streets stand Japan's own utility poles
    /// and pedestrian signals (``Map3DJapanStreet``).
    var hasJapaneseFurniture: Bool { self == .japan }

    /// Decision 846's second later note: whether the roads coming into a
    /// roundabout have the give-way line painted across their incoming
    /// lanes at the ring's edge: Finland's row of white triangles
    /// (Traficom L2, the "shark's teeth"). Hong Kong's roundabouts are
    /// left as they are.
    var paintsGiveWayLines: Bool { self == .finland }

    /// Decision 1936: whether its railways have public level crossings.
    /// Hong Kong's have none: the last on the East Rail line went with its
    /// electrification in 1983, so its roads go over or under. (Light rail
    /// has no barriers anywhere: decision 1901.)
    var hasRailwayCrossings: Bool { self != .hongKong }

    /// Decision 2313: how wide a lane of its roads of `kind` is, metres.
    /// Japan's are the Road Structure Ordinance's (道路構造令 第5条: 3.5,
    /// 3.25, 3 and 2.75 m by class), Hong Kong's expressways' the planning
    /// standards' 7.3 m for two lanes.
    func laneWidth(_ kind: Map3DBaseMap.RoadKind) -> Float {
        switch (self, kind) {
        case (.taiwan, .motorway), (.taiwan, .trunk), (.japan, .motorway), (.japan, .trunk): 3.50
        case (.hongKong, .motorway), (.hongKong, .trunk): 3.65
        case (.finland, .motorway), (.finland, .trunk): 3.75
        case (.taiwan, .primary), (.taiwan, .secondary), (.japan, .primary), (.japan, .secondary): 3.25
        case (.hongKong, .primary), (.hongKong, .secondary): 3.40
        case (.finland, .primary), (.finland, .secondary): 3.50
        case (.taiwan, .tertiary), (.taiwan, .minor), (.japan, .tertiary), (.japan, .minor): 3.00
        case (.hongKong, .tertiary), (.hongKong, .minor): 3.40
        case (.finland, .tertiary), (.finland, .minor): 3.25
        case (.taiwan, .service): 2.80
        case (.hongKong, .service), (.japan, .service), (.finland, .service): 2.75
        }
    }

    /// Decision 846's third later note: whether a street name sign stands
    /// at the corner of its junctions (Finland's blue plate with white
    /// letters, from the base map's road names).
    var hasStreetNameSigns: Bool { self == .finland }
}
