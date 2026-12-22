import GameCore
import XCTest

/// Decision 1818 (L2-01 & L2-04): guards ``GameWorld``'s stack footprint
/// against silent bloat (decision 590) and verifies the public
/// ``GameWorld/setRuleModifiers(_:)`` command interface.
final class GameWorldLayoutBudgetTests: XCTestCase {
    /// Maximum allowed byte size of ``GameWorld`` on the stack (decision 1818,
    /// L2-01). Raise only deliberately with stack-frame evidence (decision 590).
    static let maxGameWorldSizeBytes = 2_816

    func testGameWorldStackSizeStaysWithinBudget() {
        let size = MemoryLayout<GameWorld>.size
        let stride = MemoryLayout<GameWorld>.stride
        let alignment = MemoryLayout<GameWorld>.alignment
        let modifiersSize = MemoryLayout<WorldRuleModifiers>.size
        print(
            "[GameWorldLayoutBudgetTests] GameWorld size=\(size) stride=\(stride) "
                + "alignment=\(alignment) WorldRuleModifiers size=\(modifiersSize) "
                + "budget=\(Self.maxGameWorldSizeBytes)"
        )
        XCTAssertLessThanOrEqual(
            size, Self.maxGameWorldSizeBytes,
            "GameWorld grew to \(size) bytes (limit \(Self.maxGameWorldSizeBytes)); box large optional/rare state into an immutable Sendable box"
        )
    }

    func testSetRuleModifiersPreservesValueSemanticsAndDefaultStandard() throws {
        let original = GameWorld(
            bounds: try WorldBounds(width: 8_192, height: 8_192),
            economy: GameEconomy(
                balance: Money(1_000_000),
                costs: ConstructionCosts(track: 9_000, station: 720_000, train: 360_000, car: 36_000)
            )
        )
        XCTAssertEqual(original.ruleModifiers, .standard)

        var copy = original
        copy.setRuleModifiers(.sandbox)
        XCTAssertEqual(copy.ruleModifiers, .sandbox)
        XCTAssertEqual(original.ruleModifiers, .standard, "copy-on-write box must keep snapshots isolated")

        copy.setRuleModifiers(.standard)
        XCTAssertEqual(copy.ruleModifiers, .standard)
        XCTAssertEqual(copy, original)
    }
}
