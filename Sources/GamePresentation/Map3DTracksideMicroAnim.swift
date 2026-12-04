import Foundation
import GameCore

// Phase 4b (docs/research/MAP3D_TRAIN_FIRST_TIERING_PERF_ANIM_SPEC_2026-12-03.md §3.5):
// First batch of corridor & freight-yard rigid-body micro-animations.
// Pure rigid-body transforms (zero skinning, zero GameCore/save changes),
// shared instancing (1 draw call per model city-wide), deterministic phase
// staggering, and strict Map3DMicroAnim.Budget thermal/low-power/Reduce Motion
// guardrails.

/// Trackside and freight-yard rigid-body micro-animations emitted each frame
/// into ``Map3DTrains/Frame/instances`` and ``Map3DTrains/Frame/lamps``.
public enum Map3DTracksideMicroAnim {
    /// Model names registered in ``Map3DModelPack/standard`` for the freight
    /// yard gantry crane's sliding trolley, hoist cables, and spreader.
    public static let gantryTrolleyName = "freight-gantry-trolley"
    public static let gantryTrolleyFarName = "freight-gantry-trolley-far"

    /// Canonical rest offset along the gantry girder (+z in crane space,
    /// matching the original static trolley at `z = -0.7`).
    public static let gantryRestOffset: Float = -0.7
    /// Start of the trolley's animated sweep along the girder (`[-1.9, +0.9]`,
    /// safely clear of the legs at `±3.0` and the operator cab at `+1.85..+3.35`).
    public static let gantrySweepStart: Float = -1.9
    /// Total peak-to-peak travel of the gantry trolley along the girder, metres.
    public static let gantryTravel: Float = 2.8
    /// Full back-and-forth cycle duration, seconds (with smooth dwell at ends).
    public static let gantryPeriod: Float = 24
    /// Dwell share at each end of the girder sweep (container lift/lower pause).
    public static let gantryDwell: Float = 0.25

    /// Gantry crane local origin inside ``Map3DFreightYard`` container yard
    /// space (`Map3DFreightYard.containerYard` places the frame at
    /// `(-4, 0.15, -12.4)` facing `+z`).
    static let gantryYardLocalOrigin = Map3DPoint(-4, 0.15, -12.4)

    /// Pure axis-aligned box geometry (no `sin`/`cos`, bit-identical hash on
    /// macOS and Linux) for the shared gantry crane trolley + spreader.
    static func gantryTrolleyModel(far: Bool) -> Map3DModelPack.Model {
        var kit = StationKitBuilder()
        let steel = StationKitBuilder.steel
        let yellow = StationKitBuilder.worksYellow
        // Trolley carriage riding atop the twin yellow girders (y = 6.15).
        kit.box(0, 6.15, 0, 3.7, 0.8, 0.20, steel)
        // Spreader beam hanging above the single-high container row (y = 3.15).
        kit.box(0, 3.15, 0, 3.0, 1.1, 0.22, yellow)
        if !far {
            // Twin hoist cables as crisp square rods (avoids cylinder sin/cos).
            for x: Float in [-1.2, 1.2] {
                kit.box(x, 3.30, 0, 0.055, 0.055, 2.85, StationKitBuilder.ink)
            }
            // Small crane trolley warning beacon on top of carriage (approved palette slot).
            kit.box(0, 6.35, 0, 0.18, 0.18, 0.16, Map3DScene.Builder.barrierRed)
        }
        let name = far ? gantryTrolleyFarName : gantryTrolleyName
        return Map3DLook.restyle(.flat(named: name, from: kit.mesh))
    }

    /// Models added to ``Map3DModelPack/standard`` (near then far).
    static var drawn: [Map3DModelPack.Model] {
        [gantryTrolleyModel(far: false), gantryTrolleyModel(far: true)]
    }

    /// Computes the trolley's girder offset (in metres along crane `+z`) at
    /// `second` with deterministic `phase`, returning ``gantryRestOffset`` when
    /// `still` is `true`.
    public static func gantryOffset(at second: Double, phase: Float, still: Bool) -> Float {
        guard !still else { return gantryRestOffset }
        let motion = Map3DTurningPart.Motion.slide(
            direction: .up,
            travelMetres: gantryTravel,
            periodSeconds: gantryPeriod,
            dwellFraction: gantryDwell
        )
        let part = Map3DTurningPart(name: gantryTrolleyName, palette: [], encoded: [:], pivot: (0, 0, 0), motion: motion, category: .scenery)
        let delta = part.localTransform(at: second, phase: phase, still: false).offset.2
        return gantrySweepStart + delta
    }

