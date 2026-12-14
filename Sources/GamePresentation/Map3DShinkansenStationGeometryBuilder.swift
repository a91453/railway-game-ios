import Foundation

// MARK: - Decision 1482: the templates' boxes

/// Which version of a station: the near one, or the far one that keeps
/// only the viaduct, the roofs' outline, the concourse, the sound
/// barriers and a tunnel's hillside.
enum ShinkansenLOD: String, CaseIterable, Codable, Hashable, Sendable {
    case near, far
}

/// What a box is part of.
enum ShinkansenPartTag: String, CaseIterable, Codable, Hashable, Sendable {
    case viaductDeck, viaductGirder, viaductPier
    case soundBarrier
    case trackSlab, rail, contactWire, catenaryMast, catenaryBeam
    case platformSlab, warningStrip, platformFence
    case canopyRoof, canopyColumn, canopyLight
    case concourse, concourseWindow, concourseBand, ticketGate
    case nameBoard, nameBoardBand
    case tunnelAbutment, tunnelPortalPillar, tunnelPortalLintel, tunnelHillside

    /// Whether the part belongs to a tunnel portal.
    var isTunnelPortal: Bool {
        switch self {
        case .tunnelAbutment, .tunnelPortalPillar, .tunnelPortalLintel, .tunnelHillside: true
        default: false
        }
    }
}

/// One axis-aligned box: its middle and size in metres in the station's
/// space, its ARGB colour, whether it glows at night, and which version
/// it was built for.
struct ShinkansenBoxPrimitive: Codable, Hashable, Sendable {
    let partTag: ShinkansenPartTag
    let centerX: Double
    let centerY: Double
    let centerZ: Double
    let sizeX: Double
    let sizeY: Double
    let sizeZ: Double
    let colorHex: UInt32
    let emissiveNight: Bool
    let lod: ShinkansenLOD

    /// A box drawn with flat faces: 6 faces of 2 triangles, 4 corners each.
    static let trianglesPerBox = 12
    static let verticesPerBox = 24

    var minX: Double { centerX - sizeX / 2 }
    var maxX: Double { centerX + sizeX / 2 }
    var minY: Double { centerY - sizeY / 2 }
    var maxY: Double { centerY + sizeY / 2 }
    var minZ: Double { centerZ - sizeZ / 2 }
    var maxZ: Double { centerZ + sizeZ / 2 }

    /// The low side on `axis` (0 x, 1 y, 2 z).
    func minimum(_ axis: Int) -> Double {
        switch axis {
        case 0: minX
        case 1: minY
        default: minZ
        }
    }

    /// The high side on `axis` (0 x, 1 y, 2 z).
    func maximum(_ axis: Int) -> Double {
        switch axis {
        case 0: maxX
        case 1: maxY
        default: maxZ
        }
    }

    /// Whether the two boxes share a volume deeper than `margin` on every axis.
    func intersects(_ other: ShinkansenBoxPrimitive, margin: Double = 1e-6) -> Bool {
        for axis in 0..<3 where min(maximum(axis), other.maximum(axis)) - max(minimum(axis), other.minimum(axis)) <= margin {
            return false
        }
        return true
    }
}

/// A box count of one part.
struct ShinkansenPartCount: Codable, Hashable, Sendable {
    let tag: ShinkansenPartTag
    let count: Int
}

/// Two boxes whose faces of the same direction lie closer than the
/// minimum offset and overlap: they would flicker (Z-fighting).
struct ShinkansenCoplanarConflict: Codable, Hashable, Sendable {
    let firstIndex: Int
    let secondIndex: Int
    let firstTag: ShinkansenPartTag
    let secondTag: ShinkansenPartTag
    /// 0 x, 1 y, 2 z.
    let axis: Int
    /// Whether the faces look towards +axis.
    let positiveFace: Bool
    let offset: Double
}

// MARK: - Track layout

enum ShinkansenTrackRole: String, CaseIterable, Codable, Hashable, Sendable {
    case stopping, passThrough
}

enum ShinkansenPlatformKind: String, CaseIterable, Codable, Hashable, Sendable {
    case side, island
}

/// Where each track and platform lies across the station (y, metres),
/// from a topology and its dimensions. Tracks are numbered from −y.
struct ShinkansenTrackLayout: Codable, Hashable, Sendable {
    struct Track: Codable, Hashable, Sendable {
        let index: Int
        let centerY: Double
        let role: ShinkansenTrackRole
    }

    struct Platform: Codable, Hashable, Sendable {
        let index: Int
        let kind: ShinkansenPlatformKind
        let minY: Double
        let maxY: Double
        let servedTrackIndices: [Int]

        var width: Double { maxY - minY }
        var centerY: Double { (minY + maxY) / 2 }

        /// How far `y` lies outside the platform (0 inside it).
        func distance(toTrackAt y: Double) -> Double {
            if y < minY { return minY - y }
            if y > maxY { return y - maxY }
            return 0
        }

        /// The platform edge facing a track at `y`.
        func edgeY(facing y: Double) -> Double {
            y < centerY ? minY : maxY
        }
    }

    let tracks: [Track]
    let platforms: [Platform]

