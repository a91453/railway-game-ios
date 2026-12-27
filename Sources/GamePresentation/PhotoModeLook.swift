import GameCore

/// Decision 1598: what the photo mode's two menus have chosen, the
/// app's side of decision 1414. The lens menu offers the
/// ``PhotoLensPreset``s; the time-of-day menu its five
/// ``PhotoLightingOverride``s, with decision 1310's blue hour and a time
/// of the player's own kept between them. The camera the mode was
/// entered with is held in a ``PhotoComposition``, which gives it back:
/// ``reset(_:)`` its lens, distance and tilt, ``leaving(_:)`` the whole of
/// it. Each frame is still drawn through decision 1310's
/// ``PhotoModeLight`` (``frame(on:)``), lent and given back frame by frame.
/// View state only: nothing here reads or writes a `GameWorld` command,
/// its clock or its money.
public struct PhotoModeLook: Hashable, Sendable {
    /// A choice in the time-of-day menu.
    public enum Light: Hashable, Sendable {
        /// One of decision 1414's five lights.
        case preset(PhotoLightingOverride)
        /// Decision 1310's blue hour, 55 minutes after sunset.
        case blueHour
        /// Decision 1310's minute of the player's own (``PhotoModeLook/customMinute``).
        case custom

        /// The game's own light.
        public static let live = Light.preset(.followWorld)

        /// The menu, through the day: live first, the player's own last.
        public static let menu: [Light] = [
            .preset(.followWorld), .preset(.dawn), .preset(.noon), .preset(.dusk), .blueHour, .preset(.night), .custom,
        ]

        /// Whether the place has this light on `day`.
        public func isAvailable(on day: Map3DSunPath.Day) -> Bool {
            switch self {
            case .preset(let preset): preset.isAvailable(on: day)
            case .blueHour: PhotoModeLight.Preset.blueHour.isAvailable(on: day)
            case .custom: true
            }
        }

        /// The menu's name, decision 1414's and 1310's own words.
        public func title(in language: DisplayLanguage) -> String {
            switch self {
            case .preset(let preset): preset.title(in: language)
            case .blueHour: language.text("Blue Hour", "藍調時刻")
            case .custom: language.text("Custom", "自訂")
            }
        }

        /// What choosing it does, for VoiceOver; `nil` where decision 1310
        /// wrote none.
        public func hint(in language: DisplayLanguage) -> String? {
            if case .preset(let preset) = self { return preset.hint(in: language) }
            return nil
        }
    }

    /// The camera as the mode opened, and the lens chosen since.
    public private(set) var composition: PhotoComposition
    public private(set) var light: Light = .live
    /// Decision 1605: the photo render style chosen (``.standard`` or ``.isometricInk``).
    public private(set) var style: Map3DPhotoRenderStyle = .standard
    /// Decision 1605: current 45° azimuth turn index when ``style`` is ``.isometricInk``.
    public private(set) var isometricStep = 0
    /// Decision 1605: isometric ink parameters borrowed when ``style`` is ``.isometricInk``.
    public private(set) var inkConfig: Map3DIsometricInkConfig = .standard
    /// Decision 2315: the exposure compensation, over whichever light is chosen.
    public var exposure: PhotoExposureBias = .zero
    /// The minute of the day ``Light/custom`` lights, 0 to a day's last.
    public var customMinute = 0 {
        didSet { customMinute = min(max(customMinute, 0), Int(GameTime.minutesPerDay) - 1) }
    }

    /// The camera `entering`, as the mode opened.
    public init(entering camera: Map3DCamera) {
        composition = PhotoComposition(entering: camera)
    }

    /// The lens chosen; `nil` for the camera's own.
    public var lens: PhotoLensPreset? { composition.lens }

    /// Whether anything differs from how the mode opened: what Cancel
    /// undoes.
    public var isChanged: Bool { lens != nil || light != .live || style != .standard || exposure != .zero }

    /// `camera` with `lens` (``PhotoComposition/choose(_:for:ground:)``):
    /// framed the same size, or for `nil` with the entry's lens, distance
    /// and tilt.
    public mutating func choose(_ lens: PhotoLensPreset?, for camera: Map3DCamera, ground: (_ x: Float, _ z: Float) -> Float) -> Map3DCamera {
        composition.choose(lens, for: camera, ground: ground)
    }

