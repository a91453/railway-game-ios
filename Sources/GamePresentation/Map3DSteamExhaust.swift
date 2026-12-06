import Foundation

// Decision 1189 (TRAIN-SIM-STEAM-RODS): Cross-platform deterministic steam
// exhaust plume emitted from CT273 (`SUMMER`) and Duplex Steam (`STEAM`)
// chimneys. Uses pure portable billboard-quad geometry + standard vertex /
// fragment math (zero Metal-only features, 1:1 portable to Filament/Vulkan),
// 4-chuffs-per-revolution synchronization with driver rotation, distinct
// zero-speed idle wisp vs moving chuff plume, tunnel suppression, and strict
// `Reduce Motion` / `Map3DMicroAnim.Budget` guardrails.

/// Decision 1189: cross-platform deterministic steam exhaust puffs rising from
/// steam locomotive chimneys.
public enum Map3DSteamExhaust {
    /// One camera-facing soft volumetric steam puff in world space.
    /// Packed into 12 floats (48 bytes = 3 × `float4`) for universal 16-byte
    /// alignment across Metal, Vulkan, and Filament shaders.
    public struct Puff: Equatable, Sendable {
        public var centre: Map3DPoint
        /// Billboard half-extent radius in metres.
        public var radius: Float
        /// Linear-ish sRGB base tint derived from existing `Map3DPalette` slots.
        public var red: Float
        public var green: Float
        public var blue: Float
        /// Peak puff opacity in `[0, 1]`.
        public var opacity: Float
        /// Normalized lifetime age in `[0, 1)`.
        public var age: Float
        /// Deterministic lobe rotation phase in `[0, 2π)`.
        public var seed: Float
        /// Chuff strength (`0` idle wisp, `1` full moving blast).
        public var chuff: Float

        public init(
            centre: Map3DPoint,
            radius: Float,
            red: Float,
            green: Float,
            blue: Float,
            opacity: Float,
            age: Float,
            seed: Float,
            chuff: Float
        ) {
            self.centre = centre
            self.radius = radius
            self.red = red
            self.green = green
            self.blue = blue
            self.opacity = opacity
            self.age = age
            self.seed = seed
            self.chuff = chuff
        }

        /// The 12 floats (`3 × float4`) uploaded to the GPU buffer
        /// (`Map3DSteamPuff` in `Map3DShaders.metal`).
        public var floats: [Float] {
            [
                centre.x, centre.y, centre.z, radius,
                red, green, blue, opacity,
                age, seed, chuff, 0,
            ]
        }
    }

    /// Floats per puff in the GPU buffer (3 × `float4` = 48 bytes).
    public static let floatsAPuff = 12
    /// Vertices expanded per puff in the vertex shader (2 triangles = 6 vertices).
    public static let verticesAPuff = 6
    /// Maximum total puffs emitted per frame across all visible steam locomotives.
    public static let maxPuffsPerFrame = 256
    /// Maximum distance from the camera at which steam exhaust is emitted (metres).
    public static let reach: Float = 480
    /// Speed threshold separating gentle idle wisps from chuff-synchronized moving exhaust (m/s).
    public static let movingSpeedThreshold: Float = 0.35

    /// Chimney rim nozzle position in locomotive model space (`+x` front, `+y` left, `+z` up).
    public static func chimneyNozzle(for kind: Map3DSteamRods.Kind) -> Map3DPoint {
        switch kind {
        case .ct273:
            // Measured from `tra-ct273-loco` chimney top ring: x = 4.150, y = 0, z = 3.945.
            return Map3DPoint(4.15, 0, 3.945)
        case .duplex:
            // Measured from `Map3DDuplexSteam` chimney-top: x = 5.75, y = 0, z = 4.53.
            return Map3DPoint(5.75, 0, 4.53)
        }
    }

