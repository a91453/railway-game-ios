import Foundation
import GameCore
import Observation

/// Owns the app's single authoritative ``GameWorld`` for as long as the app
/// runs, and applies every gameplay change to it through `GameWorld` commands.
///
/// SwiftUI observes the session rather than GameCore: `GameWorld` stays a
/// plain `Sendable` value type, and this class is the one place that holds it.
/// Views read ``world`` and call the session's methods; they never keep their
/// own copy of game state.
///
/// Besides the world, the session keeps only transient UI state: the selected
/// point and station, the active tool, the drafts of the network tool, the draft station name,
/// the selected train, the heading for placing it, the selected line, the
/// stops picked for a new line, the copied station demand, the tutorial on
/// screen, and the last action's message, written in ``language``. Anything shown about the game,
/// including where each train is and where it is going, is derived from
/// ``world`` on demand.
///
/// The session also hosts the game loop: it measures real time, turns it into
/// whole ticks with a ``TickAccumulator`` and calls `GameWorld.advance(ticks:)`.
/// Wall-clock time never reaches GameCore.
///
/// Main-actor isolated because SwiftUI and the game loop run on the main
/// actor, so no locks or `@unchecked Sendable` are needed. Only working out
/// a tick runs elsewhere, on a copy of the world, which the session takes as
/// its world only if no command changed it meanwhile (decision 143).
@MainActor
@Observable
public final class GameSession {
    /// The authoritative game state. Only the session mutates it.
    /// FOLLOW-FPS-SWIFTUI: while the 3D map is open over the 2D map
    /// (``setMap3DOpen(_:)``), a change tells only the views that read
    /// ``map3DWorld``, the 3D map's; the 2D map, its bars and panels under
    /// it are told once, as it closes (``CoveredMap``; the 2D map reads
    /// ``flatMapWorld``, decision 1872). They are not seen,
    /// and on a phone at 10× they were laid out again at every tick, half
    /// of the main thread at Kumamoto station (0.6.0 (154), Time Profiler).
    public internal(set) var world: GameWorld {
        get {
            accessWorld()
            return storedWorld
        }
        set {
            let covered = willChangeWorld()
            storedWorld = newValue
            didChangeWorld(covered: covered)
        }
        _modify {
            accessWorld()
            let covered = willChangeWorld()
            defer { didChangeWorld(covered: covered) }
            yield &storedWorld
        }
    }

    /// FOLLOW-FPS-SWIFTUI: ``world``, for the 3D map's views: reading it
    /// is told of every change, the 3D map open or not.
    public var map3DWorld: GameWorld {
        access(keyPath: \.map3DWorld)
        return storedWorld
    }

    /// Decision 1872: ``world``, for the 2D map itself: reading it is told
    /// of every change while nothing covers the 2D map, and once as the 3D
    /// map closes; not of ``refreshPanelsOverMap3D()``, which is for the
    /// panels alone.
    public var flatMapWorld: GameWorld {
        access(keyPath: \.flatMapWorld)
        return storedWorld
    }

    /// Decision 1872: whether the 2D map is reading (``readsForFlatMap(_:)``).
    @ObservationIgnored var isReadForFlatMap = false

    /// Decision 1872: ``world`` read, by the 2D map as ``flatMapWorld``.
    private func accessWorld() {
        if isReadForFlatMap {
            access(keyPath: \.flatMapWorld)
        } else {
            access(keyPath: \.world)
        }
    }

    /// FOLLOW-FPS-SWIFTUI: ``world``'s observers told of a change about
    /// to happen: under the 3D map, only ``map3DWorld``'s. Whether it was
    /// under the 3D map, for ``didChangeWorld(covered:)``.
    private func willChangeWorld() -> Bool {
        let covered = isMap3DOpen
        if !covered {
            _$observationRegistrar.willSet(self, keyPath: \.world)
            _$observationRegistrar.willSet(self, keyPath: \.flatMapWorld)
        }
        _$observationRegistrar.willSet(self, keyPath: \.map3DWorld)
        return covered
    }

    private func didChangeWorld(covered: Bool) {
        _$observationRegistrar.didSet(self, keyPath: \.map3DWorld)
        if covered {
            worldChangedUnderMap3D = true
        } else {
            _$observationRegistrar.didSet(self, keyPath: \.world)
            _$observationRegistrar.didSet(self, keyPath: \.flatMapWorld)
        }
    }

    /// FOLLOW-FPS-SWIFTUI: tells ``world``'s observers once that ``world``
    /// changed while covered by the 3D map. Decision 1872: and
    /// ``flatMapWorld``'s, but not while the 3D map is open, when only the
    /// panels over it are told.
    func notifyWorldChanged() {
        _$observationRegistrar.willSet(self, keyPath: \.world)
        _$observationRegistrar.didSet(self, keyPath: \.world)
        guard !isMap3DOpen else { return }
        _$observationRegistrar.willSet(self, keyPath: \.flatMapWorld)
        _$observationRegistrar.didSet(self, keyPath: \.flatMapWorld)
    }

    /// FOLLOW-FPS-SWIFTUI: whether ``world`` changed while the 3D map was
    /// open, so the 2D map is told as it closes.
    @ObservationIgnored var worldChangedUnderMap3D = false

    /// Decision 1840: the ``worldRevision`` the panels open over the 3D map
    /// were last told of (``refreshPanelsOverMap3D()``).
    @ObservationIgnored var panelsOverMap3DRevision = -1

    @ObservationIgnored private var storedWorld: GameWorld {
        didSet {
            worldRevision &+= 1
            if !isApplyingTick { commandRevision &+= 1 }
            // Decision 305: a paused game has no tick to look again after
            // a command (decision 330, later: off the main actor).
            if !isApplyingTick, world.clock.isPaused { lookAgainForNightSkip() }
            // Decision 566: a model new to the fleet, its arrival card.
            if !isApplyingTick { noteTrainArrivals() }
            // Decision 193: a change no recorded path made is logged as one.
            if !isLogging { log(.unrecorded("world")) }
            // FOLLOW-FPS-SWIFTUI: what only the 2D map shows, worked out
            // as the 3D map over it closes.
            if !isMap3DOpen {
                refreshScreenFacts()
                refreshMapMarks()
                refreshFollowBar()
            }
            // Review L14-5: the list of lines for sale, showing, checked
            // again once the land owned has changed under it.
            if !isApplyingTick, realLineListShown, world.mapExpansion?.owned != realLineCheckedLand { refreshRealLineAvailability() }
        }
    }
    /// Decision 367: what the screen's frame shows of the world, changed
    /// only when it changes (``ScreenFacts``), not at every tick.
    public internal(set) var screenFacts = ScreenFacts()
    /// Decision 377: what the map's alert bubbles show of the world,
    /// changed only when it changes (``MapMarks``).
    public internal(set) var mapBubbles: [MapMarks.Bubble] = []
    /// Decision 377: what the map's sight marks show, apart from the
    /// bubbles, whose waiting counts change at most ticks.
    public internal(set) var mapSights: [MapMarks.Sight] = []
    /// Decision 471: what the follow bar shows of the followed train,
    /// `nil` while no train is followed (``FollowBarFacts``), changed only
    /// when it changes.
    public internal(set) var followBar: FollowBarFacts?
    /// Decision 471: the followed train's trip progress, in thousandths
    /// (``FollowBarFacts/progress(of:)``), apart from ``followBar``.
    public internal(set) var followProgress: Double = 0
    /// Decision 1260: the stop the followed train runs to and the minutes
    /// to it (``FollowBarFacts/nextStopText(of:in:)``), `nil` at the last
    /// stop, on no trip or following no train. Apart from ``followBar``,
    /// as the progress is: at the higher speeds the minutes change at
    /// every tick, and only the bar's line for it looks again.
    public internal(set) var followNextStop: String?
    /// Decision 377: the game hour the station master's corner last looked
    /// at (``stationMasterRefreshKey``), changed only when a new hour
    /// begins, so the corner is not told to look again at every tick.
    public internal(set) var adviceHour: Int64 = 0
    /// What reached ``world`` since this session began (decision 193).
    @ObservationIgnored public internal(set) var commandLog: CommandLog
    /// Whether a path that logs its own change is changing ``world``.
    @ObservationIgnored var isLogging = false
    /// The transfer points last worked out (decision 298) and what from.
    @ObservationIgnored var transferMemo: TransferMemo?
    /// Counts the changes to ``world``, so what is worked out from it is
    /// kept until it changes.
    @ObservationIgnored private(set) var worldRevision = 0
    /// Counts the changes to ``world`` other than game time moving on (a
    /// command, an undo or redo, a setting), so what only those change
    /// (the lines along the track, ``trackInspection(of:)``, the network
    /// tool's previews, ``networkPreview``) is worked out
    /// once for them, not at every tick.
    @ObservationIgnored public private(set) var commandRevision = 0
    /// Decision 2611: ``commandRevision`` when what follows a tick (the news, the night's skip,
    /// the pulses) last looked at the world; `nil` before the first.
    @ObservationIgnored var followedRevision: Int?
    /// The losing line the station master names, kept between commands and
    /// days (decision 194, later; ``worstLosingLine``).
    @ObservationIgnored let lineLossLeaderMemo = LineLossLeaderMemo()
    /// Decision 597: the first line without a place to pass, kept between
    /// commands for the station master.
    @ObservationIgnored let placeToPassMemo = PlaceToPassMemo()
    /// Decision 330: the station master's advice the game loop's tick
    /// worked out, for the world at ``worldRevision`` `revision`.
    @ObservationIgnored var workedAdvice: (revision: Int, advice: WorkedAdvice)?
    /// Decision 459: the station master's advice for a game hour and
    /// ``commandRevision`` (``stationMasterAdvice``), which the news
    /// and the station master's corner both read.
    @ObservationIgnored var hourAdvice: HourAdvice?
    /// How many times ``stationMasterAdvice`` was worked out on the main
    /// actor (for the tests).
    @ObservationIgnored var stationMasterAdviceWorkedOut = 0

    /// ``GameWorld/worstLosingLine()``, worked out again only after a
    /// command or once a day has settled (decision 194, later): the station
    /// master asks every hour of game time.
    public var worstLosingLine: LineLossLeader? {
        lineLossLeaderMemo.leader(of: self)
    }

