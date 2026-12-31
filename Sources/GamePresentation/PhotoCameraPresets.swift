import Foundation
import GameCore

/// Decision 1414 (PREP-D1): the photo mode's lens presets (four, and
/// decision 2315's 14, 135 and 200 mm) and five
/// lights, named for the player, with what the camera needs to keep a
/// subject the same size and the eye clear of the ground when the lens
/// changes. Built on decision 1310's ``PhotoModeLight``: the angles are
/// its ``Map3DCamera/fieldOfView(for:)`` and the lights its solar events,
/// so the menu, the preview and the saved picture agree. View state only:
/// nothing here reads or writes a `GameWorld` command, its clock or its
/// money.
public enum PhotoLensPreset: Int, CaseIterable, Hashable, Sendable {
    /// 14 mm: wider than the eye takes in, the sky and all.
    case ultraWide = 14
    /// 24 mm: wide, the whole scene.
    case wide = 24
    /// 35 mm: the street round the train, as a passer-by sees it.
    case street = 35
    /// 50 mm: about what the eye sees.
    case standard = 50
    /// 85 mm: a far train brought close, the background stacked behind.
    case telephoto = 85
    /// 135 mm: one train or building out of the town round it.
    case mediumTelephoto = 135
    /// 200 mm: the far end of the line brought close.
    case superTelephoto = 200

    /// The 35 mm equivalent focal length, millimetres.
    public var focalLength: Int { rawValue }

    /// Decision 1310's lens of the same focal length.
    public var lens: PhotoModeLight.Lens {
        switch self {
        case .ultraWide: .mm14
        case .wide: .mm24
        case .street: .mm35
        case .standard: .mm50
        case .telephoto: .mm85
        case .mediumTelephoto: .mm135
        case .superTelephoto: .mm200
        }
    }

    /// The view's height as an angle, radians: ``Map3DCamera/fieldOfViewTall``
    /// with this lens (`2 × atan(12 / f)`, a full frame 24 mm tall).
    public var verticalFieldOfView: Float { Map3DCamera.fieldOfView(for: lens) }

    /// The view's width as an angle, radians, on a screen `aspect` wide
    /// for 1 tall: what ``Map3DCamera/projection`` draws (`f / aspect`).
    public func horizontalFieldOfView(aspect: Float) -> Float {
        2 * atanf(tanf(verticalFieldOfView / 2) * max(aspect, 0.01))
    }

    /// The view's width as an angle on `camera`'s screen.
    public func horizontalFieldOfView(on camera: Map3DCamera) -> Float {
        horizontalFieldOfView(aspect: max(camera.viewport.width, 1) / max(camera.viewport.height, 1))
    }

    /// How much farther the eye stands than with the map's own lens
    /// (``Map3DCamera/fieldOfView``) for what it looks at to fill the same
    /// share of the picture: under 1 for the wide lens, over 1 for the
    /// long ones. Standing back also keeps the near plane (a share of the
    /// distance, ``Map3DCamera/depthRange``) off a train beside the eye.
    public var framingDistanceScale: Float {
        Self.framingDistanceScale(from: Map3DCamera.fieldOfView, to: verticalFieldOfView)
    }

    /// The scale from a view `from` radians tall to one `to` tall.
    static func framingDistanceScale(from: Float, to: Float) -> Float {
        tanf(from / 2) / tanf(to / 2)
    }

    /// The lowest the frame's middle looks under the horizon, radians: the
    /// skyline spot's lowest tilt (``PhotoSpots/skylineTilts``).
    static let lowestLook: Float = .pi / 2 - (PhotoSpots.skylineTilts.first ?? 80 * .pi / 180)

    /// How far over the ground under it the eye stands, metres, so the
    /// nearest ground in the picture (the frame's lower edge, the view
    /// looking ``lowestLook`` down) is as far off as with the map's own
    /// lens and ``PhotoSpots/skylineClearance``: a wide lens sees nearer
    /// ground and needs more height, a long one less.
    public var eyeClearance: Float {
        let nearestGround = PhotoSpots.skylineClearance / tanf(Self.lowestLook + Map3DCamera.fieldOfView / 2)
        return nearestGround * tanf(Self.lowestLook + verticalFieldOfView / 2)
    }

    /// Decision 2315: the clearance ``camera(framing:ground:)`` keeps:
    /// ``eyeClearance``, but for the 14 mm lens the 24 mm lens's. Its own,
    /// 70 m, is higher than the nearest eye ever stands
    /// (``Map3DCamera/nearest``), so every close view would be turned to
    /// look straight down.
    var framingClearance: Float { self == .ultraWide ? Self.wide.eyeClearance : eyeClearance }

