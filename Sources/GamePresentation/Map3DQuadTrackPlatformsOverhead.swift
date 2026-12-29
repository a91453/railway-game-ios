import Foundation
import GameCore
import Map3DTrackLayout

// QUAD-TRACK-PHASE2B-D3-PLATFORMS-OVERHEAD (decision 1352): explicit
// twin-island/side platform emission, multi-storey station landmark
// registration (Osaka, Shin-Osaka, Kyoto) and DC 1,500 V four-track shared
// portal overhead catenary for enabled quad-track corridors.
//
// Invariants:
// - Explicit opt-in only: non-quad worlds skip all methods here in O(1) and
//   preserve zero differences in decision 1338's fixed-camera frame ledger.
// - Each explicit island slab `(stationID, level, islandID, interval)` is
//   emitted at most once with conventional railway clearance (1.6 m edge,
//   1.15 m platform top) — never misclassified as a 1.76 m high-speed station
//   simply because Shinkansen shares the same StationID.
// - Unequal face lengths on the same island split cleanly at face boundaries
//   so the shared overlap and longer overhang each receive proper end caps
//   and trackside clearance.
// - Closed faces (`.closed`, inactive `.peakOnly`) draw only a trackside
//   safety fence with zero waiting crowds, zero door-side guides and zero
//   platform props/signs.
// - Station landmark suppression (Osaka `.all`, Shin-Osaka `.elevated`,
//   Kyoto `.elevated`) suppresses generic slabs on covered structures while
//   retaining `platformLines` (street exclusion), open-face `PlatformGuide`s
//   (door-side guidance) and `stationRoom` clearance.
// - DC 1,500 V four-track overhead emits one contact wire + one messenger
//   wire per track (4 + 4 on four tracks), shared steel portal gantries at
//   <= 40 m spacing in global world-coordinate phase across 512 m chunks,
//   intermediate island-zone masts on wide island sections, and outer deck
//   masts strictly clear of 2.0 m urban noise barriers.

/// Summary of how an explicit quad-track station aligns with a standing
/// station landmark registration (decision 1352).
struct Map3DQuadStationLandmarkAlignment: Equatable, Sendable {
    let landmarkID: String
    let station: StationID
    let structure: TrackStructure
    let suppressionRule: Map3DStationLandmark.PlatformSuppression
    let suppressesStructure: Bool
    let slabsEmitted: Int
    let platformLinesRecorded: Int
    let openFaceGuidesRecorded: Int
    let closedFaceGuidesRecorded: Int
    let edgeClearances: [Float]
}

extension Map3DScene.Builder {
    // MARK: - Constants (Decision 1352)

    /// Inset from the closed platform edge to the trackside safety fence
    /// centreline (metres).
    static let quadClosedFenceInset: Float = 0.22
    /// Height of the trackside safety fence above the platform top (metres).
    static let quadClosedFenceHeight: Float = 1.15
    /// Longitudinal spacing between safety fence posts (metres).
    static let quadClosedFencePostSpacing: Float = 2.5

    /// Global cross-chunk phase spacing for DC 1,500 V four-track shared
    /// portal gantries (metres; strictly <= ``mastSpacing`` = 40 m).
    static let quadPortalSpacing: Float = 40.0
    /// Cross-section width of one steel portal mast column (metres).
    static let quadPortalMastWidth: Float = 0.24
    /// Inward offset from the outer viaduct deck edge to an outer portal mast
    /// centreline (metres): leaves >= 0.04 m clear of the 0.35 m (+0.03 m rib)
    /// 2.0 m urban noise barrier and >= 1.84 m from the outermost track centre.
    static let quadPortalDeckEdgeInset: Float = 0.54
    /// Minimum adjacent track centre-to-centre gap (metres) that accommodates
    /// an intermediate island-zone portal column (11 m island gap qualifies;
    /// 5 m plain gap never receives a column).
    static let quadPortalIslandGapMinimum: Float = 9.0

    // MARK: - Explicit Quad-Track Platforms (§6.3)

    /// Builds all explicit island and side platforms declared on active
    /// quad-track groups, returning the set of `(station, edge)` pairs handled
    /// so ``addPlatforms(_:frame:suppressed:)`` never double-draws them.
    mutating func addQuadPlatforms(
        _ snapshot: RailwaySnapshot,
        quadIndex: Map3DQuadTrackGroups.Index,
        suppressed: [StationID: Map3DStationLandmark.PlatformSuppression]
    ) -> Set<QuadHandledPlatformKey> {
        guard !quadIndex.islands.isEmpty else { return [] }
        let signals = Set(world.stations.filter(\.isSignal).map(\.id))
        let alignmentsByEdge = Dictionary(snapshot.edges.map { ($0.edge.id, $0) }, uniquingKeysWith: { a, _ in a })
        var platformsByKey: [QuadHandledPlatformKey: RailwaySnapshot.Platform] = [:]
        for platform in snapshot.platforms where platform.points.count > 1 && platform.structure != .tunnel {
            let key = QuadHandledPlatformKey(station: platform.platform.station, edge: platform.platform.edge)
            if platformsByKey[key] == nil { platformsByKey[key] = platform }
        }

        var handled = Set<QuadHandledPlatformKey>()
        for island in quadIndex.islands {
            for face in island.faces {
                handled.insert(QuadHandledPlatformKey(station: island.station, edge: face.edge))
            }
            guard !signals.contains(island.station), island.structure != .tunnel else { continue }
            if island.faces.count >= 2 {
                emitQuadIsland(
                    island,
                    faceA: island.faces[0],
                    faceB: island.faces[1],
                    alignments: alignmentsByEdge,
                    snapshotPlatforms: platformsByKey,
                    suppressed: suppressed
                )
            } else if let face = island.faces.first {
                emitQuadSidePlatform(
                    island,
                    face: face,
                    alignments: alignmentsByEdge,
                    snapshotPlatforms: platformsByKey,
                    suppressed: suppressed
                )
            }
        }
        return handled
    }

    struct QuadHandledPlatformKey: Hashable, Sendable {
        let station: StationID
        let edge: TrackEdgeID
    }

    /// Resolves explicit quad-track platform sides for ``platformSides(on:using:)``
    /// (trench cutting behind surface platforms in ``Map3DTrackCover``).
    func quadPlatformSides(
        on edge: TrackEdgeID,
        using cache: PlatformSidesCache,
        quadIndex: Map3DQuadTrackGroups.Index
    ) -> [(line: [Map3DPoint], side: Float, top: Float)]? {
        let specs = quadIndex.islands(on: edge)
        guard !specs.isEmpty else { return nil }
        var result: [(line: [Map3DPoint], side: Float, top: Float)] = []
        for island in specs where island.structure != .tunnel {
            guard let face = island.faces.first(where: { $0.edge == edge }) else { continue }
            let matching = cache.platforms.filter { $0.platform.station == island.station && $0.platform.edge == edge }
            for platform in matching {
                let line = platform.points.map { point($0) + Self.lifted }
                guard line.count > 1 else { continue }
                var side = face.railSide
                if island.faces.count >= 2,
                   let other = island.faces.first(where: { $0.edge != edge }),
                   let otherPlat = cache.platforms.first(where: { $0.platform.station == island.station && $0.platform.edge == other.edge }),
                   otherPlat.points.count > 1 {
                    let mid = line[line.count / 2]
                    let otherMid = point(otherPlat.points[otherPlat.points.count / 2]) + Self.lifted
                    let across = Map3DMesh.acrossDirections(line)[line.count / 2]
                    let lateral = (otherMid - mid).dot(across)
                    if abs(lateral) > 0.5 { side = lateral >= 0 ? 1 : -1 }
                }
                result.append((line: line, side: side, top: face.platformHeight))
            }
        }
        return result
    }

    /// Adds explicit quad-track island clearance envelopes into a station
    /// landmark's ``Map3DTrainRoom`` so landmarks carve clean clearance for
    /// both open and closed quad-track island slabs (decision 1352).
    func addQuadStationRoomClearance(
        _ snapshot: RailwaySnapshot,
        quadIndex: Map3DQuadTrackGroups.Index,
        within box: (min: Map3DPoint, max: Map3DPoint),
        into room: inout Map3DTrainRoom
    ) {
        guard !quadIndex.islands.isEmpty else { return }
        let alignments = Dictionary(snapshot.edges.map { ($0.edge.id, $0) }, uniquingKeysWith: { a, _ in a })
        var byKey: [QuadHandledPlatformKey: RailwaySnapshot.Platform] = [:]
        for platform in snapshot.platforms where platform.points.count > 1 && platform.structure != .tunnel {
            byKey[QuadHandledPlatformKey(station: platform.platform.station, edge: platform.platform.edge)] = platform
        }
        func reaches(_ line: [Map3DPoint]) -> Bool {
            line.contains { p in
                p.x >= box.min.x - 20 && p.x <= box.max.x + 20 && p.z >= box.min.z - 20 && p.z <= box.max.z + 20
            }
        }
        for island in quadIndex.islands where island.structure != .tunnel {
            for face in island.faces {
                guard let line = resolveExplicitFaceLine(face: face, station: island.station, alignments: alignments, snapshotPlatforms: byKey),
                      line.count > 1, reaches(line) else { continue }
                let half = max(face.effectiveEdgeClearance + Self.platformWidth, Float(PlatformTrackLayout.island.spacing) / Float(WorldCoordinate.unitsPerMetre) / 2)
                room.add(line: line, half: half, above: Self.stationPlatformAbove, ground: 0, below: 0.3)
            }
        }
    }

