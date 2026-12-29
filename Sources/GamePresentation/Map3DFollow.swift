import Foundation
import GameCore

// Parts of this file are translated from Mini Tokyo 3D
// (https://github.com/nagix/mini-tokyo-3d, commit 220adf8, `src/map.js`
// `_jumpTo`, `updateTrackingParams` and `startViewAnimation`), used under
// the MIT License:
//
// The MIT License (MIT)
//
// Copyright (c) 2019-2026 Akihiko Kusanagi
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in
// all copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
// THE SOFTWARE.

/// Decision 333: the 3D map's camera following a train, from behind it.
/// Mini Tokyo 3D's tracking modes `back` and `topback` (`_jumpTo`): the
/// camera looks at the train, faces the way it runs and turns after it a
/// little each frame, tilted 85° from straight down from behind, or 60°
/// from above behind. Only view state: the 3D map keeps one while the
/// session follows a train (``GameSession/followedTrainID``).
public struct Map3DFollow: Hashable, Sendable {
    /// Where the camera stands.
    public enum View: String, CaseIterable, Hashable, Sendable {
        /// Low behind the train (`back`).
        case back
        /// Above and behind it (`topback`).
        case aboveBack
        /// Decision 337: from the cab, looking ahead down the line (the
        /// owner's OpenWorld reference's `railDriverPose`).
        case cab
        /// Decision 578: sitting in a car by its window, a passenger's eye
        /// level, looking out at the side (the left, the side clear of the
        /// other track where trains keep left).
        case window
        /// Decision 403 (續): beside the train, moving along with it, the
        /// whole of it in view (the owner's OpenWorld reference's watch
        /// view, `maglev-view.js` `applyCamera`).
        case side
        /// Decision 403 (續): standing on the platform of the stop ahead,
        /// watching the train come in (``Lookout``).
        case station

        /// The tilt from straight down, in radians: Mini Tokyo 3D's pitch,
        /// 85° and 60°. Beside the train and from the station, the camera
        /// looks at the train from where it stands, and this is only where
        /// it starts: beside, the reference's 10 m up for 36.7 m across
        /// and back; from the station, level.
        public var tilt: Float {
            switch self {
            case .back: 85 * .pi / 180
            case .aboveBack: 60 * .pi / 180
            case .cab: .pi / 2 - Map3DFollow.cabLookDown
            case .window: .pi / 2 - Map3DFollow.windowLookDown
            case .side: atan2f(Map3DFollow.sideAway, Map3DFollow.sideUp)
            case .station: .pi / 2
            }
        }

        public func text(in language: DisplayLanguage) -> String {
            switch self {
            case .back: language.text("Behind", "後方")
            case .aboveBack: language.text("Above", "上後方")
            case .cab: language.text("Cab", "駕駛室")
            case .window: language.text("Window", "車窗")
            case .side: language.text("Side", "旁邊")
            case .station: language.text("Station", "從車站看")
            }
        }

        /// What the button does, for VoiceOver.
        public func hint(in language: DisplayLanguage) -> String {
            switch self {
            case .back: language.text("Follows the train from behind.", "從列車後方跟著看。")
            case .aboveBack: language.text("Follows the train from above and behind.", "從列車後上方跟著看。")
            case .cab: language.text("Looks ahead from the driver's seat.", "從駕駛座看前方。")
            case .window: language.text("Sits in a car and looks out of the window.", "坐在車廂裡看窗外。")
            case .side: language.text("Moves alongside the train, showing all of it.", "在列車旁邊一起移動，看得到整列。")
            case .station: language.text("Watches the train arrive from the platform of its next stop.", "站在下一站的月台，看列車進站。")
            }
        }

        /// Decision 585 PR-4 (FERRYFOLLOW): the button's name on a boat's
        /// follow bar (``Map3DFollow/ferryViews``).
        public func ferryText(in language: DisplayLanguage) -> String {
            switch self {
            case .cab: language.text("Bridge", "駕駛台")
            case .window: language.text("Window", "船艙窗")
            default: text(in: language)
            }
        }

        /// What a boat's button does, for VoiceOver.
        public func ferryHint(in language: DisplayLanguage) -> String {
            switch self {
            case .cab: language.text("Looks ahead from the bridge.", "從駕駛台看前方。")
            case .window: language.text("Sits in the cabin and looks out of the window.", "坐在船艙裡看窗外。")
            case .side: language.text("Moves alongside the boat, showing all of it.", "在船旁邊一起移動，看得到整艘船。")
            default: language.text("Follows the boat from above and behind.", "從船的後上方跟著看。")
            }
        }
    }

    /// Decision 1142 (FOLLOW-WINDOW-SIDE): the side of a train the window
    /// view looks out of. The player taps the window button again to look
    /// out of the other side (the sea on one, the mountains on the other).
    public enum WindowSide: String, CaseIterable, Hashable, Sendable {
        case left
        case right

        /// Where the app keeps the side last chosen.
        public static let storageKey = "map3DFollowWindowSide"

        public var other: WindowSide { self == .left ? .right : .left }

        /// The window button's name while the window view is chosen.
        public func text(in language: DisplayLanguage) -> String {
            switch self {
            case .left: language.text("Left Window", "左車窗")
            case .right: language.text("Right Window", "右車窗")
            }
        }

        /// What the window button does while it is chosen, for VoiceOver.
        public func hint(in language: DisplayLanguage) -> String {
            switch self {
            case .left: language.text("Looking out of the left window. Tap again for the right.", "正在看左側窗外。再點一次換右側。")
            case .right: language.text("Looking out of the right window. Tap again for the left.", "正在看右側窗外。再點一次換左側。")
            }
        }

        /// The drive menu's item that turns to the other side.
        public func switchText(in language: DisplayLanguage) -> String {
            switch self {
            case .left: language.text("Look Out of the Right Window", "改看右車窗")
            case .right: language.text("Look Out of the Left Window", "改看左車窗")
            }
        }
    }

    /// Decision 403 (續): where the station view stands: on a platform of
    /// the stop the train runs to (or stands at, or has just left), at a
    /// person's eye over it.
    public struct Lookout: Hashable, Sendable {
        public let station: StationID
        /// The eye, in the scene's space.
        public let eye: Map3DPoint
        /// Whether the train has left this stop (and is still near it).
        public let left: Bool

        public init(station: StationID, eye: Map3DPoint, left: Bool = false) {
            self.station = station
            self.eye = eye
            self.left = left
        }
    }

    /// Decision 400 (FOLLOWBUS): what the camera follows. A train, or a bus
    /// of a player's bus route; the camera reads either through a
    /// ``Pose``, so another vehicle (a cable car's cabin) joins by making
    /// one.
    public enum Subject: Hashable, Sendable {
        case train(TrainID)
        case bus(BusID)
        /// Decision 583 (CABLEFOLLOW): a cabin of a player's cable car.
        case cabin(CabinID)
        /// Decision 585 PR-4 (FERRYFOLLOW): a boat of a player's ferry.
        case ferry(FerryBoatID)
        /// Decision 606 (IDLEREAL): a real timetable's train, which only
        /// the idle mode follows.
        case realTrain(RealTrainID)
        /// Decision 702 (FOLLOW-AIR): an aircraft landing, leaving or
        /// taxiing at an airport.
        case aircraft(Map3DAircraft.FlightID)
    }

    /// Where a followed vehicle is and which way it faces, in the scene's
    /// space: what the camera needs of it, for any vehicle. A train's is
    /// its ``Map3DTrains/Head``'s (``Map3DTrains/Head/pose``); a bus's
    /// comes from ``Map3DBuses/pose(of:second:)``.
    public struct Pose: Equatable, Sendable {
        /// The way the front faces, level, one metre long.
        public var forward: Map3DPoint
        /// The front of the vehicle on its way (the rail, the road), where
        /// the cab view looks out from.
        public var nose: Map3DPoint
        /// The way under the vehicle, where the following camera looks.
        public var rail: Map3DPoint
        /// The middle of the vehicle on the way, and how long it runs in
        /// metres, for the view from beside it.
        public var middle: Map3DPoint?
        public var length: Float
        /// The drawn ground at ``nose`` the camera stays over (a tunnel, a
        /// cutting); `nil` off the player's track.
        public var ground: Float?
        public var inTunnel: Bool
        /// How high the driver's eye is over ``nose``'s way; `nil` for the
        /// train's (``Map3DFollow/cabEyeHeight``).
        public var eyeHeight: Float?
        /// Decision 585 PR-4: how far under level the cab view looks, in
        /// radians; `nil` for the train's (``Map3DFollow/cabLookDown``).
        public var cabLookDown: Float?
        /// How tall the body stands over the way, which the side view
        /// looks at the middle of.
        public var bodyHeight: Float
        /// Decision 583: the window view's eye, when it is not a train's
        /// (``Map3DFollow/windowEyeAcross``, ``Map3DFollow/windowEyeHeight``
        /// over ``middle``, ``Map3DFollow/windowLookDown``): a cabin's seat.
        public var window: Window?
        /// Decision 1096 (`REF-FOLLOW-FRAMING-PORTAL`): drawn forward speed
        /// in metres a second (0 standing), used to blend forward leading
        /// headroom smoothly without jumping when starting or stopping.
        public var speed: Float
        /// Decision 1186 (`TRAIN-SIM-3D-CAB`): interior 3D cab variant for trains
        /// (player trains and real trains); `nil` for non-train vehicles (bus,
        /// cable car, ferry, aircraft) so cab view stays unobstructed.
        public var cabVariant: Map3DCabVariant?
        /// Decision 1210: signed local track curvature in radians per metre
        /// (positive when curving clockwise / right); `nil` lets ``Map3DFollow``
        /// infer curve rate from frame-to-frame heading change.
        public var curvature: Float?
        /// Decision 1210: when `true`, follow heading locks immediately onto the
        /// vehicle's travel direction (`share = 1`) instead of easing, eliminating
        /// lag during high-speed aircraft take-off and landing phases.
        public var tightFollow: Bool
        /// Decision 1954: how far under level the view from behind looks, in
        /// radians; `nil` for the view's own tilt (``View/tilt``). An
        /// aircraft high up is looked at from further above
        /// (``Map3DAircraft/lookDown(atHeight:)``), so the city under it
        /// stays in the view.
        public var lookDown: Float?
        /// Decision 1954: ``Map3DCamera/skyReach`` while this is followed.
        public var skyReach: Float
        /// Decision 1954: the camera set outright, whatever the view: a
        /// vehicle that places its own (``SantaSleighDrone``).
        public var rig: Rig?
        /// Decision 1966: the fastest this train runs, metres a second, for
        /// how fast its speed feels (``Map3DSpeedSense/blended(speed:maxSpeed:from:)``);
        /// `nil` where it is not known.
        public var maxSpeed: Float? = nil
        /// Decision 2258: the train's cars, front to back, and its seats,
        /// for a seat in one of them (``Map3DFollow/windowSeat``); empty
        /// and `nil` for any other vehicle.
        public var cars: [Car] = []
        public var seats: Map3DWindowSeatConsist? = nil