    var trackCenterYs: [Double] { tracks.map(\.centerY) }
    var stoppingTrackCount: Int { tracks.filter { $0.role == .stopping }.count }
    var passThroughTrackCount: Int { tracks.filter { $0.role == .passThrough }.count }

    /// The layout of `topology` with `dimensions`: through tracks
    /// `trackCenterSpacing` apart, a stopping track `passToStopTrackSpacing`
    /// beyond a through track (or `trackCenterSpacing` from the other main
    /// line), every platform edge `structureGaugeHalfWidth` from the
    /// track it serves.
    static func make(topology: ShinkansenStationTopology, dimensions: ShinkansenStationDimensions) -> ShinkansenTrackLayout {
        let gauge = dimensions.structureGaugeHalfWidth
        let spacing = dimensions.trackCenterSpacing
        let side = dimensions.sidePlatformWidth
        let island = dimensions.islandPlatformWidth
        switch topology {
        case .twoSideTwoPassThrough:
            let pass = spacing / 2
            let stop = pass + dimensions.passToStopTrackSpacing
            return ShinkansenTrackLayout(
                tracks: [Track(index: 0, centerY: -stop, role: .stopping),
                         Track(index: 1, centerY: -pass, role: .passThrough),
                         Track(index: 2, centerY: pass, role: .passThrough),
                         Track(index: 3, centerY: stop, role: .stopping)],
                platforms: [Platform(index: 0, kind: .side, minY: -(stop + gauge + side), maxY: -(stop + gauge), servedTrackIndices: [0]),
                            Platform(index: 1, kind: .side, minY: stop + gauge, maxY: stop + gauge + side, servedTrackIndices: [3])])
        case .twoSideTunnelBracketedAllStop:
            let stop = spacing / 2
            return ShinkansenTrackLayout(
                tracks: [Track(index: 0, centerY: -stop, role: .stopping),
                         Track(index: 1, centerY: stop, role: .stopping)],
                platforms: [Platform(index: 0, kind: .side, minY: -(stop + gauge + side), maxY: -(stop + gauge), servedTrackIndices: [0]),
                            Platform(index: 1, kind: .side, minY: stop + gauge, maxY: stop + gauge + side, servedTrackIndices: [1])])
        case .mixedIslandSideThreeTrackTwoPassThrough:
            let pass = spacing / 2
            let stop = pass + dimensions.passToStopTrackSpacing
            let islandMin = stop + gauge
            let islandMax = islandMin + island
            let outer = islandMax + gauge
            return ShinkansenTrackLayout(
                tracks: [Track(index: 0, centerY: -stop, role: .stopping),
                         Track(index: 1, centerY: -pass, role: .passThrough),
                         Track(index: 2, centerY: pass, role: .passThrough),
                         Track(index: 3, centerY: stop, role: .stopping),
                         Track(index: 4, centerY: outer, role: .stopping)],
                platforms: [Platform(index: 0, kind: .side, minY: -(stop + gauge + side), maxY: -(stop + gauge), servedTrackIndices: [0]),
                            Platform(index: 1, kind: .island, minY: islandMin, maxY: islandMax, servedTrackIndices: [3, 4])])
        case .twoIslandFourTrackAllStop:
            let inner = spacing / 2
            let islandInner = inner + gauge
            let islandOuter = islandInner + island
            let outer = islandOuter + gauge
            return ShinkansenTrackLayout(
                tracks: [Track(index: 0, centerY: -outer, role: .stopping),
                         Track(index: 1, centerY: -inner, role: .stopping),
                         Track(index: 2, centerY: inner, role: .stopping),
                         Track(index: 3, centerY: outer, role: .stopping)],
                platforms: [Platform(index: 0, kind: .island, minY: -islandOuter, maxY: -islandInner, servedTrackIndices: [0, 1]),
                            Platform(index: 1, kind: .island, minY: islandInner, maxY: islandOuter, servedTrackIndices: [2, 3])])
        }
    }

    /// For each stopping track, from −y, the distance from its centre to
    /// the edge of the platform that serves it.
    func stoppingEdgeClearances() -> [Double] {
        tracks.filter { $0.role == .stopping }.compactMap { track -> Double? in
            guard let platform = platforms.first(where: { $0.servedTrackIndices.contains(track.index) }) else { return nil }
            return platform.distance(toTrackAt: track.centerY)
        }
    }

