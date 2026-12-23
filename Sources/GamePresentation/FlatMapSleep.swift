import GameCore

/// Decision 1872: the 2D map asleep under the 3D map.
///
/// The 3D map's full-screen cover leaves the 2D map alive under it. A tick
/// has not told it of the world's changes since FOLLOW-FPS-SWIFTUI
/// (``GameSession/world``), but two things still woke the whole of it: the
/// panels open over the 3D map, told once a second through the same reading
/// (``GameSession/refreshPanelsOverMap3D()``), and a step of several ticks,
/// which a phone that cannot keep up runs most
/// (``GameSession/glidesOnThroughTheStep``). So the 2D map has a reading of
/// its own, ``GameSession/flatMapWorld``, told only while nothing covers it
/// and once as the 3D map closes, and takes no glide while it is asleep.
extension GameSession {
    /// Runs `read`, the 2D map's own reading of the session, so that what it
    /// reads of ``world``, straight or through what the session works out of
    /// it (the selected station, the overlays, the tool's preview), is told
    /// as ``flatMapWorld`` is. For what a view reads while its body runs; a
    /// closure SwiftUI keeps and runs later reads outside it.
    public func readsForFlatMap<Value>(_ read: () throws -> Value) rethrows -> Value {
        let outer = isReadForFlatMap
        isReadForFlatMap = true
        defer { isReadForFlatMap = outer }
        return try read()
    }

    /// ``glideKey`` for the 2D map: `nil` while the 3D map covers it
    /// (`covered`), so nothing of a step is taken or observed, and the key
    /// of the world as it is when the cover goes, which is taken at once.
    public func flatMapGlideKey(covered: Bool) -> GlideKey? {
        covered ? nil : readsForFlatMap { glideKey }
    }

    /// ``realClockKey`` for the 2D map, as ``flatMapGlideKey(covered:)``.
    public func flatMapRealClockKey(covered: Bool) -> RealClockKey? {
        covered ? nil : readsForFlatMap { realClockKey }
    }
}

/// Decision 1872: whether the 2D map's canvases draw. A command, a tap or a
/// drag on the 3D map still reaches the 2D map's own state (its selection,
/// its camera, the lines' map worked out ahead of its return), but nothing
/// is drawn of it until the cover goes, and then every canvas once,
/// whatever its inputs were compared with last.
public struct FlatMapSleep: Equatable, Sendable {
    /// Whether the 3D map covers the 2D map.
    public let isAsleep: Bool
    /// How many times the cover has gone.
    public let wakes: Int

    public init(isAsleep: Bool, wakes: Int) {
        self.isAsleep = isAsleep
        self.wakes = wakes
    }

    /// Whether a canvas drawn at `self` stands for one at `other` whatever
    /// its inputs: yes as it falls asleep and while it is, no across a
    /// waking, and `nil` when its inputs decide. The same either way round,
    /// and right whether SwiftUI compares with the inputs it drew or with
    /// those it compared last.
    public func stands(for other: FlatMapSleep) -> Bool? {
        guard wakes == other.wakes else { return isAsleep && other.isAsleep }
        return isAsleep || other.isAsleep ? true : nil
    }

    /// Keeps count of the 2D map's wakings, read as its body runs; it draws
    /// nothing, so it is not observed.
    @MainActor
    public final class Watch {
        private var isAsleep = false
        private var wakes = 0

        public init() {}

        public func note(covered: Bool) -> FlatMapSleep {
            if isAsleep && !covered { wakes += 1 }
            isAsleep = covered
            return FlatMapSleep(isAsleep: covered, wakes: wakes)
        }
    }
}
