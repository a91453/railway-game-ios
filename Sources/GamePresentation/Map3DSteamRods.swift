import Foundation

// Decision 1189 (TRAIN-SIM-STEAM-RODS): Phase 4b rigid-body 8-part rod and
// Walschaerts valve-gear micro-animation for Taiwan Railway's CT273 steam
// locomotive (`SUMMER`). Preserves the studio CT273 locomotive silhouette and
// bit-locked `Map3DModelPack` entries untouched while layering the 8-part
// running-gear assembly (adapted from Chien's self-made `rail_c` 8-part steam
// decomposition) with exact 90° left-right quartering, slider-crank kinematics,
// and strict `Map3DMicroAnim.Budget` thermal / low-power / Reduce Motion
// guardrails. Pure rigid-body flat-shaded geometry (zero skinning, zero
// Metal-only features, 100% existing `Map3DPalette` / `Map3DCT273` colours).

/// Decision 1189: animated 8-part rod and Walschaerts valve-gear assembly for
/// the CT273 steam locomotive, governed by Phase 4b ``Map3DMicroAnim``.
public enum Map3DSteamRods {
    /// Steam locomotive archetypes tracked for running gear and exhaust.
    public enum Kind: String, CaseIterable, Sendable {
        /// Taiwan Railway CT273 (4-6-2 Pacific, `SUMMER`): full 8-part rod and
        /// Walschaerts valve-gear animation + chimney exhaust.
        case ct273
        /// Duplex steam locomotive (`STEAM`): chimney exhaust only (body keeps
        /// its procedural duplex layout).
        case duplex
    }

    /// The eight rigid-body parts of Chien's `rail_c` steam decomposition
    /// adapted to CT273's 4-6-2 running gear.
    public enum Part: String, CaseIterable, Sendable {
        /// Driving-wheel crankpin bosses and rotating counterweights (3 axles).
        case driverCrank
        /// Leading 4-wheel bogie and trailing 2-wheel truck rotating hubs.
        case smallWheel
        /// Parallel-crank coupling rod linking all three driving axles.
        case couplingRod
        /// Slider-crank main connecting rod, crosshead, and piston rod.
        case mainRod
        /// 90°-lagging return crank and eccentric rod.
        case eccentricRod
        /// Trunnion-pivoted oscillating Walschaerts expansion link.
        case expansionLink
        /// Die-block radius rod from expansion link to combination lever.
        case radiusRod
        /// Combination lever, union link, and steam-chest valve stem.
        case combinationLever
    }

    /// Locomotive side in model space (`+y` left, `-y` right).
    public enum Side: Int, CaseIterable, Sendable {
        case right = -1
        case left = 1

        /// Signed lateral multiplier (`-1` right, `+1` left).
        public var sign: Float { Float(rawValue) }

        /// Right-lead 90° quartering phase offset in radians (`0` on right,
        /// `-π/2` on left) so the two double-acting cylinders never stall on
        /// dead centre and produce four evenly spaced exhaust chuffs per turn.
        public var quarteringOffset: Float {
            self == .right ? 0 : -Float.pi * 0.5
        }
    }

    /// A steam locomotive placed in the current 3D frame.
    public struct Locomotive: Equatable, Sendable {
        public let id: Int
        public let kind: Kind
        /// 16-float column-major model-to-world matrix (`+x` forward, `+y` left, `+z` up).
        public let transform: [Float]
        /// Locomotive midpoint in world space.
        public let centre: Map3DPoint
        /// Unit forward direction in world space (horizontal).
        public let forward: Map3DPoint
        /// Current running speed in metres per second (`0` when standing).
        public let speed: Float
        /// Whether the locomotive is currently inside a tunnel bore.
        public let inTunnel: Bool
        /// Whether the locomotive is drawn with its far LOD (`≥ 500 m`).
        public let isFar: Bool

        public init(
            id: Int,
            kind: Kind,
            transform: [Float],
            centre: Map3DPoint,
            forward: Map3DPoint,
            speed: Float,
            inTunnel: Bool = false,
            isFar: Bool = false
        ) {
            self.id = id
            self.kind = kind
            self.transform = transform
            self.centre = centre
            self.forward = forward
            self.speed = speed
            self.inTunnel = inTunnel
            self.isFar = isFar
        }
    }