    /// Base steam colours extracted directly from existing `Map3DPalette` slots
    /// (`sidewalk` warm white for bright steam, `roof` cool pale grey for smoke shadow).
    public static let steamLightColour: UInt32 = Map3DPalette.sidewalk
    public static let steamShadowColour: UInt32 = Map3DPalette.roof

    /// Emits chuff-synchronized (or idle-wisp) steam puffs for all visible
    /// open-air steam locomotives into `frame.steamPuffs`, sorted back-to-front
    /// from `eye` for clean alpha blending.
    ///
    /// - Emits **zero** puffs when `budget.mode == .off` (Reduce Motion / 3D off / critical heat).
    /// - Suppresses exhaust while a locomotive is inside a tunnel (`inTunnel == true`).
    /// - Halves puff density under `.railwayOnly` (Battery Saver / Low Power).
    public static func add(
        _ locomotives: [Map3DSteamRods.Locomotive],
        to frame: inout Map3DTrains.Frame,
        eye: Map3DPoint,
        second: Double,
        travelMetres: [Int: Double] = [:],
        budget: Map3DMicroAnim.Budget,
        reach reachScale: Float = 1
    ) {
        guard budget.mode != .off, !locomotives.isEmpty else { return }
        let effectiveReach = reach * max(reachScale, 0.25) * max(budget.reachScale, 0.5)
        let reducedCount = budget.mode == .railwayOnly

        var emitted: [(distanceSq: Float, puff: Puff)] = []
        emitted.reserveCapacity(min(locomotives.count * 16, maxPuffsPerFrame))

        struct Candidate {
            let loco: Map3DSteamRods.Locomotive
            let dist: Float
        }

        var sortedLocos: [Candidate] = []
        sortedLocos.reserveCapacity(locomotives.count)
        for loco in locomotives where !loco.inTunnel {
            let dist = (loco.centre - eye).length
            if dist.isFinite, dist < effectiveReach {
                sortedLocos.append(Candidate(loco: loco, dist: dist))
            }
        }
        sortedLocos.sort { a, b in
            a.dist != b.dist ? a.dist < b.dist : a.loco.id < b.loco.id
        }

        for entry in sortedLocos {
            guard emitted.count < maxPuffsPerFrame else { break }
            let remaining = maxPuffsPerFrame - emitted.count
            let puffs = puffs(
                for: entry.loco,
                at: second,
                travelMetres: travelMetres[entry.loco.id],
                reduced: reducedCount,
                limit: remaining
            )
            for puff in puffs {
                let dx: Float = puff.centre.x - eye.x
                let dy: Float = puff.centre.y - eye.y
                let dz: Float = puff.centre.z - eye.z
                let distSq: Float = dx * dx + dy * dy + dz * dz
                emitted.append((distSq, puff))
            }
        }

        guard !emitted.isEmpty else { return }
        // Back-to-front painter's order for clean cross-platform alpha blending.
        emitted.sort { $0.distanceSq > $1.distanceSq }
        frame.steamPuffs.append(contentsOf: emitted.map(\.puff))
    }

