import Foundation
import GameCore
import Observation

/// Starts, continues, loads and saves games (Stage C4): what the start
/// screen and the game menu do, after the `Ci/` reference's start screen
/// (`screen-save-load-ui`: enter the saved game, or restart fresh) and its
/// local saves.
///
/// It holds the game being played, if any, as its ``GameSession``, the only
/// authority over that game's world; with none, the app shows the start
/// screen. Saving reads the session's world and never changes it.
///
/// The autosave is written when the app leaves the foreground, when the
/// player returns to the start screen, and every ``autosaveInterval`` of
/// play (the reference's `AUTOSAVE_INTERVAL_MS`). Before another game
/// starts, the autosave is kept as a save of the player's own, so starting
/// a new game never loses the last one (the reference archives the current
/// draft before a fresh start).
///
/// Decision 192: the periodic autosave is taken in turn into one of
/// ``SaveLibrary/autosaveSlots`` (``autosaveSlotInBackground(at:)``), and
/// the autosave on leaving the game stays the latest, so the player can go
/// back to the game of some minutes before (``load(_:at:)`` of an older
/// autosave, ``autosavesToGoBackTo()``).
/// Decision 1331 (MAP-PACK-RESILIENCE-B05-B06): why a game on a city's
/// map cannot be played now (``GameLauncher/unplayable(_:)``): it would
/// run with no ground, sea or people of its own, and an autosave of it
/// would write over the player's game.
public struct UnplayableMap: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        /// The real-world data is still being read: whether the city's map
        /// pack is here is not known yet.
        case notRead
        /// The city's map pack is not on the device.
        case notDownloaded
        /// The city's map pack is on the device but cannot be read.
        case unreadable
        /// Decision 1341: the city's map pack on the device is an earlier
        /// version, whose map does not reach as far as the game's.
        case outdated
    }

    public let city: OverseasMap
    public let reason: Reason

    public init(city: OverseasMap, reason: Reason) {
        self.city = city
        self.reason = reason
    }
}

@MainActor
@Observable
public final class GameLauncher {
    /// The game being played; `nil` on the start screen.
    public private(set) var session: GameSession?
    /// The saves, as ``SaveLibrary/entries()`` lists them, read again
    /// after every change.
    public private(set) var entries: [SaveLibrary.Entry] = []
    /// The outcome of the last start-screen action, such as a save that
    /// would not load.
    public internal(set) var message: StatusMessage?
    /// MAP-PACK-99: the city and the text of ``message`` while it says
    /// that city's map pack is not here yet (``refreshMapPackMessage()``).
    /// Decision 1812 (H4): tracks whether ``mapPackMessage`` started from an
    /// unreadable-pack notice (which stays intact until the player starts
    /// redownloading or the city reloads cleanly) or a missing-pack notice.
    private enum MapPackMessageOrigin {
        case notDownloaded
        case unreadable
    }

    @ObservationIgnored private var mapPackMessage: (city: OverseasMap, text: String, origin: MapPackMessageOrigin)?
    public let language: DisplayLanguage

    /// The reference's `AUTOSAVE_INTERVAL_MS`: 15 minutes.
    public nonisolated static let autosaveInterval: Duration = .seconds(900)

    /// Who lives where on real-world maps in Taiwan, handed to every game
    /// it starts (``GameSession/population``); `nil` without the app's
    /// bundled grid, or while it is read (``isLoadingRealWorldData``).
    public var population: PopulationGrid?

    /// The ground of each open city outside Taiwan (decision 712), read
    /// with the real-world data: empty while no city is open.
    public var overseasGrounds: [OverseasGround] = []

    /// Decision 858: the open cities whose map pack is not on the device
    /// yet, read with the real-world data. A game on one's map gets no
    /// ground at all (as while the data is read) rather than Taiwan's, and
    /// a save on it is not opened (``awaitedCity(of:)``).
    public var overseasAwaited: [OverseasPlace] = []

    /// Decision 1331: the open cities whose map pack is on the device but
    /// could not be read, read with the real-world data. A game on one's
    /// map gets no ground, as one awaited (``awaitedCity(of:)``), and a
    /// save on it is not opened (``unplayable(_:)``).
    public var overseasUnreadable: [OverseasPlace] = []

    /// Decision 858: the city whose map `world` is on while that city's
    /// map pack is not on the device, or `nil`. Decision 1331: or is there
    /// and cannot be read.
    /// Decision 1341: or is there in an earlier version, whose map does
    /// not reach as far as `world`'s (``outdatedCity(of:)``).
    public func awaitedCity(of world: GameWorld) -> OverseasMap? {
        (overseasAwaited.first { $0.holds(world) } ?? overseasUnreadable.first { $0.holds(world) })?.city ?? outdatedCity(of: world)
    }

    /// Decision 1341: the open city whose map `world` is on when no map
    /// pack read holds it, or `nil`: the app's own `pack.json` of the city
    /// holds it (``carriedManifest``), or its anchor lies on a city's map
    /// read from an earlier pack (``OverseasGround/covers(_:)``). Such a
    /// game is on a map that grew since the pack on the device was made;
    /// read with that pack it would have no ground of its own, or
    /// Taiwan's, and an autosave of it would write over the player's game.
    func outdatedCity(of world: GameWorld) -> OverseasMap? {
        outdatedCity(of: SavedMap(world))
    }

    private func outdatedCity(of map: SavedMap) -> OverseasMap? {
        guard !overseasGrounds.contains(where: { $0.layout.holds(map) }) else { return nil }
        if let place = overseasPlaces.first(where: { $0.layout.holds(map) }) { return place.city }
        guard let anchor = map.geoAnchor else { return nil }
        return overseasGrounds.first { $0.covers(anchor) }?.city
    }

    /// Decision 1331: why `world` cannot be played now, or `nil` when it
    /// can: its city's map pack is not here or cannot be read, or the
    /// real-world data that says so is still being read. Asked by opening
    /// a save, starting a game, the data's arrival, and every save of the
    /// game being played (``holdsUnplayableGame``).
    public func unplayable(_ world: GameWorld) -> UnplayableMap? {
        unplayable(world, loading: isLoadingRealWorldData)
    }

    private func unplayable(_ world: GameWorld, loading: Bool) -> UnplayableMap? {
        unplayable(SavedMap(world), loading: loading)
    }

    private func unplayable(_ map: SavedMap, loading: Bool) -> UnplayableMap? {
        if let place = overseasUnreadable.first(where: { $0.layout.holds(map) }) {
            return UnplayableMap(city: place.city, reason: .unreadable)
        }
        if let place = overseasAwaited.first(where: { $0.layout.holds(map) }) {
            return UnplayableMap(city: place.city, reason: .notDownloaded)
        }
        // Known by the app's own `pack.json` of each city, before the data.
        // Decision 1341: once the data is read, a game on a city's map that
        // no pack read holds is on a map the pack on the device is too old
        // for: it is not opened, nor saved, until the pack is updated.
        guard let city = outdatedCity(of: map) else { return nil }
        return UnplayableMap(city: city, reason: loading ? .notRead : .outdated)
    }

    /// Decision 1331: the app's own `pack.json` of each open city, which
    /// says where its map lies before the real-world data is read (tests
    /// give their own: their process carries none).
    @ObservationIgnored public var carriedManifest: (OverseasMap) -> Data? = MapPack.carriedManifest {
        didSet { knownPlaces = nil }
    }

    @ObservationIgnored private var knownPlaces: [OverseasPlace]?

    /// Decision 1331: where each open city's map lies (``carriedManifest``).
    private var overseasPlaces: [OverseasPlace] {
        if let knownPlaces { return knownPlaces }
        let places = OverseasMap.allCases.filter(OverseasMaps.open.contains).compactMap { city in
            carriedManifest(city).flatMap { OverseasPlace(city: city, manifest: $0) }
        }
        knownPlaces = places
        return places
    }

    /// Decision 1331: why the game being played cannot be played, while
    /// it cannot (or, ``UnplayableMap/Reason/notRead``, is not known yet
    /// to be playable): nothing of it is saved meanwhile, so the player's
    /// saves stay as they were before it was opened. Other than while the
    /// data is read, its time stands still too.
    public private(set) var unplayableGame: UnplayableMap?

    /// Decision 1331: whether nothing of the game being played is saved
    /// (``unplayableGame``).
    public var holdsUnplayableGame: Bool { unplayableGame != nil }

    /// Who lives on `world`'s map: a city's own people on its map
    /// (decision 712), Taiwan's on any other.
    func population(for world: GameWorld) -> PopulationGrid? {
        if let ground = overseasGrounds.first(where: { $0.holds(world) }) { return ground.population }
        if awaitedCity(of: world) != nil { return nil }
        return population
    }

    /// The water on `world`'s map: a city's own on its map (decision 726;
    /// none for a pack without it), Taiwan's on any other.
    func water(for world: GameWorld) -> WaterGrid? {
        // Decision 1341: nor Taiwan's on a city's map the pack is too old for.
        if outdatedCity(of: world) != nil { return nil }
        return Self.water(for: world, grounds: overseasGrounds, awaited: overseasAwaited + overseasUnreadable, taiwan: water)
    }

    nonisolated static func water(
        for world: GameWorld, grounds: [OverseasGround], awaited: [OverseasPlace] = [], taiwan: WaterGrid?
    ) -> WaterGrid? {
        if let ground = grounds.first(where: { $0.holds(world) }) { return ground.water }
        if awaited.contains(where: { $0.holds(world) }) { return nil }
        return taiwan
    }

    /// The ground heights of `world`'s map: a city's own on its map
    /// (decision 726; none, a flat map, for a pack without them),
    /// Taiwan's on any other.
    func heights(for world: GameWorld) -> HeightGrid? {
        if let ground = overseasGrounds.first(where: { $0.holds(world) }) { return ground.heights }
        if awaitedCity(of: world) != nil { return nil }
        return heights
    }

    /// What covers the ground of `world`'s map: a city's own on its map
    /// (decision 835; none, a plain countryside, for a pack without it),
    /// Taiwan's on any other (decision 811).
    func landCover(for world: GameWorld) -> LandCoverGrid? {
        if let ground = overseasGrounds.first(where: { $0.holds(world) }) { return ground.landCover }
        if awaitedCity(of: world) != nil { return nil }
        return landCover
    }

    /// Where places and administrative districts are named on `world`'s map:
    /// a city's own `place_names.json` on its map (decision 1248; `nil` for
    /// a pack without it), Taiwan's on any other.
    public func placeNames(for world: GameWorld) -> PlaceNames? {
        if let ground = overseasGrounds.first(where: { $0.holds(world) }) { return ground.placeNames }
        if awaitedCity(of: world) != nil { return nil }
        return placeNames
    }

    /// What there is around places on real-world maps in Taiwan, handed to
    /// every game it starts (``GameSession/places``).
    public var places: PlaceGrid?

    /// Taiwan's water, the sea, rivers and lakes, on real-world maps
    /// (decision 105), handed to every game it starts
    /// (``GameSession/water``).
    public var water: WaterGrid?
    /// Taiwan's ground height (decision 124), from the app's heights file;
    /// `nil` until it is read, or without it.
    public var heights: HeightGrid?
    /// How much of the ground real buildings cover (decision 147), from
    /// the app's coverage file; `nil` until it is read, or without it.
    public var coverage: CoverageGrid?
    /// The base map (decision 400's sequel), whose roads real-world maps'
    /// land is read in with (``GameSession/baseMap``); `nil` until it is
    /// read, or without it.
    public var baseMap: BaseMapTiles?
    /// Taiwan's real bus stops (decision 424, C2), whose files are read as
    /// the bus tool asks for a place's stops (``GameSession/realBuses``);
    /// `nil` until the data is read, or without it.
    public var realBuses: RealBusLibrary?
    /// Taiwan's coach network (decision 706), whose stops a real-world map
    /// gets when its game begins; `nil` until the data is read, or without
    /// it.
    public var coachNetwork: CoachNetwork?

    /// Taiwan's place names, which new stations on real-world maps are
    /// named after (decision 159), handed to every game it starts
    /// (``GameSession/placeNames``).
    public var placeNames: PlaceNames?

    /// The sights' visitors of a year by the official count (decision
    /// 724), handed to every game it starts (``GameSession/sightVisitors``).
    public var sightVisitors: SightVisitors?
    /// What covers Taiwan's ground (decision 811), handed to every game it
    /// starts (``GameSession/landCover``).
    public var landCover: LandCoverGrid?

    /// Taiwan's real railways (stations and lines) for real-world maps, handed
    /// to every game it starts (``GameSession/railways``).
    public var railways: RealRailways?

    /// Whether the app's real-world data is being read
    /// (``loadRealWorldData(reading:)``). Until it has been, ``population``,
    /// ``places`` and ``railways`` are `nil`, and the start screen's
    /// real-world maps wait for them.
    public private(set) var isLoadingRealWorldData = false

    /// Decision 1426: the New Game card stays disabled until the data is ready.
    public var realWorldLoadingHint: String {
        language.text("Loading the map… This usually takes a few seconds.", "實景地圖載入中（約需幾秒）。")
    }

    /// Regions whose real lines cost more than the default starting cash
    /// (decision 1782): the first-map confirmation lets players know before
    /// they lock in their initial region.
    static let highStartCostRealLineRegions: Set<String> = [
        OverseasMap.fukuoka.rawValue,
        OverseasMap.kansai.rawValue,
    ]

    /// Decision 1426 / Decision 1782 / Decision 1791: ask before the game
    /// remembers the first region. Looking at the prompt or cancelling it
    /// changes no preferences.
    public func firstMapConfirmation(for id: String) -> String? {
        if isPaywallActive {
            guard case .needsFreePick(let region) = newGameAccess(forMapID: id) else { return nil }
            return MapUnlockCopy.freeConfirmTitle(region: region, in: language)
        }
        guard !isDemoMode, let map = airRoutes.firstMap(id) else { return nil }
        let name = map.regionName(in: language)
        if Self.highStartCostRealLineRegions.contains(id) {
            return language.text(
                "Start in \(name) on your first real-world map? Real lines here cost more than starting cash, so you'll need to build your own line or borrow first, or start with Taiwan, Hong Kong, or Rovaniemi (always available).",
                "要選\(name)作為第一張實景地圖嗎？這一區的真實路線需要較高資金，開局要先自己鋪線賺錢或借款，也可以先選台灣、香港或隨時可玩的羅瓦涅米。"
            )
        }
        return language.text("Start in \(name) on your first real-world map?", "要選\(name)作為第一張實景地圖嗎？")
    }

    /// Decision 1791: body message of the first-map confirmation dialog.
    public func firstMapConfirmationMessage(for id: String) -> String {
        if isPaywallActive {
            return MapUnlockCopy.freeConfirmBody(in: language)
        }
        return language.text(
            "Other regions unlock when flights begin. Rovaniemi is always available.",
            "其他地區要等航線開航後才能玩。羅瓦涅米隨時可玩。"
        )
    }

    /// Decision 1791: confirmation button title of the first-map confirmation dialog.
    public func firstMapConfirmationConfirmLabel(for id: String) -> String {
        if isPaywallActive, let region = AppStoreStarterRegionInferenceEngine.region(forMapID: id) {
            return MapUnlockCopy.freeConfirmOK(region: region, in: language)
        }
        return language.text("Start", "開始")
    }

    /// Decision 1791: cancellation button title of the first-map confirmation dialog.
    public func firstMapConfirmationCancelLabel() -> String {
        if isPaywallActive {
            return MapUnlockCopy.freeConfirmCancel(in: language)
        }
        return language.text("Cancel", "取消")
    }

    /// The real-world files that could not be read, and why
    /// (``RealWorldData/issues``); empty until they have been read.
    public private(set) var realWorldIssues: [RealDataLoadIssue] = []

    /// Decision 590: handed to every game it starts
    /// (``GameSession/worksOutPreviewsOnTheNextTurn``); the app sets it.
    @ObservationIgnored public var worksOutPreviewsOnTheNextTurn = false {
        didSet { session?.worksOutPreviewsOnTheNextTurn = worksOutPreviewsOnTheNextTurn }
    }

    /// The app's sound player, handed to every game it starts
    /// (``GameSession/playSound``); `nil` plays nothing. Going into or out
    /// of a game whooshes (``SoundCue/transition``).
    @ObservationIgnored public var playSound: (@MainActor (SoundCue) -> Void)? {
        didSet { session?.playSound = playSound }
    }

    /// The app's player of the sounds the player asks to hear
    /// (``GameSession/previewSound``, decision 883, later).
    @ObservationIgnored public var previewSound: (@MainActor (SoundCue) -> Void)? {
        didSet { session?.previewSound = previewSound }
    }

    /// The app's music, handed to every game it starts
    /// (``GameSession/duckMusic``, decision 219); back to full when a game
    /// starts or ends.
    @ObservationIgnored public var duckMusic: (@MainActor (Double) -> Void)? {
        didSet { session?.duckMusic = duckMusic }
    }

    /// The app's player of the followed train's running sound, handed to
    /// every game it starts (``GameSession/runningSound``, decision 343);
    /// silent when a game starts or ends.
    @ObservationIgnored public var runningSound: (@MainActor (RunningSound?) -> Void)? {
        didSet { session?.runningSound = runningSound }
    }

    /// The app's player of the weather's sound, handed to every game it
    /// starts (``GameSession/weatherSound``, decision 346), which tells it
    /// the game's weather at once; silent when a game ends.
    @ObservationIgnored public var weatherSound: (@MainActor (WeatherSound?) -> Void)? {
        didSet { session?.weatherSound = weatherSound }
    }

    /// Decision 1180: station crowd murmur heard while a watched train stands
    /// at or approaches a platform (<= 60×), or when near a platform in 3D view.
    @ObservationIgnored public var platformAmbienceSound: (@MainActor (PlatformAmbienceSound?) -> Void)? {
        didSet { session?.platformAmbienceSound = platformAmbienceSound }
    }

    /// Decision 1243 (PR-A1): 3D biome ambience beds, river-bridge water layer,
    /// and sparse nature accents.
    @ObservationIgnored public var biomeAmbienceSound: (@MainActor (BiomeAmbienceSound?) -> Void)? {
        didSet { session?.biomeAmbienceSound = biomeAmbienceSound }
    }

    /// Decision 1190 (`TRAIN-SIM-CAB-ANNOUNCER`): native system TTS cabin
    /// announcements while following or driving a train; `nil` stops speech.
    @ObservationIgnored public var cabAnnouncement: (@MainActor (CabAnnouncement?) -> Void)? {
        didSet { session?.cabAnnouncement = cabAnnouncement }
    }

    /// Decision 1088 (REF-MUSIC-MOOD-POOLS): tells the app the resolved
    /// ambient music mood pool whenever the camera focus or in-game period
    /// changes.
    @ObservationIgnored public var musicMoodTarget: (@MainActor (MusicMoodPool, Double) -> Void)? {
        didSet { session?.musicMoodTarget = musicMoodTarget }
    }

    /// The app's link to Game Center (decision 396), told what to report
    /// each time an achievement is checked or a challenge result kept;
    /// `nil` reports nothing.
    @ObservationIgnored public var reportToGameCenter: (@MainActor (GameCenterReport) -> Void)?

    /// Everything Game Center should know now (decision 396): the
    /// achievements unlocked and this week's best result, for the app to
    /// send once the player is signed in.
    public func gameCenterReport(at date: Date = Date()) -> GameCenterReport {
        GameCenterReport(achievements: achievements, challenges: records, at: date)
    }

    @ObservationIgnored let library: SaveLibrary
    /// Where the saves are written, one after another (decision 45,
    /// later): a save is encoded and written here, off the main thread,
    /// from a copy of the world taken on it, and whatever else reads or
    /// changes the folder waits here for the saves queued before it, so it
    /// sees the latest of them and no two writes cross.
    @ObservationIgnored private let saveQueue = DispatchQueue(label: "GameLauncher.saves", qos: .userInitiated)
    /// What the launcher keeps between launches (decision 177): the
    /// options of the next new game, whether the tutorial was done.
    public private(set) var preferences: LauncherPreferences
    /// Whether this launch is the app's first (decision 177): no
    /// preferences file was there to read.
    public let isFirstLaunch: Bool
    /// The player's best result in each challenge (decision 87), kept in
    /// the saves' folder in a file that is not a save.
    public private(set) var records: ChallengeRecords
    /// The achievements unlocked (decision 181), kept beside the challenge
    /// records in a file that is not a save.
    public private(set) var achievements: AchievementRecords
    /// The station stamps collected (decision 348), kept beside the
    /// achievements in a file that is not a save.
    public private(set) var stationStamps: StationStampRecords
    /// Decision 2322: the railway passport as last read or written
    /// (``RailPassportStore``), empty until ``openRailPassport(for:)``.
    public internal(set) var railPassport = RailPassportProgress()
    @ObservationIgnored var isRailPassportOpen = false
    /// The winter event's badges (decision 788), kept beside the
    /// achievements in a file that is not a save.
    public private(set) var winterEvent: WinterEventRecords
    /// The opening festival's badges earned (decision 2173), beside the
    /// save files.
    public private(set) var openingEvent: OpeningEventRecords