    /// Inspects how one station's explicit quad-track platforms aligned with
    /// a registered station landmark (e.g. Osaka `.all`, Shin-Osaka `.elevated`,
    /// Kyoto `.elevated`).
    func quadStationLandmarkAlignment(
        station: StationID,
        structure: TrackStructure,
        landmark: Map3DLandmarkRegistration,
        groups: [Map3DQuadTrackGroup]? = nil
    ) -> Map3DQuadStationLandmarkAlignment {
        let suppression = landmark.station?.suppressesPlatforms ?? .none
        let matching = state.quadTrack.builtPlatforms.filter { $0.station == station && $0.structure == structure }
        let guides = state.platforms.guides.filter { $0.station == station }
        let closedEdges = Set(
            (groups ?? Map3DQuadTrackGroups.resolvedInjected).flatMap(\.islands)
                .filter { $0.station == station && $0.structure == structure }
                .flatMap(\.faces)
                .filter { !$0.boardRule.isBoardingOpen }
                .map(\.edge)
        )
        let closedGuides = guides.filter { closedEdges.contains($0.edge) }.count
        return Map3DQuadStationLandmarkAlignment(
            landmarkID: landmark.id,
            station: station,
            structure: structure,
            suppressionRule: suppression,
            suppressesStructure: suppression.suppresses(structure),
            slabsEmitted: matching.filter(\.slabEmitted).count,
            platformLinesRecorded: matching.reduce(0) { $0 + $1.platformLinesRecorded },
            openFaceGuidesRecorded: matching.reduce(0) { $0 + $1.openFaceGuideCount },
            closedFaceGuidesRecorded: closedGuides,
            edgeClearances: matching.map(\.edgeClearance)
        )
    }

    // MARK: Island & Side Platform Emitters

    private func resolveFullEdgeLine(
        edge: TrackEdgeID,
        alignments: [TrackEdgeID: GameCore.TrackAlignment]
    ) -> [Map3DPoint]? {
        guard let alignment = alignments[edge], alignment.geometry.length > 0 else { return nil }
        let pts = Self.sample(alignment.geometry, from: 0, to: alignment.geometry.length).map { point($0) + Self.lifted }
        return pts.count > 1 ? pts : nil
    }

    private func resolveExplicitFaceLine(
        face: Map3DQuadPlatformFace,
        station: StationID,
        alignments: [TrackEdgeID: GameCore.TrackAlignment],
        snapshotPlatforms: [QuadHandledPlatformKey: RailwaySnapshot.Platform]
    ) -> [Map3DPoint]? {
        if let range = face.chainageRange, let alignment = alignments[face.edge] {
            let start = max(Int64(0), min(alignment.geometry.length, Int64((range.lowerBound * Self.metre).rounded())))
            let end = max(Int64(0), min(alignment.geometry.length, Int64((range.upperBound * Self.metre).rounded())))
            guard end > start else { return nil }
            let sampled = Self.sample(alignment.geometry, from: start, to: end).map { point($0) + Self.lifted }
            return sampled.count > 1 ? sampled : nil
        }
        if let platform = snapshotPlatforms[QuadHandledPlatformKey(station: station, edge: face.edge)] {
            let pts = platform.points.map { point($0) + Self.lifted }
            return pts.count > 1 ? pts : nil
        }
        return nil
    }

