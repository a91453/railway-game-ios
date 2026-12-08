import Foundation
import GameCore

extension GameSession {
    // MARK: - Naming

    func suggestStationNameAtTheMiddle() {
        let middle = RealWorldFrame(world: world).map { PlanPoint(x: Int64($0.middleX), y: Int64($0.middleY)) }
        suggestStationName(at: middle)
    }

    /// How close a real railway station must be for a new station to be
    /// named after it (decision 159; 5 km before it): about a ten-minute
    /// walk, the reach of a station's riders. Farther away, a station 3 km
    /// from Taipei Main Station is not "Taipei", but named after the place
    /// it is in.
    nonisolated public static let realStationNamingDistanceMetres = 800.0

    /// How close a landmark must be for a new station to be named after it
    /// by default (decision 569): across the road from its gate.
    nonisolated public static let landmarkNamingDistanceMetres = 300.0
    /// How close a landmark, park, road or crossing must be to be offered
    /// as a choice under the name (decision 569).
    nonisolated static let landmarkChoiceDistanceMetres = 600.0
    nonisolated static let roadChoiceDistanceMetres = 150.0
    nonisolated static let crossingChoiceDistanceMetres = 400.0
    nonisolated static let busStopChoiceDistanceMetres = 150.0
    /// How many names show under the name: one row, so the panel grows by
    /// no more than a line.
    nonisolated public static let stationNameChoiceLimit = 4

    /// A real bus stop's name as a station's (decision 569), or `nil`:
    /// without what is in brackets (前鎮高中(中山四路) → 前鎮高中, 「(往XX)」),
    /// and none that names a station itself (捷運三多商圈站, 臺北車站,
    /// 高鐵左營站) or is less than two characters.
    nonisolated public static func busStopStationName(_ stop: String) -> String? {
        var name = ""
        var depth = 0
        for character in stop {
            switch character {
            case "(", "（", "[", "［", "【": depth += 1
            case ")", "）", "]", "］", "】": depth = max(0, depth - 1)
            default: if depth == 0 { name.append(character) }
            }
        }
        name = name.trimmingCharacters(in: .whitespaces)
        let station = ["捷運", "車站", "火車站", "高鐵", "輕軌", "轉運站", "總站"]
        guard name.count >= 2, !station.contains(where: name.contains), !name.hasSuffix("站") else { return nil }
        return name
    }
    /// The longest landmark name taken by default (臺北榮民總醫院 is seven);
    /// a longer one is only offered as a choice.
    nonisolated static let landmarkDefaultNameLength = 8

    /// A name for a new station at `location`:
    ///
    /// 1. On a real-world map, the nearest real railway station's name, if
    ///    within `maximumDistanceMetres` and not yet taken.
    /// 2. Then (decision 569) the nearest landmark within
    ///    ``landmarkNamingDistanceMetres``: a university, senior high
    ///    school, hospital, large park, night market or shopping district,
    ///    mall or department store (``StationLandmarks``), or a sight of
    ///    ``AttractionCatalog``.
    /// 3. Then (decision 159, MapBuilder's naming after the place) the
    ///    nearest settlement's, village's or ward's name not yet taken
    ///    (``PlaceNames/nearby(_:)``), then the township's or district's
    ///    it is in (``PlaceNames/township(containing:)``).
    /// 4. Where they are all taken, the nearest of them with the side of
    ///    the station already so named that `location` is on, as Taiwan's
    ///    railways name a second station of a place: 北新竹, "North
    ///    Hsinchu".
    /// 5. "Station N" (or "車站 N") with the lowest N from the next station
    ///    number upward that no existing station uses; the only name on a
    ///    blank map.
    ///
    /// A name a real station elsewhere has is never offered after step 1:
    /// that station may yet be built. A real station is taken when a
    /// station of the world already is it, whatever language or system's
    /// spelling it was named in: 台北, 臺北, 台北車站, "Taipei" and "Taipei
    /// Main Station" near Taipei Main Station are one place
    /// (``RealRailways/stationKey(_:)``), so none of them is offered again
    /// once one is used. A place is taken when a station has its Chinese or
    /// English name, in the same sense.
    nonisolated public static func suggestedStationName(
        for world: GameWorld,
        at location: PlanPoint? = nil,
        in language: DisplayLanguage,
        railways: RealRailways? = nil,
        placeNames: PlaceNames? = nil,
        maximumDistanceMetres: Double = realStationNamingDistanceMetres
    ) -> String {
        if let location, let naming = StationNaming(world: world, railways: railways) {
            let here = naming.coordinate(location)
            if let name = naming.realStation(near: here, in: language, within: maximumDistanceMetres) {
                return name
            }
            if let placeNames {
                if let name = naming.landmarks(near: here, placeNames: placeNames, within: landmarkNamingDistanceMetres)
                    .first(where: { $0.name.chinese.count <= landmarkDefaultNameLength && naming.isFree($0.name, in: language) })?
                    .name.name(in: language) {
                    return name
                }
                if let name = naming.placeStationName(at: location, here, language: language, placeNames: placeNames) {
                    return name
                }
            }
        }
        return suggestedName(language.text("Station", "車站"), from: world.stations.count + 1, taken: Set(world.stations.map(\.name)))
    }

