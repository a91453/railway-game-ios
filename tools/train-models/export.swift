import Foundation
import GameCore
@testable import GamePresentation

// The shared train-model tool's exporter (tools/train-models/README.md).
// Writes the pack's train models as M3DM files, a manifest (triangles, box,
// FNV-1a hash of every vertex field, the near/far pairs of every train
// set) and the game's light at the two hours the renderer uses.
//
//   export OUT [--tag NAME] [--ids a,b,c] [--all] [--lock FILE] [--night-lights] [--paint ID]
//
// Without `--ids` the models are the pack's trains (`set-*` and `style-*`).
// `--lock FILE` writes the hash of EVERY model in the pack to FILE (the
// baseline `check.mjs` compares against) and nothing else; decision 782: a
// registered train's (Map3DTrainRegistry) to `locks/<id>.json` beside it.
// `--night-lights` (decision 449) writes each running car as the game draws
// it at night: its windows' model lit in the saloon's colour, and a head
// car's (`-head`, `-cab`, `-single`) headlamps lit at its front, a tail
// car's (`-tail`) tail lamps at its back. The manifest's triangles and hash
// stay the pack model's.
// `--paint ID` (decision 983) writes each car whose model of train has a
// paint of that name (`TrainPaintFamily`) wearing it, as the game draws it
// on a line the player chose it for; the manifest's hash stays the pack
// model's here too.
let arguments = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let at = arguments.firstIndex(of: name), at + 1 < arguments.count else { return nil }
    return arguments[at + 1]
}
guard let outputPath = arguments.first, !outputPath.hasPrefix("--") else { fatalError("usage: export OUT [--tag NAME] [--ids a,b] [--lock FILE]") }
let tag = option("--tag") ?? "after"
let nightLights = arguments.contains("--night-lights")
let pack = Map3DModelPack.standard
/// K1-1: the static studies the game does not draw, in their own pack; the
/// lock and `--ids` read them with the standard pack's models.
let studies = Map3DModelPack.studies
/// The model called `name` and, when it is the standard pack's, its index
/// there (its lights are the standard pack's).
func find(_ name: String) -> (model: Map3DModelPack.Model, index: Int?)? {
    if let at = pack.index(of: name) { return (pack.models[at], at) }
    return studies.index(of: name).map { (studies.models[$0], nil) }
}

/// Every vertex field, FNV-1a: the function the pinning tests use
/// (Map3DEMU800IntegrationTests `hash`), so a hash here is one a test can pin.
func hash(_ model: Map3DModelPack.Model) -> String {
    var h: UInt64 = 0xcbf29ce484222325
    for v in model.vertices {
        for word in [v.x.bitPattern, v.y.bitPattern, v.z.bitPattern, v.nx.bitPattern, v.ny.bitPattern, v.nz.bitPattern,
                     v.color, v.u.bitPattern, v.v.bitPattern, v.layer.bitPattern] {
            for shift in stride(from: 0, to: 32, by: 8) { h = (h ^ UInt64((word >> UInt32(shift)) & 0xFF)) &* 0x100000001b3 }
        }
    }
    return String(h, radix: 16)
}

func json(_ object: Any) throws -> Data {
    try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
}

/// Decision 782: the digest the lock files' `lamps` are
/// (Map3DModelPackLockTests `digest`).
func digest(_ words: [String]) -> String {
    var h: UInt64 = 0xcbf29ce484222325
    for byte in words.joined(separator: "\n").utf8 { h = (h ^ UInt64(byte)) &* 0x100000001b3 }
    return String(h, radix: 16)
}