    /// Whether the demo mode is on (decision 351): set by the app from its
    /// hidden switch, only in a test build (``DemoMode``). While on, every
    /// lesson is open, a new game has unlimited funds and the whole map,
    /// and every game it starts counts nothing, as a demo.
    public var isDemoMode = false
    /// Decision 1791: 0.8.0 StoreKit 2 paywall coordinator. When `nil` or
    /// inactive, new real-world games keep the flight-unlock rules (0.7.x).
    @ObservationIgnored public var mapUnlock: AppStoreIAPCoordinator?
    /// Decision 1834: where the appearances chosen for the lines' trains are
    /// kept on the device, by the game's row (decision 1801).
    @ObservationIgnored public var trainAppearanceStore: any TrainAppearancePreferenceStore = UserDefaultsTrainAppearancePreferenceStore()
    /// Decision 1791: whether the 0.8.0 paywall is active for new real-world games.
    public var isPaywallActive: Bool { mapUnlock?.isPaywallActive == true }
    /// Decision 1791: set when a new-game entry is blocked by the paywall;
    /// the presenting screen opens `MapUnlockSheet` and clears it.
    public var pendingUnlock: IAPRegion?
    @ObservationIgnored private var isActive = false
    @ObservationIgnored private var autosaveLoop: Task<Void, Never>?
    /// The world of the last autosave taken in turn, or of the game when
    /// it began (decision 192): a game left as it was, paused, takes no
    /// slot, so it never pushes out the ones the player may go back to.
    @ObservationIgnored private var lastSlotWorld: GameWorld?
    /// Decision 502: the row of the player's saves the game being played
    /// is kept in (``SaveLibrary/Entry/row``), or `nil` until it is first
    /// saved. Save Game writes that row again; its autosaves name it.
    public private(set) var gameRow: String?
    /// Decision 1890: the player's own game as it was kept when a lesson
    /// was started from it, remembered through the lessons played one after
    /// another; `nil` once any other game is begun. Never saved, so an app
    /// opened again offers nothing (``gameBeforeLesson``).
    private var keptForLesson: SaveLibrary.Entry?
    /// Decision 1890: the game before the last one begun, as it was kept.
    @ObservationIgnored private var keptByBegin: SaveLibrary.Entry?
    @ObservationIgnored private var realWorldLoad: Task<Void, Never>?
    /// Decision 858: the last read after the first (``reloadRealWorldData(reading:)``).
    @ObservationIgnored private var realWorldReload: Task<Void, Never>?

    public init(library: SaveLibrary, language: DisplayLanguage) {
        self.library = library
        self.language = language
        records = ChallengeRecords(file: library.directory.appendingPathComponent("challenge-records.data"))
        achievements = AchievementRecords(file: library.directory.appendingPathComponent(AchievementRecords.fileName))
        stationStamps = StationStampRecords(file: library.directory.appendingPathComponent(StationStampRecords.fileName))
        winterEvent = WinterEventRecords(file: library.directory.appendingPathComponent(WinterEventRecords.fileName))
        openingEvent = OpeningEventRecords(file: library.directory.appendingPathComponent(OpeningEventRecords.fileName))
        let read = LauncherPreferences.read(from: library.directory.appendingPathComponent(Self.preferencesFileName))
        isFirstLaunch = read == nil
        preferences = read ?? LauncherPreferences()
        refresh()
        // Decision 712, continued: a player from before the maps were
        // chosen began in Taiwan; a new one chooses a first map.
        if preferences.airMapsChosen != true {
            let before = preferences.airRoutesOpened ?? []
            preferences.airRoutesOpened = preferences.hasLaunched && !before.contains(AirMap.taiwan.id) ? [AirMap.taiwan.id] + before : before
            preferences.airMapsChosen = true
            savePreferences()
        }
        if !preferences.hasLaunched {
            preferences.hasLaunched = true
            // Decision 415: nothing is new on the first launch.
            if isFirstLaunch { preferences.whatsNewSeen = WhatsNew.edition }
            savePreferences()
        }
    }

    public nonisolated static let preferencesFileName = "launcher-preferences.data"

    private func savePreferences() {
        preferences.write(to: library.directory.appendingPathComponent(Self.preferencesFileName))
    }

    /// The options the next new game starts with (decision 177), kept.
    public var newGameOptions: NewGameOptions {
        get { preferences.newGameOptions }
        set {
            guard newValue != preferences.newGameOptions else { return }
            preferences.newGameOptions = newValue
            savePreferences()
        }
    }

    /// Decision 2074: turns Taiwan's extra layers on or off at the player's
    /// word: kept, and told to ``TaiwanOverlayPackStore`` with the pack it
    /// has, so an open 3D map is built again.
    public func setTaiwanPlusEnabled(_ enabled: Bool) {
        if enabled != preferences.isTaiwanPlusEnabled {
            preferences.taiwanPlusEnabled = enabled
            savePreferences()
        }
        TaiwanOverlayPackStore.configure(enabled: enabled, pack: TaiwanOverlayPackStore.loadedPack)
    }

    /// Whether the start screen asks a first-time player to follow the
    /// station master (decision 177): until the tutorial is finished or
    /// the card closed, and not for a player who already has a game.
    public var showsFirstGameCard: Bool {
        !preferences.tutorialCompleted && !preferences.firstGameCardDismissed && entries.isEmpty
    }

    /// Closes the first-time card for good.
    public func dismissFirstGameCard() {
        guard !preferences.firstGameCardDismissed else { return }
        preferences.firstGameCardDismissed = true
        savePreferences()
    }

    /// Decision 508: whether the station master offers the tutorial before
    /// a first line, to a player who has not answered. The app's UI tests
    /// start with it off, as with the first-time card, unless a test asks.
    public var showsFirstLineOffer = true

    /// Decision 508: the player's answer to the station master's offer of
    /// the tutorial: lesson 1 at once, the game being played kept in the
    /// saves first, or each first-line step named.
    public func chooseFirstLineGuide(_ choice: FirstLineGuide.Choice) {
        // Review L2-1: `startLesson` writes the game being played first.
        // Review L3-4: the answer is kept only once lesson 1 has started,
        // so a game that could not be written, and is kept, still has the
        // station master's offer. Decision 1677: that is once the game
        // being played is written, off the main thread.
        guard choice == .tutorial else {
            keepFirstLineGuide(choice)
            return
        }
        startLesson(Lesson.all[0]) { [weak self] in
            self?.keepFirstLineGuide(.tutorial)
        }
    }

    private func keepFirstLineGuide(_ choice: FirstLineGuide.Choice) {
        guard preferences.firstLineGuide != choice else { return }
        preferences.firstLineGuide = choice
        savePreferences()
    }

    /// Whether the start screen shows the "What's New" card (decision
    /// 415): once, the first time an updated app opens.
    public var showsWhatsNew: Bool {
        WhatsNew.edition != nil && preferences.whatsNewSeen != WhatsNew.edition
    }

    /// Closes the "What's New" card until the next update's news.
    public func dismissWhatsNew() {
        guard showsWhatsNew else { return }
        preferences.whatsNewSeen = WhatsNew.edition
        savePreferences()
    }

    func noteTutorialStepToResume(_ step: String?) {
        guard step != preferences.tutorialStepToResume else { return }
        preferences.tutorialStepToResume = step
        savePreferences()
    }

    func noteTutorialCompleted() {
        guard !preferences.tutorialCompleted else { return }
        preferences.tutorialCompleted = true
        savePreferences()
    }

    /// The newest autosave that can be loaded, if there is one: the game
    /// Continue goes on with.
    public var autosave: SaveLibrary.Entry? {
        entries.first { $0.kind == .autosave && $0.problem == nil }
    }

    /// The other autosaves that can be loaded (decision 192), the newest
    /// first: the game as it was some minutes before.
    public var olderAutosaves: [SaveLibrary.Entry] {
        entries.filter { $0.kind == .autosave && $0.problem == nil && $0 != autosave }
    }

    /// The player's own saves, and autosaves that cannot be loaded.
    public var otherSaves: [SaveLibrary.Entry] {
        entries.filter { $0.kind == .manual || $0.problem != nil }
    }

    /// The autosaves of the game being played that can be loaded, the
    /// newest first, read now (decision 192): what the game menu offers to
    /// go back to. Reads the autosaves alone, after the saves queued, off
    /// the main thread: six saves of the high-speed demo take some 0.4 s.
    /// With none, the game's status line says when there will be one.
    public func autosavesToGoBackTo() async -> [SaveLibrary.Entry] {
        let library = library
        let read = await withCheckedContinuation { (read: CheckedContinuation<[SaveLibrary.Entry], Never>) in
            saveQueue.async { read.resume(returning: library.autosaves()) }
        }
        let autosaves = read.filter { $0.problem == nil }
        if autosaves.isEmpty {
            session?.message = StatusMessage(kind: .failure, text: language.text(
                "There is no autosave to go back to yet: one is taken every 15 minutes of play.",
                "還沒有可以回去的自動存檔：遊戲中每 15 分鐘會存一份。"
            ))
        }
        return autosaves
    }

    public func refresh() {
        let library = library
        listRead &+= 1
        // PERF-DEVICE 1: nor does the main thread wait out an iCloud round.
        savesWaiting.queued()
        let savesWaiting = savesWaiting
        entries = saveQueue.sync {
            savesWaiting.began()
            return library.entries()
        }
    }

    /// Counts the reads of the list of saves, so a read in the background
    /// (``refreshInBackground()``) does not put back a list older than one
    /// read since.
    @ObservationIgnored private var listRead = 0

    /// ``refresh()`` off the main thread (decision 497, P2-2): reading the
    /// list decodes the head of every save, some 70 ms a save, after the
    /// saves and the iCloud round queued before it. The list stays as it
    /// was until then.
    @discardableResult
    public func refreshInBackground() -> Task<Void, Never> {
        let library = library
        listRead &+= 1
        let read = listRead
        let (listed, report) = AsyncStream.makeStream(of: [SaveLibrary.Entry].self)
        saveQueue.async {
            report.yield(library.entries())
            report.finish()
        }
        return Task {
            for await list in listed where listRead == read {
                entries = list
            }
        }
    }

    // MARK: - iCloud (decision 397)

    /// The saves' folder in the player's iCloud, or `nil` without one
    /// (iCloud signed out, iCloud Drive off for the app, or a build that
    /// may not use it): set by the app. Asked on the saves' queue, off the
    /// main thread, before every round. `nil` (as in the tests) keeps the
    /// saves on the device alone, as before.
    @ObservationIgnored public var cloudSaveFolder: (@Sendable () -> (any SaveSyncFolder)?)?

    /// Whether the saves are kept in iCloud too: a round running, or what
    /// the last one left (decision 397, later).
    public private(set) var cloudSaves: CloudSaves = .off

    /// Where each save on the device stands with iCloud after the last
    /// round, by its file name (``SaveLibrary/Entry/id``); empty without
    /// iCloud. Kept while a round runs.
    public private(set) var cloudMarks: [String: CloudSaveMark] = [:]

    /// The mark of `entry`'s save, or `nil` (no iCloud, or a save never
    /// copied: the autosaves taken in turn).
    public func cloudMark(of entry: SaveLibrary.Entry) -> CloudSaveMark? {
        cloudMarks[entry.id]
    }

    /// The number of the last round asked for: only its end says how
    /// things stand, as rounds may end out of turn.
    @ObservationIgnored private var latestRound = 0

    /// The saves kept twice since the player last heard of them: changed
    /// here and on another device, the other's added as a save of the
    /// player's own (``SaveSync/Outcome/keptBoth``).
    @ObservationIgnored private var keptTwiceToTell = 0

    /// Whether a game is open, for a round on the saves' queue: a game
    /// started while a start screen's round runs is not written under.
    @ObservationIgnored let gameIsOpen = GameOpenFlag()
    /// PERF-DEVICE 1: saves queued behind an iCloud round, which then
    /// ends early (``SaveSync/run(local:cloud:state:mode:language:now:isGameOpen:keeping:moving:yielding:)``).
    @ObservationIgnored private let savesWaiting = SavesWaiting()

    /// Keeps the saves and the copy in iCloud in step (decision 397), after
    /// the saves queued before, off the main thread. On the start screen
    /// both ways; in a game, the device's saves are never written over or
    /// deleted (``SaveSync/Mode/keepingDevice``). Does nothing, and `nil`,
    /// without ``cloudSaveFolder``. The list of saves is read again on the
    /// start screen when the round changed the device's saves.
    @discardableResult
    public func syncSaves(at date: Date = Date()) -> Task<Void, Never>? {
        guard let folder = cloudSaveFolder else { return nil }
        let (library, language, gameIsOpen, savesWaiting) = (library, language, gameIsOpen, savesWaiting)
        let mode: SaveSync.Mode = session == nil ? .full : .keepingDevice
        let (done, report) = AsyncStream.makeStream(of: SaveSync.Outcome?.self)
        let begun = gamesBegun
        latestRound += 1
        let round = latestRound
        if cloudSaves != .iCloudOff {
            cloudSaves = .syncing
        }
        saveQueue.async {
            report.yield(Self.syncRound(
                library: library, cloud: folder(), mode: mode, language: language, at: date, isGameOpen: gameIsOpen,
                savesWaiting: savesWaiting
            ))
            report.finish()
        }
        return Task {
            for await outcome in done {
                noteSync(outcome, at: date, round: round, begun: begun)
            }
        }
    }

    /// The list's Sync Now: a round at once, which asks iCloud for the
    /// saves it has not brought to the device yet too. Nothing while one
    /// runs, or without iCloud.
    @discardableResult
    public func syncNow(at date: Date = Date()) -> Task<Void, Never>? {
        guard cloudSaveFolder != nil, cloudSaves != .syncing else { return nil }
        return syncSaves(at: date)
    }

    /// One round between `library` and `cloud`, from and to the state kept
    /// beside the saves; `nil` without `cloud`.
    private nonisolated static func syncRound(
        library: SaveLibrary, cloud: (any SaveSyncFolder)?, mode: SaveSync.Mode, language: DisplayLanguage, at date: Date,
        isGameOpen: GameOpenFlag, savesWaiting: SavesWaiting
    ) -> SaveSync.Outcome? {
        guard let cloud else { return nil }
        let stateFile = library.directory.appendingPathComponent(SaveSync.stateFileName)
        var state = SaveSync.State.read(from: stateFile)
        var outcome = SaveSync.run(
            local: DirectorySaveFolder(directory: library.directory), cloud: cloud, state: &state, mode: mode, language: language, now: date,
            isGameOpen: { isGameOpen.value }, keeping: { try library.keepBeforeReplacing($0) },
            moving: { try library.moveRow(from: $0, to: $1) }, yielding: { savesWaiting.any }
        )
        // A state left as it was is safe: what the round did left both
        // sides the same, and the next round sees them so.
        do {
            try FileManager.default.createDirectory(at: library.directory, withIntermediateDirectories: true)
            try state.write(to: stateFile)
        } catch {
            outcome.isIncomplete = true
        }
        return outcome
    }

    private func noteSync(_ outcome: SaveSync.Outcome?, at date: Date, round: Int, begun: Int) {
        // A later round asked for says how things stand, ended or not.
        if round == latestRound {
            cloudSaves = CloudSaves.after(outcome, at: date)
            cloudMarks = Dictionary(uniqueKeysWithValues: (outcome?.marks ?? [:]).map { ($0.key + ".json", $0.value) })
        }
        guard let outcome else { return }
        // Decision 502: this device's game moved to a row of its own. Not
        // for a game begun since the round started (the third review's 2):
        // its row is the one it was begun from.
        if gamesBegun == begun, let row = gameRow, let moved = outcome.movedRows[row] {
            gameRow = moved
            // Decision 795: and its livery with it.
            if let lines = preferences.christmasLiveries?[row] {
                preferences.christmasLiveries?[row] = nil
                preferences.christmasLiveries?[moved] = lines
                savePreferences()
            }
            if let lines = preferences.openingLiveries?[row] {
                preferences.openingLiveries?[row] = nil
                preferences.openingLiveries?[moved] = lines
                savePreferences()
            }
            // Decision 983: and its trains' paints.
            if let paints = preferences.trainPaints?[row] {
                preferences.trainPaints?[row] = nil
                preferences.trainPaints?[moved] = paints
                savePreferences()
            }
            // Decision 1834: and its trains' appearances.
            let appearances = trainAppearanceStore.load(forSaveRow: row)
            if appearances.allowsWriteBack, !appearances.snapshot.isEmpty {
                trainAppearanceStore.save(appearances.snapshot, forSaveRow: moved)
                trainAppearanceStore.clear(forSaveRow: row)
            }
        }
        keptTwiceToTell += outcome.keptBoth.count
        guard session == nil else { return }
        if !outcome.downloaded.isEmpty || !outcome.deleted.isEmpty || !outcome.keptBoth.isEmpty {
            refresh()
        }
        tellOfSavesKeptTwice()
    }

    /// Says on the start screen that saves were kept twice, once.
    private func tellOfSavesKeptTwice() {
        guard keptTwiceToTell > 0 else { return }
        message = StatusMessage(kind: .success, text: CloudSaves.keptTwiceText(keptTwiceToTell, in: language))
        keptTwiceToTell = 0
    }

    // MARK: - Starting a game

    /// Starts a new game: on a blank map, bought tile by tile as the
    /// railway grows (decision 160), or with `anchor` on a real-world map
    /// with its middle there (Stage E2). A place of Taiwan, with the app's
    /// people, is the island bought tile by tile from the 32 km round it
    /// (decision 167, ``RealWorldExpansion``; 16 km before decision 992);
    /// any other place is a 16 km map.
    ///
    /// Decision 177: it starts with the player's ``newGameOptions``
    /// (standard unless changed): the cash, the disruptions, the rules
    /// the new game turns on and the seed; and on a real-world map, the
    /// ground (decision 198).
    public func startNewGame(at anchor: GeoAnchor? = nil) {
        let map = anchor.flatMap { RealWorldExpansion(around: $0) } == nil ? nil : AirMap.taiwan.id
        if let map, !canTakeMap(map) { return }
        begin(Self.newWorld(at: anchor, options: newGameOptions, data: newWorldData, demo: isDemoMode), keepingAutosave: true, taking: map)
    }

    /// What building a new game's world reads of the real-world data: a
    /// copy, so it can be built off the main actor.
    struct NewWorldData: Sendable {
        let population: PopulationGrid?
        let places: PlaceGrid?
        let water: WaterGrid?
        let coverage: CoverageGrid?
        let heights: HeightGrid?
        /// The county a map starts in (decision 332).
        var placeNames: PlaceNames?
    }

    var newWorldData: NewWorldData {
        NewWorldData(population: population, places: places, water: water, coverage: coverage, heights: heights,
                     placeNames: placeNames)
    }

    /// The world ``startNewGame(at:)`` begins: its rules, without the
    /// launcher, so ``openRealWorldGame(at:)`` builds the same one off the
    /// main actor.
    ///
    /// In the demo mode (`demo`, decision 351) the world has unlimited
    /// funds, and its map is not bought tile by tile: a place of Taiwan is
    /// the same island-wide world with no tile to buy, its land read in
    /// round the stations as on the whole of Taiwan, and a blank map is
    /// whole from the start.
    nonisolated static func newWorld(at anchor: GeoAnchor?, options: NewGameOptions, data: NewWorldData, demo: Bool = false) -> GameWorld {
        let world = layOutWorld(at: anchor, ridersStep: ridersStep(at: anchor, data: data, demo: demo), options: options, data: data, demo: demo)
        return anchor == nil ? world : grounded(world, options.ground, heights: data.heights)
    }

    /// The first step of ``newWorld(at:options:data:demo:)`` (decision
    /// 473): the riders' step of a real-world map bought tile by tile,
    /// counted from the people round `anchor`; `nil` for any other map.
    nonisolated static func ridersStep(at anchor: GeoAnchor?, data: NewWorldData, demo: Bool) -> Int64? {
        guard !demo, let anchor, let population = data.population, let expansion = RealWorldExpansion(around: anchor) else { return nil }
        return expansion.ridersStep(population: population, places: data.places, water: data.water)
    }

    /// The second step of ``newWorld(at:options:data:demo:)``: the world,
    /// with its options, before it is grounded (``grounded(_:_:heights:)``,
    /// the last step).
    nonisolated static func layOutWorld(at anchor: GeoAnchor?, ridersStep: Int64?, options: NewGameOptions, data: NewWorldData, demo: Bool) -> GameWorld {
        let seed = options.eventSeed()
        let cap = ModeShiftCounties.cap(at: anchor, in: data.placeNames)
        if let anchor, let population = data.population, let expansion = RealWorldExpansion(around: anchor) {
            var world: GameWorld
            if demo {
                world = GameWorld.newGame(anchor: expansion.anchor, bounds: expansion.bounds, balance: options.startingBalance, eventSeed: seed, land: [])
                world.setLandOnDemand()
            } else {
                let step = ridersStep ?? expansion.ridersStep(population: population, places: data.places, water: data.water)
                world = GameWorld.newRealWorldExpansionGame(expansion, ridersStep: step, balance: options.startingBalance, eventSeed: seed)
            }
            options.apply(to: &world, modeShiftCap: cap)
            if demo { world.setUnlimitedFunds(true) }
            return world
        }
        var world = GameWorld.newGame(
            anchor: anchor, balance: options.startingBalance, eventSeed: seed, land: anchor.flatMap { land(at: $0, data: data) },
            water: anchor.map { water(at: $0, data: data) } ?? [], steep: anchor.map { steep(at: $0, data: data) } ?? [],
            buysMap: anchor == nil && options.buysMap && !demo
        )
        // Decision 1025: how dear the places of a map whose land came all
        // at once are.
        if let anchor, !world.land.cells.isEmpty, let prices = data.coverage?.landPrice {
            try? world.setLandLocations(prices.locations(frame: RealWorldFrame(anchor: anchor, bounds: world.bounds), bounds: world.bounds))
        }
        options.apply(to: &world, modeShiftCap: cap)
        if demo { world.setUnlimitedFunds(true) }
        return world
    }

