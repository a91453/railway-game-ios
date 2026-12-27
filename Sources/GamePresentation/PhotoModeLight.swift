import GameCore

/// Decision 1310. A photo changes only the light and projection used to
/// draw a frame. No command, simulated clock, or saved camera lives here.
public struct PhotoModeLight: Equatable, Sendable {
    public enum Preset: CaseIterable, Sendable {
        case live, dawn, solarNoon, goldenHour, blueHour, custom

        public func isAvailable(on day: Map3DSunPath.Day) -> Bool {
            switch self {
            case .goldenHour, .blueHour: day.sunset != nil
            default: true
            }
        }
    }

    public enum Lens: Int, CaseIterable, Sendable {
        case native = 0, mm14 = 14, mm24 = 24, mm35 = 35, mm50 = 50, mm85 = 85, mm135 = 135, mm200 = 200
    }

    public var preset: Preset
    /// No selection preserves the current camera, including a cab's wider lens.
    public var lens: Lens?
    public var customMinute: Int
    /// Decision 1605: render style borrowed for the frame (``Map3DPhotoRenderStyle/standard`` by default).
    public var style: Map3DPhotoRenderStyle
    /// Decision 1605: isometric ink parameters when `style == .isometricInk`.
    public var inkConfig: Map3DIsometricInkConfig
    /// Decision 2315: how much brighter or darker the frame is drawn.
    public var exposure: PhotoExposureBias

    public init(
        preset: Preset = .live,
        lens: Lens? = nil,
        customMinute: Int = 0,
        style: Map3DPhotoRenderStyle = .standard,
        inkConfig: Map3DIsometricInkConfig = .standard,
        exposure: PhotoExposureBias = .zero
    ) {
        self.preset = preset
        self.lens = lens
        self.customMinute = customMinute
        self.style = style
        self.inkConfig = inkConfig
        self.exposure = exposure
    }

    /// Both Live and a sunset that disappeared as the day changed keep
    /// the exact game second. Other choices wrap within the same local date.
    public func time(at live: GameTime, on day: Map3DSunPath.Day) -> GameTime {
        let minute: Int
        switch preset {
        case .live: return live
        case .custom: minute = customMinute
        case .dawn: minute = day.sunrise.map { Int($0.rounded()) + 20 } ?? 7 * 60
        case .solarNoon: minute = Int(day.noon.rounded())
        case .goldenHour, .blueHour:
            guard let sunset = day.sunset else { return live }
            minute = Int(sunset.rounded()) + (preset == .goldenHour ? -25 : 55)
        }
        let remainder = Int64(minute) % GameTime.minutesPerDay
        let wrapped = remainder < 0 ? remainder + GameTime.minutesPerDay : remainder
        return GameTime(minutes: live.minute - Int64(live.minuteOfDay) + wrapped)
    }

    /// Only the renderer gets this light. Live passes its own lighting
    /// through unchanged, even if the game advances between two frames.
    /// The light before ``exposure``, which ``Frame`` adds as it lends it,
    /// so that it brightens the live light too and is never added twice.
    public func lighting(at live: GameTime, place: Map3DSunPlace, on day: Map3DSunPath.Day) -> Map3DLighting? {
        guard preset != .live, preset.isAvailable(on: day) else { return nil }
        return Map3DLighting(at: time(at: live, on: day), place: place)
    }

    /// The renderer reads the light first, then moves the camera (possibly
    /// following a train) before projecting. Save each value at its own
    /// point of use so the next flight or gesture never inherits a preview.
    public struct Frame: Sendable {
        private var light: (live: Map3DLighting, preview: Map3DLighting)?
        private var originalLens: Float?
        private var previewLens: Float?
        private var renderStyle: (live: Map3DPhotoRenderStyle, preview: Map3DPhotoRenderStyle)?
        private var inkConfig: (live: Map3DIsometricInkConfig, preview: Map3DIsometricInkConfig)?

        public init() {}

        public mutating func apply(_ preview: Map3DLighting, to lighting: inout Map3DLighting) {
            apply(preview, exposure: .zero, to: &lighting)
        }

        /// Decision 2315: `preview`, or for `nil` the live light, as
        /// `exposure` draws it, in the live light's own weather.
        public mutating func apply(_ preview: Map3DLighting?, exposure: PhotoExposureBias, to lighting: inout Map3DLighting) {
            let live = light?.live ?? lighting
            var photo = preview ?? live
            photo.weather = lighting.weather
            photo = exposure.exposed(photo)
            light = (live, photo)
            lighting = photo
        }

        public mutating func apply(_ lens: Lens, to camera: inout Map3DCamera) {
            if previewLens == nil { originalLens = camera.lens }
            previewLens = Map3DCamera.fieldOfView(for: lens)
            camera.lens = previewLens
        }

        /// Decision 1605: borrows the photo render style for one frame.
        public mutating func apply(
            _ preview: Map3DPhotoRenderStyle,
            inkConfig previewInk: Map3DIsometricInkConfig = .standard,
            to style: inout Map3DPhotoRenderStyle,
            inkConfig currentInk: inout Map3DIsometricInkConfig
        ) {
            renderStyle = (renderStyle?.live ?? style, preview)
            inkConfig = (inkConfig?.live ?? currentInk, previewInk)
            style = preview
            currentInk = previewInk
        }

        /// A new live update can arrive before the display callbacks end.
        /// Give back only the values that are still ours.
        public func restore(camera: inout Map3DCamera, lighting: inout Map3DLighting) {
            if let previewLens, camera.lens == previewLens { camera.lens = originalLens }
            if let light, lighting == light.preview { lighting = light.live }
        }

        /// Decision 1605: restores camera, lighting and photo render style at the end of a frame.
        public func restore(
            camera: inout Map3DCamera,
            lighting: inout Map3DLighting,
            style: inout Map3DPhotoRenderStyle,
            inkConfig currentInk: inout Map3DIsometricInkConfig
        ) {
            restore(camera: &camera, lighting: &lighting)
            if let renderStyle, style == renderStyle.preview { style = renderStyle.live }
            if let inkConfig, currentInk == inkConfig.preview { currentInk = inkConfig.live }
        }
    }
}
