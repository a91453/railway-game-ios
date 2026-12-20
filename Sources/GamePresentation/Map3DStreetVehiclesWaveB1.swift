import Foundation
import Map3DMeshData

/// Decision 1666: Wave B1 low-poly East Asian road vehicles — special emergency
/// & logistics vehicles (Wave B1-A: fire truck, ambulance, logistics van, box
/// truck; dual near/far LOD) and heavy utility vehicles + lightweight far-LOD
/// passenger cars (Wave B1-B: semi-flatbed, tow truck, dump truck dual LOD;
/// far-only sedan and compact kei car).
///
/// All 16 meshes are encoded in `Map3DStreetVehiclesWaveB1Mesh` at millimetre
/// precision (`perMetre = 1000`, zero Int16 overflow, zero dropped triangles)
/// in standard pack space (`+X` forward, `+Y` left, `+Z` up, wheels grounded at
/// `Z = 0`, horizontally centred) using a unified 13-slot palette drawn 100%
/// from ``Map3DPalette`` with zero custom hex colours.
///
/// Rendered via dedicated lazily-uploaded GPU prototype buffers (indices
/// `0..<prototypes.count`), keeping ``Map3DModelPack/standard`` and its hash
/// locks completely untouched.
public enum Map3DStreetVehiclesWaveB1 {
    /// All nine vehicle archetypes delivered in Wave B1 (7 dual-LOD special,
    /// logistics & heavy vehicles plus 2 far-only passenger car LODs).
    public enum Kind: String, CaseIterable, Sendable {
        /// Three-axle cab-over fire truck (`8.20 × 2.45 × 3.20 m`).
        case fireTruck = "veh-fire-truck"
        /// High-roof long-wheelbase ambulance (`5.80 × 2.08 × 2.58 m`; red/blue
        /// livery stripes, zero red-cross symbols).
        case ambulance = "veh-ambulance"
        /// Urban blind-panel delivery van (`5.15 × 2.02 × 2.38 m`, instance-tinted).
        case logisticsVan = "veh-logistics-van"
        /// East Asian cab-over refrigerated box truck (`6.40 × 2.32 × 2.95 m`,
        /// instance-tinted cab with separate white box).
        case boxTruck = "veh-box-truck"
        /// High-roof cab-over tractor + 3-axle flatbed semi-trailer (`13.20 × 2.50 × 3.70 m`).
        case semiFlatbed = "veh-semi-flatbed"
        /// Flatbed rescue tow truck (`7.80 × 2.40 × 2.85 m`).
        case towTruck = "veh-tow-truck"
        /// Three-axle cab-over dump truck with ballast load (`7.20 × 2.45 × 3.05 m`;
        /// far width `2.40 m`).
        case dumpTruck = "veh-dump-truck"
        /// Far-only three-box sedan LOD (`4.63 × 1.78 × 1.44 m`, 100 tris,
        /// instance-tinted) paired with ``Map3DStreetModel/car``.
        case sedanFar = "car-sedan-far"
        /// Far-only tall-box compact kei car LOD (`3.40 × 1.48 × 1.76 m`, 100 tris,
        /// instance-tinted) paired with ``Map3DStreetModel/keiWagon``.
        case compactFar = "car-compact-far"

        /// The 7 dual-LOD special, logistics and heavy road vehicles.
        public static let specialKinds: [Kind] = [
            .fireTruck, .ambulance, .logisticsVan, .boxTruck,
            .semiFlatbed, .towTruck, .dumpTruck,
        ]

        /// The 2 far-only lightweight passenger car LODs.
        public static let farPassengerKinds: [Kind] = [.sedanFar, .compactFar]

        /// Whether this kind ships a dedicated near-distance mesh in addition to `-far`.
        public var hasNearModel: Bool { !isFarPassengerLOD }

        /// Whether this kind is a far-only passenger car LOD.
        public var isFarPassengerLOD: Bool {
            self == .sedanFar || self == .compactFar
        }

        /// Whether the mesh contains `bodyTint` (slot 4, alpha 0) surfaces tinted
        /// per instance by `Map3DInstance.stripe`.
        public var usesInstanceBodyTint: Bool {
            switch self {
            case .logisticsVan, .boxTruck, .sedanFar, .compactFar: true
            case .fireTruck, .ambulance, .semiFlatbed, .towTruck, .dumpTruck: false
            }
        }

        /// Whether the vehicle carries roof-mounted amber warning beacons (slot 12).
        public var hasRoofBeacon: Bool {
            switch self {
            case .fireTruck, .ambulance, .towTruck, .dumpTruck: true
            case .logisticsVan, .boxTruck, .semiFlatbed, .sedanFar, .compactFar: false
            }
        }