    /// Planar `(x, z)` coordinate in locomotive model space (`+x` front, `+z` up).
    public struct Pin: Equatable, Sendable {
        public let x: Float
        public let z: Float

        public init(x: Float, z: Float) {
            self.x = x
            self.z = z
        }

        public func distance(to other: Pin) -> Float {
            hypot(other.x - x, other.z - z)
        }
    }

    /// Closed-form kinematic pose for one side of the CT273 8-part assembly at
    /// a given driver rotation angle.
    public struct Pose: Equatable, Sendable {
        public let side: Side
        /// Side crank angle wrapped to `[0, 2π)`.
        public let crankAngle: Float
        /// Leading truck wheel rotation angle wrapped to `[0, 2π)`.
        public let leadingWheelAngle: Float
        /// Trailing truck wheel rotation angle wrapped to `[0, 2π)`.
        public let trailingWheelAngle: Float
        /// Driving axle crankpin centres (rear, main, front).
        public let rearCrankPin: Pin
        public let mainCrankPin: Pin
        public let frontCrankPin: Pin
        /// Crosshead wrist pin on the horizontal slidebar (`z == driverAxleZ`).
        public let crossheadPin: Pin
        /// Main connecting rod pitch angle in radians (`atan2(dz, dx)`).
        public let mainRodAngle: Float
        /// Return crank eccentric pin (90° lagging behind the main crankpin).
        public let eccentricPin: Pin
        /// Expansion link oscillation angle in radians about its trunnion.
        public let linkSwingAngle: Float
        /// Bottom tail pin of the expansion link (driven by eccentric rod).
        public let linkTailPin: Pin
        /// Die-block pin inside the expansion link (drives radius rod).
        public let linkDiePin: Pin
        /// Top pin of the combination lever (driven by radius rod).
        public let leverTopPin: Pin
        /// Bottom pin of the combination lever (driven by crosshead union link).
        public let leverBottomPin: Pin
        /// Steam-chest valve stem pin on the combination lever.
        public let valveStemPin: Pin
    }

    // MARK: - CT273 Measured Geometry (metres, model space: +x front, +y left, +z up)

    /// Driving axle longitudinal positions measured from `tra-ct273-loco`
    /// (4-6-2 Pacific, exact 2.00 m pitch, 4.00 m coupled wheelbase).
    public static let driverAxleXs: [Float] = [-3.05, -1.05, 0.95]
    /// Rear, main (middle), and front driver axle X coordinates.
    public static let rearDriverX: Float = -3.05
    public static let mainDriverX: Float = -1.05
    public static let frontDriverX: Float = 0.95
    /// Driving axle height above railhead (`tra-ct273-loco` wheel centre).
    public static let driverAxleZ: Float = 0.875
    /// Driving wheel tread radius (`tra-ct273-loco` rim diameter 1.73 m; real CT273 1,750 mm).
    public static let driverRadius: Float = 0.865
    /// Crankpin throw radius (authentic CT273 / C57 660 mm piston stroke → 0.330 m radius).
    public static let crankRadius: Float = 0.330
    /// Main connecting rod centre-to-centre length from main crankpin to crosshead wrist pin.
    public static let mainRodLength: Float = 3.150
    /// Longitudinal X coordinate of the cylinder rear stuffing box (piston rod entry, inside cylinder block).
    public static let cylinderGlandX: Float = 3.400

    /// Leading 4-wheel bogie axles (`tra-ct273-loco` front truck).
    public static let leadingAxleXs: [Float] = [3.15, 5.15]
    public static let leadingAxleZ: Float = 0.430
    public static let leadingWheelRadius: Float = 0.420

    /// Trailing 2-wheel truck axle (`tra-ct273-loco` firebox truck).
    public static let trailingAxleX: Float = -5.35
    public static let trailingAxleZ: Float = 0.500
    public static let trailingWheelRadius: Float = 0.490