if let lock = option("--lock") {
    // Decision 782: a registered train's models go in its own file,
    // `locks/<id>.json` beside FILE, with its cars' lamps and windows
    // (Map3DModelPackLockTests `lamps`); FILE keeps every other model.
    var entries: [String: Any] = [:]
    var own: [String: [String: Any]] = [:]
    var ownBuses: [String: [String: Any]] = [:]
    for model in pack.models + studies.models {
        let entry: [String: Any] = ["triangles": model.triangleCount, "hash": hash(model)]
        if let train = Map3DTrainRegistry.registration(ofModel: model.name) {
            own[train.id, default: [:]][model.name] = entry
        } else if let bus = Map3DBusRegistry.registration(ofModel: model.name) {
            ownBuses[bus.id, default: [:]][model.name] = entry
        } else {
            entries[model.name] = entry
        }
    }
    try json(["comment": "FNV-1a of every vertex field of every model in Map3DModelPack.standard and Map3DModelPack.studies (tools/train-models/export.swift). A changed value is a deliberate model change the PR must justify.", "models": entries]).write(to: URL(fileURLWithPath: lock))
    print("locked \(entries.count) models in \(lock)")
    let locks = URL(fileURLWithPath: lock).deletingLastPathComponent().appendingPathComponent("locks", isDirectory: true)
    try FileManager.default.createDirectory(at: locks, withIntermediateDirectories: true)
    for train in Map3DTrainRegistry.trains {
        let lamps = pack.lights.keys.sorted().compactMap { index -> String? in
            guard train.owns(pack.models[index].name), let car = pack.lights[index] else { return nil }
            let vertices = car.front.head + car.front.tail + car.back.head + car.back.tail
            let model = Map3DModelPack.Model(name: "", vertices: vertices, minimum: .zero, maximum: .zero)
            return "\(pack.models[index].name) \(car.windows.map { pack.models[$0].name } ?? "-") \(hash(model))"
        }
        let file = locks.appendingPathComponent("\(train.id).json")
        try json(["comment": "Decision 782: the models of the registered train \(train.id): FNV-1a of every vertex field (tools/train-models/export.swift --lock), and its cars' lamps and windows (Map3DModelPackLockTests). A changed value is a deliberate model change the PR must justify.",
                  "lampCount": lamps.count, "lamps": digest(lamps), "models": own[train.id] ?? [:]]).write(to: file)
        print("locked \(own[train.id]?.count ?? 0) models of \(train.id) in \(file.path)")
    }
    let busLocks = URL(fileURLWithPath: lock).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("bus-models/locks", isDirectory: true)
    try FileManager.default.createDirectory(at: busLocks, withIntermediateDirectories: true)
    for bus in Map3DBusRegistry.buses {
        let file = busLocks.appendingPathComponent("\(bus.id).json")
        try json(["comment": "Registered bus \(bus.id): FNV-1a of every vertex field (tools/train-models/export.swift --lock, Map3DBusRegistryTests). A changed value is a deliberate model change the PR must justify.",
                  "models": ownBuses[bus.id] ?? [:]]).write(to: file)
        print("locked \(ownBuses[bus.id]?.count ?? 0) models of \(bus.id) in \(file.path)")
    }
    exit(0)
}

let output = URL(fileURLWithPath: outputPath, isDirectory: true)
let modelsDir = output.appendingPathComponent("models", isDirectory: true)
try FileManager.default.createDirectory(at: modelsDir, withIntermediateDirectories: true)

func nativeFile(_ model: Map3DModelPack.Model) throws -> Data {
    var data = Data("M3DM".utf8)
    // Decision 2268: the corners' normals when some are smoothed (x, y, z of
    // each corner, Int16 little-endian over 32767, base64), for renderer.js;
    // other readers work a flat one out of the corners as before.
    var extras = ["assetId": model.name]
    let isSmooth = stride(from: 0, to: model.vertices.count, by: 3).contains { start in
        let t = model.vertices[start..<start + 3].map { [$0.nx, $0.ny, $0.nz] }
        return t[0] != t[1] || t[0] != t[2]
    }
    if isSmooth {
        var normals = Data(capacity: model.vertices.count * 6)
        for v in model.vertices {
            for n in [v.nx, v.ny, v.nz] {
                let word = UInt16(bitPattern: Int16((max(-1, min(1, n)) * 32767).rounded()))
                normals.append(UInt8(word & 255)); normals.append(UInt8(word >> 8))
            }
        }
        extras["normals"] = normals.base64EncodedString()
    }
    let meta = try JSONSerialization.data(withJSONObject: ["extras": extras])
    func u16(_ n: UInt16) { data.append(UInt8(n & 255)); data.append(UInt8(n >> 8)) }
    func u32(_ n: UInt32) { for s: UInt32 in [0, 8, 16, 24] { data.append(UInt8((n >> s) & 255)) } }
    u16(1); u16(0); u32(UInt32(model.vertices.count / 3)); u32(UInt32(meta.count)); data.append(meta)
    data.append(contentsOf: repeatElement(UInt8(0), count: (4 - meta.count % 4) % 4))
    for start in stride(from: 0, to: model.vertices.count, by: 3) {
        let t = model.vertices[start..<start + 3]
        // Bit 0 lit at night; decision 450: bit 1 glass, bit 2 stainless
        // (Map3DTrainMaterial), for renderer.js's `--features 1`.
        let layer = t.first!.layer
        let glass: UInt32 = layer == Map3DVertex.trainGlass || layer == Map3DVertex.trainGlassLit ? 2 : 0
        let steel: UInt32 = layer == Map3DVertex.trainSteel ? 4 : 0
        u32((t.contains { $0.glows } ? 1 : 0) | glass | steel)
        for v in t { u32(v.x.bitPattern); u32(v.y.bitPattern); u32(v.z.bitPattern); u32(v.color) }
    }
    // Decision 1086 retired the .m3dmodel reader this file used to read
    // its output back with; the hash and the pack tests check the models.
    return data
}

