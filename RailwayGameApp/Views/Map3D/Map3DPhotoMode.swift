import GameCore
import GamePresentation
import SwiftUI
import UIKit

/// Decision 987 (PHOTO-MODE): the 3D map's photo mode while it is open:
/// view state only (``PhotoTour``, GamePresentation), never the world's.
@MainActor
@Observable
final class Map3DPhotoModeState {
    /// Whether the mode is open: the map's own controls are put away.
    private(set) var isOpen = false
    /// Whether the mode's own buttons show; a tap on the map puts them
    /// away, for a picture of the map alone, and brings them back.
    private(set) var showsControls = true
    /// Which train and station the spots go to next.
    var tour = PhotoTour()
    /// From where the train the mode itself follows is seen
    /// (``PhotoTour/trainViews``); `nil` while it follows none, so a train
    /// the player was already following keeps their own view.
    private(set) var followView: Map3DFollow.View?
    /// What the mode last said (a picture saved, nothing to go to), for a
    /// few seconds.
    private(set) var notice: Notice?
    /// Counts the pictures saved, for the touch that says so.
    private(set) var saved = 0
    /// Decision 1598: the lens and light chosen (decision 1414's presets)
    /// and the camera the mode was entered with, which it gives back as
    /// it ends; `nil` while the mode is closed or has no map view yet.
    private(set) var look: PhotoModeLook?
    private(set) var sun: Map3DSunPath.Day?
    @ObservationIgnored private(set) weak var mapView: Map3DMetalView?
    @ObservationIgnored private var preview: Map3DPhotoPreview?
    /// Decision 1340 (the app's side of decision 1319): the train the
    /// trackside camera waits for by the track; `nil` while it is not set up.
    private(set) var tracksideTrain: TrainID?
    @ObservationIgnored private var spotter: TracksideSpotterCamera?
    /// When the trackside camera last turned, on the display's clock.
    @ObservationIgnored private var spotterTurned: CFTimeInterval?
    /// What the camera goes back to when the trackside camera is put away.
    @ObservationIgnored private var tracksideReturn: TracksideReturn?
    /// Decision 1615: whether the depots' cutaway buildings near the
    /// camera are open (their roofs lifted off), and the card of the spot
    /// inside one last tapped; `nil` for none.
    private(set) var showsCutaway = false
    private(set) var cutawayCard: CutawayCard?
    /// Decision 1615: where the roofs started from at the last switch, and
    /// when (on the display's clock); `nil`: where the switch says, at once.
    @ObservationIgnored private var cutawayFrom: Float = 0
    @ObservationIgnored private var cutawayBegan: CFTimeInterval?
    /// Decision 1615: how long the roofs take to lift off or come back.
    static let cutawaySeconds: CFTimeInterval = 0.45

    /// Decision 1615: a spot's card inside a cutaway building: the
    /// building, how its network runs, and the spot's live numbers.
    struct CutawayCard: Equatable {
        let placement: Map3DCutawayPlacement
        let facilityTitle: String
        let status: Map3DCutawayStatus
        let statusTitle: String
        let hotspot: Map3DCutawayHotspot

        init(_ pick: Map3DCutawayPick, language: DisplayLanguage) {
            placement = pick.placement
            facilityTitle = pick.facility.title(in: language)
            status = pick.snapshot.status
            statusTitle = pick.snapshot.status.title(in: language)
            hotspot = pick.hotspot
        }
    }

    /// Decision 1340: the train the camera followed before it stood by the
    /// track, and the view the photo mode followed it from (`nil`: the
    /// player's own follow, from the view they chose).
    struct TracksideReturn: Equatable {
        let train: TrainID
        let photoView: Map3DFollow.View?
    }

    /// A line the mode says, with the symbol before it.
    struct Notice: Equatable {
        let id: Int
        let symbol: String
        let text: String
        /// Decision 2581: what more there is to read, under it.
        var detail: String?
        /// How long it stays: twice as long with more to read.
        var seconds: Double { detail == nil ? 4 : 8 }
    }

    private var notices = 0

    /// Decision 2322: the postcard the camera is nearest to taking and the
    /// next step to it, `nil` with none about; whether its tip is open; and
    /// how many times one was kept, which changes what comes next.
    private(set) var postcard: RailPassportPhotoEvaluator.Guidance?
    private(set) var showsPostcardTip = false
    private(set) var postcardsTaken = 0

    /// Decision 2333: the composition lines over the map, off at first. A
    /// player's way of looking, not the picture's look: Reset leaves them,
    /// and they are as they were left when the mode opens again, until the
    /// 3D map closes.
    private(set) var grid = PhotoCompositionGrid.off

    func open(language: DisplayLanguage, mapView: Map3DMetalView? = nil) {
        cancelPreview()
        stopTrackside()
        // Map3DView registers its Metal view weakly on creation. Prefer the
        // live camera link when available, falling back to the shared view.
        self.mapView = mapView ?? FrameTimeBenchRunner.shared.view3D
        look = self.mapView.map { PhotoModeLook(entering: Self.entryCamera(of: $0)) }
        isOpen = true
        showsControls = true
        closeCutaway()
        guide(to: nil)
        tour = PhotoTour()
        followView = nil
        say(language.text("Tap the map to hide these buttons, and again to bring them back.", "點一下地圖可以收起這些按鈕，再點一下叫回來。"), symbol: "hand.tap.fill")
    }

    /// Decision 1598: the camera the mode remembers on entry. A followed
    /// train's or the trackside camera's lens and tilt are theirs, not
    /// the map's: the map's own view over the same place is kept instead.
    private static func entryCamera(of view: Map3DMetalView) -> Map3DCamera {
        guard view.following != nil || view.steerCamera != nil else { return view.camera }
        return PhotoSpots.cameraLeaving(view.camera) ?? view.camera
    }

    /// Decision 1598: how the camera goes back as the mode closes, where
    /// no flight takes it back (``Map3DPreviewScreen``'s leaving does).
    enum CameraReturn {
        /// The whole camera the mode was entered with: the 3D map closing.
        case whole
        /// Only its lens, distance and tilt, where it looks now: another
        /// map or game under it, where the old place means nothing.
        case inPlace
    }

    /// Whether the mode itself started the follow it ends as it closes.
    /// `giving` puts the camera back at once (``CameraReturn``); the
    /// frame-by-frame light and lens end with the preview either way.
    @discardableResult
    func close(giving cameraReturn: CameraReturn? = nil) -> Bool {
        cancelPreview()
        stopTrackside()
        if let cameraReturn { giveCameraBack(cameraReturn) }
        if cameraReturn == .whole { grid = .off }
        look = nil
        sun = nil
        mapView = nil
        // Decision 1615: the buildings closed again and their card gone.
        closeCutaway()
        guide(to: nil)
        defer {
            isOpen = false
            followView = nil
            notice = nil
        }
        return followView != nil
    }

    func updateDay(in world: GameWorld) {
        let day = Map3DSunPath.day(at: world.clock.now, place: Map3DSunPlace(world: world))
        sun = day
        look?.keepAvailable(on: day)
        updatePreview(in: world)
    }

    func updatePreview(in world: GameWorld) {
        guard isOpen, let sun, let look, look.isChanged else {
            cancelPreview()
            return
        }
        if preview == nil, let mapView {
            preview = Map3DPhotoPreview(view: mapView)
        }
        let light = look.frame(on: sun)
        preview?.lighting = light.lighting(at: world.clock.now, place: Map3DSunPlace(world: world), on: sun)
        preview?.exposure = light.exposure
        preview?.lens = light.lens
        preview?.renderStyle = light.style
        preview?.inkConfig = light.inkConfig
    }

    /// Stops lending each frame a light and a lens; every frame drawn
    /// after it is the game's own (``PhotoModeLight/Frame``).
    func cancelPreview() {
        preview?.stop()
        preview = nil
    }

    /// Decision 1598: chooses decision 1414's `lens` (`nil`: the camera's
    /// own). A free camera flies to frame what it looks at the same size
    /// (``PhotoLensPreset/camera(framing:ground:)``); a followed train's or
    /// the trackside camera keeps its place and only draws with the lens.
    func choose(_ lens: PhotoLensPreset?, ground: @escaping (_ x: Float, _ z: Float) -> Float, reduceMotion: Bool) {
        guard var look, let mapView, lens != look.lens else { return }
        let before = look
        _ = look.choose(lens, for: mapView.camera, ground: ground)
        self.look = look
        guard mapView.following == nil, mapView.steerCamera == nil else { return }
        mapView.fly(reduceMotion: reduceMotion) { camera in
            var framing = before
            return framing.choose(lens, for: camera, ground: ground)
        }
    }

