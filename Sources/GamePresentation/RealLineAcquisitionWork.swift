import Foundation
import GameCore

// Decision 1919 (KANSAI-16LINE-PERF, phase 3): what one offer of a real line
// works out more than once, worked out once. A line for sale is tried many
// ways (its stations raised or not, beside the company's track or not, clear
// of it or not) and most of the ways come to the same purchase, or follow
// the same drawing over the same ground. All of it lives as long as the
// offer is being laid out and no longer; nothing here is kept in `GameWorld`
// or saved.

/// A purchase as its offer built it (decision 1919): what tells the world
/// it was built on, and that world with the line bought. The purchase takes
/// it over where the world is still the one the offer was laid out on.
final class RealLineTrial: Sendable {
    let acquisition: RealLineAcquisition
    let price: RealLineAcquisitionPrice
    /// The world the offer was laid out on; `nil` where it cannot be told
    /// again, and the line is built again.
    private let before: WorldFingerprint?
    /// A ``GameWorld/pricingCopy()`` of it with the line bought.
    private let after: GameWorld

    init(acquisition: RealLineAcquisition, price: RealLineAcquisitionPrice, before: WorldFingerprint?, after: GameWorld) {
        self.acquisition = acquisition
        self.price = price
        self.before = before
        self.after = after
    }

    /// `world` with the line bought, as building it there leaves it; `nil`
    /// where it is to be built: `world` is no longer as the offer found it
    /// (a minute played, an edit made), its cash does not cover it, or the
    /// purchase takes up track first, which can pay some of its price back
    /// (``GameWorld/paid(from:)``). The cash alone may differ: a line of a
    /// bundle is laid out on a pricing copy.
    func built(on world: GameWorld) -> GameWorld? {
        // The whole world is read last, only where all else allows it.
        guard acquisition.clearing == nil, let before, before.clock == world.clock, let built = after.paid(from: world),
              before == WorldFingerprint(of: world)
        else { return nil }
        return built
    }

    /// The purchases the player's command is about to make, as their offers
    /// built them, while it runs (``GameSession/acquireRealLines(_:)``).
    @TaskLocal static var inHand: [RealLineTrial] = []
}

extension RealLineBundleOffer {
    /// Decision 2171: the same offer without the worlds its lines were built
    /// in: what it lays and costs is as it was, and buying it builds them
    /// again.
    var withoutTrials: RealLineBundleOffer {
        RealLineBundleOffer(bundle: bundle, offers: offers.map { line in
            var line = line
            line.trial = nil
            return line
        })
    }
}

extension GameSession {
    /// Decision 2171: the system says memory runs short on a device of
    /// `tier`. On ``DeviceMemoryTier/tight`` the worlds built for the offers
    /// at hand (the purchase card's and the traced line's, one for each line
    /// of a bundle) are let go of, and so are those of an offer still being
    /// laid out, once it is: the lines are built again if bought. Any other
    /// device has room for them.
    public func memoryRunsShort(on tier: DeviceMemoryTier) {
        guard tier == .tight else { return }
        trialReleases += 1
        if let offer = shownRealLineOffer, offer.offers.contains(where: { $0.trial != nil }) { shownRealLineOffer = offer.withoutTrials }
        if let quote = tracedSaleQuote { tracedSaleQuote?.offer = quote.offer.withoutTrials }
    }
}

/// Decision 2091: what tells one world from another without keeping it: its
/// clock and a hash of all a save of its ``GameWorld/pricingCopy()`` holds,
/// so of everything but its cash. A field a later save version adds is in it
/// without a change here. Two worlds that differ have the same one by a
/// chance of 1 in 2^64.
///
/// Swift seeds its hashes afresh each time the app opens: it is good for as
/// long as the app runs, and is never saved.
struct WorldFingerprint: Equatable, Sendable {
    let clock: GameClock
    private let hash: Int

    /// `nil` for a world that cannot be saved.
    init?(of world: GameWorld) {
        let encoder = HashingEncoder()
        guard (try? world.pricingCopy().encode(to: encoder)) != nil else { return nil }
        clock = world.clock
        hash = encoder.state.hasher.finalize()
    }
}

/// Decision 2091: an encoder that writes nothing: what it is given goes into
/// one hash, whole where it is `Hashable` and else part by part, each under
/// its key.
private struct HashingEncoder: Encoder {
    final class State {
        var hasher = Hasher()

        func combine(_ value: some Encodable) throws {
            if let value = value as? any Hashable {
                hasher.combine(value)
            } else {
                try value.encode(to: HashingEncoder(state: self))
            }
        }
    }

