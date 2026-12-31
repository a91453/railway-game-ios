@testable import GamePresentation
import XCTest

/// FOLLOW-FPS-154: ``Map3DModelPack/index(of:)`` looks a name up in a
/// table rather than comparing it with every model's name (a quarter of
/// the main thread on the 3D map with fifty trains), and still answers
/// what the search did: the first model of that name, `nil` for none,
/// and the new list's index once the models change.
final class Map3DModelPackIndexTests: XCTestCase {
    func testEveryNameFindsItsFirstModel() {
        let pack = Map3DModelPack.standard
        XCTAssertGreaterThan(pack.models.count, 100)
        for (index, model) in pack.models.enumerated() {
            XCTAssertEqual(pack.index(of: model.name), pack.models.firstIndex { $0.name == model.name }, model.name)
            XCTAssertLessThanOrEqual(pack.index(of: model.name) ?? .max, index)
        }
        XCTAssertNil(pack.index(of: "no such model"))
        XCTAssertNil(pack.index(of: ""))
    }

    func testAChangedListIsLookedUpAnew() throws {
        var pack = Map3DModelPack(models: Array(Map3DModelPack.standard.models.prefix(6)))
        let names = pack.models.map(\.name)
        XCTAssertEqual(pack.index(of: names[0]), 0)
        // A copy taken before the change keeps its own answers.
        let before = pack
        pack.models.reverse()
        for name in Set(names) {
            XCTAssertEqual(pack.index(of: name), pack.models.firstIndex { $0.name == name }, name)
            XCTAssertEqual(before.index(of: name), before.models.firstIndex { $0.name == name }, name)
        }
        // Letting go of a model's vertices keeps its name where it was.
        pack.letGoOfVertices(at: 2)
        XCTAssertEqual(pack.index(of: pack.models[2].name), pack.models.firstIndex { $0.name == pack.models[2].name })
        // A name taken away is not found; one added at the end is.
        let last = try XCTUnwrap(pack.models.last)
        pack.models.removeAll { $0.name == last.name }
        XCTAssertNil(pack.index(of: last.name))
        pack.models.append(last)
        XCTAssertEqual(pack.index(of: last.name), pack.models.count - 1)
    }

    func testAPackWithoutVerticesFindsTheSameModels() {
        let pack = Map3DModelPack(models: Array(Map3DModelPack.standard.models.prefix(40)))
        let bare = pack.withoutVertices()
        for model in pack.models {
            XCTAssertEqual(bare.index(of: model.name), pack.index(of: model.name), model.name)
        }
    }

    func testCopiesAskedAtOnceAgree() {
        let pack = Map3DModelPack(models: Array(Map3DModelPack.standard.models.prefix(60)))
        let names = pack.models.map(\.name)
        let expected = names.map { name in pack.models.firstIndex { $0.name == name } }
        DispatchQueue.concurrentPerform(iterations: 8) { _ in
            let copy = pack
            for (name, want) in zip(names, expected) {
                XCTAssertEqual(copy.index(of: name), want)
            }
        }
    }
}
