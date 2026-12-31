package io.github.a91453.railwaygame

import java.text.NumberFormat
import java.util.Locale
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.roundToLong
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.math.tan

enum class LineOperationalHealth {
    SUSPENDED,
    ON_TIME,
    MINOR_DELAY,
    DELAYED,
}

fun classifyLineHealth(line: LineSummary): LineOperationalHealth {
    if (!line.isOpenNow && line.activeTrains == 0) return LineOperationalHealth.SUSPENDED
    if (line.lateTrains <= 0 && line.maxLatenessSeconds < 300L) return LineOperationalHealth.ON_TIME
    val widespreadDelay = line.activeTrains > 0 && line.lateTrains * 2 >= line.activeTrains
    return if (line.maxLatenessSeconds >= 600L || widespreadDelay) {
        LineOperationalHealth.DELAYED
    } else {
        LineOperationalHealth.MINOR_DELAY
    }
}

fun formatCompactMoney(
    cents: Long,
    locale: Locale = Locale.getDefault(),
    signed: Boolean = false,
): String {
    val prefix = when {
        cents < 0L -> "-"
        signed && cents > 0L -> "+"
        else -> ""
    }
    val dollars = if (cents == Long.MIN_VALUE) {
        Long.MAX_VALUE.toDouble() / 100.0
    } else {
        abs(cents).toDouble() / 100.0
    }
    val lang = locale.language.lowercase(Locale.ROOT)
    val body = when (lang) {
        "zh" -> when {
            dollars >= 100_000_000.0 -> String.format(locale, "NT$ %.2f 億", dollars / 100_000_000.0)
            dollars >= 10_000.0 -> String.format(locale, "NT$ %.1f 萬", dollars / 10_000.0)
            else -> "NT$ ${NumberFormat.getIntegerInstance(locale).format(dollars.roundToLong())}"
        }
        "ja" -> when {
            dollars >= 100_000_000.0 -> String.format(locale, "NT$ %.2f億", dollars / 100_000_000.0)
            dollars >= 10_000.0 -> String.format(locale, "NT$ %.1f万", dollars / 10_000.0)
            else -> "NT$ ${NumberFormat.getIntegerInstance(locale).format(dollars.roundToLong())}"
        }
        else -> when {
            dollars >= 1_000_000_000.0 -> String.format(locale, "NT$ %.2fB", dollars / 1_000_000_000.0)
            dollars >= 1_000_000.0 -> String.format(locale, "NT$ %.1fM", dollars / 1_000_000.0)
            dollars >= 1_000.0 -> String.format(locale, "NT$ %.1fK", dollars / 1_000.0)
            else -> "NT$ ${NumberFormat.getIntegerInstance(locale).format(dollars.roundToLong())}"
        }
    }
    return "$prefix$body"
}

fun formatIntegerCount(value: Long, locale: Locale = Locale.getDefault()): String =
    NumberFormat.getIntegerInstance(locale).format(value)

data class CameraOrbitalState(
    val targetX: Double,
    val targetY: Double,
    val targetZ: Double,
    val yawDeg: Double,
    val pitchDeg: Double,
    val distance: Double,
    val viewportWidth: Int,
    val viewportHeight: Int,
    val shiftX: Float = 0f,
    val shiftY: Float = 0f,
    /** Decision 1970: the lens it is drawn with, top to bottom; `null` for the one at rest. */
    val verticalFovDeg: Double? = null,
) {
    /** The lens top to bottom, degrees: its own, or [computeAdaptiveVerticalFovDegrees] for the screen. */
    fun lensDegrees(aspect: Double): Double = verticalFovDeg ?: computeAdaptiveVerticalFovDegrees(aspect)
}

data class ProjectedScreenPoint(
    val x: Float,
    val y: Float,
    val depth: Double,
)

/**
 * Pure Kotlin projection matching `FilamentTaipeiController`'s right-handed orbital
 * `lookAt` + `Camera.setProjection` + `Camera.setShift`, enabling deterministic unit testing
 * and crisp single-tap picking on 3D stations.
 */