    /// Generates the deterministic ring of steam puffs for one locomotive at
    /// `second` (and optional cumulative `travelMetres`).
    public static func puffs(
        for locomotive: Map3DSteamRods.Locomotive,
        at second: Double,
        travelMetres: Double? = nil,
        reduced: Bool = false,
        limit: Int = 16
    ) -> [Puff] {
        guard !locomotive.inTunnel, locomotive.transform.count == 16, limit > 0 else { return [] }
        let t = locomotive.transform
        let col0 = Map3DPoint(t[0], t[1], t[2])
        let col1 = Map3DPoint(t[4], t[5], t[6])
        let col2 = Map3DPoint(t[8], t[9], t[10])
        let origin = Map3DPoint(t[12], t[13], t[14])

        let nozzleLocal = chimneyNozzle(for: locomotive.kind)
        let nozzleWorld = origin + col0 * nozzleLocal.x + col1 * nozzleLocal.y + col2 * nozzleLocal.z

        let fwd = Map3DPoint(locomotive.forward.x, 0, locomotive.forward.z).normalized ?? Map3DPoint(1, 0, 0)
        let right = fwd.cross(.up).normalized ?? Map3DPoint(0, 0, 1)

        let speed = locomotive.speed.isFinite ? max(locomotive.speed, 0) : 0
        let isMoving = speed >= movingSpeedThreshold
        let safeSecond = second.isFinite ? second : 0

        let count: Int
        if isMoving {
            count = min(reduced ? 8 : 16, limit)
        } else {
            count = min(reduced ? 3 : 6, limit)
        }
        guard count > 0 else { return [] }

        // 4 chuffs per revolution (2 double-acting cylinders at 90° quartering).
        let circumference = 2.0 * Double.pi * Double(Map3DSteamRods.driverRadius)
        let quarterStep = circumference * 0.25
        let chuffIndexContinuous: Double
        let puffLifetime: Double
        if isMoving {
            if let travel = travelMetres, travel.isFinite {
                chuffIndexContinuous = travel / quarterStep
            } else {
                chuffIndexContinuous = (Double(speed) * safeSecond) / quarterStep
            }
            let chuffHz = min(max(Double(speed) / quarterStep, 1.4), 14.0)
            puffLifetime = min(max(Double(count) / chuffHz, 1.1), 2.8)
        } else {
            // Gentle slow idle wisp (~1.2 puffs/s, ~3.6 s gentle rise).
            chuffIndexContinuous = safeSecond * 1.2 + Double(abs(locomotive.id) % 17) * 0.37
            puffLifetime = 3.6
        }

        let chuffStrength: Float = isMoving ? min(max((speed - movingSpeedThreshold) / 6.0, 0.35), 1.0) : 0
        let lightRGB = unpackRGB(steamLightColour)
        let darkRGB = unpackRGB(steamShadowColour)

        var result: [Puff] = []
        result.reserveCapacity(count)

        let latestChuff = floor(chuffIndexContinuous)
        let frac = chuffIndexContinuous - latestChuff

        for i in 0..<count {
            // Normalized puff age u in (0, 1) across the ring of `count` puffs.
            let u = Float((Double(i) + frac) / Double(count))
            guard u >= 0, u < 1 else { continue }
            let chuffID = Int64(latestChuff) - Int64(i)
            let h1 = deterministicHash(locomotiveID: locomotive.id, index: chuffID, salt: 1189)
            let h2 = deterministicHash(locomotiveID: locomotive.id, index: chuffID, salt: 2377)

            // Vertical buoyant rise with exponential deceleration into ambient air.
            let maxRise: Float = isMoving ? (4.0 + 2.2 * chuffStrength + 0.6 * h1) : (2.3 + 0.6 * h1)
            let rise = maxRise * (1.0 - expf(-2.4 * u))

            // Slipstream drag trails steam backward along `-forward` proportional to speed.
            let trailDistance: Float
            if isMoving {
                let effectiveTrailSpeed = min(speed, 22.0) * 0.58
                trailDistance = effectiveTrailSpeed * Float(puffLifetime) * powf(u, 1.18)
            } else {
                trailDistance = 0.25 * u
            }

            // Gentle deterministic lateral curl so puffs billow naturally instead of lining up rigidly.
            let swayAmp: Float = (isMoving ? 0.55 : 0.22) * u
            let sway = sinf(u * 5.0 + h2 * 2 * Float.pi) * swayAmp

            let centre = nozzleWorld
                + Map3DPoint(0, rise, 0)
                - fwd * trailDistance
                + right * sway

            // Smooth expansion from chimney mouth into billowing cloud.
            let startRadius: Float = isMoving ? 0.24 : 0.18
            let endRadius: Float = isMoving ? (1.15 + 0.30 * chuffStrength) : 0.56
            let radius = startRadius + (endRadius - startRadius) * powf(u, 0.72)

            // Crisp emergence from stack mouth + soft dissipation with age.
            let fadeIn = smoothstep(edge0: 0.0, edge1: 0.09, x: u)
            let fadeOut = powf(max(1.0 - u, 0), 1.55)
            let peakOpacity: Float = isMoving ? (0.48 + 0.24 * chuffStrength) : 0.34
            let opacity = peakOpacity * fadeIn * fadeOut

            // Young exhaust is slightly denser/cooler coal-steam grey, lightening to white vapor as it expands.
            let tintMix = min(max(0.28 + 0.62 * u + 0.10 * h1, 0), 1)
            let r = darkRGB.r + (lightRGB.r - darkRGB.r) * tintMix
            let g = darkRGB.g + (lightRGB.g - darkRGB.g) * tintMix
            let b = darkRGB.b + (lightRGB.b - darkRGB.b) * tintMix

            result.append(Puff(
                centre: centre,
                radius: radius,
                red: r,
                green: g,
                blue: b,
                opacity: opacity,
                age: u,
                seed: h2 * 2 * Float.pi,
                chuff: chuffStrength
            ))
        }
        return result
    }

