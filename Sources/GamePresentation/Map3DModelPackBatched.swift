import Foundation

/// Decision 1766: the model pack made a few groups of recipes at a time
/// and written to its mapped files as it goes, for the launch that has no
/// files to map yet (a build's first, or the first after the system
/// cleared the caches).
///
/// Making the pack whole (``Map3DModelPack/init(styles:)``) holds every
/// model's vertices at once, and more than once: the recipes, then the
/// same models with their glass marked, their shade baked and their lamps
/// put out, before any of it is written to the file the app draws from
/// (``Map3DModelVertexFile``) and let go of. On Linux that is some 1.2 GB
/// at its highest for the 11.4 million vertices of this build's pack;
/// a phone with 4 GB of memory is closed by the system at 1.4 GB.
///
/// Here the recipes' groups (``Map3DModelPack/recipeGroups(styles:)``,
/// in its order) are made ``Map3DModelPack/groupsABatch`` at a time. Each
/// batch is finished as the whole pack finishes its models (the same
/// ``Map3DModelPack/init(recipes:baked:)``: marked, baked, split), its
/// models' vertices are packed and written to the file
/// (``Map3DModelVertexFile/Writer``), its doors' meshes to the doors'
/// file, and what the app keeps of it once the vertices are gone (names,
/// bounds, lamps, signs, rigs, glass, glows, closed models) is put under
/// the whole pack's indices. Then the batch's vertices are let go of and
/// the next is made. Only the cars' windows' models wait in memory, for
/// the pack puts them after every recipe's model (some 16 MB of 454).
///
/// What comes out is what ``Map3DModelPack/init(styles:)`` and the app's
/// writing of it give, to the byte: the same models in the same order,
/// the same two files under the same names, the same manifest
/// (`Map3DModelPackBatchedTests` compares them). Nothing a model is made
/// of reads another group's models: the shade is worked out a model at a
/// time (models alike share one working out, which gives each what its
/// own would), and so are the glass, the lamps, the windows and the
/// doors.
extension Map3DModelPack {
    /// What a pack made in batches leaves: all the app draws its models
    /// with, as ``Map3DModelManifest/Restored`` gives them back at a later
    /// launch.
    public struct Batched: Sendable {
        /// The pack without its vertices (``withoutVertices()``).
        public let pack: Map3DModelPack
        /// Every model's vertices, kept in the models' directory.
        public let file: Map3DModelVertexFile
        /// The doors' meshes, when the pack has door rigs.
        public let doors: DoorFile?
        public let glass: Map3DTransparentGlass.Cache
        public let glows: Map3DGlow.Table
        public let closedCCW: Set<Int>
        /// How the making went, for the tests and the decision's numbers.
        public let tally: Tally
    }

    /// How many vertices a batched making held, in vertices (each
    /// ``Map3DVertex`` 40 bytes).
    public struct Tally: Equatable, Sendable {
        /// How many batches the groups were made in.
        public var batches = 0
        /// Every model's vertices together: what the whole pack holds.
        public var vertices = 0
        /// The largest batch's finished models' (its windows' with them).
        public var largestBatch = 0
        /// The windows' models' that waited for the last recipe.
        public var windows = 0
    }

    /// How many groups of recipes a batch is: enough of them for every
    /// core to have one to make, few enough that a batch is a few percent
    /// of the pack (a group is a train set's cars or a kit's models, some
    /// 34,000 vertices on average and 210,000 at most).
    public static let groupsABatch = 8

    /// ``init(styles:)``'s pack made ``groupsABatch`` groups at a time,
    /// its vertices in the kept files under `caches` (the models' in
    /// ``Map3DModelManifest/modelsDirectory``, the doors' in
    /// ``Map3DModelManifest/doorsDirectory``) and nowhere in memory.
    /// `nil` when a file cannot be written (the disk is full, say): then
    /// nothing half written is left, and the caller makes the pack whole
    /// as before. Slow: never on the main thread.
    public static func batched(styles: [Map3DTrainStyle] = Map3DTrainStyle.all, in caches: URL,
                               groupsABatch: Int = Map3DModelPack.groupsABatch) -> Batched? {
        batched(groups: recipeGroups(styles: styles), in: caches, groupsABatch: groupsABatch)
    }