    /// Walschaerts valve-gear geometry adapted to CT273's frame.
    public static let eccentricRadius: Float = 0.145
    public static let trunnionPin = Pin(x: 0.55, z: 1.24)
    public static let linkTailLength: Float = 0.28
    public static let linkTopLength: Float = 0.24
    public static let linkDieOffset: Float = 0.15
    public static let maxLinkSwingRadians: Float = 0.48
    public static let leverNominalX: Float = 2.82
    public static let leverTopZ: Float = 1.38
    public static let leverBottomZ: Float = 0.72
    public static let valveStemZ: Float = 1.26
    public static let steamChestX: Float = 3.45

    /// Lateral (`|y|`) clearance planes proud of CT273's static wheel rims
    /// (`0.642 m`) and tucked well inside the `1.48 m` locomotive half-width.
    public static let wheelHubY: Float = 0.675
    public static let couplingRodY: Float = 0.925
    public static let mainRodY: Float = 0.985
    public static let eccentricRodY: Float = 1.045
    public static let expansionLinkY: Float = 1.055
    public static let radiusRodY: Float = 1.065
    public static let combinationLeverY: Float = 1.075

    /// Distance beyond which rods skip active animation or drawing (metres).
    public static let animReach: Float = 220
    public static let drawReach: Float = 320

    /// Exact triangle count emitted per CT273 locomotive (both sides, 8 parts).
    public static let trianglesPerLocomotive = 528

    // MARK: - Approved Existing Palette Colours (Zero New Hex Literals)

    /// Crimson red rods matching `Map3DCT273.meshPalette[2]` (`CableParts.Paint.red`).
    public static let rodRed: UInt32 = CableParts.Paint.red
    /// White wheel rim/index accent matching `Map3DCT273.meshPalette[1]`.
    public static let rimWhite: UInt32 = CableParts.Paint.white
    /// Polished steel connecting links and piston rod.
    public static let polishedSteel: UInt32 = Map3DPalette.tankSteel
    /// Structural steel bosses and valve-gear pins.
    public static let hardwareSteel: UInt32 = Map3DPalette.steel
    /// Dark iron counterweights, hubs, and crosshead block.
    public static let ironDark: UInt32 = Map3DPalette.dark

    /// All palette colours used by this assembly (verified by tests against `Map3DPalette` / `Map3DCT273`).
    public static let usedColours: [UInt32] = [rodRed, rimWhite, polishedSteel, hardwareSteel, ironDark]

    // MARK: - Wheel Angle & Closed-Form Kinematics

    /// Wraps an angle in radians cleanly into `[0, 2π)` (returns `0` for non-finite input).
    public static func wrapAngle(_ radians: Float) -> Float {
        guard radians.isFinite else { return 0 }
        let tau = 2 * Float.pi
        let wrapped = radians.truncatingRemainder(dividingBy: tau)
        return wrapped < 0 ? wrapped + tau : wrapped
    }

    /// Converts cumulative distance travelled (metres) to forward wheel
    /// rotation angle in `[0, 2π)` (zero slip: `α = s / R`).
    public static func wheelAngle(travelMetres: Double, wheelRadius: Float = driverRadius) -> Float {
        guard travelMetres.isFinite, wheelRadius.isFinite, wheelRadius > 1e-4 else { return 0 }
        let tau = 2.0 * Double.pi
        let raw = (travelMetres / Double(wheelRadius)).truncatingRemainder(dividingBy: tau)
        let positive = raw < 0 ? raw + tau : raw
        return Float(positive)
    }

    /// Identifies whether a model name in ``Map3DModelPack`` is a tracked steam locomotive head.
    public static func locomotiveKind(forModelName name: String) -> (kind: Kind, isFar: Bool)? {
        switch name {
        case "set-SUMMER-head": return (.ct273, false)
        case "set-SUMMERFar-head": return (.ct273, true)
        case "set-STEAM-head": return (.duplex, false)
        case "set-STEAMFar-head": return (.duplex, true)
        default: return nil
        }
    }