/// Decision 449: `model` (the pack's `index`) with its lights as a train's
/// first or last car shows them at night.
func lit(_ model: Map3DModelPack.Model, index: Int) -> Map3DModelPack.Model {
    guard let car = pack.lights[index] else { return model }
    var vertices = model.vertices
    if let windows = car.windows {
        vertices += pack.models[windows].vertices.map { pane in
            var pane = pane
            pane.color = Map3DTrainLights.saloon
            return pane
        }
    }
    let role = model.name.split(separator: "-").last.map(String.init) ?? ""
    if role == "tail" { vertices += car.back.tail } else if ["head", "cab", "single"].contains(role) { vertices += car.front.head }
    return Map3DModelPack.Model(name: model.name, vertices: vertices, minimum: model.minimum, maximum: model.maximum)
}

/// Decision 983: `model` (the pack's `index`) in the paint `--paint` names,
/// when its model of train has one of that name.
let paintID = option("--paint")
func worn(_ model: Map3DModelPack.Model, index: Int?) -> Map3DModelPack.Model {
    guard let paintID, let index, let paint = pack.paintFamily(of: index)?.paint(paintID) else { return model }
    return Map3DModelPack.Model(name: model.name, vertices: paint.painted(model.vertices), minimum: model.minimum, maximum: model.maximum)
}

// Which models, and which are far versions of which near ones.
var wanted: [String]
if let ids = option("--ids") {
    wanted = ids.split(separator: ",").map(String.init)
    for id in wanted where find(id) == nil { fatalError("no model \(id) in Map3DModelPack.standard or .studies") }
} else {
    wanted = pack.models.map(\.name).filter { $0.hasPrefix("set-") || $0.hasPrefix("style-") }
}
var farOf: [String: String] = [:]
var sets: [[String: Any]] = []
for key in Map3DTrainSet.byKey.keys.sorted() {
    let set = Map3DTrainSet.byKey[key]!
    let prefix = "set-\(key)-"
    let units = pack.models.map(\.name).filter { $0.hasPrefix(prefix) && !$0.dropFirst(prefix.count).contains("-") }
    var record: [String: Any] = ["key": key, "units": units.map { String($0.dropFirst(prefix.count)) }]
    if let far = set.far {
        record["far"] = far
        for unit in units {
            let farName = "set-\(far)-" + unit.dropFirst(prefix.count)
            if pack.index(of: farName) != nil { farOf[unit] = farName }
        }
    }
    sets.append(record)
}
let wantedSet = Set(wanted)
for (near, far) in farOf where wantedSet.contains(near) && !wantedSet.contains(far) { wanted.append(far) }