    /// What is wrong with the layout against `dimensions`: a track inside
    /// the structure gauge of a platform, a stopping track whose platform
    /// edge is not 1.70…1.75 m away (too close or a gap), a through track
    /// beside a platform, tracks closer than 4.30 m. Empty when sound.
    func clearanceProblems(dimensions: ShinkansenStationDimensions) -> [String] {
        let tolerance = 1e-9
        let range = ShinkansenStationDimensions.structureGaugeHalfWidthRange
        var found: [String] = []
        for track in tracks {
            let served = platforms.filter { $0.servedTrackIndices.contains(track.index) }
            for platform in platforms {
                let distance = platform.distance(toTrackAt: track.centerY)
                if distance < range.lowerBound - tolerance {
                    found.append("track \(track.index) is \(distance) m from platform \(platform.index), inside the structure gauge")
                }
            }
            switch track.role {
            case .stopping:
                if served.count != 1 {
                    found.append("stopping track \(track.index) is served by \(served.count) platforms")
                }
                for platform in served {
                    let distance = platform.distance(toTrackAt: track.centerY)
                    if distance < range.lowerBound - tolerance || distance > range.upperBound + tolerance {
                        found.append("stopping track \(track.index) is \(distance) m from its platform edge, not 1.70…1.75")
                    }
                }
            case .passThrough:
                if !served.isEmpty { found.append("through track \(track.index) has a platform") }
                for platform in platforms where platform.distance(toTrackAt: track.centerY) <= range.upperBound + tolerance {
                    found.append("through track \(track.index) runs along platform \(platform.index)")
                }
            }
        }
        for (first, second) in zip(tracks, tracks.dropFirst()) {
            let gap = second.centerY - first.centerY
            if gap < ShinkansenStationDimensions.minimumTrackCenterSpacing - tolerance {
                found.append("tracks \(first.index) and \(second.index) are \(gap) m apart, below 4.30")
            }
        }
        let trackIndices = Set(tracks.map(\.index))
        for platform in platforms {
            if !platform.servedTrackIndices.allSatisfy({ trackIndices.contains($0) }) {
                found.append("platform \(platform.index) serves a track that does not exist")
            }
            let allowed = platform.kind == .side
                ? ShinkansenStationDimensions.sidePlatformWidthRange : ShinkansenStationDimensions.islandPlatformWidthRange
            if platform.width < allowed.lowerBound - tolerance || platform.width > allowed.upperBound + tolerance {
                found.append("a \(platform.kind.rawValue) platform \(platform.width) m wide")
            }
        }
        if dimensions.trackCenterSpacing < ShinkansenStationDimensions.minimumTrackCenterSpacing - tolerance {
            found.append("main lines \(dimensions.trackCenterSpacing) m apart, below 4.30")
        }
        return found
    }
}

// MARK: - Frame

/// The heights and extents every part of a station is placed from.
struct ShinkansenStationFrame: Codable, Hashable, Sendable {
    /// The viaduct deck's top.
    let deckTopZ: Double
    /// The deck slab's underside (the box girder below it).
    let deckSlabBottomZ: Double
    /// The box girder's underside (the piers' top).
    let girderBottomZ: Double
    let railTopZ: Double
    let platformTopZ: Double
    /// The underside of the platform roofs (a butterfly roof's gutter).
    let canopyBaseZ: Double
    let concourseTopZ: Double
    /// Half the viaduct's length: the deck runs −this…+this along x.
    let deckHalfLength: Double
    let deckMinY: Double
    let deckMaxY: Double
    /// Where a tunnel portal's middle stands, |x| (0 without portals).
    let portalCenterX: Double

    var deckWidth: Double { deckMaxY - deckMinY }
    var deckCenterY: Double { (deckMinY + deckMaxY) / 2 }
}

// MARK: - Geometry

/// A station built from its template: the frame, the track layout, the
/// boxes and their summary.
struct ShinkansenStationGeometry: Codable, Hashable, Sendable {
    let entryID: String
    let lod: ShinkansenLOD
    let frame: ShinkansenStationFrame
    let layout: ShinkansenTrackLayout
    let primitives: [ShinkansenBoxPrimitive]
    let summary: ShinkansenStationGeometrySummary

    func boxes(tagged tag: ShinkansenPartTag) -> [ShinkansenBoxPrimitive] {
        primitives.filter { $0.partTag == tag }
    }

    /// Faces of the same direction closer than 0.015 m that overlap; empty
    /// when nothing would flicker.
    func validateNoCoplanarOverlap() -> [ShinkansenCoplanarConflict] {
        Map3DShinkansenStationGeometryBuilder.validateNoCoplanarOverlap(primitives)
    }
}

/// What a built station adds up to.
struct ShinkansenStationGeometrySummary: Codable, Hashable, Sendable {
    let boxCount: Int
    let triangleCount: Int
    let vertexCount: Int
    let boundsMinX: Double
    let boundsMinY: Double
    let boundsMinZ: Double
    let boundsMaxX: Double
    let boundsMaxY: Double
    let boundsMaxZ: Double
    /// Each part's box count, in ``ShinkansenPartTag`` order, parts with
    /// no box left out.
    let partCounts: [ShinkansenPartCount]
    let trackCenterYs: [Double]
    let stoppingTrackCount: Int
    let passThroughTrackCount: Int
    /// For each stopping track, from −y, its distance to its platform edge.
    let platformEdgeClearances: [Double]
    let clearanceProblems: [String]
    let nightEmissiveCount: Int

    var clearanceOK: Bool { clearanceProblems.isEmpty }

    func count(of tag: ShinkansenPartTag) -> Int {
        partCounts.first { $0.tag == tag }?.count ?? 0
    }
}

// MARK: - Builder

/// Decision 1482: builds a ``ShinkansenStationTemplateEntry`` into boxes,
/// the same boxes every time.
enum Map3DShinkansenStationGeometryBuilder {
    /// The most triangles a middle station may take, near and far.
    static let nearTriangleBudget = 4_500
    static let farTriangleBudget = 650