    /// Emits budget-governed animated gantry crane trolleys (and subtle night
    /// warning beacons into `frame.lamps`) for all container freight yards in
    /// `yards`. Freezes at canonical rest pose past `animReach`, over budget,
    /// or under `.railwayOnly` / `.off`; culls past `.scenery.farReach`.
    @discardableResult
    public static func addFreightCranes(
        _ yards: [Map3DFreightYard.Place],
        to frame: inout Map3DTrains.Frame,
        pack: Map3DModelPack,
        eye: Map3DPoint,
        second: Double,
        lit: Bool,
        budget: Map3DMicroAnim.Budget,
        reach: Float = 1
    ) -> Map3DMicroAnim.FrameUsage {
        var usage = Map3DMicroAnim.FrameUsage()
        guard !yards.isEmpty else { return usage }
        let nearIndex = pack.index(of: gantryTrolleyName)
        let farIndex = pack.index(of: gantryTrolleyFarName)
        guard nearIndex != nil || farIndex != nil else { return usage }

        let category = Map3DTurningPart.Category.scenery
        struct Candidate {
            let stationRaw: Int
            let craneOrigin: Map3DPoint
            let yardForward: Map3DPoint
            let yardRight: Map3DPoint
            let distance: Float
        }

        var candidates: [Candidate] = []
        candidates.reserveCapacity(yards.count)
        for yard in yards where yard.product != .materials {
            let yardForward = Map3DPoint(yard.forward.x, 0, yard.forward.z).normalized ?? Map3DPoint(1, 0, 0)
            let yardRight = yardForward.cross(.up)
            let craneOrigin = yard.centre
                + yardForward * gantryYardLocalOrigin.x
                + Map3DPoint(0, gantryYardLocalOrigin.y, 0)
                + yardRight * gantryYardLocalOrigin.z
            let distance = (craneOrigin - eye).length
            if distance >= category.farReach {
                usage.culledParts += 1
                continue
            }
            candidates.append(Candidate(
                stationRaw: yard.station.rawValue,
                craneOrigin: craneOrigin,
                yardForward: yardForward,
                yardRight: yardRight,
                distance: distance
            ))
        }

        candidates.sort { a, b in
            a.distance != b.distance ? a.distance < b.distance : a.stationRaw < b.stationRaw
        }

        let detailReach = budget.mode == .off ? reach : reach * max(budget.reachScale, 0.5)
        for item in candidates {
            let useFar = item.distance >= category.nearReach * detailReach
            guard let model = (useFar ? farIndex ?? nearIndex : nearIndex ?? farIndex) else { continue }
            let tris = pack.models[model].triangleCount
            let inAnimRange = item.distance < category.animReach * reach * budget.reachScale
            let canAnimate = inAnimRange
                && budget.allowsMotion(of: category)
                && usage.activeParts + 1 <= budget.maxActiveParts
                && usage.activeTriangles + tris <= budget.maxTriangles
            let still = !canAnimate
            if canAnimate {
                usage.activeParts += 1
                usage.activeTriangles += tris
            } else {
                usage.staticParts += 1
            }

            let phase = Map3DMicroAnim.phaseOffset(foot: item.craneOrigin, partIndex: 0)
            let offsetZ = gantryOffset(at: second, phase: phase, still: still)
            // Model space (+x along rail, +y left = -craneZ = +yardFwd, +z up)
            // maps to world basis (yardRight, yardForward, up).
            let pos = item.craneOrigin - item.yardForward * offsetZ
            let transform: [Float] = [
                item.yardRight.x, item.yardRight.y, item.yardRight.z, 0,
                item.yardForward.x, item.yardForward.y, item.yardForward.z, 0,
                0, 1, 0, 0,
                pos.x, pos.y, pos.z, 1,
            ]
            frame.instances.append(Map3DInstance(model: model, transform: transform, stripe: (1, 1, 1)))
            usage.instancesAdded += 1

            // Subtle 0.5 Hz slow-flashing top crane warning beacon at night.
            if lit, canAnimate, item.distance < Map3DGlow.reach {
                let pulsePhase = (second * 0.5 + Double(phase)).truncatingRemainder(dividingBy: 1)
                let normalized = pulsePhase < 0 ? pulsePhase + 1 : pulsePhase
                if normalized < 0.45 {
                    let beaconPos = pos + Map3DPoint(0, 6.48, 0)
                    frame.lamps.append(Map3DGlow.Spot(centre: beaconPos, radius: 0.9, red: 1.0, green: 0.30, blue: 0.14, strength: 0.9))
                }
            }
        }
        return usage
    }
}
