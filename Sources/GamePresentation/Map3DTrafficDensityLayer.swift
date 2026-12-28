// Decision 2330: the scene's streets with the traffic the player chose.
// A signalled road's trips are worked out for as many vehicles as it has
// (``Map3DStreetLife/at(density:)``), for a whole city at once, so that is
// done off the main actor: the frame asks here and never waits.

extension Map3DStreetLife {
    /// The streets kept with the density asked for, made again when the
    /// density or the scene changes, not every frame.
    @MainActor
    public final class DensityLayer {
        /// The scene's streets, and them with the density.
        private var made: (source: Map3DStreetLife, streets: Map3DStreetLife)?
        private(set) var working: Task<Void, Never>?
        /// How many times the trips were asked for, for a test.
        private(set) var started = 0

        public init() {}

        /// `source` with its traffic `density`: `source` itself at its own
        /// density (``Map3DTrafficDensity/normal``). Otherwise at once the
        /// roads without signals, and the ones with signals once their
        /// trips are worked out; until then those keep the trips they had.
        public func streets(_ source: Map3DStreetLife, density: Map3DTrafficDensity) -> Map3DStreetLife {
            guard density != source.density else {
                if made != nil { forget() }
                return source
            }
            if let made, made.streets.density == density, made.source.isTheSame(as: source) { return made.streets }
            var streets = source
            streets.density = density
            // The same city built again after an edit: the trips it had at
            // this density, so its traffic does not jump.
            if let before = made?.streets, before.density == density, before.lanes.count == source.lanes.count {
                for index in streets.lanes.indices where !streets.lanes[index].stops.isEmpty && before.lanes[index].seed == source.lanes[index].seed {
                    streets.lanes[index].schedules = before.lanes[index].schedules
                }
            }
            forget()
            made = (source, streets)
            // With no traffic no trip is drawn.
            guard density != .none, source.lanes.contains(where: { !$0.stops.isEmpty }) else { return streets }
            started += 1
            let serial = started
            working = Task.detached(priority: .userInitiated) { [weak self] in
                let streets = source.at(density: density)
                guard !Task.isCancelled else { return }
                await self?.finish(streets, serial: serial)
            }
            return streets
        }

        private func forget() {
            working?.cancel()
            working = nil
            made = nil
        }

        /// Keeps `streets` unless a later ask replaced them.
        private func finish(_ streets: Map3DStreetLife, serial: Int) {
            guard working != nil, started == serial, let source = made?.source else { return }
            made = (source, streets)
            working = nil
        }
    }

    /// Whether these are `other`'s very lanes and spots, not looked at one
    /// by one: a scene's never change, one built again has its own.
    private func isTheSame(as other: Map3DStreetLife) -> Bool {
        region == other.region
            && lanes.withUnsafeBufferPointer { a in other.lanes.withUnsafeBufferPointer { a.baseAddress == $0.baseAddress && a.count == $0.count } }
            && spots.withUnsafeBufferPointer { a in other.spots.withUnsafeBufferPointer { a.baseAddress == $0.baseAddress && a.count == $0.count } }
    }
}
