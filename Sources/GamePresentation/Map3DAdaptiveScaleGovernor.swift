// Decision 2311: how many pixels a point the iPhone's 3D map draws, moved
// smoothly by how the frames really went. Until now it was a few fixed
// steps (``Map3DDrawScale``, ``Map3DThermalPacer/effectiveContentScale(nativeScale:thermalState:powerSaver:sharpest:ride:)``);
// this only ever draws fewer than those ask for, and gives them back once
// the device keeps up again.

/// Holds the 3D map's pixels a point to what the GPU keeps up with.
///
/// Each frame's time and GPU time are gathered over ``windowSeconds``. A
/// window that misses its rate, or whose GPU is over its budget
/// (``Map3DDrawScale/isOver(gpuMilliseconds:aim:)``), is answered with one
/// cut, straight to the scale at which the part of the time that follows
/// the pixels fits; ``steadyWindows`` good ones in a row give back one
/// small step. After any change it rests for ``cooldownSeconds``, and a
/// step up that had to be taken back is remembered, so it does not swing
/// between two scales. Times are told by the caller, so the same calls
/// always give the same answers.
public struct Map3DAdaptiveScaleGovernor: Equatable, Sendable {
    /// The frame time gathered before it is judged.
    public static let windowSeconds = 1.2
    /// How long nothing is measured after the scale changed (the drawables
    /// are made anew, and the GPU's times still tell of the old ones) and
    /// when the measuring begins.
    public static let cooldownSeconds = 2.0
    /// Under this share of the frames aimed for, a window missed its rate
    /// (57 of 60); from the other on it kept it (58.8 of 60).
    public static let missedRate = 0.95
    public static let keptRate = 0.98
    /// A frame longer than this many of the rate's own is a hitch: with one
    /// in it, a window is not steady.
    public static let hitchFrames = 1.5
    /// Of the GPU's budget (``Map3DDrawScale/budget``): what a cut aims for,
    /// and what a window must stay under to step up. A step up from the
    /// second lands under the first, and neither is over the budget.
    public static let safeShare = 0.85
    public static let roomyShare = 0.75
    /// The good windows in a row a step up takes, and its size.
    public static let steadyWindows = 2
    public static let raiseStep = 0.125
    /// The least a cut takes off: a smaller one is not worth new drawables.
    public static let leastCut = 0.05
    /// The least share of the screen's own scale, and the least of all.
    public static let leastShare = 0.5
    public static let leastScale = 1.0
    /// A cut this soon after a step up takes it back: the scale before it
    /// is then the most, for ``firstHold`` seconds, twice as long each time
    /// it happens again, up to ``mostHold``.
    public static let relapseSeconds = 10.0
    public static let firstHold = 30.0
    public static let mostHold = 240.0
    /// Under this share of the budget the GPU has plainly room, as it takes
    /// to forget that scale once its time is up.
    public static let amplyShare = 0.5
    /// A longer time between two frames, in milliseconds, is a pause and
    /// not a frame.
    public static let longestFrame = 250.0
    /// The share of the time that does not follow the pixels (the vertices,
    /// the sun's shadow map) until a change has told it, and how little or
    /// much of it a change may tell.
    public static let firstFixedShare = 0.3
    public static let fixedShares = 0.1...0.6

    /// Whether it holds the scale at all: not on a look that never draws
    /// fewer pixels for the GPU (``Map3DQuality/Plan/lowersWhenOver``).
    public var isOn = true {
        didSet {
            if isOn != oldValue { restart() }
        }
    }

    /// The screen's own pixels a point, and the most the other rules allow
    /// now.
    public private(set) var ceiling = 1.0
    public private(set) var cap = 1.0
    public private(set) var heat = Map3DQuality.Heat.nominal
    /// What it holds the scale to, `nil` until it has cut it.
    private var held: Double?
    /// The scale a step up was taken back to, since when it is the most,
    /// and for how long at least.
    public private(set) var softCap: Double?
    private var softCapSince = 0.0
    public private(set) var hold = 0.0
    /// The share of the time that does not follow the pixels, at the scale
    /// drawn, as the last changes told it.
    public private(set) var fixedShare = Self.firstFixedShare

    private struct Window: Equatable, Sendable {
        var aim: Double
        var frames = 0
        var milliseconds = 0.0
        var longest = 0.0
        var gpuTotal = 0.0
        var gpuFrames = 0

        var framesPerSecond: Double { milliseconds > 0 ? Double(frames) * 1_000 / milliseconds : 0 }
        /// 0 when no frame's was known.
        var gpu: Double { gpuFrames > 0 ? gpuTotal / Double(gpuFrames) : 0 }
    }

    /// The scale and the GPU's time before the last change.
    private struct Reading: Equatable, Sendable {
        var scale: Double
        var gpu: Double
    }

    /// The last step up, from which scale and when.
    private struct Raise: Equatable, Sendable {
        var from: Double
        var time: Double
    }

    private var window = Window(aim: 0)
    private var steady = 0
    private var isResting = true
    private var restBegan: Double?
    private var before: Reading?
    private var raise: Raise?

    public init() {}

    // MARK: - The scale

    private var top: Double { min(ceiling, cap) }
    /// The fewest pixels a point it lowers to: half the screen's own, never
    /// under one, and never more than the other rules allow.
    public var floor: Double { min(top, max(Self.leastScale, ceiling * Self.leastShare)) }
    /// The pixels a point to draw.
    public var scale: Double {
        guard isOn, let held else { return top }
        return min(top, max(held, floor))
    }