        /// Decision 2258: one car on the rail: its two ends, and the drawn
        /// ground over its middle.
        public struct Car: Equatable, Sendable {
            public var front: Map3DPoint
            public var back: Map3DPoint
            public var ground: Float?
            public var inTunnel: Bool
            /// Decision 2349: how it leans with the track of a curve,
            /// looking to its front; `nil` standing level.
            public var lean: Map3DTrackCant.Pose?

            public init(front: Map3DPoint, back: Map3DPoint, ground: Float? = nil, inTunnel: Bool = false, lean: Map3DTrackCant.Pose? = nil) {
                self.front = front
                self.back = back
                self.ground = ground
                self.inTunnel = inTunnel
                self.lean = lean
            }

            /// Decision 2349: from its middle on the rail to a place `across`
            /// out to `out` (level, square to it) and `height` over the
            /// rail, moved as the car leans, so an eye just outside its side
            /// stays there.
            static func place(across: Float, to out: Map3DPoint, height: Float, facing way: Map3DPoint, lean: Map3DTrackCant.Pose?) -> Map3DPoint {
                guard let lean, let right = Map3DPoint(-way.z, 0, way.x).normalized else { return out * across + Map3DPoint(0, height, 0) }
                let side: Float = out.dot(right) < 0 ? -1 : 1
                let to = lean.placing(Map3DTrackCant.CrossSection(lateral: Double(side * across), height: Double(height)))
                return right * Float(to.lateral) + Map3DPoint(0, Float(to.height), 0)
            }
        }

        /// Decision 1954: a camera a vehicle places itself: `offset` from
        /// `anchor`, facing `heading`, `lookDown` under level, through
        /// `lens`. A pinch moves it along `offset` when it `zooms`.
        public struct Rig: Equatable, Sendable {
            public var anchor: Map3DPoint
            public var offset: Map3DPoint
            /// Radians clockwise from north.
            public var heading: Float
            public var lookDown: Float
            public var lens: Float
            public var zooms: Bool

            public init(anchor: Map3DPoint, offset: Map3DPoint, heading: Float, lookDown: Float, lens: Float, zooms: Bool) {
                self.anchor = anchor
                self.offset = offset
                self.heading = heading
                self.lookDown = lookDown
                self.lens = lens
                self.zooms = zooms
            }
        }

        /// Decision 583: where the window view sits in a vehicle.
        public struct Window: Equatable, Sendable {
            /// Out from the middle line, to the left.
            public var across: Float
            /// Over ``Pose/middle``.
            public var height: Float
            /// Under level, in radians.
            public var lookDown: Float
            /// Decision 702: ahead of ``Pose/middle``, along the way the
            /// vehicle faces (an aircraft's seat ahead of its wing).
            public var ahead: Float

            public init(across: Float, height: Float, lookDown: Float, ahead: Float = 0) {
                self.across = across
                self.height = height
                self.lookDown = lookDown
                self.ahead = ahead
            }
        }

        public init(forward: Map3DPoint, nose: Map3DPoint, rail: Map3DPoint, middle: Map3DPoint? = nil, length: Float = 0,
                    ground: Float? = nil, inTunnel: Bool = false, eyeHeight: Float? = nil,
                    bodyHeight: Float = Map3DTrains.carHeight, window: Window? = nil, cabLookDown: Float? = nil,
                    speed: Float = 0, cabVariant: Map3DCabVariant? = nil, curvature: Float? = nil, tightFollow: Bool = false,
                    lookDown: Float? = nil, skyReach: Float = 0, rig: Rig? = nil, maxSpeed: Float? = nil,
                    cars: [Car] = [], seats: Map3DWindowSeatConsist? = nil) {
            self.maxSpeed = maxSpeed
            self.cars = cars
            self.seats = seats
            self.lookDown = lookDown
            self.skyReach = skyReach
            self.rig = rig
            self.cabLookDown = cabLookDown
            self.bodyHeight = bodyHeight
            self.window = window
            self.forward = forward
            self.nose = nose
            self.rail = rail
            self.middle = middle
            self.length = length
            self.ground = ground
            self.inTunnel = inTunnel
            self.eyeHeight = eyeHeight
            self.speed = speed
            self.cabVariant = cabVariant
            self.curvature = curvature
            self.tightFollow = tightFollow
        }
    }

    public let subject: Subject
    /// The train followed; `nil` when it is a bus.
    public var train: TrainID? {
        if case .train(let id) = subject { id } else { nil }
    }
    /// The bus followed; `nil` when it is a train.
    public var bus: BusID? {
        if case .bus(let id) = subject { id } else { nil }
    }
    /// Decision 583: the cabin followed; `nil` for a train or a bus.
    public var cabin: CabinID? {
        if case .cabin(let id) = subject { id } else { nil }
    }
    /// Decision 585 PR-4: the ferry boat followed; `nil` for the others.
    public var ferry: FerryBoatID? {
        if case .ferry(let id) = subject { id } else { nil }
    }
    /// Decision 606: the real train followed; `nil` for the others.
    public var realTrain: RealTrainID? {
        if case .realTrain(let id) = subject { id } else { nil }
    }
    /// Decision 702: the flight whose aircraft is followed; `nil` for the
    /// others.
    public var aircraft: Map3DAircraft.FlightID? {
        if case .aircraft(let id) = subject { id } else { nil }
    }
    public var view: View
    /// Decision 1142 (FOLLOW-WINDOW-SIDE): which side of a train the
    /// window view looks out of; the left by default (decision 578).
    public var windowSide: WindowSide = .left
    /// Decision 2258: the seat of a train the window view looks out from,
    /// in its own car, turned with that car through a curve; `nil` looks
    /// out of the middle of the train on ``windowSide``, as before.
    public var windowSeat: Map3DPassengerWindowSeatSelection? = nil
    /// Decision 1966: a train's cab view from low over the rails
    /// (``lowCabEyeHeight``) rather than the driver's seat; no other view
    /// and no other vehicle heeds it (``standsLow``).
    public var lowCab: Bool = false
    /// Decision 403 (續): where the station view stands; `nil` follows
    /// from behind instead.
    public var lookout: Lookout?
    /// How far the camera stands, as a share of ``distance(viewportHeight:)``:
    /// a pinch while following moves it in or out.
    public var scale: Float = 1
    /// Decision 710: the distance of this one look from beside, in
    /// ``scale``'s place while it lasts (the pinch's distance is kept for
    /// after); `nil` for the view's own.
    public var lookScale: Float?

    public init(train: TrainID, view: View = .back) {
        subject = .train(train)
        self.view = view
    }

    /// Decision 400 (FOLLOWBUS): following a bus. It has no platform to
    /// watch from, so its ``View/station`` is from behind.
    public init(bus: BusID, view: View = .back) {
        subject = .bus(bus)
        self.view = view
    }

    /// Decision 606 (IDLEREAL): following a real timetable's train, from
    /// one of ``realTrainViews`` (another view is taken as from beside
    /// it): it has no stop of the player's to watch from.
    public init(realTrain: RealTrainID, view: View = .side) {
        subject = .realTrain(realTrain)
        self.view = Self.realTrainViews.contains(view) ? view : .side
    }

    /// Decision 606: the views of a real train: beside it, behind it,
    /// above behind it and from its cab.
    public static let realTrainViews: [View] = [.side, .back, .aboveBack, .cab]

    /// Decision 583 (CABLEFOLLOW): following a cabin of a cable car, from
    /// one of ``cabinViews`` (another view is taken as the nearest of
    /// them, ``cabinView(_:)``). A cabin is two metres long against a
    /// train's hundred, so the camera starts at ``cabinScale`` of the
    /// train's distance.
    public init(cabin: CabinID, view: View = .aboveBack) {
        subject = .cabin(cabin)
        self.view = Self.cabinView(view)
        scale = Self.cabinScale
    }

    /// Decision 583: the views of a cabin: from its window, from above
    /// behind it, from beside it. A cabin has no driver, and the station
    /// view's platform is a train's.
    public static let cabinViews: [View] = [.window, .aboveBack, .side]

    /// The cabin view nearest `view`: the window for the cab, from above
    /// behind for behind and the station.
    public static func cabinView(_ view: View) -> View {
        switch view {
        case .window, .cab: .window
        case .side: .side
        case .back, .aboveBack, .station: .aboveBack
        }
    }

    /// Decision 583: how close the camera starts to a cabin, of the
    /// train's distance: 0.5, so a cabin some 2 m tall shows as large as
    /// the rope round it lets.
    public static let cabinScale: Float = 0.5