    static let deckSlabDepth = 0.6
    static let girderDepth = 2.0
    /// The girder's and the piers' width, a share of the deck's.
    static let girderWidthShare = 0.6
    static let pierThickness = 2.0
    /// Beside the outermost track or platform, for the masts and barriers.
    static let walkwayWidth = 1.5
    /// Beyond a track slab's edge before the walkway.
    static let trackShoulder = 0.5
    static let barrierThickness = 0.3
    static let barrierInset = 0.05
    static let mastSize = 0.4
    static let beamThickness = 0.3
    static let beamDepth = 0.5
    /// The portal beam's underside over the rail top.
    static let beamClearance = 6.05
    static let mastTopOverRail = 6.75
    /// A flat or butterfly roof's underside over the platform top.
    static let canopyClearance = 4.0
    /// A full-span vault's eaves over the rail top: clear of the portal beams.
    static let vaultClearanceOverRail = 7.0
    static let roofThickness = 0.3
    static let canopyEndInset = 10.0
    static let canopyColumnSpacing = 20.0
    static let canopyColumnSize = 0.4
    static let columnInset = 0.8
    static let gutterWidth = 1.0
    static let carCount = 16
    static let carLength = 25.0
    /// A fence panel along one car, open at the doors near its ends.
    static let fencePanelLength = 19.0
    static let fenceHeight = 1.3
    static let fenceInset = 0.2
    static let fenceThickness = 0.1
    static let stripInset = 0.9
    static let stripWidth = 0.3
    /// The concourse's top below the girder.
    static let concourseHeadroom = 0.5
    static let gateDepth = 3.0
    static let gateHalfWidth = 7.0
    static let gateHeight = 3.0
    static let windowBottomZ = 3.4
    static let portalThickness = 2.0
    static let portalPillarWidth = 2.0
    static let portalOpeningOverRail = 7.2
    static let portalLintelDepth = 1.8
    static let hillsideDepth = 30.0
    static let hillsideMargin = 12.0
    static let hillsideOverRail = 15.0