fun projectWorldPointToScreen(
    worldX: Double,
    worldY: Double,
    worldZ: Double,
    camera: CameraOrbitalState,
): ProjectedScreenPoint? {
    if (camera.viewportWidth <= 0 || camera.viewportHeight <= 0) return null
    val yawRad = Math.toRadians(camera.yawDeg)
    val pitchRad = Math.toRadians(camera.pitchDeg)
    val horiz = camera.distance * cos(pitchRad)
    val eyeX = camera.targetX - horiz * sin(yawRad)
    val eyeY = camera.targetY + camera.distance * sin(pitchRad)
    val eyeZ = camera.targetZ + horiz * cos(yawRad)

    val fx0 = camera.targetX - eyeX
    val fy0 = camera.targetY - eyeY
    val fz0 = camera.targetZ - eyeZ
    val fLen = sqrt(fx0 * fx0 + fy0 * fy0 + fz0 * fz0)
    if (fLen <= 1e-6) return null
    val fx = fx0 / fLen
    val fy = fy0 / fLen
    val fz = fz0 / fLen

    // right = normalize(forward x (0, 1, 0)) = (-fz, 0, fx)
    val rx0 = -fz
    val rz0 = fx
    val rLen = sqrt(rx0 * rx0 + rz0 * rz0)
    if (rLen <= 1e-6) return null
    val rx = rx0 / rLen
    val rz = rz0 / rLen

    // camUp = right x forward
    val ux = -rz * fy
    val uy = rz * fx - rx * fz
    val uz = rx * fy

    val dx = worldX - eyeX
    val dy = worldY - eyeY
    val dz = worldZ - eyeZ

    val depth = dx * fx + dy * fy + dz * fz
    if (depth <= 4.0) return null

    val vx = dx * rx + dz * rz
    val vy = dx * ux + dy * uy + dz * uz

    val aspect = camera.viewportWidth.toDouble() / camera.viewportHeight.toDouble()
    val vFovDeg = camera.lensDegrees(aspect)
    val tanHalfV = tan(Math.toRadians(vFovDeg) * 0.5)
    val tanHalfH = tanHalfV * aspect
    if (tanHalfV <= 1e-6 || tanHalfH <= 1e-6) return null

    val ndcX = (vx / (depth * tanHalfH)) + camera.shiftX.toDouble()
    val ndcY = (vy / (depth * tanHalfV)) + camera.shiftY.toDouble()

    val screenX = ((ndcX + 1.0) * 0.5 * camera.viewportWidth).toFloat()
    val screenY = ((1.0 - ndcY) * 0.5 * camera.viewportHeight).toFloat()
    return ProjectedScreenPoint(screenX, screenY, depth)
}

fun pickNearestStationScreen(
    stations: List<StationPlace>,
    tapX: Float,
    tapY: Float,
    camera: CameraOrbitalState,
    maxTapRadiusPx: Float,
    preferPassengerRadiusPx: Float = maxTapRadiusPx * 0.3f,
): Int? {
    var bestIndex: Int? = null
    var bestDist = maxTapRadiusPx
    var bestIsDepot = true

    for (i in stations.indices) {
        val st = stations[i]
        val proj = projectWorldPointToScreen(
            worldX = st.sceneX.toDouble(),
            worldY = (st.sceneY + 8f).toDouble(),
            worldZ = st.sceneZ.toDouble(),
            camera = camera,
        ) ?: continue
        if (proj.x < -maxTapRadiusPx || proj.x > camera.viewportWidth + maxTapRadiusPx) continue
        if (proj.y < -maxTapRadiusPx || proj.y > camera.viewportHeight + maxTapRadiusPx) continue
        val distPx = hypot(proj.x - tapX, proj.y - tapY)
        if (distPx > maxTapRadiusPx) continue

        val betterPassenger = !st.isDepot && bestIsDepot && distPx <= bestDist + preferPassengerRadiusPx
        val closer = distPx < bestDist && !(st.isDepot && !bestIsDepot && bestDist <= distPx + preferPassengerRadiusPx)
        if (betterPassenger || closer || bestIndex == null) {
            bestIndex = st.index
            bestDist = distPx
            bestIsDepot = st.isDepot
        }
    }
    return bestIndex
}