    /// ``batched(styles:in:groupsABatch:)`` of `groups` alone: the pack
    /// ``init(recipes:baked:)`` makes of all their models.
    static func batched(groups: [@Sendable () -> [Model]], in caches: URL, groupsABatch: Int) -> Batched? {
        let step = max(1, groupsABatch)
        let modelsDirectory = caches.appendingPathComponent(Map3DModelManifest.modelsDirectory, isDirectory: true)
        guard let writer = Map3DModelVertexFile.Writer(in: modelsDirectory) else { return nil }
        var doorWriter: Map3DModelVertexFile.Writer?
        var assembly = Assembly()
        for start in stride(from: 0, to: groups.count, by: step) {
            let batch = Array(groups[start ..< min(start + step, groups.count)])
            // The batch's vertices live only inside this call.
            guard assembly.add(batch, to: writer, doors: &doorWriter, in: caches) else { return nil }
        }
        return assembly.finished(writer: writer, doors: doorWriter)
    }

    /// The whole pack's parts, put together a batch at a time.
    private struct Assembly {
        /// The recipes' models, then (in ``finished(writer:doors:)``) the
        /// windows', none with its vertices.
        var models: [Model] = []
        /// The windows' models with their vertices, in the cars' order.
        var windows: [Model] = []
        var lights: [Int: Map3DTrainLights.Car] = [:]
        /// Each lit car's windows' place among ``windows``.
        var windowPlace: [Int: Int] = [:]
        var doorRigs: [Int: Map3DTrainDoors.Rig] = [:]
        var doorSlots: [Int: Int] = [:]
        var christmas: [Int: Map3DChristmasLivery.Wear] = [:]
        var headSigns: [Int: Map3DHeadSign] = [:]
        var glass: [Int: [Map3DVertex]] = [:]
        /// The windows' models' glass, by their place among ``windows``.
        var windowGlass: [Int: [Map3DVertex]] = [:]
        var glows = Glows()
        var windowGlows = Glows()
        var closed: Set<Int> = []
        var closedWindows: Set<Int> = []
        var tally = Tally()

        /// ``Map3DGlow/Table``'s three lists, a model at a time.
        struct Glows {
            var first: [Int] = [], count: [Int] = [], floats: [Float] = []

            mutating func add(_ model: Model) {
                let spots = Map3DGlow.spots(of: model)
                first.append(floats.count / Map3DGlow.floatsASpot)
                count.append(spots.count)
                floats += spots.flatMap(\.floats)
            }
        }