    /// Decision 1605: switches between standard rendering and the isometric
    /// ink illustration filter (decision 1589). A free camera flies to the
    /// isometric telephoto angle on entry and restores the active lens on
    /// exit; a followed train's or trackside camera keeps its own motion.
    func choose(_ style: Map3DPhotoRenderStyle, ground: @escaping (_ x: Float, _ z: Float) -> Float, reduceMotion: Bool) {
        guard var look, let mapView, style != look.style else { return }
        let before = look
        _ = look.choose(style: style, for: mapView.camera, ground: ground)
        self.look = look
        guard mapView.following == nil, mapView.steerCamera == nil else { return }
        mapView.fly(reduceMotion: reduceMotion) { camera in
            var framing = before
            return framing.choose(style: style, for: camera, ground: ground)
        }
    }

    /// Decision 1605: turns the isometric ink camera clockwise by `delta` 45° steps.
    func rotateIsometric(by delta: Int = 1, ground: @escaping (_ x: Float, _ z: Float) -> Float, reduceMotion: Bool) {
        guard var look, let mapView, look.style == .isometricInk else { return }
        let before = look
        guard look.rotateIsometric(by: delta, for: mapView.camera, ground: ground) != nil else { return }
        self.look = look
        guard mapView.following == nil, mapView.steerCamera == nil else { return }
        mapView.fly(reduceMotion: reduceMotion) { camera in
            var framing = before
            return framing.rotateIsometric(by: delta, for: camera, ground: ground)
        }
    }

    /// Decision 1598: lights the frames with `light`, from the game's time.
    func choose(_ light: PhotoModeLook.Light, at live: GameTime) {
        guard let sun, look?.light != light else { return }
        look?.choose(light, at: live, on: sun)
    }

    /// Decision 2315: draws the frames at `exposure`, whichever light is chosen.
    func choose(_ exposure: PhotoExposureBias) {
        look?.exposure = exposure
    }

    /// Decision 1310's minute of the player's own.
    func setCustomMinute(_ minute: Int) {
        look?.customMinute = minute
    }

    /// Decision 1598: Cancel. The game's light and standard render style again,
    /// and a lens or isometric camera chosen given back with the entry's
    /// distance and tilt where the camera looks now; nothing outside the mode changes.
    func reset(reduceMotion: Bool) {
        // Decision 1615: Cancel closes the cutaway buildings too.
        if showsCutaway { toggleCutaway(reduceMotion: reduceMotion) }
        guard var look else { return }
        let hadCameraChange = look.lens != nil || look.style == .isometricInk
        let before = look
        _ = look.reset(mapView?.camera ?? before.composition.entry)
        self.look = look
        guard hadCameraChange, let mapView, mapView.following == nil, mapView.steerCamera == nil else { return }
        mapView.fly(reduceMotion: reduceMotion) { camera in
            var back = before
            return back.reset(camera)
        }
    }

    /// Decision 1598: puts the camera back at once. A flight still under
    /// way (a lens being framed) is replaced by one that gives the entry's
    /// lens and tilt back from wherever the camera then is, so neither it
    /// nor a camera the map sets when it opens again keeps the mode's. A
    /// followed train's camera is the follow's, which sets its own lens
    /// and tilt every frame and gives the map's own back when it ends.
    private func giveCameraBack(_ cameraReturn: CameraReturn) {
        guard var look, let mapView, mapView.following == nil else { return }
        let before = look
        switch cameraReturn {
        case .whole: mapView.camera = look.leaving(mapView.camera)
        case .inPlace: mapView.camera = look.leavingInPlace(mapView.camera)
        }
        mapView.fly(reduceMotion: true) { camera in
            var still = before
            return still.leavingInPlace(camera)
        }
    }

    /// Decision 1340: stands the camera at `spotter`'s spot by the track,
    /// turning toward its train each frame; `false`, and nothing changed,
    /// where it found no clear spot. Moving it on ahead keeps what the
    /// camera goes back to from the first time.
    @discardableResult
    func startTrackside(_ spotter: TracksideSpotterCamera, returning: TracksideReturn) -> Bool {
        guard isOpen, spotter.spot != nil, let mapView else { return false }
        if tracksideReturn == nil { tracksideReturn = returning }
        self.spotter = spotter
        spotterTurned = nil
        tracksideTrain = spotter.train
        mapView.steerCamera = { [weak self] frame, camera, time in
            self?.turn(frame, from: camera, at: time) ?? camera
        }
        mapView.onSteerCameraCleared = { [weak self] in
            self?.handleSteeringCleared()
        }
        return true
    }

    /// Decision 1348: resets the UI active flag when the Metal view drops
    /// `steerCamera` (for example before an explicit camera flight).
    private func handleSteeringCleared() {
        _ = stopTrackside()
    }

    /// Decision 1348: keeps the photo mode bound to the live Metal view and
    /// clears `tracksideTrain` whenever the 3D view was rebuilt or its
    /// steering closure has already stopped.
    func sync(with currentView: Map3DMetalView?, in world: GameWorld) {
        let state = TracksideCameraSync.State(
            isPhotoModeOpen: isOpen,
            boundViewID: mapView.map(ObjectIdentifier.init),
            tracksideTrain: tracksideTrain
        )
        let outcome = TracksideCameraSync.apply(
            .viewSynced(currentViewID: currentView.map(ObjectIdentifier.init), isViewSteering: currentView?.steerCamera != nil),
            to: state
        )
        if outcome.stopTrackside {
            stopTrackside()
        }
        if mapView !== currentView {
            preview?.stop()
            preview = nil
            mapView = currentView
            // Decision 1598: a mode opened before the map's view was up
            // remembers the first camera it is bound to.
            if isOpen, look == nil, let currentView {
                look = PhotoModeLook(entering: Self.entryCamera(of: currentView))
            }
            if outcome.rebindPreview {
                updatePreview(in: world)
            }
        }
    }

    /// The first frame looks straight at the train; the later ones turn
    /// toward it (decision 1319), at once with Reduce Motion.
    private func turn(_ frame: Map3DTrains.Frame, from camera: Map3DCamera, at time: CFTimeInterval) -> Map3DCamera {
        guard let spotter else { return camera }
        let elapsed = spotterTurned.map { time - $0 }
        spotterTurned = time
        let still = (mapView?.reduceMotion ?? false) || UIAccessibility.isReduceMotionEnabled
        return spotter.camera(in: frame, from: camera, elapsed: elapsed, reduceMotion: still)
    }

    /// Decision 1340: puts the trackside camera away, leaving the camera
    /// where it stands; what it goes back to, `nil` when it was not set up.
    @discardableResult
    func stopTrackside() -> TracksideReturn? {
        guard spotter != nil || tracksideReturn != nil || tracksideTrain != nil else { return nil }
        mapView?.onSteerCameraCleared = nil
        mapView?.steerCamera = nil
        spotter = nil
        spotterTurned = nil
        tracksideTrain = nil
        defer { tracksideReturn = nil }
        return tracksideReturn
    }

    func toggleControls() {
        showsControls.toggle()
    }

    /// Decision 1615: opens the cutaway buildings near the camera, or
    /// closes them and puts their card away: over ``cutawaySeconds`` from
    /// wherever they are, at once with Reduce Motion.
    func toggleCutaway(reduceMotion: Bool, at time: CFTimeInterval = CACurrentMediaTime()) {
        cutawayFrom = cutawayProgress(at: time, reduceMotion: reduceMotion)
        cutawayBegan = reduceMotion ? nil : time
        showsCutaway.toggle()
        if !showsCutaway { cutawayCard = nil }
        // A paused game with a still camera draws few frames a second.
        mapView?.noteCameraInteraction()
    }

    /// Decision 1615: how open the cutaway buildings are at `time` on the
    /// display's clock, 0 closed to 1 open, moving evenly over
    /// ``cutawaySeconds`` (the roof's own ease is
    /// ``Map3DCutawayAssembly/roofTransform(progress:)``'s).
    func cutawayProgress(at time: CFTimeInterval, reduceMotion: Bool) -> Float {
        let target: Float = showsCutaway ? 1 : 0
        guard !reduceMotion, let began = cutawayBegan else { return target }
        let share = Float(min(max((time - began) / Self.cutawaySeconds, 0), 1))
        return cutawayFrom + (target - cutawayFrom) * share
    }

    /// Decision 1615: the card of a spot tapped inside an open building;
    /// the same spot tapped again puts it away.
    func showCutawayCard(_ pick: Map3DCutawayPick, language: DisplayLanguage) {
        let card = CutawayCard(pick, language: language)
        if cutawayCard?.placement == card.placement, cutawayCard?.hotspot.kind == card.hotspot.kind {
            cutawayCard = nil
        } else {
            cutawayCard = card
        }
    }

    func closeCutawayCard() {
        cutawayCard = nil
    }

    /// Decision 1615: the buildings closed at once and no card.
    private func closeCutaway() {
        showsCutaway = false
        cutawayCard = nil
        cutawayFrom = 0
        cutawayBegan = nil
    }

    func showControls() {
        showsControls = true
    }

    /// Decision 2333: none, the thirds, the thirds and a cross, and round again.
    func changeGrid() {
        grid = grid.next
    }

    /// The mode follows a train from `view`, or (`nil`) no longer does.
    func follows(from view: Map3DFollow.View?) {
        followView = view
    }