    /// Computes the exact closed-form kinematic pose for `side` given the
    /// right-hand reference driver rotation angle `driverAngle` (radians).
    ///
    /// Forward motion (`+x`) increases `driverAngle`, rotating the wheel
    /// clockwise when viewed from the right (`-y`) side:
    /// `dx = r * sin(α)`, `dz = r * cos(α)` so the top (`α = 0`) moves `+x`
    /// and the rail contact (`α = π`) moves `-x` relative to the axle.
    public static func pose(driverAngle: Float, side: Side) -> Pose {
        let baseAngle = driverAngle.isFinite ? driverAngle : 0
        let alpha = wrapAngle(baseAngle + side.quarteringOffset)
        let sinA = sinf(alpha)
        let cosA = cosf(alpha)

        let dx = crankRadius * sinA
        let dz = crankRadius * cosA

        // Part 1 & 3: Three coupled driver crankpins moving in exact parallel circles.
        let rearPin = Pin(x: rearDriverX + dx, z: driverAxleZ + dz)
        let mainPin = Pin(x: mainDriverX + dx, z: driverAxleZ + dz)
        let frontPin = Pin(x: frontDriverX + dx, z: driverAxleZ + dz)

        // Part 4: Exact slider-crank crosshead wrist pin on the horizontal slidebar.
        let rodSq = mainRodLength * mainRodLength - dz * dz
        let rodSpan = max(rodSq, 1e-6).squareRoot()
        let crosshead = Pin(x: mainPin.x + rodSpan, z: driverAxleZ)
        let mainRodAngle = atan2f(crosshead.z - mainPin.z, crosshead.x - mainPin.x)

        // Part 5: 90°-lagging return crank pin (`α - π/2`):
        // `sin(α - π/2) = -cos(α)`, `cos(α - π/2) = sin(α)`.
        let eccentricPin = Pin(
            x: mainDriverX - eccentricRadius * cosA,
            z: driverAxleZ + eccentricRadius * sinA
        )

        // Part 6: Expansion link oscillates smoothly around its fixed trunnion,
        // driven by the horizontal eccentric throw (bounded inside safe range).
        let rawSwing = ((eccentricPin.x - mainDriverX) / linkTailLength) * 0.85
        let linkSwing = min(max(rawSwing, -maxLinkSwingRadians), maxLinkSwingRadians)
        let sinL = sinf(linkSwing)
        let cosL = cosf(linkSwing)
        let linkTail = Pin(
            x: trunnionPin.x + linkTailLength * sinL,
            z: trunnionPin.z - linkTailLength * cosL
        )
        // Part 7: Die block rides in the lower slot of the expansion link (forward gear).
        let linkDie = Pin(
            x: trunnionPin.x + linkDieOffset * sinL,
            z: trunnionPin.z - linkDieOffset * cosL
        )

        // Part 8: Combination lever combines radius-rod throw (top) and
        // crosshead union-link motion (bottom) to drive the steam-chest valve stem.
        let radiusShift = linkDie.x - trunnionPin.x
        let leverTop = Pin(x: leverNominalX + radiusShift, z: leverTopZ)
        // Crosshead reciprocates symmetrically about `mainDriverX + mainRodLength`.
        let crossheadRestX = mainDriverX + mainRodLength
        let crossheadDelta = (crosshead.x - crossheadRestX) * 0.32
        let leverBottom = Pin(x: leverNominalX + crossheadDelta, z: leverBottomZ)
        let valveRatio = (valveStemZ - leverBottomZ) / (leverTopZ - leverBottomZ)
        let valveStem = Pin(
            x: leverBottom.x + (leverTop.x - leverBottom.x) * valveRatio,
            z: valveStemZ
        )

        // Part 2: Leading & trailing wheels spin faster by exact radius ratio.
        let leadRatio = driverRadius / leadingWheelRadius
        let trailRatio = driverRadius / trailingWheelRadius
        let leadingAngle = wrapAngle(baseAngle * leadRatio + side.quarteringOffset)
        let trailingAngle = wrapAngle(baseAngle * trailRatio + side.quarteringOffset)

        return Pose(
            side: side,
            crankAngle: alpha,
            leadingWheelAngle: leadingAngle,
            trailingWheelAngle: trailingAngle,
            rearCrankPin: rearPin,
            mainCrankPin: mainPin,
            frontCrankPin: frontPin,
            crossheadPin: crosshead,
            mainRodAngle: mainRodAngle,
            eccentricPin: eccentricPin,
            linkSwingAngle: linkSwing,
            linkTailPin: linkTail,
            linkDiePin: linkDie,
            leverTopPin: leverTop,
            leverBottomPin: leverBottom,
            valveStemPin: valveStem
        )
    }