    /// How many times ``worstLosingLine`` was worked out (for the tests).
    var worstLosingLineWorkedOut: Int { lineLossLeaderMemo.workedOut }
    /// Whether ``finish(_:)`` is putting a step of game time in place.
    @ObservationIgnored var isApplyingTick = false
    /// The bubbles ``situationAlerts`` last worked out, and for what.
    @ObservationIgnored var situationAlertsMemo: SituationAlertsMemo?
    /// How many times ``situationAlerts`` was worked out on the main actor
    /// (for the tests).
    @ObservationIgnored var situationAlertsWorkedOut = 0
    /// Why lines hold their trains, as ``trainPathStatusText(of:)`` last
    /// worked it out, and for what.
    @ObservationIgnored var lineDispatchHoldMemo: LineDispatchHoldMemo?
    /// How many times ``lineDispatchHoldText(of:)`` was worked out (for
    /// the tests).
    @ObservationIgnored var lineDispatchHoldsWorkedOut = 0
    /// The line map ``trackInspection(of:)`` last built, and for which
    /// ``commandRevision``.
    @ObservationIgnored var inspectionLineMap: (revision: Int, map: LineMap)?
    /// The leg of a line the map shows (decision 201; ``routePreview``).
    public internal(set) var routePreviewRequest: RoutePreview.Request?
    /// The preview last worked out, and for which request and
    /// ``commandRevision``.
    @ObservationIgnored var routePreviewMemo: (revision: Int, request: RoutePreview.Request, preview: RoutePreview?)?
    /// The one-time card about track numbers and routes waiting to be
    /// shown (decision 201, later; ``RouteHint``).
    public internal(set) var routeHint: RouteHint.Trigger?
    /// The legs on two tracks or more when ``watchRouteHint()`` last looked.
    @ObservationIgnored var routeHintLegs: Set<RouteHint.Leg>?
    /// The lines a passing loop just built lies on, offered its signal
    /// station as a stop (decision 204, later; ``PassingLoopOffer``).
    public internal(set) var passingLoopOffer: PassingLoopOffer?
    /// The line whose train waits on single track, for the one-time card
    /// about passing loops (``PassingLoopHint``).
    public internal(set) var passingLoopHint: LineID?
    /// Decision 1254: topology-dependent single-track passing profiles kept
    /// per ``commandRevision`` (and across speed-only changes) so waiting
    /// trains do not re-run max-flow/dominator searches on every tick.
    @ObservationIgnored var passingLoopHintMemo: PassingLoopHintMemo?
    /// How many times ``PassingLoopHint`` computed a fresh line topology
    /// profile (for tests).
    @ObservationIgnored var passingLoopHintEvaluations = 0
    /// The track preview of the picked ends, kept for the draft and command
    /// it was worked out for (see ``networkPreview``).
    @ObservationIgnored var networkPreviewMemo: NetworkPreviewMemo?
    /// The passing loop at the picked place, kept as the track preview is.
    @ObservationIgnored var passingLoopMemo: PassingLoopMemo?
    /// Decision 264: what opening the drafted line costs, worked out once
    /// for each draft and world.
    @ObservationIgnored var lineOpeningMemo: LineOpeningMemo?
    /// Decision 590: whether a preview that runs a command on a copy of
    /// the world (``lineOpeningPreview``, ``lineConfirmationPreview``) is
    /// worked out on the main actor's next turn when the screen asks for
    /// it, rather than inside the view update that asked: those copies
    /// took the main thread's stack past its end under SwiftUI's deep view
    /// updates (112.1). The app's sessions only (``GameLauncher``); tests
    /// and the headless game read them at once.
    @ObservationIgnored public var worksOutPreviewsOnTheNextTurn = false
    /// Decision 1254: whether initial save-open ``situationAlerts`` and
    /// ``trafficOverlay`` reads (plus period rollovers without precomputed
    /// tick alerts) run off the main actor instead of blocking session init
    /// or the first frame. Enabled by ``GameLauncher`` for live app sessions;
    /// defaults to `false` so synchronous unit tests remain deterministic.
    @ObservationIgnored public var worksOutInitialMapReadsOffTheMainActor = false
    /// Decision 590: the previews waiting for the next turn.
    @ObservationIgnored var previewsWaiting: Set<WaitingPreview> = []
    /// Decision 590: counts the previews worked out on a later turn; read
    /// by a view that asked for one, so it looks again once it is in.
    var previewsWorkedOutLater = 0
    /// Decision 590: the tutorial step's answer and hint as they last were
    /// while no preview they read waited, kept for a turn that one waits.
    @ObservationIgnored var tutorialDoneKept: (index: Int, done: Bool)?
    @ObservationIgnored var tutorialHintKept: (index: Int, hint: TutorialHint?)?
    /// The draft's one line (``lineDraftSummary``), kept likewise.
    @ObservationIgnored var lineDraftSummaryMemo: LineDraftSummaryMemo?
    /// Decision 303: what the new line's confirmation card shows, kept
    /// likewise.
    @ObservationIgnored var lineConfirmationMemo: LineConfirmationMemo?
    /// The next steps (``nextSteps``), kept likewise, and
    /// those already answered with the check (``newlyMetNextSteps()``).
    @ObservationIgnored var nextStepsMemo: NextStepsMemo?
    @ObservationIgnored var nextStepsCelebrated: Set<NextStep>?
    /// The coverage the next steps last counted (``catchmentCoverage``),
    /// and how many times it was counted (for the tests).
    @ObservationIgnored var coverageMemo: CoverageMemo?
    @ObservationIgnored var catchmentCoverageCounted = 0
    /// Decision 264: the selected line's shortfall of places to pass.
    @ObservationIgnored var passingShortfallMemo: PassingShortfallMemo?
    /// The depot's sidings at the picked end, kept likewise.
    @ObservationIgnored var depotYardMemo: DepotYardMemo?
    /// The levelling of the platform's stretch, kept likewise (see
    /// ``networkPlatformLevelling``).
    @ObservationIgnored var platformLevellingMemo: PlatformLevellingMemo?
    /// The station layout's plan for the platform's stretch, kept likewise
    /// (decision 507, ``networkStationLayoutPreview``).
    @ObservationIgnored var stationLayoutMemo: StationLayoutMemo?
    /// The stretch beside the platform's, kept for the stretch and command
    /// it was looked for at (L3-11, ``networkPlatformBeside``).
    @ObservationIgnored var platformBesideMemo: PlatformBesideMemo?
    /// Decision 571: the crossovers the platform picked would get, kept
    /// for the pick and command as ``platformBesideMemo`` is.
    @ObservationIgnored var stationCrossoverMemo: (key: PlatformBesideMemo.Key, crossovers: [PlayerCommand.TrackStretch])?
    /// Decision 572: the crossovers the station panel offers, kept for the
    /// station and command (``stationCrossoverOffer(for:)``).
    @ObservationIgnored var stationCrossoverOfferMemo: StationCrossoverOfferMemo?
    /// Decision 761: the island rebuild the station panel offers, kept for
    /// the station and command (``stationIslandOffer(for:)``).
    @ObservationIgnored var stationIslandOfferMemo: StationIslandOfferMemo?
    /// Decision 770: the stations the island list offers, kept for the
    /// command they were worked out at (``islandRebuildList``).
    @ObservationIgnored var islandRebuildListMemo: (revision: Int, list: [IslandRebuildCandidate])?
    /// Decision 770: whether a station of the world is a real island station
    /// that still stands on two side platforms, kept for the command
    /// (``hasRealIslandsToRebuild``).
    @ObservationIgnored var realIslandsToRebuildMemo: (revision: Int, ids: [StationID])?
    /// Decision 770: the island list's card, while it is open.
    public var showsIslandRebuildList = false
    /// Which sights lie on track within a tap's reach, kept for the reach
    /// and command they were looked at for (L3-11, ``sightIsOnTrack(_:within:)``).
    @ObservationIgnored var sightsOnTrackMemo: SightsOnTrackMemo?
    /// How many times the track was searched for the two above (for the
    /// tests).
    @ObservationIgnored var trackSearchesWorkedOut = 0
    /// The sights panel's rows, kept for the day, command and language
    /// they were worked out for (CRASH-SIGHTS, ``sightsPanelRows``), and
    /// how many times they were (for the tests).
    @ObservationIgnored var sightRowsMemo: SightRowsMemo?
    @ObservationIgnored var sightRowsWorkedOut = 0
    /// Decision 1618: the sights panel's seasonal specials, kept for the
    /// command and the game's month they were worked out for
    /// (``seasonalTourismBoard``), and how many times they were (for the
    /// tests).
    @ObservationIgnored var seasonalTourismBoardMemo: SeasonalTourismBoardMemo?
    @ObservationIgnored var seasonalTourismBoardsWorkedOut = 0
    /// How many times the network tool's previews (the track, a passing
    /// loop, a depot, a platform's levelling) were worked out (for the tests).
    @ObservationIgnored var buildPreviewsWorkedOut = 0
    /// The tutorial's staffing plan of a line, kept for the world it was
    /// worked out for (see ``tutorialStaffingPlan(_:)``).
    @ObservationIgnored var tutorialStaffingMemo: (revision: Int, line: LineID, plan: LineStaffingPlan?)?
    /// The kinds and gauges of a line's track (``lineTrack(ofLine:)``),
    /// kept for the line and the ``commandRevision`` they were worked out
    /// for.
    @ObservationIgnored var lineTrackMemo: [LineID: (revision: Int, track: LineTrack)] = [:]
    /// The platform track menu's choices with their costs (each a dry run
    /// on a copy of the world), kept for the platform and the
    /// ``commandRevision`` they were worked out for.
    @ObservationIgnored var platformTrackMenuMemo: [TrackPlatform: (revision: Int, choices: [MenuChoice<PlatformTrackPlacement>])] = [:]
    /// Decision 691: the platform lengthening menu's choices (each a dry
    /// run on the track), kept for the platform, the ``commandRevision``
    /// and the language they were worked out for.
    @ObservationIgnored var platformExtensionMenuMemo:
        [TrackPlatform: (revision: Int, language: DisplayLanguage, choices: [MenuChoice<PlatformExtension>])] = [:]
    /// Decision 488: the building tool's preview (``buildingPreview``) and
    /// what it was worked out for.
    @ObservationIgnored var buildingPreviewMemo: (key: BuildingPreviewKey, preview: BuildingPreview)?
    /// How many times ``buildingPreview`` was worked out (for the tests).
    @ObservationIgnored var buildingPreviewWorkedOut = 0
    /// What traffic control shows (``trafficOverlay``,
    /// ``routeWaitText(of:)``), kept for the ``worldRevision`` it was read
    /// for; the game loop reads it off the main actor with each tick.
    @ObservationIgnored var trafficMemo: (revision: Int, reading: TrafficReading)?
    /// How many times ``trafficOverlay`` was read on the main actor, for
    /// tests.
    @ObservationIgnored var trafficReadOnTheMainActor = 0
    /// Decision 497 (P2-3): the reading of traffic control worked out off
    /// the main actor after a command, and for which ``worldRevision``.
    @ObservationIgnored var trafficReadTask: (revision: Int, task: Task<Void, Never>)?
    /// How many readings of traffic control were started off the main
    /// actor (``readTrafficOffTheMainActor(after:)``), for tests.
    @ObservationIgnored var trafficReadsStarted = 0
    /// Mac playtest C1 (2026-11-08): the ``worldRevision`` of a world the
    /// game loop put in from a tick with more ticks of the same step to
    /// come. Only a step's last tick reads traffic control
    /// (``LoopTick/readsTraffic``), so the map keeps the last reading until
    /// that tick brings the next, instead of reading off the main actor a
    /// world the next tick replaces a moment later: at 10x on the bought
    /// Wenhu Line those readings, all thrown away, took as much CPU as the
    /// ticks themselves.
    @ObservationIgnored var trafficComesWithStepAt: Int?
    /// Counts the readings of traffic control worked out off the main
    /// actor after a command once each is in: the map takes
    /// ``trafficOverlay`` again when it changes.
    public internal(set) var trafficReadingsTaken = 0
    /// Decision 497 (P2-3) & Decision 1254: the map's bubbles worked out off
    /// the main actor after init, a command, or a period rollover, keyed by
    /// ``commandRevision`` and ``situationAlertsPeriod``.
    @ObservationIgnored var situationAlertsTask: (revision: Int, period: Int64, task: Task<Void, Never>)?
    /// Decision 1254: ``worldRevision`` whose initial ``trafficMemo`` is
    /// already being populated by the in-flight ``situationAlertsTask``.
    @ObservationIgnored var initialTrafficCoveredRevision: Int?
    /// Decision 379: the trains' glide the map last showed
    /// (``trainMotion(after:at:)``), which the game loop's tick glides on
    /// from off the main actor; `nil` while no map shows them.
    @ObservationIgnored var shownGlide: TrainMotion?
    /// Decision 379: the glide the tick worked out for the world of
    /// `revision`, from a glide of the trains seen in the world of
    /// revision `from` (its ``TrainMotion/source``).
    @ObservationIgnored var glideMemo: (revision: Int, from: Int, motion: TrainMotion)?
    /// CABVIEW-2 (decision 379 續三): the ``worldRevision`` of a world the
    /// game loop put in with more ticks of the same step still to come
    /// (``LoopTick/stepGoesOn``); see ``glidesOnThroughTheStep``.
    /// Observed (decision 379 續四): the maps take a glide when it ends,
    /// even when the step's last tick moved no train (``glideKey``).
    var stepGoesOnAtRevision: Int?
    /// Decision 485: the trains' body heights the 3D map puts its cars at
    /// (``map3DTrainHeights()``), kept for the ``worldRevision`` they were
    /// read for: worked out with the tick off the main actor while the 3D
    /// map shows.
    @ObservationIgnored var trainHeightsMemo: (revision: Int, heights: Map3DTrains.Heights)?

    /// The language of the session's messages and suggested names, and of
    /// the text the app derives from the world (Stage L1). Set once: iOS
    /// restarts an app whose language changes.
    public let language: DisplayLanguage

    /// Where the selection is: the point of the player's last tap on the
    /// map, or where the station they picked stands, exactly as it is (Stage
    /// F3d: never rounded to anything coarser). Always in the world's
    /// bounds when set.
    public internal(set) var selectedPoint: PlanPoint?