    private mutating func emitQuadIsland(
        _ island: Map3DQuadIslandSpec,
        faceA: Map3DQuadPlatformFace,
        faceB: Map3DQuadPlatformFace,
        alignments: [TrackEdgeID: GameCore.TrackAlignment],
        snapshotPlatforms: [QuadHandledPlatformKey: RailwaySnapshot.Platform],
        suppressed: [StationID: Map3DStationLandmark.PlatformSuppression]
    ) {
        guard let fullA = resolveFullEdgeLine(edge: faceA.edge, alignments: alignments),
              var fullB = resolveFullEdgeLine(edge: faceB.edge, alignments: alignments) else { return }
        guard let refStart = fullA.first, let refEnd = fullA.last,
              let refDir = Map3DPoint(refEnd.x - refStart.x, 0, refEnd.z - refStart.z).normalized else { return }

        // Orient fullB consistently along fullA's forward direction so
        // physical left/right never swaps on opposite-direction tracks.
        if let b0 = fullB.first, let b1 = fullB.last,
           (b1.x - b0.x) * refDir.x + (b1.z - b0.z) * refDir.z < 0 {
            fullB.reverse()
        }

        let explicitA = resolveExplicitFaceLine(face: faceA, station: island.station, alignments: alignments, snapshotPlatforms: snapshotPlatforms)
        let explicitB = resolveExplicitFaceLine(face: faceB, station: island.station, alignments: alignments, snapshotPlatforms: snapshotPlatforms)
        guard explicitA != nil || explicitB != nil else { return }

        // Ensure at least one face enters the builder's region.
        let sampleCheck = (explicitA ?? []) + (explicitB ?? [])
        guard sampleCheck.contains(where: { p in
            contains(x: originX + Double(p.x) * Self.metre, y: originY + Double(p.z) * Self.metre)
        }) else { return }

        let distA = Self.horizontalDistances(along: fullA)
        let totalA = distA.last ?? 0
        guard totalA > 0.5 else { return }

        func projectedRange(of line: [Map3DPoint]?) -> ClosedRange<Float>? {
            guard let line, let first = line.first, let last = line.last,
                  let s0 = Self.projectPoint(first, onto: fullA, distances: distA),
                  let s1 = Self.projectPoint(last, onto: fullA, distances: distA) else { return nil }
            let low = min(s0, s1), high = max(s0, s1)
            return high - low > 0.5 ? low...high : nil
        }

        var rangeA = projectedRange(of: explicitA)
        var rangeB = projectedRange(of: explicitB)
        // A closed face without a GameCore TrackPlatform inherits its opposing
        // open face's span along the island so the physical island slab stays
        // continuous and closed faces receive their safety fence.
        if rangeA == nil { rangeA = rangeB }
        if rangeB == nil { rangeB = rangeA }
        guard let rA = rangeA, let rB = rangeB else { return }

        // Segment the island at face start/end breakpoints so unequal face
        // lengths emit the shared overlap and any overhang with clean end caps.
        let rawBreaks = [rA.lowerBound, rA.upperBound, rB.lowerBound, rB.upperBound].sorted()
        var breaks: [Float] = []
        for s in rawBreaks {
            if let last = breaks.last, s - last < 0.25 { continue }
            breaks.append(s)
        }
        guard breaks.count >= 2 else { return }

        let clearA = faceA.effectiveEdgeClearance
        let clearB = faceB.effectiveEdgeClearance
        let platformH = min(faceA.platformHeight, faceB.platformHeight)
        let isSuppressed = suppressed[island.station]?.suppresses(island.structure) == true
        let raised = island.structure == .elevated || island.structure == .bridge

        for segIndex in 0..<(breaks.count - 1) {
            let s0 = breaks[segIndex], s1 = breaks[segIndex + 1]
            guard s1 - s0 > 0.5 else { continue }
            let midS = (s0 + s1) * 0.5
            let aActive = midS >= rA.lowerBound - 0.1 && midS <= rA.upperBound + 0.1
            let bActive = midS >= rB.lowerBound - 0.1 && midS <= rB.upperBound + 0.1
            guard aActive || bActive else { continue }

            let slabKey = QuadTrackState.QuadIslandSlabKey(
                station: island.station,
                level: island.level,
                islandID: island.islandID,
                startMillimetres: Int((s0 * 1_000).rounded()),
                endMillimetres: Int((s1 * 1_000).rounded())
            )
            guard state.quadTrack.seenIslandSlabs.insert(slabKey).inserted else { continue }

            // Sample stations along [s0, s1] preserving vertices and <= 16 m steps.
            let sampleS = Self.stationsBetween(s0, s1, vertices: distA, maxStep: Float(Self.trackStep))
            var lineA: [Map3DPoint] = []
            var lineB: [Map3DPoint] = []
            var spine: [Map3DPoint] = []
            var widths: [Float] = []
            var signAtoB: Float = faceA.railSide

            for s in sampleS {
                guard let frameA = Self.sampleLineFrame(fullA, distances: distA, at: s) else { continue }
                let rightA = Map3DPoint(-frameA.forward.z, 0, frameA.forward.x)
                guard let hitB = Self.transversePoint(on: fullB, origin: frameA.point, forward: frameA.forward, right: rightA) else { continue }
                let lateral = (hitB.x - frameA.point.x) * rightA.x + (hitB.z - frameA.point.z) * rightA.z
                let gap = abs(lateral)
                let w = gap - clearA - clearB
                guard w >= Self.narrowestPlatform else { continue }
                signAtoB = lateral >= 0 ? 1 : -1
                let edgeA = frameA.point + rightA * (signAtoB * clearA)
                let edgeB = hitB - rightA * (signAtoB * clearB)
                let midY = min(frameA.point.y, hitB.y)
                lineA.append(frameA.point)
                lineB.append(hitB)
                spine.append(Map3DPoint((edgeA.x + edgeB.x) * 0.5, midY, (edgeA.z + edgeB.z) * 0.5))
                widths.append(w)
            }
            guard spine.count >= 2, let minW = widths.min(), let maxW = widths.max() else { continue }

            // Always record `platformLines` (street exclusion) and open-face
            // `PlatformGuide`s (door-side guidance) even when landmark-suppressed.
            var linesRecorded = 0
            var openGuides = 0
            if aActive {
                state.platforms.platformLines.append(lineA)
                linesRecorded += 1
                if faceA.boardRule.isBoardingOpen {
                    state.platforms.guides.append(.init(
                        station: island.station,
                        edge: faceA.edge,
                        line: lineA,
                        offset: signAtoB * clearA
                    ))
                    openGuides += 1
                }
            }
            if bActive {
                state.platforms.platformLines.append(lineB)
                linesRecorded += 1
                if faceB.boardRule.isBoardingOpen {
                    state.platforms.guides.append(.init(
                        station: island.station,
                        edge: faceB.edge,
                        line: lineB,
                        offset: -signAtoB * clearB
                    ))
                    openGuides += 1
                }
            }

            if isSuppressed {
                state.quadTrack.builtPlatforms.append(QuadTrackState.BuiltQuadPlatform(
                    station: island.station,
                    level: island.level,
                    islandID: island.islandID,
                    structure: island.structure,
                    startMetres: s0,
                    endMetres: s1,
                    minWidth: minW,
                    maxWidth: maxW,
                    edgeClearance: min(clearA, clearB),
                    platformHeight: platformH,
                    slabEmitted: false,
                    suppressedByLandmark: true,
                    platformLinesRecorded: linesRecorded,
                    openFaceGuideCount: openGuides,
                    closedFaceFenceCount: 0,
                    closedFaceLifeCount: 0,
                    closedFacePropCount: 0,
                    usedPlatformDeck: false
                ))
                continue
            }

            // Emit ONE single island slab ribbon + closed ends. On elevated /
            // bridge quad sections the co-structured wide deck already carries
            // the island, so `addPlatformDeck` is never called here.
            let depth = platformH + Self.bedDrop
            let zeroShifts = Array(repeating: Float(0), count: spine.count)
            let halves = widths.map { $0 * 0.5 }
            let drops = raised ? nil : platformDrops(along: spine, shifts: zeroShifts, halves: halves, depth: depth)
            let midPt = spine[spine.count / 2]

            mesh(at: midPt) { mesh in
                mesh.addRibbon(
                    along: spine,
                    width: minW,
                    offset: 0,
                    lift: platformH,
                    depth: depth,
                    top: Map3DPalette.platform,
                    side: Map3DPalette.platform,
                    topPaint: Self.paving,
                    sidePaint: Self.concrete,
                    widths: widths,
                    offsets: zeroShifts,
                    drops: drops
                )
                Self.addPlatformEnds(along: spine, shifts: zeroShifts, halves: halves, depth: depth, drops: drops, into: &mesh)
            }

            var closedFences = 0
            let halfW = minW * 0.5
            let anyOpen = (aActive && faceA.boardRule.isBoardingOpen) || (bActive && faceB.boardRule.isBoardingOpen)

            // Face A: open boarding markings/life/LaidPlatform, or closed safety fence only.
            if aActive, faceA.boardRule.isBoardingOpen {
                let faceOffsetA = signAtoB * (clearA + halfW * 0.5)
                mesh(at: midPt) { mesh in
                    let start = mesh.vertices.count
                    mesh.addRibbon(
                        along: lineA,
                        width: 0.3,
                        offset: signAtoB * (clearA + 0.35),
                        lift: platformH + 0.01,
                        top: Map3DPalette.platformEdge
                    )
                    mesh.makeNightLit(from: start)
                }
                addStationLife(line: lineA, offset: faceOffsetA, width: halfW, station: island.station, outside: false)
                state.platforms.laidPlatforms.append(LaidPlatform(
                    station: island.station,
                    line: lineA,
                    offset: faceOffsetA,
                    width: halfW,
                    structure: island.structure,
                    island: true,
                    edge: faceA.edge,
                    drops: nil,
                    onDeck: raised
                ))
            } else {
                addQuadClosedFaceFence(along: lineA, offset: signAtoB * (clearA + Self.quadClosedFenceInset), platformHeight: platformH)
                closedFences += 1
            }

            // Face B: open boarding markings/life/LaidPlatform, or closed safety fence only.
            if bActive, faceB.boardRule.isBoardingOpen {
                let faceOffsetB = -signAtoB * (clearB + halfW * 0.5)
                mesh(at: midPt) { mesh in
                    let start = mesh.vertices.count
                    mesh.addRibbon(
                        along: lineB,
                        width: 0.3,
                        offset: -signAtoB * (clearB + 0.35),
                        lift: platformH + 0.01,
                        top: Map3DPalette.platformEdge
                    )
                    mesh.makeNightLit(from: start)
                }
                addStationLife(line: lineB, offset: faceOffsetB, width: halfW, station: island.station, outside: false)
                state.platforms.laidPlatforms.append(LaidPlatform(
                    station: island.station,
                    line: lineB,
                    offset: faceOffsetB,
                    width: halfW,
                    structure: island.structure,
                    island: true,
                    edge: faceB.edge,
                    drops: nil,
                    onDeck: raised
                ))
            } else {
                addQuadClosedFaceFence(along: lineB, offset: -signAtoB * (clearB + Self.quadClosedFenceInset), platformHeight: platformH)
                closedFences += 1
            }

            if anyOpen {
                addPlatformLight(spine, shifts: zeroShifts, halves: halves, lift: platformH)
            }

            state.quadTrack.builtPlatforms.append(QuadTrackState.BuiltQuadPlatform(
                station: island.station,
                level: island.level,
                islandID: island.islandID,
                structure: island.structure,
                startMetres: s0,
                endMetres: s1,
                minWidth: minW,
                maxWidth: maxW,
                edgeClearance: min(clearA, clearB),
                platformHeight: platformH,
                slabEmitted: true,
                suppressedByLandmark: false,
                platformLinesRecorded: linesRecorded,
                openFaceGuideCount: openGuides,
                closedFaceFenceCount: closedFences,
                closedFaceLifeCount: 0,
                closedFacePropCount: 0,
                usedPlatformDeck: false
            ))
        }
    }