    /// Decision 1605: switches between ``Map3DPhotoRenderStyle/standard`` and
    /// ``Map3DPhotoRenderStyle/isometricInk``. Entering isometric ink snaps
    /// to the nearest 45° azimuth and sets the telephoto isometric angle
    /// while preserving target framing size; returning to standard restores
    /// the active lens preset (or entry camera lens, distance and tilt).
    public mutating func choose(
        style: Map3DPhotoRenderStyle,
        for camera: Map3DCamera,
        ground: (_ x: Float, _ z: Float) -> Float
    ) -> Map3DCamera {
        self.style = style
        switch style {
        case .isometricInk:
            isometricStep = inkConfig.nearestTurnStep(for: camera.heading)
            return inkConfig.isometricCamera(framing: camera, turnStep: isometricStep, ground: ground)
        case .standard:
            isometricStep = 0
            return composition.choose(lens, for: camera, ground: ground)
        }
    }

    /// Decision 1605: turns the isometric camera by `delta` 45° steps.
    /// Returns `nil` when ``style`` is not ``Map3DPhotoRenderStyle/isometricInk``.
    public mutating func rotateIsometric(
        by delta: Int = 1,
        for camera: Map3DCamera,
        ground: (_ x: Float, _ z: Float) -> Float
    ) -> Map3DCamera? {
        guard style == .isometricInk else { return nil }
        let turns = inkConfig.turnStepCount
        isometricStep = ((isometricStep + delta) % turns + turns) % turns
        return inkConfig.isometricCamera(framing: camera, turnStep: isometricStep, ground: ground)
    }

    /// Lights with `light`; the player's own minute starts at the light
    /// shown now, so choosing it changes nothing at first.
    public mutating func choose(_ light: Light, at live: GameTime, on day: Map3DSunPath.Day) {
        if light == .custom, self.light != .custom {
            customMinute = frame(on: day).time(at: live, on: day).minuteOfDay
        }
        self.light = light
        if case .preset(let preset) = light { composition.choose(preset) } else { composition.choose(.followWorld) }
    }

    /// A new day without the light chosen (no sunset, no dark) gives the
    /// game's own back.
    public mutating func keepAvailable(on day: Map3DSunPath.Day) {
        guard !light.isAvailable(on: day) else { return }
        light = .live
        composition.choose(.followWorld)
    }

    /// Decision 1310's choice that draws the next frame on `day`: the
    /// light chosen, the lens chosen as an angle the frame borrows, and
    /// decision 1605's render style (a followed train's camera sets its own
    /// lens every frame), and decision 2315's exposure.
    public func frame(on day: Map3DSunPath.Day) -> PhotoModeLight {
        var config: PhotoModeLight
        switch light {
        case .preset(let preset): config = preset.light(on: day)
        case .blueHour: config = PhotoModeLight(preset: .blueHour)
        case .custom: config = PhotoModeLight(preset: .custom, customMinute: customMinute)
        }
        config.lens = lens?.lens
        config.style = style
        config.inkConfig = inkConfig
        config.exposure = exposure
        return config
    }

    /// Cancel: the game's light, 0 EV and standard render style again, and the
    /// camera's own lens back with the entry's distance and tilt where it
    /// looks now; `nil` (the camera stays) when neither lens nor isometric
    /// style changed the camera, so a spot flown to keeps its view.
    public mutating func reset(_ camera: Map3DCamera) -> Map3DCamera? {
        let hadCameraChange = lens != nil || style == .isometricInk
        light = .live
        style = .standard
        exposure = .zero
        isometricStep = 0
        composition.choose(.followWorld)
        guard hadCameraChange else { return nil }
        return composition.choose(nil, for: camera) { _, _ in 0 }
    }

    /// The camera as the mode ends: the entry's whole, on the screen as
    /// it is now (``PhotoComposition/leaving(_:)``); the lens, light,
    /// exposure and render style go back to none, the game's, 0 EV and standard.
    public mutating func leaving(_ camera: Map3DCamera) -> Map3DCamera {
        light = .live
        style = .standard
        exposure = .zero
        isometricStep = 0
        return composition.leaving(camera)
    }

    /// The mode ending where the camera's place is not the mode's to give
    /// back (another map or game under it, or a map put away and opened
    /// somewhere else later): `camera` where it stands, with the entry's
    /// lens and tilt; the lens and light go back to none and the game's.
    public mutating func leavingInPlace(_ camera: Map3DCamera) -> Map3DCamera {
        let entry = composition.entry
        _ = leaving(camera)
        var goal = camera
        goal.lens = entry.lens
        goal.pitch = entry.pitch
        return goal
    }
}