    /// What the loading screen shows while ``openRealWorldGame(at:)`` (or
    /// a demo) builds its map (decision 307); `nil` otherwise.
    public private(set) var realWorldLoading: RealWorldLoading?

    /// Starts a new game on the real-world map round `anchor`, as
    /// ``startNewGame(at:)`` does, but built off the main actor with the
    /// loading screen showing meanwhile (``realWorldLoading``, decision
    /// 307): a place of Taiwan reads the land of a whole tile. Returns the
    /// task, or `nil` while a map is being built already. A game started
    /// meanwhile stays.
    ///
    /// Decision 473: it is built in steps (``LoadingStep``), the same calls
    /// as ``newWorld(at:options:data:demo:)`` in the same order, so the
    /// screen shows each as it finishes; ``cancelLoading()`` stops it
    /// before the next.
    ///
    /// Decision 2552: whether the map is open is asked before it is built;
    /// it is taken as the game begins, so a loading stopped takes nothing.
    @discardableResult
    public func openRealWorldGame(at anchor: GeoAnchor) -> Task<Void, Never>? {
        guard realWorldLoading == nil, !isOpeningADemo else { return nil }
        // Decision 712, continued: a place in Taiwan is on Taiwan's map.
        let map = RealWorldExpansion(around: anchor) == nil ? nil : AirMap.taiwan.id
        if let map, !canTakeMap(map) { return nil }
        let (options, data, demo) = (newGameOptions, newWorldData, isDemoMode)
        let counts = !demo && data.population != nil && RealWorldExpansion(around: anchor) != nil
        let grounds = data.heights != nil && options.ground == .real
        let steps: [LoadingStep] = (counts ? [.countingPeople] : []) + [.layingOutMap] + (grounds ? [.shapingGround] : [])
        let run = showLoading(RealWorldLoading(place: RealWorldLoading.placeName(near: anchor, in: placeNames, language: language), steps: steps))
        return Task {
            var riders: Int64?
            if counts {
                guard let step = await run.step({ _ in Self.ridersStep(at: anchor, data: data, demo: demo) }) else { return }
                riders = step
            }
            let ridersStep = riders
            guard var world = await run.step({ _ in
                Self.layOutWorld(at: anchor, ridersStep: ridersStep, options: options, data: data, demo: demo)
            }) else { return }
            if grounds {
                let laidOut = world
                guard let grounded = await run.step({ _ in Self.grounded(laidOut, options.ground, heights: data.heights) }) else { return }
                world = grounded
            }
            guard finishLoading(run) else { return }
            guard session == nil else { return }
            begin(world, keepingAutosave: true, isDemo: demo, taking: map)
        }
    }

    // MARK: - The loading screen's steps (decision 473)

    /// The loading on the screen (``realWorldLoading``), whose button
    /// stops it (``cancelLoading()``); `nil` while none shows.
    @ObservationIgnored private var shownRun: LoadingRun?

    /// Decision 2560: the builds of every loading, one at a time.
    @ObservationIgnored let builds = BuildLine()

    /// Decision 2560: runs builds off the main actor one after another. A
    /// step of a loading the player stopped cannot always end part way; a
    /// loading started right after waits for it, so two worlds are never
    /// built at once (twice the memory, which iOS ends the app for).
    @MainActor
    final class BuildLine {
        private var last: Task<Void, Never>?

        /// Queues `work` after the builds queued before it; `nil` when it
        /// was cancelled before it began.
        func run<T: Sendable>(_ work: @escaping @Sendable () -> T?) -> Task<T?, Never> {
            let before = last
            let build = Task.detached(priority: .userInitiated) { () -> T? in
                await before?.value
                return Task.isCancelled ? nil : work()
            }
            last = Task.detached(priority: .userInitiated) { _ = await build.value }
            return build
        }

        /// Returns once every build queued so far has ended.
        func finished() async {
            await last?.value
        }
    }

    /// One loading: its steps as they finish, and its meter, shared with
    /// the step running off the main actor.
    @MainActor
    final class LoadingRun {
        /// Which loading this is: only it can release what it holds
        /// (``GameOpenFlag/endLoading(_:)``).
        nonisolated let id = UUID()
        private(set) var loading: RealWorldLoading
        let meter = LoadingMeter()
        private let builds: BuildLine
        /// Cancels the step being built, if any.
        private var stopBuilding: (() -> Void)?
        /// Puts the launcher back as it was before the loading: called
        /// when the player stops it.
        var undo: () -> Void = {}
        /// Where each change of ``loading`` goes: the screen, while it
        /// shows this run.
        var publish: (RealWorldLoading) -> Void = { _ in }

        init(_ loading: RealWorldLoading, builds: BuildLine? = nil) {
            self.loading = loading
            self.builds = builds ?? BuildLine()
        }

        /// Stops the loading: the step being built ends as soon as it can,
        /// one still waiting for its turn never begins.
        func cancel() {
            meter.cancel()
            stopBuilding?()
        }

        /// Whether every step has finished: the game is opening.
        var isDone: Bool { loading.done == loading.steps.count }

        /// How often the share of a step done is looked at while it runs.
        nonisolated static let meterInterval: Duration = .milliseconds(250)