        /// Makes `batch`'s groups, finishes their models, writes their
        /// vertices and keeps the rest; `false` when a write failed.
        mutating func add(_ batch: [@Sendable () -> [Model]], to writer: Map3DModelVertexFile.Writer,
                          doors doorWriter: inout Map3DModelVertexFile.Writer?, in caches: URL) -> Bool {
            let recipes = Map3DParallel.map(batch.count) { batch[$0]() }.flatMap { $0 }
            let count = recipes.count, base = models.count, windowBase = windows.count
            // Finished exactly as the whole pack finishes them: the
            // recipes' models first, their windows' models after them.
            let part = Map3DModelPack(recipes: recipes, baked: true)
            let glassOfPart = Map3DTransparentGlass.Cache(models: part.models).triangles
            let closedOfPart = Map3DClosedMeshAudit.closedCCWModelIndices(in: part.models)
            var held = 0
            for (local, model) in part.models.enumerated() {
                held += model.vertices.count
                if local < count {
                    guard writer.append(model.vertices) else { return false }
                    models.append(model.withoutVertices)
                    glows.add(model)
                    if let triangles = glassOfPart[local] { glass[base + local] = triangles }
                    if closedOfPart.contains(local) { closed.insert(base + local) }
                } else {
                    let place = windowBase + local - count
                    windows.append(model)
                    windowGlows.add(model)
                    if let triangles = glassOfPart[local] { windowGlass[place] = triangles }
                    if closedOfPart.contains(local) { closedWindows.insert(place) }
                    tally.windows += model.vertices.count
                }
            }
            for (local, car) in part.lights {
                lights[base + local] = car
                if let at = car.windows { windowPlace[base + local] = windowBase + at - count }
            }
            for (local, wear) in part.christmas { christmas[base + local] = wear }
            for (local, sign) in part.headSigns { headSigns[base + local] = sign }
            // The doors' meshes in the models' order, as
            // ``mapDoorVertices(in:)`` writes them.
            for local in part.doorRigs.keys.sorted() {
                guard let rig = part.doorRigs[local] else { continue }
                if doorWriter == nil {
                    doorWriter = Map3DModelVertexFile.Writer(in: caches.appendingPathComponent(Map3DModelManifest.doorsDirectory, isDirectory: true))
                }
                guard let doorWriter, doorWriter.append(rig.mesh.vertices) else { return false }
                doorSlots[base + local] = doorWriter.count - 1
                doorRigs[base + local] = rig.withoutVertices
            }
            tally.batches += 1
            tally.vertices += held
            tally.largestBatch = max(tally.largestBatch, held)
            return true
        }

        /// The windows' models written after every recipe's, and the
        /// whole pack's parts as it numbers them.
        mutating func finished(writer: Map3DModelVertexFile.Writer, doors doorWriter: Map3DModelVertexFile.Writer?) -> Batched? {
            let recipes = models.count
            for (place, model) in windows.enumerated() {
                guard writer.append(model.vertices) else { return nil }
                models.append(model.withoutVertices)
                windows[place] = model.withoutVertices
            }
            windows = []
            guard let file = writer.finish() else { return nil }
            var doors: DoorFile?
            if let doorWriter {
                guard let doorFile = doorWriter.finish() else { return nil }
                doors = DoorFile(file: doorFile, slots: doorSlots)
            }
            for (car, place) in windowPlace { lights[car]?.windows = recipes + place }
            for (place, triangles) in windowGlass { glass[recipes + place] = triangles }
            closed.formUnion(closedWindows.map { recipes + $0 })
            // A sign is the last model of its name's, as the whole
            // pack's (``Map3DHeadSign/anchors(in:)``): a batch saw only
            // its own models' names.
            var last: [String: Int] = [:]
            for index in 0 ..< recipes where models[index].name.hasPrefix("set-") { last[models[index].name] = index }
            headSigns = headSigns.filter { last[models[$0.key].name] == $0.key }
            let spots = glows.floats.count / Map3DGlow.floatsASpot
            let table = Map3DGlow.Table(first: glows.first + windowGlows.first.map { $0 + spots },
                                        count: glows.count + windowGlows.count, floats: glows.floats + windowGlows.floats)
            let slim = Slim(models: models, locked: [], headSigns: headSigns, lights: lights, doorRigs: doorRigs, christmas: christmas,
                            paintFamilies: TrainPaintFamily.families(of: models),
                            pedestrianModels: models.indices.filter { Map3DPaintLUT.pedestrianModelNames.contains(models[$0].name) })
            return Batched(pack: Map3DModelPack(slim: slim), file: file, doors: doors, glass: Map3DTransparentGlass.Cache(triangles: glass),
                           glows: table, closedCCW: closed, tally: tally)
        }
    }
}

extension Map3DGlow.Table {
    /// Decision 1766: a table put together from its lists (a pack made in
    /// batches): each model's first spot, how many it has, and the spots.
    init(first: [Int], count: [Int], floats: [Float]) {
        self.first = first
        self.count = count
        self.floats = floats
    }
}