func box(_ m: Map3DModelPack.Model) -> [String: Any] {
    ["minimum": [m.minimum.x, m.minimum.y, m.minimum.z], "maximum": [m.maximum.x, m.maximum.y, m.maximum.z]]
}
var records: [[String: Any]] = []
let farNames = Set(farOf.values)
for id in wanted {
    let (model, index) = find(id)!
    let drawn = worn(model, index: index)
    try nativeFile(nightLights && index != nil ? lit(drawn, index: index!) : drawn).write(to: modelsDir.appendingPathComponent(id + ".m3dmodel"))
    var record: [String: Any] = ["id": id, "native": "models/\(id).m3dmodel", "triangles": model.triangleCount, "hash": hash(model),
                                 "role": farNames.contains(id) ? "far" : "near", "category":"section", "glowTriangles": stride(from: 0, to: model.vertices.count, by: 3).filter { model.vertices[$0..<$0 + 3].contains { $0.glows } }.count,
                                 "glassTriangles": stride(from: 0, to: model.vertices.count, by: 3).filter { [Map3DVertex.trainGlass, Map3DVertex.trainGlassLit].contains(model.vertices[$0].layer) }.count,
                                 "steelTriangles": stride(from: 0, to: model.vertices.count, by: 3).filter { model.vertices[$0].layer == Map3DVertex.trainSteel }.count]
    record.merge(box(model)) { a, _ in a }
    if let far = farOf[id] { record["far"] = far }
    records.append(record)
}

// Static assemblies use the existing legal-unit contract; never enlarge M3DM.
if option("--assembly") == "taipei610" {
    for level in 0..<3 {
        let far = level == 1, light = level == 2
        let model = Map3DTaipei610.formation(far:far,light:light)
        var units: [String:String] = [:]
        var placements: [[String:Any]] = []
        for (i,role) in Map3DTaipei610.sequence.enumerated() {
            let unit = Map3DTaipei610.model(role,far:far,light:light)
            units[unit.name] = try nativeFile(unit).base64EncodedString()
            placements.append(["unit":unit.name,"translation":[Map3DTaipei610.centres[i],Float(0),Float(0)],"rotation_degrees":0])
        }
        let scene: [String:Any] = ["format":"M3DAssembly","version":1,"units":units,"placements":placements]
        let file = "models/" + model.name + ".m3dscene.json"
        try json(scene).write(to:output.appendingPathComponent(file))
        try nativeFile(model).write(to:output.appendingPathComponent(model.name+"-expected.bin"))
        var record: [String:Any] = ["id":model.name,"native":file,"native_kind":"assembly","triangles":model.triangleCount,"category":"formation"]
        record.merge(box(model)) { a,_ in a }; records.append(record)
    }
}

// The game's light, as the shaders get it (Map3DMetalView.uniformValues):
// 14:00, where the soft light's ratio is 1, and 23:00 with the lights on.
func light(_ minute: Double) -> [String: Any] {
    let l = Map3DLighting(minute: minute)
    func v(_ s: SIMD3<Float>) -> [Float] { [s.x, s.y, s.z] }
    return ["minute": minute, "sunDirection": [l.sunDirection.x, l.sunDirection.y, l.sunDirection.z], "sunLight": v(l.sunLight),
            "skyLight": v(l.skyLight), "groundLight": v(l.groundLight), "lights": l.lights, "lampGlow": v(l.lampGlow(SIMD3<Float>(1, 1, 1))), "fogColour": v(l.fogColour),
            // Decision 450: what the glass mirrors (Map3DReflection.rows).
            "zenith": v(Map3DSky(l).zenith), "sunShown": Map3DSky(l).sunShown,
            "glint": Array(Map3DReflection.rows(sky: Map3DSky(l), sunLight: l.sunLight, quality: .high, seconds: 0, reduceMotion: true)[8..<11])]
}
let manifest: [String: Any] = ["schema_version": 1, "tag": tag, "model_count": records.count, "models": records, "sets": sets, "night_lights": nightLights,
                               "lighting": ["day": light(14 * 60), "night": light(23 * 60)],
                               "palette": option("--assembly") == "taipei610" ? ["glass":Map3DTaipei610.glass,"hardware":Map3DTaipei610.rubber] : [:],
                               "native_coordinates": "metres; +x front, +y left, +z up; alpha 0 = the line's colour"]
try json(manifest).write(to: output.appendingPathComponent("manifest.json"))
print("wrote \(records.count) models to \(outputPath)")