        /// Key inside ``Map3DMeshData/Map3DStreetVehiclesWaveB1Mesh/encoded``.
        /// Far-only passenger kinds always resolve to their `-far` key.
        public func meshKey(far: Bool) -> String {
            if isFarPassengerLOD { return rawValue }
            return far ? rawValue + "-far" : rawValue
        }

        /// Nominal physical dimensions in metres `(length, width, height)`.
        public func size(far: Bool = false) -> (length: Float, width: Float, height: Float) {
            switch self {
            case .fireTruck: (8.20, 2.45, 3.20)
            case .ambulance: (5.80, 2.08, 2.58)
            case .logisticsVan: (5.15, 2.02, 2.38)
            case .boxTruck: (6.40, 2.32, 2.95)
            case .semiFlatbed: (13.20, 2.50, 3.70)
            case .towTruck: (7.80, 2.40, 2.85)
            case .dumpTruck: (7.20, far ? 2.40 : 2.45, 3.05)
            case .sedanFar: (4.63, 1.78, 1.44)
            case .compactFar: (3.40, 1.48, 1.76)
            }
        }

        /// Half the vehicle length in metres.
        public var halfLength: Float { size(far: false).length / 2 }

        /// Minimum centre-to-centre lane spacing (metres) guaranteeing zero
        /// overlap against a neighbouring passenger vehicle even under worst-case
        /// slot jitter (`0.6 * spacing > halfLength + 2.35 m`).
        public var minimumSpacing: Float {
            switch self {
            case .logisticsVan: 10
            case .ambulance: 12
            case .boxTruck: 12
            case .dumpTruck: 14
            case .towTruck: 15
            case .fireTruck: 15
            case .semiFlatbed: 17
            case .sedanFar, .compactFar: 9
            }
        }
    }

    /// Descriptor for one of the 16 encoded GLB meshes in prototype-buffer order.
    public struct Prototype: Equatable, Sendable {
        public let kind: Kind
        public let far: Bool
        public let meshKey: String

        public init(kind: Kind, far: Bool, meshKey: String) {
            self.kind = kind
            self.far = far
            self.meshKey = meshKey
        }
    }

    /// Millimetre quantization matching `glb_to_swift.py` default output.
    public static let perMetre: Float = 1000

    /// Unified 13-slot palette matching `Map3DStreetVehiclesWaveB1Mesh.swift`
    /// material order:
    /// `tyre, trim, steel, windowPane, bodyTint, bodyWhite, fireRed, rescueBlue,`
    /// `worksYellow, cargoLoad, frontBeam, rearSignal, roofBeacon`.
    /// 100% existing ``Map3DPalette`` constants, zero custom colours.
    public static let meshPalette: [UInt32] = [
        Map3DPalette.mtrCharcoal,               // 0: tyre
        Map3DPalette.slateRoofTile,             // 1: trim
        Map3DPalette.steel,                     // 2: steel
        Map3DPalette.paneSky,                   // 3: windowPane
        Map3DPalette.tileWhite & 0x00FF_FFFF,   // 4: bodyTint (alpha 0, instance-tinted)
        Map3DPalette.tileWhite,                 // 5: bodyWhite
        Map3DPalette.containers[0],             // 6: fireRed
        Map3DPalette.canopy,                    // 7: rescueBlue
        Map3DPalette.slatGold,                  // 8: worksYellow
        Map3DPalette.ballast,                   // 9: cargoLoad
        Map3DPalette.tunnelLamp,                // 10: frontBeam (glowing)
        Map3DPalette.taipeiTempleColumnDeep,    // 11: rearSignal (glowing)
        Map3DPalette.taipeiTempleRidgeGold,     // 12: roofBeacon (glowing)
    ]

    /// Palette slots illuminated at night: headlights (`10`), taillights (`11`),
    /// and emergency/utility roof beacons (`12`).
    public static let lampIndices: Set<Int> = [10, 11, 12]

