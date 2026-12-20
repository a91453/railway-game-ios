import Foundation
import GameCore

/// A real-world map of the whole of Taiwan (decision 88): the main island
/// and Penghu, with Green Island, Orchid Island and the islets off the
/// coast in the same box; Kinmen and Matsu, off the coast of the mainland,
/// would make the map much wider, mostly sea, and are left out.
///
/// The map is the box's middle (``anchor``) and as much world round it as
/// the box reaches (``bounds``), laid over the Earth as any real-world map
/// (``RealWorldFrame``, Web Mercator at the anchor's latitude: a
/// kilometre on the ground counts as some 1.012 km at Keelung and 0.988 km
/// at Eluanbi, which the game does not correct yet).
///
/// Its land is read in as it is needed: some 5 million 64 m cells of people
/// are too many to spread out when the game starts, so it starts with none,
/// and the land within ``landReach`` of each station comes in as the
/// station is built (``GameSession/readLandRoundStations()``).
public enum WholeTaiwan {
    /// The box, in degrees: west of Penghu's Huayu to east of Sandiao Cape,
    /// north of Fugui Cape and Keelung Islet to south of Eluanbi.
    public static let west = 119.25
    public static let east = 122.05
    public static let north = 25.35
    public static let south = 21.85

    /// The middle of the box: halfway in longitude, and at the latitude
    /// halfway between its edges in Web Mercator, so the box lies evenly
    /// round it.
    public static let anchor: GeoAnchor = {
        let y = (RealWorldFrame.mercatorY(north) + RealWorldFrame.mercatorY(south)) / 2
        let latitude = asin(tanh((0.5 - y / RealWorldFrame.worldPoints) * 2 * Double.pi)) * 180 / .pi
        guard let anchor = GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: (west + east) / 2) else {
            preconditionFailure("The middle of Taiwan is not on the Earth.")
        }
        return anchor
    }()

    /// The world round ``anchor`` that holds the box, in whole world units:
    /// twice the farther of each pair of edges, rounded up.
    public static let bounds: WorldBounds = {
        let frame = RealWorldFrame(anchor: anchor, bounds: .standard)
        let corners = [(north, west), (south, east)].map { frame.worldPosition(latitude: $0.0, longitude: $0.1) }
        let halfWidth = corners.map { abs($0.x - frame.middleX) }.max() ?? 0
        let halfHeight = corners.map { abs($0.y - frame.middleY) }.max() ?? 0
        do {
            return try WorldBounds(width: Int64((2 * halfWidth).rounded(.up)), height: Int64((2 * halfHeight).rounded(.up)))
        } catch {
            preconditionFailure("Taiwan does not fit in a world: \(error)")
        }
    }()

    /// How far round a station its land is read in: 2 km, the farthest a
    /// town round it is likely to reach, two and a half times its 800 m
    /// catchment.
    public static let landReach: Int64 = 2_000 * WorldCoordinate.unitsPerMetre

    /// How far round a high-speed station its land is read in (decision
    /// 168): the radius of the hinterland its intercity trips come from
    /// (``HighSpeed/hinterlandRadius``, 8 km), four times a metro station's.
    public static let highSpeedLandReach: Int64 = HighSpeed.hinterlandRadius
}

extension GameWorld {
    /// A new game on the whole of Taiwan (decision 88): ``newGame(anchor:bounds:balance:eventSeed:land:)``
    /// on ``WholeTaiwan/bounds`` round ``WholeTaiwan/anchor``, with its
    /// land read in as it is needed, none yet.
    public static func newWholeTaiwanGame(balance: Money = startingBalance, eventSeed: UInt32 = 1) -> GameWorld {
        var world = newGame(anchor: WholeTaiwan.anchor, bounds: WholeTaiwan.bounds, balance: balance, eventSeed: eventSeed, land: [])
        world.setLandOnDemand()
        return world
    }

    /// Whether the world is a game on the whole of Taiwan (laid over
    /// ``WholeTaiwan/bounds`` round ``WholeTaiwan/anchor``). Since
    /// 2026-11-14 it counts no achievements, as the map picker has said
    /// since decision 88's later note: all of it is open from the start,
    /// which a map bought tile by tile is not.
    public var isWholeTaiwan: Bool {
        geoAnchor == WholeTaiwan.anchor && bounds == WholeTaiwan.bounds
    }
}

