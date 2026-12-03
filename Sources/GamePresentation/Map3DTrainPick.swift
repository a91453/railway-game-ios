import Foundation
import GameCore

/// Playable 3D (Step 1): screen-space hit-testing for player trains on the
/// 3D map, matching the bus/ferry/cable-car pickers so tapping a train body
/// or its nose follows it directly in 3D without bouncing back to 2D.
public enum Map3DTrainPick {
    /// Maximum screen-space distance from the tap point to a train's projected
    /// head or body segment, in points.
    public static let tapReach: Float = 36

    /// Picks the player train drawn nearest to screen point `(x, y)` among
    /// `heads`, within `reach` points.
    ///
    /// Projects each train's head (`point`, `nose`) and — when multi-car body
    /// metadata (`middle`, `length`) is present — its full centerline segment
    /// `[middle - forward * halfLength, middle + forward * halfLength]` into
    /// screen space. Trains inside tunnels are ignored unless `showsUnderground`
    /// is enabled. When multiple trains fall within `reach`, prefers the closest
    /// screen hit (breaking near-ties by camera distance).
    public static func pick(
        atX x: Float,
        y: Float,
        heads: [Map3DTrains.Head],
        camera: Map3DCamera,
        showsUnderground: Bool = false,
        reach: Float = tapReach
    ) -> TrainID? {
        guard reach > 0, !heads.isEmpty else { return nil }
        let matrix = camera.viewProjection
        let eye = camera.eye
        let reachSquared = reach * reach
        var best: (train: TrainID, screenSquared: Float, eyeSquared: Float)?

        for head in heads {
            if head.inTunnel && !showsUnderground { continue }

            var bestScreenSq = Float.greatestFiniteMagnitude
            let pHead = camera.screenPoint(of: head.point, through: matrix)
            let pNose = camera.screenPoint(of: head.nose, through: matrix)
            if let p = pHead {
                bestScreenSq = min(bestScreenSq, pointDistanceSquared(x, y, p.x, p.y))
            }
            if let p = pNose {
                bestScreenSq = min(bestScreenSq, pointDistanceSquared(x, y, p.x, p.y))
            }
            if let a = pHead, let b = pNose {
                bestScreenSq = min(bestScreenSq, segmentDistanceSquared(x, y, a.x, a.y, b.x, b.y))
            }

            if let middle = head.middle {
                let half = max(head.length * 0.5, 4)
                let dir = head.forward.normalized ?? Map3DPoint(0, 0, -1)
                let front = middle + dir * half
                let rear = middle - dir * half
                let pFront = camera.screenPoint(of: front, through: matrix)
                let pMid = camera.screenPoint(of: middle, through: matrix)
                let pRear = camera.screenPoint(of: rear, through: matrix)

                if let p = pMid {
                    bestScreenSq = min(bestScreenSq, pointDistanceSquared(x, y, p.x, p.y))
                }
                if let a = pFront, let b = pMid {
                    bestScreenSq = min(bestScreenSq, segmentDistanceSquared(x, y, a.x, a.y, b.x, b.y))
                }
                if let a = pMid, let b = pRear {
                    bestScreenSq = min(bestScreenSq, segmentDistanceSquared(x, y, a.x, a.y, b.x, b.y))
                }
                if let a = pFront, let b = pRear {
                    bestScreenSq = min(bestScreenSq, segmentDistanceSquared(x, y, a.x, a.y, b.x, b.y))
                }
            }

            guard bestScreenSq <= reachSquared else { continue }
            let refPoint = head.middle ?? head.point
            let d = refPoint - eye
            let eyeSq = d.x * d.x + d.y * d.y + d.z * d.z

            if let current = best {
                // Within a 6-point screen tie band, prefer the train closer to the camera.
                let screenDelta = abs(bestScreenSq.squareRoot() - current.screenSquared.squareRoot())
                if screenDelta <= 6 {
                    if eyeSq < current.eyeSquared {
                        best = (head.train, bestScreenSq, eyeSq)
                    }
                } else if bestScreenSq < current.screenSquared {
                    best = (head.train, bestScreenSq, eyeSq)
                }
            } else {
                best = (head.train, bestScreenSq, eyeSq)
            }
        }
        return best?.train
    }

    private static func pointDistanceSquared(_ px: Float, _ py: Float, _ qx: Float, _ qy: Float) -> Float {
        let dx = px - qx
        let dy = py - qy
        return dx * dx + dy * dy
    }

    private static func segmentDistanceSquared(
        _ px: Float, _ py: Float,
        _ ax: Float, _ ay: Float,
        _ bx: Float, _ by: Float
    ) -> Float {
        let abx = bx - ax
        let aby = by - ay
        let lenSq = abx * abx + aby * aby
        guard lenSq > 1e-6 else { return pointDistanceSquared(px, py, ax, ay) }
        let t = max(0, min(1, ((px - ax) * abx + (py - ay) * aby) / lenSq))
        let cx = ax + abx * t
        let cy = ay + aby * t
        return pointDistanceSquared(px, py, cx, cy)
    }
}

/// Persistent preferences for Playable 3D (Step 1).
public enum Map3DPlayableSettings {
    /// Whether opening a game starts directly in the playable 3D view (opt-in
    /// in Settings so existing 2D flows and UI tests remain unaffected).
    public static let startIn3DKey = "map3D.startIn3D"

    /// Whether a newly entered game should open straight into 3D.
    public static func shouldStartIn3D(
        settingEnabled: Bool,
        shows3D: Bool,
        hasTutorial: Bool,
        isAutomatedTest: Bool = false
    ) -> Bool {
        settingEnabled && shows3D && !hasTutorial && !isAutomatedTest
    }
}
