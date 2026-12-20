import Foundation

/// Scene metres throughout. Heading is measured from +x toward +z.
public enum Map3DRealPOIsPlacement: Sendable {
    private typealias Wave = Map3DHarborWaveB2

    public enum DockUse: Sendable {
        case automatic, ferry, smallBoats
    }

    public enum Asset: Equatable, Sendable {
        case motorDinghy, offshoreTrawler, workboat, gantryCrane, pierModule
        case campDomeTent, campRidgeTent, campFirepit, campTableSet
        case works(Map3DWorksKit.Part)
    }

    public struct Placement: Equatable, Sendable {
        public let asset: Asset
        public let origin: Map3DPoint
        public let heading: Float
    }

    public struct Assembly: Sendable {
        public let placements: [Placement]
        public let mesh: Map3DMesh

        fileprivate init(_ plan: [Placement] = []) {
            var builder = SceneKitBuilder()
            var stamped: [Placement] = []
            for item in plan {
                let asset: Map3DModelPack.Model? = switch item.asset {
                case .motorDinghy: Wave.motorDinghy
                case .offshoreTrawler: Wave.offshoreTrawler
                case .workboat: Wave.workboat
                case .gantryCrane: Wave.gantryCrane
                case .pierModule: Wave.pierModule
                case .campDomeTent: Wave.campDomeTent
                case .campRidgeTent: Wave.campRidgeTent
                case .campFirepit: Wave.campFirepit
                case .campTableSet: Wave.campTableSet
                case let .works(part): Map3DWorksKit.model(for: part)
                }
                guard let model = asset else { continue }
                builder.addModel(model, at: item.origin, angle: item.heading)
                stamped.append(item)
            }
            placements = stamped
            mesh = builder.mesh
        }
    }

    /// Classify at the basin centre. The anchor is the pier module origin
    /// at deck height. The normal points out to water, perpendicular to the quay.
    /// Automatic use gives ferry terminals the ferry fleet and marinas small boats.
    /// Open water counts only when allowed (decision 1705). On frozen water
    /// (`isSnow`) no boat is placed; the pier and the quay-side cargo stay.
    public static func dock(isDock: Bool, isOpenWater: Bool = false, allowOpenWater: Bool = false,
                            center: RealPOIs.Position, anchor: Map3DPoint,
                            quayHeading: Float, seawardNormal: Map3DPoint, waterLevel: Float,
                            sites: [RealPOIs.Site]?, use: DockUse = .automatic,
                            maxDistance: Double = 500, isSnow: Bool = false) -> Assembly {
        guard let sites, let kind = HarborDockClassifier.classify(
            isDock: isDock, isOpenWater: isOpenWater, allowOpenWater: allowOpenWater,
            at: center, sites: sites, maxDistance: maxDistance
        ), let normal = Map3DPoint(seawardNormal.x, 0, seawardNormal.z).normalized,
           quayHeading.isFinite, waterLevel.isFinite,
           anchor.x.isFinite, anchor.y.isFinite, anchor.z.isFinite else { return Assembly() }

        let along = Map3DPoint(cos(quayHeading), 0, sin(quayHeading))
        let outward = atan2(normal.z, normal.x)
        var plan: [Placement] = []
        func place(_ asset: Asset, along distance: Float, out: Float, height: Float, yaw: Float) {
            let p = anchor + along * distance + normal * out
            plan.append(Placement(asset: asset, origin: Map3DPoint(p.x, height, p.z), heading: yaw))
        }
        func boat(_ asset: Asset, _ draft: Float, along distance: Float, out: Float) {
            guard !isSnow else { return }
            place(asset, along: distance, out: out,
                  height: Wave.boatOriginZ(waterLevel: waterLevel, waterline: draft), yaw: quayHeading)
        }
        // The module tiles on local y and the crane boom projects on local x.
        place(.pierModule, along: 0, out: 0,
              height: Wave.pierOriginZ(quayTop: anchor.y), yaw: outward)
        let fleet: DockUse = switch (use, kind) {
        case (.automatic, .ferryTerminal): .ferry
        case (.automatic, .marina): .smallBoats
        default: use
        }
        switch fleet {
        case .automatic where kind == .containerPort:
            place(.gantryCrane, along: 0, out: 0,
                  height: Wave.craneOriginZ(quayTop: anchor.y), yaw: outward)
            place(.works(.container40), along: 0, out: -11, height: anchor.y, yaw: quayHeading)
            for offset: Float in [-3.05, 3.05] {
                place(.works(.container20), along: offset, out: -11, height: anchor.y + 2.6, yaw: quayHeading)
            }
        case .automatic:
            boat(.offshoreTrawler, Wave.offshoreTrawlerWaterline, along: -8, out: 20)
            boat(.motorDinghy, Wave.motorDinghyWaterline, along: 9, out: 17)
        case .ferry:
            boat(.workboat, Wave.workboatWaterline, along: 0, out: 19)
        case .smallBoats:
            for offset: Float in [-4, 4] {
                boat(.motorDinghy, Wave.motorDinghyWaterline, along: offset, out: 17)
            }
        }
        return Assembly(plan)
    }

