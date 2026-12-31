package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.FarmlandExclusionRules as Rules
import io.github.a91453.railwaygame.Map3DFarmlandShadingSpec as Spec

/*
 * Decision 2055: the Android copy of iOS's decision 1498 engine
 * (Sources/GamePresentation/Map3DFarmlandShadingEngine.swift): the rules of
 * [Map3DFarmlandShadingSpec] applied to one parcel or one 512 m chunk. Every
 * answer follows from its inputs alone: no clock, no random draw, no state.
 * Functions have their Swift names. Swift's 64-bit `Int` is `Int` here, with
 * `Long` for a parcel's id and where a product or a sum could pass 32 bits.
 */

/**
 * How a parcel is drawn by day: its colours, its water's shine, its bund's width
 * and how opaque it is over the land cover's ground.
 */
internal data class FarmlandMaterialAppearance(
    val zone: TaiwanFarmlandZone,
    val crop: TaiwanFarmlandCrop,
    val stage: TaiwanFarmlandSeasonStage,
    val fill: FarmlandSRGB,
    val bund: FarmlandSRGB,
    /** 0..1000. */
    val waterSpecularPermille: Int,
    val bundWidthCentimetres: Int,
    /** 0..1000. */
    val alphaPermille: Int,
) {
    /** The same parcel in [lighting]. */
    fun lit(lighting: FarmlandLighting) = FarmlandLitAppearance(
        lighting = lighting,
        fill = fill.scaled(lighting.luminancePermille),
        bund = bund.scaled(lighting.luminancePermille),
        waterSpecularPermille = (waterSpecularPermille.toLong() * lighting.specularPermille / 1000).toInt(),
        alphaPermille = alphaPermille,
    )
}

/** A parcel's colours and shine in one light. */
internal data class FarmlandLitAppearance(
    val lighting: FarmlandLighting,
    val fill: FarmlandSRGB,
    val bund: FarmlandSRGB,
    val waterSpecularPermille: Int,
    val alphaPermille: Int,
)

/** A parcel as a chunk's plan sees it. */
internal data class FarmlandChunkParcel(
    val id: Long,
    val confidenceBand: Int,
    val vertexCount: Int,
    val footprint: Rules.Footprint = Rules.Footprint.OPEN,
    /**
     * The nearest railway beside it, if any, and how far the parcel's nearest edge
     * lies from that line's centre.
     */
    val rightOfWay: Rules.RightOfWay? = null,
    val edgeFromCentrelineMetres: Double = Double.POSITIVE_INFINITY,
)

/** What the chunk's plan does with a parcel. */
internal data class FarmlandChunkPlacement(
    val id: Long,
    val outcome: Outcome,
    val reason: Reason?,
    /** How far the parcel's edge is pulled back from the railway. */
    val rightOfWayInsetMetres: Double,
    /** Its triangles when shaded, else 0. */
    val triangles: Int,
) {
    enum class Outcome(val rawValue: String) {
        /** Drawn with its own material. */
        SHADED("shaded"),

        /** Left to the land cover's ground ([Map3DFarmlandShadingEngine.GROUND_TINT_FALLBACK]). */
        GROUND_TINT("groundTint"),

        /** Not drawn: a building or landmark stands on it. */
        HIDDEN("hidden"),
    }

    enum class Reason(val rawValue: String) {
        UNDER_FOOTPRINT("underFootprint"),
        OVER_VERTEX_CAP("overVertexCap"),
        OVER_CHUNK_BUDGET("overChunkBudget"),
    }
}

internal object Map3DFarmlandShadingEngine {
    /** The colour a parcel falls back to: the land cover's own field (iOS's `Map3DPalette.farm`). */
    val GROUND_TINT_FALLBACK: UInt = FarmlandSRGB(226, 235, 207).packed

    /** A region's and crop's twelve months, January first, before the western plain's winter flowers. */
    fun calendar(zone: TaiwanFarmlandZone, crop: TaiwanFarmlandCrop): List<TaiwanFarmlandSeasonStage> = when (crop) {
        TaiwanFarmlandCrop.TEA -> List(12) { TaiwanFarmlandSeasonStage.EVERGREEN_TEA }
        TaiwanFarmlandCrop.ORCHARD -> List(12) { TaiwanFarmlandSeasonStage.ORCHARD_CANOPY }
        TaiwanFarmlandCrop.PADDY, TaiwanFarmlandCrop.TERRACE -> when (zone) {
            TaiwanFarmlandZone.WESTERN_DOUBLE_CROP_PLAIN -> Spec.WESTERN_PADDY_CALENDAR
            TaiwanFarmlandZone.LANYANG_SINGLE_CROP_PLAIN -> Spec.LANYANG_PADDY_CALENDAR
            TaiwanFarmlandZone.EAST_RIFT_AND_FOOTHILL_TERRACE -> Spec.EAST_TERRACE_CALENDAR
        }
    }

    /**
     * The stage of a parcel of [crop] in [zone] in [month] (1..12): on the western
     * plain a ploughed field whose seed is a multiple of
     * [Map3DFarmlandShadingSpec.WESTERN_WINTER_FLOWER_SEED_MODULUS] is in flower.
     */
    fun stage(zone: TaiwanFarmlandZone, crop: TaiwanFarmlandCrop, month: Int, colorSeed: Int): TaiwanFarmlandSeasonStage {
        val found = calendar(zone, crop)[month.coerceIn(1, 12) - 1]
        val inFlower = found == TaiwanFarmlandSeasonStage.TILLED_FALLOW &&
            zone == TaiwanFarmlandZone.WESTERN_DOUBLE_CROP_PLAIN &&
            colorSeed % Spec.WESTERN_WINTER_FLOWER_SEED_MODULUS == 0
        return if (inFlower) TaiwanFarmlandSeasonStage.FLOWER_BLOOM else found
    }

