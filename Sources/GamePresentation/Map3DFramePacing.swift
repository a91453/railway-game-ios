import Foundation

/// Playable 3D (Step 1): thermal- and battery-friendly frame pacing for when
/// the 3D map stays open as the primary screen.
///
/// Lowers the target FPS when a management sheet covers the 3D scene or when
/// the simulation is paused and the camera has been still, then snaps straight
/// back to the quality plan's full FPS on any gesture, resume or sheet dismiss.
public enum Map3DFramePacing {
    /// Target FPS while an opaque/modal management sheet covers the 3D map.
    public static let sheetCoveredFPS = 15
    /// Target FPS while the game clock is paused and the camera is resting.
    public static let pausedIdleFPS = 20
    /// Seconds of camera stillness before idle throttling engages.
    public static let idleDelaySeconds: Double = 1.2

    /// Effective frame-rate target for the Metal view, never exceeding `base`.
    public static func targetFramesPerSecond(
        base: Int,
        coveredBySheet: Bool,
        isPaused: Bool,
        isCameraStill: Bool,
        isFollowing: Bool
    ) -> Int {
        let clampedBase = max(1, base)
        if coveredBySheet {
            return min(clampedBase, sheetCoveredFPS)
        }
        if isPaused && isCameraStill && !isFollowing {
            return min(clampedBase, pausedIdleFPS)
        }
        return clampedBase
    }

    /// Whether `effectiveFPS` is intentionally throttled below `base` (in which
    /// case the load governor must not treat the lower rate as GPU overload).
    public static func isThrottled(base: Int, effective: Int) -> Bool {
        effective < max(1, base)
    }
}

/// Tracks camera pose changes so ``Map3DFramePacing`` knows when the 3D view
/// has been visually still for at least ``Map3DFramePacing/idleDelaySeconds``.
public struct Map3DIdleCameraTracker: Equatable, Sendable {
    private var lastTarget: Map3DPoint?
    private var lastEye: Map3DPoint?
    private var lastDistance: Float?
    private var lastHeading: Float?
    /// Decision 1267: the picture's move aside for an open panel
    /// (``Map3DCamera/framingShift``); its easing is camera motion too.
    private var lastFramingShift: CameraFramingShift?
    private var lastActivityTime: Double = 0
    private var hasRecorded = false

    public init() {}

    /// Marks user interaction (gesture start/move) so full FPS wakes immediately.
    public mutating func noteActivity(at time: Double) {
        lastActivityTime = time
        hasRecorded = true
    }

    /// Updates the tracker with the current camera pose and returns whether the
    /// camera has remained still for at least `idleDelay` seconds.
    public mutating func isStill(
        camera: Map3DCamera,
        at time: Double,
        idleDelay: Double = Map3DFramePacing.idleDelaySeconds
    ) -> Bool {
        let eye = camera.eye
        let moved: Bool
        if let prevTarget = lastTarget,
           let prevEye = lastEye,
           let prevDist = lastDistance,
           let prevHeading = lastHeading,
           let prevShift = lastFramingShift {
            let dt = camera.target - prevTarget
            let de = eye - prevEye
            moved = (dt.x * dt.x + dt.y * dt.y + dt.z * dt.z) > 1e-4
                || (de.x * de.x + de.y * de.y + de.z * de.z) > 1e-4
                || abs(camera.distance - prevDist) > 0.05
                || abs(camera.heading - prevHeading) > 1e-4
                || abs(camera.framingShift.x - prevShift.x) > 1e-4
                || abs(camera.framingShift.y - prevShift.y) > 1e-4
        } else {
            moved = true
        }

        lastTarget = camera.target
        lastEye = eye
        lastDistance = camera.distance
        lastHeading = camera.heading
        lastFramingShift = camera.framingShift

        if moved || !hasRecorded {
            lastActivityTime = time
            hasRecorded = true
            return false
        }
        return (time - lastActivityTime) >= idleDelay
    }
}