    /// The station the player last picked (Stage F1): an ID only, never a
    /// copy of the station. Read the selected station through
    /// ``selectedStation``. A station is picked by where it stands
    /// (``tapMap(at:reach:)``) or by name (``selectStation(_:)``).
    public internal(set) var selectedStationID: StationID? {
        didSet { refreshScreenFacts() }
    }

    /// What the action button does.
    public internal(set) var tool: ConstructionTool = .select

    /// What the building tool places where the player taps (decision 92).
    public var buildingKind: PlacedBuildingKind = .house
    /// Which look the building tool puts up (decision 361), kept for each
    /// kind the player has picked one for; the first otherwise.
    public var buildingLooks: [PlacedBuildingKind: Int] = [:]
    /// Whether a tap with the building tool builds, demolishes (decision
    /// 94), sells (decision 130) or zones (decision 98).
    public var buildingMode: BuildingToolMode = .build {
        didSet {
            buildingSite = nil
            zoneDrag = nil
            saleCandidate = nil
            // Decision 522: until the player picks a zone, the zoning
            // mode opens on the use the city wants most now.
            if buildingMode == .zone, oldValue != .zone, !isZoningZoneChosen {
                zoningZone = suggestedZoningZone
                isZoningZoneChosen = false
            }
        }
    }
    /// What the zoning mode zones cells for (decision 98), or `nil` to
    /// clear their zones. Until the player sets it, the zoning mode opens
    /// on ``suggestedZoningZone`` (decision 522).
    public var zoningZone: Zone? = .residential {
        didSet { isZoningZoneChosen = true }
    }
    /// Decision 522: whether the player has set ``zoningZone``; never
    /// saved.
    @ObservationIgnored var isZoningZoneChosen = false
    /// The cells a drag with the zoning mode would zone, while the finger
    /// is down (decision 98).
    public internal(set) var zoneDrag: CellRectangle?
    /// Decision 509: the empty cells the player zoned for a use, until
    /// the city first builds on one of them (``noteZonedCellsBuiltOn()``).
    /// Never saved.
    @ObservationIgnored var zonedCellsAwaitingBuilding: Set<CellPosition> = []
    /// Where the building tool would build, once the player tapped there
    /// (decision 95): the map shows the building there and what it would
    /// cost and pull down, and the action button builds it.
    public internal(set) var buildingSite: PlanPoint?
    /// Decision 1859: whether one finger draws on the 3D map where the tool
    /// draws (``map3DFingerDraws``) rather than moving the map. Each tool
    /// begins with moving it.
    public var map3DDraws = false
    /// The company's building the sell mode would sell, once the player
    /// tapped it (decision 130): the map marks it, the card shows what it
    /// would bring in and the gain or loss, and the action button sells it.
    public internal(set) var saleCandidate: PlacedBuildingID?
    /// Whether a tap on the map chooses a tile of the map to buy (decision
    /// 160): the map marks the tiles for sale and their prices.
    public internal(set) var isChoosingMapTile = false
    /// The tile of the map chosen to buy (decision 160): the map marks it,
    /// and the pill beside it buys it.
    public internal(set) var chosenMapTile: MapTile?
    /// Whether a tap with the building tool builds there at once rather
    /// than showing the building first (decision 103): for putting up one
    /// building after another. Undo takes each back.
    public var buildingBuildsOnTap = false
    /// While a finger drags the shown building (decision 103): where the
    /// site was when the drag began, which a cancelled drag puts back.
    /// Observed: the map's ✕ ✓ pill waits for the finger to let go
    /// (``buildFingerDraws``).
    var buildingDragSiteBefore: PlanPoint?

    /// Name for the next station. Pre-filled with a suggestion the player can
    /// edit; GameCore decides whether it is valid.
    public var stationName: String

    /// The name the session last suggested for ``stationName``. A new
    /// suggestion replaces ``stationName`` only while it is still this one:
    /// a name the player typed is never overwritten.
    @ObservationIgnored var automaticStationName: String

    /// Other names for the next station, under its name on a real-world map
    /// (decision 569; ``stationNameChoices(for:at:in:railways:placeNames:)``).
    public internal(set) var stationNameChoices: [StationNameChoice] = []

    /// The car count the session last suggested for ``platformCars``
    /// (from a real TRA station's grade); replaced, like the name, only
    /// while the player has not changed it.
    @ObservationIgnored var automaticPlatformCars: Int = GameSession.defaultPlatformCars

    /// The car count a platform is built for where no real default applies.
    static let defaultPlatformCars = 4

    /// The train the train tool acts on: an ID only, never a copy of the
    /// train. Read the train itself through ``selectedTrain``.
    public internal(set) var selectedTrainID: TrainID?

    /// The train the last tap on the map picked (see ``tapMap(at:reach:)``),
    /// which the select tool's inspector shows; `nil` once a tap or a
    /// command selects a station or a point instead.
    public internal(set) var tappedTrainID: TrainID? {
        didSet { refreshScreenFacts() }
    }

    /// The company's building the last tap on the map picked with the
    /// select tool (decision 173), which the inspector shows; an ID only.
    public internal(set) var selectedBuildingID: PlacedBuildingID? {
        didSet { refreshScreenFacts() }
    }
    /// The track the last tap with the select tool picked where there was
    /// no station, train or building (decision 184), which the inspector
    /// shows (``GameWorld/trackInspectionText(of:in:)``); an ID only.
    public internal(set) var selectedTrackEdge: TrackEdgeID? {
        didSet {
            if selectedTrackEdge != oldValue { trackUpgrade = nil }
            refreshScreenFacts()
        }
    }
    /// What the track card is about to build on ``selectedTrackEdge``
    /// (decision 247, TrackUpgrade.swift): `nil` until the player picks
    /// "Make double track" or "Add X crossover".
    public internal(set) var trackUpgrade: TrackUpgradeKind?
    /// Which side of the picked track the second track goes, and whether
    /// it runs to the switches at both ends (the default) or covers only
    /// the piece picked.
    public var trackUpgradeSide: PlatformTrackSide = .left
    public var trackUpgradeWholeRun = true
    @ObservationIgnored var trackUpgradeMemo: TrackUpgradeMemo?
    /// How many times the drafted upgrade was worked out (for the tests).
    @ObservationIgnored var trackUpgradeWorkedOut = 0
    /// How many crossovers a double track's preview tried to build (for
    /// the tests, decision 378).
    @ObservationIgnored var crossoverTrials = 0

    /// The train the camera follows: the `Ci/` reference's
    /// `trackedTrainId`, kept apart from the selection
    /// (``selectedTrainID``, the reference's `selectedTrainId`), so picking
    /// another train or a station never moves or ends it. An ID only; read
    /// the train through ``followedTrain``, which is `nil` once the train is
    /// gone or off the track. Started with ``followTrain(_:)`` or
    /// ``toggleFollowTrain()``; ended by the player (``stopFollowingTrain()``,
    /// a drag, pinch or zoom of the map through ``mapDidMove()``, closing the
    /// train with ``clearSelection()``), or when the train leaves the track,
    /// stops existing or its line is removed.
    public internal(set) var followedTrainID: TrainID? {
        didSet {
            if followedTrainID != oldValue {
                updateMap3DSpeedCap()
                // Decision 686: a run driven by hand ends with the follow.
                if manualDriveRun != nil { endManualDrive() }
            }
            refreshFollowBar()
        }
    }

    /// Decision 400 (FOLLOWBUS): the bus the camera follows, in place of a
    /// train (the two never at once). An ID only; read the bus through
    /// ``followedBus``, which is `nil` once the route is gone or the bus
    /// is no longer out. See `FollowBus.swift`.
    public internal(set) var followedBusID: BusID? {
        didSet { refreshBusFollow() }
    }

    /// What the follow bar shows of the bus followed (kept as
    /// ``followBar`` is, changing only when what it shows does).
    public internal(set) var busFollowBar: BusFollowFacts?

    /// Decision 583 (CABLEFOLLOW): the cable car cabin the camera follows,
    /// in place of a train or a bus (never two at once). An ID only; see
    /// `FollowCabin.swift`.
    public internal(set) var followedCabinID: CabinID? {
        didSet {
            if followedCabinID != oldValue { updateMap3DSpeedCapForBus() }
            refreshCabinFollow()
        }
    }

    /// What the follow bar shows of the cabin followed.
    public internal(set) var cabinFollowBar: CabinFollowFacts?

    /// Decision 585 PR-4 (FERRYFOLLOW): the ferry boat the camera follows,
    /// in place of a train, a bus or a cabin (never two at once). An ID
    /// only; see `FollowFerry.swift`.
    public internal(set) var followedFerryBoatID: FerryBoatID? {
        didSet {
            if followedFerryBoatID != oldValue { updateMap3DSpeedCapForBus() }
            refreshFerryFollow()
        }
    }

    /// What the follow bar shows of the boat followed.
    public internal(set) var ferryFollowBar: FerryFollowFacts?
    /// Decision 702 (FOLLOW-AIR): the flight whose aircraft the camera
    /// follows on the 3D map, and what the bar shows of it; view state
    /// only; see `FollowAircraft.swift`.
    public internal(set) var followedAircraftID: Map3DAircraft.FlightID? {
        didSet {
            if followedAircraftID != oldValue { updateMap3DSpeedCapForBus() }
            if followedAircraftID == nil, aircraftFollowBar != nil { aircraftFollowBar = nil }
        }
    }
    public internal(set) var aircraftFollowBar: AircraftFollowFacts?
    /// Decision 771 (AIR-A4): the flight window of a company route's
    /// aircraft followed to its cruise's start; see `AirFlightWindow.swift`.
    public internal(set) var airFlightWindow: AirFlightWindow?

    /// The way the selected train faces when it is placed: along its
    /// platform, the way nearer this compass point. Only used by
    /// ``placeSelectedTrain()``; it never turns a train that is on the track.
    public internal(set) var placementHeading: CompassHeading = .east

    /// The platform the player picked for the selected train in the train
    /// tool (decision 584), used only at its own station; see
    /// ``placementPlatform``.
    var pickedPlacementPlatform: TrackPlatform?

    /// The outcome of the last action, for the status line. Cleared when the
    /// player selects another point or tool.
    public internal(set) var message: StatusMessage? {
        didSet {
            messageSerial &+= 1
            noteMessageInNews()
            // Decision 184: something refused sounds so.
            if message?.kind == .failure { playSound?(.refused) }
            // Decision 2558: a command in a lesson may have left too little
            // for the step on screen.
            if tutorial != nil { giveTutorialAidIfStuck() }
        }
    }

    /// Counts each time ``message`` is set, the same message again
    /// included: a second "Saved the game." is a newer message, which the
    /// banner announces and shows for its own while
    /// (``StatusMessage/autoDismissDelay``, ``dismissMessage(posted:)``).
    public private(set) var messageSerial: UInt64 = 0

    /// The year that closed while the game ran, until the player has seen
    /// its year-end report (Phase 7a, decision 85): which year it is, never
    /// a copy of the statement, which stays the world's. Read it through
    /// ``yearEndStatement``. Not set by loading a game whose years closed
    /// before.
    public internal(set) var yearEndYear: Int64?

    /// The statement of ``yearEndYear``, as the world has it.
    public var yearEndStatement: AnnualStatement? {
        yearEndYear.flatMap { year in world.accounts.years.last { $0.year == year } }
    }

    /// The player has seen the year-end report.
    public func dismissYearEnd() {
        yearEndYear = nil
    }

    // MARK: - The secretary room (decision 175)

    /// The news log (``NewsLog``): what the station master said, what
    /// happened and when. Kept with the save, never in it.
    /// Whether ``restoreNews(_:)`` is putting a save's log in place.
    @ObservationIgnored var isRestoringNews = false
    public internal(set) var news = NewsLog() {
        didSet {
            refreshScreenFacts()
            // Decision 184: a new worry (debt, a deadline, a typhoon, a town
            // short of materials) rings the warning. A refusal has its own
            // sound; a log read from a save rings nothing.
            guard !isRestoringNews, let newest = news.items.first, newest.id != oldValue.items.first?.id,
                  newest.category.isWorry, newest.category != .failure
            else { return }
            playSound?(.warning)
        }
    }

    /// The month that closed while the game ran, until the player has seen
    /// its report (set by the month's closing, like ``yearEndYear``).
    public internal(set) var monthEndReport: MonthlyReport?