    private mutating func emitQuadSidePlatform(
        _ island: Map3DQuadIslandSpec,
        face: Map3DQuadPlatformFace,
        alignments: [TrackEdgeID: GameCore.TrackAlignment],
        snapshotPlatforms: [QuadHandledPlatformKey: RailwaySnapshot.Platform],
        suppressed: [StationID: Map3DStationLandmark.PlatformSuppression]
    ) {
        guard let line = resolveExplicitFaceLine(face: face, station: island.station, alignments: alignments, snapshotPlatforms: snapshotPlatforms),
              line.count >= 2 else { return }
        guard line.contains(where: { p in
            contains(x: originX + Double(p.x) * Self.metre, y: originY + Double(p.z) * Self.metre)
        }) else { return }
        let dists = Self.horizontalDistances(along: line)
        let length = dists.last ?? 0
        guard length > 0.5 else { return }

        let slabKey = QuadTrackState.QuadIslandSlabKey(
            station: island.station,
            level: island.level,
            islandID: island.islandID,
            startMillimetres: 0,
            endMillimetres: Int((length * 1_000).rounded())
        )
        guard state.quadTrack.seenIslandSlabs.insert(slabKey).inserted else { return }

        let clear = face.effectiveEdgeClearance
        let platformH = face.platformHeight
        let width = Self.platformWidth
        let side = face.railSide
        let offset = side * (clear + width * 0.5)
        let isSuppressed = suppressed[island.station]?.suppresses(island.structure) == true
        let raised = island.structure == .elevated || island.structure == .bridge

        state.platforms.platformLines.append(line)
        var openGuides = 0
        if face.boardRule.isBoardingOpen {
            state.platforms.guides.append(.init(
                station: island.station,
                edge: face.edge,
                line: line,
                offset: side * clear
            ))
            openGuides = 1
        }

        if isSuppressed {
            state.quadTrack.builtPlatforms.append(QuadTrackState.BuiltQuadPlatform(
                station: island.station,
                level: island.level,
                islandID: island.islandID,
                structure: island.structure,
                startMetres: 0,
                endMetres: length,
                minWidth: width,
                maxWidth: width,
                edgeClearance: clear,
                platformHeight: platformH,
                slabEmitted: false,
                suppressedByLandmark: true,
                platformLinesRecorded: 1,
                openFaceGuideCount: openGuides,
                closedFaceFenceCount: 0,
                closedFaceLifeCount: 0,
                closedFacePropCount: 0,
                usedPlatformDeck: false
            ))
            return
        }

        let depth = platformH + Self.bedDrop
        let shifts = Array(repeating: offset, count: line.count)
        let halves = Array(repeating: width * 0.5, count: line.count)
        let drops = raised ? nil : platformDrops(along: line, shifts: shifts, halves: halves, depth: depth)
        let midPt = line[line.count / 2]

        mesh(at: midPt) { mesh in
            mesh.addRibbon(
                along: line,
                width: width,
                offset: offset,
                lift: platformH,
                depth: depth,
                top: Map3DPalette.platform,
                side: Map3DPalette.platform,
                topPaint: Self.paving,
                sidePaint: Self.concrete,
                drops: drops
            )
            Self.addPlatformEnds(along: line, shifts: shifts, halves: halves, depth: depth, drops: drops, into: &mesh)
        }

        var closedFences = 0
        if face.boardRule.isBoardingOpen {
            mesh(at: midPt) { mesh in
                let start = mesh.vertices.count
                mesh.addRibbon(
                    along: line,
                    width: 0.3,
                    offset: side * (clear + 0.35),
                    lift: platformH + 0.01,
                    top: Map3DPalette.platformEdge
                )
                mesh.makeNightLit(from: start)
            }
            addStationLife(line: line, offset: offset, width: width, station: island.station, outside: island.structure == .surface)
            addPlatformLight(line, shifts: shifts, halves: halves, lift: platformH)
            state.platforms.laidPlatforms.append(LaidPlatform(
                station: island.station,
                line: line,
                offset: offset,
                width: width,
                structure: island.structure,
                island: false,
                edge: face.edge,
                drops: drops,
                onDeck: raised
            ))
        } else {
            addQuadClosedFaceFence(along: line, offset: side * (clear + Self.quadClosedFenceInset), platformHeight: platformH)
            closedFences = 1
        }

        state.quadTrack.builtPlatforms.append(QuadTrackState.BuiltQuadPlatform(
            station: island.station,
            level: island.level,
            islandID: island.islandID,
            structure: island.structure,
            startMetres: 0,
            endMetres: length,
            minWidth: width,
            maxWidth: width,
            edgeClearance: clear,
            platformHeight: platformH,
            slabEmitted: true,
            suppressedByLandmark: false,
            platformLinesRecorded: 1,
            openFaceGuideCount: openGuides,
            closedFaceFenceCount: closedFences,
            closedFaceLifeCount: 0,
            closedFacePropCount: 0,
            usedPlatformDeck: false
        ))
    }

    /// Draws a continuous steel safety fence along a closed platform face
    /// (top rail, mid rail, posts every 2.5 m) with zero passengers or signs.
    private mutating func addQuadClosedFaceFence(along line: [Map3DPoint], offset: Float, platformHeight: Float) {
        guard line.count >= 2, let path = Map3DStreetLife.Path(line) else { return }
        let midPt = line[line.count / 2]
        let fenceColor = Map3DPalette.steel
        let postColor = Map3DPalette.rail
        let h = Self.quadClosedFenceHeight
        mesh(at: midPt) { mesh in
            // Top and mid horizontal rails.
            mesh.addRibbon(
                along: line,
                width: 0.08,
                offset: offset,
                lift: platformHeight + h,
                depth: 0.08,
                top: fenceColor,
                side: fenceColor
            )
            mesh.addRibbon(
                along: line,
                width: 0.06,
                offset: offset,
                lift: platformHeight + h * 0.54,
                depth: 0.06,
                top: fenceColor,
                side: fenceColor
            )
            // Vertical fence posts every 2.5 m.
            let spacing = Self.quadClosedFencePostSpacing
            let count = max(1, Int((path.length / spacing).rounded(.up)))
            for step in 0...count {
                let d = min(path.length, path.length * Float(step) / Float(count))
                let at = path.at(d)
                let base = at.point + at.right * offset + Map3DPoint(0, platformHeight, 0)
                mesh.addBox(
                    base: base,
                    forward: at.along,
                    length: 0.08,
                    width: 0.08,
                    height: h,
                    top: postColor,
                    side: postColor
                )
            }
        }
    }

    // MARK: - DC 1,500 V Quad-Track Shared Portal Overhead Line (§6.2)

    private struct QuadOverheadSample {
        let point: Map3DPoint
        let barrier: Map3DQuadBarrier
    }

    private struct QuadOverheadChain {
        let group: Map3DQuadTrackGroup
        let slotIndex: Int
        let lineIndex: Int
        let kind: TrackSectionKind
        var samples: [QuadOverheadSample]

        var minX: Float { samples.map(\.point.x).min() ?? 0 }
        var maxX: Float { samples.map(\.point.x).max() ?? 0 }
        var minZ: Float { samples.map(\.point.z).min() ?? 0 }
        var maxZ: Float { samples.map(\.point.z).max() ?? 0 }

        var horizontalLength: Float {
            var total: Float = 0
            for index in 1..<samples.count {
                total += hypotf(samples[index].point.x - samples[index - 1].point.x,
                                samples[index].point.z - samples[index - 1].point.z)
            }
            return total
        }

        func overlaps(_ other: QuadOverheadChain, margin: Float) -> Bool {
            maxX + margin >= other.minX && minX - margin <= other.maxX
                && maxZ + margin >= other.minZ && minZ - margin <= other.maxZ
        }
    }

    private struct QuadOverheadCrossTrack {
        let slotIndex: Int
        let lineIndex: Int
        let point: Map3DPoint
        let offset: Float
        let barrier: Map3DQuadBarrier
    }

    private struct QuadOverheadSlice {
        let s: Float
        let globalS: Float
        let origin: Map3DPoint
        let forward: Map3DPoint
        let right: Map3DPoint
        let tracks: [Int: QuadOverheadCrossTrack]
    }

    /// Builds DC 1,500 V overhead contact/messenger wires (one pair per track)
    /// and shared steel portal gantries (<= 40 m spacing, global cross-chunk
    /// phase alignment, deck-edge + island-zone masts strictly clear of 2.0 m
    /// urban noise barriers) for every enabled quad-track corridor.
    mutating func addQuadOverheadLines() {
        guard !state.quadTrack.overheadSpans.isEmpty else { return }
        let spans = state.quadTrack.overheadSpans
        let savedTarget = target
        defer { target = savedTarget }

        // 1. Tunnel spans hang from bore-roof brackets on `.base`.
        let tunnelSpans = spans.filter { $0.kind == .tunnel }
        if !tunnelSpans.isEmpty {
            target = .base
            for span in tunnelSpans {
                emitQuadTunnelOverhead(span)
            }
        }

        // 2. Open-air spans group by quad corridor and share portal gantries on `.wires`.
        let openSpans = spans.filter { $0.kind != .tunnel }
        guard !openSpans.isEmpty else { return }
        target = .wires

        var groupOrder: [String] = []
        var byGroup: [String: [QuadTrackState.OverheadSpan]] = [:]
        for span in openSpans {
            if byGroup[span.group.id] == nil { groupOrder.append(span.group.id) }
            byGroup[span.group.id, default: []].append(span)
        }

        for groupID in groupOrder {
            guard let groupSpans = byGroup[groupID], !groupSpans.isEmpty else { continue }
            let chains = Self.stitchQuadOverheadChains(groupSpans)
            let clusters = Self.clusterQuadOverheadChains(chains)
            for cluster in clusters {
                buildQuadOverheadCluster(cluster)
            }
        }
    }

    private mutating func emitQuadTunnelOverhead(_ span: QuadTrackState.OverheadSpan) {
        guard let path = Map3DStreetLife.Path(span.line) else { return }
        let supports = Self.wireSupports(path)
        var wirePoints: [(contact: Map3DPoint, messenger: Map3DPoint)] = []
        for (order, distance) in supports.enumerated() {
            let (p, _, right) = path.at(distance)
            let stagger: Float = order.isMultiple(of: 2) ? Self.wireStagger : -Self.wireStagger
            let contact = p + right * stagger + Map3DPoint(0, Self.contactHeight, 0)
            let messenger = p + Map3DPoint(0, Self.messengerHeight, 0)
            wirePoints.append((contact, messenger))
            let isEnd = order == 0 || order == supports.count - 1
            var at = p
            if isEnd {
                let inward = order == 0 ? min(Self.tunnelEndInset, path.length / 2)
                    : max(path.length - Self.tunnelEndInset, path.length / 2)
                at = path.at(inward).point
            }
            addTunnelHanger(at: at, right: right, contact: contact + (at - p))
        }
        for (a, b) in zip(wirePoints, wirePoints.dropFirst()) {
            let middle = (a.messenger + b.messenger) * 0.5 - Map3DPoint(0, 0.35, 0)
            state.overhead.wires += [(a.contact, b.contact), (a.messenger, middle), (middle, b.messenger)]
            mesh(at: middle) { mesh in
                mesh.addWire(from: a.contact, to: b.contact, thickness: Self.wireThickness, color: Map3DPalette.overheadWire)
                mesh.addWire(from: a.messenger, to: middle, thickness: Self.wireThickness, color: Map3DPalette.overheadWire)
                mesh.addWire(from: middle, to: b.messenger, thickness: Self.wireThickness, color: Map3DPalette.overheadWire)
            }
        }
    }