    /// What comes before each part, so that no two ways of nesting the same
    /// values hash alike.
    private enum Mark: Hashable {
        case keyed, unkeyed, element, null
        case key(String)
    }

    var state = State()
    var codingPath: [any CodingKey] { [] }
    var userInfo: [CodingUserInfoKey: Any] { [:] }

    func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
        state.hasher.combine(Mark.keyed)
        return KeyedEncodingContainer(Keyed(state: state))
    }

    func unkeyedContainer() -> any UnkeyedEncodingContainer {
        state.hasher.combine(Mark.unkeyed)
        return Unkeyed(state: state)
    }

    func singleValueContainer() -> any SingleValueEncodingContainer {
        Single(state: state)
    }

    private struct Keyed<Key: CodingKey>: KeyedEncodingContainerProtocol {
        let state: State
        var codingPath: [any CodingKey] { [] }

        private func under(_ key: String) -> HashingEncoder {
            state.hasher.combine(Mark.key(key))
            return HashingEncoder(state: state)
        }

        mutating func encodeNil(forKey key: Key) {
            _ = under(key.stringValue)
            state.hasher.combine(Mark.null)
        }

        mutating func encode(_ value: some Encodable, forKey key: Key) throws {
            try under(key.stringValue).state.combine(value)
        }

        mutating func nestedContainer<Nested: CodingKey>(keyedBy type: Nested.Type, forKey key: Key) -> KeyedEncodingContainer<Nested> {
            under(key.stringValue).container(keyedBy: type)
        }

        mutating func nestedUnkeyedContainer(forKey key: Key) -> any UnkeyedEncodingContainer {
            under(key.stringValue).unkeyedContainer()
        }

        mutating func superEncoder() -> any Encoder { under("super") }
        mutating func superEncoder(forKey key: Key) -> any Encoder { under(key.stringValue) }
    }

    private struct Unkeyed: UnkeyedEncodingContainer {
        let state: State
        var codingPath: [any CodingKey] { [] }
        private(set) var count = 0

        init(state: State) {
            self.state = state
        }

        private mutating func next() -> HashingEncoder {
            count += 1
            state.hasher.combine(Mark.element)
            return HashingEncoder(state: state)
        }

        mutating func encodeNil() {
            _ = next()
            state.hasher.combine(Mark.null)
        }

        mutating func encode(_ value: some Encodable) throws {
            try next().state.combine(value)
        }

        mutating func nestedContainer<Nested: CodingKey>(keyedBy type: Nested.Type) -> KeyedEncodingContainer<Nested> {
            next().container(keyedBy: type)
        }

        mutating func nestedUnkeyedContainer() -> any UnkeyedEncodingContainer { next().unkeyedContainer() }
        mutating func superEncoder() -> any Encoder { next() }
    }

    private struct Single: SingleValueEncodingContainer {
        let state: State
        var codingPath: [any CodingKey] { [] }

        mutating func encodeNil() {
            state.hasher.combine(Mark.null)
        }

        mutating func encode(_ value: some Encodable) throws {
            try state.combine(value)
        }
    }
}

/// The ground a line is planned on (decision 1919): the world with the land
/// the line buys and the ground under it read in.
final class RealLineGround: Sendable {
    let world: GameWorld

    init(_ world: GameWorld) {
        self.world = world
    }

    var isMapped: Bool { world.ground.isMapped }

    func height(at point: PlanPoint) -> Int64? { world.groundHeight(at: point) }

    func isWater(at point: PlanPoint) -> Bool {
        world.terrain.isWater(row: Int(point.y / Land.cellLength), column: Int(point.x / Land.cellLength))
    }
}

/// The ground and the water under one way of a line, as far as they were
/// read (decision 1919): laid again a little gentler, or held clear of
/// another track, the line stands on the same samples but for a few.
final class RealLineWayGround: @unchecked Sendable {
    private let lock = NSLock()
    private var known: [Double: (ground: Double, wet: Bool)] = [:]

    /// The ground's height and whether there is water at each of `samples`
    /// along `path`.
    func read(
        _ samples: [Double], along path: WorldPath, ground: (WorldVector) -> Double, water: (WorldVector) -> Bool
    ) -> (ground: [Double], wet: [Bool]) {
        lock.withLock {
            var heights: [Double] = [], wet: [Bool] = []
            heights.reserveCapacity(samples.count)
            wet.reserveCapacity(samples.count)
            for sample in samples {
                let here: (ground: Double, wet: Bool)
                if let read = known[sample] {
                    here = read
                } else {
                    let point = path.point(at: sample)
                    here = (ground(point), water(point))
                    known[sample] = here
                }
                heights.append(here.ground)
                wet.append(here.wet)
            }
            return (heights, wet)
        }
    }
}