    /// The player has seen the monthly report.
    public func dismissMonthEnd() {
        monthEndReport = nil
    }

    /// The last month that closed while the game ran, kept after its
    /// report is closed (or only went to the news), so Data can open it
    /// again (UI audit 2026-10-30).
    public internal(set) var lastMonthReport: MonthlyReport?

    /// Whether the game pauses for typhoons, goals met, debt and a
    /// challenge's last week (the settings; kept on the device, so the app
    /// sets it).
    public var pausesForImportantEvents = true

    /// What happens when a month closes (the settings).
    public var monthlyReportMode: MonthlyReportMode = .openAndPause

    /// Decision 1079 (LOCAL-CURRENCY): the currency currently displayed for
    /// this session's map, observed by SwiftUI views so switching between
    /// automatic map currency and always NT$ in Settings updates the HUD and
    /// panels immediately.
    public private(set) var displayCurrency: DisplayCurrency = .twd

    /// The local currency of this session's map (regardless of user override).
    public var mapCurrency: DisplayCurrency {
        DisplayCurrency.forMap(of: storedWorld)
    }

    /// Decision 1964: the region of this session's map, for the driving
    /// lever's direction. Read without observing the world: a map never
    /// moves to another region.
    public var mapRegion: Map3DStreetRegion {
        Map3DStreetRegion(world: storedWorld)
    }

    /// Applies `mode` to both this session and the active display currency
    /// state so every formatted money string updates immediately.
    public func applyCurrencyDisplayMode(_ mode: CurrencyDisplayMode, persist: Bool = false) {
        if persist { mode.save() }
        DisplayCurrency.setActive(mapCurrency: mapCurrency, mode: mode)
        displayCurrency = DisplayCurrency.active
    }

    /// What the log last saw of the world, to tell what is new.
    @ObservationIgnored var newsWatch: NewsWatch
    /// Set while the session writes a message of its own into the log in
    /// words of its own.
    @ObservationIgnored var isMessageKeptOutOfNews = false

    /// Whether the scenario ended while the game ran (decision 86), until
    /// the player has seen how: its goals panel opens. Not set by loading a
    /// game whose scenario ended before.
    public internal(set) var scenarioJustEnded = false

    /// The player has seen how the scenario ended.
    public func dismissScenarioEnd() {
        scenarioJustEnded = false
    }

    /// Whether the game's optional career goal has been reached and its
    /// one-time celebration and credits moment has not been dismissed yet
    /// (decision 1072).
    public var careerGoalCelebrationPending: Bool {
        world.careerGoal?.isAchieved == true && world.careerGoal?.creditsShown == false
    }

    /// Progress of the game's optional career goal, or `nil` when none was
    /// chosen (decision 1072).
    public var careerGoalProgress: CareerGoalProgress? {
        let remaining = (world.geoAnchor != nil && railways != nil) ? buyableRealLines.count : nil
        return CareerGoalProgress(world: world, remainingAcquirableRealLines: remaining, in: language)
    }

    /// Celebration summary for an achieved career goal, or `nil` until it is
    /// reached (decision 1072).
    public var careerGoalCelebration: CareerGoalCelebration? {
        let remaining = (world.geoAnchor != nil && railways != nil) ? buyableRealLines.count : nil
        return CareerGoalCelebration(world: world, remainingAcquirableRealLines: remaining, in: language)
    }

    /// Marks the career goal's one-time celebration and credits as shown so it
    /// will not pop up again (decision 1072).
    public func dismissCareerGoalCelebration() {
        guard world.careerGoal?.isAchieved == true, world.careerGoal?.creditsShown == false else { return }
        world.markCareerGoalCreditsShown()
    }

    /// Checks ``CareerGoal/acquireAllRealLines`` against the map's remaining
    /// buyable real lines (decision 1072).
    public func checkAcquireAllRealLinesCareerGoal() {
        guard world.careerGoal?.goal == .acquireAllRealLines,
              world.careerGoal?.achievedDay == nil,
              world.geoAnchor != nil,
              railways != nil else { return }
        let remaining = buyableRealLines.count
        world.judgeCareerGoal(remainingAcquirableRealLines: remaining)
        if world.careerGoal?.achievedDay != nil {
            playSound?(.goalMet)
        }
    }

    /// The line the line panel shows: an ID only, never a copy of the line.
    /// Read the line itself through ``selectedLine``.
    public internal(set) var selectedLineID: LineID?

    /// Decision 481: the line whose own page the lines panel shows over its
    /// list, or `nil` for the list. Only UI state, never saved; read the
    /// line through ``openedLine``.
    public internal(set) var openedLineID: LineID?

    /// The real line just bought (decision 315), for the card that says
    /// so; the card clears it when closed.
    public var lastLineAcquired: RealLineAcquired? {
        didSet { endPauseForClosedRealLineCard() }
    }
    /// Decision 566: the new-train cards waiting, the first one shown
    /// (``noteTrainArrivals()``).
    public internal(set) var trainArrivals: [NewTrainArrival] = []
    /// Decision 566: the models the fleet had after the last command.
    @ObservationIgnored var fleetModels: Set<String> = []
    /// Decision 566: the models whose card this session has shown, so one
    /// sold and bought again, or undone and done again, has none.
    @ObservationIgnored var trainArrivalsShown: Set<String> = []
    /// Decision 1044: the opening ceremony showing, the banner over the
    /// map (``noteLineOpenings()``); `nil` for none. Never saved.
    public internal(set) var lineOpening: LineOpening?
    /// Decision 1890: whether this session has held an opening ceremony.
    @ObservationIgnored var hasHeldCeremony = false
    /// Decision 1044: the lines bought in this session whose first train
    /// has not run yet, in the order bought. Never saved.
    @ObservationIgnored var awaitingOpenings: [LineID] = []

    /// The real line offered on the purchase card (decision 315), while
    /// the card is open. Decision 862: with the lines sold with it.
    public var shownRealLineOffer: RealLineBundleOffer? {
        didSet { endPauseForClosedRealLineCard() }
    }

    /// The real line whose purchase card is being prepared (decision 497,
    /// ``offerRealLine(_:)``): the card is open and says so until its offer
    /// is laid out. Decision 862: with the lines sold with it.
    public internal(set) var preparingRealLine: RealLineBundle? {
        didSet { endPauseForClosedRealLineCard() }
    }
    /// Lays out the offer of ``preparingRealLine`` off the main actor.
    @ObservationIgnored var realLineOfferTask: Task<Void, Never>?
    /// Decision 2171: how often the worlds built for offers were let go of
    /// (``memoryRunsShort(on:)``), so that an offer being laid out then is
    /// shown without its own.
    @ObservationIgnored var trialReleases = 0
    /// Decision 649: why each real line for sale cannot be bought from the
    /// land owned (by its id), worked out off the main actor
    /// (``refreshRealLineAvailability()``); a line not here is buyable or
    /// not yet checked.
    public internal(set) var realLineOutOfReach: Set<String> = []
    @ObservationIgnored var realLineAvailabilityTask: Task<Void, Never>?
    @ObservationIgnored var realLineAvailabilityKey: [Int]?
    /// Review L14-5: whether the lines panel shows the list
    /// (``showRealLineList(_:)``), and the land owned it was last checked
    /// on.
    @ObservationIgnored var realLineListShown = false
    @ObservationIgnored var realLineCheckedLand: [MapTile]?
    /// Decision 468, later: the offer of the line for sale a trace runs
    /// along, laid out off the main actor, and on which world
    /// (``tracedSaleHint``).
    var tracedSaleQuote: TracedSaleQuote?
    /// Lays out ``tracedSaleQuote`` off the main actor.
    @ObservationIgnored var tracedSaleQuoteTask: (line: RealBranchLine, task: Task<Void, Never>)?
    /// The real way of each line for sale (``saleLineWays``), as last
    /// worked out, and from what.
    @ObservationIgnored var saleLineWaysMemo: (key: BuyableRealLinesKey, ways: [SaleLineWay])?

    /// The real station offered on its purchase card (decision 400 A.8),
    /// while the card is open.
    public var shownRealStationOffer: RealStationOffer?

    /// The stations picked, in order, for the next line. Only a draft:
    /// GameCore checks them when ``createLineFromDraft()`` creates the line.
    public internal(set) var lineDraft: [StationID] = []

    /// Decision 303: the new line's confirmation card while it is up, the
    /// settings it opens the drafted line with (``confirmLineDraft()``).
    public internal(set) var lineConfirmation: LineConfirmation?

    /// The stations along the track through ``lineDraft``
    /// (`GameWorld.stationsAlongTrack(through:)`, decision 100), kept up to
    /// date as the draft and the track change; `nil` for fewer than two
    /// picked stations or when no track joins two picked in a row.
    public internal(set) var lineDraftRoute: [StationID]?

    /// Why no track joins the stations of ``lineDraft`` (decision 284),
    /// kept with ``lineDraftRoute``: `nil` while a route is found or for
    /// fewer than two picked stations.
    public internal(set) var lineDraftGap: LineDraftGap?

    /// Which stations along ``lineDraftRoute`` the new line calls at.
    public var lineDraftStopping: LineDraftStopping = .everyStation

    /// The stations along the route the player left out with
    /// ``LineDraftStopping/custom``.
    public internal(set) var lineDraftSkipped: Set<StationID> = []

    /// Whether a tap on a station on the map adds it to ``lineDraft``
    /// (decision 100), so the player picks a new line's ends on the map
    /// without a button for each.
    public internal(set) var isPickingLineStops = false

    /// Decision 1024: the stations the track tools built last, oldest
    /// first (``noteStationBuiltWithTrackTools(_:)``).
    var stationsBuiltWithTrackTools: [StationID] = []

    /// Decision 1024: the two ends of the longest stretch of track joining
    /// stations just built, worked out when a station or track is built;
    /// the build card offers a line between them (``lineFromBuiltTrack``).
    var builtTrackLine: LineFromBuiltTrack?

    /// The station demand copied to paste onto other stations (Stage C2;
    /// see ``copySelectedStationDemand()``). Only a clipboard: GameCore
    /// checks it when it is pasted.
    public internal(set) var demandClipboard: StationDemand?

    // The network tool (Stage C1): drafts only, read through GameCore when
    // used (see NetworkSession.swift).

    /// The bus route the bus tool draws (decision 400, 10i-5;
    /// BusRouteEditor.swift), and what GameCore would make of it.
    public internal(set) var busDraft = BusRouteDraft()
    public internal(set) var busPreview: BusRoutePreview?
    /// The drawn route's way along the roads, from the station out.
    public internal(set) var busDraftPath: [PlanPoint] = []
    /// Decision 438: what the bus tool draws, routes or roads, and the road
    /// being drawn or the player's road picked to take up (RoadDraft.swift).
    public internal(set) var busMode = BusToolMode.routes
    /// Decision 2356: what the Transit tool put down last, so reopening it
    /// returns to cable cars even after the build bar switched through track
    /// (decision 2303). Not saved.
    @ObservationIgnored var lastFeederMode: FeederMode = .buses
    public internal(set) var roadDraft = RoadDraft()
    public internal(set) var roadPreview: RoadPreview?
    public internal(set) var roadRemoval: RoadRemoval?
    /// Where the drag drawing a road began (``dragRoad(from:to:)``).
    /// Observed: the map's ✕ ✓ pill waits for the finger to let go
    /// (``buildFingerDraws``).
    var roadDragStart: PlanPoint?
    /// Where the finger drawing a road was at the last move (decision 821):
    /// the road goes on along the line from there.
    @ObservationIgnored var roadDragFinger: PlanPoint?
    /// Each bus route's way on the map, kept for the stops and station it
    /// was worked out for.
    @ObservationIgnored var busPathMemo: [BusRouteID: BusPathMemo] = [:]
    /// The base map's bus roads for this world's frame (``busRoads``).
    @ObservationIgnored var busRoadsMemo: (frame: RealWorldFrame, roads: BusRoads?)?
    /// Taiwan's real bus stops (decision 424, C2), whose files a real-world
    /// map reads as the bus tool needs them; handed to each session by the
    /// launcher, never saved.
    @ObservationIgnored public var realBuses: RealBusLibrary? {
        didSet { realBusStopsMemo = [:]; busStopNameMemo = [:]; busReadAhead = nil }
    }
    /// What the bus tool reads off the main actor for the station it was
    /// last given (``readBusesAhead(for:)``, decision 424's sequel), and how
    /// many such reads were started.
    @ObservationIgnored var busReadAhead: BusReadAhead?
    @ObservationIgnored var busReadsStarted = 0
    /// The real stops round each station the bus tool has asked about, for
    /// this world's frame.
    @ObservationIgnored var realBusStopsMemo: [PlanPoint: RealBusStops] = [:]
    /// The names the bus stops on the map carry (``busStopName(at:near:)``).
    @ObservationIgnored var busStopNameMemo: [BusStopNameKey: String?] = [:]