    private static func stitchQuadOverheadChains(_ spans: [QuadTrackState.OverheadSpan]) -> [QuadOverheadChain] {
        struct Key: Hashable {
            let slotIndex: Int
            let kind: TrackSectionKind
        }
        var keyOrder: [Key] = []
        var grouped: [Key: [QuadTrackState.OverheadSpan]] = [:]
        for span in spans where span.line.count > 1 {
            let key = Key(slotIndex: span.slotIndex, kind: span.kind)
            if grouped[key] == nil { keyOrder.append(key) }
            grouped[key, default: []].append(span)
        }
        var chains: [QuadOverheadChain] = []
        let eps: Float = 0.25
        for key in keyOrder {
            guard let list = grouped[key], !list.isEmpty else { continue }
            var remaining = list.map { span in
                span.line.map { QuadOverheadSample(point: $0, barrier: span.barrier) }
            }
            let group = list[0].group
            let lineIndex = list[0].lineIndex
            while !remaining.isEmpty {
                var current = remaining.removeFirst()
                var extended = true
                while extended {
                    extended = false
                    for index in remaining.indices {
                        let candidate = remaining[index]
                        guard let cFirst = candidate.first?.point, let cLast = candidate.last?.point,
                              let curFirst = current.first?.point, let curLast = current.last?.point else { continue }
                        if (cFirst - curLast).length < eps {
                            current.append(contentsOf: candidate.dropFirst())
                            remaining.remove(at: index)
                            extended = true
                            break
                        } else if (cLast - curLast).length < eps {
                            current.append(contentsOf: candidate.reversed().dropFirst())
                            remaining.remove(at: index)
                            extended = true
                            break
                        } else if (cLast - curFirst).length < eps {
                            current = Array(candidate.dropLast()) + current
                            remaining.remove(at: index)
                            extended = true
                            break
                        } else if (cFirst - curFirst).length < eps {
                            current = Array(candidate.reversed().dropLast()) + current
                            remaining.remove(at: index)
                            extended = true
                            break
                        }
                    }
                }
                if current.count > 1 {
                    chains.append(QuadOverheadChain(
                        group: group,
                        slotIndex: key.slotIndex,
                        lineIndex: lineIndex,
                        kind: key.kind,
                        samples: current
                    ))
                }
            }
        }
        return chains
    }

    private static func clusterQuadOverheadChains(_ chains: [QuadOverheadChain]) -> [[QuadOverheadChain]] {
        guard !chains.isEmpty else { return [] }
        var visited = [Bool](repeating: false, count: chains.count)
        var clusters: [[QuadOverheadChain]] = []
        let reach: Float = 40
        for start in chains.indices where !visited[start] {
            var queue = [start]
            visited[start] = true
            var cluster: [QuadOverheadChain] = []
            while !queue.isEmpty {
                let index = queue.removeFirst()
                let base = chains[index]
                cluster.append(base)
                for other in chains.indices where !visited[other] {
                    let candidate = chains[other]
                    if candidate.kind == base.kind, base.overlaps(candidate, margin: reach) {
                        visited[other] = true
                        queue.append(other)
                    }
                }
            }
            cluster.sort { $0.slotIndex < $1.slotIndex }
            clusters.append(cluster)
        }
        return clusters
    }

    private mutating func buildQuadOverheadCluster(_ rawCluster: [QuadOverheadChain]) {
        guard let first = rawCluster.first else { return }
        let group = first.group
        let kind = first.kind

        let spineIndex = rawCluster.indices.max { a, b in
            let la = rawCluster[a].horizontalLength, lb = rawCluster[b].horizontalLength
            return la != lb ? la < lb : rawCluster[a].slotIndex > rawCluster[b].slotIndex
        } ?? 0
        let spineChain = rawCluster[spineIndex]
        guard let refStart = spineChain.samples.first?.point,
              let refEnd = spineChain.samples.last?.point,
              let refDir = Map3DPoint(refEnd.x - refStart.x, 0, refEnd.z - refStart.z).normalized else { return }

        var chains = rawCluster
        for index in chains.indices {
            guard let a = chains[index].samples.first?.point,
                  let b = chains[index].samples.last?.point else { continue }
            if (b.x - a.x) * refDir.x + (b.z - a.z) * refDir.z < 0 {
                chains[index].samples.reverse()
            }
        }

        let spinePts = chains[spineIndex].samples.map(\.point)
        let spineDist = Self.horizontalDistances(along: spinePts)
        let totalLength = spineDist.last ?? 0
        guard totalLength > 0.5 else { return }

        // Anchor phase in global world metres so portal stations stay
        // phase-aligned across 512 m streaming/rebuild chunk boundaries.
        let worldStartX = Float(originX / Self.metre) + spinePts[0].x
        let worldStartZ = Float(originY / Self.metre) + spinePts[0].z
        let globalS0 = worldStartX * refDir.x + worldStartZ * refDir.z

        // Collect all control stations (vertices + global 40 m phase ticks + curve subdivisions).
        let spacing = Self.quadPortalSpacing
        var controlS: [Float] = [0, totalLength]
        let firstGlobalTick = ((globalS0 / spacing).rounded(.up)) * spacing
        var tick = firstGlobalTick
        while tick <= globalS0 + totalLength + 0.01 {
            let local = tick - globalS0
            if local > 0.25 && local < totalLength - 0.25 {
                controlS.append(local)
            }
            tick += spacing
        }
        // Preserve topology breakpoints from sibling tracks (flyover ramps, etc.).
        for chain in chains {
            for sample in chain.samples {
                if let projected = Self.projectPoint(sample.point, onto: spinePts, distances: spineDist) {
                    controlS.append(min(max(projected, 0), totalLength))
                }
            }
        }
        controlS.sort()
        var uniqueS: [Float] = []
        for s in controlS {
            if let last = uniqueS.last, s - last < 0.25 { continue }
            uniqueS.append(s)
        }
        if let last = uniqueS.last, totalLength - last > 0.05 { uniqueS.append(totalLength) }

        // Partition into co-level intervals using the same 0.5 m / 18 m rule as D2.
        let controlSlices: [QuadOverheadSlice] = uniqueS.compactMap { s in
            sampleOverheadSlice(s: s, globalS: globalS0 + s, spinePts: spinePts, spineDist: spineDist, chains: chains)
        }
        guard controlSlices.count >= 2 else { return }

        var intervalClusters: [[[Int]]] = []
        for index in 0..<(controlSlices.count - 1) {
            let a = controlSlices[index], b = controlSlices[index + 1]
            let shared = a.tracks.keys.filter { b.tracks[$0] != nil }.sorted()
            guard !shared.isEmpty else {
                intervalClusters.append([])
                continue
            }
            intervalClusters.append(Self.coLevelOverheadClusters(slots: shared, sliceA: a, sliceB: b))
        }

        struct RunSpan {
            let slots: [Int]
            let startIdx: Int
            let endIdx: Int
        }
        var active: [[Int]: Int] = [:]
        var completed: [RunSpan] = []
        for interval in intervalClusters.indices {
            let currentSet = Set(intervalClusters[interval])
            for (slots, start) in active where !currentSet.contains(slots) {
                completed.append(RunSpan(slots: slots, startIdx: start, endIdx: interval))
                active.removeValue(forKey: slots)
            }
            for slots in intervalClusters[interval] where active[slots] == nil {
                active[slots] = interval
            }
        }
        let lastIdx = controlSlices.count - 1
        for (slots, start) in active {
            completed.append(RunSpan(slots: slots, startIdx: start, endIdx: lastIdx))
        }
        completed.sort { lhs, rhs in
            if lhs.startIdx != rhs.startIdx { return lhs.startIdx < rhs.startIdx }
            return lhs.slots.lexicographicallyPrecedes(rhs.slots)
        }

        for run in completed where run.endIdx > run.startIdx {
            let runStartS = controlSlices[run.startIdx].s
            let runEndS = controlSlices[run.endIdx].s
            guard runEndS - runStartS > 0.5 else { continue }
            emitQuadOverheadRun(
                group: group,
                kind: kind,
                slots: run.slots,
                runStartS: runStartS,
                runEndS: runEndS,
                globalS0: globalS0,
                spinePts: spinePts,
                spineDist: spineDist,
                chains: chains
            )
        }
    }

