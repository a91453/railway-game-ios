package io.github.a91453.railwaygame

/*
 * Decision 2144 (iOS decision 124): the ground's height, a 1:1 port of
 * GameCore's `City/Ground.swift`. It is kept a block of land (1,024 m) at a
 * time, as whole metres at each corner of the block's 64 m cells: 17 corners a
 * side, so a block holds its own east and south edges and gives the height
 * anywhere in it alone. Between the corners the height is the bilinear blend
 * of the cell's four, in world units, rounded half up.
 *
 * A world has ground from the moment it reads its first block, or from
 * [GroundEngine.mapGround]; from then on the ground is unknown wherever no
 * block has been read. A world without ground is flat at 0 m.
 *
 * Pure values and whole numbers. GameCore stays the only authority of a game's
 * ground; nothing in the app reads this yet and no save holds it. Change iOS
 * first: the tests read the Swift sources.
 */

/** The ground's height over one block: [SIDE] by [SIDE] corners, row by row from the north-west, in whole metres above the sea. */
internal class GroundBlock private constructor(val block: LandBlock, private val metres: ShortArray) : MultiRegionEncodable {
    val heights: List<Short> get() = metres.asList()

    /** The height at corner [row], [column] of the block, in metres. */
    fun corner(row: Int, column: Int): Long = metres[row * SIDE + column].toLong()

    override fun equals(other: Any?): Boolean = other is GroundBlock && block == other.block && metres.contentEquals(other.metres)

    override fun hashCode(): Int = 31 * block.hashCode() + metres.contentHashCode()

    override fun toString(): String = "GroundBlock($block)"

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "row" to MultiRegionJson.number(block.row),
        "column" to MultiRegionJson.number(block.column),
        "heights" to MultiRegionJson.numbers(metres.map { it.toLong() }),
    )

    companion object {
        /** Corners along a block's side: one more than its cells. */
        const val SIDE = LandBlocksEngine.BLOCK_CELLS.toInt() + 1

        /** The block's heights, or `null` unless there are [SIDE] by [SIDE]. */
        fun of(block: LandBlock, heights: List<Short>): GroundBlock? =
            if (heights.size == SIDE * SIDE) GroundBlock(block, heights.toShortArray()) else null

        /** Reads `{"row", "column", "heights": [m, …]}`. */
        fun fromJson(json: JsonValue): GroundBlock {
            val members = MultiRegionJsonObject(json)
            val row = members.long("row")
            val column = members.long("column")
            val heights = members.longs("heights").map {
                if (it !in Short.MIN_VALUE..Short.MAX_VALUE) throw MultiRegionDecodingException("A height of $it does not fit in 16 bits.")
                it.toShort()
            }
            return (if (row >= 0 && column >= 0) of(LandBlock(row, column), heights) else null)
                ?: throw MultiRegionDecodingException("A ground block lies in the world and has ${SIDE * SIDE} heights.")
        }
    }
}