    /// The names offered under a new station's name on a real-world map
    /// (decision 569), each a tap away, at most ``stationNameChoiceLimit``
    /// in this order: the suggested one
    /// (``suggestedStationName(for:at:in:railways:placeNames:maximumDistanceMetres:)``),
    /// the place's, the nearest landmark's, the nearest real bus stop's
    /// (``busStopStationName(_:)``), the crossing's, the nearest park's and
    /// the road's; each not yet taken and not a real station's elsewhere,
    /// each name once. None on other maps.
    nonisolated public static func stationNameChoices(
        for world: GameWorld,
        at location: PlanPoint?,
        in language: DisplayLanguage,
        railways: RealRailways? = nil,
        placeNames: PlaceNames? = nil,
        realBuses: RealBusLibrary? = nil
    ) -> [StationNameChoice] {
        guard let location, let placeNames, let naming = StationNaming(world: world, railways: railways) else { return [] }
        let here = naming.coordinate(location)
        var choices: [StationNameChoice] = []
        func offer(_ name: String?, _ kind: StationNameChoice.Kind) {
            guard let name, !choices.contains(where: { $0.name == name }) else { return }
            choices.append(StationNameChoice(name: name, kind: kind))
        }
        let suggestion = suggestedStationName(for: world, at: location, in: language, railways: railways, placeNames: placeNames)
        if naming.realStation(near: here, in: language, within: realStationNamingDistanceMetres) == suggestion {
            offer(suggestion, .realStation)
        }
        offer(naming.placeStationName(at: location, here, language: language, placeNames: placeNames), .place)
        let landmarks = naming.landmarks(near: here, placeNames: placeNames, within: landmarkChoiceDistanceMetres)
            .filter { naming.isFree($0.name, in: language) && $0.name.isShown(in: language) }
        if let landmark = landmarks.first(where: { $0.kind != .landmark(.park) }) {
            offer(landmark.name.name(in: language), landmark.kind)
        }
        // A bus stop's name has no English: in English the choice is not
        // listed, rather than naming the station in Chinese.
        if let realBuses, language.base != .english {
            let stops = realBuses.stops(around: location, frame: naming.frame, within: busStopChoiceDistanceMetres).stops
            func distance(_ stop: RealBusStops.Stop) -> Int64 {
                let dx = stop.point.x - location.x, dy = stop.point.y - location.y
                return dx * dx + dy * dy
            }
            let reach = Int64(busStopChoiceDistanceMetres * Double(WorldCoordinate.unitsPerMetre))
            let name = stops.filter { distance($0) <= reach * reach }
                .sorted { distance($0) != distance($1) ? distance($0) < distance($1) : $0.name < $1.name }
                .lazy
                .compactMap { busStopStationName($0.name) }
                .first { naming.isFree(PlaceNames.Name(chinese: $0, english: nil), in: language) }
            offer(name, .busStop)
        }
        let streets = placeNames.landmarks
        if let crossing = streets?.crossings(near: here, within: crossingChoiceDistanceMetres)
            .first(where: { naming.isFree($0.thing, in: language) && $0.thing.isShown(in: language) })?.thing {
            offer(crossing.name(in: language), .crossing)
        }
        if let park = landmarks.first(where: { $0.kind == .landmark(.park) }) {
            offer(park.name.name(in: language), park.kind)
        }
        if let road = streets?.road(near: here, within: roadChoiceDistanceMetres)?.thing, naming.isFree(road, in: language), road.isShown(in: language) {
            offer(road.name(in: language), .road)
        }
        // The suggestion first, whatever it is.
        if let index = choices.firstIndex(where: { $0.name == suggestion }), index > 0 {
            choices.insert(choices.remove(at: index), at: 0)
        }
        return Array(choices.prefix(stationNameChoiceLimit))
    }