    /// All 16 encoded prototypes in deterministic index order (`0..<16`).
    public static let prototypes: [Prototype] = [
        Prototype(kind: .fireTruck, far: false, meshKey: "veh-fire-truck"),
        Prototype(kind: .fireTruck, far: true, meshKey: "veh-fire-truck-far"),
        Prototype(kind: .ambulance, far: false, meshKey: "veh-ambulance"),
        Prototype(kind: .ambulance, far: true, meshKey: "veh-ambulance-far"),
        Prototype(kind: .logisticsVan, far: false, meshKey: "veh-logistics-van"),
        Prototype(kind: .logisticsVan, far: true, meshKey: "veh-logistics-van-far"),
        Prototype(kind: .boxTruck, far: false, meshKey: "veh-box-truck"),
        Prototype(kind: .boxTruck, far: true, meshKey: "veh-box-truck-far"),
        Prototype(kind: .semiFlatbed, far: false, meshKey: "veh-semi-flatbed"),
        Prototype(kind: .semiFlatbed, far: true, meshKey: "veh-semi-flatbed-far"),
        Prototype(kind: .towTruck, far: false, meshKey: "veh-tow-truck"),
        Prototype(kind: .towTruck, far: true, meshKey: "veh-tow-truck-far"),
        Prototype(kind: .dumpTruck, far: false, meshKey: "veh-dump-truck"),
        Prototype(kind: .dumpTruck, far: true, meshKey: "veh-dump-truck-far"),
        Prototype(kind: .sedanFar, far: true, meshKey: "car-sedan-far"),
        Prototype(kind: .compactFar, far: true, meshKey: "car-compact-far"),
    ]

    /// Stable prototype index (`0..<16`) for `kind` at near or far LOD.
    /// Far-only passenger kinds always map to their single far prototype.
    public static func prototypeIndex(for kind: Kind, far: Bool) -> Int {
        switch kind {
        case .fireTruck: far ? 1 : 0
        case .ambulance: far ? 3 : 2
        case .logisticsVan: far ? 5 : 4
        case .boxTruck: far ? 7 : 6
        case .semiFlatbed: far ? 9 : 8
        case .towTruck: far ? 11 : 10
        case .dumpTruck: far ? 13 : 12
        case .sedanFar: 14
        case .compactFar: 15
        }
    }

    /// Decodes `kind` at near or far LOD (`+X` forward, `+Y` left, `+Z` up,
    /// wheels grounded at `Z = 0`), with glowing lamps on slots `10, 11, 12`.
    public static func model(_ kind: Kind, far: Bool = false) -> Map3DModelPack.Model {
        let key = kind.meshKey(far: far)
        guard let text = encoded[key],
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let decoded = Map3DRedCommuter.decodedMesh(
                  [UInt8](data),
                  named: key,
                  palette: meshPalette,
                  lamps: lampIndices,
                  perMetre: perMetre
              )
        else { preconditionFailure("Map3DStreetVehiclesWaveB1: missing encoded mesh for \(key)") }
        return decoded
    }

    /// Decodes the prototype at `index` (`0..<prototypes.count`), or `nil` if
    /// `index` is out of range. Used by Metal lazy prototype buffer upload.
    public static func prototypeModel(at index: Int) -> Map3DModelPack.Model? {
        guard prototypes.indices.contains(index) else { return nil }
        let entry = prototypes[index]
        return model(entry.kind, far: entry.far)
    }

    // MARK: - Street Traffic Pool & LOD

    /// Sparse share of eligible private-car slots replaced by a Wave B1 special,
    /// logistics, or heavy vehicle (~2–5% of all drawn vehicles depending on
    /// scooter density).
    public static let specialShare: Float = 0.06

    /// Eye-to-vehicle distance (metres) beyond which dual-LOD Wave B1 vehicles
    /// switch from their near mesh to their `-far` mesh.
    public static let specialFarReach: Float = 260

    /// Eye-to-vehicle distance (metres) beyond which regular sedans and compact
    /// kei wagons switch to lightweight 100-triangle Wave B1 far-LOD meshes.
    public static let passengerFarReach: Float = 260

    /// Far-LOD passenger archetype paired with `streetModel`, if one exists.
    public static func farPassengerKind(for streetModel: Map3DStreetModel) -> Kind? {
        switch streetModel {
        case .car: .sedanFar
        case .keiWagon: .compactFar
        default: nil
        }
    }

    /// Whether a base ``Map3DStreetModel`` slot may be substituted by a Wave B1
    /// special/logistics/heavy vehicle (regular private vehicles only — never
    /// buses, scooters, taxis, minibuses, or pedestrians).
    public static func isEligibleBaseModel(_ model: Map3DStreetModel) -> Bool {
        switch model {
        case .car, .suv, .van, .keiWagon, .keiTruck: true
        default: false
        }
    }