    /// What a tap does with the network tool.
    public internal(set) var networkMode: NetworkToolMode = .build
    /// Decision 574: the stops the cable car mode has picked, in order,
    /// and the real spans' metres when they came from a real cable car
    /// (``traceRealCableway()``); nothing is built until
    /// ``buildCableway()``.
    public internal(set) var cablewayDraft: [CablewayStop] = []
    public internal(set) var cablewayDraftLegs: [Int64]?
    /// Decision 586: where the station the real cable car drawn meets
    /// stands (``RealCableway/meetsNear(in:)``); `nil` for one drawn stop
    /// by stop.
    public internal(set) var cablewayDraftMeets: PlanPoint?
    /// Decision 1040: a funicular's kind when the real one drawn is one
    /// (``RealCableway/kind``); `nil` for a gondola lift.
    public internal(set) var cablewayDraftKind: Cableway.Kind?
    /// Whether the next tap puts down an angle station, where the rope
    /// turns and no one boards, rather than a station.
    public var cablewayPlacesAngle = false
    /// ``cablewayPreview``, kept for the stops and the money it was
    /// worked out for: the map reads it many times a frame.
    @ObservationIgnored var cablewayPreviewMemo: (key: CablewayPreviewKey, preview: CablewayPreview)?
    /// Decision 585 (PR-2): the piers the transit tool's ferry mode has
    /// picked, in order, the real crossings' metres when they came from a
    /// real ferry (``traceRealFerry(_:)``), and the boats and headway the
    /// route opens with; nothing is built until ``buildFerryRoute()``.
    public internal(set) var ferryDraft: [CellPosition] = []
    public internal(set) var ferryDraftLegs: [Int64]?
    public internal(set) var ferryDraftBoats = 2
    public internal(set) var ferryDraftMinutesApart: Int64 = 15
    /// ``ferryPreview``, kept for the piers and the money it was worked
    /// out for.
    @ObservationIgnored var ferryPreviewMemo: (key: FerryPreviewKey, preview: FerryPreview)?
    /// Decision 585 續 (FERRYPIER): ``ferryShore``, kept for the terrain
    /// and bounds it was worked out for.
    @ObservationIgnored var ferryShoreMemo: (terrain: Terrain, bounds: WorldBounds, blocks: [LandBlock]?, readsLand: Bool, shore: [FerryMapOverlay.ShoreRun], cells: Set<CellPosition>)?
    /// The ends picked for the next stretch of track: an existing node, or
    /// a point for a new one. Nothing is built until
    /// ``buildNetworkTrack()``.
    public internal(set) var networkStart: NetworkAnchor? {
        didSet { if networkStart != oldValue { networkStartRaise = 0 } }
    }
    public internal(set) var networkEnd: NetworkAnchor? {
        didSet { if networkEnd != oldValue { networkEndRaise = 0 } }
    }
    /// Decision 629: how much higher (or, below 0, lower) than
    /// ``networkHeight`` the player has set the next stretch's start and
    /// end, where each is a new point, in world units; back to 0 when that
    /// end is picked again.
    public internal(set) var networkStartRaise: Int64 = 0
    public internal(set) var networkEndRaise: Int64 = 0
    /// ``networkHeightCard``'s fixes, kept for the draft they were found for.
    @ObservationIgnored var networkHeightFixMemo: (key: NetworkHeightFixKey, fixes: [NetworkHeightFix])?
    /// ``networkStructureComparison``, kept for the draft it was worked out for (decision 1078).
    @ObservationIgnored var networkStructureComparisonMemo: (key: NetworkStructureComparisonKey, comparison: TrackStructureComparison, affordable: [Bool])?
    /// While a finger draws track (decision 102): the end picked before the
    /// drag began, which a cancelled drag puts back.
    @ObservationIgnored var networkDragEndBefore: NetworkAnchor??
    /// Whether the drag under way picked a new start (it began on other
    /// track): cancelled, it keeps that start but not the old end.
    @ObservationIgnored var networkDragMovedStart = false
    /// Where the finger drawing track is, for the magnifier (decision 204);
    /// `nil` when no drag draws track.
    public internal(set) var networkDragFinger: PlanPoint?
    /// What the stretch the finger draws lines up with, and its dashed
    /// guides (decision 826); `nil` when it lines up with nothing or no
    /// drag draws track.
    public internal(set) var networkDragGuide: TrackDrawGuide?
    /// What carries the next stretch of track: what the ground asks for
    /// (decision 124) unless the player forces a structure.
    public var networkStructure: TrackStructure = .automatic
    /// Decision 955: the track system the next stretch is built as:
    /// ordinary track, or a monorail's or maglev's guideway
    /// (``chooseNetworkSystem(_:)``).
    public internal(set) var networkSystem: TrackSystem = .conventional
    /// Decision 970: the gauge the next stretch of ordinary track is laid
    /// at; `nil` (the tool's first choice) for that of the ordinary track it
    /// joins, the default gauge where it joins none (``chooseNetworkGauge(_:)``).
    public internal(set) var networkGauge: TrackGauge?
    /// Whether choosing a guideway made the structure elevated, so that
    /// choosing ordinary track again gives the automatic one back.
    @ObservationIgnored var networkStructureRaisedForGuideway = false
    /// How high a new node goes above the ground there (decision 124; in a
    /// world without ground, above 0 m), in world units (64 to a metre).
    public var networkHeight: Int64 = 0

    /// How far the demo mode's real lines have got while they are laid
    /// (decision 351, ``layDemoRealLines(in:)``); `nil` otherwise.
    public internal(set) var demoRealLinesProgress: DemoRealLines.Progress? {
        // Decision 1932: a purchase card closed meanwhile.
        didSet { if demoRealLinesProgress == nil { endPauseForClosedRealLineCard() } }
    }

    /// Whether the demo is laying the real lines now: the speed, pause,
    /// the night skip, Undo and Redo wait until it is done (review E's
    /// E2), so what it lays stays one Undo.
    public var isLayingDemoRealLines: Bool {
        demoRealLinesProgress != nil
    }
    /// The lines the demo mode laid itself (decision 351): the one-time
    /// passing-loop card leaves them out, since their track is the game's
    /// trace of the real line, not the player's (decision 643, the owner's
    /// iPad playtest §6.4). Kept in the news log, which the save keeps
    /// (decision 656).
    public internal(set) var linesLaidByTheDemo: Set<LineID> {
        get { news.demoLines }
        set { news.demoLines = newValue }
    }
    /// Whether a trace keeps the real line's tunnels and viaducts at any
    /// ``networkHeight``, as the demo mode's real lines are laid, each on
    /// its own level where they would cross (decision 351).
    var demoKeepsRealStructures = false
    /// Whether the next stretch continues the track at its ends smoothly
    /// (the default), or runs straight.
    public var networkFollowsTrack = true
    /// Whether a tap near the track joins it (the default): a node, or a
    /// turnout on an edge, whatever its height. Off, every tap is a new
    /// point at ``networkHeight``, so a parallel track can be laid 4 m
    /// beside another (``RailwayNetwork/trackSpacing``), closer than a tap
    /// reaches, or a viaduct's end set over a track.
    public var networkSnapsToTrack = true
    /// Whether a stretch between two tracks is built as an X (scissors)
    /// crossover, with the mirrored diagonal crossing it at a diamond in
    /// the middle (see ``networkPicksCrossover``), rather than one.
    public var networkBuildsScissors = false
    /// Whether each stretch gets a second track beside it, 5 m apart
    /// (decision 204, ``DoubleTrack``), on ``networkDoubleSide`` of the
    /// way it is drawn.
    /// With ``networkTracesRealRailway`` too, the traced stretch gets it
    /// (decision 247); until the player sets it, a traced stretch is
    /// single or double as the real line is (its later,
    /// ``tracedDouble(_:)``).
    public var networkBuildsDouble = false {
        didSet { networkDoubleChosen = true }
    }
    /// Whether the player has set ``networkBuildsDouble``: from then on a
    /// traced stretch follows it, not the real line.
    public internal(set) var networkDoubleChosen = false
    /// The "Double" switch as it shows: what the stretch drawn will be
    /// (single or double as the real line is, while that decides it), and
    /// otherwise ``networkBuildsDouble``. Setting it sets that.
    public var networkDoubleShown: Bool {
        get { networkPreview?.tracedDouble ?? networkBuildsDouble }
        set { networkBuildsDouble = newValue }
    }
    public var networkDoubleSide: PlatformTrackSide = .left
    /// Whether the next stretch follows the real railway under a
    /// real-world map (decision 213, ``tracePlan(from:to:)``): ends snap
    /// to the real lines, and the track between follows them.
    public var networkTracesRealRailway = false
    /// The real lines of the map, projected once for each map (decision
    /// 213, ``realRailwayTraces``).
    @ObservationIgnored var realRailwayTracesMemo: (key: RealRailwayTracesKey, traces: RealRailwayTraces)?
    /// The real line ``networkTracedWay`` last found, and between which
    /// points: the map reads it at every redraw.
    @ObservationIgnored var tracedWayMemo: (key: TracedWayKey, way: [WorldCoordinate])?
    /// How many times ``networkTracedWay`` was worked out (for the tests).
    @ObservationIgnored var tracedWaysWorkedOut = 0
    /// The way along the real lines ``tracedRoute(from:to:reach:)`` last
    /// found, and between which points: the map's lit line, the preview
    /// and the track it joins each ask for it in one move of a drag.
    @ObservationIgnored var tracedRouteMemo: (key: TracedRouteKey, route: (points: [WorldVector], hops: [Int])?)?
    /// How many times ``tracedRoute(from:to:reach:)`` was worked out (for
    /// the tests).
    @ObservationIgnored var tracedRoutesWorkedOut = 0
    /// Which side of the picked track a passing loop goes (decision 204).
    public var networkLoopSide: PlatformTrackSide = .left
    /// The depot tool's sidings (decision 214, ``DepotYard``): how many,
    /// which side of the track's end they fan out to (decision 619: none,
    /// the default, fans them out about it, as real yards stand), what kind
    /// of yard, and the end picked.
    public var networkDepotSidings = DepotYard.defaultSidings
    public var networkDepotSide: PlatformTrackSide?
    public var networkDepotTemplate: DepotYardTemplate = .lightRail
    public internal(set) var networkDepotEnd: TrackNodeID?
    /// Whether a stretch that climbs or falls eases into and out of its
    /// grade with vertical curves at both ends (the default, decision 164),
    /// where it fits under the steepest grade.
    public var networkEasesGrade = true
    /// The place on an edge the platform and remove modes picked.
    public internal(set) var networkEdgePoint: NetworkEdgePoint?
    /// How many cars the next platform is long enough for.
    public var platformCars = GameSession.defaultPlatformCars
    /// How the next station's platforms and tracks are laid out (decision
    /// 507): the player's pick, which ``networkStationLayout`` follows
    /// where it fits the track picked.
    public var stationLayout: StationLayout = .singleSide {
        didSet {
            if stationLayout == .doubleSide {
                stationTwoTrackStyle = .side
            } else if stationLayout == .doubleIsland {
                stationTwoTrackStyle = .island
            }
        }
    }
    /// Preferred 2-track double-track style (island or side) for the 1 / 2 / 4
    /// station template picker (decision 1206).
    public var stationTwoTrackStyle: StationTemplate.TwoTrackStyle = .island
    /// Which ends of a 2- or 4-track double-track station template receive
    /// automatic crossovers (decision 1206). Both ends are enabled by default.
    public var stationTemplateCrossovers: StationTemplateCrossovers = .both {
        didSet {
            guard stationTemplateCrossovers != oldValue else { return }
            stationCrossoverMemo = nil
            stationLayoutMemo = nil
        }
    }
    /// The station the next platform serves; `nil` builds a new station
    /// named ``stationName`` beside it.
    public var platformStationID: StationID?