    /// The station of `entry` as `lod`.
    static func build(entry: ShinkansenStationTemplateEntry, lod: ShinkansenLOD) -> ShinkansenStationGeometry {
        let layout = ShinkansenTrackLayout.make(topology: entry.topology, dimensions: entry.dimensions)
        let frame = Self.frame(for: entry, layout: layout)
        var emitter = ShinkansenBoxEmitter(lod: lod)
        let near = lod == .near
        let palette = entry.livery
        let dimensions = entry.dimensions
        let deckHalf = frame.deckHalfLength
        let halfPlatform = entry.platformLengthMeters / 2
        let girderHalfWidth = frame.deckWidth * girderWidthShare / 2

        // The viaduct: deck slab, box girder, piers.
        emitter.add(.viaductDeck, x: (-deckHalf, deckHalf), y: (frame.deckMinY, frame.deckMaxY),
                    z: (frame.deckSlabBottomZ, frame.deckTopZ), color: palette.viaductConcrete)
        emitter.add(.viaductGirder, x: (-deckHalf, deckHalf), y: (frame.deckCenterY - girderHalfWidth, frame.deckCenterY + girderHalfWidth),
                    z: (frame.girderBottomZ, frame.deckSlabBottomZ), color: palette.viaductConcrete)
        let piers = pierPositions(for: entry, frame: frame)
        for x in near ? piers : farPierPositions(piers, spacing: dimensions.pierSpacing) {
            emitter.add(.viaductPier, x: (x - pierThickness / 2, x + pierThickness / 2),
                        y: (frame.deckCenterY - girderHalfWidth, frame.deckCenterY + girderHalfWidth),
                        z: (0, frame.girderBottomZ), color: palette.viaductConcrete)
        }

        // The sound barriers along both deck edges.
        for (low, high) in [(frame.deckMinY + barrierInset, frame.deckMinY + barrierInset + barrierThickness),
                            (frame.deckMaxY - barrierInset - barrierThickness, frame.deckMaxY - barrierInset)] {
            emitter.add(.soundBarrier, x: (-deckHalf, deckHalf), y: (low, high),
                        z: (frame.deckTopZ, frame.deckTopZ + dimensions.soundBarrierHeight), color: palette.soundBarrier)
        }

        if near {
            // Track slabs, rails and contact wires.
            let slabTop = frame.deckTopZ + dimensions.trackSlabThickness
            for track in layout.tracks {
                emitter.add(.trackSlab, x: (-deckHalf, deckHalf),
                            y: (track.centerY - dimensions.trackSlabHalfWidth, track.centerY + dimensions.trackSlabHalfWidth),
                            z: (frame.deckTopZ, slabTop), color: palette.trackSlab)
                for side in [-1.0, 1.0] {
                    let railY = track.centerY + side * dimensions.trackGauge / 2
                    emitter.add(.rail, x: (-deckHalf, deckHalf), y: (railY - 0.035, railY + 0.035),
                                z: (slabTop, frame.railTopZ), color: palette.rail)
                }
                let wireZ = frame.railTopZ + dimensions.contactWireHeight
                emitter.add(.contactWire, x: (-deckHalf, deckHalf), y: (track.centerY - 0.02, track.centerY + 0.02),
                            z: (wireZ - 0.02, wireZ + 0.02), color: palette.contactWire)
            }

            // The AC 25 kV portal frames: a mast in each walkway, a beam between.
            let leftMast = frame.deckMinY + walkwayWidth / 2
            let rightMast = frame.deckMaxY - walkwayWidth / 2
            for x in catenaryPortalPositions(for: entry, frame: frame) {
                for mast in [leftMast, rightMast] {
                    emitter.add(.catenaryMast, x: (x - mastSize / 2, x + mastSize / 2), y: (mast - mastSize / 2, mast + mastSize / 2),
                                z: (frame.deckTopZ, frame.railTopZ + mastTopOverRail), color: palette.catenarySteel)
                }
                emitter.add(.catenaryBeam, x: (x - beamThickness / 2, x + beamThickness / 2),
                            y: (leftMast + mastSize / 2, rightMast - mastSize / 2),
                            z: (frame.railTopZ + beamClearance, frame.railTopZ + beamClearance + beamDepth), color: palette.catenarySteel)
            }

            // Platforms, warning strips, fences, name boards.
            for platform in layout.platforms {
                emitter.add(.platformSlab, x: (-halfPlatform, halfPlatform), y: (platform.minY, platform.maxY),
                            z: (frame.deckTopZ, frame.platformTopZ), color: palette.platformSurface)
                for index in platform.servedTrackIndices {
                    guard let track = layout.tracks.first(where: { $0.index == index }) else { continue }
                    let edge = platform.edgeY(facing: track.centerY)
                    let inward = edge == platform.minY ? 1.0 : -1.0
                    emitter.add(.warningStrip, x: (-(halfPlatform - 1), halfPlatform - 1),
                                y: (edge + inward * stripInset, edge + inward * (stripInset + stripWidth)),
                                z: (frame.platformTopZ, frame.platformTopZ + dimensions.warningStripLift), color: palette.warningStrip)
                    for car in 0..<carCount {
                        let middle = -Double(carCount) * carLength / 2 + carLength * (Double(car) + 0.5)
                        emitter.add(.platformFence, x: (middle - fencePanelLength / 2, middle + fencePanelLength / 2),
                                    y: (edge + inward * fenceInset, edge + inward * (fenceInset + fenceThickness)),
                                    z: (frame.platformTopZ, frame.platformTopZ + fenceHeight), color: palette.platformFence)
                    }
                }
                for x in [-entry.platformLengthMeters / 4, entry.platformLengthMeters / 4] {
                    let y = platform.centerY
                    emitter.add(.nameBoard, x: (x - 1.5, x + 1.5), y: (y - 0.06, y + 0.06),
                                z: (frame.platformTopZ + 2.4, frame.platformTopZ + 3.0), color: palette.nameBoard)
                    emitter.add(.nameBoardBand, x: (x - 1.4, x + 1.4), y: (y - 0.08, y + 0.08),
                                z: (frame.platformTopZ + 2.5, frame.platformTopZ + 2.7), color: palette.corridorBand)
                }
            }
        }

        // The platform roofs.
        addCanopies(to: &emitter, entry: entry, layout: layout, frame: frame, near: near)

        // The concourse under the viaduct, its windows, band and gates.
        let concourseHalf = dimensions.concourseLength / 2
        let concourseMinY = frame.deckCenterY - dimensions.concourseDepth / 2
        emitter.add(.concourse, x: (-concourseHalf, concourseHalf), y: (concourseMinY, concourseMinY + dimensions.concourseDepth),
                    z: (0, frame.concourseTopZ), color: palette.concourseWall)
        if near {
            emitter.add(.concourseWindow, x: (-(concourseHalf - 2), concourseHalf - 2), y: (concourseMinY - 0.05, concourseMinY),
                        z: (windowBottomZ, frame.concourseTopZ - 0.5), color: palette.concourseGlassNight, emissive: true)
            emitter.add(.concourseBand, x: (-(concourseHalf - 1), concourseHalf - 1), y: (concourseMinY - 0.08, concourseMinY),
                        z: (frame.concourseTopZ - 0.4, frame.concourseTopZ - 0.1), color: palette.corridorBand)
            emitter.add(.ticketGate, x: (-gateHalfWidth, gateHalfWidth), y: (concourseMinY - gateDepth, concourseMinY),
                        z: (0, gateHeight), color: palette.concourseWall)
        }

        // The tunnel portals beyond the platform ends.
        if entry.tunnelPortals.hasPortals {
            for side in [-1.0, 1.0] {
                let inner = frame.portalCenterX - portalThickness / 2
                let outer = frame.portalCenterX + portalThickness / 2
                let x = (side * inner, side * outer)
                let wideLow = frame.deckMinY - portalPillarWidth
                let wideHigh = frame.deckMaxY + portalPillarWidth
                emitter.add(.tunnelAbutment, x: x, y: (wideLow, wideHigh), z: (0, frame.deckTopZ), color: palette.portalConcrete)
                if near {
                    let openingTop = frame.railTopZ + portalOpeningOverRail
                    emitter.add(.tunnelPortalPillar, x: x, y: (wideLow, frame.deckMinY), z: (frame.deckTopZ, openingTop), color: palette.portalConcrete)
                    emitter.add(.tunnelPortalPillar, x: x, y: (frame.deckMaxY, wideHigh), z: (frame.deckTopZ, openingTop), color: palette.portalConcrete)
                    emitter.add(.tunnelPortalLintel, x: x, y: (wideLow, wideHigh), z: (openingTop, openingTop + portalLintelDepth),
                                color: palette.portalConcrete)
                }
                emitter.add(.tunnelHillside, x: (side * outer, side * (outer + hillsideDepth)),
                            y: (frame.deckMinY - hillsideMargin, frame.deckMaxY + hillsideMargin),
                            z: (0, frame.railTopZ + hillsideOverRail), color: palette.hillside)
            }
        }

        let boxes = emitter.boxes
        let summary = summarize(boxes, layout: layout, dimensions: dimensions)
        return ShinkansenStationGeometry(entryID: entry.id, lod: lod, frame: frame, layout: layout, primitives: boxes, summary: summary)
    }