        /// Runs one step off the main actor, the screen showing its share
        /// done meanwhile, and marks it finished: the step's result, or
        /// `nil` when the loading was stopped before it ended. A step
        /// cannot be stopped part way (only reading roads stops early,
        /// and its result is thrown away), so at most this one step runs
        /// on after the player stops it. Decision 2560: it waits for such a
        /// step of the loading before it.
        func step<T: Sendable>(_ work: @escaping @Sendable (LoadingMeter) -> T) async -> T? {
            guard !meter.isCancelled else { return nil }
            let meter = meter
            meter.reset()
            let watching = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: Self.meterInterval)
                    guard let self, !Task.isCancelled, !meter.isCancelled else { return }
                    self.set(self.loading.counting(meter.share))
                }
            }
            let build = builds.run { () -> T? in
                guard !meter.isCancelled else { return nil }
                let made = work(meter)
                // Thrown away here, before the next build begins.
                return meter.isCancelled ? nil : made
            }
            stopBuilding = { build.cancel() }
            let result = await build.value
            stopBuilding = nil
            watching.cancel()
            guard !meter.isCancelled, let result else { return nil }
            set(loading.advanced())
            return result
        }

        /// Marks a step done that ran elsewhere (a save, read on the
        /// launcher's save queue); `false` once the loading was stopped.
        func finishedElsewhere() -> Bool {
            guard !meter.isCancelled else { return false }
            set(loading.advanced())
            return true
        }

        private func set(_ loading: RealWorldLoading) {
            self.loading = loading
            publish(loading)
        }
    }

    /// Starts a loading and shows its screen.
    private func showLoading(_ loading: RealWorldLoading, undo: @escaping () -> Void = {}) -> LoadingRun {
        let run = LoadingRun(loading, builds: builds)
        run.undo = undo
        show(run)
        return run
    }

    private func show(_ run: LoadingRun) {
        shownRun = run
        realWorldLoading = run.loading
        run.publish = { [weak self, weak run] loading in
            guard let self, let run, self.shownRun === run else { return }
            self.realWorldLoading = loading
        }
    }

    /// Ends `run`, its screen going away: `false` when the player stopped
    /// it, whose screen went already.
    private func finishLoading(_ run: LoadingRun) -> Bool {
        guard !run.meter.isCancelled else { return false }
        if shownRun === run {
            shownRun = nil
            realWorldLoading = nil
        }
        return true
    }

    /// Stops the loading on the screen (its button, decision 473): the
    /// screen goes at once and the player is back where they were (the
    /// start screen, or the game a save was read from); no part of the
    /// game being built is kept or opened, and the step running stops
    /// as soon as it can (reading roads at its next tile; another at its
    /// end, its result thrown away), which the next loading waits for
    /// (decision 2560, ``BuildLine``). Nothing without a loading screen.
    public func cancelLoading() {
        guard let run = shownRun else { return }
        run.cancel()
        shownRun = nil
        realWorldLoading = nil
        run.undo()
    }

    /// Starts a new game on the whole of Taiwan (decision 88), its land
    /// read in round each station as it is built.
    public func startWholeTaiwan() {
        guard canTakeMap(AirMap.taiwan.id) else { return }
        let options = newGameOptions
        var world = GameWorld.newWholeTaiwanGame(balance: options.startingBalance, eventSeed: options.eventSeed())
        options.apply(to: &world, modeShiftCap: ModeShiftCounties.wholeTaiwanCap)
        if isDemoMode { world.setUnlimitedFunds(true) }
        begin(Self.grounded(world, options.ground, heights: heights), keepingAutosave: true, taking: AirMap.taiwan.id)
    }

    /// Starts a new game on the map of `city` (decision 712): as large as
    /// its map pack says, its land read in round each station as it is
    /// built. `false`, with a message, while the city's ground is not read
    /// (the real-world data still loading, or the city not open).
    ///
    /// Decision 992: on a map that buys its land, the game starts with four
    /// tiles, or with the whole map open when `wholeMap` (counting no
    /// achievements); a demo has the whole map, as on Taiwan.
    /// Decision 999: on a map with places to begin round
    /// (``MapPack/Layout/starts``), round the `start`th of them.
    @discardableResult
    public func startOverseasMap(_ city: OverseasMap, wholeMap: Bool = false, start: Int = 0) -> Bool {
        // Decision 1791: purchase takes precedence over downloading a map pack.
        if isPaywallActive, case .locked(let region) = newGameAccess(forMapID: city.rawValue) {
            pendingUnlock = region
            return false
        }
        guard let ground = overseasGrounds.first(where: { $0.city == city }) else {
            // Decision 858: its map pack is not on the device yet.
            // Decision 1118: one that comes only at the player's word is
            // asked for now.
            let awaited = overseasAwaited.contains { $0.city == city }
            if awaited { askForMapPack(of: city) }
            if awaited {
                sayNotDownloaded(city)
            } else if overseasUnreadable.contains(where: { $0.city == city }) {
                // Decision 1331: its pack is here and cannot be read.
                sayUnreadable(city)
            } else {
                message = StatusMessage(kind: .failure, text: language.text("The real-world data is not ready yet.", "實景資料還沒準備好。"))
            }
            return false
        }
        // Decision 712: the city's flights open its map.
        guard canTakeMap(city.rawValue) else { return false }
        let options = newGameOptions
        var world = GameWorld.newOverseasGame(
            ground, wholeMap: wholeMap || isDemoMode, balance: options.startingBalance, eventSeed: options.eventSeed(), start: start
        )
        options.apply(to: &world, modeShiftCap: ModeShiftCounties.cap(for: city))
        if isDemoMode { world.setUnlimitedFunds(true) }
        // Decision 1786: pre-approve opening construction financing on
        // high-cost overseas maps (Kansai and Kyushu) under standard limited-
        // funds management rules so players can buy a real line immediately.
        let starterLoan = RegionalStarterLoan.apply(
            to: &world, city: city, start: start, wholeMap: wholeMap || isDemoMode, isDemo: isDemoMode
        )
        // Decision 726: on the city's own ground, when its pack has heights.
        // Decision 1229: once the base pack is present, start immediately and
        // ask for the chosen start's optional prefecture part in the background.
        let startingPart = (!wholeMap && !isDemoMode) ? city.partFolder(forStartIndex: start) : nil
        guard begin(
            Self.grounded(world, options.ground, heights: ground.heights), keepingAutosave: true, startingPart: startingPart, taking: city.rawValue
        ) else {
            return false
        }
        if let starterLoan, let started = session {
            let currency = started.displayCurrency
            started.news.add(day: 0, .success) { starterLoan.noticeText(in: $0, currency: currency) }
            if started.message == nil {
                started.isMessageKeptOutOfNews = true
                started.message = StatusMessage(kind: .success, text: starterLoan.noticeText(in: language, currency: currency))
                started.isMessageKeptOutOfNews = false
            }
        }
        return true
    }

    /// `world`, a new real-world game, with ground (decision 124) when the
    /// app has its heights file and `ground` is real: the network tool
    /// reads the ground in as track comes to it. Without the file, or on
    /// flat ground (decision 198), the map stays flat and its track level,
    /// in the game and in its saves.
    nonisolated private static func grounded(_ world: GameWorld, _ ground: NewGameOptions.Ground, heights: HeightGrid?) -> GameWorld {
        guard heights != nil, ground == .real else { return world }
        var world = world
        try? world.mapGround()
        return world
    }

    /// Starts a new game on a blank map with `challenge`'s goals (decision
    /// 86), its towns drawn from a new seed. The Pingxi challenge reads its
    /// roads first (``beginReadingRoads(of:place:isDemo:)``): the task that
    /// opens it, or `nil` for the rest, which open at once.
    @discardableResult
    public func startChallenge(_ challenge: Challenge) -> Task<Void, Never>? {
        switch challenge.map {
        case .blank:
            begin(.newGame(challenge: challenge, eventSeed: .random(in: .min ... .max)), keepingAutosave: true)
        case .pingxi:
            // Decision 90: on the real-world demo's map, which waits for the
            // real railways, read at launch.
            guard let railways else {
                message = StatusMessage(kind: .failure, text: language.text(
                    "The real-world data is not ready yet.", "實景資料還沒準備好。"
                ))
                return nil
            }
            return beginReadingRoads(
                of: PingxiChallenge.make(
                    in: language, railways: railways, land: land(at: RealWorldDemo.anchor), water: water(at: RealWorldDemo.anchor),
                    steep: steep(at: RealWorldDemo.anchor)
                ),
                place: language.text("Pingxi Line", "平溪線"), isDemo: false
            )
        case .liuMingchuan:
            // Decision 153: the map from Keelung to Hsinchu, its towns read
            // in round the places the milestones name, and its ground. Its
            // towns are the real-world data's, read at launch.
            guard population != nil else {
                message = StatusMessage(kind: .failure, text: language.text(
                    "The real-world data is not ready yet.", "實景資料還沒準備好。"
                ))
                return nil
            }
            var world = LiuMingchuanChallenge.make(eventSeed: .random(in: .min ... .max))
            GameSession.readLand(
                within: WholeTaiwan.landReach, of: LiuMingchuanChallenge.towns.map(\.point), in: &world, population: population, places: places,
                water: water, coverage: coverage
            )
            begin(Self.grounded(world, .real, heights: heights), keepingAutosave: true)
        case .branchLine(let id):
            // Decision 289: as the Liu Mingchuan challenge's, the line's map,
            // its towns read in round the line's places, and its ground.
            guard population != nil, let line = BranchLineChallenge.line(id) else {
                message = StatusMessage(kind: .failure, text: language.text(
                    "The real-world data is not ready yet.", "實景資料還沒準備好。"
                ))
                return nil
            }
            var world = line.make(eventSeed: .random(in: .min ... .max))
            GameSession.readLand(
                within: WholeTaiwan.landReach, of: line.townPoints, in: &world, population: population, places: places, water: water, coverage: coverage
            )
            begin(Self.grounded(world, .real, heights: heights), keepingAutosave: true)
        }
        return nil
    }

    /// Starts the week's challenge (decision 87): the map every player gets
    /// in the week containing `date`, Taiwan time.
    public func startWeeklyChallenge(at date: Date = Date()) {
        begin(.newGame(weekly: WeeklyChallenge(containing: date)), keepingAutosave: true)
    }

    /// Keeps the game's challenge result if it is the player's best
    /// (decision 87), and says so on the status line.
    public func recordChallengeResult(at date: Date = Date()) {
        if let session { recordResult(of: session, at: date) }
    }

    /// ``recordChallengeResult(at:)`` of `session`. Decision 351: a game of
    /// the demo mode, as a demo, keeps nothing.
    func recordResult(of session: GameSession, at date: Date = Date()) {
        guard !session.news.isDemo else { return }
        recordLessonResult(of: session.world)
        guard records.record(session.world, at: date),
              let record = session.world.scenario.flatMap({ records.best[$0.scenario.id] }) else { return }
        reportToGameCenter?(gameCenterReport(at: date))
        session.message = StatusMessage(kind: .success, text: language.text("New best! \(record.text(in: language))", "刷新紀錄！\(record.text(in: language))"))
    }

    /// Unlocks the achievements `session`'s world meets (decision 181),
    /// unless it is a demo or a game with unlimited funds or easier money
    /// rules (decisions 200 and 2257,
    /// read from the world, so a save opened again still counts nothing),
    /// and says so in the game.
    func checkAchievements(of session: GameSession, at date: Date = Date()) {
        // Decision 266: nor do the lessons count.
        // 2026-11-14: nor the whole of Taiwan, open from the start, as
        // the map picker says (fair to the maps bought tile by tile).
        // Decision 992: nor a city's map opened whole.
        guard !session.news.isDemo, session.tutorial == nil, session.lesson == nil, !session.world.moneyRulesCountNoFeats,
              !session.world.isWholeTaiwan, !session.world.wholeMapOpen else { return }
        let facts = AchievementFacts(world: session.world)
        let scope = Self.achievementScope(of: session.world)
        let unlocked = achievements.unlock(meeting: facts, at: date, only: scope)
        session.noteAchievements(unlocked)
        // Decision 396: the progress too, so Game Center shows how far.
        reportToGameCenter?(GameCenterReport(achievements: achievements, facts: facts, scope: scope, challenges: records, at: date))
    }

    /// Settles the company's monotonic 15-tier rank at midnight (decision 1804).
    /// Records the highest title reached in `session.news` (`.news.json`) and,
    /// when at least one new tier was reached, posts a single promotion notice
    /// (news item, status line and chime; never a modal sheet), naming the
    /// highest title even if several tiers were crossed in one day. Demos,
    /// tutorials, lessons, unlimited-funds games and scenarios are skipped.
    @discardableResult
    func checkCompanyRankPromotion(of session: GameSession, rank: CompanyRank? = nil) -> CompanyTitle? {
        guard !session.news.isDemo, session.tutorial == nil, session.lesson == nil,
              !session.world.moneyRulesCountNoFeats, session.world.scenario == nil,
              session.news.unrecognizedCompanyTitleIdentifier == nil
        else { return nil }
        let evaluated = rank ?? CompanyRank(world: session.world, highestTitle: session.news.highestCompanyTitle)
        let earned = evaluated.earnedTitle
        let previous = session.news.highestCompanyTitle ?? .traineeClerk
        guard earned > previous else { return nil }
        session.news.highestCompanyTitle = earned
        session.noteCompanyPromotion(to: earned)
        return earned
    }

    /// Earns the winter event's badge of this week (decision 788) when
    /// `session`'s network meets its mission, by the device's date. As the
    /// achievements, the demos, the tutorial and the lessons earn none:
    /// their networks are not the player's. A game with unlimited funds
    /// earns them: a badge is a keepsake, not a feat.
    func checkWinterEvent(of session: GameSession, at date: Date = Date(), calendar: Calendar = WinterEvent.calendar()) {
        // Decision 795: whether the livery can be chosen, each midnight.
        session.christmasLiveryAvailable = winterEvent.liveryIsAvailable(at: date, calendar: calendar)
        guard !session.news.isDemo, session.tutorial == nil, session.lesson == nil,
              WinterEvent.mission(at: date, calendar: calendar) != nil else { return }
        let facts = WinterMissionFacts(world: session.world, liveried: session.christmasLiveryLines)
        guard let mission = winterEvent.earn(meeting: facts, at: date, calendar: calendar) else { return }
        session.noteWinterBadge(mission)
        session.christmasLiveryAvailable = winterEvent.liveryIsAvailable(at: date, calendar: calendar)
    }

    /// Decision 795: gives `session` the lines `row` wore the Christmas
    /// livery on (kept on the device, not in the save), whether it can be
    /// chosen now, and keeps each change the player makes.
    func attachChristmasLivery(to session: GameSession, row: String?, at date: Date = Date(),
                               calendar: Calendar = WinterEvent.calendar()) {
        session.christmasLiveryAvailable = winterEvent.liveryIsAvailable(at: date, calendar: calendar)
        session.christmasLiveryChosen = Set((row.flatMap { preferences.christmasLiveries?[$0] } ?? []).map(LineID.init(rawValue:)))
        session.christmasLiveryChanged = { [weak self, weak session] _ in
            guard let self, let session, self.session === session else { return }
            self.keepChristmasLivery()
        }
    }

    /// Decision 795: writes the game's livery under its row. A game not
    /// saved yet takes its row now (L25 P3-1, decision 814): its autosaves
    /// name that row, so the livery comes back with them when the app
    /// reopens, and Save Game later writes the row.
    func keepChristmasLivery(at date: Date = Date()) {
        guard let session, !isLookingAtSharedNetwork else { return }
        if gameRow == nil, !session.christmasLiveryChosen.isEmpty {
            gameRow = library.newRow(at: date)
        }
        guard let row = gameRow else { return }
        var all = preferences.christmasLiveries ?? [:]
        let lines = session.christmasLiveryChosen.map(\.rawValue).sorted()
        all[row] = lines.isEmpty ? nil : lines
        guard all != preferences.christmasLiveries ?? [:] else { return }
        preferences.christmasLiveries = all.isEmpty ? nil : all
        savePreferences()
    }

    /// Decision 2173: earns the opening festival's badges that `session`'s
    /// network, the stamps in the passport and what the player just did
    /// (`deed`) meet, by the device's date, each at once: said in the game,
    /// with the fireworks. The demos, the tutorial, the lessons and a shared
    /// network looked at earn none, as with the winter event's.
    func checkOpeningEvent(of session: GameSession, deed: OpeningDeed? = nil, at date: Date = EventClock.now,
                           calendar: Calendar = WinterEvent.calendar()) {
        guard !openingEvent.hasAllBadges, OpeningEvent.isOn(at: date, calendar: calendar), !isLookingAtSharedNetwork,
              !session.news.isDemo, session.tutorial == nil, session.lesson == nil else { return }
        let facts = OpeningFacts(world: session.world, stamps: stationStamps.count, deed: deed)
        let earned = openingEvent.earn(meeting: facts, at: date, calendar: calendar)
        guard !earned.isEmpty else { return }
        for mission in earned { session.noteOpeningBadge(mission) }
        session.celebrateOpening()
        session.openingLiveryAvailable = openingEvent.hasLivery
        session.hasOpeningPostcardMark = openingEvent.hasPostcardMark
    }

    /// Decision 2173: gives `session` what the festival gave the player: the
    /// lines `row` wore the opening livery on, whether it is unlocked and
    /// the postcards' mark; keeps each change, and looks at the missions
    /// when asked to.
    func attachOpeningEvent(to session: GameSession, row: String?) {
        session.openingLiveryAvailable = openingEvent.hasLivery
        session.hasOpeningPostcardMark = openingEvent.hasPostcardMark
        session.openingLiveryChosen = Set((row.flatMap { preferences.openingLiveries?[$0] } ?? []).map(LineID.init(rawValue:)))
        session.openingLiveryChanged = { [weak self, weak session] _ in
            guard let self, let session, self.session === session else { return }
            self.keepOpeningLivery()
        }
        session.openingEventCheck = { [weak self, weak session] deed in
            guard let self, let session, self.session === session else { return }
            self.checkOpeningEvent(of: session, deed: deed)
        }
    }

    /// Decision 2173: writes the game's opening livery under its row, as
    /// ``keepChristmasLivery(at:)``.
    func keepOpeningLivery(at date: Date = Date()) {
        guard let session, !isLookingAtSharedNetwork else { return }
        if gameRow == nil, !session.openingLiveryChosen.isEmpty {
            gameRow = library.newRow(at: date)
        }
        guard let row = gameRow else { return }
        var all = preferences.openingLiveries ?? [:]
        let lines = session.openingLiveryChosen.map(\.rawValue).sorted()
        all[row] = lines.isEmpty ? nil : lines
        guard all != preferences.openingLiveries ?? [:] else { return }
        preferences.openingLiveries = all.isEmpty ? nil : all
        savePreferences()
    }

    /// Decision 983: gives `session` the paints `row`'s lines wore (kept
    /// on the device, not in the save) and keeps each change the player
    /// makes.
    func attachTrainPaints(to session: GameSession, row: String?) {
        var chosen: [LineID: [String: String]] = [:]
        for (line, paints) in row.flatMap({ preferences.trainPaints?[$0] }) ?? [:] {
            guard let number = Int(line), !paints.isEmpty else { continue }
            chosen[LineID(rawValue: number)] = paints
        }
        session.trainPaintChosen = chosen
        session.trainPaintChanged = { [weak self, weak session] _ in
            guard let self, let session, self.session === session else { return }
            self.keepTrainPaints()
        }
    }

    /// Decision 983: writes the game's trains' paints under its row. A
    /// game not saved yet takes its row now, as for the Christmas livery
    /// (decision 814): its autosaves name that row, so the paints come
    /// back with them when the app reopens.
    func keepTrainPaints(at date: Date = Date()) {
        guard let session, !isLookingAtSharedNetwork else { return }
        if gameRow == nil, !session.trainPaintChosen.isEmpty {
            gameRow = library.newRow(at: date)
        }
        guard let row = gameRow else { return }
        var all = preferences.trainPaints ?? [:]
        let lines = Dictionary(uniqueKeysWithValues: session.trainPaintChosen.map { (String($0.key.rawValue), $0.value) })
        all[row] = lines.isEmpty ? nil : lines
        guard all != preferences.trainPaints ?? [:] else { return }
        preferences.trainPaints = all.isEmpty ? nil : all
        savePreferences()
    }

    /// Decision 1834: gives `session` the appearances `row`'s lines wore
    /// (kept on the device, not in the save), says which it may use, and
    /// keeps each change the player makes.
    func attachTrainAppearances(to session: GameSession, row: String?) {
        session.takeTrainAppearances(trainAppearanceStore.load(forSaveRow: row).snapshot)
        syncTrainAppearanceAccess(of: session)
        session.trainAppearanceChanged = { [weak self, weak session] _ in
            guard let self, let session, self.session === session else { return }
            self.keepTrainAppearances()
        }
    }

    /// Decision 1834: writes the game's appearances under its row. A game
    /// not saved yet takes its row now, as for the paints (decision 983).
    func keepTrainAppearances(at date: Date = Date()) {
        guard let session, !isLookingAtSharedNetwork else { return }
        if gameRow == nil, !session.trainAppearancePreferences.isEmpty {
            gameRow = library.newRow(at: date)
        }
        trainAppearanceStore.save(session.trainAppearancePreferences, forSaveRow: gameRow)
    }

    /// Decision 1834: what the purchases unlock of the appearances, on the
    /// map `session` is on; everything while there is no paywall.
    func syncTrainAppearanceAccess(of session: GameSession) {
        session.setTrainAppearanceAccess(
            mapUnlock.map { TrainAppearanceEntitlementContext(coordinator: $0.snapshot()) } ?? .allRegionsUnlocked(),
            region: paywallMapID(of: session.world).flatMap(AppStoreStarterRegionInferenceEngine.region(forMapID:))
        )
    }

    /// Stamps the real stations `session`'s trains served yesterday
    /// (decision 348) into the passport, and says so in the game. As the
    /// achievements, the demos, the tutorial and the lessons count none:
    /// their trains are not the player's. A game with unlimited funds
    /// counts: a stamp is a visit, not a feat.
    func checkStationStamps(of session: GameSession, at date: Date = Date()) {
        guard session.collectsStationStamps, let railways = session.railways else { return }
        let served = StationStamps.served(in: session.world)
        guard !served.isEmpty else { return }
        // Decision 2322: before today's are added, so that they are news.
        openRailPassport(for: session)
        let found = StationStamps.realStations(of: served, in: session.world, railways: railways)
        let new = stationStamps.collect(found, at: date)
        session.collectedStamps = stationStamps.dates
        session.noteStationStamps(new, at: found)
        noteRailPassportCalls(at: served, of: session, railways: railways)
    }

    /// Remembers on the device that the flights to `cities` are open
    /// (decision 712).
    func rememberAirRoutes(_ maps: [String]) {
        var opened = preferences.airRoutesOpened ?? []
        for map in maps where !opened.contains(map) { opened.append(map) }
        guard opened != preferences.airRoutesOpened ?? [] else { return }
        preferences.airRoutesOpened = opened
        savePreferences()
    }

    /// Decision 1791: records the chosen free real-world region locally as
    /// layer 1 of the five-layer starter fallback (`LauncherPreferences.freeMap`).
    func rememberFreeMap(_ mapID: String) {
        guard preferences.freeMap != mapID else { return }
        preferences.freeMap = mapID
        savePreferences()
    }

    /// Decision 1791: local evidence passed to `AppStoreIAPCoordinator.start(localEvidence:)`.
    public func starterEvidence() -> AppStoreStarterInferenceInput {
        AppStoreStarterInferenceInput(
            launcherPreferencesFreeMapID: preferences.freeMap,
            keychainFreeMapID: nil,
            airRoutesOpenedMapIDs: preferences.airRoutesOpened ?? [],
            saveCandidates: entries.map { AppStoreSaveCandidate(entry: $0, mapID: nil) }
        )
    }

    /// Decision 1791: pure query for whether a new game on `id` can open now,
    /// requires confirming the one free region pick, or requires the unlock bundle.
    public func newGameAccess(forMapID id: String) -> MapNewGameAccess {
        guard isPaywallActive, let coordinator = mapUnlock else { return .open }
        guard let region = AppStoreStarterRegionInferenceEngine.region(forMapID: id) else { return .open }
        if coordinator.canStartNewGame(in: region) { return .open }
        if coordinator.snapshot().claimableStarterRegions.contains(region) {
            return .needsFreePick(region)
        }
        return .locked(region)
    }

    /// Decision 1791: refreshes the running session's `airRoutes` snapshot
    /// after an entitlement change (e.g. purchasing or restoring in Settings).
    public func syncSessionAirRoutes() {
        guard let session else { return }
        var routes = airRoutes
        routes.here = session.airRoutes.here
        session.airRoutes = routes
        // Decision 1834: and which trains' appearances it may use.
        syncTrainAppearanceAccess(of: session)
    }

    /// Decision 1791: the paywall-governed map ID for `world`, or `nil` for
    /// blank maps and free-placement areas outside Taiwan and overseas packs.
    public func paywallMapID(of world: GameWorld) -> String? {
        if let city = overseasGrounds.first(where: { $0.holds(world) })?.city ?? awaitedCity(of: world) {
            return city.rawValue
        }
        guard let anchor = world.geoAnchor else { return nil }
        if anchor == WholeTaiwan.anchor || RealWorldExpansion(around: anchor) != nil {
            return AirMap.taiwan.id
        }
        return nil
    }

    /// Decision 712 (continued): the maps open to the player and the best
    /// days as a screenshot asks for them ("taiwan,hongKong=320": Taiwan
    /// open, 320 the best day towards Hong Kong), on this launch only:
    /// nothing is written to the device.
    public func setAirMapsForScreenshot(_ asked: String) {
        let parts = asked.split(separator: ",").map { $0.split(separator: "=").map(String.init) }
        preferences.airRoutesOpened = parts.filter { $0.count == 1 }.map { $0[0] }
        preferences.airRouteBest = Dictionary(parts.compactMap { part in part.count == 2 ? Int64(part[1]).map { (part[0], $0) } : nil }) { $1 }
    }

    /// Remembers the most passengers in a day towards each closed map.
    func rememberAirRouteBest(_ best: [String: Int64]) {
        guard best != preferences.airRouteBest ?? [:] else { return }
        preferences.airRouteBest = best
        savePreferences()
    }

    /// What a world may unlock: everything, but for the Pingxi challenge,
    /// which starts on the real-world demo's running lines (the track, the
    /// trains and the hubs are not the player's work), where only the
    /// challenge's own marks count.
    static func achievementScope(of world: GameWorld) -> Set<String>? {
        world.scenario?.scenario.id == "history.pingxi" ? ["challengeGold", "pingxi"] : nil
    }

    /// Opens ``DemoWorld``: three lines already running.
    public func openDemo() {
        begin(DemoWorld.make(in: language), keepingAutosave: true, isDemo: true)
    }

    /// Opens the demo map with the city's requests drawn from `seed`
    /// (decision 183): the Debug app's `-city-requests`, for the UI test of
    /// a request shown on the map (decision 246).
    public func openDemo(cityRequestSeed seed: UInt32) {
        var world = DemoWorld.make(in: language)
        world.setCityRequests(seed: seed)
        begin(world, keepingAutosave: true, isDemo: true)
    }

    /// Opens the demo map run on to `time` ("HH:MM") of its first day,
    /// paused there when `paused`: only the Debug app's `-demo-at` launch
    /// argument asks for it, so that a UI test which needs the morning's
    /// trains opens on them instead of waiting for the clock (the demo
    /// opens at midnight; its trains set off at 06:00). The world runs on
    /// off the main actor, as a screenshot scene does. Returns `nil` for a
    /// time that is not one.
    @discardableResult
    public func openDemo(at time: String, paused: Bool) -> Task<Void, Never>? {
        guard let seconds = Self.secondOfDay(time) else { return nil }
        let language = language
        return Task {
            let world = await Task.detached(priority: .userInitiated) {
                var world = DemoWorld.make(in: language)
                do throws(GameError) {
                    // .fast is ten minutes a tick, .x10 one second.
                    world.setSpeed(.fast)
                    try world.advance(ticks: Int(seconds / 600))
                    world.setSpeed(.x10)
                    try world.advance(ticks: Int(seconds % 600))
                } catch {
                    preconditionFailure("The demo no longer runs on to \(time): \(error)")
                }
                world.setSpeed(.normal)
                if paused { world.setSpeed(.paused) }
                return world
            }.value
            self.begin(world, keepingAutosave: true, isDemo: true)
        }
    }

    /// The second of the day "HH:MM" names, or `nil`.
    static func secondOfDay(_ time: String) -> Int64? {
        let parts = time.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ $0.count == 2 }), let hour = Int64(parts[0]), let minute = Int64(parts[1]),
              (0..<24).contains(hour), (0..<60).contains(minute)
        else { return nil }
        return hour * 3_600 + minute * 60
    }

    /// Decision 421 (V2): opens the fixed test of the screen's pace,
    /// Taipei with `lines` of its real lines (``FrameTimeBench``), as a
    /// demo; returns its session once they are laid, `nil` when it could
    /// not start. Its lines are the real railways', so it does not start
    /// before they are read (just after a cold start), nor keeps a game
    /// with fewer lines than asked: it would time another scenario.
    public func openFrameTimeBench(lines: Int) async -> GameSession? {
        guard railways != nil, begin(FrameTimeBench.world(groundFrom: heights), keepingAutosave: true, isDemo: true), let session else {
            return nil
        }
        guard await session.layFrameTimeBench(lines: lines) == lines else {
            if self.session === session { returnToStart() }
            return nil
        }
        return session
    }

    /// Opens a website screenshot scene (decision 165), paused at the
    /// moment it shows; only the Debug app's `-screenshot-scene` launch
    /// argument asks for one. The scene runs on to its moment off the main
    /// actor (some 20 seconds), with the start screen showing meanwhile.
    @discardableResult
    public func openScreenshotScene(_ scene: ScreenshotScene) -> Task<Void, Never> {
        let language = language
        // Decision 585: a scene by the water waits for the map of Taiwan's
        // water; decision 724's for the sights' official visitors.
        let load = scene.needsRealWorldData ? realWorldLoad : nil
        return Task {
            await load?.value
            let water = self.water
            let world = await Task.detached(priority: .userInitiated) { scene.make(in: language, water: water) }.value
            self.begin(world, keepingAutosave: true, isDemo: true)
            if let session = self.session { scene.prepare(session) }
        }
    }

    /// Opens ``RealWorldDemo``: Taiwan's Yilan, Western Trunk, Pingxi and
    /// Shenao Lines built on `railways` over the ground of the app's
    /// heights (decision 132) and running over Apple's map.
    @discardableResult
    public func openRealWorldDemo(railways: RealRailways) -> Task<Void, Never>? {
        beginReadingRoads(
            of: RealWorldDemo.make(
                in: language, railways: railways, land: land(at: RealWorldDemo.anchor), water: water(at: RealWorldDemo.anchor),
                steep: steep(at: RealWorldDemo.anchor), heights: heights
            ),
            place: language.text("Real-World Demo", "實景示範"), isDemo: true
        )
    }

    /// Whether ``beginReadingRoads(of:place:isDemo:)`` is reading a game's
    /// roads before it begins.
    private var isReadingRoadsToBegin = false

    /// Plays `world` once its roads are read off the main actor
    /// (``readingRoads(of:baseMap:)``), the start screen showing meanwhile:
    /// the real-world demo and the Pingxi challenge give their land all at
    /// once, and reading its roads in ``begin`` held the main thread. The
    /// game that begins is the same one. Returns the task, or `nil` while
    /// a demo or another such game is being built. A game the player
    /// starts meanwhile stays.
    @discardableResult
    private func beginReadingRoads(of world: GameWorld, place: String, isDemo: Bool) -> Task<Void, Never>? {
        guard !isOpeningADemo, !isReadingRoadsToBegin, realWorldLoading == nil else { return nil }
        isReadingRoadsToBegin = true
        let run = showLoading(RealWorldLoading(place: place, steps: [.readingRoads])) { [weak self] in self?.isReadingRoadsToBegin = false }
        let (baseMap, playing) = (baseMap, session)
        return Task {
            guard let world = await run.step({ Self.readingRoads(of: world, baseMap: baseMap, meter: $0) }), finishLoading(run) else { return }
            isReadingRoadsToBegin = false
            guard session === playing else { return }
            begin(world, keepingAutosave: true, isDemo: isDemo)
        }
    }

    /// Whether ``openHighSpeedDemo(railways:)`` is building its game.
    public private(set) var isOpeningHighSpeedDemo = false

    /// Whether either demo is being built: one at a time, so the one that
    /// opens is the one the player chose.
    public var isOpeningADemo: Bool { isOpeningHighSpeedDemo || isOpeningTRADemo || isReadingRoadsToBegin }

    /// Opens ``HighSpeedDemo`` (decision 170): the Taiwan High Speed Rail,
    /// Nangang to Zuoying, built on its real alignment over the whole of
    /// Taiwan and running. It is the heaviest game to start (350 km of
    /// track, the land round twelve stations, the sets sent out), so it is
    /// built off the main actor, with the start screen showing meanwhile
    /// (``isOpeningHighSpeedDemo``). Returns the task, or `nil` while one
    /// is being built already (either demo). A game the player starts
    /// meanwhile stays.
    @discardableResult
    public func openHighSpeedDemo(railways: RealRailways) -> Task<Void, Never>? {
        guard !isOpeningADemo, realWorldLoading == nil else { return nil }
        isOpeningHighSpeedDemo = true
        let run = showLoading(RealWorldLoading(place: language.text("Taiwan High Speed Rail", "台灣高鐵"), steps: [.layingLine, .readingRoads])) { [weak self] in
            self?.isOpeningHighSpeedDemo = false
        }
        let (language, population, places, water, coverage, heights, baseMap) = (language, population, places, water, coverage, heights, baseMap)
        return Task {
            guard let made = await run.step({ _ in
                try? HighSpeedDemo.make(
                    in: language, railways: railways, population: population, places: places, water: water, coverage: coverage, heights: heights,
                    eventSeed: .random(in: .min ... .max)
                )
            }) else { return }
            var world: GameWorld?
            if let made {
                guard let read = await run.step({ Self.readingRoads(of: made, baseMap: baseMap, meter: $0) }) else { return }
                world = read
            }
            guard finishLoading(run) else { return }
            isOpeningHighSpeedDemo = false
            guard let world else {
                message = StatusMessage(kind: .failure, text: language.text(
                    "The High Speed Rail could not be built from the real-world data.", "無法用實景資料蓋出高鐵。"
                ))
                return
            }
            // A game started meanwhile, from the start screen behind the
            // sheet, is not replaced.
            guard session == nil else { return }
            begin(world, keepingAutosave: true, isDemo: true)
        }
    }

    /// A demo's `world` with the roads of all its land read from `baseMap`
    /// (decision 400's sequel), as ``begin(_:keepingAutosave:news:isDemo:)``
    /// would read them: here, off the main actor with the rest of the
    /// build. The High Speed Rail's land round its twelve stations is some
    /// 2,500 blocks, and reading their roads in ``begin`` held the main
    /// thread 28 to 58 s on a Simulator as the game opened.
    nonisolated static func readingRoads(of world: GameWorld, baseMap: BaseMapTiles?, meter: LoadingMeter? = nil) -> GameWorld {
        var world = world
        GameSession.readRoads(in: &world, baseMap: baseMap, meter: meter)
        return world
    }

    /// Whether ``openTRADemo(railways:)`` is building its game.
    public private(set) var isOpeningTRADemo = false

    /// Opens ``TRADemo`` (decision 240): the Yilan Line, Toucheng to
    /// Su'aoxin, running a weekday's real trains, over the ground of the
    /// app's heights (decision 279). Built off the main actor
    /// as the high-speed demo is (``openHighSpeedDemo(railways:)``), with
    /// the start screen showing meanwhile (``isOpeningTRADemo``). Returns
    /// the task, or `nil` while one is being built already (either demo).
    /// A game the player starts meanwhile stays.
    @discardableResult
    public func openTRADemo(railways: RealRailways) -> Task<Void, Never>? {
        guard !isOpeningADemo, realWorldLoading == nil else { return nil }
        isOpeningTRADemo = true
        let run = showLoading(RealWorldLoading(place: language.text("Yilan Line", "宜蘭線"), steps: [.layingLine, .readingRoads])) { [weak self] in
            self?.isOpeningTRADemo = false
        }
        let (language, population, places, water, coverage, heights, baseMap) = (language, population, places, water, coverage, heights, baseMap)
        return Task {
            guard let made = await run.step({ _ in
                try? TRADemo.make(
                    in: language, railways: railways, population: population, places: places, water: water, coverage: coverage, heights: heights,
                    eventSeed: .random(in: .min ... .max)
                )
            }) else { return }
            var world: GameWorld?
            if let made {
                guard let read = await run.step({ Self.readingRoads(of: made, baseMap: baseMap, meter: $0) }) else { return }
                world = read
            }
            guard finishLoading(run) else { return }
            isOpeningTRADemo = false
            guard let world else {
                message = StatusMessage(kind: .failure, text: language.text(
                    "The Yilan Line could not be built from the real-world data.", "無法用實景資料蓋出宜蘭線。"
                ))
                return
            }
            guard session == nil else { return }
            begin(world, keepingAutosave: true, isDemo: true)
        }
    }

    /// The people and jobs of a new game's map with its middle at `anchor`
    /// (Phase 6a–6b, ``LandImport``), off its water (decision 105), or
    /// `nil` without the app's population or where no one in it lives or
    /// works.
    /// Since decision 147 each cell has the coverage of the app's
    /// coverage file, when it has been read.
    func land(at anchor: GeoAnchor) -> [LandCell]? {
        Self.land(at: anchor, data: newWorldData)
    }

    nonisolated static func land(at anchor: GeoAnchor, data: NewWorldData) -> [LandCell]? {
        let frame = RealWorldFrame(anchor: anchor, bounds: GameWorld.newGameBounds)
        let cells = data.population.flatMap {
            LandImport.cells(population: $0, places: data.places, water: data.water, frame: frame, bounds: GameWorld.newGameBounds)
        }
        guard let cells, let coverage = data.coverage else { return cells }
        return coverage.covering(cells, frame: frame)
    }

    /// The water of a new game's map with its middle at `anchor` (decision
    /// 105, ``WaterGrid``): none without the app's water.
    func water(at anchor: GeoAnchor) -> [CellPosition] {
        Self.water(at: anchor, data: newWorldData)
    }

    nonisolated static func water(at anchor: GeoAnchor, data: NewWorldData) -> [CellPosition] {
        data.water?.cells(frame: RealWorldFrame(anchor: anchor, bounds: GameWorld.newGameBounds), bounds: GameWorld.newGameBounds) ?? []
    }

    /// The steep slopes of a new game's map with its middle at `anchor`
    /// (decision 115, from the same file as the water): none without it.
    func steep(at anchor: GeoAnchor) -> [CellPosition] {
        Self.steep(at: anchor, data: newWorldData)
    }

    nonisolated static func steep(at anchor: GeoAnchor, data: NewWorldData) -> [CellPosition] {
        data.water?.steepCells(frame: RealWorldFrame(anchor: anchor, bounds: GameWorld.newGameBounds), bounds: GameWorld.newGameBounds) ?? []
    }

    // MARK: - Lessons (decision 266)

    /// The most stars `lesson` was passed with on this device, 0 for none.
    public func stars(of lesson: Lesson) -> Int {
        preferences.lessonStars?[lesson.id] ?? 0
    }

    /// The stars of every lesson, added up.
    public var lessonStarTotal: Int {
        Lesson.all.reduce(0) { $0 + stars(of: $1) }
    }

    /// Whether `lesson` can be played: the first always, each other once
    /// the one before it was passed; every one in the demo mode (decision
    /// 351).
    public func isOpen(_ lesson: Lesson) -> Bool {
        isDemoMode || lesson.number == 1 || stars(of: Lesson.all[lesson.number - 2]) > 0
    }

    /// Starts `lesson` (decision 266): its game, with its guide's first step
    /// on screen when it has a guide.
    /// Returns whether the lesson's game was started.
    ///
    /// Decision 1677: with a game being played, `true` means the lesson
    /// starts once that game is written (``gameKept()``).
    @discardableResult
    public func startLesson(_ lesson: Lesson) -> Bool {
        startLesson(lesson) {}
    }

    /// ``startLesson(_:)``, with `started` run once the lesson's game has
    /// started (not when it did not); `waiting` as in
    /// ``keepingGameFirst(at:waiting:then:)``.
    @discardableResult
    private func startLesson(_ lesson: Lesson, waiting: Bool = false, then started: @escaping @MainActor () -> Void) -> Bool {
        // Reviews L2-1 and L3-1: the game being played is written first, as
        // Back to Start writes it, so the lesson leaves it in the saves,
        // whichever way the lesson was started (the station master, the
        // goals panel, a lesson result's next lesson); one that cannot be
        // written is not left. Decision 1677: written off the main thread.
        keepingGameFirst(waiting: waiting) { [weak self] in
            guard let self else { return false }
            // Decision 1890: a lesson after a lesson still goes back to the
            // game the first was started from.
            let left = self.gameLeftForLesson
            guard self.begin(.newGame(lesson: lesson), keepingAutosave: true) else { return false }
            switch left {
            case .own: self.keptForLesson = self.keptByBegin
            case .lesson(let kept): self.keptForLesson = kept
            case .none: break
            }
            var plays = self.preferences.lessonPlays ?? [:]
            plays[lesson.id, default: LessonPlay()].starts += 1
            self.preferences.lessonPlays = plays
            self.savePreferences()
            if !lesson.guide.isEmpty { self.session?.startTutorial() }
            started()
            return true
        }
    }

    // MARK: - Back to the game a lesson was started from (decision 1890)

    /// What a lesson about to start is started from.
    private enum LeftForLesson {
        /// The player's own game, written to the saves first.
        case own
        /// Another lesson, itself started from this game.
        case lesson(SaveLibrary.Entry?)
        /// The start screen, or a game nothing of is saved.
        case none
    }

    private var gameLeftForLesson: LeftForLesson {
        guard let session, !isLookingAtSharedNetwork, !holdsUnplayableGame else { return .none }
        return session.lesson == nil ? .own : .lesson(keptForLesson)
    }

    /// Decision 1890: the player's own game the lesson being played was
    /// started from, as it is in the saves, for the lesson's result to go
    /// back to: `nil` when the lesson was started from the start screen,
    /// once the app was opened again, or when that save is gone or cannot
    /// be loaded.
    public var gameBeforeLesson: SaveLibrary.Entry? {
        guard session?.lesson != nil, let kept = keptForLesson,
              entries.contains(where: { $0.id == kept.row && $0.problem == nil }) else { return nil }
        return kept
    }

    /// Goes back to ``gameBeforeLesson``, the lesson's own game kept in the
    /// saves first as every game left is. One that cannot be read leaves
    /// the player in the lesson, with why on its status line. Returns
    /// whether it is under way (``gameKept()``, then the read).
    @discardableResult
    public func returnToGameBeforeLesson() -> Bool {
        guard let entry = gameBeforeLesson, let lesson = session else { return false }
        return keepingGameFirst { [weak self] in
            guard let self else { return false }
            let read = self.load(entry)
            self.returningFromLesson = Task { [weak self] in
                await read?.value
                guard let self, self.session === lesson else { return }
                if let message = self.message {
                    lesson.message = message
                    self.message = nil
                }
                if self.isActive { lesson.startGameLoop() }
            }
            return true
        }
    }

    /// The read ``returnToGameBeforeLesson()`` started, for the tests.
    @ObservationIgnored private(set) var returningFromLesson: Task<Void, Never>?

    /// Keeps the stars `world`'s lesson was passed with, if more than before;
    /// lesson 1 passed counts as the tutorial finished.
    func recordLessonResult(of world: GameWorld) {
        if let result = LessonResult(world: world), result.stars > 0, let lesson = world.lesson {
            noteLessonTime()
            var plays = preferences.lessonPlays ?? [:]
            if plays[lesson.id, default: LessonPlay()].passedAfter == nil {
                plays[lesson.id, default: LessonPlay()].passedAfter = plays[lesson.id]?.seconds ?? 0
                preferences.lessonPlays = plays
                savePreferences()
            }
        }
        guard let result = LessonResult(world: world), let lesson = world.lesson,
              result.stars > stars(of: lesson) else { return }
        var stars = preferences.lessonStars ?? [:]
        stars[lesson.id] = result.stars
        preferences.lessonStars = stars
        if lesson.number == 1 { preferences.tutorialCompleted = true }
        savePreferences()
    }

    /// Whether every lesson has been passed (decision 266, later): the
    /// lesson list then says so and points to free play.
    public var passedEveryLesson: Bool {
        Lesson.all.allSatisfy { stars(of: $0) > 0 }
    }

    // MARK: - Lesson timings (decision 266, later)

    /// The lesson being timed and since when; `nil` outside a lesson or
    /// while the app is in the background.
    @ObservationIgnored private var lessonClock: (id: String, since: Date)?

    /// The clock the timings read: the time now (tests set their own).
    @ObservationIgnored var now: () -> Date = Date.init

    /// Starts timing the game's lesson, if it is one and the app is in the
    /// foreground.
    private func startLessonClock() {
        lessonClock = nil
        guard isActive, let id = session?.lesson?.id else { return }
        lessonClock = (id, now())
    }

    /// Adds the time since the lesson's clock was started to its record,
    /// and starts it again from now.
    private func noteLessonTime() {
        guard let clock = lessonClock else { return }
        let time = now()
        let seconds = max(0, Int(time.timeIntervalSince(clock.since)))
        lessonClock = (clock.id, time)
        guard seconds > 0 else { return }
        var plays = preferences.lessonPlays ?? [:]
        plays[clock.id, default: LessonPlay()].seconds += seconds
        preferences.lessonPlays = plays
        savePreferences()
    }

    /// Stops timing the lesson, keeping the time played.
    private func stopLessonClock() {
        noteLessonTime()
        lessonClock = nil
    }

    /// Notes the guide's step a lesson's game is on (or `nil` once the guide
    /// is over).
    private func noteLessonStep(_ step: String?) {
        guard let id = session?.lesson?.id else { return }
        var plays = preferences.lessonPlays ?? [:]
        guard plays[id, default: LessonPlay()].step != step else { return }
        plays[id, default: LessonPlay()].step = step
        preferences.lessonPlays = plays
        savePreferences()
    }

    /// The lessons played on this device, one line for a problem report:
    /// for each, its stars, the minutes played, the minutes it took to pass
    /// and the guide's step it was left on. Nothing personal; `nil` before
    /// any lesson was played.
    /// Only reads: the lesson being played counts its time so far.
    public func lessonReport(in language: DisplayLanguage) -> String? {
        var plays = preferences.lessonPlays ?? [:]
        if let clock = lessonClock {
            plays[clock.id, default: LessonPlay()].seconds += max(0, Int(now().timeIntervalSince(clock.since)))
        }
        let parts = Lesson.all.compactMap { lesson -> String? in
            guard let play = plays[lesson.id] else { return nil }
            func minutes(_ seconds: Int) -> String { language.text("\((seconds + 30) / 60) min", "\((seconds + 30) / 60) 分") }
            var text = "\(lesson.number) ★\(stars(of: lesson)) \(minutes(play.seconds))"
            if let passed = play.passedAfter {
                text += language.text(", passed after \(minutes(passed))", "，\(minutes(passed)) 過關")
            }
            if let step = play.step, let index = lesson.guide.firstIndex(where: { $0.id == step }) {
                text += language.text(", left at step \(index + 1) of \(lesson.guide.count)", "，停在第 \(index + 1)／\(lesson.guide.count) 步")
            }
            if play.starts > 1 {
                text += language.text(", started \(play.starts) times", "，開始 \(play.starts) 次")
            }
            return text
        }
        return parts.isEmpty ? nil : parts.joined(separator: language.text("; ", "；"))
    }

    /// Starts lesson 1 with its guide on its first step: the tutorial,
    /// since decision 266 the first lesson's guide (the first-time card,
    /// and the app's `-tutorial-step`).
    public func startTutorial() {
        startLesson(Lesson.all[0])
    }

    /// Starts the tutorial's game at step `id` (Debug builds'
    /// `-tutorial-step`, for the UI tests of a later step's screen): from
    /// `build.done` on, with what the steps before it have the player
    /// build near the middle of the map: a stretch of track with a station
    /// near each end (nothing left picked, the network tool left chosen),
    /// and from `line.open` the tools put away (decision 226, later: Done
    /// comes before the line), from `line.create` the two stations picked
    /// for the line, from `line.staff` the line, from `time.play` its
    /// trains.
    public func startTutorial(atStep id: String) {
        // Decision 1677: the app asks for it at launch, with no game to
        // write; one open (the tests) is written first, waiting, as before.
        startLesson(Lesson.all[0], waiting: true) { [weak self] in
            self?.setUpTutorial(atStep: id)
        }
    }

    private func setUpTutorial(atStep id: String) {
        guard let session else { return }
        let steps = Tutorial.standardSteps.map(\.id)
        func reaches(_ step: String) -> Bool {
            guard let index = steps.firstIndex(of: id), let first = steps.firstIndex(of: step) else { return false }
            return index >= first
        }
        if reaches("build.done") {
            let tile: Int64 = 1_024
            let reach: Int64 = 512
            let bounds = session.world.bounds
            func point(_ x: Int64) -> PlanPoint {
                PlanPoint(x: bounds.width / 2 - 8 * tile + x * tile, y: bounds.height / 2)
            }
            session.selectTool(.network)
            session.tapNetwork(at: point(2), reach: reach)
            session.tapNetwork(at: point(13), reach: reach)
            session.buildNetworkTrack()
            session.setNetworkMode(.platform)
            for x: Int64 in [4, 11] {
                session.tapNetwork(at: point(x), reach: reach)
                session.addNetworkPlatform()
            }
            session.networkStart = nil
            session.networkEnd = nil
            session.networkEdgePoint = nil
            if reaches("line.open") { session.selectTool(.select) }
            if reaches("line.create") {
                for station in session.world.stations.suffix(2) {
                    session.selectStation(station.id)
                    session.addSelectedStationToLineDraft()
                }
            }
            // Decision 264: the line opens with its train.
            if reaches("line.staff") { session.createLineFromDraft() }
        }
        session.startTutorial(atStep: id)
    }

    /// Goes on with the autosave.
    ///
    /// Decision 192, later: when the newest cannot be read back (its game
    /// is damaged, or GameCore refuses it), the next autosave that can is
    /// loaded instead, newest first, and the player is told from when. The
    /// damaged one is kept, for a problem report.
    @discardableResult
    public func continueGame(at date: Date = Date()) -> Task<Void, Never>? {
        let candidates = entries.filter { $0.kind == .autosave && $0.problem == nil }
        guard !candidates.isEmpty else {
            message = StatusMessage(kind: .failure, text: language.text("There is no game to continue.", "沒有可以繼續的遊戲。"))
            return nil
        }
        return loadAutosave(candidates, fallingBack: true, at: date)
    }

    /// Loads `entry`. The autosave is kept first, unless `entry` is an
    /// autosave.
    ///
    /// Decision 192: an autosave other than the newest is going back, and
    /// can be undone. In a game, the game as it is is first kept as the
    /// next autosave taken in turn; on the start screen, the latest
    /// autosave is kept that way. The game gone back to is then the latest
    /// autosave, so Continue goes on with it.
    @discardableResult
    public func load(_ entry: SaveLibrary.Entry, at date: Date = Date()) -> Task<Void, Never>? {
        if entry.kind == .autosave {
            return loadAutosave([entry], fallingBack: false, at: date)
        }
        let library = library
        return open(reading: { () throws(SaveError) in (try library.load(entry), library.news(for: entry)) }, world: \.0) { read, roads, _ -> Task<Void, Never>? in
            switch read {
            case .success(let (world, news)):
                // An earlier version (decision 502) may be the one going
                // back pushes out of its row: it is kept as the autosave.
                // Decision 1677: written off the main thread; the load
                // ends once it is.
                let isVersion = entry.id.hasPrefix(SaveLibrary.versionsFolder + "/")
                guard self.begin(world, keepingAutosave: true, news: news, roads: roads, row: entry.row, autosavingAt: isVersion ? date : nil),
                      isVersion else { return nil }
                return self.autosaveOfGameBegun
            case .failure(let error):
                self.message = StatusMessage(kind: .failure, text: error.playerMessage(in: self.language))
                return nil
            }
        }
    }

    /// The earlier versions of the player's save `entry` (decision 502),
    /// the latest first, read off the main thread after the saves queued:
    /// what the saves list offers to go back to.
    public func earlierVersions(of entry: SaveLibrary.Entry) async -> [SaveLibrary.Entry] {
        let library = library
        return await withCheckedContinuation { (read: CheckedContinuation<[SaveLibrary.Entry], Never>) in
            saveQueue.async { read.resume(returning: library.earlierVersions(of: entry)) }
        }
    }

    /// Loads the first of `candidates` that can be read; with
    /// `fallingBack`, one whose game is damaged is passed over for the
    /// next (decision 192, later).
    private func loadAutosave(_ candidates: [SaveLibrary.Entry], fallingBack: Bool, at date: Date) -> Task<Void, Never>? {
        guard !isLoadingSave else { return nil }
        let playing = session
        if playing != nil { recordChallengeResult(at: date) }
        // Decision 409: a friend's network only looked at is not kept in
        // turn; going back is then as from the start screen.
        // Decision 1341: nor is a game on a map that cannot be played now
        // (``holdsUnplayableGame``): nothing of it is ever saved.
        let current = isLookingAtSharedNetwork || holdsUnplayableGame ? nil : playing.map { ($0.worldToSave, $0.news) }
        // Decision 1343: the latest autosave, while such a game is held,
        // may be that game: it is kept apart, never taken in turn.
        let holdingUnplayable = playing != nil && holdsUnplayableGame
        // Decision 1343: likewise going back from the start screen (or
        // from a game not kept): check the latest autosave's map too.
        let readsLatest = current == nil && !holdingUnplayable
        let (library, row) = (library, gameRow)
        return open(reading: { () throws(SaveError) -> (GameWorld, NewsLog, SaveLibrary.Entry, SaveLibrary.Entry?, SaveLibrary.LatestAutosave?)? in
            var checkLatest = readsLatest
            for candidate in candidates {
                do throws(SaveError) {
                    let world = try library.load(candidate)
                    let latest = checkLatest ? library.latestAutosave(known: candidate.id == SaveLibrary.autosaveFile ? world : nil) : nil
                    return (world, library.news(for: candidate), candidate, candidate == candidates.first ? nil : candidate, latest)
                } catch .damaged where fallingBack {
                    // A failed full load takes precedence over a readable map.
                    if candidate.id == SaveLibrary.autosaveFile { checkLatest = false }
                    continue
                }
            }
            return nil
        }, world: { $0?.0 }) { loaded, roads, run -> Task<Void, Never>? in
            let language = self.language
            switch loaded {
            case .success(nil):
                self.message = StatusMessage(kind: .failure, text: language.text("None of the autosaves can be loaded.", "所有自動存檔都讀不了。"))
                return nil
            case .success(let (world, news, entry, fellBackTo, latest)?):
                // Decision 1341: the autosaves taken in turn change only
                // once the game gone back to is known to open: one whose
                // map pack is missing or cannot be read opens no game
                // (``begin``), and the five stay as they were.
                switch self.unplayable(world)?.reason {
                case .notDownloaded?, .unreadable?, .outdated?:
                    self.begin(world, keepingAutosave: false, news: news, roads: roads, row: entry.row)
                    return nil
                case .notRead?, nil:
                    break
                }
                // Decision 1343: the latest autosave on the device is taken
                // in turn only when its map can be played now, and only
                // while it is still the very file read: one on a map that
                // is missing, damaged or too old, one not known yet to be
                // playable, one a later build wrote, and one written since
                // it was read are kept apart, so none of the five is pushed
                // out for it.
                let inTurn: SaveLibrary.AutosaveStamp?
                if let latest, case .success(let map) = latest.map,
                   self.unplayable(map, loading: self.isLoadingRealWorldData) == nil {
                    inTurn = latest.stamp
                } else {
                    inTurn = nil
                }
                // Decision 1343: the one gone back to is not deleted to make
                // room until it is the latest.
                let keep: @Sendable () throws(SaveError) -> Bool = { () throws(SaveError) -> Bool in
                    if let (now, log) = current {
                        try library.saveAutosaveSlot(now, news: log, at: date, row: row, sparing: entry.id)
                        return true
                    }
                    if library.newestAutosave()?.id == entry.id {
                        // Decision 1343: continuing the newest healthy slot keeps
                        // a healthy older autosave.json in place, but an unplayable
                        // or newer-version autosave.json must be moved apart before
                        // the next autosave overwrites it.
                        guard entry.id != SaveLibrary.autosaveFile,
                              library.latestAutosaveStamp() != nil,
                              holdingUnplayable || inTurn == nil || library.latestAutosaveStamp() != inTurn
                        else { return false }
                        try library.keepLatestAutosaveApart()
                        return true
                    }
                    // Decision 1343: nor is any of the five pushed out
                    // for a game on a map that cannot be played now.
                    if holdingUnplayable || inTurn == nil || library.latestAutosaveStamp() != inTurn {
                        try library.keepLatestAutosaveApart()
                        return true
                    }
                    // Keep the one gone back to until it is the latest.
                    try library.keepLatestAutosaveInSlot(sparing: entry.id)
                    return true
                }
                let begun = self.gamesBegun
                let goOn: @MainActor (Result<Bool, SaveError>) -> Void = { kept in
                    // Decision 1677: another game opened meanwhile stands.
                    // Decision 2560: nor does one the player stopped open.
                    guard self.gamesBegun == begun, run?.meter.isCancelled != true else { return }
                    let wentBack: Bool
                    switch kept {
                    case .success(let went):
                        wentBack = went
                    case .failure(let error):
                        let failure = StatusMessage(kind: .failure, text: error.playerMessage(in: language))
                        if let playing, self.session === playing {
                            playing.message = failure
                        } else {
                            self.message = failure
                        }
                        return
                    }
                    self.begin(world, keepingAutosave: false, news: news, roads: roads, row: entry.row)
                    if let fellBackTo, let session = self.session {
                        let clock = fellBackTo.savedAt.map { SaveLibrary.clockText($0) } ?? "–"
                        session.message = StatusMessage(kind: .failure, text: language.text(
                            "The newest save could not be loaded. Continued from the save of \(clock).",
                            "最新的存檔讀不了，已從 \(clock) 的存檔繼續。"
                        ))
                    }
                    if wentBack {
                        self.autosaveInBackground(at: date)
                    }
                }
                // Decision 1677 (L58 P1-5): the game being played, kept as
                // the next autosave taken in turn, is written off the main
                // thread (seconds on a large map); the load ends once it is
                // and the game gone back to has opened. The UI tests' launch
                // reads and writes at once, as before.
                if self.readsSavesAtOnce {
                    goOn(Result { () throws(SaveError) in try self.afterSaves(keep) })
                    return nil
                }
                return self.queueAfterSaves(keep, then: goOn)
            case .failure(let error):
                let failure = StatusMessage(kind: .failure, text: error.playerMessage(in: language))
                if let playing, self.session === playing {
                    playing.message = failure
                } else {
                    self.message = failure
                }
                return nil
            }
        }
    }

    /// Loads a save file the player picked, read by `read` (the
    /// reference's "导入存档并加载"); a file that cannot be read is reported.
    @discardableResult
    public func importSave(reading read: () throws -> Data) -> Task<Void, Never>? {
        let data: Data
        do {
            data = try read()
        } catch {
            message = StatusMessage(kind: .failure, text: SaveError.fileSystem.playerMessage(in: language))
            return nil
        }
        return importSave(data)
    }

    /// Loads the save file `data`. Decision 409: one larger than any save
    /// (``SharedNetwork/maximumBytes``) is refused unread.
    @discardableResult
    public func importSave(_ data: Data) -> Task<Void, Never>? {
        open(reading: { () throws(SaveError) in
            guard data.count <= SharedNetwork.maximumBytes else { throw .tooLarge }
            return try SaveLibrary.decodeWithNews(data)
        }, world: \.world) { read, roads, _ -> Task<Void, Never>? in
            switch read {
            case .success(let (world, news)):
                self.begin(world, keepingAutosave: true, news: news, roads: roads)
            case .failure(let error):
                self.message = StatusMessage(kind: .failure, text: error.playerMessage(in: self.language))
            }
            return nil
        }
    }

    // MARK: - Reading a save (decision 419)

    /// Whether a save is being read (``open(reading:world:then:)``): the
    /// start screen and the game take no taps meanwhile, and a second load
    /// is not started.
    public private(set) var isLoadingSave = false
    /// How long a save may take to read before the loading screen
    /// (``realWorldLoading``) comes up over it: most are read sooner, and
    /// show nothing.
    nonisolated static let loadingScreenDelay: Duration = .milliseconds(300)
    /// Decision 2560: the loading ``isLoadingSave`` stands for, so one the
    /// player stopped neither ends nor shows a screen over the next.
    @ObservationIgnored private var savingRun: LoadingRun?
    /// Counts the games begun, so a save read while another game began
    /// is not opened over it.
    @ObservationIgnored private var gamesBegun = 0
    /// Reads saves on the main actor, as before decision 419, for the
    /// app's UI-test launch alone: it sets up the game it continued before
    /// the first frame.
    @ObservationIgnored public var readsSavesAtOnce = false

    /// Decision 419: reads a save with `read`, off the main actor, after
    /// the saves queued before it are written; then, off it too, the roads
    /// the game will read with the data the app has (an old save's land,
    /// read before its game had roads, is seconds of them,
    /// ``GameSession/roadsReadAhead(of:population:places:water:coverage:baseMap:)``).
    /// `finish` then has it on the main actor, with those roads and the
    /// loading (`nil` with ``readsSavesAtOnce``), unless another game began
    /// meanwhile. Returns the task, or `nil` while another save is read.
    ///
    /// Decision 2560: the loading screen, once up, stays until the game
    /// opens, over what is written first too.
    private func open<Read: Sendable>(
        reading read: @escaping @Sendable () throws(SaveError) -> Read,
        world: @escaping @Sendable (Read) -> GameWorld?,
        then finish: @escaping @MainActor (Result<Read, SaveError>, RoadsReadAhead?, LoadingRun?) -> Task<Void, Never>?
    ) -> Task<Void, Never>? {
        guard !isLoadingSave else { return nil }
        if readsSavesAtOnce {
            _ = finish(Result { () throws(SaveError) in try afterSaves(read) }, nil, nil)
            return nil
        }
        let begun = gamesBegun
        // Decision 473: the steps are counted from the start, and shown
        // with the screen.
        let run = LoadingRun(
            RealWorldLoading(place: nil, steps: [.readingSave, .readingRoads], backTo: session == nil ? .startScreen : .game), builds: builds
        )
        run.undo = { [weak self, weak run] in
            guard let self, let run else { return }
            // Stopped on the start screen while the autosaves are being
            // put in order: another save waits for the list to say so.
            if run.isDone, self.session == nil { return }
            self.endLoadingSave(run)
        }
        isLoadingSave = true
        savingRun = run
        gameIsOpen.beginLoading(run.id)
        Task { [weak self] in
            try? await Task.sleep(for: Self.loadingScreenDelay)
            // Decision 1939: not once the loading is over, when nothing
            // would end the screen.
            guard let self, self.savingRun === run, self.realWorldLoading == nil, !run.meter.isCancelled else { return }
            self.show(run)
        }
        let (saveQueue, savesWaiting, meter) = (saveQueue, savesWaiting, run.meter)
        return Task {
            // However it ends, the save is no longer being loaded: begun,
            // failed or stopped.
            defer {
                _ = finishLoading(run)
                endLoadingSave(run)
            }
            // Decision 2560: a build the player stopped ends first.
            await builds.finished()
            guard !meter.isCancelled else { return }
            // A save being written or read is not stopped part way: once
            // stopped, what it read is thrown away. One stopped before its
            // turn is not read.
            let read = await withCheckedContinuation { (done: CheckedContinuation<Result<Read, SaveError>?, Never>) in
                // PERF-DEVICE 1: Continue does not wait out an iCloud round.
                savesWaiting.queued()
                saveQueue.async {
                    savesWaiting.began()
                    done.resume(returning: meter.isCancelled ? nil : Result { () throws(SaveError) in try read() })
                }
            }
            guard let result = read, run.finishedElsewhere() else { return }
            // The data as it is once the save is read: it may have arrived
            // meanwhile.
            let world = (try? result.get()).flatMap(world)
            // Decision 1331: a save on a city's map waits for the data that
            // says whether its map pack is here, rather than open with no
            // ground (and be autosaved so).
            if let world, unplayable(world)?.reason == .notRead {
                await realWorldLoad?.value
            }
            let (population, places, water, coverage, baseMap) = (population, places, water, coverage, baseMap)
            let grounds = overseasGrounds
            guard let roads = await run.step({ meter in
                world.flatMap {
                    GameSession.roadsReadAhead(
                        of: $0, population: population, places: places, water: Self.water(for: $0, grounds: grounds, taiwan: water),
                        coverage: coverage, baseMap: baseMap, meter: meter
                    )
                }
            }) else { return }
            guard gamesBegun == begun else { return }
            // Decision 1677: what opening the game writes first (the game
            // being played, an earlier version kept as the autosave) is
            // written off the main thread, and the task ends once it is.
            // Until the game opens, no other save is opened meanwhile.
            guard let written = finish(result, roads, run) else { return }
            if gamesBegun != begun {
                // The game is open already.
                _ = finishLoading(run)
                endLoadingSave(run)
            }
            await written.value
            if meter.isCancelled, session == nil {
                await refreshInBackground().value
            }
        }
    }

    /// Ends the reading of `run`'s save; nothing when it is another's turn
    /// (decision 2560).
    private func endLoadingSave(_ run: LoadingRun) {
        gameIsOpen.endLoading(run.id)
        guard savingRun === run else { return }
        savingRun = nil
        isLoadingSave = false
    }

    // MARK: - A network someone sent (decision 409)

    /// What Save Game says while only looking at a friend's network.
    static func lookingIsNotSaved(in language: DisplayLanguage) -> String {
        language.text(
            "A friend's network you are only looking at is not saved. Open the file again and start a new game from it to keep it.",
            "只看的朋友路網不會存檔。要留下來，再開一次檔案，選「從這張路網開新的一局」。"
        )
    }

    /// The network a friend sent, read and waiting for the player to choose
    /// what to do with it (``play(_:as:)``), or `nil`.
    public private(set) var receivedNetwork: SharedNetwork?
    /// Whether a file someone sent is being read.
    public private(set) var isReadingReceivedNetwork = false
    /// Whether the game being played is a network someone sent, only
    /// looked at (``SharedNetworkChoice/look``): nothing of it is saved,
    /// and the autosave stays the player's own game.
    public private(set) var isLookingAtSharedNetwork = false
    /// The name on the postcard of the network looked at, while looking.
    private var lookedAtCompany: String?

    /// The company name a save shared from the game carries: the player's
    /// own (`own`, from their postcard), or, while looking at a friend's
    /// network, the friend's, never the player's.
    public func companyNameToShare(own: String?) -> String? {
        isLookingAtSharedNetwork ? lookedAtCompany : own
    }

    /// Reads the file someone sent at `url` (tapped in LINE, AirDrop or
    /// Files) off the main actor, then offers it (``receivedNetwork``).
    /// A file that cannot be read is reported where the player is, the
    /// game or the start screen, and changes nothing else.
    @discardableResult
    public func receiveNetwork(at url: URL) -> Task<Void, Never> {
        isReadingReceivedNetwork = true
        return Task {
            let read = await Task.detached(priority: .userInitiated) { () -> Result<SharedNetwork, SaveError> in
                Result { () throws(SaveError) in try SharedNetwork(contentsOf: url) }
            }.value
            receiveNetwork(read)
        }
    }

    /// Offers the network read from `data`, as ``receiveNetwork(at:)``
    /// does once the file is read.
    public func receiveNetwork(_ data: Data) {
        receiveNetwork(Result { () throws(SaveError) in try SharedNetwork(data: data) })
    }

    private func receiveNetwork(_ read: Result<SharedNetwork, SaveError>) {
        isReadingReceivedNetwork = false
        switch read {
        case .success(let network):
            receivedNetwork = network
        case .failure(let error):
            receivedNetwork = nil
            let failure = StatusMessage(kind: .failure, text: error.playerMessage(in: language))
            if let session {
                session.message = failure
            } else {
                message = failure
            }
        }
    }

    /// Puts the network someone sent away without opening it.
    public func dismissReceivedNetwork() {
        receivedNetwork = nil
    }

    /// Opens `network` as the player chose. The game being played, if any,
    /// is autosaved first (unless it is itself a network only looked at).
    /// A new game from it keeps the autosave as a save of the player's own,
    /// as every new game does; its money is worked out off the main actor
    /// first (``isReadingReceivedNetwork`` meanwhile). Looking writes
    /// nothing at all. Neither unlocks achievements or records a
    /// challenge: the network is a friend's work.
    @discardableResult
    public func play(_ network: SharedNetwork, as choice: SharedNetworkChoice) -> Task<Void, Never> {
        receivedNetwork = nil
        switch choice {
        case .newGame:
            // Decision 1791: starting a new saved game from a friend's shared
            // network is governed by the same paywall gate as other new games.
            // Decision 2552: asked now, taken as the game begins.
            let map = isPaywallActive ? paywallMapID(of: network.world) : nil
            if let map, !canTakeMap(map) { return Task {} }
            isReadingReceivedNetwork = true
            return Task {
                let made = await Task.detached(priority: .userInitiated) { () -> Result<GameWorld, SaveError> in
                    Result { () throws(SaveError) in try network.newGameWorld() }
                }.value
                isReadingReceivedNetwork = false
                switch made {
                case .success(let world):
                    // Decision 1677: after a game already being kept.
                    await gameKept()
                    guard keepPlayersGame(then: {
                        self.begin(world, keepingAutosave: true, isDemo: true, taking: map)
                    }) else { return }
                    await gameKept()
                case .failure(let error):
                    report(error)
                }
            }
        case .look:
            guard keepPlayersGame(then: { [weak self] in
                guard let self, self.begin(network.world, keepingAutosave: false, news: network.news, isDemo: true) else { return false }
                self.isLookingAtSharedNetwork = true
                self.lookedAtCompany = network.company
                self.session?.message = StatusMessage(kind: .success, text: self.language.text(
                    "You are looking at a friend's network. Nothing here is saved.",
                    "你在看朋友的路網，這裡的一切都不會存檔。"
                ))
                return true
            }) else { return Task {} }
            return Task { await self.gameKept() }
        }
    }

    /// Autosaves the game being played before `next` opens another, unless
    /// it is a network only looked at; `next` is not run when it cannot be
    /// written. Decision 1677: written off the main thread
    /// (``keepingGameFirst(at:waiting:then:)``), the network opened once it is.
    private func keepPlayersGame(then next: @escaping @MainActor () -> Bool) -> Bool {
        keepingGameFirst(then: next)
    }

    /// `error` where the player is: the game's status line, or the start
    /// screen's.
    private func report(_ error: SaveError) {
        let failure = StatusMessage(kind: .failure, text: error.playerMessage(in: language))
        if let session {
            session.message = failure
        } else {
            message = failure
        }
    }

    /// `world` with unlimited funds when it is a managed company that
    /// switched to free play before the switch turned them on (decision
    /// 497, P2-5 B): a save from then has the cash it switched with and
    /// nothing to earn more. A world never managed (its accounts never
    /// opened) is left as it is.
    nonisolated public static func withFreePlayFunds(_ world: GameWorld) -> GameWorld {
        guard world.accounts.mode == .free, world.accounts.openedAt != nil, !world.economy.unlimitedFunds else { return world }
        var funded = world
        funded.setUnlimitedFunds(true)
        return funded
    }

    /// Plays `world`. Returns whether it started. A demo (`isDemo`)
    /// unlocks no achievements (decision 181), nor does its save later.
    /// Decision 351: nor does any new game (one without `news`) begun in
    /// the demo mode.
    ///
    /// Decision 2552: `map` is the real map a new game takes (``takeMap(_:)``),
    /// taken here once nothing else can keep the game from starting; the game
    /// does not start when it cannot be. A save read back takes none.
    @discardableResult
    private func begin(
        _ world: GameWorld, keepingAutosave: Bool, news: NewsLog? = nil, isDemo: Bool = false, roads: RoadsReadAhead? = nil,
        row: String? = nil, autosavingAt date: Date? = nil, startingPart: String? = nil, taking map: String? = nil
    ) -> Bool {
        // Decision 497 P2-1 (REVIEW-L21): a game opened while Back to Start
        // is still writing the autosave of the one left waits for it; if
        // it failed, the game left comes back with the question instead,
        // rather than being thrown away.
        if leaving != nil {
            try? afterSaves { () throws(SaveError) in }
            guard settleLeaving() else { return false }
        }
        // Decision 858: a game on a city's map whose map pack is not on
        // the device is not opened: it would be played with no ground,
        // sea or people of its own. Its save stays as it is.
        // Decision 1118: a pack that comes only at the player's word is
        // asked for now, so the save opens once it is down.
        // Decision 1331: nor one whose pack cannot be read. One opened
        // while the data is still read (the UI tests' launch) is not saved
        // until the data says it can be played.
        let unplayable = unplayable(world)
        switch unplayable?.reason {
        case .notDownloaded?:
            MapPackDownloads.ask(unplayable!.city)
            sayNotDownloaded(unplayable!.city)
            return false
        case .unreadable?:
            sayUnreadable(unplayable!.city)
            return false
        case .outdated?:
            // Decision 1341: the settings offer the pack's new version.
            sayOutdated(unplayable!.city)
            return false
        case .notRead?, nil:
            break
        }
        // Decision 2552: closed since it was asked for (a refund while the
        // map was built): said before the last game's autosave is touched.
        if let map, !canTakeMap(map) {
            sayMapNotTaken()
            return false
        }
        // Decision 969: a game on a city's map as it was before the map
        // grew grows with it, keeping the tiles it had and buying the rest.
        // With the city's older pack still on the device it is played as
        // it was.
        let grown = overseasGrounds.lazy.compactMap { $0.grown(world) }.first ?? world
        // Decision 706: a free game on a real-world map gets its map's
        // coach stops, once the app has read them.
        let world = Self.withFreePlayFunds(coachNetwork.map { CoachCatalog.withCoachStops(grown, network: $0) } ?? grown)
        let isDemo = isDemo || (news == nil && isDemoMode)
        autosaveOfGameBegun = nil
        keptByBegin = nil
        if keepingAutosave {
            do throws(SaveError) {
                let library = library
                keptByBegin = try afterSaves { () throws(SaveError) in try library.archiveAutosave() }
                if let date {
                    // A failure here leaves the game playing, kept by the
                    // next autosave. Decision 1677: the game is written
                    // off the main thread, after the autosave kept above.
                    autosaveOfGameBegun = queueAfterSaves({ () throws(SaveError) in
                        _ = try library.save(world, news: news, as: .autosave, at: date, row: row)
                    }) { _ in }
                }
            } catch {
                // Starting anyway would write over the last game.
                message = StatusMessage(kind: .failure, text: error.playerMessage(in: language))
                return false
            }
        }
        if let map, !takeMap(map) {
            sayMapNotTaken()
            refresh()
            return false
        }
        stopLessonClock()
        session?.stopGameLoop()
        // Decision 409: set again by ``play(_:as:)`` when only looking.
        isLookingAtSharedNetwork = false
        lookedAtCompany = nil
        let started = GameSession(
            world: world,
            language: language,
            worksOutInitialMapReadsOffTheMainActor: worksOutPreviewsOnTheNextTurn
        )
        let overseasGround = overseasGrounds.first { $0.holds(world) }
        started.overseasCity = overseasGround?.city
        started.population = self.population(for: world)
        started.places = places
        started.water = self.water(for: world)
        started.heights = self.heights(for: world)
        started.coverage = coverage
        started.baseMap = baseMap
        started.realBuses = realBuses
        started.placeNames = self.placeNames(for: world)
        started.sightVisitors = sightVisitors
        started.landCover = self.landCover(for: world)
        started.railways = railways
        started.collectedStamps = stationStamps.dates
        // Decision 88: land not read round a station built while the app
        // had no population; for a save, its roads read already (decision
        // 419).
        started.readLandRoundStations(roads: roads)
        started.playSound = playSound
        started.previewSound = previewSound
        started.worksOutPreviewsOnTheNextTurn = worksOutPreviewsOnTheNextTurn
        started.duckMusic = duckMusic
        duckMusic?(1)
        started.runningSound = runningSound
        runningSound?(nil)
        weatherSound?(nil)
        started.weatherSound = weatherSound
        started.platformAmbienceSound = platformAmbienceSound
        platformAmbienceSound?(nil)
        started.biomeAmbienceSound = biomeAmbienceSound
        biomeAmbienceSound?(nil)
        started.cabAnnouncement = cabAnnouncement
        cabAnnouncement?(nil)
        started.musicMoodTarget = musicMoodTarget
        started.refreshMusicMood(at: ProcessInfo.processInfo.systemUptime)
        if let news { started.restoreNews(news) }
        if isDemo { started.news.isDemo = true }
        started.onTutorialCompleted = { [weak self] in self?.noteTutorialCompleted() }
        // Decision 188, later fix: the tutorial skipped, or left, in an
        // earlier game or launch, offered at the same step.
        if !isDemo, let step = preferences.tutorialStepToResume {
            started.keepTutorialToResume(atStep: step)
            started.notedTutorialStepToResume = step
        }
        started.onTutorialStepToResume = { [weak self] step in
            self?.noteTutorialStepToResume(step)
            self?.noteLessonStep(step)
        }
        started.onMidnight = { [weak self, weak started] in
            guard let self, let started else { return }
            // An achievement, the rarer, has the status line last.
            self.checkStationStamps(of: started)
            // Decision 788: the winter event's badge of the week.
            self.checkWinterEvent(of: started)
            // Decision 1804: monotonic 15-tier company rank promotion.
            self.checkCompanyRankPromotion(of: started)
            self.checkAchievements(of: started)
            // Decision 712: the flights yesterday's riders opened.
            self.checkAirRoutes(of: started)
        }
        // And those a save read back had opened already: the device
        // forgets them when the app is installed again.
        checkAirRoutes(of: started)
        // Decision 1229: request any missing non-removed optional prefecture
        // parts needed by this world (or its chosen start) in the background
        // without blocking opening the game or save.
        if let ground = overseasGround, ground.city.supportsPartDownloads {
            var needed = ground.city.partFolders(neededBy: world, ground: ground)
            if let startingPart { needed.insert(startingPart) }
            // Decision 1331: and the player is told some land comes later.
            if askForMapPackParts(needed.sorted(), of: ground.city) {
                started.message = StatusMessage(kind: .success, text: ground.city.partsStillComingText(in: language))
            }
        }
        session = started
        unplayableGame = unplayable
        gameRow = row
        keptForLesson = nil
        // Decision 795: the lines this game's row wore the livery on.
        attachChristmasLivery(to: started, row: row)
        // Decision 2173: and the opening livery, with the festival's missions.
        attachOpeningEvent(to: started, row: row)
        // Decision 983: and the paints its lines' trains wore.
        attachTrainPaints(to: started, row: row)
        // Decision 1834: and the appearances they were given.
        attachTrainAppearances(to: started, row: row)
        // Decision 1095 (FUSE-LINE-ERA): per-line modern/vintage 3D trackside style.
        if !isLookingAtSharedNetwork {
            started.attachLineEraPersistence(key: row.map { "row:\($0)" })
        }
        gamesBegun += 1
        gameIsOpen.value = true
        startLessonClock()
        lastSlotWorld = started.worldToSave
        message = nil
        playSound?(.transition)
        if isActive {
            started.startGameLoop()
        }
        refresh()
        return true
    }

    /// Decision 2552: why ``begin(_:keepingAutosave:news:isDemo:roads:row:autosavingAt:startingPart:taking:)``
    /// could not take its map, where the player is. The picker that answers
    /// ``pendingUnlock`` is gone by then, so it is said instead.
    private func sayMapNotTaken() {
        if pendingUnlock != nil, let mapUnlock {
            pendingUnlock = nil
            message = StatusMessage(kind: .failure, text: MapUnlockCopy.settingsStatus(for: mapUnlock.snapshot(), in: language))
        }
        if let session { session.message = message }
    }

    // MARK: - Real-world data

    /// Reads the real-world data with `read` off the main actor, so the
    /// start screen shows at once, then hands it to this launcher and to
    /// the game being played, if any (one continued or started while it was
    /// read). ``isLoadingRealWorldData`` is `true` until then, and nothing
    /// sees part of the data: it arrives all at once. Reads once; a second
    /// call returns the first one's task.
    @discardableResult
    public func loadRealWorldData(reading read: @escaping @Sendable () -> RealWorldData) -> Task<Void, Never> {
        if let realWorldLoad { return realWorldLoad }
        isLoadingRealWorldData = true
        let load = Task { await self.readRealWorldData(read) }
        realWorldLoad = load
        return load
    }

    /// Decision 858: reads the real-world data again with `read`, after
    /// the first read (``loadRealWorldData(reading:)``) and any earlier
    /// one of these: a city's map pack arrived since, so its map, its
    /// railways and its flights are in from then on, in the game being
    /// played too, without the app being opened again.
    /// ``isLoadingRealWorldData`` stays `false`: what was read before is
    /// used until the new data replaces it, all at once.
    @discardableResult
    public func reloadRealWorldData(reading read: @escaping @Sendable () -> RealWorldData) -> Task<Void, Never> {
        let earlier = realWorldReload ?? realWorldLoad
        let load = Task {
            await earlier?.value
            await self.readRealWorldData(read)
        }
        realWorldReload = load
        return load
    }

    private func readRealWorldData(_ read: @escaping @Sendable () -> RealWorldData) async {
        do {
            let data = await Task.detached(priority: .userInitiated, operation: read).value
            // Decision 400's sequel (#1260's rest): the roads the game being
            // played will read with the data, read here too, off the main
            // actor: an old save's land, read before its game had roads, is
            // some seconds of them.
            let world = self.session?.world
            let roads = await Task.detached(priority: .userInitiated) {
                world.flatMap {
                    GameSession.roadsReadAhead(
                        of: $0, population: data.population, places: data.places,
                        water: Self.water(for: $0, grounds: data.overseas, awaited: data.overseasAwaited + data.overseasUnreadable, taiwan: data.water), coverage: data.coverage, baseMap: data.baseMap
                    )
                }
            }.value
            // Decision 1451: timed, so a stall it causes (a map pack that
            // came, read again) is named rather than counted in "other".
            FrameCostMeter.shared.measure(.purchase) { self.install(data, roads: roads) }
        }
    }

    private func install(_ data: RealWorldData, roads: RoadsReadAhead?) {
        population = data.population
        overseasGrounds = data.overseas
        overseasAwaited = data.overseasAwaited
        overseasUnreadable = data.overseasUnreadable
        // Decision 1331: the settings offer to download it again.
        for place in data.overseasUnreadable { MapPackDownloads.noteUnreadable(place.city) }
        places = data.places
        water = data.water
        heights = data.heights
        coverage = data.coverage
        baseMap = data.baseMap
        realBuses = data.realBuses
        placeNames = data.placeNames
        sightVisitors = data.sightVisitors
        landCover = data.landCover
        railways = data.railways
        coachNetwork = data.coaches
        realWorldIssues = data.issues
        if let session {
            // Decision 706: a game begun while the data was read.
            if let coachNetwork { session.giveCoachStops(of: coachNetwork) }
            let overseasGround = overseasGrounds.first { $0.holds(session.world) }
            session.overseasCity = overseasGround?.city
            session.population = self.population(for: session.world)
            session.places = places
            session.water = self.water(for: session.world)
            session.heights = self.heights(for: session.world)
            session.coverage = coverage
            session.baseMap = baseMap
            session.realBuses = realBuses
            session.placeNames = self.placeNames(for: session.world)
            session.sightVisitors = sightVisitors
            session.landCover = self.landCover(for: session.world)
            session.railways = railways
            // Decision 1834: the map's region, known once its data is read.
            syncTrainAppearanceAccess(of: session)
            // Decision 88: land not read round a station built while the
            // app had no population, as when a game begins (``begin``);
            // its roads read already.
            session.readLandRoundStations(roads: roads)
            // Decision 712: the cities read just now, and their flights.
            checkAirRoutes(of: session)
            // Decision 858: a game begun while the data was read, on a
            // city's map whose pack is not here: it has no ground until
            // the pack is, and the player is told why.
            // Decision 1331: nor is it played or saved from then on: its
            // time stands still, and the saves stay as they were before it
            // was opened. It opens again from Continue once the map is
            // here, rather than go on from the time it had no ground.
            let found = unplayable(session.world, loading: false)
            switch found?.reason {
            case .notDownloaded?:
                MapPackDownloads.ask(found!.city)
                holdUnplayable(found!, of: session)
                sayNotDownloaded(found!.city)
            case .unreadable?:
                holdUnplayable(found!, of: session)
                sayUnreadable(found!.city)
            case .outdated?:
                holdUnplayable(found!, of: session)
                sayOutdated(found!.city)
            case .notRead?, nil:
                if unplayableGame?.reason == .notRead {
                    unplayableGame = nil
                } else if let held = unplayableGame, overseasGrounds.contains(where: { $0.city == held.city }) {
                    // Decision 1812 (H3): keep the held game stopped (preserving
                    // save safety) and surface `downloadedReopenText` on both
                    // the launcher and the open session so the player knows to
                    // go back to the start screen and tap Continue.
                    let text = held.city.downloadedReopenText(in: language)
                    message = StatusMessage(kind: .success, text: text)
                    session.message = StatusMessage(kind: .success, text: text)
                    mapPackMessage = nil
                }
                if let ground = overseasGround, ground.city.supportsPartDownloads,
                   askForMapPackParts(ground.city.partFolders(neededBy: session.world, ground: ground).sorted(), of: ground.city),
                   unplayableGame == nil
                {
                    session.message = StatusMessage(kind: .success, text: ground.city.partsStillComingText(in: language))
                }
            }
        }
        isLoadingRealWorldData = false
        // MAP-PACK-99: the pack the start screen said was downloading may
        // be among what was read just now.
        refreshMapPackMessage()
    }

    /// Decision 1229: asks for any missing, non-removed optional prefecture
    /// parts of `city` in `folders`, in the background without blocking play.
    /// Decision 1331: whether any of them is not read yet (still coming).
    @discardableResult
    private func askForMapPackParts(_ folders: some Sequence<String>, of city: OverseasMap) -> Bool {
        guard city.supportsPartDownloads else { return false }
        let removed = MapPackChoices.removedParts()
        let active = MapPack.current(city)?.activeParts
        var coming = false
        for folder in folders where city.partFolders.contains(folder) && !removed.contains(folder) {
            MapPackDownloads.ask(MapPackPart(city: city, folder: folder))
            if let active, !active.contains(folder) { coming = true }
        }
        return coming
    }

    /// Decision 1331: the game being played was found unplayable once the
    /// data came: its time stops, and nothing of it is saved.
    private func holdUnplayable(_ found: UnplayableMap, of session: GameSession) {
        unplayableGame = found
        session.stopGameLoop()
    }

    /// Decision 1331 & 1812 (H4): the message that `city`'s map pack on the
    /// device cannot be read, kept in ``mapPackMessage`` so redownloading it
    /// updates live and transitions to ``OverseasMap/downloadedText(in:)`` or
    /// ``OverseasMap/downloadedReopenText(in:)`` once installed.
    private func sayUnreadable(_ city: OverseasMap) {
        let text = city.unreadableText(in: language)
        message = StatusMessage(kind: .failure, text: text)
        mapPackMessage = (city, text, .unreadable)
    }

    /// Decision 1341: the message that `city`'s map pack on the device is
    /// too old for the game.
    private func sayOutdated(_ city: OverseasMap) {
        message = StatusMessage(kind: .failure, text: city.outdatedText(in: language))
        mapPackMessage = nil
    }

    /// MAP-PACK-99: the message that `city`'s map pack is not here yet
    /// (``OverseasMap/notDownloadedText(in:)``), kept so that it follows
    /// the download (``refreshMapPackMessage()``).
    private func sayNotDownloaded(_ city: OverseasMap) {
        let text = city.notDownloadedText(in: language)
        message = StatusMessage(kind: .failure, text: text)
        mapPackMessage = (city, text, .notDownloaded)
    }

    /// MAP-PACK-99: brings the message that a city's map pack is
    /// downloading up to date: how far the download is now, and, once the
    /// pack is read, that the map can be played. The app calls it when a
    /// download's status or progress changes
    /// (``MapPackDownloads/statusChanged``, ``MapPackDownloads/progressChanged``).
    /// Nothing when the message is no longer that one. 0.6.0 (161): the
    /// message was written once, so the start screen went on saying 99%
    /// after the map was there, until the app was opened again.
    public func refreshMapPackMessage() {
        guard let held = mapPackMessage else { return }
        guard message?.text == held.text else {
            mapPackMessage = nil
            return
        }
        if overseasGrounds.contains(where: { $0.city == held.city }) {
            mapPackMessage = nil
            // Decision 1331: a game held on it opens again from Continue.
            let text = unplayableGame?.city == held.city
                ? held.city.downloadedReopenText(in: language) : held.city.downloadedText(in: language)
            message = StatusMessage(kind: .success, text: text)
            if unplayableGame?.city == held.city {
                session?.message = StatusMessage(kind: .success, text: text)
            }
            return
        }
        // Decision 1812 (H4): keep the unreadable notice intact while the pack
        // is still refused/unreadable, and switch to live download progress as
        // soon as the player starts downloading it again.
        if held.origin == .unreadable, MapPackDownloads.status(held.city) != .downloading {
            return
        }
        let text = held.city.notDownloadedText(in: language)
        guard text != held.text else { return }
        message = StatusMessage(kind: .failure, text: text)
        mapPackMessage = (held.city, text, .notDownloaded)
    }

    // MARK: - Saving

    /// Saves the game being played as a new save of the player's own,
    /// reported in the game's status line when it is written.
    /// Named `name` (decision 184), when the player gave one.
    ///
    /// The game is saved as it is now: the world is copied here, and
    /// encoded and written off the main thread (decision 45, later). The
    /// task ends once the status line and the list of saves say so.
    @discardableResult
    public func saveCurrentGame(at date: Date = Date(), named name: String? = nil) -> Task<Void, Never> {
        guard let session else { return Task {} }
        // Decision 409: a friend's network only looked at is never saved.
        guard !isLookingAtSharedNetwork else {
            session.message = StatusMessage(kind: .failure, text: Self.lookingIsNotSaved(in: language))
            return Task {}
        }
        // Decision 1331: nor a game on a map that cannot be played now.
        if let unplayableGame {
            session.message = StatusMessage(kind: .failure, text: unplayableGame.city.notSavedText(in: language))
            return Task {}
        }
        let language = language
        // Decision 502: Save Game writes the game's row again; Save As, a
        // name of the player's, starts a row of its own, which the game is
        // then kept in. A new row's name is taken now, so the autosaves
        // written meanwhile name it.
        let row = (name == nil ? gameRow : nil) ?? library.newRow(at: date, besides: [gameRow].compactMap { $0 })
        gameRow = row
        keepChristmasLivery()
        keepOpeningLivery()
        keepTrainPaints()
        keepTrainAppearances()
        return write(session.worldToSave, news: session.news, as: .manual, at: date, named: name, row: row) { [weak self, weak session] result in
            switch result {
            case .success(let entry):
                session?.message = StatusMessage(kind: .success, text: entry.name.map {
                    language.text("Saved the game as \"\($0)\".", "已儲存遊戲：「\($0)」。")
                } ?? language.text("Saved the game.", "已儲存遊戲。"))
            case .failure(let error):
                session?.message = StatusMessage(kind: .failure, text: error.playerMessage(in: language))
            }
            self?.refresh()
        }
    }

    /// Writes the game being played over the autosave, waiting for it to
    /// be written. A failure is reported in the game's status line.
    /// Returns whether it was saved; `false` without a game.
    ///
    /// `refreshing` false leaves the list of saves as it was (decision 184,
    /// later): reading the list decodes the head of every save in the
    /// folder on the main thread. The start screen reads it again
    /// (``returnToStart()``).
    ///
    /// The autosave on leaving the app and the periodic one are written in
    /// the background instead (``autosaveInBackground(at:)``,
    /// ``autosaveSlotInBackground(at:)``).
    ///
    /// Decision 1677 (L58 P1-5): the main thread waits here while the whole
    /// game is encoded and written, so no path of the app calls it with a
    /// game to write: Back to Start is ``returnToStartInBackground(at:)``,
    /// and a lesson or a friend's network keeps the game off the main
    /// thread (``keepingGameFirst(at:waiting:then:)``; Debug builds'
    /// `-tutorial-step` waits, asked at launch with no game open). It stays
    /// for the tests and tools that want the file written when it returns.
    @discardableResult
    public func autosaveCurrentGame(at date: Date = Date(), refreshing: Bool = true) -> Bool {
        guard let session else { return false }
        // Decision 409: looking at a friend's network writes nothing; the
        // autosave is still the player's own game. Decision 1331: nor does
        // a game on a map that cannot be played now.
        guard !isLookingAtSharedNetwork, !holdsUnplayableGame else { return true }
        recordChallengeResult(at: date)
        let (library, world, news) = (library, session.worldToSave, session.news)
        do throws(SaveError) {
            let row = gameRow
            try afterSaves { () throws(SaveError) in try library.save(world, news: news, as: .autosave, at: date, row: row) }
            if refreshing { refresh() }
            return true
        } catch {
            session.message = StatusMessage(kind: .failure, text: error.playerMessage(in: language))
            return false
        }
    }

    /// Writes the game being played over the latest autosave in the
    /// background (decision 45, later): the autosave on leaving the app
    /// (the periodic one is taken in turn since decision 192,
    /// ``autosaveSlotInBackground(at:)``). The world is copied now, the moment it is saved; it
    /// is encoded and written off the main thread, so the game does not
    /// stop while it is. A failure is reported in the game's status line
    /// when the task ends. The list of saves is left as it was, as
    /// ``autosaveCurrentGame(at:refreshing:)`` leaves it with `refreshing`
    /// false. `nil` without a game.
    @discardableResult
    public func autosaveInBackground(at date: Date = Date()) -> Task<Void, Never>? {
        guard let session, !isLookingAtSharedNetwork, !holdsUnplayableGame else { return nil }
        recordChallengeResult(at: date)
        let language = language
        return write(session.worldToSave, news: session.news, as: .autosave, at: date) { [weak session] result in
            guard case .failure(let error) = result else { return }
            session?.message = StatusMessage(kind: .failure, text: error.playerMessage(in: language))
        }
    }

    /// Takes the game being played as the next autosave in turn (decision
    /// 192), in the background as ``autosaveInBackground(at:)``: the
    /// periodic autosave. Nothing is written, and `nil` returned, when
    /// the game is as the last one taken (or as it began): a paused game
    /// left alone would otherwise push out the autosaves worth going back
    /// to. `nil` without a game.
    @discardableResult
    public func autosaveSlotInBackground(at date: Date = Date()) -> Task<Void, Never>? {
        guard let session, !isLookingAtSharedNetwork, !holdsUnplayableGame else { return nil }
        let world = session.worldToSave
        guard world != lastSlotWorld else { return nil }
        lastSlotWorld = world
        recordChallengeResult(at: date)
        let language = language
        return write(world, news: session.news, as: .autosave, inTurn: true, at: date) { [weak session] result in
            guard case .failure(let error) = result else { return }
            session?.message = StatusMessage(kind: .failure, text: error.playerMessage(in: language))
        }
    }

    /// Returns once every save queued so far is written: the app keeps
    /// running in the background until then after leaving the
    /// foreground.
    public func savesWritten() async {
        await withCheckedContinuation { (written: CheckedContinuation<Void, Never>) in
            saveQueue.async { written.resume() }
        }
    }

    /// Queues `world` to be written after the saves already queued, at
    /// once, and calls `done` on the main actor with how it went.
    private func write(
        _ world: GameWorld, news: NewsLog, as kind: SaveLibrary.Kind, inTurn: Bool = false, at date: Date, named name: String? = nil,
        row: String? = nil, then done: @escaping @MainActor (Result<SaveLibrary.Entry, SaveError>) -> Void
    ) -> Task<Void, Never> {
        let library = library
        // Decision 502: an autosave names the game's row.
        let row = kind == .manual ? row : gameRow
        let (written, report) = AsyncStream.makeStream(of: Result<SaveLibrary.Entry, SaveError>.self)
        let savesWaiting = savesWaiting
        savesWaiting.queued()
        saveQueue.async {
            savesWaiting.began()
            report.yield(Result { () throws(SaveError) in
                inTurn
                    ? try library.saveAutosaveSlot(world, news: news, at: date, row: row).entry
                    : try library.save(world, news: news, as: kind, at: date, named: name, row: row)
            })
            report.finish()
        }
        return Task {
            for await result in written {
                done(result)
            }
        }
    }

    /// Runs `work`, which reads or changes the saves' folder, after the
    /// saves queued before it are written, the main thread waiting.
    ///
    /// Decision 1677 (L58 P1-5): no path of the app writes a game here
    /// any more; what is left waits for a file moved or a list read
    /// (``begin(_:keepingAutosave:news:isDemo:roads:row:autosavingAt:startingPart:)``'s
    /// autosave kept, Back to Start's write a game opened meanwhile waits
    /// for), the UI tests' ``readsSavesAtOnce`` and the waiting
    /// ``autosaveCurrentGame(at:refreshing:)`` the tests and tools call.
    /// Everything else goes through ``queueAfterSaves(_:then:)``.
    @discardableResult
    private func afterSaves<T>(_ work: () throws(SaveError) -> T) throws(SaveError) -> T {
        // PERF-DEVICE 1: the main thread waits here, so an iCloud round
        // ahead of it ends at its next save.
        savesWaiting.queued()
        return try saveQueue.sync {
            savesWaiting.began()
            return Result(catching: work)
        }.get()
    }

    /// Decision 1677 (L58 P1-5): `work`, which reads or changes the saves'
    /// folder, queued after the saves queued before it (one after another,
    /// in the order asked) and run off the main thread; `done` then has
    /// how it went on the main actor. The main thread never waits for it,
    /// so a game written before another opens, or a save renamed while a
    /// large autosave is still being written, never holds the screen, nor
    /// the app's move to the background (which iOS ends the app for when
    /// the main thread does not answer in time). The task ends once `done`
    /// has run.
    @discardableResult
    private func queueAfterSaves<T: Sendable>(
        _ work: @escaping @Sendable () throws(SaveError) -> T,
        then done: @escaping @MainActor (Result<T, SaveError>) -> Void
    ) -> Task<Void, Never> {
        let (finished, report) = AsyncStream.makeStream(of: Result<T, SaveError>.self)
        let savesWaiting = savesWaiting
        // PERF-DEVICE 1: an iCloud round ahead of it ends at its next save.
        savesWaiting.queued()
        saveQueue.async {
            savesWaiting.began()
            report.yield(Result(catching: work))
            report.finish()
        }
        return Task {
            for await result in finished {
                done(result)
            }
        }
    }

    // MARK: - The game kept before another opens (decision 1677)

    /// Whether the game being played is being written before another
    /// opens in its place (``keepingGameFirst(at:waiting:then:)``, decision 1677):
    /// the game is stopped meanwhile, and no other is opened over it.
    public private(set) var isKeepingGame = false

    @ObservationIgnored private var keepingGame: Task<Void, Never>?
    /// Decision 1677: the write of the earlier version of a save just
    /// opened as the autosave (``load(_:at:)``), queued by ``begin``, which
    /// the load's task waits for; `nil` when the last game begun wrote none.
    @ObservationIgnored private var autosaveOfGameBegun: Task<Void, Never>?

    /// Returns once the game being played, written before another opens,
    /// is in the saves and the other opened, or the write failed and the
    /// game stays (decision 1677); at once when none is being written.
    public func gameKept() async {
        await keepingGame?.value
    }

    /// Runs `next`, which opens another game in place of the one being
    /// played, once that one is in the saves (Reviews L2-1, L3-1): a lesson
    /// started from the station master, the goals panel or a lesson
    /// result, or a friend's network opened. Decision 1677 (L58 P1-5): the
    /// game is copied now and stopped, and it is written over the autosave
    /// off the main thread, after the saves queued before it, as Back to
    /// Start writes it (``returnToStartInBackground(at:)``); on a large
    /// map a save is seconds of a phone's time, which the main thread
    /// used to wait out. One that cannot be written is not left: it goes on,
    /// with why on its status line, and `next` is not run. Nor is it when
    /// another game opened meanwhile (Back to Start, a save loaded).
    ///
    /// With no game, or one nothing of is saved (a friend's network only
    /// looked at, a game on a map that cannot be played now), `next` runs at
    /// once and its answer is returned. Otherwise `true`, the switch under
    /// way; `false`, nothing done, while another is (``isKeepingGame``).
    ///
    /// `waiting` writes the game on the main thread, as before, and runs
    /// `next` at once: only for Debug builds' `-tutorial-step`
    /// (``startTutorial(atStep:)``), asked at launch with no game open.
    @discardableResult
    private func keepingGameFirst(at date: Date = Date(), waiting: Bool = false, then next: @escaping @MainActor () -> Bool) -> Bool {
        guard !isKeepingGame else { return false }
        guard let session, !isLookingAtSharedNetwork, !holdsUnplayableGame else { return next() }
        if waiting {
            return autosaveCurrentGame(at: date, refreshing: false) && next()
        }
        isKeepingGame = true
        session.stopGameLoop()
        recordChallengeResult(at: date)
        let (library, world, news, row, begun) = (library, session.worldToSave, session.news, gameRow, gamesBegun)
        keepingGame = queueAfterSaves({ () throws(SaveError) in
            _ = try library.save(world, news: news, as: .autosave, at: date, row: row)
        }) { [weak self] written in
            guard let self else { return }
            self.isKeepingGame = false
            self.keepingGame = nil
            guard self.session === session, self.gamesBegun == begun else { return }
            switch written {
            case .success:
                _ = next()
            case .failure(let error):
                session.message = StatusMessage(kind: .failure, text: error.playerMessage(in: self.language))
                if self.isActive { session.startGameLoop() }
            }
        }
        return true
    }

    /// Autosaves and goes back to the start screen. If the autosave fails
    /// the game stays, with the failure on its status line, rather than
    /// being thrown away unsaved, and the player is asked whether to leave
    /// without saving (``unsavedLeaving``, decision 497 P2-6).
    ///
    /// Decision 1677: it waits for the autosave on the main thread, so the
    /// app calls it only with nothing to write
    /// (``returnToStartInBackground(at:)``); the tests call it to have the
    /// file written when it returns.
    public func returnToStart() {
        guard session == nil || autosaveCurrentGame(refreshing: false) else {
            if let message = session?.message, message.kind == .failure {
                unsavedLeaving = UnsavedLeaving(reason: message.text)
            }
            return
        }
        leaveGame()
        refresh()
        afterLeaving()
    }

    /// Decision 497 (P2-6): set when Back to Start could not write the
    /// autosave; the app asks whether to leave without saving
    /// (``leaveWithoutSaving()``) or keep playing (``keepPlayingUnsaved()``).
    public private(set) var unsavedLeaving: UnsavedLeaving?

    /// Leaves the game unsaved for the start screen, after Back to Start
    /// failed to save it and the player chose to (``unsavedLeaving``).
    /// Nothing without that question.
    public func leaveWithoutSaving() {
        guard unsavedLeaving != nil else { return }
        unsavedLeaving = nil
        leaveGame()
        refreshInBackground()
        afterLeaving()
    }

    /// Answers ``unsavedLeaving`` by staying in the game.
    public func keepPlayingUnsaved() {
        unsavedLeaving = nil
    }

    /// Whether the game menu's Back to Start is writing the autosave
    /// before it leaves (``returnToStartInBackground(at:)``).
    public private(set) var isReturningToStart = false

    /// ``returnToStart()`` without holding the main thread (decision 497,
    /// P2-2): the game stops at once and the world is copied then; the
    /// autosave is encoded and written, and the list of saves read, on the
    /// saves' queue, after any save or iCloud round queued before it (on a
    /// large map a save is a few MB). PERF-DEVICE 4: the start screen comes
    /// at once, not when the autosave is written (on the author's largest
    /// save, 30 MB, three to four seconds on a phone). If it fails, the
    /// game comes back and goes on, with the failure on its status line,
    /// and the player is asked whether to try again, leave without saving
    /// or keep playing (``unsavedLeaving``). A game opened meanwhile waits
    /// for the write first (P2-1, REVIEW-L21), so the game left is never
    /// thrown away unasked and the game opened is never covered by the
    /// saving cover. Nothing, and `nil`, while one is under way
    /// (``isReturningToStart``).
    @discardableResult
    public func returnToStartInBackground(at date: Date = Date()) -> Task<Void, Never>? {
        guard !isReturningToStart else { return nil }
        guard let session, !isLookingAtSharedNetwork, !holdsUnplayableGame else {
            returnToStart()
            return nil
        }
        isReturningToStart = true
        session.stopGameLoop()
        recordChallengeResult(at: date)
        let (library, world, news, row) = (library, session.worldToSave, session.news, gameRow)
        listRead &+= 1
        let outcome = LeavingWrite()
        leaving = Leaving(game: session, row: row, read: listRead, outcome: outcome)
        let (written, report) = AsyncStream.makeStream(of: Void.self)
        let savesWaiting = savesWaiting
        savesWaiting.queued()
        saveQueue.async {
            savesWaiting.began()
            outcome.result = Result { () throws(SaveError) in
                _ = try library.save(world, news: news, as: .autosave, at: date, row: row)
                return library.entries()
            }
            report.yield()
            report.finish()
        }
        leaveGame()
        return Task {
            for await _ in written { settleLeaving() }
        }
    }

    /// P2-1 (REVIEW-L21): the game Back to Start left while its autosave
    /// is written (``returnToStartInBackground(at:)``).
    private struct Leaving {
        let game: GameSession
        let row: String?
        let read: Int
        let outcome: LeavingWrite
    }

    @ObservationIgnored private var leaving: Leaving?

    /// Ends ``leaving`` once its autosave is written, whichever comes
    /// first: the write's own report, or a game opened meanwhile
    /// (``begin(_:keepingAutosave:news:isDemo:roads:row:autosavingAt:)``).
    /// `false` when it failed and the game left came back.
    @discardableResult
    private func settleLeaving() -> Bool {
        guard let left = leaving, let result = left.outcome.result else { return true }
        leaving = nil
        isReturningToStart = false
        switch result {
        case .success(let list):
            if listRead == left.read { entries = list }
            afterLeaving()
            return true
        case .failure(let error):
            let reason = error.playerMessage(in: language)
            comeBack(to: left.game, row: left.row)
            left.game.message = StatusMessage(kind: .failure, text: reason)
            unsavedLeaving = UnsavedLeaving(reason: reason)
            return false
        }
    }

    /// PERF-DEVICE 4: back to `left`, the game Back to Start left before
    /// its autosave failed, as it was, the start screen showing nothing
    /// else meanwhile.
    private func comeBack(to left: GameSession, row: String?) {
        session = left
        gameRow = row
        gameIsOpen.value = true
        startLessonClock()
        playSound?(.transition)
        if isActive { left.startGameLoop() }
    }

    /// Answers ``unsavedLeaving`` by trying Back to Start again.
    public func tryLeavingAgain() {
        guard unsavedLeaving != nil else { return }
        unsavedLeaving = nil
        returnToStartInBackground()
    }

    /// What going back to the start screen does once the game is saved.
    private func leaveGame() {
        unsavedLeaving = nil
        stopLessonClock()
        let left = session != nil
        session?.stopGameLoop()
        session = nil
        unplayableGame = nil
        isLookingAtSharedNetwork = false
        lookedAtCompany = nil
        gameIsOpen.value = false
        duckMusic?(1)
        runningSound?(nil)
        weatherSound?(nil)
        platformAmbienceSound?(nil)
        biomeAmbienceSound?(nil)
        cabAnnouncement?(nil)
        message = nil
        if left {
            playSound?(.transition)
        }
    }

    /// What going back to the start screen does once the list of saves is
    /// read again.
    private func afterLeaving() {
        tellOfSavesKeptTwice()
        syncSaves()
    }

    /// The saves' folder, for exporting a save from the list
    /// (``SaveLibrary/exportFile(of:)``, decision 381), written when it is
    /// shared.
    public var saveLibrary: SaveLibrary { library }

    /// Names the player's save `entry` `name`, or takes its name away when
    /// `name` is empty (decision 184). Decision 1677: off the main thread,
    /// after the saves queued before it (``changeSaves(_:)``).
    @discardableResult
    public func rename(_ entry: SaveLibrary.Entry, to name: String) -> Task<Void, Never> {
        let library = library
        return changeSaves { () throws(SaveError) in _ = try library.rename(entry, to: name) }
    }

    @discardableResult
    public func delete(_ entry: SaveLibrary.Entry) -> Task<Void, Never> {
        delete([entry])
    }

    /// Deletes `entries` (decision 502: the saves list's selection), all
    /// or none, each row with its earlier versions. Decision 1677: off the
    /// main thread, after the saves queued before it (``changeSaves(_:)``).
    @discardableResult
    public func delete(_ entries: [SaveLibrary.Entry]) -> Task<Void, Never> {
        let library = library
        return changeSaves { () throws(SaveError) in try library.delete(entries) }
    }

    /// Decision 1677 (L58 P1-5): `change` to the saves' folder (a rename,
    /// a delete), queued after the saves and iCloud round queued before it
    /// (on the start screen, Back to Start's autosave of a large map may
    /// still be written) and made off the main thread, the list read again
    /// with it; the list stays as it was until then. A failure is said on
    /// the start screen. The task ends once the list is the new one.
    @discardableResult
    private func changeSaves(_ change: @escaping @Sendable () throws(SaveError) -> Void) -> Task<Void, Never> {
        let library = library
        listRead &+= 1
        let read = listRead
        return queueAfterSaves({ () -> (SaveError?, [SaveLibrary.Entry]) in
            var failure: SaveError?
            do throws(SaveError) {
                try change()
            } catch {
                failure = error
            }
            return (failure, library.entries())
        }) { [weak self] done in
            guard let self, case .success(let (failure, list)) = done else { return }
            self.message = failure.map { StatusMessage(kind: .failure, text: $0.playerMessage(in: self.language)) }
            if self.listRead == read { self.entries = list }
        }
    }

    // MARK: - Foreground and background

    /// Whether the app is in the foreground. The game loop and the
    /// periodic autosave run only then; leaving the foreground stops them
    /// and autosaves in the background (``savesWritten()`` returns once it
    /// is written), and time spent away is not replayed.
    public func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        if active {
            startLessonClock()
            // Decision 397: what another device saved, before Continue.
            syncSaves()
            // Decision 1331: a game found unplayable stays stopped.
            // Decision 1677: so does one being written before another
            // opens, so nothing played after its copy is lost.
            if !isKeepingGame, unplayableGame == nil || unplayableGame?.reason == .notRead { session?.startGameLoop() }
            autosaveLoop = Task { [weak self] in
                while true {
                    do {
                        try await Task.sleep(for: GameLauncher.autosaveInterval)
                    } catch {
                        return
                    }
                    guard !Task.isCancelled, let self else { return }
                    self.autosaveSlotInBackground()
                }
            }
        } else {
            autosaveLoop?.cancel()
            autosaveLoop = nil
            stopLessonClock()
            session?.stopGameLoop()
            autosaveInBackground()
            // After the autosave, in the time the app is given to write it.
            syncSaves()
        }
    }
}