    /// Who lives where on real-world maps in Taiwan, which sets the
    /// ridership of a managed company's new stations there (see
    /// PopulationGrid.swift); `nil` gives them the city's. The app's
    /// bundled grid, set by the launcher; never saved.
    @ObservationIgnored public var population: PopulationGrid?

    /// What there is around places on real-world maps in Taiwan, which
    /// sets the kind of a managed company's new stations there (see
    /// PlaceGrid.swift); `nil` makes them all serve homes. The app's
    /// bundled grid, set by the launcher; never saved.
    @ObservationIgnored public var places: PlaceGrid?

    /// Taiwan's water (decision 105), read in with the land of a map whose
    /// land is read as it is needed; `nil` without the app's file.
    @ObservationIgnored public var water: WaterGrid?

    /// Taiwan's ground height (decision 124), which the network tool shows
    /// at the ends it picked on a real-world map; `nil` without the app's
    /// file. It can arrive after a game opened: a track preview worked out
    /// without it is worked out again.
    @ObservationIgnored public var heights: HeightGrid? {
        didSet {
            // Decision 943: a save made on the earlier heights file.
            if let joining = heights.map(world.groundJoining), !joining.isEmpty { try? world.setGround(joining) }
            networkPreviewMemo = nil
            platformLevellingMemo = nil
            stationLayoutMemo = nil
            passingLoopMemo = nil
            depotYardMemo = nil
            lineOpeningMemo = nil
            lineDraftSummaryMemo = nil
            lineConfirmationMemo = nil
        }
    }

    /// How much of the ground real buildings cover (decision 147), read in
    /// with the land of a map whose land is read as it is needed; `nil`
    /// without the app's file.
    @ObservationIgnored public var coverage: CoverageGrid?

    /// The app's base map (decision 400's sequel), whose roads a real-world
    /// map's land is read in with (``readRoads(in:baseMap:)``); `nil`
    /// without the app's file, and then such a map has no roads but those
    /// it grows.
    @ObservationIgnored public var baseMap: BaseMapTiles? {
        didSet {
            busRoadsMemo = nil
            realBusStopsMemo = [:]
            busStopNameMemo = [:]
            busReadAhead = nil
        }
    }

    /// The freeway and expressway cells of the blocks ``highwayCells()``
    /// has read, and those blocks: never saved, read again after a load.
    @ObservationIgnored var highways: (blocks: Set<LandBlock>, cells: Set<CellPosition>) = ([], [])

    /// SHARED-CORRIDOR-AEL-WIRING (decision 1281): whether a line that
    /// runs on another line's track between stations (Hong Kong's
    /// Airport Express on the Tung Chung Line's) is laid onto that
    /// track when it is bought with that line the company's. On since
    /// decision 1289 (AEL-CORRIDOR-ON). It waited for two things: an
    /// empty run kept to its own line's platforms (decision 1286; before
    /// it a Tung Chung Line train sent empty out of its depot to Hong
    /// Kong stopped at the Airport Express's platform there, and 82 of
    /// the line's runs a day were late, against 1), and the pair removed
    /// and bought again (decision 1289: the line whose track the other
    /// runs on stays while it does, and the track the other leaves is
    /// taken up though it is joined to that line's).
    @ObservationIgnored var sharesCorridors = RealLineLaying.gameSharesCorridors

    /// Decision 1694 (REAL-OSM-DEPOT-TRACKS-ENGINE): whether a depot that
    /// has a site on its real tracks (``RealLineDepotSite/onRealTracks``)
    /// is laid there when its line is bought: its lead where the real
    /// lead leaves the line, its trains on real stabling tracks. Off: a
    /// real depot joins its line at one end only (the Chaozhou depot at
    /// Chaozhou's south end), and a train coming from the other way turns
    /// round at the station to take the lead, which an empty run cannot
    /// do yet. With it on, the Pingtung Line's trains from Fangliao could
    /// not reach the depot and stood at Fangliao until the single line
    /// south of Chaozhou locked up (decision 1694's measurements).
    @ObservationIgnored var depotsOnRealTracks = RealLineLaying.gameDepotsOnRealTracks

    /// Taiwan's real railways (stations and lines) for real-world maps.
    /// Handed to each session by the launcher; never saved. Once they are
    /// there, a station name still as first suggested is suggested again
    /// from them, at the middle of a real-world map. Observed: they can
    /// arrive after the game starts (``GameLauncher/loadRealWorldData(reading:)``),
    /// and the map then draws them.
    public var railways: RealRailways? {
        didSet {
            railwaysRevision &+= 1
            suggestStationNameAtTheMiddle()
            // Decision 298: the transfers come with the railways.
            refreshTransfers()
        }
    }

    /// Counts the changes to ``railways`` (decision 328).
    @ObservationIgnored private(set) var railwaysRevision = 0
    /// ``buyableRealLines`` as last worked out, and from what.
    @ObservationIgnored var buyableRealLinesMemo: (key: BuyableRealLinesKey, sale: RealLineSale)?
    /// Each bought line's latest timetable (decision 1761,
    /// ``latestRealTimetable(of:)``), kept until a command or the real
    /// data changes.
    @ObservationIgnored var timetableRefreshMemo: (key: [Int], lines: [LineID: RealLineTimetableLatest?]) = ([], [:])

    /// Taiwan's place names (decision 159), which a new station on a
    /// real-world map is named after when no real station is right there.
    /// Handed to each session by the launcher with the railways; never
    /// saved. Like them, a station name still as first suggested is
    /// suggested again once they are there. Observed (decision 1238): they
    /// can arrive asynchronously after the 3D map opens, so the current
    /// place badge refreshes as soon as they load.
    public var placeNames: PlaceNames? {
        didSet { suggestStationNameAtTheMiddle() }
    }

    /// What covers Taiwan's ground (decision 811): the 3D map's countryside
    /// and its forests' trees. Handed to each session by the launcher;
    /// never saved, and the rules do not read it.
    @ObservationIgnored public var landCover: LandCoverGrid?

    /// The sights' visitors of a year by the official count, for their
    /// cards in the sights panel (decision 724). Handed to each session by
    /// the launcher with the place names; never saved, and the rules do not
    /// read it. Observed, so an open sights panel shows the line once the
    /// data arrives after the game began.
    public var sightVisitors: SightVisitors? {
        didSet { sightRowsMemo = nil }
    }

    /// The tutorial on screen (Stage C5), or `nil`. Moved through the
    /// tutorial methods (see TutorialSession.swift); never saved.
    public internal(set) var tutorial: Tutorial? {
        didSet {
            noteTutorialStepToResume()
            refreshScreenFacts()
        }
    }
    /// Whether new lines wait for the player to buy their trains, under
    /// simple rules too (decision 264): for tests that staff lines by hand.
    /// Since decision 266 the tutorial (lesson 1's guide) no longer sets it.
    /// Never saved.
    public internal(set) var staffsLinesByHand = false
    /// The tutorial the player skipped, kept to be taken up again at the
    /// same step from the game menu (``resumeTutorial()``; decision 188,
    /// later fix, TestFlight 54.1), or `nil`. Never saved; the launcher
    /// keeps its step between launches.
    public internal(set) var skippedTutorial: Tutorial? {
        didSet { noteTutorialStepToResume() }
    }
    /// Whether the lines panel is on screen, as the app tells it
    /// (``linesPanelDidChange(isShown:)``), for the tutorial's
    /// ``TutorialGoal/openLines``. Only UI state, never saved.
    public internal(set) var isLinesPanelShown = false
    /// Whether the lines panel's Advanced switch is on, as the app tells it
    /// (``linesAdvancedDidChange(isShown:)``), for the tutorial's
    /// ``TutorialGoal/showAdvanced`` (decision 376). Only UI state.
    public internal(set) var isLinesAdvancedShown = false
    /// Whether the station panel is open, as the app tells it
    /// (``stationPanelDidChange(isShown:)``), for the tutorial's
    /// ``TutorialGoal/openStationPanel`` (decision 376). Only UI state.
    public internal(set) var isStationPanelShown = false
    /// Called with the step a tutorial left now would be taken up again
    /// at, the one on screen or skipped (`nil` when there is none, as once
    /// it is finished), whenever it changes: the launcher keeps it, so the
    /// tutorial can be taken up again after the app is closed.
    @ObservationIgnored public var onTutorialStepToResume: (@MainActor (String?) -> Void)?
    @ObservationIgnored var notedTutorialStepToResume: String?
    /// Called when the player finishes the tutorial's last step (decision
    /// 177): the launcher notes it in its preferences. Not on Skip.
    @ObservationIgnored public var onTutorialCompleted: (@MainActor () -> Void)?
    /// Called after a step that passed midnight (decision 181): the
    /// launcher checks the achievements.
    @ObservationIgnored public var onMidnight: (@MainActor () -> Void)?
    /// Called after the player bought an air route (decision 763): the
    /// launcher checks whether it opened a map.
    @ObservationIgnored public var onAirRouteBought: (@MainActor () -> Void)?
    /// Decision 1229: the overseas city whose map pack this game is laid over,
    /// if any (set by the launcher), so buying land or acquiring a real line
    /// can request optional prefecture packs on demand.
    @ObservationIgnored public var overseasCity: OverseasMap?

    /// The world as it was before each of the latest edits, oldest first,
    /// at most ``undoLimit`` of them (ARCHITECTURE decision 82): what
    /// ``undo()`` goes back to. Snapshots only, never played or shown; the
    /// world is ``world``. Pushed by ``performEdit(_:)``, emptied as soon as
    /// game time moves on, and never saved, so a new game, a loaded save
    /// and the start screen (each a new session) start without any.
    var undoHistory: [GameWorld] = []
    /// The worlds ``undo()`` took back, the latest undone last (decision
    /// 184, the simulator's `future` stack): what ``redo()`` goes forward
    /// to. Emptied by any new edit and, like ``undoHistory``, as soon as
    /// game time moves on; never saved.
    var redoHistory: [GameWorld] = []

    /// Counts the edits, undos and redos that changed the world (decision
    /// 184, later): with the game hour, when the station master's advice
    /// is worked out again (``stationMasterRefreshKey``). Never saved.
    public internal(set) var editSerial = 0

    /// When the station master's advice can have changed (decision 184,
    /// later, after #420's review): an edit, or a new hour of game time,
    /// as the secretary's log asks it once an hour (decision 175). The
    /// advice can read the whole land (``UnservedCluster``), so the corner
    /// works it out only when this changes, not at every tick.
    public struct AdviceRefreshKey: Hashable, Sendable {
        /// The session: another game is other advice.
        let session: ObjectIdentifier
        let edit: Int
        let hour: Int64
    }

    public var stationMasterRefreshKey: AdviceRefreshKey {
        // Decision 377: the hour as ``refreshMapMarks()`` keeps it, not the
        // world's clock, which every tick changes.
        AdviceRefreshKey(session: ObjectIdentifier(self), edit: editSerial, hour: adviceHour)
    }

    /// Whether a control is being dragged (``beginEditGesture()``), so its
    /// edits make one snapshot between them.
    @ObservationIgnored var isEditGestureOpen = false
    /// Whether the open gesture has already kept its snapshot.
    @ObservationIgnored var editGestureHasSnapshot = false
    /// Whether ``beginEditGesture()`` is open (decision 573's
    /// ``asOneEdit(_:)`` joins it rather than closing it).
    var isEditGestureInProgress: Bool { isEditGestureOpen }