/// What laying one line out on one world has worked out already (decision
/// 1919), shared by every way the line is tried there
/// (``RealLineLaying/work``). Each answer is kept under all it was worked
/// out from but the world, the maps and the drawings, which are the
/// laying's own and never change under it.
final class RealLineLayingWork: @unchecked Sendable {
    private let lock = NSLock()

    /// `memo`'s answer to `key`, worked out the first time.
    private func once<Key: Hashable, Answer>(
        _ memo: ReferenceWritableKeyPath<RealLineLayingWork, [Key: Answer]>, _ key: Key, _ answer: () -> Answer
    ) -> Answer {
        if let known = lock.withLock({ self[keyPath: memo][key] }) { return known }
        let found = answer()
        lock.withLock { self[keyPath: memo][key] = found }
        return found
    }

    // MARK: - The purchases tried

    private var laidOn: WorldFingerprint??

    /// What tells `world`, the one the line is laid out on, for the
    /// purchases built there: read once, however many ways the line is
    /// tried (decision 2091).
    func fingerprint(of world: GameWorld) -> WorldFingerprint? {
        if let known = lock.withLock({ laidOn }) { return known }
        let found = WorldFingerprint(of: world)
        lock.withLock { laidOn = .some(found) }
        return found
    }

    /// GameCore's answer to each purchase tried that it refused.
    private var refused: [RealLineAcquisition: GameError] = [:]
    /// The last purchase it took: the one an offer ends with.
    private var taken: RealLineTrial?
    /// How many purchases were asked about, and how many were built for it
    /// (`RealLineOfferCostTests`).
    private(set) var asked = 0
    private(set) var built = 0

    /// What building `acquisition` comes to: `build`, or its answer when it
    /// was asked before.
    func trial(of acquisition: RealLineAcquisition, build: () throws(GameError) -> RealLineTrial) throws(GameError) -> RealLineTrial {
        lock.lock()
        asked += 1
        let known = refused[acquisition], last = taken
        if known == nil, last?.acquisition != acquisition { built += 1 }
        lock.unlock()
        if let known { throw known }
        if let last, last.acquisition == acquisition { return last }
        do throws(GameError) {
            let trial = try build()
            lock.withLock { taken = trial }
            return trial
        } catch {
            lock.withLock { refused[acquisition] = error }
            throw error
        }
    }

    // MARK: - The way

    typealias DrawnWay = (way: WorldPath, runs: RealLineRuns, points: [WorldVector], system: String)

    private var drawnWays: [String: DrawnWay?] = [:]

    /// ``RealLineLaying/drawnWayAndStops(of:frame:railways:traces:)`` of
    /// the line `id`.
    func drawnWay(of id: String, _ draw: () -> DrawnWay?) -> DrawnWay? {
        once(\.drawnWays, id, draw)
    }

    private struct Kept: Hashable {
        let way: [WorldVector]
        let lane: RealLineLane
        let offset: Double
        let islands: [[Double]]
        let platform: Double
        let shared: ClosedRange<Double>?
    }

    private var keptInLanes: [Kept: WorldPath] = [:]

    /// ``RealLineLaying/keptInLane(_:beside:lane:offset:islands:platform:)``,
    /// `other` the drawing of the line the lane is beside.
    func keptInLane(
        _ way: WorldPath, beside other: WorldPath, lane: RealLineLane, offset: Double, islands: [(along: Double, offset: Double)], platform: Double,
        shared: ClosedRange<Double>? = nil
    ) -> WorldPath {
        once(\.keptInLanes, Kept(way: way.points, lane: lane, offset: offset, islands: islands.map { [$0.along, $0.offset] }, platform: platform, shared: shared)) {
            RealLineLaying.keptInLane(way, beside: other, lane: lane, offset: offset, islands: islands, platform: platform, shared: shared)
        }
    }

    private struct Structures: Hashable {
        let way: [WorldVector]
        let system: String
        let reach: Double
    }

    private var structures: [Structures: [TrackRise.Carried]] = [:]

    /// ``RealRailStructures/stretches(along:frame:system:reach:)`` of the
    /// laying's structures.
    func stretches(along way: WorldPath, system: String, reach: Double, _ find: () -> [TrackRise.Carried]) -> [TrackRise.Carried] {
        once(\.structures, Structures(way: way.points, system: system, reach: reach), find)
    }