    /** The twelve stages of one parcel, January first. */
    fun seasonTable(zone: TaiwanFarmlandZone, crop: TaiwanFarmlandCrop, colorSeed: Int): List<TaiwanFarmlandSeasonStage> =
        (1..12).map { stage(zone, crop, it, colorSeed) }

    /**
     * The fill of a stage for [colorSeed] (0..15): the seed's low two bits pick the
     * tone, its high two bits the step, so all sixteen differ and next seeds never
     * share a tone.
     */
    fun fill(stage: TaiwanFarmlandSeasonStage, colorSeed: Int, month: Int): FarmlandSRGB {
        val seed = colorSeed and 15
        val tone = Spec.tones(stage)[seed and 3]
        var step = Spec.SEED_STEPS[seed shr 2]
        if (stage == TaiwanFarmlandSeasonStage.EVERGREEN_TEA) step += Spec.teaMonthStep(month)
        return tone.nudged(step)
    }

    fun waterSpecularPermille(stage: TaiwanFarmlandSeasonStage, colorSeed: Int): Int {
        val specular = Spec.specular(stage)
        return specular.base + (colorSeed and 3) * specular.step
    }

    fun bundWidthCentimetres(zone: TaiwanFarmlandZone, crop: TaiwanFarmlandCrop, areaSquareMetres: Int): Int {
        val width = Spec.bundBaseCentimetres(zone) + Spec.bundCropCentimetres(crop) + when {
            areaSquareMetres < Spec.SMALL_PARCEL_SQUARE_METRES -> -10
            areaSquareMetres >= Spec.LARGE_PARCEL_SQUARE_METRES -> 20
            areaSquareMetres >= Spec.MEDIUM_PARCEL_SQUARE_METRES -> 10
            else -> 0
        }
        return width.coerceIn(Spec.BUND_WIDTH_RANGE)
    }

    fun alphaPermille(confidenceBand: Int): Int {
        val bands = Spec.ALPHA_PERMILLE_BY_BAND
        return bands[confidenceBand.coerceIn(bands.indices)]
    }

    /** A parcel in [zone] by day. */
    fun appearance(zone: TaiwanFarmlandZone, parcel: FTWFieldParcel): FarmlandMaterialAppearance {
        val crop = parcel.crop
        val season = stage(zone, crop, parcel.month, parcel.colorSeed)
        return FarmlandMaterialAppearance(
            zone = zone,
            crop = crop,
            stage = season,
            fill = fill(season, parcel.colorSeed, parcel.month),
            bund = Spec.bundSoil(season),
            waterSpecularPermille = waterSpecularPermille(season, parcel.colorSeed),
            bundWidthCentimetres = bundWidthCentimetres(zone, crop, parcel.areaSquareMetres),
            alphaPermille = alphaPermille(parcel.confidenceBand),
        )
    }

    /**
     * How far a parcel's edge [edgeFromCentrelineMetres] from a line's centre is
     * pulled back to clear [rightOfWay]. A distance that is not a number pulls
     * nothing back: Swift's `max(0, x)` answers 0 then, Kotlin's would not.
     */
    fun rightOfWayInsetMetres(rightOfWay: Rules.RightOfWay?, edgeFromCentrelineMetres: Double): Double {
        if (rightOfWay == null) return 0.0
        val inset = rightOfWay.clearanceMetres - edgeFromCentrelineMetres
        return if (inset > 0) inset else 0.0
    }

    /**
     * One 512 m chunk's parcels, in the order given: those under a building or
     * landmark hidden, those over the vertex cap left to the ground, then, while the
     * rest pass the chunk's triangle budget, the least sure left to the ground first
     * (the larger first within a band, then by id).
     */
    fun planChunk(parcels: List<FarmlandChunkParcel>): List<FarmlandChunkPlacement> {
        val cost = parcels.map { Rules.triangles(it.vertexCount) }
        val reason = parcels.mapIndexed { index, parcel ->
            when {
                !parcel.footprint.drawsParcel -> FarmlandChunkPlacement.Reason.UNDER_FOOTPRINT
                parcel.vertexCount > Rules.MAX_VERTICES_PER_PARCEL || cost[index] == 0L ->
                    FarmlandChunkPlacement.Reason.OVER_VERTEX_CAP
                else -> null
            }
        }.toMutableList()
        val shaded = parcels.indices.filter { reason[it] == null }
        var total = shaded.sumOf { cost[it] }
        if (total > Rules.MAX_TRIANGLES_PER_CHUNK) {
            val order = shaded.sortedWith(
                compareBy<Int> { parcels[it].confidenceBand }.thenByDescending { cost[it] }.thenBy { parcels[it].id },
            )
            for (index in order) {
                if (total <= Rules.MAX_TRIANGLES_PER_CHUNK) break
                reason[index] = FarmlandChunkPlacement.Reason.OVER_CHUNK_BUDGET
                total -= cost[index]
            }
        }
        return parcels.mapIndexed { index, parcel ->
            val drawn = reason[index] == null
            FarmlandChunkPlacement(
                id = parcel.id,
                outcome = when (reason[index]) {
                    null -> FarmlandChunkPlacement.Outcome.SHADED
                    FarmlandChunkPlacement.Reason.UNDER_FOOTPRINT -> FarmlandChunkPlacement.Outcome.HIDDEN
                    else -> FarmlandChunkPlacement.Outcome.GROUND_TINT
                },
                reason = reason[index],
                rightOfWayInsetMetres = if (drawn) rightOfWayInsetMetres(parcel.rightOfWay, parcel.edgeFromCentrelineMetres) else 0.0,
                triangles = if (drawn) cost[index].toInt() else 0,
            )
        }
    }
}