    /// The heights and extents of `entry`'s station.
    static func frame(for entry: ShinkansenStationTemplateEntry, layout: ShinkansenTrackLayout) -> ShinkansenStationFrame {
        let dimensions = entry.dimensions
        let deckTop = entry.viaductHeightMeters
        let railTop = deckTop + dimensions.trackSlabThickness + dimensions.railHeight
        let platformTop = railTop + dimensions.platformHeightAboveRail
        var low = Double.infinity
        var high = -Double.infinity
        for track in layout.tracks {
            low = min(low, track.centerY - dimensions.trackSlabHalfWidth - trackShoulder)
            high = max(high, track.centerY + dimensions.trackSlabHalfWidth + trackShoulder)
        }
        for platform in layout.platforms {
            low = min(low, platform.minY)
            high = max(high, platform.maxY)
        }
        let halfPlatform = entry.platformLengthMeters / 2
        let portals = entry.tunnelPortals.hasPortals
        let deckHalf = halfPlatform + (portals ? dimensions.portalOffset - portalThickness / 2 : dimensions.approachLength)
        let canopyBase = entry.canopyStyle == .fullSpanVault ? railTop + vaultClearanceOverRail : platformTop + canopyClearance
        return ShinkansenStationFrame(
            deckTopZ: deckTop,
            deckSlabBottomZ: deckTop - deckSlabDepth,
            girderBottomZ: deckTop - girderDepth,
            railTopZ: railTop,
            platformTopZ: platformTop,
            canopyBaseZ: canopyBase,
            concourseTopZ: deckTop - girderDepth - concourseHeadroom,
            deckHalfLength: deckHalf,
            deckMinY: low - walkwayWidth,
            deckMaxY: high + walkwayWidth,
            portalCenterX: portals ? halfPlatform + dimensions.portalOffset : 0)
    }

    /// The piers' x: every `pierSpacing` from the middle, within the deck,
    /// none in or within a metre of the concourse.
    static func pierPositions(for entry: ShinkansenStationTemplateEntry, frame: ShinkansenStationFrame) -> [Double] {
        let spacing = entry.dimensions.pierSpacing
        let reach = Int(((frame.deckHalfLength - pierThickness) / spacing).rounded(.down))
        let clear = entry.dimensions.concourseLength / 2 + pierThickness
        return (-reach...reach).map { Double($0) * spacing }.filter { abs($0) >= clear }
    }

    /// The far version's piers: every other one.
    static func farPierPositions(_ positions: [Double], spacing: Double) -> [Double] {
        positions.filter { Int(($0 / spacing).rounded()) % 2 == 0 }
    }

    /// The portal frames' x: every `catenaryPortalSpacing` from the middle,
    /// at least 40 m inside the deck's ends.
    static func catenaryPortalPositions(for entry: ShinkansenStationTemplateEntry, frame: ShinkansenStationFrame) -> [Double] {
        let spacing = entry.dimensions.catenaryPortalSpacing
        let reach = Int(((frame.deckHalfLength - 40) / spacing).rounded(.down))
        return (-reach...reach).map { Double($0) * spacing }
    }

