import Foundation
import GameCore

extension Map3DPalette {
    /// Decision 2581: an old coach's weak incandescent lamp, what the Blue
    /// Train's windows turn to in a tunnel by day (``Map3DBlueTrainTunnel``):
    /// more orange than the trains' own saloon light.
    public static let incandescent = Map3DColor.rgb(0xFFC873)
}

/// Decision 2581 (H6): the Blue Train sightseeing train (藍皮解憂號) runs
/// through the South Link line's tunnels by day with its coaches' lamps
/// turned down, so that the passengers feel the dark go by. Its coaches'
/// windows then give a quarter of the light any other train's do there, and
/// amber; after dark its lamps stay on as every train's.
///
/// The locomotives, the headlamps and the tail lamps are not the coaches'
/// lamps and stay as they are.
public enum Map3DBlueTrainTunnel {
    /// The set (``Map3DTrainSet/key``) the Blue Train is drawn as.
    public static let setKey = "BLUE"
    /// How much of a train's light in a tunnel is left by day.
    public static let dimmedShare: Float = 0.25

    private static let coachPrefixes = ["set-\(setKey)-", "set-\(setKey)Far-"]

    /// Whether model `name` is one of the Blue Train's coaches, near or far:
    /// every car of the set but the pair of locomotives at its head.
    static func isCoach(_ name: String) -> Bool {
        coachPrefixes.contains { name.hasPrefix($0) } && !name.hasSuffix("-head")
    }

    /// How a coach's windows are lit: how strongly (0...1), and how far from
    /// the trains' own light (0) to the amber one (1).
    struct Light: Equatable, Sendable {
        var share: Float
        var amber: Float
    }

    /// A coach's windows with the city's lights on by `ambientLights` (0 by
    /// day, 1 at night) and the coach `tunnelImmersion` in a tunnel. The
    /// immersion ramps over the 6 m each side of a portal
    /// (``Map3DTrainTunnelLighting/portalRampHalfSpan``), so this does too;
    /// through dusk it goes evenly from the one light to the other.
    static func light(ambientLights: Float, tunnelImmersion: Float) -> Light {
        let ambient = min(max(ambientLights.isFinite ? ambientLights : 0, 0), 1)
        let tunnel = min(max(tunnelImmersion.isFinite ? tunnelImmersion : 0, 0), 1)
        let day = 1 - ambient
        let lamps = tunnel * Map3DTrainTunnelLighting.tunnelLightingFloor * (1 - (1 - dimmedShare) * day)
        return Light(share: max(ambient, lamps), amber: tunnel * day)
    }

    /// The colour, 0...1 a channel, `amber` of the way from the trains' own
    /// light to the amber one.
    static func tone(amber: Float) -> (r: Float, g: Float, b: Float) {
        func channel(_ shift: UInt32) -> Float {
            let own = Float((Map3DTrainLights.saloon >> shift) & 0xFF) / 255
            let old = Float((Map3DPalette.incandescent >> shift) & 0xFF) / 255
            return own + (old - own) * min(max(amber, 0), 1)
        }
        return (channel(0), channel(8), channel(16))
    }

    // MARK: - What the player following it is told

    /// What the follow bar says as the lamps go down.
    public static func notice(in language: DisplayLanguage) -> String {
        language.text("Tunnel lights dimmed", "隧道熄燈中")
    }

    /// Whether `train` of `world`, drawn as the set `drawnAs`, runs in a
    /// tunnel with its coaches' lamps down: it is the Blue Train, its front
    /// is in a tunnel, and the city's lights are more off than on.
    static func isDimmed(_ train: Train, drawnAs set: String, in world: GameWorld) -> Bool {
        set == setKey && isInTunnel(train, in: world)
            && Map3DLighting(at: world.clock.now, place: Map3DSunPlace(world: world)).lights < 0.5
    }

    /// Whether the front of `train` is on a tunnel's track.
    static func isInTunnel(_ train: Train, in world: GameWorld) -> Bool {
        guard case .onEdge(let traversal, let offset)? = train.position, let edge = world.network.edge(traversal.edge) else { return false }
        let along = traversal.direction == .forward ? offset : edge.length - offset
        let spans = edge.sectionSpans
        return (spans.first { $0.start <= along && along < $0.end } ?? spans.last)?.kind == .tunnel
    }

    /// When the follow bar says it: once for each tunnel, also when the
    /// train is followed with the tunnel already round it.
    public struct Watch: Equatable, Sendable {
        private var train: TrainID?
        private var dimmed = false

        public init() {}

        /// Takes how the followed `train` runs now; `true` the moment there
        /// is something to say.
        public mutating func update(train: TrainID, isDimmed: Bool) -> Bool {
            let known = self.train == train && dimmed
            self.train = train
            dimmed = isDimmed
            return isDimmed && !known
        }
    }
}

extension GameSession {
    /// Decision 2581: whether `train` is the Blue Train in a tunnel by day,
    /// its coaches' lamps down, as the 3D map draws it: in the appearance
    /// its line wears before its own, a freight line's train never.
    public func isBlueTrainDimmed(_ train: Train) -> Bool {
        let world = map3DWorld
        // The tunnel first: most trains are in none, and cost nothing more.
        guard Map3DBlueTrainTunnel.isInTunnel(train, in: world),
              !world.lines.contains(where: { $0.isFreight && $0.assignedTrains.contains(train.id) }) else { return false }
        let set = trainAppearanceSetKeys[train.id] ?? map3DTrainHeights().type(of: train.id)
        return Map3DBlueTrainTunnel.isDimmed(train, drawnAs: set, in: world)
    }
}