/// The real-world data the app bundles: who lives where in Taiwan, what
/// there is around places there, its water (decision 105), and its real
/// railways. Each is `nil` when its files cannot be read, and listed in
/// ``issues``.
public struct RealWorldData: Sendable {
    public let population: PopulationGrid?
    public let places: PlaceGrid?
    public let water: WaterGrid?
    /// Taiwan's ground height (decision 124).
    public let heights: HeightGrid?
    /// How much of the ground real buildings cover (decision 147).
    public let coverage: CoverageGrid?
    /// The base map (decision 400's sequel), whose roads a real-world
    /// map's land is read in with; the app maps its file (it is some
    /// 50 MB) rather than reading it.
    public var baseMap: BaseMapTiles?
    /// Taiwan's real bus stops (decision 424, C2); their files are read
    /// when the bus tool asks.
    public let realBuses: RealBusLibrary?
    /// Taiwan's coach network (decision 706).
    public let coaches: CoachNetwork?
    /// Taiwan's place names (decision 159).
    public let placeNames: PlaceNames?
    public let railways: RealRailways?
    /// The ground of each open city outside Taiwan (decision 712).
    public var overseas: [OverseasGround] = []
    /// Decision 858: the open cities whose map pack is not on the device
    /// (not downloaded yet), each where the app's own `pack.json` says its
    /// map lies.
    public var overseasAwaited: [OverseasPlace] = []
    /// Decision 1331: the open cities whose map pack is on the device and
    /// cannot be read, each where the app's own `pack.json` (or the
    /// download's) says its map lies.
    public var overseasUnreadable: [OverseasPlace] = []
    /// The sights' visitors of a year by the official count (decision 724).
    public var sightVisitors: SightVisitors?
    /// What covers Taiwan's ground (decision 811), for the 3D map.
    public var landCover: LandCoverGrid?
    /// The files that could not be read, and why: the grids' and the
    /// railways' (``RealRailways/Loaded/issues``).
    public let issues: [RealDataLoadIssue]

