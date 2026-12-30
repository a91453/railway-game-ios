import Foundation
import GameCore
import Observation

// Decision 2452: a line is one colour everywhere, and keeps it. Every
// screen, the 3D map's trains and buses included, asks here for the colour
// a line is drawn in: the player's, or the app's own from the line's ID
// (``LineBadge/automaticColor(of:)``), through the palette. In the
// colour-blind-safe palette the colours of the lines already there stay as
// they are while others are opened, removed or recoloured
// (``SafeLineColours``).

extension LineBadge {
    /// The colour `line` has before the palette: the player's, or the
    /// app's own.
    public static func ownColor(of line: ServiceLine) -> Int {
        ownColor(of: line.id, custom: line.color)
    }

    /// The colour of line `id` before the palette: `custom`, the player's,
    /// or the app's own.
    public static func ownColor(of id: LineID, custom: LineColor?) -> Int {
        custom?.rgb ?? automaticColor(of: id)
    }

    /// The colour the next line opened in `world` has when the player picks
    /// none, for the new line's card to show and the line to open in: the
    /// app's own of the ID it will have (``automaticColor(of:)``); where a
    /// line of the world is that colour already (the seventh line, or one
    /// opened after others were removed), the first of the app's own and
    /// then of ``LineColor/presets`` that is no line's; where every one is
    /// taken, the ID's own.
    public static func nextAutomaticColor(in world: GameWorld) -> Int {
        let own = automaticColor(of: world.nextLineIDPreview)
        let taken = Set(world.lines.map(ownColor(of:)))
        guard taken.contains(own) else { return own }
        return (automaticColors + spareColors).first { !taken.contains($0) } ?? own
    }

    /// The colour to write on the next line opened in `world`, picked by
    /// the player or not: `nil` while its ID's own colour is no other
    /// line's, so that the line is as it always was.
    static func colorToOpenIn(_ chosen: LineColor?, in world: GameWorld) -> LineColor? {
        if let chosen { return chosen }
        let next = nextAutomaticColor(in: world)
        return next == automaticColor(of: world.nextLineIDPreview) ? nil : LineColor(rgb: next)
    }

    /// ``LineColor/presets`` with those farthest from the app's own six
    /// first: pink, brown, yellow, teal, light green, indigo, grey; not
    /// white, which a light map hides, and none of another's family.
    static let spareColors = [0xEC407A, 0xA1887F, 0xFFCC02, 0x26A69A, 0xAED581, 0x5C6BC0, 0x78909C]

    /// The colours a line's menu offers: ``LineColor/presets``, then those
    /// of the new line's card (``LineConfirmation/colors``), and before
    /// them all `current` when it is none of these (a real line's, or one
    /// the app picked), so that the menu always shows which one it has.
    public static func menuColors(current: LineColor?) -> [LineColor] {
        let offered = LineColor.presets + LineConfirmation.colors.filter { !LineColor.presets.contains($0) }
        guard let current, !offered.contains(current) else { return offered }
        return [current] + offered
    }
}

extension LinePalette {
    /// The colour each of `lines` (all of a world's) is drawn in where it
    /// is not its own: every line's safe one in ``colourBlindSafe``, which
    /// it keeps while others come and go (``SafeLineColours``), and none in
    /// ``standard``.
    public func mapColours(for lines: [ServiceLine]) -> [LineID: Int] {
        self == .colourBlindSafe ? SafeLineColours.shared.colours(of: lines) : [:]
    }

    /// ``mapColours(for:)`` of each line's own colour, keyed by line.
    public func mapColours(byLine own: [LineID: Int]) -> [LineID: Int] {
        self == .colourBlindSafe ? SafeLineColours.shared.colours(byLine: own) : [:]
    }

    /// The colour line `id` is drawn in: among `lines` (its world's) where
    /// they are given, else as it was last drawn among them.
    public func drawnColor(of id: LineID, custom: LineColor?, among lines: [ServiceLine]? = nil) -> Int {
        let own = LineBadge.ownColor(of: id, custom: custom)
        guard self == .colourBlindSafe else { return own }
        if let lines, let safe = SafeLineColours.shared.colours(of: lines)[id] { return safe }
        return SafeLineColours.shared.colour(of: id, own: own)
    }
}