    // MARK: - Smooth Per-Train Travel Integrator

    /// Integrates per-train travel distance smoothly across frames so wheel
    /// rotation and chuff timing stay continuous across speed changes.
    public struct TravelTracker: Sendable {
        private var distances: [Int: Double] = [:]
        private var lastSecond: Double?

        public init() {}

        /// Advances tracked distances to `second` for `locomotives` and returns
        /// the current travel map (metres) keyed by locomotive ID.
        public mutating func step(locomotives: [Locomotive], at second: Double) -> [Int: Double] {
            let dt: Double
            if let prev = lastSecond, second.isFinite, prev.isFinite {
                dt = min(max(second - prev, 0), 0.25)
            } else {
                dt = 0
            }
            lastSecond = second.isFinite ? second : lastSecond

            var active = Set<Int>()
            active.reserveCapacity(locomotives.count)
            for loco in locomotives {
                active.insert(loco.id)
                let speed = loco.speed.isFinite ? max(Double(loco.speed), 0) : 0
                let existing = distances[loco.id] ?? Self.initialOffset(for: loco.id)
                distances[loco.id] = existing + speed * dt
            }
            if distances.count > active.count + 16 {
                distances = distances.filter { active.contains($0.key) }
            }
            return distances
        }

        /// Deterministic per-locomotive starting distance offset so two
        /// CT273 trains never start in identical crank lockstep.
        static func initialOffset(for id: Int) -> Double {
            let circumference = 2.0 * Double.pi * Double(driverRadius)
            let frac = (Double(abs(id) &+ 1) * 0.618_033_988_749_894_9).truncatingRemainder(dividingBy: 1)
            return frac * circumference
        }
    }

    // MARK: - Phase 4b Rigid-Body Emission

    /// Emits budget-governed 8-part rigid-body rod and valve-gear geometry for
    /// CT273 locomotives into `frame.boxes`.
    ///
    /// - Under `budget.mode == .off` (Reduce Motion / critical heat), holds the
    ///   canonical rest pose (`driverAngle = 0`, `activeParts = 0`).
    /// - Under `.railwayOnly` (Battery Saver / Low Power), continues animating
    ///   close-up railway-functional CT273 running gear within budget ceilings.
    /// - Skips far LOD (`isFar == true`) and locomotives beyond `drawReach`.
    @discardableResult
    public static func add(
        _ locomotives: [Locomotive],
        to frame: inout Map3DTrains.Frame,
        eye: Map3DPoint,
        second: Double,
        travelMetres: [Int: Double] = [:],
        budget: Map3DMicroAnim.Budget,
        reach: Float = 1
    ) -> Map3DMicroAnim.FrameUsage {
        var usage = Map3DMicroAnim.FrameUsage()
        guard !locomotives.isEmpty else { return usage }

        let category = Map3DTurningPart.Category.railwayFunctional
        let scale = max(reach, 0.25)
        let effectiveDrawReach = drawReach * scale
        let effectiveAnimReach = animReach * scale * max(budget.reachScale, 0)

        struct Candidate {
            let loco: Locomotive
            let distance: Float
        }

        var candidates: [Candidate] = []
        candidates.reserveCapacity(locomotives.count)
        for loco in locomotives where loco.kind == .ct273 {
            guard !loco.isFar, loco.transform.count == 16 else {
                usage.culledParts += 1
                continue
            }
            let distance = (loco.centre - eye).length
            guard distance.isFinite, distance < effectiveDrawReach else {
                usage.culledParts += 1
                continue
            }
            candidates.append(Candidate(loco: loco, distance: distance))
        }

        candidates.sort { a, b in
            a.distance != b.distance ? a.distance < b.distance : a.loco.id < b.loco.id
        }

        for item in candidates {
            let tris = trianglesPerLocomotive
            let inAnimRange = item.distance < effectiveAnimReach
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

            let angle: Float
            if still {
                angle = 0
            } else if let travel = travelMetres[item.loco.id] {
                angle = wheelAngle(travelMetres: travel)
            } else {
                let speed = item.loco.speed.isFinite ? max(Double(item.loco.speed), 0) : 0
                let travel = speed * (second.isFinite ? second : 0) + TravelTracker.initialOffset(for: item.loco.id)
                angle = wheelAngle(travelMetres: travel)
            }

            let vertexStart = frame.boxes.vertices.count
            appendAssembly(to: &frame.boxes, driverAngle: angle, transform: item.loco.transform)
            frame.boxes.makeNightLit(from: vertexStart)
            usage.instancesAdded += 1
        }
        return usage
    }