    /// Decision 585 PR-4 (FERRYFOLLOW): following a boat of a ferry route,
    /// from one of ``ferryViews`` (another view is taken as the nearest of
    /// them, ``ferryView(_:)``). A boat is 18 to 25 m long, so the camera
    /// starts at ``ferryScale`` of the train's distance.
    public init(ferry: FerryBoatID, view: View = .aboveBack) {
        subject = .ferry(ferry)
        self.view = Self.ferryView(view)
        scale = Self.ferryScale
    }

    /// Decision 585 PR-4: the views of a boat: from its bridge, from its
    /// cabin's window, from above behind it, from beside it. A boat has
    /// no platform for the station view, and from behind low it is all
    /// stern.
    public static let ferryViews: [View] = [.cab, .window, .aboveBack, .side]

    /// The boat view nearest `view`: from above behind for behind and the
    /// station.
    public static func ferryView(_ view: View) -> View {
        switch view {
        case .cab: .cab
        case .window: .window
        case .side: .side
        case .back, .aboveBack, .station: .aboveBack
        }
    }

    /// Decision 585 PR-4: how close the camera starts to a boat, of the
    /// train's distance (no nearer than ``Map3DCamera/nearest``).
    public static let ferryScale: Float = 0.5

    /// Decision 702 (FOLLOW-AIR): following an aircraft `length` metres
    /// long, from one of ``aircraftViews`` (another view is taken as the
    /// nearest of them, ``aircraftView(_:)``). The camera starts as far
    /// off as shows all of it from behind: ``aircraftScale(length:)`` of
    /// the train's distance.
    public init(aircraft: Map3DAircraft.FlightID, view: View = .back, length: Float) {
        subject = .aircraft(aircraft)
        self.view = Self.aircraftView(view)
        scale = Self.aircraftScale(length: length)
    }

    /// Decision 702: the views of an aircraft: from behind it, from
    /// beside it, from a window of its cabin. Its flight deck is not one
    /// (its nose is all the view from there), and it has no platform.
    public static let aircraftViews: [View] = [.back, .side, .window]

    /// The aircraft view nearest `view`: the window for the cab, from
    /// behind for above behind and the station.
    public static func aircraftView(_ view: View) -> View {
        switch view {
        case .window, .cab: .window
        case .side: .side
        case .back, .aboveBack, .station: .back
        }
    }

    /// Decision 702: how far the camera starts from an aircraft `length`
    /// metres long, of the train's distance: some 2.3 times its length on
    /// a phone held on its side (where the train's distance is about
    /// 60 m), so its wings, about as wide as it is long, take a quarter
    /// of the view from behind: a seventy-seater's 1, a narrow-bodied
    /// jet's 1.7, a wide-bodied jet's 2.6; no nearer than the map's
    /// nearest (``Map3DCamera/nearest``), which a nineteen-seater is at.
    public static func aircraftScale(length: Float) -> Float {
        min(max(length / 26, scales.lowerBound), 3)
    }

    /// The nearest and farthest a pinch takes ``scale``.
    public static let scales: ClosedRange<Float> = 0.4...4

    /// The follow camera `factor` times closer (more than 1 comes in).
    public func zoomed(by factor: Float) -> Map3DFollow {
        guard factor > 0, factor.isFinite else { return self }
        var follow = self
        follow.scale = min(max(scale / factor, Self.scales.lowerBound), Self.scales.upperBound)
        return follow
    }

    /// Mini Tokyo 3D's map in metres on the ground a pixel at both views'
    /// zoom: zoom 18.5 at Tokyo Station (35.6814° N, its default centre),
    /// Mapbox's 512-pixel tiles, 2π × 6,378,137 m × cos(latitude) /
    /// (512 × 2^18.5): about 0.171 m.
    ///
    /// Its trains are drawn bigger the farther out the map is
    /// (`getScale`: 2^(14 − zoom) between zooms 13 and 19), so at the
    /// above-behind view's zoom 15 a train fills the screen as it does at
    /// 18.5. The game's trains are their real size, so both views stand as
    /// far from the train, and the train looks the same size in both, as
    /// there; only the tilt differs.
    public static let metresPerPoint: Float = {
        let latitude = 35.6814 * Double.pi / 180
        return Float(2 * Double.pi * 6_378_137 * cos(latitude) / (512 * pow(2, 18.5)))
    }()

    /// How far the camera stands from the train in a view `height` points
    /// tall: so the ground at the train is ``metresPerPoint`` a point.
    public static func distance(viewportHeight height: Float) -> Float {
        metresPerPoint * max(height, 1) / (2 * tanf(Map3DCamera.fieldOfView / 2))
    }

    /// Mini Tokyo 3D turns the camera 2 % of the way to the train's heading
    /// each frame at 60 frames a second (`bearingFactor: .02`), and on a
    /// slower screen as far as the frames it missed would have
    /// (`1 − (1 − factor)^frameRateFactor`; decision 2421: at most four
    /// frames, not Mini Tokyo 3D's two, so at 15 to 30 frames a second a
    /// curve turns the view as fast as at 60).
    public static let headingShareAFrame: Float = 0.02

    /// The share of the way to the train's heading the camera turns in
    /// `elapsed` seconds.
    public static func headingShare(elapsed seconds: Double) -> Float {
        let frames = min(max(seconds.isFinite ? seconds : 0, 0) * 60, 4)
        return 1 - powf(1 - headingShareAFrame, Float(frames))
    }

    /// The way `forward` (level) faces, in radians clockwise from north,
    /// as ``Map3DCamera/heading`` counts it.
    public static func heading(of forward: Map3DPoint) -> Float {
        atan2f(forward.x, -forward.z)
    }

    /// Decision 337: the cab view, after the owner's OpenWorld reference
    /// (`OpenWorld/reference_snapshot/play/src/game/rail-camera-pose.js`
    /// `railDriverPose`, `world/train-model-specs.js`, `game/maglev-view.js`
    /// `applyCamera`). The eye rides fixed to the front car (turned with it
    /// at once, no easing), looking down the line `driverLook`
    /// [0, −0.04, 2]: 1.15° under level.
    public static let cabLookDown: Float = atanf(0.04 / 2)
    /// The reference's lens seated in a train, 68° top to bottom.
    public static let cabLens: Float = 68 * .pi / 180
    /// The eye over the rail: the reference's `driverEye` stands 0.04 m
    /// under the car body's middle (台鐵 −0.04, 高鐵 +0.05); the game's
    /// body runs from 0.3 m over the rail to ``Map3DTrains/carHeight``.
    public static let cabEyeHeight: Float = 0.3 + (Map3DTrains.carHeight - 0.3) / 2 - 0.04
    /// How far ahead of the train's nose the eye stands. The reference
    /// puts it in the cab (台鐵 2 m behind the nose) and hides that car's
    /// body for a cab inside; the game's cars are closed boxes with no
    /// inside, so the eye stands just in front of the windscreen.
    public static let cabLead: Float = 0.6

    /// Decision 578: the window view. The eye of a seated passenger, 2 m
    /// over the rail (a floor 1.1 m up and the eye 0.9 m over it), at the
    /// middle of the train, and as far out from its middle line as the
    /// body's side and its livery stripe (``Map3DTrains/carWidth`` and
    /// 0.04 m, then 0.1 m): the car's own side stands behind the near
    /// plane (1.2 m or more, ``Map3DCamera/depthRange``), so the shell does
    /// not cover the view and nothing is left out of the drawing. Looking
    /// level across the line, a little down; the lens is the cab's.
    public static let windowEyeHeight: Float = 2
    public static let windowEyeAcross: Float = Map3DTrains.carWidth / 2 + 0.04 + 0.1
    public static let windowLookDown: Float = 2 * .pi / 180

    /// Decision 578: how far ahead, along the run, the stop the station view
    /// watches from can be for the view to be offered, in metres: twice
    /// the scene's reach (``Map3DScene/reach``). Further off, the train is
    /// not followed to a platform whose chunks (around it, as far as
    /// ``Map3DStreaming/stationRadius``) the streaming has not built, and
    /// the option waits until the stop is near enough.
    public static let stationReach: Double = 2 * Map3DScene.reach

    /// Whether the station view is offered with `remaining` metres of run
    /// to the stop it watches (`nil`: not on the run, or unknown).
    public static func stationViewIsOffered(remainingMetres remaining: Double?) -> Bool {
        guard let remaining else { return true }
        return remaining <= stationReach
    }

    /// What the station button says while the stop is too far.
    public static func stationTooFarText(in language: DisplayLanguage) -> String {
        language.text("The next stop is too far.", "下一站太遠。")
    }

    /// Decision 403 (續): the view beside the train, after the owner's
    /// OpenWorld reference's watch view
    /// (`OpenWorld/reference_snapshot/play/src/game/maglev-view.js`
    /// `applyCamera`, a train watched but not ridden): the eye 33 m out to
    /// the train's left, 16 m back and 10 m up from the middle of its cars,
    /// looking at it, through a 58° lens; all of it times the train's
    /// length over the reference's one car (27.75 m, at least 1) and, on a
    /// screen narrower than 0.92 wide to 1 tall, by as much (at most 2.3,
    /// for 0.4). Left: the side clear of the other track where trains keep
    /// left, as Taiwan's railways do.
    public static let sideAcross: Float = 33
    public static let sideBack: Float = 16
    public static let sideUp: Float = 10
    /// The reference's one car, the length the offsets are for.
    public static let sideTrainLength: Float = 27.75
    /// The reference's watch lens, 58° top to bottom, beside the train and
    /// from the station.
    public static let watchLens: Float = 58 * .pi / 180
    /// How far out the eye stands, level, from the middle of the cars.
    static var sideAway: Float { (sideAcross * sideAcross + sideBack * sideBack).squareRoot() }
    /// How far right of the train's heading the camera beside it faces.
    public static let sideBearing: Float = atan2f(sideAcross, sideBack)