extension GameSession {
    /// Reads in the land within ``WholeTaiwan/landReach`` of every station
    /// of `world` whose blocks are not read yet, on a map whose land is
    /// read in as it is needed (decision 88), from `population` and
    /// `places` (``LandImport/cells(in:population:places:water:frame:bounds:)``)
    /// and, since decision 105, the blocks' `water`
    /// (``WaterGrid/cells(frame:bounds:in:)``) and, since decision 115,
    /// their steep slopes, and since decision 147 the cells' `coverage`;
    /// nothing for any other map, or without the population.
    ///
    /// Since decision 167 also the whole of every tile the company owns of a
    /// map it buys tile by tile (``GameWorld/mapExpansion``): the first as
    /// the game begins, each next as it is bought (the same edit, so Undo
    /// takes both back).
    ///
    /// Since decision 168 the land within ``WholeTaiwan/highSpeedLandReach``
    /// of the stations a high-speed line calls at, which are the people
    /// their intercity trips come from.
    ///
    /// Decision 400's sequel: and the roads of every block read, from
    /// `baseMap` (``readRoads(in:baseMap:ahead:)``), those of `roads` read
    /// already taken from it.
    nonisolated static func readLand(
        roundStationsOf world: inout GameWorld, population: PopulationGrid?, places: PlaceGrid?, water: WaterGrid? = nil, coverage: CoverageGrid? = nil,
        baseMap: BaseMapTiles? = nil, roads: RoadsReadAhead? = nil
    ) {
        readLand(blocks: blocksRoundStations(of: world), in: &world, population: population, places: places, water: water, coverage: coverage)
        readRoads(in: &world, baseMap: baseMap, ahead: roads)
    }

    /// The blocks ``readLand(roundStationsOf:population:places:water:coverage:baseMap:roads:)``
    /// reads the land of: those within ``WholeTaiwan/landReach`` of a
    /// station, ``WholeTaiwan/highSpeedLandReach`` of a high-speed one,
    /// and every tile the company owns. Decision 440: on a real-world map
    /// whose land came all at once, the blocks whose roads are read.
    nonisolated static func blocksRoundStations(of world: GameWorld) -> Set<LandBlock> {
        var wanted = blocks(within: WholeTaiwan.landReach, of: world.stations.map(\.location), in: world.bounds)
        let fast = world.highSpeedStations
        if !fast.isEmpty {
            wanted.formUnion(blocks(
                within: WholeTaiwan.highSpeedLandReach, of: world.stations.filter { fast.contains($0.id) }.map(\.location), in: world.bounds
            ))
        }
        if let expansion = world.mapExpansion {
            for tile in expansion.owned {
                wanted.formUnion(tile.landBlocks(in: world.bounds))
            }
        }
        return wanted
    }

    /// Reads in the land within `reach` of each of `points` whose blocks
    /// are not read yet, as ``readLand(roundStationsOf:population:places:water:)``
    /// does round stations: also under a building about to be placed
    /// (decision 95), so it buys out the city's buildings there.
    nonisolated static func readLand(
        within reach: Int64, of points: [PlanPoint], in world: inout GameWorld, population: PopulationGrid?, places: PlaceGrid?, water: WaterGrid? = nil,
        coverage: CoverageGrid? = nil, baseMap: BaseMapTiles? = nil
    ) {
        readLand(
            blocks: blocks(within: reach, of: points, in: world.bounds), in: &world, population: population, places: places, water: water,
            coverage: coverage
        )
        readRoads(in: &world, baseMap: baseMap)
    }

    /// The blocks of a world of `bounds` some part of which lies within
    /// `reach` of one of `points`.
    nonisolated private static func blocks(within reach: Int64, of points: [PlanPoint], in bounds: WorldBounds) -> Set<LandBlock> {
        var found = Set<LandBlock>()
        for point in points {
            found.formUnion(Land.blocks(within: reach, of: point, in: bounds))
        }
        return found
    }

    /// Reads in whichever of `blocks` the map has not read yet.
    nonisolated private static func readLand(
        blocks candidates: Set<LandBlock>, in world: inout GameWorld, population: PopulationGrid?, places: PlaceGrid?, water: WaterGrid?,
        coverage: CoverageGrid?
    ) {
        guard let read = world.landBlocks, !candidates.isEmpty, let population, let frame = RealWorldFrame(world: world) else { return }
        let wanted = candidates.subtracting(read)
        guard !wanted.isEmpty else { return }
        var cells = LandImport.cells(in: wanted, population: population, places: places, water: water, frame: frame, bounds: world.bounds)
        // Decision 147: each cell's real coverage, when the app has it.
        if let coverage {
            cells = coverage.covering(cells, frame: frame)
        }
        let wet = water?.cells(frame: frame, bounds: world.bounds, in: wanted) ?? []
        // Decision 115: the steep slopes come from the same file.
        let steep = water?.steepCells(frame: frame, bounds: world.bounds, in: wanted) ?? []
        world.applyMapPackBatch { world in
            try world.expandLand(wanted.sorted(), cells: cells, water: wet, steep: steep)
            // Decision 1025: and how dear its places are.
            if let prices = coverage?.landPrice {
                try world.setLandLocations(prices.locations(in: wanted, frame: frame, bounds: world.bounds))
            }
        }
    }
}

extension GameWorld {
    /// A downloaded batch may fail validation after an earlier edit succeeded.
    /// Keep rejected blocks unread so a corrected pack can supply them later.
    @discardableResult
    mutating func applyMapPackBatch(_ apply: (inout GameWorld) throws -> Void) -> Bool {
        var candidate = self
        do {
            try apply(&candidate)
            self = candidate
            return true
        } catch {
            return false
        }
    }
}