    func say(_ text: String, detail: String? = nil, symbol: String) {
        notices += 1
        notice = Notice(id: notices, symbol: symbol, text: text, detail: detail)
    }

    func sayNothing(after id: Int) {
        if notice?.id == id { notice = nil }
    }

    func savedPicture(language: DisplayLanguage) {
        saved += 1
        say(language.text("Saved to Photos", "已存到照片"), symbol: "checkmark.circle.fill")
    }

    /// Decision 2322: `camera` as its picture is drawn: the lens chosen is
    /// lent to each frame, and a followed train's camera has its own between.
    func drawn(_ camera: Map3DCamera) -> Map3DCamera {
        var camera = camera
        if let lens = look?.lens { camera.lens = Map3DCamera.fieldOfView(for: lens.lens) }
        return camera
    }

    /// Decision 2322: a tip stays open while its postcard is the one near.
    func guide(to next: RailPassportPhotoEvaluator.Guidance?) {
        if next?.spot != postcard?.spot { showsPostcardTip = false }
        if next != postcard { postcard = next }
    }

    func togglePostcardTip() {
        showsPostcardTip.toggle()
    }

    /// Decision 2322: a picture just taken filled the passport (or could
    /// not be kept in it), and `text` says how.
    func keptPostcard(_ text: String, isKept: Bool) {
        postcardsTaken += 1
        say(text, symbol: isKept ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
    }
}

/// Decision 1310. Map3DView refreshes the live lighting on every tick.
/// Bracket the Metal view's display link so the preview also works while
/// paused, without starting a second render loop or changing its pace.
@MainActor
private final class Map3DPhotoPreview {
    private weak var view: Map3DMetalView?
    var lighting: Map3DLighting?
    var exposure: PhotoExposureBias = .zero
    var lens: PhotoModeLight.Lens?
    var renderStyle: Map3DPhotoRenderStyle = .standard
    var inkConfig: Map3DIsometricInkConfig = .standard
    private let link: UIUpdateLink
    private let onCamera: (@MainActor (Map3DCamera, CFTimeInterval) -> Void)?
    private var frame: PhotoModeLight.Frame?

    init(view: Map3DMetalView) {
        self.view = view
        link = UIUpdateLink(view: view)
        onCamera = view.onCamera
        link.addAction(to: .beforeCADisplayLinkDispatch) { [weak self] _, _ in
            guard let self, let view = self.view else { return }
            frame = PhotoModeLight.Frame()
            if lighting != nil || exposure != .zero {
                frame?.apply(lighting, exposure: exposure, to: &view.lighting)
            }
            if renderStyle != .standard {
                frame?.apply(renderStyle, inkConfig: inkConfig, to: &view.photoRenderStyle, inkConfig: &view.isometricInkConfig)
            }
        }
        // The renderer has just moved the camera (including following a
        // train) and is about to compute both projection matrices.
        view.onCamera = { [weak self, weak view, onCamera] camera, time in
            if let self, let view, let lens = self.lens {
                frame?.apply(lens, to: &view.camera)
            }
            onCamera?(view?.camera ?? camera, time)
        }
        link.addAction(to: .afterCADisplayLinkDispatch) { [weak self] _, _ in
            self?.restore()
        }
        link.isEnabled = true
    }

    private func restore() {
        if let frame, let view {
            frame.restore(camera: &view.camera, lighting: &view.lighting,
                          style: &view.photoRenderStyle, inkConfig: &view.isometricInkConfig)
        }
        frame = nil
    }

    func stop() {
        link.isEnabled = false
        restore()
        view?.onCamera = onCamera
    }
}

/// Decision 987: saves a picture to the Photos app, which asks the player
/// the first time (adding only, never reading their pictures:
/// `NSPhotoLibraryAddUsageDescription`). The system's answer comes back on
/// a thread of its own choosing, so it is taken off the main actor and
/// handed over.
@MainActor
final class Map3DPhotoSaver: NSObject {
    static let shared = Map3DPhotoSaver()

    /// Those waiting for an answer, the oldest first: the system answers
    /// in the order asked.
    private var waiting: [@MainActor (Bool) -> Void] = []

    /// Saves `picture`; `done` hears whether it was saved (not when the
    /// player has not allowed it).
    func save(_ picture: UIImage, done: @escaping @MainActor (Bool) -> Void) {
        waiting.append(done)
        UIImageWriteToSavedPhotosAlbum(picture, self, #selector(Map3DPhotoSaver.image(_:didFinishSavingWithError:contextInfo:)), nil)
    }

    @objc nonisolated private func image(_ image: UIImage, didFinishSavingWithError error: (any Error)?, contextInfo: UnsafeRawPointer?) {
        let saved = error == nil
        Task { @MainActor in self.answer(saved) }
    }

    private func answer(_ saved: Bool) {
        guard !waiting.isEmpty else { return }
        waiting.removeFirst()(saved)
    }
}

extension View {
    /// Decision 987: the view, or with `away` nothing at all: the map's
    /// own controls while the photo mode is open, which a finger, VoiceOver
    /// and a UI test then cannot find (hidden and see-through, as the idle
    /// mode leaves them, a UI test still found them).
    @ViewBuilder
    func putAway(_ away: Bool) -> some View {
        if !away { self }
    }
}

/// Decision 987: the button that opens the photo mode, among the 3D map's
/// own controls; round, as the compass under it.
struct Map3DPhotoModeButton: View {
    let language: DisplayLanguage
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Image(systemName: "camera.viewfinder")
                .font(.headline)
                .frame(width: 44, height: 44)
                .glassBackground(in: Circle(), interactive: true)
        }
        .accessibilityLabel(Text(verbatim: language.text("Photo Mode", "拍照模式")))
        .accessibilityHint(Text(verbatim: language.text("Hides the controls, goes to places worth a picture and saves pictures to Photos.",
                                                        "收起控制項，一鍵到值得拍的地方，照片直接存到「照片」。")))
        .accessibilityIdentifier("map3D.photoMode.open")
    }
}

/// Decision 1651 (`YEO-4`): top-leading 3D map toolbar toggle for optional
/// Architectural Clay / Transit Overview mode (`false` by default).
struct Map3DClayOverviewButton: View {
    let isActive: Bool
    let language: DisplayLanguage
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Image(systemName: isActive ? "cube.fill" : "cube")
                .font(.headline)
                .foregroundStyle(isActive ? Theme.primary : Theme.textPrimary)
                .frame(width: 44, height: 44)
                .glassBackground(in: Circle(), interactive: true)
                .overlay { if isActive { Circle().strokeBorder(Theme.primary, lineWidth: 2) } }
        }
        .accessibilityLabel(Text(verbatim: Map3DClayOverviewConfig.title(in: language)))
        .accessibilityValue(Text(verbatim: isActive ? language.text("On", "開啟") : language.text("Off", "關閉")))
        .accessibilityHint(Text(verbatim: Map3DClayOverviewConfig.hint(in: language)))
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .accessibilityIdentifier("map3D.clayOverview.toggle")
    }
}

/// Decision 987: the photo mode's own controls, over the 3D map at its
/// lower edge: what it last said, the three spots, and under them the
/// close button, the shutter and the pause. A tap on the map puts all of
/// it away (``Map3DPhotoModeState/showsControls``).
struct Map3DPhotoBar: View {
    let state: Map3DPhotoModeState
    let session: GameSession
    /// Whether the scene is up, so there is somewhere to go.
    let isReady: Bool
    let savedSpotCount: Int
    /// Decision 1340: whether a train is followed that the trackside
    /// camera can wait for.
    let canTrackside: Bool
    let go: (PhotoSpot) -> Void
    let openSpots: () -> Void
    let shoot: () -> Void
    let close: () -> Void
    let trackside: (Trackside) -> Void
    /// Decision 1598: a lens chosen (`nil`: the camera's own), framed
    /// over the scene's ground by the screen.
    let chooseLens: (PhotoLensPreset?) -> Void
    /// Decision 1605: switches render style or turns the isometric angle.
    let chooseStyle: (Map3DPhotoRenderStyle) -> Void
    let rotateIsometric: () -> Void
    /// Decision 1615: opens or closes the depots' cutaway buildings.
    let toggleCutaway: () -> Void
    /// Decision 1651 (`YEO-4`): optional Architectural Clay / Transit Overview toggle.
    let showsClayOverview: Bool
    let toggleClayOverview: () -> Void
    /// Decision 2322: the postcard near a camera and the next step to it;
    /// `nil` in a game that fills no railway passport.
    let findPostcard: Map3DPostcardGuide.Finder?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// Decision 1340: what the trackside buttons ask of the screen.
    enum Trackside {
        /// Stand the camera by the track ahead of the train followed.
        case start
        /// Stand it again further on, ahead of the same train.
        case move
        /// Put it away and follow the train again.
        case stop
    }

    /// How wide the spots and the shutter's row are at most.
    static let controlsWidth: CGFloat = 420

    /// Decision 2322: on a phone held sideways an open tip takes the place
    /// of the rows under it: there is no room for both over the shutter.
    private var tipTakesTheRows: Bool { verticalSizeClass == .compact && state.showsPostcardTip && state.postcard != nil }