    /// The offsets' scale for a train `length` metres long seen in `viewport`.
    public static func sideScale(length: Float, viewport: (width: Float, height: Float)) -> Float {
        let aspect = max(viewport.width, 1) / max(viewport.height, 1)
        let narrow = max(1, 0.92 / max(0.4, aspect))
        return narrow * max(1, length / sideTrainLength)
    }

    /// Decision 403 (續): the eye on the station's platform: a person's
    /// 1.6 m over its top (``Map3DScene/Builder/platformHeight``, 1.15 m
    /// over the rail), and as far beside the rail as the platform's middle
    /// (its edge 1.6 m out and half its 3.2 m).
    public static let stationEyeHeight: Float = 1.15 + 1.6
    public static let stationEyeAcross: Float = 1.6 + 3.2 / 2
    /// How far past the stop it left the station view stays there: the
    /// train's length and as much again, so its last car is seen leaving.
    public static func stationLingerMetres(trainLength: Int64) -> Int64 { 2 * max(trainLength, 0) / WorldCoordinate.unitsPerMetre + 100 }

    /// The camera at `eye` looking at `target`, through `lens`: as close
    /// as ``Map3DCamera/nearest`` lets it, the target farther along the
    /// same look when it is nearer.
    static func camera(at eye: Map3DPoint, looking target: Map3DPoint, lens: Float, from camera: Map3DCamera) -> Map3DCamera {
        var next = camera
        let look = target - eye
        let level = Map3DPoint(look.x, 0, look.z).length
        guard let way = look.normalized, level > 0.001 else { return camera }
        next.heading = heading(of: look)
        next.pitch = atan2f(level, -look.y)
        next.lens = lens
        next.distance = min(max(look.length, Map3DCamera.nearest), Map3DCamera.farthest)
        next.target = eye + way * next.distance
        return next
    }

    /// Decision 1954: the camera a vehicle places itself (``Pose/Rig``),
    /// `scale` times as far from it, with a level horizon.
    static func camera(on rig: Pose.Rig, scale: Float, from camera: Map3DCamera) -> Map3DCamera {
        var next = camera
        next.heading = rig.heading
        let tilt = .pi / 2 - rig.lookDown
        next.pitch = tilt
        next.lens = rig.lens
        next.roll = 0
        // An upright view shows less to its sides: from further off.
        let view = camera.viewport
        let narrow = rig.zooms && view.width > 0 && view.height > view.width ? min(view.height / view.width, 2) : 1
        let offset = rig.offset * (scale * narrow)
        next.distance = min(max(offset.length, Map3DCamera.nearest), Map3DCamera.farthest)
        let eye = rig.anchor + offset
        next.target = eye + next.forward * (next.distance * sinf(tilt)) - Map3DPoint(0, next.distance * cosf(tilt), 0)
        return next
    }

    /// Decision 2258: the car ``windowSeat`` is in and the seat's place in
    /// it; `nil` with no seat picked, for another vehicle, and before the
    /// train's cars are drawn.
    func seatRide(in head: Pose) -> (car: Pose.Car, place: Map3DWindowSeatConsist.Place)? {
        guard let windowSeat, train != nil, let seats = head.seats, !head.cars.isEmpty else { return nil }
        let place = seats.place(of: windowSeat)
        return (head.cars[min(place.car, head.cars.count - 1)], place)
    }

    /// Decision 2258: the window view from a seat: along its own car's rails
    /// and square to them, not to the train's front, so on a curve the eye
    /// stays at that car's side. Over the ground at that car.
    static func camera(in ride: (car: Pose.Car, place: Map3DWindowSeatConsist.Place), from camera: Map3DCamera, reduceMotion: Bool = false) -> Map3DCamera {
        let (car, place) = ride
        let along = car.front - car.back
        guard let way = along.normalized, let level = Map3DPoint(along.x, 0, along.z).normalized else { return camera }
        var next = camera
        let out = Map3DPoint(level.z, 0, -level.x) * (place.side == .left ? 1 : -1)
        let tilt = .pi / 2 - place.lookDown - cantLookDown(car.lean, toLeft: place.side == .left, reduceMotion: reduceMotion)
        next.heading = heading(of: out)
        next.pitch = tilt
        next.lens = cabLens
        next.distance = Map3DCamera.nearest
        next.roll = 0
        // A car drawn shorter than its seats were laid out for keeps them
        // off its ends.
        let most = max(0, along.length / 2 - Float(Map3DPassengerWindowSeatRegistry.endClearanceGuardMm) / 1_000)
        var eye = (car.front + car.back) * 0.5 + way * min(max(place.ahead, -most), most)
        eye = eye + Pose.Car.place(across: place.across, to: out, height: place.height, facing: along, lean: car.lean)
        if let ground = car.ground, !car.inTunnel { eye.y = max(eye.y, ground + place.height) }
        next.target = eye + next.forward * (next.distance * sinf(tilt)) - Map3DPoint(0, next.distance * cosf(tilt), 0)
        return next
    }

    /// Decision 1976: whether the marker posts beside the followed train's
    /// track (decision 1971) are worked out: only from its cab, the one view
    /// they are drawn from, and never with Reduce Motion.
    public func wantsMarkerPosts(reduceMotion: Bool) -> Bool { view == .cab && isOnRails && !reduceMotion }

    /// The camera following the train whose front is at `head`, `elapsed`
    /// seconds after `camera`: looking at the rail under the front, from
    /// the view's tilt and distance, turned after the train from where
    /// `camera` faced (at once when `turnsAtOnce`). Where the ground
    /// covers the train (``Map3DTrains/Head/ground``), at the ground over
    /// it instead, so the camera stays out of the ground (decision 359).
    public func camera(following head: Map3DTrains.Head, from camera: Map3DCamera, elapsed: Double,
                       turnsAtOnce: Bool = false, reduceMotion: Bool = false, lensSpeed: Float? = nil) -> Map3DCamera {
        self.camera(following: head.pose, from: camera, elapsed: elapsed, turnsAtOnce: turnsAtOnce, reduceMotion: reduceMotion, lensSpeed: lensSpeed)
    }