    /// All of a corridor's plan but the laying's own
    /// (``RealLineLaying/corridorPlans(for:runs:path:spans:busy:second:ramp:railways:frame:traces:)``).
    struct Corridor: Hashable {
        let line: String
        let shares: Bool
        let stops: [String]
        let way: [WorldVector]
        let spans: [ClosedRange<Double>]
        let busy: [ClosedRange<Double>]
        /// Where the second track leaves the first and comes back.
        let second: [Double]
        let ramp: Double
    }

    private var corridorsPlanned: [Corridor: [RealLineLaying.CorridorPlan]] = [:]

    func corridors(_ asked: Corridor, _ plan: () -> [RealLineLaying.CorridorPlan]) -> [RealLineLaying.CorridorPlan] {
        once(\.corridorsPlanned, asked, plan)
    }

    // MARK: - The ground

    private struct Read: Hashable {
        let samples: [PlanPoint]
        let beside: [PlanPoint]
        let tiles: [MapTile]
    }

    private var grounds: [Read: RealLineGround] = [:]

    /// The world with `tiles` bought and the ground under `samples` and
    /// `beside` read in.
    func ground(under samples: [PlanPoint], beside: [PlanPoint], tiles: [MapTile], _ read: () -> GameWorld) -> RealLineGround {
        once(\.grounds, Read(samples: samples, beside: beside, tiles: tiles)) { RealLineGround(read()) }
    }

    private struct Way: Hashable {
        let ground: ObjectIdentifier
        let way: [WorldVector]
        let loops: [[WorldVector]]
        let reaches: [Double]
        let beside: Double?
    }

    private var ways: [Way: RealLineWayGround] = [:]

    /// The ground under `way` on `ground`, with that `beside` it and along
    /// its `loops`, each as far as its reach.
    func wayGround(
        of way: WorldPath, on ground: RealLineGround, beside: Double?, loops: [(points: [WorldVector], reach: Double)]
    ) -> RealLineWayGround {
        once(\.ways, Way(ground: ObjectIdentifier(ground), way: way.points, loops: loops.map(\.points), reaches: loops.map(\.reach), beside: beside)) {
            RealLineWayGround()
        }
    }

    private var rises: [TrackRise.Asked: TrackRise?] = [:]

    /// ``TrackRise/init(_:)``.
    func rise(_ asked: TrackRise.Asked) -> TrackRise? {
        once(\.rises, asked) { TrackRise(asked) }
    }

    // MARK: - The edges

    /// An edge seen from above: its length and the ground it covers are the
    /// same whatever its heights.
    private struct Edge: Hashable {
        let from: PlanPoint
        let to: PlanPoint
        let curve: TrackCurve

        var geometry: TrackGeometry? {
            TrackGeometry(from: WorldCoordinate(x: from.x, y: from.y, z: 0), to: WorldCoordinate(x: to.x, y: to.y, z: 0), curve: curve)
        }
    }

    private var lengths: [Edge: Int64?] = [:]
    private var covers: [Edge: [PlanPoint]] = [:]
    private var networkEdges: [TrackEdgeID: TrackGeometry?] = [:]

    /// The length of the edge from `from` to `to`, or `nil` where it is no
    /// edge at any height.
    func length(from: PlanPoint, to: PlanPoint, curve: TrackCurve) -> Int64? {
        let edge = Edge(from: from, to: to, curve: curve)
        return once(\.lengths, edge) { edge.geometry?.length }
    }

    /// ``NetworkBuilding/groundCover(of:)`` of the edge from `from` to
    /// `to`; none where it is no edge.
    func groundCover(from: WorldCoordinate, to: WorldCoordinate, curve: TrackCurve) -> [PlanPoint] {
        // Heights decide only whether it is an edge: one GameCore may
        // refuse for them is asked as it is.
        guard from.isWithinLimits, to.isWithinLimits, abs(to.z - from.z) <= TrackRise.greatestEdgeRise else {
            return TrackGeometry(from: from, to: to, curve: curve).map(NetworkBuilding.groundCover(of:)) ?? []
        }
        let edge = Edge(from: from.plan, to: to.plan, curve: curve)
        return once(\.covers, edge) { edge.geometry.map(NetworkBuilding.groundCover(of:)) ?? [] }
    }

    /// The geometry of the company's track `edge`, from `from` to `to`.
    func geometry(of edge: TrackEdge, from: WorldCoordinate, to: WorldCoordinate) -> TrackGeometry? {
        once(\.networkEdges, edge.id) { TrackGeometry(from: from, to: to, curve: edge.curve, profile: edge.profile) }
    }
}