    /// The names the world's stations take, and what step 1 to 4 of
    /// ``suggestedStationName(for:at:in:railways:placeNames:maximumDistanceMetres:)``
    /// look up.
    struct StationNaming {
        let world: GameWorld
        let frame: RealWorldFrame
        let railways: RealRailways?
        let taken: Set<String>
        /// Every name key of the stations of the world, and of the real
        /// stations they are.
        let takenKeys: Set<String>

        init?(world: GameWorld, railways: RealRailways?) {
            guard let frame = RealWorldFrame(world: world) else { return nil }
            self.world = world
            self.frame = frame
            self.railways = railways
            taken = Set(world.stations.map(\.name))
            var keys = Set(taken.map(RealRailways.stationKey))
            if let railways {
                for station in world.stations {
                    let at = Self.coordinate(station.location, in: frame)
                    for real in railways.stations(named: station.name, near: at) {
                        keys.insert(RealRailways.stationKey(real.chinese))
                        if let english = real.english { keys.insert(RealRailways.stationKey(english)) }
                    }
                }
            }
            takenKeys = keys
        }

        static func coordinate(_ point: PlanPoint, in frame: RealWorldFrame) -> RealRailways.Coordinate {
            let coord = frame.coordinate(worldX: Double(point.x), worldY: Double(point.y))
            return RealRailways.Coordinate(latitude: coord.latitude, longitude: coord.longitude)
        }

        func coordinate(_ point: PlanPoint) -> RealRailways.Coordinate { Self.coordinate(point, in: frame) }

        func isFree(_ name: String, keys: [String]) -> Bool {
            !taken.contains(name) && keys.allSatisfy { !takenKeys.contains(RealRailways.stationKey($0)) }
        }

        /// Whether `name` is not taken and is no real station's name: that
        /// station may yet be built. Only the Chinese names tell: 中山 and
        /// 忠山 are both "Zhongshan".
        func isFree(_ name: PlaceNames.Name, in language: DisplayLanguage) -> Bool {
            let shown = name.name(in: language)
            return isFree(shown, keys: [name.chinese, name.english, shown].compactMap { $0 })
                && railways?.stations(named: name.chinese, near: nil).isEmpty != false
        }

        /// Step 1: the nearest real station within `metres` not yet taken.
        func realStation(near here: RealRailways.Coordinate, in language: DisplayLanguage, within metres: Double) -> String? {
            guard let railways else { return nil }
            for candidate in railways.nearbyStations(to: here, maximumDistanceMetres: metres) {
                let name = candidate.station.name(in: language)
                let keys = [candidate.station.chinese, candidate.station.english, name].compactMap { $0 }.map(RealRailways.stationKey)
                if !taken.contains(name), keys.allSatisfy({ !takenKeys.contains($0) }) {
                    return name
                }
            }
            return nil
        }

        /// The landmarks (``StationLandmarks``) and sights
        /// (``AttractionCatalog``) within `metres`, nearest first.
        func landmarks(
            near here: RealRailways.Coordinate, placeNames: PlaceNames, within metres: Double
        ) -> [(name: PlaceNames.Name, kind: StationNameChoice.Kind, metres: Double)] {
            var found = (placeNames.landmarks?.landmarks(near: here, within: metres) ?? []).map {
                (name: $0.thing.name, kind: StationNameChoice.Kind.landmark($0.thing.kind), metres: $0.metres)
            }
            for spot in AttractionCatalog.allSpots {
                let distance = RealStationTransfers.distanceMetres(here, RealRailways.Coordinate(latitude: spot.latitude, longitude: spot.longitude))
                if distance <= metres {
                    found.append((PlaceNames.Name(chinese: spot.name, english: spot.englishName), .attraction, distance))
                }
            }
            return found.sorted { $0.metres < $1.metres }
        }