    /// The same for any followed vehicle (``Pose``). Decision 1160: with
    /// `reduceMotion`, no ``speedFeel(speed:most:)``. Decision 1976: the
    /// cab's lens opens by `lensSpeed` (m/s) where given, an eased speed,
    /// else by the pose's own; nothing else reads it.
    public func camera(following head: Pose, from camera: Map3DCamera, elapsed: Double, turnsAtOnce: Bool = false,
                       reduceMotion: Bool = false, lensSpeed: Float? = nil) -> Map3DCamera {
        var next = camera
        next.skyReach = head.skyReach
        if let rig = head.rig { return Self.camera(on: rig, scale: rig.zooms ? scale : 1, from: next) }
        if view == .side {
            // Turned after the train as from behind, its heading read back
            // from the way the camera faces.
            let wanted = Self.heading(of: head.forward)
            let was = camera.heading - Self.sideBearing
            let share: Float = (turnsAtOnce || head.tightFollow) ? 1 : Self.headingShare(elapsed: elapsed)
            let turned = was + Map3DCamera.turnFromNorth(wanted - was) * share
            let forward = Map3DPoint(sinf(turned), 0, -cosf(turned)), left = Map3DPoint(forward.z, 0, -forward.x)
            var target = (head.middle ?? head.rail) + Map3DPoint(0, head.bodyHeight / 2, 0)
            if let ground = head.ground { target.y = max(target.y, ground) }
            // Decision 1160: nearer through a wider lens the faster it runs,
            // the train as large.
            let widen = reduceMotion ? 1 : Self.speedFeel(speed: head.speed, most: Self.speedFeelSide)
            let k = Self.sideScale(length: head.length, viewport: camera.viewport) * (lookScale ?? scale) / widen
            let eye = target + left * (Self.sideAcross * k) - forward * (Self.sideBack * k) + Map3DPoint(0, Self.sideUp * k, 0)
            var result = Self.camera(at: eye, looking: target, lens: Self.widened(Self.watchLens, by: widen), from: next)
            result.roll = 0
            return result
        }
        if view == .station, let lookout {
            // At the front of the train, half way up it; a pinch does
            // nothing, the eye stays on the platform.
            var result = Self.camera(at: lookout.eye, looking: head.nose + Map3DPoint(0, Map3DTrains.carHeight / 2, 0),
                                     lens: Self.watchLens, from: camera)
            result.roll = 0
            return result
        }
        if view == .window {
            // Fixed to the car like the cab: turned with the train at once.
            // Out of the left side of the train, where trains keep left.
            // Decision 583: a cabin's seat is its own (``Pose/window``).
            // Review L9-8: a bus keeps right, so its window is the right one.
            // Decision 1142: a train's is the side the player chose.
            // Decision 2258: or the seat they picked, in its own car.
            if let ride = seatRide(in: head) { return Self.camera(in: ride, from: next, reduceMotion: reduceMotion) }
            let forward = head.forward
            let toLeft: Float = bus != nil ? -1 : windowSide == .left ? 1 : -1
            let left = Map3DPoint(forward.z, 0, -forward.x) * toLeft
            let seat = head.window ?? Pose.Window(across: Self.windowEyeAcross, height: Self.windowEyeHeight, lookDown: Self.windowLookDown)
            // Decision 2349: leaning with the train's middle car.
            let lean = head.cars.isEmpty ? nil : head.cars[head.cars.count / 2].lean
            let tilt = .pi / 2 - seat.lookDown - Self.cantLookDown(lean, toLeft: toLeft > 0, reduceMotion: reduceMotion)
            next.heading = Self.heading(of: left)
            next.pitch = tilt
            next.lens = Self.cabLens
            next.distance = Map3DCamera.nearest
            next.roll = 0
            var eye = (head.middle ?? head.rail) + Pose.Car.place(across: seat.across, to: left, height: seat.height, facing: forward, lean: lean)
                + forward * seat.ahead
            if let ground = head.ground, !head.inTunnel { eye.y = max(eye.y, ground + seat.height) }
            next.target = eye + next.forward * (next.distance * sinf(tilt)) - Map3DPoint(0, next.distance * cosf(tilt), 0)
            return next
        }
        if view == .cab {
            // From the eye, the target the nearest distance ahead down the
            // look; the eye stays where it is at any distance, so a pinch
            // does nothing.
            let wanted = Self.heading(of: head.forward)
            next.heading = wanted
            let tilt = head.cabLookDown.map { .pi / 2 - $0 } ?? view.tilt
            next.pitch = tilt
            next.lens = Self.cabLens
            next.distance = Map3DCamera.nearest
            switch subject {
            case .train, .realTrain:
                // Decision 1966: wider the faster it runs, past 50 km/h.
                next.lens = Map3DSpeedSense.cabLens(speed: lensSpeed ?? head.speed, maxSpeed: head.maxSpeed, viewport: camera.viewport,
                                                     reduceMotion: reduceMotion)
                let curvature: Float
                if let explicit = head.curvature {
                    curvature = explicit
                } else if !turnsAtOnce, elapsed.isFinite, elapsed > 0, head.speed > Self.curveLeanMinSpeed {
                    let dt = Float(max(elapsed, 1.0 / 120.0))
                    curvature = Map3DCamera.turnFromNorth(wanted - camera.heading) / (dt * head.speed)
                } else {
                    curvature = 0
                }
                // Decision 2421: or half the lean of the track under the
                // front car, whichever is more: they are the same curve's.
                let targetRoll = Self.cabLean(curve: Self.targetCurveLean(curvature: curvature, speed: head.speed), cant: head.cars.first?.lean)
                next.roll = Self.smoothedCurveLean(current: camera.roll, target: targetRoll, elapsed: elapsed,
                                                   snap: turnsAtOnce && head.curvature != nil, reduceMotion: reduceMotion, most: Self.mostCabLean)
            default:
                next.roll = 0
            }
            let height = standsLow ? Self.lowCabEyeHeight : head.eyeHeight ?? Self.cabEyeHeight
            var eye = head.nose + head.forward * Self.cabLead + Map3DPoint(0, height, 0)
            // Decision 359: over the ground where it covers the track (a
            // deep cutting), not in it; decision 359 (續): in a tunnel, in
            // its bore.
            if let ground = head.ground, !head.inTunnel { eye.y = max(eye.y, ground + height) }
            next.target = eye + next.forward * (next.distance * sinf(tilt)) - Map3DPoint(0, next.distance * cosf(tilt), 0)
            return next
        }
        next.lens = nil
        next.target = head.rail
        // Decision 359: the ground over the train where it covers it, so
        // the camera does not go under the ground with it.
        if let ground = head.ground { next.target.y = max(next.target.y, ground) }
        next.distance = min(max(Self.distance(viewportHeight: camera.viewport.height) * scale, Map3DCamera.nearest), Map3DCamera.farthest)
        // Decision 578: from the station with no platform to stand on, or
        // none built yet: from above and behind, not from behind low, so
        // the view is the ground's, never a gap.
        next.pitch = (view == .station ? View.aboveBack : view).tilt
        if view == .back, let lookDown = head.lookDown { next.pitch = .pi / 2 - lookDown }
        let wanted = Self.heading(of: head.forward)
        let share: Float = (turnsAtOnce || head.tightFollow) ? 1 : Self.headingShare(elapsed: elapsed)
        next.heading = Map3DCamera.turnFromNorth(camera.heading + Map3DCamera.turnFromNorth(wanted - camera.heading) * share)
        switch subject {
        case .train, .realTrain:
            // Decision 1096: subtle speed-blended, curve-clamped forward lead
            // along the travel tangent so the locomotive nose and upcoming
            // track/signals sit with comfortable breathing room.
            let headingLag = Map3DCamera.turnFromNorth(wanted - next.heading)
            let lead = Self.leadingHeadroom(
                speed: head.speed,
                headingDelta: headingLag,
                distance: next.distance,
                tilt: next.tilt,
                viewport: camera.viewport
            )
            if lead > 0, let tangent = Map3DPoint(head.forward.x, 0, head.forward.z).normalized {
                next.target = next.target + tangent * lead
            }
            // Decision 1210: subtle speed-weighted curve banking roll (capped
            // at ±2°, smoothed, zeroed under Reduce Motion).
            let curvature: Float
            if let explicit = head.curvature {
                curvature = explicit
            } else if !turnsAtOnce, elapsed.isFinite, elapsed > 0, head.speed > Self.curveLeanMinSpeed {
                let lagBefore = Map3DCamera.turnFromNorth(wanted - camera.heading)
                curvature = (lagBefore * Self.headingShareAFrame * 60) / head.speed
            } else {
                curvature = 0
            }
            let targetRoll = Self.targetCurveLean(curvature: curvature, speed: head.speed)
            next.roll = Self.smoothedCurveLean(current: camera.roll, target: targetRoll, elapsed: elapsed,
                                               snap: turnsAtOnce && head.curvature != nil, reduceMotion: reduceMotion)
            // Decision 1160: nearer through a wider lens the faster it runs,
            // no nearer than the map's nearest, the train as large.
            let feel = reduceMotion ? 1 : Self.speedFeel(speed: head.speed, most: Self.speedFeelBehind)
            let widen = max(1, min(feel, next.distance / Map3DCamera.nearest))
            next.distance /= widen
            return Self.lookingAhead(next, lens: Self.widened(Self.followLens, by: widen))
        default:
            next.roll = 0
            return next
        }
    }

    /// Decision 1160 (SPEED-FEEL): at 1× a train runs at its real speed,
    /// but seen from beside a long train (some 210 m out for six cars) or
    /// from behind through ``followLens`` it sweeps the view as slowly as
    /// from a hillside. So the faster it runs, the nearer the camera comes
    /// and the wider its lens opens by as much (``widened(_:by:)``): the
    /// train stays as large in the view, and the ground, piers and poles
    /// between it and the eye stream past faster, as a racing game's
    /// camera does. The lens's tangent times this, from 1 at
    /// ``speedFeelStart`` to `most` at ``speedFeelFull``, smooth at both.
    public static func speedFeel(speed: Float, most: Float) -> Float {
        guard speed.isFinite, most > 1 else { return 1 }
        return 1 + (most - 1) * smoothstep(speedFeelStart, speedFeelFull, speed)
    }

    /// Decision 1160: the speed in metres a second the widening starts at,
    /// so a train in a station looks as before. Decision 1178: 18 km/h,
    /// not 36.
    public static let speedFeelStart: Float = 5
    /// The speed it is full at. Decision 1178: 108 km/h, an ordinary
    /// train's running speed, not the 252 km/h only a Shinkansen reaches
    /// (at 110 km/h decision 1160 gave a quarter of its most).
    public static let speedFeelFull: Float = 30
    /// The most from behind and above behind. Decision 1178: 2 (30° opens
    /// to some 56°, from half the distance), not 1.6.
    public static let speedFeelBehind: Float = 2
    /// The most beside the train, whose 58° lens is wide already.
    /// Decision 1178: 1.4 (some 76°, from 0.71 of the distance), not 1.25.
    public static let speedFeelSide: Float = 1.4

    /// Decision 1160: `lens` (radians, top to bottom) with its tangent
    /// `by` times as large.
    public static func widened(_ lens: Float, by widen: Float) -> Float {
        guard widen.isFinite, widen > 1 else { return lens }
        return 2 * atanf(tanf(lens / 2) * widen)
    }

    /// Decision 1096 (`REF-FOLLOW-FRAMING-PORTAL`): speed below which leading
    /// headroom is strictly zero (m/s), ensuring zero jump on start or stop.
    public static let leadMinSpeed: Float = 0.5
    /// Decision 1096: speed at which leading headroom reaches full blend (m/s,
    /// ~80 km/h).
    public static let leadFullSpeed: Float = 22
    /// Decision 1096: maximum forward tangent lead offset in metres.
    public static let maxLeadDistance: Float = 16
    /// Decision 1096: maximum vertical NDC share of the follow viewport that
    /// the forward lead may consume, keeping the locomotive nose safely above
    /// the bottom edge even when pinched close.
    public static let leadViewportShare: Float = 0.18
    /// Decision 1096: heading-lag angle (radians) at which curve clamping
    /// begins (~8°).
    public static let leadCurveStart: Float = 8 * .pi / 180
    /// Decision 1096: heading-lag angle (radians) by which curve clamping
    /// reaches its tight-curve floor (~40°).
    public static let leadCurveEnd: Float = 40 * .pi / 180

    /// Decision 1096: forward tangent lead distance (metres) for a followed
    /// train moving at `speed` (m/s) with camera-to-tangent lag `headingDelta`
    /// (radians), follow `distance` (metres), camera `tilt` (radians) and
    /// `viewport` size (points).
    ///
    /// Pure, deterministic, speed-blended (`0` at rest), viewport-bounded so
    /// close pinches never push the nose out of frame, and smoothly clamped on
    /// tight curves so the camera never swings off the track.
    public static func leadingHeadroom(
        speed: Float,
        headingDelta: Float,
        distance: Float,
        tilt: Float,
        viewport: (width: Float, height: Float)
    ) -> Float {
        guard speed.isFinite, speed > leadMinSpeed,
              distance.isFinite, distance > 0,
              tilt.isFinite else { return 0 }
        let speedBlend = smoothstep(leadMinSpeed, leadFullSpeed, speed)
        guard speedBlend > 0 else { return 0 }

        let turn = abs(Map3DCamera.turnFromNorth(headingDelta))
        let curveFactor = 1 - smoothstep(leadCurveStart, leadCurveEnd, turn)
        guard curveFactor > 0 else { return 0 }

        let halfHeight = distance * tanf(followLens / 2)
        let aspect = max(viewport.width, 1) / max(viewport.height, 1)
        let halfWidth = halfHeight * aspect
        let cosTilt = max(cosf(min(max(tilt, 0), .pi / 2 - 0.01)), 0.08)
        let verticalCap = (halfHeight * leadViewportShare) / max(cosTilt, 0.25)
        let lateralCap = (halfWidth * 0.25) / max(abs(sinf(turn)), 0.15)
        let viewportCap = min(verticalCap, lateralCap, distance * 0.22)

        return max(0, min(maxLeadDistance, viewportCap) * speedBlend * curveFactor)
    }