    /// Plays the sounds the session's changes call for (``SoundCue``): a
    /// train in service arriving at a station, track built, another tool.
    /// The app's player, set by the launcher; `nil` plays nothing. Never
    /// saved.
    @ObservationIgnored public var playSound: (@MainActor (SoundCue) -> Void)?
    /// Decision 883 (later): plays a sound the player asked to hear (a station's
    /// bell or melody tried from its panel, the workshop's play button):
    /// the app's player plays it with the sounds switched off and however
    /// lately the same one played. `nil` hands it to ``playSound``.
    @ObservationIgnored public var previewSound: (@MainActor (SoundCue) -> Void)?
    /// Decision 219, stage 2: the factor on the music while the followed
    /// train runs into an interchange (``MusicDuck``), and while a quiet
    /// night is skipped (decision 372), told to the app when it changes;
    /// `nil` tells no one.
    @ObservationIgnored public var duckMusic: (@MainActor (Double) -> Void)?
    /// The factor last told to ``duckMusic``.
    @ObservationIgnored var musicDuck = 1.0
    /// Decision 1088 (REF-MUSIC-MOOD-POOLS): tells the app the target ambient
    /// music mood pool and monotonic timestamp when the camera focus or
    /// in-game period changes; `nil` tells no one.
    @ObservationIgnored public var musicMoodTarget: (@MainActor (MusicMoodPool, Double) -> Void)?
    @ObservationIgnored var lastMusicMoodTarget: MusicMoodPool?
    @ObservationIgnored var musicMoodFocusX: Double?
    @ObservationIgnored var musicMoodFocusY: Double?
    @ObservationIgnored var musicMoodPlace: CurrentPlaceName?
    /// Decision 343: the sound of the followed train running
    /// (``RunningSound``), told to the app when it changes; `nil` for
    /// silence. `nil` tells no one.
    @ObservationIgnored public var runningSound: (@MainActor (RunningSound?) -> Void)?
    /// Decision 686: the run the player drives by hand on the 3D map
    /// (``ManualDrive``), stepped each frame the map draws; never part of
    /// the world. `nil` when none.
    @ObservationIgnored var manualDriveRun: ManualDriveRun?
    /// Decision 686: what the driving panel shows of it, changed only when
    /// one of its figures does; `nil` when the player is not driving.
    public internal(set) var manualDriveReading: ManualDrive.Reading?
    /// Decision 686: whether the player waits to drive, drives or has
    /// finished, for what only changes then (the reading's figures change
    /// as the train moves); `nil` when not driving.
    public internal(set) var manualDrivePhase: ManualDrive.Reading.Phase?
    /// Decision 690: the line, the way and the stop of the run driven by
    /// hand, for the driving card; `nil` when not driving.
    public internal(set) var manualDriveHeading: ManualDrive.Heading?
    /// Decision 693: what the world made of the run driven by hand that
    /// just ended, for the result card; `nil` until it is settled, and
    /// when the world refused it.
    public internal(set) var manualDriveSettlement: DrivenRunSettlement?
    /// Decision 2503: the driver's sides the doors open on at the stop the
    /// run driven by hand nears or stands at
    /// (``readManualDriveDoorSides(in:motion:heights:models:streamedPlatforms:)``);
    /// empty when none is near or no platform is laid there.
    public internal(set) var manualDriveDoorSides: Map3DTrainDoors.Sides = []
    /// Where ``manualDriveDoorSides`` were last read.
    @ObservationIgnored var manualDriveDoorPlace: ManualDriveDoorSides.Place?
    /// Decision 1915: the trip challenge being chosen, driven or read;
    /// `nil` when none. Its figures on the way are apart, as they change
    /// with the train.
    public internal(set) var manualDriveChallenge: ManualDriveChallengeUIState?
    public internal(set) var manualDriveChallengeHUD: ManualDriveChallengeHUD?
    /// The sound last told to ``runningSound``.
    @ObservationIgnored var lastRunningSound: RunningSound?
    /// Decision 346: the sound of the weather the map shows
    /// (``WeatherSound``), told to the app when it changes and at once
    /// when set; `nil` for a clear sky. `nil` tells no one.
    @ObservationIgnored public var weatherSound: (@MainActor (WeatherSound?) -> Void)? {
        didSet {
            weatherKey = nil
            lastWeatherSound = nil
            updateWeatherSound()
        }
    }
    /// The sound last told to ``weatherSound``.
    @ObservationIgnored var lastWeatherSound: WeatherSound?
    /// What the weather was last worked out from: the day and the world's
    /// weather, all it changes with.
    @ObservationIgnored var weatherKey: WeatherKey?
    /// Decision 1180: background crowd murmur at station platforms, told when
    /// it changes and silenced (`nil`) away from stations or when paused/fast.
    @ObservationIgnored public var platformAmbienceSound: (@MainActor (PlatformAmbienceSound?) -> Void)? {
        didSet {
            lastPlatformAmbienceSound = nil
            updatePlatformAmbienceSound()
        }
    }
    @ObservationIgnored var lastPlatformAmbienceSound: PlatformAmbienceSound?
    /// Decision 1243 (PR-A1): 3D biome ambience beds, river-bridge water layer,
    /// and sparse nature accents.
    @ObservationIgnored public var biomeAmbienceSound: (@MainActor (BiomeAmbienceSound?) -> Void)? {
        didSet {
            lastBiomeAmbienceSound = nil
            updateBiomeAmbienceSound()
        }
    }
    @ObservationIgnored var lastBiomeAmbienceSound: BiomeAmbienceSound?
    /// Decision 1180: `true` while the 3D camera rides in cab/window view,
    /// muffling exterior rain (`WeatherSound/Loop/cabRain`) and station murmur.
    @ObservationIgnored public var isCabView = false {
        didSet {
            guard oldValue != isCabView else { return }
            updateWeatherSound()
            updateFollowSounds()
        }
    }
    /// Decision 1180: spatial station murmur heard from the 3D camera near a
    /// platform, combined with followed-train station ambience.
    @ObservationIgnored public var nearbyStationAmbience: PlatformAmbienceSound? {
        didSet {
            guard oldValue != nearbyStationAmbience else { return }
            updatePlatformAmbienceSound()
        }
    }
    /// Decision 1190 (`TRAIN-SIM-CAB-ANNOUNCER`): native TTS cabin announcements
    /// while following or driving a passenger train at readable speed (`<= 10×`);
    /// `nil` immediately stops any active utterance.
    @ObservationIgnored public var cabAnnouncement: (@MainActor (CabAnnouncement?) -> Void)? {
        didSet {
            cabAnnouncerPlanner.reset()
            cabAnnouncerSilenced = true
            updateCabAnnouncement()
        }
    }
    /// Active 3D train-follow view (`nil` outside 3D train follow).
    @ObservationIgnored public var cabFollowView: Map3DFollow.View? = nil {
        didSet {
            guard oldValue != cabFollowView else { return }
            updateCabAnnouncement()
        }
    }
    /// Whether cabin announcements are enabled by the player's toggle.
    @ObservationIgnored public var cabAnnouncerEnabled: Bool = CabAnnouncerMode.defaultEnabled {
        didSet {
            guard oldValue != cabAnnouncerEnabled else { return }
            updateCabAnnouncement()
        }
    }
    @ObservationIgnored var cabAnnouncerPlanner = CabAnnouncerPlanner()
    @ObservationIgnored var cabAnnouncerSilenced = true
    /// Decision 2584: the welcome of the sightseeing train followed, while it
    /// is on the screen, and the last trip each train showed its own for.
    public internal(set) var tourTrainGreeting: TourTrainGreeting?
    @ObservationIgnored var greetedTrips: [TrainID: TourTrainGreeting.Trip] = [:]

    /// The last thing the player put up, which the map marks (decision
    /// 117, ``notePutUp(at:)``); `nil` before any. Never saved.
    public internal(set) var buildPulse: BuildPulse?
    /// The last money that came in, which the status pill floats up
    /// (decision 117, ``noteIncome(since:)``); `nil` before any. Never
    /// saved.
    public internal(set) var incomePulse: IncomePulse?
    /// Decision 256: the fares the last step took, by station, which the
    /// map floats over them (``FareFloatBoard``); `nil` before any. Never
    /// saved.
    public internal(set) var farePulse: FarePulse?
    /// Decision 276: the trips the last step ended full (decision 310), which
    /// the map stamps at the stations they ended at (``TripStampBoard``);
    /// `nil` before any. Never saved.
    public internal(set) var tripStampPulse: TripStampPulse?
    /// Decision 353: the station stamps the last midnight collected,
    /// which the map lands over their stations; `nil` before any. Never
    /// saved.
    public internal(set) var stationStampPulse: StationStampPulse?
    /// Decision 353: when each station stamp in the passport was
    /// collected, by its key (``StationStampRecords/dates``), for the
    /// station panel. The record is the launcher's file; this is its
    /// copy for the game, never saved.
    public internal(set) var collectedStamps: [String: Date] = [:]
    /// Decision 795: the lines the player put the Christmas livery on, from
    /// the launcher, which keeps them on the device by the game's row
    /// (``LauncherPreferences/christmasLiveries``), never in the save.
    public internal(set) var christmasLiveryChosen: Set<LineID> = []
    /// Decision 795: whether the livery can be chosen now (the event on,
    /// or its fourth week's badge earned:
    /// ``WinterEventRecords/liveryIsAvailable(at:calendar:)``), from the launcher.
    public internal(set) var christmasLiveryAvailable = false
    /// Decision 795: told of the lines chosen each time the player changes
    /// them, for the launcher to keep.
    @ObservationIgnored var christmasLiveryChanged: ((Set<LineID>) -> Void)?
    /// Decision 2173: the opening livery's, as the three above: the lines
    /// chosen (``LauncherPreferences/openingLiveries``), whether it is
    /// unlocked (``OpeningEventRecords/hasLivery``), and who keeps them.
    public internal(set) var openingLiveryChosen: Set<LineID> = []
    public internal(set) var openingLiveryAvailable = false
    @ObservationIgnored var openingLiveryChanged: ((Set<LineID>) -> Void)?
    /// Decision 2173: whether the player's postcards carry the opening's
    /// mark (``OpeningEventRecords/hasPostcardMark``), from the launcher.
    public internal(set) var hasOpeningPostcardMark = false
    /// Decision 2173: looks whether the opening festival's missions are
    /// done, with what the player just did, if anything; the launcher's.
    @ObservationIgnored var openingEventCheck: ((OpeningDeed?) -> Void)?
    /// Decision 2173: the opening's fireworks wait for the 3D map.
    @ObservationIgnored var openingShowWaits = false
    /// Decision 983: the paint the player chose for each line's trains, by
    /// the model's family (``TrainPaintFamily/id``) and the paint's name
    /// (``TrainPaint/id``); a line or a family not here wears its own. From
    /// the launcher, which keeps them on the device by the game's row
    /// (``LauncherPreferences/trainPaints``), never in the save.
    public internal(set) var trainPaintChosen: [LineID: [String: String]] = [:]
    /// Decision 983: told of the paints chosen each time the player
    /// changes them, for the launcher to keep.
    @ObservationIgnored var trainPaintChanged: (([LineID: [String: String]]) -> Void)?
    /// Decision 1834: the appearance the player chose for each line's
    /// trains, from the launcher, which keeps them on the device by the
    /// game's row (``TrainAppearancePreferenceStore``), never in the save.
    /// What is drawn is ``trainAppearanceSetKeys``.
    public internal(set) var trainAppearancePreferences = TrainAppearancePreferenceSnapshot.empty
    /// Decision 1834: which appearances may be used, from the launcher's
    /// purchases; none until it says.
    public internal(set) var trainAppearanceEntitlement = TrainAppearanceEntitlementContext.unselectedFirstLaunch
    /// Decision 1834: the region of the game's map, from the launcher;
    /// `nil` on a blank map and outside the regions.
    public internal(set) var trainAppearanceRegion: IAPRegion?
    /// Decision 1834: one more each time any of the three above changes,
    /// for the 3D map to see between ticks, a paused game's too.
    @ObservationIgnored public internal(set) var trainAppearanceRevision = 0
    /// Decision 1834: told of the appearances chosen each time the player
    /// changes them, for the launcher to keep.
    @ObservationIgnored var trainAppearanceChanged: ((TrainAppearancePreferenceSnapshot) -> Void)?
    /// Decision 1834: ``trainAppearanceSetKeys`` as last worked out.
    @ObservationIgnored var trainAppearanceTable: TrainAppearanceTable?
    /// Decision 1095 (FUSE-LINE-ERA): per-line 3D trackside era style
    /// (modern vs vintage). Presentation-only on this device, never saved in
    /// ``GameCore`` saves.
    public internal(set) var lineEraChosen: [LineID: Map3DLineEra] = [:]
    /// Decision 1095: told of the line eras chosen each time the player
    /// changes them, for device-local persistence.
    @ObservationIgnored var lineEraChanged: (([LineID: Map3DLineEra]) -> Void)?
    /// Decision 712: the cities outside Taiwan the app offers and those
    /// whose flights are open, from the launcher (``GameLauncher/airRoutes``):
    /// what the airports' rows say of them. Empty in a game with no
    /// launcher, whose airports then say nothing of flights to open.
    public var airRoutes = AirRoutes()
    /// Decision 276: the fullest each running trip's train has been, read
    /// after every step for the stamps. Never saved.
    @ObservationIgnored var tripLoads = TripLoads()
    /// Decision 256: the goals the last step met, which the map checks off
    /// with a tune; `nil` before any. Never saved.
    public internal(set) var goalPulse: GoalPulse?
    /// Decision 256: the towns the last midnight grew a step, which the
    /// map rings; `nil` before any. Never saved.
    public internal(set) var townPulse: TownGrowthPulse?
    /// Where the map is asked to look (decision 177): the station master's
    /// tap on advice that points at a place. The map view moves its camera
    /// when it changes. Never saved.
    public internal(set) var cameraRequest: CameraRequest?
    /// The city's request the map points out (decision 246,
    /// ``showRequestOnMap(_:)``); `nil` for none. Never saved.
    public internal(set) var focusedRequestID: Int?