    var body: some View {
        let language = session.language
        VStack(spacing: 10) {
            Spacer(minLength: 0)
            if state.showsControls {
                if let notice = state.notice {
                    Map3DPhotoNotice(notice: notice)
                        .transition(.pop(reduceMotion: reduceMotion))
                        .task(id: notice.id) {
                            try? await Task.sleep(for: .seconds(notice.seconds))
                            if !Task.isCancelled { state.sayNothing(after: notice.id) }
                        }
                }
                VStack(spacing: 10) {
                    if let findPostcard, isReady {
                        Map3DPostcardGuide(state: state, language: language, find: findPostcard) { spot in
                            chooseLens(spot.recommendedLens)
                            state.choose(spot.recommendedEV)
                        }
                    }
                    if let sun = state.sun, let look = state.look, !tipTakesTheRows {
                        Map3DPhotoSettings(state: state, session: session, look: look, sun: sun, language: language,
                                           chooseLens: chooseLens, chooseStyle: chooseStyle,
                                           rotateIsometric: rotateIsometric, toggleCutaway: toggleCutaway,
                                           showsCutaway: state.showsCutaway, showsClayOverview: showsClayOverview,
                                           toggleClayOverview: toggleClayOverview, reduceMotion: reduceMotion)
                            .disabled(!isReady)
                    }
                    if !tipTakesTheRows {
                        ViewThatFits(in: .horizontal) {
                            spots(language: language, named: true)
                            spots(language: language, named: false)
                            // Decision 1340: with the trackside buttons, the
                            // narrowest phones scroll the symbols.
                            ScrollView(.horizontal, showsIndicators: false) {
                                spots(language: language, named: false)
                            }
                        }
                        .frame(maxWidth: Self.controlsWidth)
                    }
                    HStack(spacing: 0) {
                        Button(action: leave) {
                            Image(systemName: "xmark")
                                .font(.headline)
                                .frame(width: 44, height: 44)
                                .glassBackground(in: Circle(), interactive: true)
                        }
                        .accessibilityLabel(Text(verbatim: language.text("Leave Photo Mode", "離開拍照模式")))
                        .accessibilityIdentifier("map3D.photoMode.close")
                        // Decision 2333: both sides as wide, so the shutter
                        // stays in the middle with two buttons after it.
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Button(action: shoot) {
                            Image(systemName: "camera.fill")
                                .font(.title2)
                                .foregroundStyle(Theme.onPrimary)
                                .frame(width: 64, height: 64)
                                .background(Theme.primary, in: Circle())
                                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: 2))
                        }
                        .buttonStyle(TouchTargetButtonStyle(size: CGSize(width: 64, height: 64)))
                        .disabled(!isReady)
                        .accessibilityLabel(Text(verbatim: language.text("Take Photo", "拍照")))
                        .accessibilityHint(Text(verbatim: language.text("Saves the 3D view, without the buttons, to Photos.", "把現在的 3D 畫面存到「照片」，不含按鈕。")))
                        .accessibilityIdentifier("map3D.photoMode.shutter")
                        HStack(spacing: 8) {
                            Map3DPhotoGridButton(grid: state.grid, language: language, change: state.changeGrid)
                            Map3DPhotoPauseButton(session: session)
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .frame(maxWidth: Self.controlsWidth)
                }
                .transition(.card(from: .bottom, reduceMotion: reduceMotion))
            } else {
                // Nothing drawn: the way back for VoiceOver, where a tap on
                // the map is not a gesture of its own.
                Button {
                    state.showControls()
                } label: {
                    Color.clear.frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text(verbatim: language.text("Show Photo Buttons", "顯示拍照按鈕")))
                .accessibilityIdentifier("map3D.photoMode.show")
            }
        }
        .frame(maxWidth: .infinity)
        // Decision 1941: as the map's other bars; at the accessibility
        // sizes the time slider and the menus hid half of the picture.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(CGFloat(HUDMargins.edge))
        // Decision 2333: under the buttons and there without them, over all
        // of the map's view, whose shape the picture has.
        .background { if state.grid != .off { Map3DPhotoGrid(grid: state.grid).ignoresSafeArea() } }
        .onChange(of: session.map3DWorld.clock.now.date, initial: true) { _, _ in
            state.updateDay(in: session.map3DWorld)
        }
        .onChange(of: state.look) { _, _ in state.updatePreview(in: session.map3DWorld) }
        // Decision 1340: a follow begun elsewhere takes the camera from
        // its spot by the track.
        .onChange(of: session.isFollowingVehicle) { _, following in
            if following { state.stopTrackside() }
        }
        // Decision 1598: another game or map under the mode gives the
        // camera its own lens and tilt back where it stands.
        .onChange(of: ObjectIdentifier(session)) { _, _ in state.close(giving: .inPlace) }
        .onChange(of: CameraSpotStore.mapKey(for: session.map3DWorld)) { _, _ in state.close(giving: .inPlace) }
        .onDisappear {
            state.cancelPreview()
            state.stopTrackside()
        }
        .accessibilityAction(.escape, leave)
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: state.showsControls)
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: state.notice?.id)
        .sensoryFeedback(.success, trigger: state.saved)
    }

    /// The screen flies the camera back as the mode found it (decision
    /// 1598, ``Map3DPhotoModeState/look``); a follow still on owns it.
    private func leave() {
        close()
    }

    /// The spots, each written out: a `ForEach`'s row closure in a
    /// `ViewThatFits` would be measured off the main thread (CRASH101).
    private func spots(language: DisplayLanguage, named: Bool) -> some View {
        HStack(spacing: 8) {
            spotButton(.train, language: language, named: named)
            spotButton(.station, language: language, named: named)
            spotButton(.skyline, language: language, named: named)
            spotButton(.scenic, language: language, named: named)
            bookmarksButton(language: language, named: named)
            tracksideButtons(language: language, named: named)
        }
    }

    /// Decision 1340 (the app's side of decision 1319): the trackside
    /// camera, offered while a train is followed; while it stands by the
    /// track, the same button (selected) puts it away and a second one
    /// stands it again further on, ahead of the train.
    @ViewBuilder
    private func tracksideButtons(language: DisplayLanguage, named: Bool) -> some View {
        let active = state.tracksideTrain != nil
        if active || canTrackside {
            Button {
                trackside(active ? .stop : .start)
            } label: {
                Label {
                    Text(verbatim: language.text("Trackside", "路側追焦"))
                } icon: {
                    Image(systemName: "scope")
                }
                .labelStyle(Map3DPhotoSpotLabelStyle(named: named))
                .font(.headline)
                .lineLimit(1)
                .foregroundStyle(active ? Theme.primary : Theme.textPrimary)
                .padding(.horizontal, named ? 14 : 0)
                .frame(minWidth: 44, minHeight: 44)
                .glassBackground(in: Capsule(), interactive: true)
                .overlay { if active { Capsule().strokeBorder(Theme.primary, lineWidth: 2) } }
            }
            .disabled(!isReady)
            .accessibilityLabel(Text(verbatim: language.text("Trackside Camera", "路側追焦相機")))
            .accessibilityHint(Text(verbatim: active
                ? language.text("Puts the trackside camera away and follows the train again.", "收起路側相機，回到跟著列車的鏡頭。")
                : language.text("Sets the camera up by the track ahead of the train and turns it with the train as it passes.",
                                "把相機架在列車前方的路旁，列車通過時鏡頭一路追著車。")))
            .accessibilityAddTraits(active ? .isSelected : [])
            .accessibilityIdentifier("map3D.photoMode.trackside")
        }
        if active {
            Button {
                trackside(.move)
            } label: {
                Label {
                    Text(verbatim: language.text("Move", "換位"))
                } icon: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
                .labelStyle(Map3DPhotoSpotLabelStyle(named: named))
                .font(.headline)
                .lineLimit(1)
                .padding(.horizontal, named ? 14 : 0)
                .frame(minWidth: 44, minHeight: 44)
                .glassBackground(in: Capsule(), interactive: true)
            }
            .disabled(!isReady)
            .accessibilityLabel(Text(verbatim: language.text("Move the Trackside Camera", "路側相機換位")))
            .accessibilityHint(Text(verbatim: language.text("Sets the camera up again by the track, ahead of where the train is now.",
                                                            "在列車目前位置的前方，重新找一個路旁位置。")))
            .accessibilityIdentifier("map3D.photoMode.tracksideMove")
        }
    }

    /// Decision 1081 (FUSE-CAMERA-SPOTS): opens saved camera spots directly
    /// from Photo Mode.
    private func bookmarksButton(language: DisplayLanguage, named: Bool) -> some View {
        Button(action: openSpots) {
            Label {
                Text(verbatim: language.text("Spots", "鏡位"))
            } icon: {
                Image(systemName: savedSpotCount > 0 ? "bookmark.fill" : "bookmark")
            }
            .labelStyle(Map3DPhotoSpotLabelStyle(named: named))
            .font(.headline)
            .lineLimit(1)
            .padding(.horizontal, named ? 14 : 0)
            .frame(minWidth: 44, minHeight: 44)
            .glassBackground(in: Capsule(), interactive: true)
        }
        .disabled(!isReady)
        .accessibilityLabel(Text(verbatim: language.text("Camera Spots", "景點鏡位")))
        .accessibilityHint(Text(verbatim: language.text("Save and jump back to your favorite viewpoints on this map.",
                                                        "儲存並一鍵跳回這張地圖上收藏的鏡頭視角。")))
        .accessibilityIdentifier("map3D.photoMode.spots")
    }

    private func spotButton(_ spot: PhotoSpot, language: DisplayLanguage, named: Bool) -> some View {
        Button {
            go(spot)
        } label: {
            Label {
                Text(verbatim: spot.text(in: language))
            } icon: {
                Image(systemName: Self.symbol(of: spot))
            }
            .labelStyle(Map3DPhotoSpotLabelStyle(named: named))
            .font(.headline)
            .lineLimit(1)
            .padding(.horizontal, named ? 14 : 0)
            .frame(minWidth: 44, minHeight: 44)
            .glassBackground(in: Capsule(), interactive: true)
        }
        .disabled(!isReady)
        .accessibilityLabel(Text(verbatim: spot.text(in: language)))
        .accessibilityHint(Text(verbatim: spot.hint(in: language)))
        .accessibilityIdentifier("map3D.photoMode.spot.\(spot.rawValue)")
    }

    static func symbol(of spot: PhotoSpot) -> String {
        switch spot {
        case .train: "tram.fill"
        case .station: "building.columns.fill"
        case .skyline: "building.2.fill"
        case .scenic: "star.fill"
        }
    }
}