    /// Instance tint colour for a Wave B1 vehicle drawn from existing
    /// ``Map3DStreetLife/carPaints`` (excluding Taiwan taxi yellow) or neutral
    /// white for fixed-livery archetypes.
    public static func fleetTint(for kind: Kind, pick: Float) -> UInt32 {
        guard kind.usesInstanceBodyTint else { return Map3DPalette.tileWhite }
        let paints = Map3DStreetLife.carPaints
        // White (50%), silver (20%), blue (15%), dark grey (10%), red (5%).
        if pick < 0.50 { return paints[0] }
        if pick < 0.70 { return paints[2] }
        if pick < 0.85 { return paints[6] }
        if pick < 0.95 { return paints[5] }
        return paints[4]
    }

    /// Road-aware, spacing-safe selection among the 7 special/logistics/heavy
    /// kinds for `lane`. Depends only on geometric lane attributes (`half`,
    /// `stops`) and `spacing` — never on `lane.buses` — so toggling bus service
    /// on a lane never perturbs non-bus slots.
    public static func specialKind(
        for lane: Map3DStreetLife.Lane,
        spacing: Float,
        roll: Float,
        variant: Float
    ) -> Kind? {
        guard roll < specialShare else { return nil }
        let table: [(kind: Kind, weight: Float)]
        if lane.half >= 5.0 {
            // Motorways, expressways and wide trunk arterials (`width >= 10 m`).
            table = [
                (.logisticsVan, 26),
                (.boxTruck, 24),
                (.semiFlatbed, 16),
                (.dumpTruck, 12),
                (.towTruck, 10),
                (.ambulance, 7),
                (.fireTruck, 5),
            ]
        } else if lane.half >= 4.0 {
            // Primary and secondary urban arterials (no 13.2 m articulated flatbed).
            table = [
                (.logisticsVan, 36),
                (.boxTruck, 28),
                (.ambulance, 11),
                (.towTruck, 9),
                (.dumpTruck, 9),
                (.fireTruck, 7),
            ]
        } else {
            // Tertiary and minor neighbourhood streets: compact delivery & medical only.
            table = [
                (.logisticsVan, 60),
                (.ambulance, 20),
                (.boxTruck, lane.half >= 3.5 ? 20 : 0),
            ]
        }
        var eligible: [(kind: Kind, weight: Float)] = []
        var totalWeight: Float = 0
        for entry in table where entry.weight > 0 {
            guard spacing >= entry.kind.minimumSpacing else { continue }
            if entry.kind == .semiFlatbed, !lane.stops.isEmpty { continue }
            eligible.append(entry)
            totalWeight += entry.weight
        }
        guard totalWeight > 0 else { return nil }
        var cursor = min(max(variant, 0), 0.999_999) * totalWeight
        for entry in eligible {
            if cursor < entry.weight { return entry.kind }
            cursor -= entry.weight
        }
        return eligible.last?.kind
    }

    /// Deterministic per-slot Wave B1 special-vehicle substitution for
    /// ``Map3DStreetLife``. Never occupies a bus-candidate slot or a slot
    /// immediately adjacent to a bus-candidate slot, and never places two
    /// Wave B1 special vehicles back-to-back.
    public static func streetSelection(
        index: Int,
        count: Int,
        lane: Map3DStreetLife.Lane,
        direction: Float,
        spacing: Float,
        baseModel: Map3DStreetModel
    ) -> (kind: Kind, tint: UInt32)? {
        guard count > 0, isEligibleBaseModel(baseModel) else { return nil }
        func draw(_ slot: Int, _ salt: Int32) -> Float {
            map3DRandom(lane.seed.0 &+ Int32(slot), lane.seed.1 &+ Int32(direction), salt: salt)
        }
        // Keep clear of bus-candidate slots (and neighbours) independent of `lane.buses`.
        guard draw(index, 5) >= Map3DStreetLife.busShare else { return nil }
        if count > 1 {
            let prev = (index + count - 1) % count
            let next = (index + 1) % count
            guard draw(prev, 5) >= Map3DStreetLife.busShare,
                  draw(next, 5) >= Map3DStreetLife.busShare else { return nil }
        }
        let roll = draw(index, 1666)
        guard roll < specialShare else { return nil }
        if count > 1 {
            let prev = (index + count - 1) % count
            if draw(prev, 1666) < specialShare { return nil }
        }
        guard let kind = specialKind(for: lane, spacing: spacing, roll: roll, variant: draw(index, 1667)) else {
            return nil
        }
        return (kind, fleetTint(for: kind, pick: draw(index, 1668)))
    }
}

extension Map3DStreetVehiclesWaveB1 {
    static var encoded: [String: String] { Map3DMeshData.Map3DStreetVehiclesWaveB1Mesh.encoded }
}