    /// The trains the player is looking at, whose arrivals ring at full
    /// volume (``SoundCue/arrival(watched:)``): the one the camera follows,
    /// the one last tapped on the map, and the selected one while the
    /// train tool is open.
    public var watchedTrainIDs: Set<TrainID> {
        var watched = Set([followedTrainID, tappedTrainID].compactMap { $0 })
        if tool == .train, let selectedTrainID {
            watched.insert(selectedTrainID)
        }
        return watched
    }

    @ObservationIgnored var tickAccumulator = TickAccumulator(
        tickInterval: GameSession.tickInterval,
        maximumElapsed: GameSession.maximumStepDuration
    )
    @ObservationIgnored var gameLoop: Task<Void, Never>?

    /// What ``viewingSpeed`` last read, as it is shown: set only when what
    /// is shown changes, so a tick that changes nothing shown changes
    /// nothing observed.
    var shownViewingSpeed = ViewingSpeed(speed: .paused, permille: nil, trainKilometresPerHour: nil)
    @ObservationIgnored var speedMeter = GameSpeedMeter()
    /// Decision 464: when the status board tells the player the device
    /// cannot keep up with the speed; screen state, not saved.
    @ObservationIgnored var speedLagWatch = SpeedLagWatch()
    /// The hint beside the speed, while there is one.
    public internal(set) var speedLagHint: SpeedLagHint?
    @ObservationIgnored var trainSpeedometer = TrainSpeedometer()
    /// Decision 224: which platforms had a train standing at them over the
    /// last game hour, for the station's operations page.
    @ObservationIgnored public internal(set) var platformUse = PlatformUse()
    /// The real time the game has run, and the ticks put in place in it,
    /// for ``speedMeter``.
    @ObservationIgnored var realTimeRun: Duration = .zero
    @ObservationIgnored var ticksRun: Int64 = 0
    /// Whether ``speedLagHint`` has come on screen.
    @ObservationIgnored var speedLagHintSeen = false

    /// What the session holds the game paused for by itself.
    enum BuildingPause {
        /// A building tool (decision 99), or choosing a tile of the map to
        /// buy (decision 160, later).
        case tool
        /// A real line's purchase card (decision 1932).
        case realLineCard
    }

    /// What the session paused the game itself for, so leaving it (the
    /// building tools, the tiles, the purchase card) resumes the game.
    /// Any speed change by the player, pausing and resuming included,
    /// lets go of it: the speed is then the player's.
    var buildingPause: BuildingPause? {
        didSet { refreshNightSkipOfferOffTheMainActor() }
    }

    /// Whether the session holds the game paused itself (``buildingPause``).
    public var isPausedForBuilding: Bool {
        buildingPause != nil
    }

    @ObservationIgnored var isMap3DOpen = false

    /// The sheets and full-screen covers over the 2D map now, each by the
    /// token ``coverOpened()`` gave it (decision 656).
    @ObservationIgnored var mapCovers: Set<Int> = []
    @ObservationIgnored var nextMapCover = 1

    /// Decision 403 (續二): where the followed train was after the last
    /// step, for its horn that blows by itself; `nil` while it cannot.
    @ObservationIgnored var hornPlace: TrainHorn.Place?

    /// Decision 1243 (PR-A2): 3D followed-train rail events detector.
    @ObservationIgnored var railEventDetector = RailEventDetector()

    /// Decision 853: the calls still closing whose departure melody has
    /// played, so a call plays it once however many steps its doors take
    /// to close (90 ticks at 1×).
    @ObservationIgnored var departuresPlayed: Set<DepartureMelody.Closing> = []

    /// Whether the speed is held to 10× at most now: the 3D map is open and
    /// follows a train (decision 360).
    public internal(set) var isSpeedCappedIn3D = false

    /// The speed the game ran at before following on the 3D map lowered
    /// it, given back when following there ends; `nil` when it was not
    /// lowered.
    @ObservationIgnored var speedBefore3D: GameSpeed?

    /// Whether the idle mode follows a real train on the 3D map (decision
    /// 606): held to 10× at most as a train of the player's is (decision
    /// 360), or a train of the real timetable is gone in a second at
    /// 600× and no shot of it lasts.
    public internal(set) var isFollowingRealTrain = false

    /// The speed the player chose while a loop tick was worked out, put
    /// in place as soon as the tick is (``changeSpeed(_:)``), or `nil`.
    public internal(set) var heldSpeed: GameSpeed?

    /// ``worldRevision`` when the loop tick being worked out began, or
    /// `nil` when none is.
    @ObservationIgnored var loopTickRevision: Int?

    /// ``nightSkip`` as last looked at, after each tick and each command
    /// while paused (decision 305): what the shortcut shows, which a view
    /// reads without following the world every tick.
    public internal(set) var nightSkipOffer: NightSkip?

    /// The skip over a quiet night under way (decision 305), or `nil`.
    public internal(set) var nightSkipRun: NightSkipRun? {
        // Decision 372: the music goes down while the night is skipped.
        didSet { if (oldValue == nil) != (nightSkipRun == nil) { updateMusicDuck() } }
    }

    /// Whether a quiet night is skipped without the shortcut being pressed
    /// (decision 305, the settings; kept on the device, so the app sets
    /// it). Off unless the player turns it on.
    public var skipsQuietNights = false
    /// Decision 1206: device settings for automatically stepping high speed
    /// (60× and faster) down to 10× on severe operational alerts. Kept off by
    /// default in headless sessions; the app syncs its device setting (on by
    /// default) through `ContentView.syncSecretarySettings()`.
    public var highSpeedGuardrailSettings = HighSpeedGuardrail.Settings.off
    /// Decision 1206: non-blocking notice shown after the high-speed guardrail
    /// slowed the game down to 10×; `nil` when dismissed or none active.
    public internal(set) var highSpeedGuardrailNotice: HighSpeedGuardrail.Notice?
    /// Decision 1206: tracks active alerts so each incident triggers at most
    /// one auto-slowdown until it clears and recurs.
    @ObservationIgnored var highSpeedGuardrailWatch = HighSpeedGuardrail.Watch()

    /// The run ahead behind ``nightSkip``.
    @ObservationIgnored var nightSkipMemo: NightSkipMemo?

    /// How many times ``nightSkip`` ran ahead on the main actor: what the
    /// tests count (player feedback 82.1).
    @ObservationIgnored var nightSkipRunAheadOnMain = 0

    /// The run ahead under way off the main actor after a command while
    /// paused (decision 330, later) or after the game loop's tick
    /// (decision 369), or `nil`.
    @ObservationIgnored var nightSkipLookAhead: Task<Void, Never>?
    /// Decision 497 (P2-4): the ``commandRevision`` at which the shortcut
    /// was tapped while the run ahead was still to be found off the main
    /// actor; the skip starts once it is, unless a command came since.
    @ObservationIgnored var skipToMorningRequested: Int?

    /// The first move of the night whose skip ended or was stopped, so the
    /// setting does not start it again.
    @ObservationIgnored var autoSkipDeclined: GameTime?

    /// Whether the session paused the game itself for an event (decision
    /// 175), and the player has not touched the speed since.
    public internal(set) var isPausedForEvent = false

    /// A managed company's stations without ridership get the city's
    /// (``StationDemand/cityDefault``), as stations built since do; saves
    /// from before ARCHITECTURE decision 46 may have such stations.
    public init(
        world: GameWorld,
        language: DisplayLanguage = .english,
        worksOutInitialMapReadsOffTheMainActor: Bool = false
    ) {
        // Decision 695: a free game on a real-world map saved before there
        // were airports gets its map's.
        // Decision 880: and one saved before its map had sights gets them.
        // Decision 1003: and one whose map's country was taken for Taiwan's
        // gets its own holidays and weather.
        let world = CountryLookup.withMapCountry(AttractionCatalog.withSights(AirportCatalog.withAirports(Self.withCityRidership(world))))
        self.storedWorld = world
        self.worksOutInitialMapReadsOffTheMainActor = worksOutInitialMapReadsOffTheMainActor
        self.displayCurrency = CurrencyDisplayMode.saved.resolved(for: DisplayCurrency.forMap(of: world))
        self.commandLog = CommandLog(start: world)
        self.language = language
        let suggested = Self.suggestedStationName(for: world, in: language)
        self.stationName = suggested
        self.automaticStationName = suggested
        self.selectedTrainID = world.trains.first?.id
        self.selectedLineID = world.lines.first?.id
        self.newsWatch = NewsWatch(world: world)
        // Decision 566: the trains it starts with have no card.
        self.fleetModels = NewTrainArrivals.models(in: world)
        // What the first monthly report compares with.
        self.news.baseline = MonthlyBaseline(world: world)
        // Decision 497 (P2-4): the run ahead off the main actor; the offer
        // comes once it is found.
        refreshNightSkipOfferOffTheMainActor()
        refreshScreenFacts()
        refreshMapMarks()
        refreshFollowBar()
    }
}

/// A one-line report of what the last action did.
public struct StatusMessage: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case success
        case failure
    }

    public let kind: Kind
    public let text: String
    /// For a refusal for want of cash, what it would have taken: once the
    /// cash covers it, the refusal is out of date and goes
    /// (``GameSession/refusal(_:doing:)``).
    public let fundsNeeded: Money?
    /// For a refusal by a train standing on no line, that train: the
    /// banner offers to sell it (decision 327).
    public let sellableTrain: TrainID?
    /// For a new depot near several lines with none, those lines: the
    /// banner offers to make it each one's depot (decision 573).
    public let depotOffer: DepotLinkOffer?

    /// Decision 584: a train the message names as being in the way: the
    /// banner offers to go to it.
    public let goToTrain: TrainID?

    /// Decision 2303: a refusal for want of cash whose banner leads to the
    /// finances.
    public let opensFinances: Bool

    public init(
        kind: Kind, text: String, fundsNeeded: Money? = nil, sellableTrain: TrainID? = nil, depotOffer: DepotLinkOffer? = nil,
        goToTrain: TrainID? = nil, opensFinances: Bool = false
    ) {
        self.kind = kind
        self.text = text
        self.fundsNeeded = fundsNeeded
        self.sellableTrain = sellableTrain
        self.depotOffer = depotOffer
        self.goToTrain = goToTrain
        self.opensFinances = opensFinances
    }

    /// How long the banner shows the message before clearing it: a success
    /// goes after 4 s, so it never stays over the row just edited at the
    /// bottom of a panel; a problem, which explains itself, stays longer
    /// the longer it is: 4 s and a tenth of a second a character, from 6 s
    /// up to 10 s (ARCHITECTURE decision 106, after the reference's
    /// `notify()`, `min(9, 3.2 + length × 0.09)` s). The banner keeps a
    /// problem until dismissed while VoiceOver runs.
    public var autoDismissDelay: Duration {
        // Decision 573: an offer stays as long as a problem would, so a
        // finger has time to reach its buttons.
        if depotOffer != nil { return .seconds(10) }
        return switch kind {
        case .success: .seconds(4)
        case .failure: .milliseconds(min(10_000, max(6_000, 4_000 + 100 * text.count)))
        }
    }
}