    public init(
        population: PopulationGrid?, places: PlaceGrid?, water: WaterGrid? = nil, heights: HeightGrid? = nil, coverage: CoverageGrid? = nil,
        placeNames: PlaceNames? = nil, realBuses: RealBusLibrary? = nil, coaches: CoachNetwork? = nil, railways: RealRailways?,
        issues: [RealDataLoadIssue]
    ) {
        self.population = population
        self.places = places
        self.water = water
        self.heights = heights
        self.coverage = coverage
        self.placeNames = placeNames
        self.realBuses = realBuses
        self.coaches = coaches
        self.railways = railways
        self.issues = issues
    }

    /// Reads `taiwan_population.json`, `taiwan_places.json`,
    /// `taiwan_water.json`, `taiwan_heights.dat` (and optional
    /// `taiwan_road_levels.dat`, decision 1218), `taiwan_coverage.dat`
    /// (decision 147), `taiwan_place_names.json` (decision 159),
    /// `taiwan_station_landmarks.json` (decision 569),
    /// `taiwan_no_build.json` (decision 385 (續)), `taiwan_sight_visitors.json`
    /// (decision 724), `taiwan_landcover.dat` (decision 811), the real bus stops' index
    /// `real_buses_index.json` (decision 424, C2; its city files are read
    /// later, when the bus tool asks) and the
    /// railways' files
    /// (``RealRailways/load(file:)``) through `file` (a name and extension
    /// to its contents). About 5.3 MB of JSON is decoded, and 12 MB of heights
    /// read (their rows decoded only when asked): call it off the
    /// main actor.
    ///
    /// Decision 712: and for each city of `overseas` the ground of its map
    /// pack (`pack`), with its railways (decision 697).
    public static func load(
        overseas: Set<OverseasMap> = OverseasMaps.open,
        pack: (OverseasMap) -> MapPack? = MapPack.current,
        manifest: (OverseasMap) -> Data? = MapPack.carriedManifest,
        file: @escaping @Sendable (_ name: String, _ ext: String) throws -> Data
    ) -> RealWorldData {
        var issues: [RealDataLoadIssue] = []
        func grid<Grid>(_ name: String, ext: String = "json", _ make: (Data) throws -> Grid) -> Grid? {
            do {
                return try make(file(name, ext))
            } catch {
                issues.append(RealDataLoadIssue(file: "\(name).\(ext)", error: error))
                return nil
            }
        }
        let population = grid("taiwan_population", PopulationGrid.init(data:))
        var places = grid("taiwan_places", PlaceGrid.init(data:))
        // Decision 385 (續): the land no one lives on goes with the places.
        places?.noBuild = grid("taiwan_no_build", RealNoBuildLand.init(data:))
        // Decision 1031: the registry's houses go with the no-build land.
        places?.noBuild?.registryHouses = grid("taiwan_registry_houses", ext: "dat", RegistryHouses.init(data:))
        // Decision 733: and the open cities' own, so no one lives on Hong
        // Kong's airport either.
        for city in OverseasMap.allCases where overseas.contains(city) {
            guard let land = pack(city)?.noBuildLand(airfields: false) else { continue }
            let taiwan = places?.noBuild
            places?.noBuild = taiwan.map { $0.adding(land) } ?? land
        }
        let water = grid("taiwan_water", WaterGrid.init(data:))
        var heights = grid("taiwan_heights", ext: "dat", HeightGrid.init(data:))
        // Decision 1218: Taiwan's surveyed street levels go with its ground when bundled.
        heights?.streetLevels = (try? file("taiwan_road_levels", "dat")).flatMap { try? StreetLevelGrid(data: $0) }
        var coverage = grid("taiwan_coverage", ext: "dat", CoverageGrid.init(data:))
        // Decision 1025: the land prices go with the coverage.
        coverage?.landPrice = grid("taiwan_land_price", ext: "dat", LandPriceGrid.init(data:))
        var placeNames = grid("taiwan_place_names", PlaceNames.init(data:))
        // Decision 569: the landmarks go with the place names.
        placeNames?.landmarks = grid("taiwan_station_landmarks", StationLandmarks.init(data:))
        let railways = RealRailways.load(overseas: overseas, pack: pack, file: file)
        // Decision 712: a city whose pack cannot be read is listed by the
        // railways already; one without an extent is listed here.
        var grounds: [OverseasGround] = []
        // Decision 858: a city whose pack is not here yet is known by the
        // app's own `pack.json` of it (`manifest`).
        var awaited: [OverseasPlace] = []
        // Decision 1331: and one whose pack is here and cannot be read.
        var unreadable: [OverseasPlace] = []
        for city in OverseasMap.allCases where overseas.contains(city) {
            guard let pack = pack(city) else {
                if let place = manifest(city).flatMap({ OverseasPlace(city: city, manifest: $0) }) { awaited.append(place) }
                continue
            }
            do {
                grounds.append(try OverseasGround(city: city, pack: pack))
            } catch {
                issues.append(RealDataLoadIssue(file: "MapPacks/\(city.packFolder)/pack.json", error: error))
                let known = manifest(city) ?? (try? pack.file("pack", "json"))
                if let place = known.flatMap({ OverseasPlace(city: city, manifest: $0) }) { unreadable.append(place) }
            }
        }
        let realBuses = grid("real_buses_index") { try RealBusLibrary(index: $0, file: file) }
        let coaches = grid("coach_network", CoachNetwork.init(data:))
        let sightVisitors = grid("taiwan_sight_visitors", SightVisitors.init(data:))
        var data = RealWorldData(
            population: population, places: places, water: water, heights: heights, coverage: coverage, placeNames: placeNames,
            realBuses: realBuses, coaches: coaches, railways: railways.railways,
            // Decision 858: a pack still to come is not a file that could
            // not be read; the map picker and the settings say it waits.
            issues: (issues + railways.issues).filter { issue in !awaited.contains { issue.file == "MapPacks/\($0.city.packFolder)" } }
        )
        data.overseas = grounds
        data.overseasAwaited = awaited
        data.overseasUnreadable = unreadable
        data.sightVisitors = sightVisitors
        // Decision 811: the land cover, for the 3D map's countryside.
        data.landCover = grid("taiwan_landcover", ext: "dat", LandCoverGrid.init(data:))
        return data
    }
}