    // MARK: - Rigid-Body Mesh Builder (8 Parts × 2 Quartered Sides)

    /// Appends the complete 8-part CT273 rod and valve-gear assembly for both
    /// sides (90° quartered) transformed into world space via `transform`.
    public static func appendAssembly(to mesh: inout Map3DMesh, driverAngle: Float, transform: [Float]) {
        guard transform.count == 16 else { return }
        let basis = TransformBasis(transform)
        for side in Side.allCases {
            let p = pose(driverAngle: driverAngle, side: side)
            appendSide(p, to: &mesh, basis: basis)
        }
    }

    /// Appends all eight parts for one side in locomotive model space,
    /// transforming every vertex through `basis`.
    private static func appendSide(_ p: Pose, to mesh: inout Map3DMesh, basis: TransformBasis) {
        let s = p.side.sign

        // Part 1: Driving wheel rotating counterweights & crankpin bosses (3 axles).
        let wheelDirX = sinf(p.crankAngle)
        let wheelDirZ = cosf(p.crankAngle)
        for axleX in driverAxleXs {
            // Crescent counterweight opposite the crankpin (`-sin α, -cos α`).
            let cwX = axleX - wheelDirX * 0.42
            let cwZ = driverAxleZ - wheelDirZ * 0.42
            let tangentAngle = atan2f(-wheelDirX, wheelDirZ)
            addBar(
                to: &mesh, basis: basis,
                centreX: cwX, centreY: s * wheelHubY, centreZ: cwZ,
                angleXZ: tangentAngle, length: 0.52, thicknessY: 0.042, height: 0.16,
                colour: ironDark
            )
            // Crankpin boss orbiting with the wheel (`+sin α, +cos α`).
            let pinX = axleX + wheelDirX * crankRadius
            let pinZ = driverAxleZ + wheelDirZ * crankRadius
            addBar(
                to: &mesh, basis: basis,
                centreX: pinX, centreY: s * (wheelHubY + 0.08), centreZ: pinZ,
                angleXZ: p.crankAngle, length: 0.14, thicknessY: 0.16, height: 0.14,
                colour: hardwareSteel
            )
        }

        // Part 2: Leading (2 axles) & trailing (1 axle) small wheel rotating index bars.
        for axleX in leadingAxleXs {
            addBar(
                to: &mesh, basis: basis,
                centreX: axleX, centreY: s * wheelHubY, centreZ: leadingAxleZ,
                angleXZ: Float.pi * 0.5 - p.leadingWheelAngle,
                length: leadingWheelRadius * 1.45, thicknessY: 0.036, height: 0.075,
                colour: rimWhite
            )
        }
        addBar(
            to: &mesh, basis: basis,
            centreX: trailingAxleX, centreY: s * wheelHubY, centreZ: trailingAxleZ,
            angleXZ: Float.pi * 0.5 - p.trailingWheelAngle,
            length: trailingWheelRadius * 1.45, thicknessY: 0.036, height: 0.080,
            colour: rimWhite
        )

        // Part 3: Coupling rod (horizontal bar linking rear -> main -> front pins) + main boss.
        addLink(
            to: &mesh, basis: basis,
            from: Pin(x: p.rearCrankPin.x - 0.14, z: p.rearCrankPin.z),
            to: Pin(x: p.frontCrankPin.x + 0.14, z: p.frontCrankPin.z),
            y: s * couplingRodY, thicknessY: 0.046, height: 0.125, colour: rodRed
        )
        addBar(
            to: &mesh, basis: basis,
            centreX: p.mainCrankPin.x, centreY: s * couplingRodY, centreZ: p.mainCrankPin.z,
            angleXZ: 0, length: 0.24, thicknessY: 0.062, height: 0.19,
            colour: polishedSteel
        )

        // Part 4: Main connecting rod, crosshead block, and reciprocating piston rod.
        addLink(
            to: &mesh, basis: basis,
            from: p.mainCrankPin, to: p.crossheadPin,
            y: s * mainRodY, thicknessY: 0.052, height: 0.140, colour: rodRed
        )
        addBar(
            to: &mesh, basis: basis,
            centreX: p.crossheadPin.x, centreY: s * mainRodY, centreZ: p.crossheadPin.z,
            angleXZ: 0, length: 0.34, thicknessY: 0.11, height: 0.24,
            colour: ironDark
        )
        addLink(
            to: &mesh, basis: basis,
            from: p.crossheadPin, to: Pin(x: cylinderGlandX, z: driverAxleZ),
            y: s * mainRodY, thicknessY: 0.056, height: 0.068, colour: polishedSteel
        )

        // Part 5: Return crank (main pin -> eccentric pin) & eccentric rod (eccentric pin -> link tail).
        addLink(
            to: &mesh, basis: basis,
            from: p.mainCrankPin, to: p.eccentricPin,
            y: s * eccentricRodY, thicknessY: 0.040, height: 0.080, colour: hardwareSteel
        )
        addLink(
            to: &mesh, basis: basis,
            from: p.eccentricPin, to: p.linkTailPin,
            y: s * eccentricRodY, thicknessY: 0.036, height: 0.068, colour: polishedSteel
        )

        // Part 6: Oscillating expansion link pivoted at trunnion.
        let linkTop = Pin(
            x: trunnionPin.x - linkTopLength * sinf(p.linkSwingAngle),
            z: trunnionPin.z + linkTopLength * cosf(p.linkSwingAngle)
        )
        addLink(
            to: &mesh, basis: basis,
            from: p.linkTailPin, to: linkTop,
            y: s * expansionLinkY, thicknessY: 0.046, height: 0.105, colour: hardwareSteel
        )

        // Part 7: Radius rod (expansion link die block -> combination lever top).
        addLink(
            to: &mesh, basis: basis,
            from: p.linkDiePin, to: p.leverTopPin,
            y: s * radiusRodY, thicknessY: 0.034, height: 0.064, colour: polishedSteel
        )

        // Part 8: Combination lever, crosshead drop arm + union link, and steam-chest valve stem.
        addLink(
            to: &mesh, basis: basis,
            from: p.leverBottomPin, to: p.leverTopPin,
            y: s * combinationLeverY, thicknessY: 0.036, height: 0.072, colour: rodRed
        )
        addLink(
            to: &mesh, basis: basis,
            from: p.crossheadPin, to: Pin(x: p.crossheadPin.x, z: leverBottomZ),
            y: s * combinationLeverY, thicknessY: 0.032, height: 0.056, colour: ironDark
        )
        addLink(
            to: &mesh, basis: basis,
            from: Pin(x: p.crossheadPin.x, z: leverBottomZ), to: p.leverBottomPin,
            y: s * combinationLeverY, thicknessY: 0.030, height: 0.052, colour: polishedSteel
        )
        addLink(
            to: &mesh, basis: basis,
            from: p.valveStemPin, to: Pin(x: steamChestX, z: valveStemZ),
            y: s * combinationLeverY, thicknessY: 0.036, height: 0.052, colour: polishedSteel
        )
    }