        /// Steps 3 and 4.
        func placeStationName(
            at location: PlanPoint, _ here: RealRailways.Coordinate, language: DisplayLanguage, placeNames: PlaceNames
        ) -> String? {
            var places = placeNames.nearby(here)
            if let township = placeNames.township(containing: here) {
                places.append(township)
            }
            // A real station's name is that station's, wherever it is. Only
            // the Chinese names tell: 中山 and 忠山 are both "Zhongshan".
            places.removeAll { place in
                railways?.stations(named: place.chinese, near: nil).isEmpty == false
                    || (place.japanese.map { railways?.stations(named: $0, near: nil).isEmpty == false } ?? false)
            }
            for place in places {
                let name = place.name(in: language)
                if isFree(name, keys: [place.chinese, place.english, place.japanese, name].compactMap { $0 }) {
                    return name
                }
            }
            func distance(to point: PlanPoint) -> Double {
                let dx = Double(point.x - location.x), dy = Double(point.y - location.y)
                return dx * dx + dy * dy
            }
            for place in places {
                let keys = Set([place.chinese, place.english, place.japanese].compactMap { $0 }.map(RealRailways.stationKey))
                let namesake = world.stations
                    .filter { keys.contains(RealRailways.stationKey($0.name)) }
                    .min { distance(to: $0.location) < distance(to: $1.location) }
                guard let namesake else { continue }
                let dx = location.x - namesake.location.x, dy = location.y - namesake.location.y
                guard dx != 0 || dy != 0 else { continue }
                // The world's y runs south.
                let side: (english: String, chinese: String) = abs(dx) > abs(dy)
                    ? (dx > 0 ? ("East", "東") : ("West", "西"))
                    : (dy > 0 ? ("South", "南") : ("North", "北"))
                let chinese = side.chinese + place.chinese
                let english = place.english.map { "\(side.english) \($0)" }
                let name = language.text(english ?? chinese, chinese)
                if isFree(name, keys: [chinese, english, name].compactMap { $0 }),
                   railways?.stations(named: chinese, near: nil).isEmpty != false {
                    return name
                }
            }
            return nil
        }
    }

    /// Suggests a new ``stationName`` for a station at `location` (see
    /// ``suggestedStationName(for:at:in:railways:placeNames:maximumDistanceMetres:)``),
    /// replacing the current one only while it is still the last suggestion,
    /// and the choices under it (``stationNameChoices``).
    func suggestStationName(at location: PlanPoint?) {
        let suggestion = Self.suggestedStationName(for: world, at: location, in: language, railways: railways, placeNames: placeNames)
        if stationName == automaticStationName {
            stationName = suggestion
        }
        automaticStationName = suggestion
        stationNameChoices = Self.stationNameChoices(
            for: world, at: location, in: language, railways: railways, placeNames: placeNames, realBuses: realBuses
        )
    }

    /// "Line N" (or "路線 N") with the lowest N from the next line number
    /// upward that no existing line uses.
    static func suggestedLineName(for world: GameWorld, in language: DisplayLanguage) -> String {
        suggestedName(language.text("Line", "路線"), from: world.lines.count + 1, taken: Set(world.lines.map(\.name)))
    }

    /// "Train N" (or "列車 N") with the lowest N from the next train number
    /// upward that no existing train uses.
    static func suggestedTrainName(for world: GameWorld, in language: DisplayLanguage) -> String {
        suggestedName(language.text("Train", "列車"), from: world.trains.count + 1, taken: Set(world.trains.map(\.name)))
    }

    /// "`prefix` N" with the lowest N from `first` upward that is not in
    /// `taken`.
    nonisolated private static func suggestedName(_ prefix: String, from first: Int, taken: Set<String>) -> String {
        var number = first
        while taken.contains("\(prefix) \(number)") {
            number += 1
        }
        return "\(prefix) \(number)"
    }
}