    /// Camera right and up axes packed into 8 floats (`2 × float4`) for the
    /// cross-platform billboard vertex shader (`Map3DSteamAxes`):
    /// `right.xyz, lights`, `up.xyz, 0`.
    public static func axes(eye: Map3DPoint, target: Map3DPoint, lights: Float) -> [Float] {
        let look = (target - eye).normalized ?? Map3DPoint(0, 0, -1)
        let right = look.cross(.up).normalized ?? Map3DPoint(1, 0, 0)
        let up = right.cross(look).normalized ?? Map3DPoint(0, 1, 0)
        return [right.x, right.y, right.z, lights, up.x, up.y, up.z, 0]
    }

    /// Cross-platform fragment cloud-puff density reference (matches
    /// `map3dSteamPuffFragment` in `Map3DShaders.metal` line-for-line):
    /// soft multi-lobe billowing disc in `[-1, 1]²`, `0` at/outside rim `r ≥ 1`.
    public static func cloudDensity(atX x: Float, y: Float, seed: Float) -> Float {
        let r = hypot(x, y)
        let angle = atan2f(y, x)
        let lobe = 1.0 + 0.14 * cosf(angle * 3.0 + seed) + 0.08 * sinf(angle * 5.0 - seed * 1.7)
        let warped = r / lobe
        let edge = 1.0 - smoothstep(edge0: 0.45, edge1: 1.0, x: warped)
        let core = expf(-2.6 * warped * warped)
        return min(max(edge * (0.55 + 0.45 * core), 0), 1)
    }

    // MARK: - Helpers

    private static func smoothstep(edge0: Float, edge1: Float, x: Float) -> Float {
        guard edge1 > edge0 else { return x >= edge1 ? 1 : 0 }
        let t = min(max((x - edge0) / (edge1 - edge0), 0), 1)
        return t * t * (3 - 2 * t)
    }

    private static func unpackRGB(_ color: UInt32) -> (r: Float, g: Float, b: Float) {
        (
            r: Float(color & 0xFF) / 255,
            g: Float((color >> 8) & 0xFF) / 255,
            b: Float((color >> 16) & 0xFF) / 255
        )
    }

    /// Pure deterministic hash in `[0, 1)` (FNV-1a 32-bit, identical across platforms).
    private static func deterministicHash(locomotiveID: Int, index: Int64, salt: UInt32) -> Float {
        var h: UInt32 = 2_166_136_261 ^ salt
        func mix(_ v: UInt32) {
            var x = v
            for _ in 0..<4 {
                h ^= x & 0xFF
                h &*= 16_777_619
                x >>= 8
            }
        }
        mix(UInt32(truncatingIfNeeded: locomotiveID))
        mix(UInt32(truncatingIfNeeded: index))
        mix(UInt32(truncatingIfNeeded: index >> 32))
        return Float(h & 0x00FF_FFFF) / Float(0x0100_0000)
    }
}