/// The colour-blind-safe colours of the networks drawn lately, so that a
/// line keeps its colour: a network that is one of them with lines more or
/// fewer, or one line in another colour, gives every line that is as it was
/// the colour it had, and only the others are given one. The first network
/// asked for (a game just opened) is ``LinePalette/distinctSafeColors(byLine:)``.
public final class SafeLineColours: @unchecked Sendable {
    /// The app's.
    public static let shared = SafeLineColours()

    private struct Network {
        let own: [LineID: Int]
        let safe: [LineID: Int]
    }

    /// How many networks are kept: the map's, the 3D map's a moment behind
    /// it, and those an Undo goes back to.
    static let most = 16

    private let lock = NSLock()
    /// The one asked for last first.
    private var networks: [Network] = []

    public init() {}

    /// The safe colour of each of `lines`, all of a world's.
    public func colours(of lines: [ServiceLine]) -> [LineID: Int] {
        var own: [LineID: Int] = [:]
        for line in lines where own[line.id] == nil { own[line.id] = LineBadge.ownColor(of: line) }
        return colours(byLine: own)
    }

    /// The safe colour of each line, from the lines' own colours.
    public func colours(byLine own: [LineID: Int]) -> [LineID: Int] {
        guard !own.isEmpty else { return [:] }
        lock.lock()
        defer { lock.unlock() }
        if let index = networks.firstIndex(where: { $0.own == own }) {
            if index > 0 { networks.insert(networks.remove(at: index), at: 0) }
            return networks[0].safe
        }
        let kept = networks.first { Self.isOneChange(from: $0.own, to: own) }
        let ordered = own.sorted { $0.key < $1.key }
        let colours = LinePalette.allocateSafeColors(ordered.map(\.value), keeping: ordered.map { line in
            kept?.own[line.key] == line.value ? kept?.safe[line.key] : nil
        })
        let safe = Dictionary(uniqueKeysWithValues: zip(ordered.map(\.key), colours))
        networks.insert(Network(own: own, safe: safe), at: 0)
        if networks.count > Self.most { networks.removeLast() }
        return safe
    }

    /// The safe colour line `id` of own colour `own` had when it was last
    /// drawn among its network's, for a screen that has the line alone; else
    /// the one nearest its own (``LinePalette/safeColor(for:)``).
    public func colour(of id: LineID, own: Int) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return networks.first { $0.own[id] == own }?.safe[id] ?? LinePalette.safeColor(for: own)
    }

    /// Whether `new` is `old` with lines opened, lines removed, or one line
    /// in another colour, and not another game's lines.
    private static func isOneChange(from old: [LineID: Int], to new: [LineID: Int]) -> Bool {
        let (few, many) = old.count <= new.count ? (old, new) : (new, old)
        var recoloured = 0
        for (id, rgb) in few {
            guard let other = many[id] else { return false }
            if other != rgb { recoloured += 1 }
        }
        return recoloured == 0 || (recoloured == 1 && few.count == many.count)
    }
}

/// Whether the system's Differentiate Without Colour is on, told by the
/// app's root view. Reading it while a view draws makes the view draw again
/// when it changes, so that every line's colour follows it, not the maps'
/// alone.
public final class LineColourVision: Observable, @unchecked Sendable {
    public static let shared = LineColourVision()

    private let registrar = ObservationRegistrar()
    private let lock = NSLock()
    private var isOn = false

    public init() {}

    public var differentiatesWithoutColor: Bool {
        get {
            registrar.access(self, keyPath: \.differentiatesWithoutColor)
            lock.lock()
            defer { lock.unlock() }
            return isOn
        }
        set {
            lock.lock()
            let changes = isOn != newValue
            lock.unlock()
            guard changes else { return }
            registrar.withMutation(of: self, keyPath: \.differentiatesWithoutColor) {
                lock.lock()
                isOn = newValue
                lock.unlock()
            }
        }
    }
}