    // MARK: - Rigid Prism Primitives

    private struct TransformBasis {
        let col0: Map3DPoint
        let col1: Map3DPoint
        let col2: Map3DPoint
        let origin: Map3DPoint

        init(_ t: [Float]) {
            col0 = Map3DPoint(t[0], t[1], t[2])
            col1 = Map3DPoint(t[4], t[5], t[6])
            col2 = Map3DPoint(t[8], t[9], t[10])
            origin = Map3DPoint(t[12], t[13], t[14])
        }

        func point(_ x: Float, _ y: Float, _ z: Float) -> Map3DPoint {
            origin + col0 * x + col1 * y + col2 * z
        }

        func normal(_ x: Float, _ y: Float, _ z: Float) -> Map3DPoint {
            (col0 * x + col1 * y + col2 * z).normalized ?? Map3DPoint(0, 1, 0)
        }
    }

    /// Emits a rigid rod bar spanning from `from` to `to` in the XZ plane at lateral `y`.
    private static func addLink(
        to mesh: inout Map3DMesh,
        basis: TransformBasis,
        from a: Pin,
        to b: Pin,
        y: Float,
        thicknessY: Float,
        height: Float,
        colour: UInt32
    ) {
        let dx = b.x - a.x
        let dz = b.z - a.z
        let len = hypot(dx, dz)
        guard len.isFinite, len > 1e-4 else { return }
        addBar(
            to: &mesh, basis: basis,
            centreX: (a.x + b.x) * 0.5, centreY: y, centreZ: (a.z + b.z) * 0.5,
            angleXZ: atan2f(dz, dx),
            length: len, thicknessY: thicknessY, height: height,
            colour: colour
        )
    }