    private func sampleOverheadSlice(
        s: Float,
        globalS: Float,
        spinePts: [Map3DPoint],
        spineDist: [Float],
        chains: [QuadOverheadChain]
    ) -> QuadOverheadSlice? {
        guard let frame = Self.sampleLineFrame(spinePts, distances: spineDist, at: s) else { return nil }
        let right = Map3DPoint(-frame.forward.z, 0, frame.forward.x)
        var tracks: [Int: QuadOverheadCrossTrack] = [:]
        for chain in chains {
            let pts = chain.samples.map(\.point)
            if let hit = Self.transversePoint(on: pts, origin: frame.point, forward: frame.forward, right: right) {
                let off = (hit.x - frame.point.x) * right.x + (hit.z - frame.point.z) * right.z
                let barrier: Map3DQuadBarrier = chain.samples.contains { $0.barrier == .noiseBarrier } ? .noiseBarrier : .parapet
                tracks[chain.slotIndex] = QuadOverheadCrossTrack(
                    slotIndex: chain.slotIndex,
                    lineIndex: chain.lineIndex,
                    point: hit,
                    offset: off,
                    barrier: barrier
                )
            }
        }
        return QuadOverheadSlice(s: s, globalS: globalS, origin: frame.point, forward: frame.forward, right: right, tracks: tracks)
    }

    private static func coLevelOverheadClusters(
        slots: [Int],
        sliceA: QuadOverheadSlice,
        sliceB: QuadOverheadSlice
    ) -> [[Int]] {
        var parent = Array(slots.indices)
        func find(_ x: Int) -> Int {
            var v = x
            while parent[v] != v {
                parent[v] = parent[parent[v]]
                v = parent[v]
            }
            return v
        }
        func unite(_ a: Int, _ b: Int) {
            let ra = find(a), rb = find(b)
            if ra != rb { parent[rb] = ra }
        }
        for i in slots.indices {
            guard let a1 = sliceA.tracks[slots[i]], let b1 = sliceB.tracks[slots[i]] else { continue }
            for j in (i + 1)..<slots.count {
                guard let a2 = sliceA.tracks[slots[j]], let b2 = sliceB.tracks[slots[j]] else { continue }
                if abs(a1.point.y - a2.point.y) <= Self.quadCoLevelTolerance,
                   abs(b1.point.y - b2.point.y) <= Self.quadCoLevelTolerance {
                    unite(i, j)
                }
            }
        }
        var heightGroups: [Int: [Int]] = [:]
        var groupKeys: [Int] = []
        for i in slots.indices {
            let root = find(i)
            if heightGroups[root] == nil { groupKeys.append(root) }
            heightGroups[root, default: []].append(slots[i])
        }
        var result: [[Int]] = []
        for root in groupKeys {
            guard let members = heightGroups[root] else { continue }
            let ordered = members.sorted { lhs, rhs in
                let la = ((sliceA.tracks[lhs]?.offset ?? 0) + (sliceB.tracks[lhs]?.offset ?? 0)) * 0.5
                let lb = ((sliceA.tracks[rhs]?.offset ?? 0) + (sliceB.tracks[rhs]?.offset ?? 0)) * 0.5
                return la != lb ? la < lb : lhs < rhs
            }
            var current = [ordered[0]]
            for index in 1..<ordered.count {
                let prev = ordered[index - 1], curr = ordered[index]
                let prevD = ((sliceA.tracks[prev]?.offset ?? 0) + (sliceB.tracks[prev]?.offset ?? 0)) * 0.5
                let currD = ((sliceA.tracks[curr]?.offset ?? 0) + (sliceB.tracks[curr]?.offset ?? 0)) * 0.5
                if abs(currD - prevD) <= Self.quadMaxAdjacentGap {
                    current.append(curr)
                } else {
                    result.append(current.sorted())
                    current = [curr]
                }
            }
            result.append(current.sorted())
        }
        return result.sorted { $0.lexicographicallyPrecedes($1) }
    }