    private static func addCanopies(to emitter: inout ShinkansenBoxEmitter, entry: ShinkansenStationTemplateEntry, layout: ShinkansenTrackLayout,
                                    frame: ShinkansenStationFrame, near: Bool) {
        let palette = entry.livery
        let roofHalf = entry.platformLengthMeters / 2 - canopyEndInset
        let base = frame.canopyBaseZ
        let columnReach = Int(((roofHalf - 5) / canopyColumnSpacing).rounded(.down))
        let columnXs = (-columnReach...columnReach).map { Double($0) * canopyColumnSpacing }

        func columns(atY y: Double, from bottom: Double, to top: Double) {
            guard near else { return }
            for x in columnXs {
                emitter.add(.canopyColumn, x: (x - canopyColumnSize / 2, x + canopyColumnSize / 2),
                            y: (y - canopyColumnSize / 2, y + canopyColumnSize / 2), z: (bottom, top), color: palette.canopySteel)
            }
        }

        /// A strip down a side platform's middle and each half of an
        /// island's; down each wing of a butterfly roof (clear of its gutter).
        func lights(for platform: ShinkansenTrackLayout.Platform, under underside: Double, wings: Bool = false) {
            guard near else { return }
            let ys = platform.kind == .side && !wings
                ? [platform.centerY] : [platform.centerY - platform.width / 4, platform.centerY + platform.width / 4]
            for y in ys {
                emitter.add(.canopyLight, x: (-(roofHalf - 2), roofHalf - 2), y: (y - 0.2, y + 0.2),
                            z: (underside - 0.10, underside - 0.04), color: palette.canopyLightNight, emissive: true)
            }
        }

        /// A side platform's back (away from its track), or an island's middle.
        func columnY(_ platform: ShinkansenTrackLayout.Platform) -> Double {
            guard platform.kind == .side, let served = platform.servedTrackIndices.first,
                  let track = layout.tracks.first(where: { $0.index == served }) else { return platform.centerY }
            return platform.edgeY(facing: track.centerY) == platform.minY ? platform.maxY - columnInset : platform.minY + columnInset
        }

        switch entry.canopyStyle {
        case .cantilever:
            for platform in layout.platforms {
                emitter.add(.canopyRoof, x: (-roofHalf, roofHalf), y: (platform.minY, platform.maxY),
                            z: (base, base + roofThickness), color: palette.canopyRoof)
                columns(atY: columnY(platform), from: frame.platformTopZ, to: base)
                lights(for: platform, under: base)
            }
        case .butterfly:
            let wingBottom = base + roofThickness + 0.05
            let wingTop = wingBottom + 0.25
            for platform in layout.platforms {
                if near {
                    let middle = platform.centerY
                    emitter.add(.canopyRoof, x: (-roofHalf, roofHalf), y: (middle - gutterWidth / 2, middle + gutterWidth / 2),
                                z: (base, base + roofThickness), color: palette.canopySteel)
                    emitter.add(.canopyRoof, x: (-roofHalf, roofHalf), y: (platform.minY, middle - gutterWidth / 2),
                                z: (wingBottom, wingTop), color: palette.canopyRoof)
                    emitter.add(.canopyRoof, x: (-roofHalf, roofHalf), y: (middle + gutterWidth / 2, platform.maxY),
                                z: (wingBottom, wingTop), color: palette.canopyRoof)
                } else {
                    emitter.add(.canopyRoof, x: (-roofHalf, roofHalf), y: (platform.minY, platform.maxY),
                                z: (wingBottom, wingTop), color: palette.canopyRoof)
                }
                columns(atY: platform.centerY, from: frame.platformTopZ, to: base)
                lights(for: platform, under: wingBottom, wings: true)
            }
        case .fullSpanVault:
            let low = layout.platforms.map(\.minY).min() ?? 0
            let high = layout.platforms.map(\.maxY).max() ?? 0
            let third = (high - low) / 3
            if near {
                emitter.add(.canopyRoof, x: (-roofHalf, roofHalf), y: (low, low + third),
                            z: (base, base + roofThickness), color: palette.canopyRoof)
                emitter.add(.canopyRoof, x: (-roofHalf, roofHalf), y: (low + third, high - third),
                            z: (base + 0.6, base + 0.6 + roofThickness), color: palette.canopyRoof)
                emitter.add(.canopyRoof, x: (-roofHalf, roofHalf), y: (high - third, high),
                            z: (base, base + roofThickness), color: palette.canopyRoof)
            } else {
                emitter.add(.canopyRoof, x: (-roofHalf, roofHalf), y: (low, high),
                            z: (base, base + 0.6 + roofThickness), color: palette.canopyRoof)
            }
            for platform in layout.platforms {
                columns(atY: columnY(platform), from: frame.platformTopZ, to: base)
                lights(for: platform, under: base)
            }
        }
    }

    private static func summarize(_ boxes: [ShinkansenBoxPrimitive], layout: ShinkansenTrackLayout,
                                  dimensions: ShinkansenStationDimensions) -> ShinkansenStationGeometrySummary {
        let counts = ShinkansenPartTag.allCases.compactMap { tag -> ShinkansenPartCount? in
            let count = boxes.filter { $0.partTag == tag }.count
            return count > 0 ? ShinkansenPartCount(tag: tag, count: count) : nil
        }
        return ShinkansenStationGeometrySummary(
            boxCount: boxes.count,
            triangleCount: boxes.count * ShinkansenBoxPrimitive.trianglesPerBox,
            vertexCount: boxes.count * ShinkansenBoxPrimitive.verticesPerBox,
            boundsMinX: boxes.map(\.minX).min() ?? 0,
            boundsMinY: boxes.map(\.minY).min() ?? 0,
            boundsMinZ: boxes.map(\.minZ).min() ?? 0,
            boundsMaxX: boxes.map(\.maxX).max() ?? 0,
            boundsMaxY: boxes.map(\.maxY).max() ?? 0,
            boundsMaxZ: boxes.map(\.maxZ).max() ?? 0,
            partCounts: counts,
            trackCenterYs: layout.trackCenterYs,
            stoppingTrackCount: layout.stoppingTrackCount,
            passThroughTrackCount: layout.passThroughTrackCount,
            platformEdgeClearances: layout.stoppingEdgeClearances(),
            clearanceProblems: layout.clearanceProblems(dimensions: dimensions),
            nightEmissiveCount: boxes.filter(\.emissiveNight).count)
    }