    // MARK: - Curve lean (decision 1210)

    /// Decision 1210: maximum camera bank angle while following a train
    /// through a curve (±2° in radians).
    public static let maxCurveLean: Float = 2 * .pi / 180
    /// Speed (m/s) below which curve lean stays strictly zero.
    public static let curveLeanMinSpeed: Float = 2
    /// Speed (m/s) at which the curve lean speed gate reaches full strength.
    public static let curveLeanFullSpeed: Float = 8
    /// Lateral centripetal acceleration (m/s²) scaling the smooth `tanh`
    /// curve lean saturation toward ``maxCurveLean``.
    public static let curveLeanReferenceAccel: Float = 1.0
    /// Exponential smoothing time constant (seconds) for curve lean roll.
    public static let curveLeanTimeConstant: Float = 0.35

    /// Decision 1210: target camera bank angle (radians, bounded strictly
    /// within `[-maxCurveLean, +maxCurveLean]`) for signed track `curvature`
    /// (rad/m, positive curving clockwise/right) and forward `speed` (m/s).
    public static func targetCurveLean(curvature: Float, speed: Float) -> Float {
        guard curvature.isFinite, speed.isFinite, speed > curveLeanMinSpeed else { return 0 }
        let speedGate = smoothstep(curveLeanMinSpeed, curveLeanFullSpeed, speed)
        guard speedGate > 0 else { return 0 }
        let lateralAccel = curvature * speed * speed
        return maxCurveLean * tanhf(lateralAccel / curveLeanReferenceAccel) * speedGate
    }

    /// Decision 1210: exponentially smoothed curve lean roll from `current`
    /// toward `target` over `elapsed` seconds; returns `0` immediately when
    /// `reduceMotion` is enabled. Decision 2421: held to `most` either way.
    public static func smoothedCurveLean(current: Float, target: Float, elapsed: Double,
                                         snap: Bool = false, reduceMotion: Bool = false, most: Float = maxCurveLean) -> Float {
        guard !reduceMotion else { return 0 }
        let clampedTarget = target.isFinite ? min(max(target, -most), most) : 0
        if snap { return clampedTarget }
        let clampedCurrent = current.isFinite ? min(max(current, -most), most) : 0
        guard elapsed.isFinite, elapsed > 0 else { return clampedCurrent }
        let dt = Float(min(elapsed, 0.25))
        let alpha = 1 - expf(-dt / curveLeanTimeConstant)
        return clampedCurrent + (clampedTarget - clampedCurrent) * alpha
    }

    // MARK: - The track's cant (decision 2421)

    /// Decision 2421: how much of the track's lean (decision 2344) the view
    /// from inside a train takes: half, so a curve is felt and the horizon
    /// does not swing as far as the car really does.
    public static let cantShare: Float = 0.5
    /// The most the cab's view leans: ``cantShare`` of the 8° the track's
    /// lean is held to. The steepest real cant (180 mm) is 6.9°, so 3.4°.
    public static let mostCabLean: Float = 4 * .pi / 180

    /// Decision 2421: the cab's lean on a curve, as ``Map3DCamera/roll``:
    /// ``cantShare`` of the track's under the front car (`cant`, positive to
    /// the left), or the speed's (`curve`, decision 1210) where that is
    /// more. Never the two together: both stand for the same curve.
    public static func cabLean(curve: Float, cant: Map3DTrackCant.Pose?) -> Float {
        guard let cant else { return curve }
        let lean = -Float(cant.rollRadians) * cantShare
        return abs(lean) > abs(curve) ? lean : curve
    }

    /// Decision 2421: how much further under level a window looks in a car
    /// leaning with its track, in radians: the car turns about the way it
    /// runs, so out of its side the horizon stays level and moves up or down
    /// the glass: up on the inside of the curve (more of the ground), down
    /// on the outside (more of the sky). ``cantShare`` of the lean; 0 with
    /// Reduce Motion.
    public static func cantLookDown(_ cant: Map3DTrackCant.Pose?, toLeft: Bool, reduceMotion: Bool) -> Float {
        guard let cant, !reduceMotion else { return 0 }
        return Float(cant.rollRadians) * cantShare * (toLeft ? 1 : -1)
    }