    private mutating func emitQuadOverheadRun(
        group: Map3DQuadTrackGroup,
        kind: TrackSectionKind,
        slots: [Int],
        runStartS: Float,
        runEndS: Float,
        globalS0: Float,
        spinePts: [Map3DPoint],
        spineDist: [Float],
        chains: [QuadOverheadChain]
    ) {
        let spacing = Self.quadPortalSpacing
        // Build global-phase portal stations strictly <= 40 m apart, subdivided
        // on curves so wire stray stays <= wireStray (0.3 m).
        var rawS: [Float] = [runStartS]
        let firstGlobal = (((globalS0 + runStartS) / spacing).rounded(.up)) * spacing
        var g = firstGlobal
        while g < globalS0 + runEndS - 0.01 {
            let local = g - globalS0
            if local > runStartS + 0.25 && local < runEndS - 0.25 {
                rawS.append(local)
            }
            g += spacing
        }
        rawS.append(runEndS)

        // Subdivide any span exceeding spacing or curve wireStray.
        var portalS: [Float] = [rawS[0]]
        func appendSpan(from a: Float, to b: Float) {
            let span = b - a
            if span <= 4.0 {
                portalS.append(b)
                return
            }
            var needsSplit = span > spacing + 0.01
            if !needsSplit,
               let fa = Self.sampleLineFrame(spinePts, distances: spineDist, at: a),
               let fb = Self.sampleLineFrame(spinePts, distances: spineDist, at: b),
               let chord = Map3DPoint(fb.point.x - fa.point.x, 0, fb.point.z - fa.point.z).normalized {
                let across = Map3DPoint(-chord.z, 0, chord.x)
                var probe = a + 2
                while probe < b - 0.5 {
                    if let fp = Self.sampleLineFrame(spinePts, distances: spineDist, at: probe) {
                        let stray = abs((fp.point.x - fa.point.x) * across.x + (fp.point.z - fa.point.z) * across.z)
                        if stray > Self.wireStray {
                            needsSplit = true
                            break
                        }
                    }
                    probe += 2
                }
            }
            if needsSplit {
                let mid = (a + b) * 0.5
                appendSpan(from: a, to: mid)
                appendSpan(from: mid, to: b)
            } else {
                portalS.append(b)
            }
        }
        for idx in 1..<rawS.count {
            appendSpan(from: rawS[idx - 1], to: rawS[idx])
        }

        let slices: [QuadOverheadSlice] = portalS.compactMap { s in
            sampleOverheadSlice(s: s, globalS: globalS0 + s, spinePts: spinePts, spineDist: spineDist, chains: chains)
        }
        guard slices.count >= 2 else { return }

        let baselineWidth = group.baselineDeckWidth
        let isElevated = kind == .viaduct || kind == .bridge
        let runLineIndices = Set(slots.compactMap { slot in chains.first(where: { $0.slotIndex == slot })?.lineIndex })

        var perSlotWires: [Int: [(contact: Map3DPoint, messenger: Map3DPoint, lowered: Bool)]] = [:]
        var portalCount = 0
        var portalGlobalS: [Float] = []
        var mastPositions: [Map3DPoint] = []
        var mastLateralOffsets: [Float] = []
        var edgeMastCount = 0
        var islandMastCount = 0
        var wallOverlaps = 0
        var lastBarrierKind: Map3DQuadBarrier = .parapet
        var lastLeftBarrier: ClosedRange<Float> = 0...0
        var lastRightBarrier: ClosedRange<Float> = 0...0

        for (order, slice) in slices.enumerated() {
            let members = slots.compactMap { slice.tracks[$0] }.sorted { $0.offset < $1.offset }
            guard !members.isEmpty, let leftmost = members.first, let rightmost = members.last else { continue }
            let railY = members.map(\.point.y).min() ?? slice.origin.y
            let barrier: Map3DQuadBarrier = members.contains { $0.barrier == .noiseBarrier } ? .noiseBarrier : .parapet
            lastBarrierKind = barrier

            // Check overhead road or upper-railway bridge soffit clearance.
            var lowSoffit: Float?
            for member in members {
                if let road = roadSoffit(over: member.point), road - member.point.y < Self.mastTop + Self.bridgeClear {
                    lowSoffit = min(lowSoffit ?? .infinity, road)
                }
                if let railBridge = quadUpperRailwaySoffit(over: member.point, excluding: runLineIndices),
                   railBridge - member.point.y < Self.mastTop + Self.bridgeClear {
                    lowSoffit = min(lowSoffit ?? .infinity, railBridge)
                }
            }

            let contactH: Float
            let messengerH: Float
            let isLowered: Bool
            if let soffit = lowSoffit {
                let room = soffit - railY
                contactH = max(room - Self.bridgeContactDrop, Self.lowestContact)
                messengerH = contactH + Self.bridgeContactDrop - Self.bridgeMessengerDrop
                isLowered = true
            } else {
                contactH = Self.contactHeight
                messengerH = Self.messengerHeight
                isLowered = false
            }

            let stagger: Float = order.isMultiple(of: 2) ? Self.wireStagger : -Self.wireStagger
            var stationContacts: [(member: QuadOverheadCrossTrack, contact: Map3DPoint)] = []
            for member in members {
                let contact = member.point + slice.right * stagger + Map3DPoint(0, contactH, 0)
                let messenger = member.point + Map3DPoint(0, messengerH, 0)
                perSlotWires[member.slotIndex, default: []].append((contact, messenger, isLowered))
                stationContacts.append((member, contact))
            }

            // Under a low road or upper-railway bridge, hang directly from the
            // bridge girder soffit instead of erecting a portal mast through it.
            if let soffit = lowSoffit {
                for item in stationContacts {
                    addHanger(at: item.member.point, roof: soffit - Self.tunnelBracketDepth / 2, right: slice.right, contact: item.contact)
                }
                continue
            }

            // Compute exact deck bounds matching D2's co-structured viaduct slab.
            var leftEdge = leftmost.offset - Self.quadDeckShoulder
            var rightEdge = rightmost.offset + Self.quadDeckShoulder
            if members.count == 4 {
                let rawWidth = rightEdge - leftEdge
                if rawWidth < baselineWidth {
                    let expand = (baselineWidth - rawWidth) * 0.5
                    leftEdge -= expand
                    rightEdge += expand
                }
            }
            let barrierW = barrier.width
            let ribExtra: Float = barrier == .noiseBarrier ? 0.03 : 0
            let leftBarrierRange = (leftEdge - ribExtra)...(leftEdge + barrierW + ribExtra)
            let rightBarrierRange = (rightEdge - barrierW - ribExtra)...(rightEdge + ribExtra)
            lastLeftBarrier = leftBarrierRange
            lastRightBarrier = rightBarrierRange

            // Determine portal mast lateral offsets: outer edges + island strips.
            let leftMastOff: Float = isElevated ? (leftEdge + Self.quadPortalDeckEdgeInset) : (leftmost.offset - Self.mastOffset)
            let rightMastOff: Float = isElevated ? (rightEdge - Self.quadPortalDeckEdgeInset) : (rightmost.offset + Self.mastOffset)

            var columnSpecs: [(offset: Float, isIsland: Bool)] = []
            if members.count == 1 {
                columnSpecs.append((rightMastOff, false))
            } else {
                columnSpecs.append((leftMastOff, false))
                for idx in 0..<(members.count - 1) {
                    let gap = members[idx + 1].offset - members[idx].offset
                    if gap >= Self.quadPortalIslandGapMinimum {
                        columnSpecs.append(((members[idx].offset + members[idx + 1].offset) * 0.5, true))
                    }
                }
                columnSpecs.append((rightMastOff, false))
            }

            let mastHalf = Self.quadPortalMastWidth * 0.5
            let beamY = railY + Self.armHeight
            let topY = railY + Self.mastTop
            let midPt = Map3DPoint(slice.origin.x + slice.right.x * ((leftMastOff + rightMastOff) * 0.5), railY,
                                   slice.origin.z + slice.right.z * ((leftMastOff + rightMastOff) * 0.5))

            if members.count == 1, let only = stationContacts.first {
                let off = columnSpecs[0].offset
                let colMin = off - mastHalf, colMax = off + mastHalf
                if isElevated && (colMax >= leftBarrierRange.lowerBound && colMin <= leftBarrierRange.upperBound
                                  || colMax >= rightBarrierRange.lowerBound && colMin <= rightBarrierRange.upperBound) {
                    wallOverlaps += 1
                }
                let mastAt = Map3DPoint(slice.origin.x + slice.right.x * off, railY, slice.origin.z + slice.right.z * off)
                let footY = isElevated ? (railY - Self.bedDrop) : min(drawnGround(x: mastAt.x, z: mastAt.z), railY - Self.bedDrop)
                let localOff = abs(off - only.member.offset)
                addMast(at: only.member.point, along: slice.forward, right: slice.right, offset: localOff, foot: footY, contact: only.contact, pole: true, inParapet: false)
                let footPt = Map3DPoint(mastAt.x, footY, mastAt.z)
                mastPositions.append(footPt)
                mastLateralOffsets.append(off)
                edgeMastCount += 1
                state.overhead.masts.append(.init(line: only.member.lineIndex, rails: only.member.point, foot: footPt, top: topY, reach: localOff + mastHalf, deck: isElevated ? (rightEdge - only.member.offset) : nil))
            } else {
                var resolvedColumns: [(base: Map3DPoint, onIslandPlatform: Bool)] = []
                resolvedColumns.reserveCapacity(columnSpecs.count)
                for spec in columnSpecs {
                    let colMin = spec.offset - mastHalf, colMax = spec.offset + mastHalf
                    if isElevated && (colMax >= leftBarrierRange.lowerBound && colMin <= leftBarrierRange.upperBound
                                      || colMax >= rightBarrierRange.lowerBound && colMin <= rightBarrierRange.upperBound) {
                        wallOverlaps += 1
                    }
                    let colPos = Map3DPoint(slice.origin.x + slice.right.x * spec.offset, railY, slice.origin.z + slice.right.z * spec.offset)
                    let onIslandPlatform = spec.isIsland && hasQuadPlatformAt(colPos)
                    let footY: Float = if onIslandPlatform {
                        railY + Self.platformHeight
                    } else if isElevated {
                        railY - Self.bedDrop
                    } else {
                        min(drawnGround(x: colPos.x, z: colPos.z), railY - Self.bedDrop)
                    }
                    let base = Map3DPoint(colPos.x, footY, colPos.z)
                    resolvedColumns.append((base, onIslandPlatform))
                    mastPositions.append(base)
                    mastLateralOffsets.append(spec.offset)
                    if spec.isIsland { islandMastCount += 1 } else { edgeMastCount += 1 }
                    state.overhead.masts.append(.init(
                        line: leftmost.lineIndex,
                        rails: leftmost.point,
                        foot: base,
                        top: topY,
                        reach: abs(spec.offset - leftmost.offset) + mastHalf,
                        deck: isElevated ? (rightEdge - leftEdge) * 0.5 : nil
                    ))
                }
                let finalColumns = resolvedColumns
                let finalContacts = stationContacts
                mesh(at: midPt) { mesh in
                    // Vertical steel portal columns on outer deck edges / ground and island strips.
                    for column in finalColumns {
                        if !column.onIslandPlatform {
                            mesh.addBox(
                                base: column.base,
                                forward: slice.forward,
                                length: 0.42,
                                width: 0.42,
                                height: 0.25,
                                top: Map3DPalette.concrete,
                                side: Map3DPalette.concrete
                            )
                        }
                        mesh.addBox(
                            base: column.base,
                            forward: slice.forward,
                            length: Self.quadPortalMastWidth,
                            width: Self.quadPortalMastWidth,
                            height: max(topY - column.base.y, 0.5),
                            top: Map3DPalette.mastSteel,
                            side: Map3DPalette.mastSteel
                        )
                    }

                    // Shared horizontal double-chord steel portal gantry truss beam.
                    let beamLeftLow = Map3DPoint(slice.origin.x + slice.right.x * leftMastOff, beamY, slice.origin.z + slice.right.z * leftMastOff)
                    let beamRightLow = Map3DPoint(slice.origin.x + slice.right.x * rightMastOff, beamY, slice.origin.z + slice.right.z * rightMastOff)
                    let beamLeftHigh = Map3DPoint(beamLeftLow.x, topY, beamLeftLow.z)
                    let beamRightHigh = Map3DPoint(beamRightLow.x, topY, beamRightLow.z)
                    mesh.addWire(from: beamLeftLow, to: beamRightLow, thickness: 0.14, color: Map3DPalette.mastSteel)
                    mesh.addWire(from: beamLeftHigh, to: beamRightHigh, thickness: 0.14, color: Map3DPalette.mastSteel)

                    // Vertical truss web ties every ~2.5 m along the portal beam.
                    let beamSpan = max(rightMastOff - leftMastOff, 1)
                    let webCount = max(2, Int((beamSpan / 2.5).rounded()))
                    for web in 1..<webCount {
                        let t = Float(web) / Float(webCount)
                        let lo = beamLeftLow + (beamRightLow - beamLeftLow) * t
                        let hi = beamLeftHigh + (beamRightHigh - beamLeftHigh) * t
                        mesh.addWire(from: lo, to: hi, thickness: 0.08, color: Map3DPalette.mastSteel)
                    }

                    // Per-track registration drop arm + ceramic insulator to each contact wire.
                    for item in finalContacts {
                        let anchor = Map3DPoint(item.contact.x, beamY, item.contact.z)
                        mesh.addWire(from: anchor, to: anchor - Map3DPoint(0, 0.22, 0), thickness: 0.16, color: Map3DPalette.tileWhite)
                        mesh.addWire(from: anchor - Map3DPoint(0, 0.22, 0), to: item.contact, thickness: 0.06, color: Map3DPalette.mastSteel)
                    }
                }
            }

            portalCount += 1
            portalGlobalS.append(slice.globalS)
        }

        // Emit one contact wire + one messenger wire per track slot across every portal span.
        var contactTrackCount = 0
        var messengerTrackCount = 0
        for slot in slots {
            guard let wireList = perSlotWires[slot], wireList.count >= 2 else { continue }
            contactTrackCount += 1
            messengerTrackCount += 1
            for (a, b) in zip(wireList, wireList.dropFirst()) {
                let sag: Float = a.lowered || b.lowered ? min(0.35, min(a.messenger.y - a.contact.y, b.messenger.y - b.contact.y) * 0.5) : 0.35
                let mid = (a.messenger + b.messenger) * 0.5 - Map3DPoint(0, sag, 0)
                state.overhead.wires += [(a.contact, b.contact), (a.messenger, mid), (mid, b.messenger)]
                mesh(at: mid) { mesh in
                    mesh.addWire(from: a.contact, to: b.contact, thickness: Self.wireThickness, color: Map3DPalette.overheadWire)
                    mesh.addWire(from: a.messenger, to: mid, thickness: Self.wireThickness, color: Map3DPalette.overheadWire)
                    mesh.addWire(from: mid, to: b.messenger, thickness: Self.wireThickness, color: Map3DPalette.overheadWire)
                }
            }
        }

        var maxPortalSpacing: Float = 0
        for idx in 1..<portalGlobalS.count {
            maxPortalSpacing = max(maxPortalSpacing, portalGlobalS[idx] - portalGlobalS[idx - 1])
        }

        state.quadTrack.builtOverheads.append(QuadTrackState.BuiltQuadOverhead(
            groupID: group.id,
            slotIndices: slots,
            kind: kind,
            contactWireTrackCount: contactTrackCount,
            messengerWireTrackCount: messengerTrackCount,
            portalCount: portalCount,
            maxPortalSpacing: maxPortalSpacing,
            portalGlobalS: portalGlobalS,
            mastPositions: mastPositions,
            mastLateralOffsets: mastLateralOffsets,
            edgeMastCount: edgeMastCount,
            islandMastCount: islandMastCount,
            wallOverlaps: wallOverlaps,
            barrierKind: lastBarrierKind,
            leftBarrierRange: lastLeftBarrier,
            rightBarrierRange: lastRightBarrier
        ))
    }