    public static func footprintPlan(sites: [RealPOIs.Site]?, buildings: [RealPOIFootprintCandidate],
                                     roads: [RealPOIFootprintMatcher.Segment] = [],
                                     exclusions: [RealPOIFootprintMatcher.Segment] = [])
        -> [RealPOIs.Site: RealPOIFootprintMatcher.Placement] {
        let candidates = (sites ?? []).filter { !$0.kind.isHarbor && $0.kind != .campsite }
        return RealPOIFootprintMatcher.match(sites: candidates, buildings: buildings, roads: roads, exclusions: exclusions)
    }

    /// A single cluster on a cleared pad. Each piece follows its own ground sample.
    public static func camp(at center: Map3DPoint, ground: (Float, Float) -> Float) -> Assembly {
        func piece(_ asset: Asset, _ dx: Float, _ dz: Float, _ yaw: Float) -> Placement {
            let x = center.x + dx, z = center.z + dz
            return Placement(asset: asset, origin: Map3DPoint(x, ground(x, z), z), heading: yaw)
        }
        return Assembly([
            piece(.campDomeTent, -3, -3, 0),
            piece(.campRidgeTent, 3, -3, .pi),
            piece(.campFirepit, -2, 2, 0),
            piece(.campTableSet, 3, 2, 0)
        ])
    }
}

extension Map3DScene.Builder {
    /// The decoder supplies stable geographic order, including across overlapping pads.
    mutating func addRealCampsites(_ pois: RealPOIs?, frame: RealWorldFrame,
                                   clearOf cleared: Set<Map3DScene.ChunkKey>) -> [Map3DRealPOIsPlacement.Assembly] {
        guard let pois else { return [] }
        let previous = target
        defer { target = previous }
        target = .close
        var taken = cleared
        var clusters: [Map3DRealPOIsPlacement.Assembly] = []
        for poi in pois.pois where poi.kind == .campsite {
            let world = frame.worldPosition(latitude: poi.latitude, longitude: poi.longitude)
            guard contains(x: world.x, y: world.y) else { continue }
            let center = point(x: world.x, y: world.y, height: 0)
            let pad = [Map3DPoint(-6, 0, -6), Map3DPoint(-6, 0, 6),
                       Map3DPoint(6, 0, 6), Map3DPoint(6, 0, -6)].map { center + $0 }
            let occupied = cells(under: pad)
            guard taken.isDisjoint(with: occupied), !isCoarse(key(of: center)),
                  isClearOfTrackSpans(pad), isClear(pad, facing: Map3DPoint(1, 0, 0)),
                  !onPlacedGround(pad), !underLandmark(outline: pad), dryCampPad(center) else { continue }
            let cluster = Map3DRealPOIsPlacement.camp(at: center) { drawnGround(x: $0, z: $1) }
            mesh(at: center) { $0.append(cluster.mesh) }
            clusters.append(cluster)
            taken.formUnion(occupied)
        }
        return clusters
    }

    private func dryCampPad(_ center: Map3DPoint) -> Bool {
        for x in -6...6 {
            for z in -6...6 where isOverWater(center + Map3DPoint(Float(x), 0, Float(z))) { return false }
        }
        return true
    }
}