    private static func smoothstep(_ low: Float, _ high: Float, _ x: Float) -> Float {
        guard high > low else { return x < low ? 0 : 1 }
        let t = min(max((x - low) / (high - low), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// Decision 778: a followed train's view from behind (and above
    /// behind) through ``followLens``, narrower than the map's own, from
    /// the same distance: the sides show less and the train a little
    /// larger.
    public static let followLens: Float = 30 * .pi / 180

    /// Decision 778: the train's front sits this share of the way from the
    /// middle of the view down to its bottom edge (the lower third line),
    /// so the view shows more of the line ahead.
    public static let aheadShare: Float = 1 / 3

    /// Decision 778: the nearest level the look ahead turns up to: the
    /// view from behind's own tilt (85°). Past it the view would show sky
    /// rather than more of the line, so there the eye rises instead.
    public static let mostAheadTilt: Float = 85 * .pi / 180

    /// Decision 778: `behind`, the camera looking at the train's front
    /// (its target) from its distance, its tilt and its eased heading,
    /// turned to look further ahead through ``followLens``: the front at
    /// ``aheadShare`` under the middle of the view, seen from the same
    /// distance as before. The look turns up by that angle, no nearer
    /// level than ``mostAheadTilt``; where that holds it back (from
    /// behind, low), the eye rises round the front instead, so the front
    /// still sits there and the line ahead spreads over more of the view.
    /// The distance is kept, so the camera draws and costs as before.
    /// Everything follows the camera's eased heading, so a curve turns the
    /// view as slowly as before.
    static func lookingAhead(_ behind: Map3DCamera, lens: Float = followLens) -> Map3DCamera {
        var next = behind
        next.lens = lens
        let below = atanf(tanf(lens / 2) * aheadShare)
        let tilt = min(behind.tilt + below, max(behind.tilt, mostAheadTilt))
        // The front is `below` under the look, from the same distance.
        let dip = .pi / 2 - tilt + below
        let front = behind.target, way = behind.forward
        let height = behind.distance * sinf(dip)
        let eye = front - way * (behind.distance * cosf(dip)) + Map3DPoint(0, height, 0)
        // The target down the look as far from the eye as the front, so
        // the camera's distance (what it draws in full, its depth, the
        // sun's shadows) stays what it was: a little over the line.
        next.pitch = tilt
        next.target = eye + way * (behind.distance * sinf(tilt)) - Map3DPoint(0, behind.distance * cosf(tilt), 0)
        return next
    }
}

// MARK: - Decision 1233: the tunnel guard

/// Decision 1233: the camera following a train from outside it (behind,
/// above and behind, beside) kept out of the hill as the train runs into a
/// tunnel. Decision 359 only lifted its look to the ground over the train,
/// so the eye, which trails the train and stands off to its side, went on
/// through whatever stood there: the portal's wall, the hillside, the
/// bore's shell. Here the eye is drawn into the bore instead: onto the
/// track's middle line just behind the front, over the leading car's roof
/// and under the wire (``corridorPoint(nearest:head:)``), where nothing
/// but the tunnel's air is; and by how near the train's front is to a
/// portal (``enclosure(head:openings:)``), not at a switch, so the camera
/// comes down to the roof in the open air before the portal and rises
/// again in the open air past it, without a jump either way. The cab and
/// the window, which are in the car already, and a platform's lookout are
/// not touched; nor is a camera drawn far back to see the map
/// (``overviewHeights``), which stands clear of the hill.
extension Map3DFollow {
    /// How far either side of the track's middle line the guarded eye may
    /// stand, in metres: inside the car's own width (2.9 m), so never in
    /// the way of a train on the next track, 4 m off, nor near the bore's
    /// walls, 3.2 m off.
    public static let corridorHalfWidth: Float = 0.6
    /// How far over the car's roof (``Pose/bodyHeight``) the guarded eye
    /// stands at the least, in metres: the roof's own fittings pass under
    /// the nearest the camera draws.
    public static let corridorRoofClearance: Float = 0.85
    /// How high over the rails the guarded eye stands at the most, in
    /// metres: under the contact wire (5.2 m), the structure gauge
    /// (``Map3DTrackClearance/aboveRail``, 5.5 m) and the bore's roof
    /// (6 m), with room for the nearest the camera draws. A body taller
    /// than this less ``corridorRoofClearance`` keeps its clearance instead.
    public static let corridorTop: Float = 4.6
    /// How far behind the front (``Pose/rail``) along the track the
    /// guarded eye stands, in metres: over the leading car, whose curve
    /// the front knows (``Pose/curvature``), and ahead of where a leading
    /// car carries a pantograph.
    public static let corridorTrail: ClosedRange<Float> = 8...12
    /// How far ahead of the front the guarded camera looks, in metres, at
    /// half the body's height: down the bore, the roof under the view.
    public static let corridorAimAhead: Float = 30
    /// From how far before a portal the eye starts coming in, in metres,
    /// and in seconds of the train's run when that is farther; it is in
    /// as the front reaches the portal.
    public static let enclosureApproach: Float = 40
    public static let enclosureLeadSeconds: Float = 1.5
    /// How far past a portal the front runs before the eye, which trails
    /// it by ``corridorTrail``, starts out again: the trail and the
    /// portal's head wall and wings behind it.
    public static let enclosureHold: Float = 6
    /// Over how far it then goes out, in metres, and in seconds of the
    /// train's run when that is farther.
    public static let enclosureRelease: Float = 30
    public static let enclosureReleaseSeconds: Float = 1
    /// A portal counts when it is this near the front's line across, in
    /// metres (the next track's bore shares the wall), and that much more
    /// a metre along, for a curve; and within this height of the rails,
    /// so not a tunnel under or over the train.
    public static let enclosureAcross: Float = 4.5
    public static let enclosureSpread: Float = 0.2
    public static let enclosureRise: Float = 8
    /// The whole way in or out takes at least this long, in seconds,
    /// whatever makes the share step (a train turned round at a portal, a
    /// portal built this frame).
    public static let enclosureSeconds: Float = 0.45
    /// How high over the ground at the train the open camera's eye stands
    /// for the guard to leave it be, in metres: wholly guarded below the
    /// first, not at all above the second. From there it looks down on
    /// the hill as the map does, and a player who drew back to see the
    /// country is not pulled into the bore.
    public static let overviewHeights: ClosedRange<Float> = 160...240

    /// Whether this view is one the guard draws in: a train on the
    /// player's track (the tunnels drawn with a bore), seen from outside.
    public var guardsTunnels: Bool {
        guard case .train = subject else { return false }
        switch view {
        case .back, .aboveBack, .side: return true
        case .station: return lookout == nil
        case .cab, .window: return false
        }
    }

    /// Decision 1233 (nearTreeClearance): whether the trees right by the
    /// eye are cleared (``Map3DCamera/nearTreeClearance``) in `view`
    /// (`nil`: the map's own camera, nothing followed): not from the cab
    /// or a window, where the trees streaming by are the view.
    public static func clearsNearTrees(from view: View?) -> Bool {
        view != .cab && view != .window
    }

    /// How far into the bore the eye is drawn for the train whose front
    /// is at `head`, 0 (in the open) to 1 (in), `openings` where the
    /// tunnels open (``Map3DTrackCover/openings``): 1 in a tunnel; rising
    /// smoothly from ``enclosureApproach`` before a portal ahead to 1 at
    /// it; 1 past a portal behind until the trailing eye is out too, then
    /// falling smoothly over ``enclosureRelease``. It is a matter of where
    /// the train is, not of time, so a train standing before a portal
    /// holds the camera still.
    public static func enclosure(head: Pose, openings: [Map3DPoint]) -> Float {
        if head.inTunnel { return 1 }
        guard !openings.isEmpty, let forward = Map3DPoint(head.forward.x, 0, head.forward.z).normalized else { return 0 }
        let speed = head.speed.isFinite ? max(head.speed, 0) : 0
        let approach = max(enclosureApproach, speed * enclosureLeadSeconds)
        let held = corridorTrail.upperBound + enclosureHold
        let release = max(enclosureRelease, speed * enclosureReleaseSeconds)
        let reach = max(approach, held + release)
        var share: Float = 0
        for opening in openings {
            let dx = opening.x - head.rail.x, dz = opening.z - head.rail.z
            guard abs(dx) <= reach, abs(dz) <= reach, abs(opening.y - head.rail.y) <= enclosureRise else { continue }
            let along = dx * forward.x + dz * forward.z
            let across = abs(dx * forward.z - dz * forward.x)
            guard across <= enclosureAcross + abs(along) * enclosureSpread else { continue }
            let here = along >= 0 ? 1 - smoothstep(0, approach, along) : 1 - smoothstep(held, held + release, -along)
            share = max(share, here)
        }
        return share
    }

    /// The share a frame of `elapsed` seconds after `share`, on its way
    /// to `wanted`: no more than the whole way in ``enclosureSeconds``, so
    /// a step in what is wanted is a move, not a cut. With no share yet
    /// (the first frame of a follow, which a flight brings in) or no time
    /// gone, `wanted` itself.
    public static func enclosure(_ share: Float?, toward wanted: Float, elapsed: Double) -> Float {
        let wanted = min(max(wanted.isFinite ? wanted : 0, 0), 1)
        guard let share, share.isFinite, elapsed.isFinite, elapsed > 0 else { return wanted }
        let step = Float(min(elapsed, 0.1)) / enclosureSeconds
        return share + min(max(wanted - share, -step), step)
    }

    /// The point of the bore's safe corridor nearest `eye`, for the train
    /// whose front is at `head`: no farther behind the front than
    /// ``corridorTrail`` along the track (round the curve the leading cars
    /// stand on, ``Pose/curvature``), within ``corridorHalfWidth`` of its
    /// middle line, over the roof by ``corridorRoofClearance`` and no
    /// higher than ``corridorTop``.
    public static func corridorPoint(nearest eye: Map3DPoint, head: Pose) -> Map3DPoint {
        guard let forward = Map3DPoint(head.forward.x, 0, head.forward.z).normalized else { return eye }
        let left = Map3DPoint(forward.z, 0, -forward.x)
        let off = eye - head.rail
        let back = min(max(-(off.x * forward.x + off.z * forward.z), corridorTrail.lowerBound), corridorTrail.upperBound)
        let across = min(max(off.x * left.x + off.z * left.z, -corridorHalfWidth), corridorHalfWidth)
        let floor = head.bodyHeight + corridorRoofClearance
        let up = min(max(off.y, floor), max(floor, corridorTop))
        // The middle line `back` behind the front: straight, or round the
        // circle the front turns on (to the right for a curve to the right,
        // as the track came from there).
        let curvature = head.curvature.flatMap { $0.isFinite ? $0 : nil } ?? 0
        let angle = curvature * back
        let along: Float, aside: Float
        if abs(angle) > 1e-4 {
            along = sinf(angle) / curvature
            aside = (1 - cosf(angle)) / curvature
        } else {
            along = back
            aside = curvature * back * back / 2
        }
        return head.rail - forward * along - left * aside + left * across + Map3DPoint(0, up, 0)
    }

    /// `camera` (this view's, in the open: ``camera(following:from:elapsed:turnsAtOnce:reduceMotion:)``)
    /// with its eye drawn `enclosure` of the way (``enclosure(head:openings:)``)
    /// into the bore's corridor and its look down the bore; itself when
    /// the view is not guarded (``guardsTunnels``), with no enclosure, or
    /// drawn back over the map (``overviewHeights``). The lens and the
    /// lean stay the open camera's.
    public func guarded(_ camera: Map3DCamera, head: Pose, enclosure: Float) -> Map3DCamera {
        guard guardsTunnels, enclosure.isFinite, enclosure > 0 else { return camera }
        guard let forward = Map3DPoint(head.forward.x, 0, head.forward.z).normalized else { return camera }
        let eye = camera.eye
        let cover = max(head.rail.y, head.ground ?? head.rail.y)
        let overview = Self.smoothstep(Self.overviewHeights.lowerBound, Self.overviewHeights.upperBound, eye.y - cover)
        let share = min(enclosure, 1) * (1 - overview)
        guard share > 0 else { return camera }
        let inside = Self.corridorPoint(nearest: eye, head: head)
        let aim = head.rail + forward * Self.corridorAimAhead + Map3DPoint(0, head.bodyHeight / 2, 0)
        var result = Self.camera(at: eye + (inside - eye) * share, looking: camera.target + (aim - camera.target) * share,
                                 lens: camera.fieldOfViewTall, from: camera)
        result.lens = camera.lens
        result.roll = camera.roll
        return result
    }
}

/// Decision 333: the 3D camera flying from where it was to where it is
/// going (the follow view as a train is followed; decision 334, a train at
/// its platform), as the reference's `cameraMotion` animates the map
/// (`Railway/taiwan-rail-reference-clean/source/rail-3d/integration/camera-motion.js`):
/// 1.2 s, smooth at both ends (`t² (3 − 2t)`), the shorter way round; a
/// long way rises over the middle (the zoom's `dip`, sin²(πt)) so the
/// ground does not stream past; with Reduce Motion, there at once. The
/// goal can move as it flies (a running train): each frame blends the
/// start toward the goal of that frame, as Mini Tokyo 3D's
/// `startViewAnimation` does toward the train.
public struct Map3DFlight: Hashable, Sendable {
    public let start: Map3DCamera
    /// When it began, in seconds of the caller's clock.
    public let began: Double
    /// How long it takes; 0 is there at once.
    public let seconds: Double

    /// A flight from `start` beginning at `began`, run as `rule` says
    /// (``MotionRule/cameraFlight``, ``MotionRule/running(reduceMotion:)``):
    /// `nil`, there at once.
    public init(from start: Map3DCamera, began: Double, rule: MotionRule?) {
        self.start = start
        self.began = began
        seconds = rule?.seconds ?? 0
    }

    /// How far through it is at `now`, 0 to 1.
    public func progress(at now: Double) -> Float {
        guard seconds > 0 else { return 1 }
        return Float(min(max((now - began) / seconds, 0), 1))
    }

    public func isOver(at now: Double) -> Bool { progress(at: now) >= 1 }

    /// The camera at `now` on the way to `goal`; `goal` itself once over.
    public func camera(toward goal: Map3DCamera, at now: Double) -> Map3DCamera {
        let t = progress(at: now)
        let goalRoll: Float = goal.pitch == nil ? 0 : goal.roll
        guard t < 1 else {
            var done = goal
            if done.pitch == nil {
                done.roll = 0
                done.skyReach = 0
            }
            return done
        }
        let e = t * t * (3 - 2 * t)
        var camera = goal
        camera.target = start.target + (goal.target - start.target) * e
        // Decision 1233: a long flight turns first and tilts after.
        let stage = Self.stages(at: t, staged: Self.staged(from: start, to: goal))
        camera.heading = Map3DCamera.turnFromNorth(start.heading + Map3DCamera.turnFromNorth(goal.heading - start.heading) * stage.turn)
        camera.pitch = start.tilt + (goal.tilt - start.tilt) * stage.tilt
        camera.roll = start.roll + (goalRoll - start.roll) * e
        // Decision 1954: the far plane comes in with the camera, not at a step.
        let goalReach: Float = goal.pitch == nil ? 0 : goal.skyReach
        camera.skyReach = start.skyReach + (goalReach - start.skyReach) * e
        // Decision 337: into or out of the cab view's wider lens.
        if start.lens != nil || goal.lens != nil {
            camera.lens = start.fieldOfViewTall + (goal.fieldOfViewTall - start.fieldOfViewTall) * e
        }
        // The distance by its logarithm, as the reference's zoom, rising by
        // `dip` over the middle when the way is longer than the view.
        let from = log2f(start.distance), to = log2f(goal.distance)
        let rise = sinf(.pi * t)
        let level = from + (to - from) * e + Self.dip(from: start, to: goal) * rise * rise
        camera.distance = min(max(powf(2, level), Map3DCamera.nearest), Map3DCamera.farthest)
        return camera
    }

    /// Decision 1233: the share of a long flight's time in which it turns
    /// to the goal's heading; it tilts to the goal's in the rest. A flight
    /// across the map that turned and dived at once swung the whole ground
    /// round while it fell toward the eye; turning while it is still high
    /// and far, then coming down along one straight look, it does not.
    public static let turnShare: Float = 0.4
    /// Decision 1233: how far a flight rises over its middle
    /// (``dip(from:to:)``, in doublings of the distance) to be flown in
    /// the two stages: not at all under the first (a hop of a screen or
    /// two, which turns and tilts together as before), whole from the
    /// second (the ground streams by for many screens), and between the
    /// two a blend, so no length of flight changes its manner at a step.
    public static let stagedDip: ClosedRange<Float> = 1...3

    /// Decision 1233: how much of the flight from `a` to `b` is flown in
    /// two stages, 0 (a short hop: one move, as before) to 1 (a long way:
    /// the turn first, the tilt after), smooth between.
    public static func staged(from a: Map3DCamera, to b: Map3DCamera) -> Float {
        let x = min(max((dip(from: a, to: b) - stagedDip.lowerBound) / (stagedDip.upperBound - stagedDip.lowerBound), 0), 1)
        return x * x * (3 - 2 * x)
    }

    /// Decision 1233: how far through its turn and through its tilt a
    /// flight is at `t` of its time (0 to 1), `staged` of it in two stages
    /// (``staged(from:to:)``). In two stages the turn runs over the first
    /// ``turnShare`` of the time and the tilt over the rest, each smooth
    /// at both ends (`x² (3 − 2x)`), so neither starts nor stops at a
    /// jerk and both are done when the flight is; in one, both follow the
    /// whole flight's ease.
    public static func stages(at t: Float, staged: Float) -> (turn: Float, tilt: Float) {
        func ease(_ x: Float) -> Float {
            let x = min(max(x, 0), 1)
            return x * x * (3 - 2 * x)
        }
        let t = min(max(t.isFinite ? t : 1, 0), 1)
        let share = min(max(staged.isFinite ? staged : 0, 0), 1)
        let whole = ease(t)
        let turn = ease(t / turnShare), tilt = ease((t - turnShare) / (1 - turnShare))
        return (whole + (turn - whole) * share, whole + (tilt - whole) * share)
    }

    /// How much farther out, in doublings of the distance, the middle of a
    /// flight from `a` to `b` stands: the reference's `dip`, by how far
    /// past the halfway distance the camera must be for 1.4 times the way
    /// (at least 100 m) to fit across the view.
    public static func dip(from a: Map3DCamera, to b: Map3DCamera) -> Float {
        let way = max(100, (Map3DPoint(b.target.x - a.target.x, 0, b.target.z - a.target.z)).length) * 1.4
        let aspect = max(b.viewport.width, 1) / max(b.viewport.height, 1)
        let seesWay = way / (2 * tanf(Map3DCamera.fieldOfView / 2) * aspect)
        return max(0, log2f(seesWay) - (log2f(a.distance) + log2f(b.distance)) / 2)
    }
}

extension GameWorld {
    /// Decision 403 (續): the stop the station view watches train `id`
    /// from: the one it stands at, or runs to; just after leaving one,
    /// that one, until it is ``Map3DFollow/stationLingerMetres(trainLength:)``
    /// past it, or half the way to the next (`left`). `nil` for a train with no service.
    public func map3DLookoutStop(of id: TrainID) -> (station: StationID, left: Bool)? {
        guard let train = train(id: id), let execution = train.execution, train.timetable.indices.contains(execution.stop)
        else { return nil }
        switch execution {
        case .waitingAtStop(let stop, _):
            return (train.timetable[stop].station, false)
        case .travellingToStop(let stop, let cycle):
            // The stop before: the last of the cycle before, for the first.
            let previous = stop > 0 ? stop - 1 : (cycle > 0 ? train.timetable.count - 1 : nil)
            if let previous, let run = train.times?.run, let curve = runCurve(of: run, for: train.performance) {
                let elapsed = max(0, clock.now.seconds - run.start.seconds)
                let done = elapsed >= run.seconds ? run.length : curve.distance(at: elapsed * 1000)
                // Review I: no farther than half the run, so a stop close
                // ahead is watched before the train stands there.
                let linger = min(Map3DFollow.stationLingerMetres(trainLength: train.length) * WorldCoordinate.unitsPerMetre, run.length / 2)
                if done < linger {
                    return (train.timetable[previous].station, true)
                }
            }
            return (train.timetable[stop].station, false)
        }
    }
}

extension Map3DFollow {
    /// Decision 403 (續): where the station view of train `train` stands
    /// in `scene`: on the platform it stops at (as the station's board
    /// reads it, ``Map3DNextDeparture/platform(of:at:in:)``), at its
    /// middle, on the side the scene lays it (towards its island partner
    /// across the next track within 15 m, else the left), a person's eye
    /// over it. `nil` with no stop, no platform, or a platform in a
    /// tunnel (the scene lays none there).
    public static func lookout(of train: TrainID, in world: GameWorld, scene: Map3DScene) -> Lookout? {
        guard let stop = world.map3DLookoutStop(of: train) else { return nil }
        return lookout(of: train, at: stop.station, left: stop.left, in: world, scene: scene)
    }

    /// Decision 578: the same at `station` (the stop ahead, to build its
    /// surroundings before the train is there).
    public static func lookout(of train: TrainID, at station: StationID, left: Bool = false, in world: GameWorld, scene: Map3DScene) -> Lookout? {
        let stop = (station: station, left: left)
        guard let platform = Map3DNextDeparture.platform(of: train, at: stop.station, in: world),
              let middle = Map3DNextDeparture.middle(of: platform, in: world, scene: scene),
              !scene.trackCover.isInTunnel(middle.point) else { return nil }
        let right = Map3DPoint(-middle.along.z, 0, middle.along.x)
        let partner = world.trackPlatforms(of: stop.station)
            .filter { $0.edge != platform.edge }
            .compactMap { Map3DNextDeparture.middle(of: $0, in: world, scene: scene).map { ($0.point - middle.point).dot(right) } }
            .filter { abs($0) < 15 }
            .min { abs($0) < abs($1) }
        let side: Float = (partner ?? -1) >= 0 ? 1 : -1
        return Lookout(station: stop.station, eye: middle.point + right * (side * stationEyeAcross) + Map3DPoint(0, stationEyeHeight, 0),
                       left: stop.left)
    }
}

extension GameWorld {
    /// Decision 578: the stop train `id` runs to, or, standing at one, the
    /// one after it; `nil` for a train with no service or a one-stop one.
    public func map3DStopAhead(of id: TrainID) -> StationID? {
        guard let train = train(id: id), let execution = train.execution, train.timetable.indices.contains(execution.stop) else { return nil }
        switch execution {
        case .travellingToStop(let stop, _):
            return train.timetable[stop].station
        case .waitingAtStop(let stop, _):
            // Review L9-6: the next stop of another station; a there-and-back
            // timetable standing at its last row wraps round to the same one.
            let count = train.timetable.count
            for step in 1..<max(count, 1) {
                let next = train.timetable[(stop + step) % count].station
                if next != train.timetable[stop].station { return next }
            }
            return nil
        }
    }

    /// Review L9-6: how many metres off the stop the station view watches
    /// train `id` from is, for whether the view is offered: 0 while it
    /// stands at one (it watches this stop, here), else as
    /// ``map3DMetresToStopAhead(of:)``.
    public func map3DMetresToLookoutStop(of id: TrainID) -> Double? {
        if case .waitingAtStop? = train(id: id)?.execution { return 0 }
        return map3DMetresToStopAhead(of: id)
    }

    /// Decision 578: how many metres train `id` has to go to the stop
    /// ahead (``map3DStopAhead(of:)``): the rest of its run, or, standing
    /// at a stop, the straight line to the next. `nil` with no stop ahead.
    public func map3DMetresToStopAhead(of id: TrainID) -> Double? {
        guard let ahead = map3DStopAhead(of: id), let train = train(id: id), let execution = train.execution else { return nil }
        let metre = Double(WorldCoordinate.unitsPerMetre)
        if case .travellingToStop = execution, let run = train.times?.run, let curve = runCurve(of: run, for: train.performance) {
            let elapsed = max(0, clock.now.seconds - run.start.seconds)
            let done = elapsed >= run.seconds ? run.length : curve.distance(at: elapsed * 1000)
            return Double(max(run.length - done, 0)) / metre
        }
        guard case .waitingAtStop(let stop, _) = execution, let from = station(id: train.timetable[stop].station),
              let to = station(id: ahead) else { return nil }
        let dx = Double(to.point.x - from.point.x), dy = Double(to.point.y - from.point.y)
        return (dx * dx + dy * dy).squareRoot() / metre
    }
}