    // MARK: Checks

    /// Every pair of boxes with faces of the same direction less than
    /// `minimumOffset` apart that overlap with an area: they would flicker.
    /// Faces that only touch along an edge, and faces of opposite
    /// directions (a box standing on another), are fine.
    static func validateNoCoplanarOverlap(_ boxes: [ShinkansenBoxPrimitive],
                                          minimumOffset: Double = ShinkansenStationDimensions.minimumCoplanarOffset) -> [ShinkansenCoplanarConflict] {
        let areaEpsilon = 1e-6
        var conflicts: [ShinkansenCoplanarConflict] = []
        for first in boxes.indices {
            for second in boxes.indices where second > first {
                let a = boxes[first]
                let b = boxes[second]
                for axis in 0..<3 {
                    let u = (axis + 1) % 3
                    let v = (axis + 2) % 3
                    let overlapU = min(a.maximum(u), b.maximum(u)) - max(a.minimum(u), b.minimum(u))
                    let overlapV = min(a.maximum(v), b.maximum(v)) - max(a.minimum(v), b.minimum(v))
                    guard overlapU > areaEpsilon, overlapV > areaEpsilon else { continue }
                    for positive in [false, true] {
                        let offset = positive ? abs(a.maximum(axis) - b.maximum(axis)) : abs(a.minimum(axis) - b.minimum(axis))
                        if offset < minimumOffset - 1e-9 {
                            conflicts.append(ShinkansenCoplanarConflict(firstIndex: first, secondIndex: second,
                                                                        firstTag: a.partTag, secondTag: b.partTag,
                                                                        axis: axis, positiveFace: positive, offset: offset))
                        }
                    }
                }
            }
        }
        return conflicts
    }

    /// Over the near or far triangle budget.
    static func budgetProblems(_ geometry: ShinkansenStationGeometry) -> [String] {
        let budget = geometry.lod == .near ? nearTriangleBudget : farTriangleBudget
        let triangles = geometry.summary.triangleCount
        return triangles > budget ? ["\(geometry.entryID) \(geometry.lod.rawValue): \(triangles) triangles, over \(budget)"] : []
    }

    /// Everything wrong with a built station: the budget, the clearances,
    /// flickering faces, a warning strip not lifted, a portal reaching a
    /// platform, a pier in the concourse, a concourse wider than the deck.
    static func problems(_ geometry: ShinkansenStationGeometry, entry: ShinkansenStationTemplateEntry) -> [String] {
        var found = budgetProblems(geometry)
        found += geometry.summary.clearanceProblems.map { "\(geometry.entryID): \($0)" }
        let conflicts = geometry.validateNoCoplanarOverlap()
        if !conflicts.isEmpty {
            found.append("\(geometry.entryID) \(geometry.lod.rawValue): \(conflicts.count) coplanar overlaps, first \(conflicts[0])")
        }
        let platforms = geometry.boxes(tagged: .platformSlab)
        let platformTop = geometry.frame.platformTopZ
        for strip in geometry.boxes(tagged: .warningStrip)
        where strip.maxZ - platformTop < ShinkansenStationDimensions.minimumWarningStripLift - 1e-9 {
            found.append("\(geometry.entryID): a warning strip \(strip.maxZ - platformTop) m over the platform")
        }
        let halfPlatform = entry.platformLengthMeters / 2
        for portal in geometry.primitives.filter(\.partTag.isTunnelPortal) {
            if min(abs(portal.minX), abs(portal.maxX)) <= halfPlatform || platforms.contains(where: { $0.intersects(portal) }) {
                found.append("\(geometry.entryID): a tunnel portal reaches a platform")
            }
        }
        let concourses = geometry.boxes(tagged: .concourse)
        for pier in geometry.boxes(tagged: .viaductPier) where concourses.contains(where: { $0.intersects(pier) }) {
            found.append("\(geometry.entryID): a pier inside the concourse")
        }
        if entry.dimensions.concourseDepth > geometry.frame.deckWidth - 2 {
            found.append("\(geometry.entryID): the concourse is wider than the deck")
        }
        return found
    }
}

/// Collects boxes from their extents on each axis (either order).
private struct ShinkansenBoxEmitter {
    let lod: ShinkansenLOD
    var boxes: [ShinkansenBoxPrimitive] = []

    init(lod: ShinkansenLOD) {
        self.lod = lod
    }

    mutating func add(_ tag: ShinkansenPartTag, x: (Double, Double), y: (Double, Double), z: (Double, Double),
                      color: UInt32, emissive: Bool = false) {
        let (x0, x1) = (min(x.0, x.1), max(x.0, x.1))
        let (y0, y1) = (min(y.0, y.1), max(y.0, y.1))
        let (z0, z1) = (min(z.0, z.1), max(z.0, z.1))
        boxes.append(ShinkansenBoxPrimitive(
            partTag: tag,
            centerX: (x0 + x1) / 2, centerY: (y0 + y1) / 2, centerZ: (z0 + z1) / 2,
            sizeX: x1 - x0, sizeY: y1 - y0, sizeZ: z1 - z0,
            colorHex: color, emissiveNight: emissive, lod: lod))
    }
}