    /// Checks whether a laid platform or quad island platform stands under `p`
    /// so an island-zone portal column seats on the platform surface.
    private func hasQuadPlatformAt(_ p: Map3DPoint) -> Bool {
        for platform in state.platforms.laidPlatforms {
            guard let firstY = platform.line.first?.y, abs(firstY - p.y) < 2.0 else { continue }
            for (a, b) in zip(platform.line, platform.line.dropFirst()) {
                let dx = b.x - a.x, dz = b.z - a.z
                let lenSq = dx * dx + dz * dz
                guard lenSq > 1e-6 else { continue }
                let t = min(max(((p.x - a.x) * dx + (p.z - a.z) * dz) / lenSq, 0), 1)
                let dist = hypotf(a.x + dx * t - p.x, a.z + dz * t - p.z)
                if dist <= abs(platform.offset) + platform.width * 0.5 + 0.5 { return true }
            }
        }
        return false
    }

    /// Underside of an upper railway viaduct/bridge crossing strictly above `p`
    /// (excluding the current overhead run's own tracks), in scene metres.
    private func quadUpperRailwaySoffit(over p: Map3DPoint, excluding ownLines: Set<Int>) -> Float? {
        var lowest: Float?
        for (index, track) in state.track.trackLines.enumerated() where !ownLines.contains(index) {
            guard track.kind == .viaduct || track.kind == .bridge, track.points.count > 1 else { continue }
            let viaduct = state.overhead.viaducts[index] ?? .railway
            let look = viaduct.look(over: track.kind)
            let halfDeck = look.deckWidth * 0.5
            for idx in 1..<track.points.count {
                let a = track.points[idx - 1], b = track.points[idx]
                guard min(a.y, b.y) > p.y + 4.0 else { continue }
                let dx = b.x - a.x, dz = b.z - a.z
                let lenSq = dx * dx + dz * dz
                guard lenSq > 1e-6 else { continue }
                let t = min(max(((p.x - a.x) * dx + (p.z - a.z) * dz) / lenSq, 0), 1)
                let dist = hypotf(a.x + dx * t - p.x, a.z + dz * t - p.z)
                guard dist <= halfDeck else { continue }
                let upperY = a.y + (b.y - a.y) * t
                let soffit = upperY - Self.bedDrop - look.girderDepth
                if soffit < lowest ?? .infinity { lowest = soffit }
            }
        }
        return lowest
    }

    // MARK: - Shared Polyline Helpers

    private static func horizontalDistances(along line: [Map3DPoint]) -> [Float] {
        var distances: [Float] = [0]
        distances.reserveCapacity(line.count)
        for index in 1..<line.count {
            let step = hypotf(line[index].x - line[index - 1].x, line[index].z - line[index - 1].z)
            distances.append(distances[index - 1] + step)
        }
        return distances
    }

    private static func projectPoint(_ p: Map3DPoint, onto polyline: [Map3DPoint], distances: [Float]) -> Float? {
        guard polyline.count > 1 else { return nil }
        var bestDistSq = Float.infinity
        var bestS: Float = 0
        for index in 1..<polyline.count {
            let a = polyline[index - 1], b = polyline[index]
            let dx = b.x - a.x, dz = b.z - a.z
            let lenSq = dx * dx + dz * dz
            guard lenSq > 1e-6 else { continue }
            let t = min(max(((p.x - a.x) * dx + (p.z - a.z) * dz) / lenSq, 0), 1)
            let qx = a.x + dx * t - p.x, qz = a.z + dz * t - p.z
            let distSq = qx * qx + qz * qz
            if distSq < bestDistSq {
                bestDistSq = distSq
                bestS = distances[index - 1] + (distances[index] - distances[index - 1]) * t
            }
        }
        return bestDistSq.isFinite ? bestS : nil
    }

    private static func sampleLineFrame(
        _ polyline: [Map3DPoint],
        distances: [Float],
        at s: Float
    ) -> (point: Map3DPoint, forward: Map3DPoint)? {
        guard polyline.count > 1, let last = distances.last else { return nil }
        let clamped = min(max(s, 0), last)
        var index = 1
        while index < polyline.count - 1, distances[index] < clamped { index += 1 }
        let a = polyline[index - 1], b = polyline[index]
        let span = distances[index] - distances[index - 1]
        let t = span > 1e-5 ? min(max((clamped - distances[index - 1]) / span, 0), 1) : 0
        guard let forward = Map3DPoint(b.x - a.x, 0, b.z - a.z).normalized else { return nil }
        return (a + (b - a) * t, forward)
    }

    private static func stationsBetween(_ s0: Float, _ s1: Float, vertices: [Float], maxStep: Float) -> [Float] {
        var raw: [Float] = [s0]
        for v in vertices where v > s0 + 0.25 && v < s1 - 0.25 { raw.append(v) }
        raw.append(s1)
        var result: [Float] = []
        for idx in raw.indices {
            if idx > 0 {
                let prev = raw[idx - 1], curr = raw[idx], span = curr - prev
                if span > maxStep {
                    let count = Int((span / maxStep).rounded(.up))
                    for step in 1..<count {
                        result.append(prev + span * Float(step) / Float(count))
                    }
                }
            }
            result.append(raw[idx])
        }
        return result
    }

    private static func transversePoint(
        on line: [Map3DPoint],
        origin: Map3DPoint,
        forward: Map3DPoint,
        right: Map3DPoint
    ) -> Map3DPoint? {
        guard line.count > 1 else { return nil }
        var best: (lateral: Float, point: Map3DPoint)?
        let maxLateral: Float = 45
        for index in 1..<line.count {
            let a = line[index - 1], b = line[index]
            let da = (a.x - origin.x) * forward.x + (a.z - origin.z) * forward.z
            let db = (b.x - origin.x) * forward.x + (b.z - origin.z) * forward.z
            let t: Float
            if (da <= 0 && db >= 0) || (da >= 0 && db <= 0) {
                let denom = db - da
                t = abs(denom) > 1e-6 ? min(max(-da / denom, 0), 1) : 0
            } else if index == 1, abs(da) <= 0.5 {
                t = 0
            } else if index == line.count - 1, abs(db) <= 0.5 {
                t = 1
            } else {
                continue
            }
            let pt = a + (b - a) * t
            let absOff = abs((pt.x - origin.x) * right.x + (pt.z - origin.z) * right.z)
            guard absOff <= maxLateral else { continue }
            if best == nil || absOff < best!.lateral {
                best = (absOff, pt)
            }
        }
        return best?.point
    }
}