    /// Emits an oriented flat-shaded 6-face rectangular prism (12 triangles,
    /// outward CCW winding) in locomotive model space, transformed by `basis`.
    private static func addBar(
        to mesh: inout Map3DMesh,
        basis: TransformBasis,
        centreX: Float,
        centreY: Float,
        centreZ: Float,
        angleXZ: Float,
        length: Float,
        thicknessY: Float,
        height: Float,
        colour: UInt32
    ) {
        let cu = cosf(angleXZ)
        let su = sinf(angleXZ)
        let hu = length * 0.5
        let hv = thicknessY * 0.5
        let hw = height * 0.5

        // Local right-handed basis in model space:
        // u = (cu, 0, su), v = (0, 1, 0), w = u × v = (-su, 0, cu).
        func corner(_ du: Float, _ dv: Float, _ dw: Float) -> Map3DPoint {
            let mx = centreX + cu * du - su * dw
            let my = centreY + dv
            let mz = centreZ + su * du + cu * dw
            return basis.point(mx, my, mz)
        }

        let p000 = corner(-hu, -hv, -hw)
        let p100 = corner(hu, -hv, -hw)
        let p110 = corner(hu, hv, -hw)
        let p010 = corner(-hu, hv, -hw)
        let p001 = corner(-hu, -hv, hw)
        let p101 = corner(hu, -hv, hw)
        let p111 = corner(hu, hv, hw)
        let p011 = corner(-hu, hv, hw)

        let nU = basis.normal(cu, 0, su)
        let nV = basis.normal(0, 1, 0)
        let nW = basis.normal(-su, 0, cu)

        func quad(_ a: Map3DPoint, _ b: Map3DPoint, _ c: Map3DPoint, _ d: Map3DPoint, _ n: Map3DPoint) {
            mesh.appendTriangle([
                Map3DVertex(a, normal: n, color: colour),
                Map3DVertex(b, normal: n, color: colour),
                Map3DVertex(c, normal: n, color: colour),
            ])
            mesh.appendTriangle([
                Map3DVertex(a, normal: n, color: colour),
                Map3DVertex(c, normal: n, color: colour),
                Map3DVertex(d, normal: n, color: colour),
            ])
        }

        quad(p001, p101, p111, p011, nW)                             // +w (top)
        quad(p010, p110, p100, p000, nW * -1)                        // -w (bottom)
        quad(p010, p011, p111, p110, nV)                             // +v (left)
        quad(p100, p101, p001, p000, nV * -1)                        // -v (right)
        quad(p100, p110, p111, p101, nU)                             // +u (front)
        quad(p010, p000, p001, p011, nU * -1)                        // -u (back)
    }
}