    /// `camera` with this lens: farther or nearer so what it looks at
    /// stays the same size on the screen (from the lens it has now,
    /// within ``Map3DCamera/nearest`` and ``Map3DCamera/farthest``), at the
    /// tilt it has now (set outright, ``Map3DCamera/pitch``), then tilted toward straight down, two degrees at a time, until the eye
    /// is ``framingClearance`` over `ground` (the height at a scene x and z).
    /// Where it looks and the way it faces do not change.
    public func camera(framing camera: Map3DCamera, ground: (_ x: Float, _ z: Float) -> Float) -> Map3DCamera {
        var goal = camera
        // The tilt is kept as it is, not left to follow the new distance.
        var tilt = camera.tilt
        goal.pitch = tilt
        let scale = Self.framingDistanceScale(from: camera.fieldOfViewTall, to: verticalFieldOfView)
        goal.distance = min(max(camera.distance * scale, Map3DCamera.nearest), Map3DCamera.farthest)
        goal.lens = verticalFieldOfView
        let step: Float = 2 * .pi / 180
        while tilt > 0 {
            let eye = goal.eye
            if eye.y >= ground(eye.x, eye.z) + framingClearance { break }
            tilt = max(tilt - step, 0)
            goal.pitch = tilt
        }
        return goal
    }

    // MARK: - Words

    /// The preset's name: its focal length and what it is for.
    public func title(in language: DisplayLanguage) -> String {
        let focal = language.text("\(focalLength) mm", "\(focalLength) mm")
        return "\(focal) · \(purpose(in: language))"
    }

    /// What the focal length is for, in a word or two.
    public func purpose(in language: DisplayLanguage) -> String {
        switch self {
        case .ultraWide: language.text("Ultra-Wide", "超廣角")
        case .wide: language.text("Wide Landscape", "廣角風景")
        case .street: language.text("Street", "街景紀實")
        case .standard: language.text("Standard", "標準")
        case .telephoto: language.text("Telephoto Close-up", "長焦特寫")
        case .mediumTelephoto: language.text("Medium Telephoto", "中望遠")
        case .superTelephoto: language.text("Super Telephoto", "超望遠")
        }
    }

    /// What choosing it does, for VoiceOver.
    public func hint(in language: DisplayLanguage) -> String {
        switch self {
        case .ultraWide: language.text("Fits a wide sweep of land and sky into one picture.", "把大片地景和天空一次收進畫面。")
        case .wide: language.text("Takes in the whole scene: the line, the town and the sky.", "把路線、街景和天空都收進畫面。")
        case .street: language.text("Shows the train with the street around it, as a passer-by sees it.", "拍下列車和周圍的街景，像路人看到的樣子。")
        case .standard: language.text("Sees about as much as your eyes do.", "看到的範圍和眼睛差不多。")
        case .telephoto: language.text("Brings a far train close and stacks the scenery behind it.", "把遠方的列車拉近，背景層層疊在後面。")
        case .mediumTelephoto: language.text("Picks one train or building out from the town around it.", "從街景中單獨突顯一列車或一棟建築。")
        case .superTelephoto: language.text("Brings the far distance close, with the scenery pressed together.", "把很遠的景物拉到眼前，前後景緊緊相疊。")
        }
    }
}

/// Decision 1414 (PREP-D1): the photo mode's five lights. Each is one of
/// decision 1310's ``PhotoModeLight`` choices (the night a custom minute),
/// so it lights only the frame drawn: the game's clock, its money, its
/// weather and its sound clock run on untouched.
public enum PhotoLightingOverride: String, CaseIterable, Hashable, Sendable {
    /// The game's own light, second by second.
    case followWorld
    /// 20 minutes after sunrise (07:00 with none).
    case dawn
    /// The true noon.
    case noon
    /// 25 minutes before sunset.
    case dusk
    /// Two hours after sunset, the city's lights on; the true midnight
    /// where the sun does not set.
    case night

    /// How long after sunset the night preset lights, minutes.
    public static let nightAfterSunset = 120
    /// The lowest the sun must sink in a day, degrees, for the night
    /// preset: the end of the civil twilight.
    public static let nightDepth = -6.0

    /// Whether the light exists at the place on `day`: no dusk without a
    /// sunset, no night where the sun never sinks ``nightDepth`` under
    /// the horizon (a white night).
    public func isAvailable(on day: Map3DSunPath.Day) -> Bool {
        switch self {
        case .followWorld, .dawn, .noon: true
        case .dusk: day.sunset != nil
        case .night: day.lowest < Self.nightDepth
        }
    }

    /// Decision 1310's choice that draws this light on `day`.
    public func light(on day: Map3DSunPath.Day) -> PhotoModeLight {
        switch self {
        case .followWorld: PhotoModeLight(preset: .live)
        case .dawn: PhotoModeLight(preset: .dawn)
        case .noon: PhotoModeLight(preset: .solarNoon)
        case .dusk: PhotoModeLight(preset: .goldenHour)
        case .night:
            PhotoModeLight(preset: .custom, customMinute: day.sunset.map { Int($0.rounded()) + Self.nightAfterSunset }
                ?? Int(day.noon.rounded()) + Int(GameTime.minutesPerDay / 2))
        }
    }