    /// The bounds as they are now: the screen's own scale, the most the
    /// other rules allow of it (``Map3DDrawScale``, the heat and the ride's
    /// tier) and the phone's heat. A phone that cooled down may climb again
    /// at once.
    public mutating func bound(ceiling: Double, cap: Double, heat: Map3DQuality.Heat) {
        guard ceiling.isFinite, cap.isFinite, ceiling > 0, cap > 0 else { return }
        let was = scale
        self.ceiling = ceiling
        self.cap = cap
        if heat < self.heat { forget() }
        self.heat = heat
        // What was measured tells of another scale.
        if scale != was { rest() }
    }

    /// Starts anew at the most the bounds allow.
    public mutating func restart() {
        held = nil
        steady = 0
        fixedShare = Self.firstFixedShare
        forget()
        rest()
    }

    private mutating func forget() {
        softCap = nil
        hold = 0
        raise = nil
    }

    private mutating func rest(from time: Double? = nil) {
        window = Window(aim: 0)
        before = nil
        isResting = true
        restBegan = time
    }

    // MARK: - The frames

    /// Takes one drawn frame: the time since the one before it, the GPU's
    /// (0: not known), both in milliseconds, and the frames a second aimed
    /// for, `nil` while they are held back on purpose or drawn for a
    /// picture, which say nothing of what the device can draw. Whether the
    /// scale changed.
    @discardableResult
    public mutating func note(frameMilliseconds frame: Double, gpuMilliseconds gpu: Double, aim: Double?, at time: Double) -> Bool {
        guard isOn, let aim, aim > 0, frame > 0, frame <= Self.longestFrame else { return false }
        if isResting {
            guard let began = restBegan else {
                restBegan = time
                return false
            }
            guard time - began >= Self.cooldownSeconds else { return false }
            isResting = false
        }
        if window.aim != aim { window = Window(aim: aim) }
        window.frames += 1
        window.milliseconds += frame
        window.longest = max(window.longest, frame)
        if gpu > 0, gpu.isFinite {
            window.gpuTotal += gpu
            window.gpuFrames += 1
        }
        // A thousandth of a millisecond for the sum's rounding.
        guard window.milliseconds >= Self.windowSeconds * 1_000 - 0.001 else { return false }
        let full = window
        window = Window(aim: aim)
        return judge(full, at: time)
    }

    private mutating func judge(_ window: Window, at time: Double) -> Bool {
        calibrate(window)
        let rate = window.framesPerSecond, gpu = window.gpu, interval = 1_000 / window.aim
        if rate < window.aim * Self.missedRate || Map3DDrawScale.isOver(gpuMilliseconds: gpu, aim: window.aim) {
            steady = 0
            return cut(window, at: time)
        }
        let budget = interval * Map3DDrawScale.budget
        guard rate >= window.aim * Self.keptRate, window.longest <= interval * Self.hitchFrames, gpu > 0, gpu < budget * Self.roomyShare else {
            steady = 0
            return false
        }
        steady += 1
        guard steady >= Self.steadyWindows, scale < top else { return false }
        if let softCap, scale >= softCap {
            guard time - softCapSince >= hold, gpu < budget * Self.amplyShare else { return false }
            self.softCap = nil
        }
        let from = scale
        change(to: min(from + Self.raiseStep, top, softCap ?? top), gpu: gpu, at: time)
        raise = Raise(from: from, time: time)
        return true
    }

    /// The scale at which `load` milliseconds at `scale`, `fixedShare` of
    /// them the same whatever the pixels, take `safe`:
    /// `scale × √((safe − fixed) ÷ (load − fixed))`; 0 when the fixed part
    /// alone takes as long.
    static func fitting(scale: Double, load: Double, safe: Double, fixedShare: Double) -> Double {
        let fixed = load * fixedShare
        guard safe > fixed, load > fixed else { return 0 }
        return scale * ((safe - fixed) / (load - fixed)).squareRoot()
    }

    private mutating func cut(_ window: Window, at time: Double) -> Bool {
        // By the GPU's time; by the frame's while that is not known.
        let interval = 1_000 / window.aim, gpu = window.gpu
        let load = gpu > 0 ? gpu : 1_000 / window.framesPerSecond
        let safe = gpu > 0 ? interval * Map3DDrawScale.budget * Self.safeShare : interval
        // A GPU already that quick is not what the frames wait for (the
        // CPU is): fewer pixels would only blur the map.
        guard load > safe, scale > floor else { return false }
        var wanted = min(Self.fitting(scale: scale, load: load, safe: safe, fixedShare: fixedShare), scale - Self.leastCut)
        if let raise, time - raise.time <= Self.relapseSeconds {
            softCap = raise.from
            softCapSince = time
            hold = hold > 0 ? min(hold * 2, Self.mostHold) : Self.firstHold
            wanted = min(wanted, raise.from)
        }
        raise = nil
        change(to: max(wanted, floor), gpu: gpu, at: time)
        return true
    }

    private mutating func change(to wanted: Double, gpu: Double, at time: Double) {
        let was = Reading(scale: scale, gpu: gpu)
        held = wanted
        steady = 0
        rest(from: time)
        before = was
    }

    /// The first window after a change tells how much of the GPU's time
    /// followed the pixels: `k = (g₁ − g₂) ÷ (s₁² − s₂²)`, the rest,
    /// `g₂ − k·s₂²`, did not. Only half believed, since the scene moved on
    /// meanwhile, and not at all when the time went the other way.
    private mutating func calibrate(_ window: Window) {
        guard let before else { return }
        self.before = nil
        let now = scale, gpu = window.gpu, pixels = before.scale * before.scale - now * now
        guard before.gpu > 0, gpu > 0, pixels != 0 else { return }
        let each = (before.gpu - gpu) / pixels
        guard each > 0 else { return }
        let share = min(max((gpu - each * now * now) / gpu, Self.fixedShares.lowerBound), Self.fixedShares.upperBound)
        fixedShare = (fixedShare + share) / 2
    }
}