/// P2-1 (REVIEW-L21): what Back to Start's autosave came to, set on the
/// saves' queue and read on the main thread.
final class LeavingWrite: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Result<[SaveLibrary.Entry], SaveError>?

    var result: Result<[SaveLibrary.Entry], SaveError>? {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}

/// PERF-DEVICE 1: how many saves are queued on the saves' queue and not
/// yet begun. An iCloud round on that queue asks it before each save it
/// compares, and ends early while one waits.
final class SavesWaiting: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var any: Bool { lock.withLock { count > 0 } }

    /// A save was queued.
    func queued() {
        lock.withLock { count += 1 }
    }

    /// A queued save began to be written.
    func began() {
        lock.withLock { count -= 1 }
    }
}

/// Whether a game is open, read on the saves' queue (decision 397).
/// A save being loaded counts as open (decision 502, after the third
/// review): a round then does not move its game to a row of its own while
/// it is read, as it would begin from the row it was read from.
final class GameOpenFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    /// The loadings under way (decision 2560).
    private var loads: Set<UUID> = []

    var value: Bool {
        get { lock.withLock { isOpen || !loads.isEmpty } }
        set { lock.withLock { isOpen = newValue } }
    }

    /// The loading `id` began reading a save.
    func beginLoading(_ id: UUID) {
        lock.withLock { _ = loads.insert(id) }
    }

    /// The loading `id` ended, or was stopped: only its own hold goes, and
    /// ending it twice changes nothing.
    func endLoading(_ id: UUID) {
        lock.withLock { _ = loads.remove(id) }
    }
}