    /// What the renderer draws with in place of the game's light.
    public struct Parameters: Equatable, Sendable {
        /// The moment lit, on the same date as the game's (never written
        /// back to the game).
        public let time: GameTime
        /// The whole light (``Map3DLighting``), the weather left clear for
        /// the frame to keep its own (``PhotoModeLight/Frame``).
        public let lighting: Map3DLighting
        /// The sun's height over the horizon, degrees.
        public let sunElevation: Double
        /// The sun's bearing from north through east, degrees, 0 to 360.
        public let sunAzimuth: Double
        /// The colour the sky lights the scene with, and how strongly.
        public let ambientTint: PopTravel.RGB
        public let ambient: Float
        /// 0 by day to 1 at night: how much the city's lights show.
        public let nightIntensity: Float
    }

    /// The light at the place for a game at `live`; `nil` for
    /// ``followWorld`` (the renderer keeps the game's own light) and for a
    /// light the day does not have.
    public func parameters(at live: GameTime, place: Map3DSunPlace) -> Parameters? {
        let day = Map3DSunPath.day(at: live, place: place)
        guard self != .followWorld, isAvailable(on: day) else { return nil }
        let config = light(on: day)
        guard let lighting = config.lighting(at: live, place: place, on: day) else { return nil }
        let time = config.time(at: live, on: day)
        let position = Map3DSunPath.position(day: Map3DSunPath.realDayOfYear(gameDay: time.date.day),
                                             minute: Double(time.minuteOfDay), at: place)
        let azimuth = position.azimuth.truncatingRemainder(dividingBy: 360)
        return Parameters(time: time, lighting: lighting, sunElevation: position.elevation,
                          sunAzimuth: azimuth < 0 ? azimuth + 360 : azimuth,
                          ambientTint: lighting.sky, ambient: lighting.ambient, nightIntensity: min(max(lighting.night, 0), 1))
    }

    // MARK: - Words

    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .followWorld: language.text("Live", "即時")
        case .dawn: language.text("Dawn", "晨曦")
        case .noon: language.text("Solar Noon", "太陽正午")
        case .dusk: language.text("Golden Hour", "黃金時刻")
        case .night: language.text("Night Lights", "夜景")
        }
    }

    /// What choosing it does, for VoiceOver.
    public func hint(in language: DisplayLanguage) -> String {
        switch self {
        case .followWorld: language.text("Uses the game's own time of day.", "用遊戲現在的時刻打光。")
        case .dawn: language.text("Low morning sun from the east, just after sunrise.", "日出後不久，晨光從東方低低照來。")
        case .noon: language.text("The sun at its highest, with short shadows.", "太陽最高，影子最短。")
        case .dusk: language.text("Warm, low light just before sunset.", "日落前的暖色斜光。")
        case .night: language.text("After dark, with street lights and windows lit.", "天黑以後，路燈和窗戶都亮著。")
        }
    }

    /// What the button says when the day does not have this light.
    public func unavailable(in language: DisplayLanguage) -> String? {
        switch self {
        case .followWorld, .dawn, .noon: nil
        case .dusk: language.text("The sun does not set here today.", "今天這裡太陽不會下山。")
        case .night: language.text("It does not get dark here today.", "今天這裡天不會黑。")
        }
    }
}

/// Decision 1414: the camera and light the photo mode was entered with,
/// and the presets chosen since. Choosing a lens frames the subject the
/// same size; choosing none, or leaving, gives the entry's lens, distance
/// and tilt back. Nothing here holds a copy of the world.
public struct PhotoComposition: Hashable, Sendable {
    /// The camera as the photo mode opened.
    public let entry: Map3DCamera
    public private(set) var lens: PhotoLensPreset?
    public private(set) var lighting: PhotoLightingOverride = .followWorld

    public init(entering camera: Map3DCamera) {
        entry = camera
    }

    /// `camera` with `lens` (``PhotoLensPreset/camera(framing:ground:)``),
    /// or, for `nil`, with the entry's lens, distance and tilt where it
    /// looks now.
    public mutating func choose(_ lens: PhotoLensPreset?, for camera: Map3DCamera, ground: (_ x: Float, _ z: Float) -> Float) -> Map3DCamera {
        self.lens = lens
        guard let lens else {
            var goal = camera
            goal.lens = entry.lens
            goal.distance = entry.distance
            goal.pitch = entry.pitch
            return goal
        }
        return lens.camera(framing: camera, ground: ground)
    }

    public mutating func choose(_ lighting: PhotoLightingOverride) {
        self.lighting = lighting
    }

    /// The camera as the photo mode ends: the entry's, on the screen as it
    /// is now (the phone may have turned); the light goes back to the game's.
    public mutating func leaving(_ camera: Map3DCamera) -> Map3DCamera {
        lens = nil
        lighting = .followWorld
        var goal = entry
        goal.viewport = camera.viewport
        return goal
    }
}