/** The world's ground: the blocks whose heights it has read. */
internal class Ground private constructor(
    /** The heights read, by block. */
    val blocks: Map<LandBlock, GroundBlock>,
    /** Whether heights are real where read and unknown elsewhere; a world without ground is flat at 0 m. */
    val isMapped: Boolean,
) : MultiRegionEncodable {
    val isEmpty: Boolean get() = blocks.isEmpty()

    /** The blocks read, by row and then column. */
    val sortedBlocks: List<GroundBlock> get() = blocks.values.sortedBy { it.block }

    /** The ground's height at [point], in world units, or `null` where its block has not been read, or north or west of the world. */
    fun height(point: CatalogPlanPoint): Long? {
        if (point.x < 0 || point.y < 0) return null
        val cell = LandBlocksEngine.CELL_LENGTH
        val length = LandBlocksEngine.BLOCK_LENGTH
        val heights = blocks[LandBlock(point.y / length, point.x / length)] ?: return null
        val column = (point.x % length / cell).toInt()
        val row = (point.y % length / cell).toInt()
        val dx = point.x % cell
        val dy = point.y % cell
        // The four corners weighted by the point's place in the cell, out of
        // cell² (2^24); in metres, so the sum is at most 2^15 · 2^24.
        val sum = heights.corner(row, column) * (cell - dx) * (cell - dy) +
            heights.corner(row, column + 1) * dx * (cell - dy) +
            heights.corner(row + 1, column) * (cell - dx) * dy +
            heights.corner(row + 1, column + 1) * dx * dy
        // Metres to world units, and the weights out, rounded half up
        // (towards +∞ on a tie, below the sea too).
        val divisor = cell * cell / LandBlocksEngine.UNITS_PER_METRE
        return Math.floorDiv(sum + divisor / 2, divisor)
    }

    /** With [fresh], none of them read yet; the world has ground from now on. */
    fun adding(fresh: List<GroundBlock>): Ground = Ground(blocks + fresh.associateBy { it.block }, isMapped = true)

    /** Why the ground breaks a rule in a world of [bounds], or `null`: every block in the world. */
    fun problem(bounds: CatalogWorldBounds): String? =
        if (blocks.keys.all { LandBlocksEngine.contains(bounds, it) }) null else "Ground lies outside the world."

    override fun equals(other: Any?): Boolean = other is Ground && isMapped == other.isMapped && blocks == other.blocks

    override fun hashCode(): Int = 31 * blocks.hashCode() + isMapped.hashCode()

    override fun toString(): String = "Ground(isMapped=$isMapped, blocks=${blocks.keys.sorted()})"

    override fun toJson(): JsonValue = MultiRegionJson.obj("blocks" to MultiRegionJson.array(sortedBlocks))

    companion object {
        /** No ground: flat at 0 m. */
        val FLAT = Ground(emptyMap(), isMapped = false)

        /**
         * Reads `{"blocks": [block, …]}` by row and then column, none twice.
         * Present, the world has ground, even with no block read yet (iOS save
         * version 28); a world without ground writes none.
         */
        fun fromJson(json: JsonValue): Ground {
            val list = MultiRegionJsonObject(json).list("blocks", GroundBlock::fromJson)
            if (!LandBlocksEngine.isAscending(list.map { it.block })) {
                throw MultiRegionDecodingException("Ground lists its blocks in order, none twice.")
            }
            return FLAT.adding(list)
        }
    }
}

/** What `Ground.swift` adds to a world, over the values it needs. */
internal object GroundEngine {
    /**
     * [ground] with the heights of [blocks], in any order. Refused with
     * [LandBlockError.InvalidGround] when [blocks] is empty, or lists a block
     * outside the world, twice, or already read; or when a world without
     * ground [hasTrack].
     */
    fun setGround(ground: Ground, bounds: CatalogWorldBounds, hasTrack: Boolean, blocks: List<GroundBlock>): LandBlockOutcome<Ground> {
        val sorted = blocks.sortedBy { it.block }
        val isValid = (ground.isMapped || !hasTrack) && sorted.isNotEmpty() &&
            sorted.all { LandBlocksEngine.contains(bounds, it.block) && it.block !in ground.blocks } &&
            LandBlocksEngine.isAscending(sorted.map { it.block })
        return if (isValid) LandBlockOutcome.Done(ground.adding(sorted)) else LandBlockOutcome.Refused(LandBlockError.InvalidGround)
    }

    /**
     * Gives a world ground before it has read any. Refused with
     * [LandBlockError.InvalidGround] when it has ground already or [hasTrack]:
     * track built on a flat world is not measured from ground that came later.
     */
    fun mapGround(ground: Ground, hasTrack: Boolean): LandBlockOutcome<Ground> =
        if (ground.isMapped || hasTrack) LandBlockOutcome.Refused(LandBlockError.InvalidGround) else LandBlockOutcome.Done(ground.adding(emptyList()))

    /** The ground's height at [point], in world units: 0 anywhere in a world without ground; `null` outside the world or the blocks read. */
    fun height(ground: Ground, bounds: CatalogWorldBounds, point: CatalogPlanPoint): Long? = when {
        !LandBlocksEngine.contains(bounds, point) -> null
        ground.isMapped -> ground.height(point)
        else -> 0
    }

    /** The blocks not read yet whose ground [points] stand on, by row and then column; none in a world without ground. */
    fun missingBlocks(ground: Ground, bounds: CatalogWorldBounds, points: List<CatalogPlanPoint>): List<LandBlock> {
        if (!ground.isMapped) return emptyList()
        return points.filter { LandBlocksEngine.contains(bounds, it) }
            .map { LandBlock(it.y / LandBlocksEngine.BLOCK_LENGTH, it.x / LandBlocksEngine.BLOCK_LENGTH) }
            .filter { it !in ground.blocks }
            .distinct()
            .sorted()
    }
}