/// Decision 2333: the composition lines over the 3D map, for the eye alone:
/// a finger and VoiceOver go through them to the map, and the shutter saves
/// the map's own drawing, which they are no part of.
private struct Map3DPhotoGrid: View {
    let grid: PhotoCompositionGrid

    var body: some View {
        let grid = grid
        let strokes = PhotoCompositionGrid.strokes.map { (Palette.rgb($0.rgb).opacity($0.opacity), CGFloat($0.width)) }
        Canvas { @Sendable context, size in
            var path = Path()
            for line in grid.lines(width: size.width, height: size.height) {
                path.move(to: CGPoint(x: line.x1 * size.width, y: line.y1 * size.height))
                path.addLine(to: CGPoint(x: line.x2 * size.width, y: line.y2 * size.height))
            }
            for (color, width) in strokes {
                context.stroke(path, with: .color(color), lineWidth: width)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Decision 2333: changes the composition lines, one kind at a tap.
private struct Map3DPhotoGridButton: View {
    let grid: PhotoCompositionGrid
    let language: DisplayLanguage
    let change: () -> Void

    var body: some View {
        let isOn = grid != .off
        Button(action: change) {
            Image(systemName: "squareshape.split.3x3")
                .font(.headline)
                .foregroundStyle(isOn ? Theme.primary : Theme.textPrimary)
                .frame(width: 44, height: 44)
                .glassBackground(in: Circle(), interactive: true)
                .overlay { if isOn { Circle().strokeBorder(Theme.primary, lineWidth: 2) } }
        }
        .accessibilityLabel(Text(verbatim: PhotoCompositionGrid.name(in: language)))
        .accessibilityValue(Text(verbatim: grid.title(in: language)))
        .accessibilityHint(Text(verbatim: PhotoCompositionGrid.hint(in: language)))
        .accessibilityIdentifier("map3D.photoMode.grid")
    }
}

/// Keep the menus stable as the game ticks. Read the clock only when the
/// player chooses a light, starting a custom time from the light they see.
/// Decision 1598: the menus offer decision 1414's lens presets and lights
/// (``PhotoModeLook``), in its words; all of it goes away with the other
/// photo buttons, and none of it is in a picture saved.
private struct Map3DPhotoSettings: View {
    let state: Map3DPhotoModeState
    let session: GameSession
    let look: PhotoModeLook
    let sun: Map3DSunPath.Day
    let language: DisplayLanguage
    let chooseLens: (PhotoLensPreset?) -> Void
    let chooseStyle: (Map3DPhotoRenderStyle) -> Void
    let rotateIsometric: () -> Void
    let toggleCutaway: () -> Void
    let showsCutaway: Bool
    let showsClayOverview: Bool
    let toggleClayOverview: () -> Void
    let reduceMotion: Bool

    /// How wide the row of menus is at most: all of it in one line on a
    /// phone held sideways, leaving the map beside it to the fingers
    /// (decision 2315: 80 points more, for the exposure).
    private static let rowWidth: CGFloat = 680

    private struct Key: Equatable, Sendable {
        let look: PhotoModeLook
        let sun: Map3DSunPath.Day
        let language: DisplayLanguage
        let cutaway: Bool
        let clayOverview: Bool
    }

    var body: some View {
        let light = look
        if light.light == .custom {
            let time = clockText(minuteOfDay: light.customMinute)
            HStack {
                Slider(value: Binding(
                    get: { Double(state.look?.customMinute ?? 0) },
                    set: { state.setCustomMinute(Int($0.rounded())) }
                ), in: 0...Double(GameTime.minutesPerDay - 1), step: 1)
                .accessibilityLabel(Text(verbatim: language.text("Time of Day", "時段")))
                .accessibilityValue(Text(verbatim: time))
                .accessibilityIdentifier("map3D.photoMode.minute")
                Text(verbatim: time).monospacedDigit().lineLimit(1).fixedSize()
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .glassBackground(in: Capsule())
            .frame(maxWidth: Map3DPhotoBar.controlsWidth)
        }
        // Keep one row even at compact height. The menus contain ForEach,
        // so keep them out of ViewThatFits measurement (CRASH-101).
        TickStable(Key(look: light, sun: sun, language: language, cutaway: showsCutaway, clayOverview: showsClayOverview)) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { controls(light) }
            }
            // Decision 1913: its five or more buttons are a little wider
            // than ``Map3DPhotoBar/controlsWidth``, which cut the last one's
            // edge off on a phone held sideways. The row has its own width;
            // where it still scrolls (upright) its ends stand clear of the
            // edge.
            .contentMargins(.horizontal, 4, for: .scrollContent)
            .defaultScrollAnchor(.center, for: .alignment)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: Self.rowWidth)
        }
    }

    /// The time-of-day and lens menus, the exposure, and Reset while any is set.
    @ViewBuilder
    private func controls(_ light: PhotoModeLook) -> some View {
        let timeOfDay = language.text("Time of Day", "時段")
        Menu {
            Section {
                ForEach(PhotoModeLook.Light.menu, id: \.self) { choice in
                    Button {
                        state.choose(choice, at: session.map3DWorld.clock.now)
                    } label: {
                        if light.light == choice {
                            Label(choice.title(in: language), systemImage: "checkmark")
                        } else {
                            Text(verbatim: choice.title(in: language))
                        }
                    }
                    .disabled(!choice.isAvailable(on: sun))
                    .accessibilityHint(Text(verbatim: hint(choice)))
                }
            } header: {
                Text(verbatim: timeOfDay)
            }
        } label: {
            menuLabel(light.light.title(in: language))
        }
        .accessibilityLabel(Text(verbatim: timeOfDay))
        .accessibilityValue(Text(verbatim: light.light.title(in: language)))
        .accessibilityIdentifier("map3D.photoMode.light")

        let focalLength = language.text("Equivalent Focal Length", "等效焦距")
        Menu {
            Section {
                Button { chooseLens(nil) } label: {
                    if light.lens == nil {
                        Label(language.text("Default", "預設"), systemImage: "checkmark")
                    } else {
                        Text(verbatim: language.text("Default", "預設"))
                    }
                }
                ForEach(PhotoLensPreset.allCases, id: \.self) { preset in
                    Button { chooseLens(preset) } label: {
                        if light.lens == preset {
                            Label(preset.title(in: language), systemImage: "checkmark")
                        } else {
                            Text(verbatim: preset.title(in: language))
                        }
                    }
                    .accessibilityHint(Text(verbatim: preset.hint(in: language)))
                }
            } header: {
                Text(verbatim: focalLength)
            }
        } label: {
            menuLabel(light.lens.map { language.text("\($0.focalLength) mm", "\($0.focalLength) mm") } ?? language.text("Lens", "鏡頭"))
        }
        .accessibilityLabel(Text(verbatim: focalLength))
        .accessibilityValue(Text(verbatim: light.lens?.title(in: language) ?? language.text("Default", "預設")))
        .accessibilityIdentifier("map3D.photoMode.lens")

        exposureDial(light.exposure)

        let renderStyleTitle = language.text("Render Style", "畫面風格")
        Menu {
            Section {
                ForEach(Map3DPhotoRenderStyle.allCases, id: \.self) { style in
                    Button { chooseStyle(style) } label: {
                        if light.style == style {
                            Label(style.title(in: language), systemImage: "checkmark")
                        } else {
                            Text(verbatim: style.title(in: language))
                        }
                    }
                }
            } header: {
                Text(verbatim: renderStyleTitle)
            }
        } label: {
            menuLabel(light.style == .isometricInk ? language.text("Ink", "描線") : language.text("Style", "風格"))
        }
        .accessibilityLabel(Text(verbatim: renderStyleTitle))
        .accessibilityValue(Text(verbatim: light.style.title(in: language)))
        .accessibilityIdentifier("map3D.photoMode.style")

        if light.style == .isometricInk {
            Button(action: rotateIsometric) {
                Label {
                    Text(verbatim: "45°")
                } icon: {
                    Image(systemName: "rotate.right")
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 12)
                .frame(minWidth: 44, minHeight: 44)
                .glassBackground(in: Capsule(), interactive: true)
            }
            .accessibilityLabel(Text(verbatim: language.text("Rotate 45°", "旋轉 45°")))
            .accessibilityHint(Text(verbatim: language.text("Turns the isometric view by 45 degrees.", "將等角視角順時針旋轉 45 度。")))
            .accessibilityIdentifier("map3D.photoMode.isoTurn")
        }

        // Decision 1615 / 2391: the depots' cutaway buildings near the camera,
        // presented with plain player-facing copy.
        let cutawayTitle = language.text("Interior", "透視")
        Button(action: toggleCutaway) {
            Label {
                Text(verbatim: cutawayTitle)
            } icon: {
                Image(systemName: "cube.transparent")
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(showsCutaway ? Theme.primary : Theme.textPrimary)
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 44)
            .glassBackground(in: Capsule(), interactive: true)
            .overlay { if showsCutaway { Capsule().strokeBorder(Theme.primary, lineWidth: 2) } }
        }
        .accessibilityLabel(Text(verbatim: cutawayTitle))
        .accessibilityHint(Text(verbatim: language.text("Shows the inside of nearby depot buildings. Tap inside one for live figures.",
                                                        "顯示鏡頭附近機廠的內部構造，點建築內部看即時營運數字。")))
        .accessibilityAddTraits(showsCutaway ? .isSelected : [])
        .accessibilityIdentifier("map3D.photoMode.cutaway")

        // Decision 1651 (`YEO-4`): Architectural Clay / Transit Overview mode.
        let clayTitle = Map3DClayOverviewConfig.title(in: language)
        Button(action: toggleClayOverview) {
            Label {
                Text(verbatim: clayTitle)
            } icon: {
                Image(systemName: showsClayOverview ? "cube.fill" : "cube")
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(showsClayOverview ? Theme.primary : Theme.textPrimary)
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 44)
            .glassBackground(in: Capsule(), interactive: true)
            .overlay { if showsClayOverview { Capsule().strokeBorder(Theme.primary, lineWidth: 2) } }
        }
        .accessibilityLabel(Text(verbatim: clayTitle))
        .accessibilityValue(Text(verbatim: showsClayOverview ? language.text("On", "開啟") : language.text("Off", "關閉")))
        .accessibilityHint(Text(verbatim: Map3DClayOverviewConfig.hint(in: language)))
        .accessibilityAddTraits(showsClayOverview ? .isSelected : [])
        .accessibilityIdentifier("map3D.photoMode.clay")

        if light.isChanged {
            Button { state.reset(reduceMotion: reduceMotion) } label: {
                // Decision 1941: "Cancel" beside the way out read as
                // leaving the mode; the identifier stays the tests'.
                menuLabel(language.text("Reset", "重設"))
            }
            .accessibilityIdentifier("map3D.photoMode.cancel")
        }
    }

    /// Decision 2315: a third of a stop darker or brighter at a tap, and
    /// the figure between them, which goes back to 0 EV.
    private func exposureDial(_ exposure: PhotoExposureBias) -> some View {
        let darker = exposure.adjusted(by: -1), brighter = exposure.adjusted(by: 1)
        return HStack(spacing: 0) {
            Button { state.choose(darker) } label: {
                Image(systemName: "minus")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .disabled(darker == exposure)
            .accessibilityLabel(Text(verbatim: language.text("Decrease Exposure", "降低曝光")))
            .accessibilityValue(Text(verbatim: exposure.text))
            .accessibilityIdentifier("map3D.photoMode.exposureDown")
            Button { state.choose(.zero) } label: {
                // As wide as the widest figure, so the buttons beside it
                // stay under the finger.
                Text(verbatim: "+0.0 EV")
                    .hidden()
                    .overlay { Text(verbatim: exposure.text) }
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(exposure == .zero ? Theme.textPrimary : Theme.primary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text(verbatim: language.text("Exposure Compensation", "曝光補償")))
            .accessibilityValue(Text(verbatim: exposure.text))
            .accessibilityHint(Text(verbatim: language.text("Sets the exposure back to 0 EV.", "把曝光調回 0 EV。")))
            .accessibilityIdentifier("map3D.photoMode.exposure")
            Button { state.choose(brighter) } label: {
                Image(systemName: "plus")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .disabled(brighter == exposure)
            .accessibilityLabel(Text(verbatim: language.text("Increase Exposure", "提高曝光")))
            .accessibilityValue(Text(verbatim: exposure.text))
            .accessibilityIdentifier("map3D.photoMode.exposureUp")
        }
        .glassBackground(in: Capsule(), interactive: true)
    }

    /// What a light does, or why the day does not have it.
    private func hint(_ choice: PhotoModeLook.Light) -> String {
        if !choice.isAvailable(on: sun), case .preset(let preset) = choice, let why = preset.unavailable(in: language) { return why }
        return choice.hint(in: language) ?? ""
    }

    private func menuLabel(_ title: String) -> some View {
        // Decision 1340: one line at any type size, smaller before cut.
        Text(verbatim: title)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 44)
            .glassBackground(in: Capsule(), interactive: true)
    }
}

/// A spot's button with its name, or where the names do not fit (the
/// largest type sizes on a narrow phone) its symbol alone.
private struct Map3DPhotoSpotLabelStyle: LabelStyle {
    let named: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
            if named { configuration.title }
        }
    }
}

/// Decision 987: the photo mode's pause, so a train can be held where it
/// looks best; the map's own speeds are put away with the other controls.
private struct Map3DPhotoPauseButton: View {
    let session: GameSession

    var body: some View {
        let language = session.language
        let paused = session.map3DWorld.clock.isPaused
        Button {
            session.togglePause()
        } label: {
            Image(systemName: paused ? "play.fill" : "pause.fill")
                .font(.headline)
                .frame(width: 44, height: 44)
                .glassBackground(in: Circle(), interactive: true)
        }
        .accessibilityLabel(Text(verbatim: paused ? language.text("Resume", "繼續") : language.text("Pause", "暫停")))
        .accessibilityHint(Text(verbatim: paused ? language.text("Lets the game run again.", "讓遊戲繼續跑。")
                                    : language.text("Holds the trains where they are for the picture.", "讓列車停在原地，方便拍照。")))
        .accessibilityIdentifier("map3D.photoMode.pause")
    }
}

/// Decision 987: what the photo mode last said, in a capsule over its
/// buttons.
private struct Map3DPhotoNotice: View {
    let notice: Map3DPhotoModeState.Notice

    var body: some View {
        VStack(spacing: 2) {
            Label {
                Text(verbatim: notice.text)
            } icon: {
                Image(systemName: notice.symbol)
            }
            .font(.subheadline.bold())
            // Decision 2581: what a scenic spot shows, under its name.
            if let detail = notice.detail {
                Text(verbatim: detail)
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(Theme.textPrimary)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        // Decision 2322: a postcard's news takes two lines or more; one
        // line is as round as a capsule.
        .glassBackground(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("map3D.photoMode.notice")
    }
}

// MARK: - Camera Spots (Decision 1081, FUSE-CAMERA-SPOTS)

/// Circular glass button opening the saved camera spots sheet on the 3D or 2D
/// map (decision 1081).
struct CameraSpotsButton: View {
    let count: Int
    let language: DisplayLanguage
    let accessibilityID: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Image(systemName: count > 0 ? "bookmark.fill" : "bookmark")
                .font(.headline)
                .frame(width: 44, height: 44)
                .glassBackground(in: Circle(), interactive: true)
        }
        .accessibilityLabel(Text(verbatim: language.text("Camera Spots", "景點鏡位")))
        .accessibilityHint(Text(verbatim: language.text("Save and jump back to your favorite viewpoints on this map.",
                                                        "儲存並一鍵跳回這張地圖上收藏的鏡頭視角。")))
        .accessibilityIdentifier(accessibilityID)
    }
}

/// Sheet integrating curated Rail Discovery scenic viewpoints, live network
/// search (routes & stations with acquisition status and live train counts),
/// and personal saved Camera Spots (decisions 1081 & 1089).
struct CameraSpotsSheet: View {
    enum Tab: String, CaseIterable, Identifiable {
        case discovery
        case network
        case bookmarks

        var id: String { rawValue }
    }

    let spots: [CameraSpot]
    let suggestedName: String
    let canSaveCurrent: Bool
    let world: GameWorld
    let railways: RealRailways?
    let language: DisplayLanguage
    let onSaveCurrent: () -> Void
    let onSaveSpot: (CameraSpot) -> Void
    let onJump: (CameraSpot) -> Void
    let onRename: (CameraSpot, String) -> Void
    let onDelete: (CameraSpot) -> Void
    let onStartTour: ((RailDiscoveryTour) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab: Tab
    @State private var selectedCategory: RailScenicCategory?
    @State private var ownershipFilter: RailDiscoveryOwnershipFilter = .all
    @State private var searchQuery = ""
    @State private var renamingSpot: CameraSpot?
    @State private var renameDraft = ""
    /// The network tab's lists, built off the main thread once per
    /// ``RailDiscoveryNetwork/Key`` and only filtered after that, so a tab
    /// or filter tap and the game clock ticking behind the sheet no longer
    /// rebuild them (decision 1089's later note).
    @State private var network: RailDiscoveryNetwork?
    @State private var networkBuiltFor: RailDiscoveryNetwork.Key?
    /// Worked out once: the map's country does not change while the sheet
    /// is open, and looking it up walks every border.
    private let discoveryRegion: RailDiscoveryRegion?

    init(
        spots: [CameraSpot],
        suggestedName: String,
        canSaveCurrent: Bool,
        world: GameWorld,
        railways: RealRailways?,
        language: DisplayLanguage,
        onSaveCurrent: @escaping () -> Void,
        onSaveSpot: @escaping (CameraSpot) -> Void,
        onJump: @escaping (CameraSpot) -> Void,
        onRename: @escaping (CameraSpot, String) -> Void,
        onDelete: @escaping (CameraSpot) -> Void,
        onStartTour: ((RailDiscoveryTour) -> Void)? = nil
    ) {
        self.spots = spots
        self.suggestedName = suggestedName
        self.canSaveCurrent = canSaveCurrent
        self.world = world
        self.railways = railways
        self.language = language
        self.onSaveCurrent = onSaveCurrent
        self.onSaveSpot = onSaveSpot
        self.onJump = onJump
        self.onRename = onRename
        self.onDelete = onDelete
        self.onStartTour = onStartTour
        let region = RailDiscoveryRegion.detect(for: world)
        discoveryRegion = region
        _selectedTab = State(initialValue: region != nil && spots.isEmpty ? .discovery : .bookmarks)
    }

    private var isFull: Bool {
        spots.count >= CameraSpotStore.maximumSpots
    }

    private var availableTabs: [Tab] {
        discoveryRegion != nil ? [.discovery, .network, .bookmarks] : [.network, .bookmarks]
    }

    private var frame: RealWorldFrame? {
        RealWorldFrame(world: world)
    }

    private var curatedSpots: [RailScenicSpot] {
        RailDiscovery.curatedSpots(for: world, region: discoveryRegion, category: selectedCategory, query: searchQuery)
    }

    /// What ``network`` is built from; it changes when a line, station,
    /// purchase or train on the track does, not on every game tick.
    private var networkKey: RailDiscoveryNetwork.Key? {
        selectedTab == .network ? RailDiscoveryNetwork.Key(world: world, railways: railways, language: language) : nil
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker(language.text("Rail Discovery", "鐵道巡禮"), selection: $selectedTab) {
                    ForEach(availableTabs) { tab in
                        Text(verbatim: tabTitle(tab)).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .accessibilityIdentifier("railDiscovery.tabs")

                List {
                    switch selectedTab {
                    case .discovery:
                        discoverySections
                    case .network:
                        networkSections
                    case .bookmarks:
                        bookmarksSections
                    }
                }
            }
            .task(id: networkKey) {
                guard let key = networkKey, key != networkBuiltFor else { return }
                let world = self.world, railways = self.railways, language = self.language
                let built = await Task.detached(priority: .userInitiated) {
                    RailDiscoveryNetwork(world: world, railways: railways, language: language)
                }.value
                guard !Task.isCancelled else { return }
                network = built
                networkBuiltFor = key
            }
            .searchable(
                text: $searchQuery,
                placement: .navigationBarDrawer(displayMode: .automatic),
                prompt: Text(verbatim: language.text("Search stations, lines, or spots", "搜尋車站、路線或景點"))
            )
            .navigationTitle(Text(verbatim: selectedTab == .bookmarks
                ? language.text("Camera Spots", "景點鏡位")
                : language.text("Rail Discovery", "鐵道巡禮")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(verbatim: language.text("Done", "完成"))
                    }
                    .accessibilityIdentifier("cameraSpots.done")
                }
            }
            .alert(
                Text(verbatim: language.text("Rename Spot", "重新命名鏡位")),
                isPresented: Binding(
                    get: { renamingSpot != nil },
                    set: { if !$0 { renamingSpot = nil } }
                ),
                presenting: renamingSpot
            ) { spot in
                TextField(
                    language.text("Spot name", "鏡位名稱"),
                    text: $renameDraft
                )
                Button(role: .cancel) {
                    renamingSpot = nil
                } label: {
                    Text(verbatim: language.text("Cancel", "取消"))
                }
                Button {
                    onRename(spot, renameDraft)
                    renamingSpot = nil
                } label: {
                    Text(verbatim: language.text("Save", "儲存"))
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func tabTitle(_ tab: Tab) -> String {
        switch tab {
        case .discovery: language.text("Discovery", "巡禮")
        case .network: language.text("Network", "路網")
        case .bookmarks: language.text("Bookmarks", "書籤")
        }
    }

    @ViewBuilder
    private var discoverySections: some View {
        let curatedSpots = self.curatedSpots
        let frame = self.frame
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    categoryChip(nil, title: language.text("All", "全部"), symbol: "sparkles")
                    ForEach(RailScenicCategory.allCases) { category in
                        categoryChip(category, title: category.title(in: language), symbol: category.symbolName)
                    }
                }
            }
            // The chips' own 44 points are the row's height.
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))

            if let onStartTour, !curatedSpots.isEmpty {
                Button {
                    let tour = RailDiscovery.tour(for: world, category: selectedCategory)
                    if let first = tour.currentSpot, let frame {
                        onJump(first.cameraSpot(in: frame, language: language))
                    }
                    onStartTour(tour)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "play.circle.fill")
                            .font(.title3)
                            .foregroundStyle(Theme.primary)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: language.text("Start Guided Tour", "開始巡禮導覽"))
                                .font(.headline)
                                .foregroundStyle(Theme.textPrimary)
                            if let region = discoveryRegion {
                                Text(verbatim: "\(region.name(in: language)) · \(curatedSpots.count)")
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("railDiscovery.startTour")
            }
        }

        Section {
            if curatedSpots.isEmpty {
                Text(verbatim: language.text("No matching viewpoints", "找不到符合的景觀視點"))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            } else {
                ForEach(curatedSpots) { spot in
                    let onMap = spot.isWithinMap(world: world)
                    let bookmarked = frame.map { RailDiscovery.isBookmarked(spot, in: spots, frame: $0) } ?? false
                    HStack(alignment: .top, spacing: 4) {
                        Button {
                            guard let frame else { return }
                            onJump(spot.cameraSpot(in: frame, language: language))
                            dismiss()
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: spot.category.symbolName)
                                    .font(.body)
                                    .foregroundStyle(onMap ? Theme.primary : Theme.textSecondary)
                                    .frame(width: 24)
                                    .padding(.top, 2)
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(verbatim: spot.title(in: language))
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(Theme.textPrimary)
                                            .lineLimit(1)
                                        Text(verbatim: spot.category.title(in: language))
                                            .font(.caption2.weight(.medium))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Theme.primary.opacity(0.12), in: Capsule())
                                            .foregroundStyle(Theme.primaryOnTint)
                                    }
                                    Text(verbatim: spot.guideNote(in: language))
                                        .font(.caption)
                                        .foregroundStyle(Theme.textSecondary)
                                        .lineLimit(2)
                                    Text(verbatim: onMap
                                        ? language.text("On Current Map", "位於目前地圖內")
                                        : language.text("Outside Map Bounds", "位於目前地圖範圍外"))
                                        .font(.caption2)
                                        .foregroundStyle(onMap ? Theme.primary : Theme.textSecondary)
                                }
                                Spacer(minLength: 4)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!onMap)
                        .accessibilityHint(Text(verbatim: language.text("Fly to this viewpoint.", "飛往這個精選景觀視點。")))
                        .accessibilityIdentifier("railDiscovery.spot.\(spot.id)")

                        if let frame, onMap {
                            Button {
                                guard !bookmarked, !isFull else { return }
                                onSaveSpot(spot.cameraSpot(in: frame, language: language))
                            } label: {
                                Image(systemName: bookmarked ? "bookmark.fill" : "bookmark")
                                    .font(.subheadline)
                                    .foregroundStyle(bookmarked ? Theme.primary : Theme.textSecondary)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .disabled(bookmarked || isFull)
                            .accessibilityLabel(Text(verbatim: bookmarked
                                ? language.text("Bookmarked", "已收藏")
                                : language.text("Bookmark Spot", "收藏至鏡位")))
                            .accessibilityHint(Text(verbatim: language.text("Save this viewpoint to Camera Spots.", "將這個巡禮視點收藏到景點鏡位書籤。")))
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        } header: {
            Text(verbatim: language.text("Curated Viewpoints", "精選景觀視點"))
        }
    }

    @ViewBuilder
    private func categoryChip(_ category: RailScenicCategory?, title: String, symbol: String) -> some View {
        let active = selectedCategory == category
        Button {
            selectedCategory = category
        } label: {
            Label {
                Text(verbatim: title)
            } icon: {
                Image(systemName: symbol)
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(active ? Theme.primary : Theme.primary.opacity(0.10), in: Capsule())
            .foregroundStyle(active ? Theme.onPrimary : Theme.primaryOnTint)
            // Decision 1941: drawn as small as before, touched over 44.
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var networkSections: some View {
        let liveRoutes = network?.routes(ownership: ownershipFilter, query: searchQuery) ?? []
        let liveStations = network?.stations(ownership: ownershipFilter, query: searchQuery) ?? []
        Section {
            Picker(language.text("Filter", "篩選"), selection: $ownershipFilter) {
                ForEach(RailDiscoveryOwnershipFilter.allCases) { mode in
                    Text(verbatim: mode.title(in: language)).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
        }

        if network == nil {
            Section {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            }
        } else if liveRoutes.isEmpty && liveStations.isEmpty {
            Section {
                Text(verbatim: language.text("No matching routes or stations", "找不到符合的路線或車站"))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            }
        }

        if !liveRoutes.isEmpty {
            Section {
                ForEach(liveRoutes.prefix(40)) { route in
                    Button {
                        onJump(route.cameraSpot())
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: route.isAcquired ? "tram.fill" : "tram")
                                .font(.body)
                                .foregroundStyle(route.isAcquired ? Theme.primary : Theme.textSecondary)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: route.name)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                Text(verbatim: route.statusSummary(in: language))
                                    .font(.caption)
                                    .foregroundStyle(route.isAcquired ? Theme.primary : Theme.textSecondary)
                                    .lineLimit(1)
                                if !route.subtitle.isEmpty {
                                    Text(verbatim: route.subtitle)
                                        .font(.caption2)
                                        .foregroundStyle(Theme.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "location.north.fill")
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text(verbatim: "\(language.text("Routes", "路線")) (\(liveRoutes.count))")
            }
        }

        if !liveStations.isEmpty {
            Section {
                ForEach(liveStations.prefix(60)) { station in
                    Button {
                        onJump(station.cameraSpot())
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: station.isOwned ? "mappin.circle.fill" : "mappin.circle")
                                .font(.body)
                                .foregroundStyle(station.isOwned ? Theme.primary : Theme.textSecondary)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(verbatim: station.name)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                    if let secondary = station.secondaryName {
                                        Text(verbatim: secondary)
                                            .font(.caption)
                                            .foregroundStyle(Theme.textSecondary)
                                            .lineLimit(1)
                                    }
                                }
                                Text(verbatim: station.statusSummary(in: language))
                                    .font(.caption)
                                    .foregroundStyle(station.isOwned ? Theme.primary : Theme.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "location.north.fill")
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text(verbatim: "\(language.text("Stations", "車站")) (\(liveStations.count))")
            }
        }
    }

    @ViewBuilder
    private var bookmarksSections: some View {
        Section {
            Button {
                onSaveCurrent()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "bookmark.badge.plus")
                        .font(.title3)
                        .foregroundStyle(isFull || !canSaveCurrent ? Theme.textSecondary : Theme.primary)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: language.text("Save Current View", "儲存目前鏡位"))
                            .font(.headline)
                            .foregroundStyle(isFull || !canSaveCurrent ? Theme.textSecondary : Theme.textPrimary)
                        Text(verbatim: suggestedName)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .truncationMode(.middle)
                            .accessibilityLabel(Text(verbatim: suggestedName))
                    }
                    Spacer(minLength: 8)
                    Text(verbatim: "\(spots.count)/\(CameraSpotStore.maximumSpots)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.textSecondary)
                }
                .contentShape(Rectangle())
            }
            .disabled(isFull || !canSaveCurrent)
            .accessibilityIdentifier("cameraSpots.saveCurrent")
        } footer: {
            if isFull {
                Text(verbatim: language.text(
                    "Up to 10 spots per map. Delete one to save a new view.",
                    "每張地圖最多儲存 10 個鏡位，刪除舊書籤後可再新增。"
                ))
            }
        }

        Section {
            if spots.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "bookmark")
                        .font(.title2)
                        .foregroundStyle(Theme.textSecondary)
                    Text(verbatim: language.text("No Saved Spots Yet", "尚未儲存景點鏡位"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(verbatim: language.text(
                        "Move the camera to a view you like and tap Save Current View.",
                        "將鏡頭移到喜歡的構圖，點「儲存目前鏡位」即可一鍵跳回。"
                    ))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            } else {
                ForEach(spots) { spot in
                    // Decision 1941: Rename and Delete are each 44 points
                    // and side by side, so neither takes the other's touch.
                    HStack(spacing: 0) {
                        Button {
                            onJump(spot)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: spot.savedIn3D ? "camera.viewfinder" : "map")
                                    .font(.body)
                                    .foregroundStyle(Theme.primary)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: spot.name)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                    Text(verbatim: spot.summaryText(in: language))
                                        .font(.caption)
                                        .foregroundStyle(Theme.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(Text(verbatim: language.text("Jumps the camera to this viewpoint.", "將鏡頭跳轉到這個視角。")))
                        .accessibilityIdentifier("cameraSpots.jump.\(spot.id.uuidString)")

                        Button {
                            renameDraft = spot.name
                            renamingSpot = spot
                        } label: {
                            Image(systemName: "pencil")
                                .font(.subheadline)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text(verbatim: language.text("Rename", "重新命名")))

                        Button(role: .destructive) {
                            onDelete(spot)
                        } label: {
                            Image(systemName: "trash")
                                .font(.subheadline)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text(verbatim: language.text("Delete", "刪除")))
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            onDelete(spot)
                        } label: {
                            Label {
                                Text(verbatim: language.text("Delete", "刪除"))
                            } icon: {
                                Image(systemName: "trash")
                            }
                        }
                        Button {
                            renameDraft = spot.name
                            renamingSpot = spot
                        } label: {
                            Label {
                                Text(verbatim: language.text("Rename", "重新命名"))
                            } icon: {
                                Image(systemName: "pencil")
                            }
                        }
                        .tint(Theme.primary)
                    }
                }
            }
        } header: {
            Text(verbatim: language.text("Saved Spots", "已儲存的鏡位"))
        }
    }
}

/// Compact floating capsule shown while Guided Tour Mode is active, letting
/// the player step through curated viewpoints and bookmark favorites directly
/// into Camera Spots (decision 1089).
struct RailDiscoveryTourCapsule: View {
    let tour: RailDiscoveryTour
    let isBookmarked: Bool
    let canBookmark: Bool
    let language: DisplayLanguage
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onBookmark: () -> Void
    let onClose: () -> Void

    var body: some View {
        if let spot = tour.currentSpot {
            // Decision 1941: four buttons of 44 points each, the last three
            // side by side: their symbols stand as far apart as when they
            // were 30 to 36 points with 10 between, and no two touch areas meet.
            HStack(spacing: 4) {
                Button(action: onPrevious) {
                    Image(systemName: "chevron.left")
                        .font(.headline)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Text(verbatim: language.text("Previous Spot", "上一站景點")))
                .accessibilityIdentifier("railDiscovery.tour.previous")

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: spot.category.symbolName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.primary)
                        Text(verbatim: spot.title(in: language))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(verbatim: tour.progressText)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Text(verbatim: spot.guideNote(in: language))
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                }
                .frame(maxWidth: 260, alignment: .leading)

                HStack(spacing: 0) {
                    Button(action: onBookmark) {
                        Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
                            .font(.subheadline)
                            .foregroundStyle(isBookmarked ? Theme.primary : Theme.textPrimary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(isBookmarked || !canBookmark)
                    .accessibilityLabel(Text(verbatim: isBookmarked
                        ? language.text("Bookmarked", "已收藏")
                        : language.text("Bookmark Spot", "收藏至鏡位")))
                    .accessibilityIdentifier("railDiscovery.tour.bookmark")

                    Button(action: onNext) {
                        Image(systemName: "chevron.right")
                            .font(.headline)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(Text(verbatim: language.text("Next Spot", "下一站景點")))
                    .accessibilityIdentifier("railDiscovery.tour.next")

                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(Text(verbatim: language.text("End Tour", "結束巡禮")))
                    .accessibilityIdentifier("railDiscovery.tour.close")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .glassBackground(in: RoundedRectangle(cornerRadius: 20, style: .continuous), interactive: true)
            .accessibilityIdentifier("railDiscovery.tour.capsule")
        }
    }
}
