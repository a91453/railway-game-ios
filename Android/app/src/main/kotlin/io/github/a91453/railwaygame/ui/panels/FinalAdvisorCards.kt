package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import io.github.a91453.railwaygame.AdvisorRailRegion
import io.github.a91453.railwaygame.AdvisorText
import io.github.a91453.railwaygame.AirRotationAdvisory
import io.github.a91453.railwaygame.AirRotationCardState
import io.github.a91453.railwaygame.AirRotationIssueKind
import io.github.a91453.railwaygame.AirRotationIssueRow
import io.github.a91453.railwaygame.AirRotationPresenter
import io.github.a91453.railwaygame.ApronAircraftSize
import io.github.a91453.railwaygame.BusOperatingCardState
import io.github.a91453.railwaygame.BusOperatingPresenter
import io.github.a91453.railwaygame.BusOperatingVehicle
import io.github.a91453.railwaygame.BusVehicleKind
import io.github.a91453.railwaygame.ClearanceCheck
import io.github.a91453.railwaygame.LineCapacityAdvisor
import io.github.a91453.railwaygame.LineCapacityCardState
import io.github.a91453.railwaygame.LineCapacityLimit
import io.github.a91453.railwaygame.LiveAdvisorInputs
import io.github.a91453.railwaygame.PlannedDoubleDeckerKind
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.StationDwellAdvisor
import io.github.a91453.railwaygame.StationDwellCardState
import io.github.a91453.railwaygame.ui.components.AlongStatusBadge
import io.github.a91453.railwaygame.ui.components.StatusTone
import io.github.a91453.railwaygame.ui.components.rememberPanelLayoutPolicy
import io.github.a91453.railwaygame.ui.theme.AlongTheme

/**
 * Decision 1734: the cards of the last four advisors of decision 1732. They
 * only lay out what [io.github.a91453.railwaygame.LineCapacityPresenter],
 * [io.github.a91453.railwaygame.StationDwellPresenter],
 * [BusOperatingPresenter] and [AirRotationPresenter] decide, in the
 * operations cards' frame (decision 1724); rows stack at large font scales
 * and in narrow panels (decision 1406), and every choice is a 48 dp target
 * marked with its role and selection.
 */

@Composable
private fun frequencyText(frequency: LineCapacityAdvisor.Frequency): String {
    val headway = frequency.headwayMinutes ?: return stringResource(R.string.capacity_no_service)
    return stringResource(R.string.capacity_frequency_fmt, frequency.tph.toInt(), headway.toInt())
}

/** Decision 1734 (iOS decision 1315): how often the line can run now, with one more train, and at most. */
@Composable
fun LineCapacityCard(state: LineCapacityCardState, modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    val accent = if (state.roomToAdd) c.accentTeal else c.accentAmberText
    AdvisorCardSurface(accent = accent, modifier = modifier) {
        AdvisorHeading(stringResource(R.string.capacity_heading)) {
            AlongStatusBadge(
                text = stringResource(if (state.roomToAdd) R.string.capacity_badge_room else R.string.capacity_badge_full),
                tone = if (state.roomToAdd) StatusTone.ON_TIME else StatusTone.WARNING,
            )
        }
        AdvisorKeyValue(
            stringResource(R.string.capacity_trains_label),
            stringResource(R.string.capacity_trains_fmt, state.assigned, state.maximum),
            c.textPrimary,
        )
        AdvisorKeyValue(stringResource(R.string.capacity_now), frequencyText(state.current), c.textPrimary)
        AdvisorKeyValue(
            stringResource(R.string.capacity_adding_one),
            frequencyText(state.addingOne),
            if (state.roomToAdd) c.statusGreen else c.textSecondary,
        )
        AdvisorKeyValue(stringResource(R.string.capacity_line_limit), frequencyText(state.lineLimit), accent)
        val limit = when (state.limit) {
            LineCapacityLimit.MINIMUM_HEADWAY ->
                stringResource(R.string.capacity_limit_headway_fmt, LineCapacityAdvisor.MINIMUM_HEADWAY_MINUTES.toInt())
            LineCapacityLimit.SINGLE_TRACK -> stringResource(
                R.string.capacity_limit_single_track_fmt,
                state.corridorFrom ?: "",
                state.corridorTo ?: "",
                (state.corridorHeadwayMinutes ?: LineCapacityAdvisor.MINIMUM_HEADWAY_MINUTES).toInt(),
            )
            LineCapacityLimit.SHARED_RING -> stringResource(R.string.capacity_limit_ring)
        }
        AdvisorCaption(limit, c.textSecondary)
        AdvisorCaption(stringResource(R.string.capacity_transition_fmt, state.transitionMinutes.toInt()))
        if (state.estimated) AdvisorCaption(stringResource(R.string.capacity_estimate_note))
    }
}

/** Decision 1734 (iOS decision 1314): the busiest door's dwell now, with a wider platform, doors on both sides, and both. */
@Composable
fun StationDwellCard(state: StationDwellCardState, modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    val comparison = state.comparison
    val saving = comparison.baselineSeconds - comparison.proposedSeconds
    val accent = if (comparison.bottleneck == StationDwellAdvisor.Bottleneck.NONE) c.accentTeal else c.accentAmberText
    AdvisorCardSurface(accent = accent, modifier = modifier) {
        AdvisorHeading(stringResource(R.string.dwell_heading)) {
            AlongStatusBadge(
                text = stringResource(R.string.dwell_seconds_fmt, comparison.baselineSeconds.toInt()),
                tone = if (comparison.bottleneck == StationDwellAdvisor.Bottleneck.NONE) StatusTone.ON_TIME else StatusTone.WARNING,
            )
        }
        AdvisorCaption(
            stringResource(R.string.dwell_door_fmt, state.alighting.toInt(), state.boarding.toInt(), state.standing.toInt()),
            c.textSecondary,
        )
        AdvisorKeyValue(stringResource(R.string.dwell_baseline), stringResource(R.string.dwell_seconds_fmt, comparison.baselineSeconds.toInt()), c.textPrimary)
        AdvisorKeyValue(
            stringResource(R.string.dwell_widened_fmt, state.widenedByCm.toInt()),
            stringResource(R.string.dwell_seconds_fmt, comparison.widenedSeconds.toInt()),
            c.textPrimary,
        )
        AdvisorKeyValue(stringResource(R.string.dwell_dual_side), stringResource(R.string.dwell_seconds_fmt, comparison.dualSideSeconds.toInt()), c.textPrimary)
        AdvisorKeyValue(
            stringResource(R.string.dwell_proposed),
            stringResource(R.string.dwell_seconds_fmt, comparison.proposedSeconds.toInt()),
            if (saving > 0L) c.statusGreen else c.textSecondary,
        )
        val reason = when (comparison.bottleneck) {
            StationDwellAdvisor.Bottleneck.NONE -> R.string.dwell_bottleneck_none
            StationDwellAdvisor.Bottleneck.ALIGHTING -> R.string.dwell_bottleneck_alighting
            StationDwellAdvisor.Bottleneck.BOARDING -> R.string.dwell_bottleneck_boarding
            StationDwellAdvisor.Bottleneck.OPPOSING_FLOW -> R.string.dwell_bottleneck_opposing
            StationDwellAdvisor.Bottleneck.STANDING -> R.string.dwell_bottleneck_standing
        }
        AdvisorCaption(stringResource(reason), c.textSecondary)
        if (state.carsAssumed) AdvisorCaption(pluralStringResource(R.plurals.dwell_cars_assumed_fmt, state.cars, state.cars))
        AdvisorCaption(stringResource(R.string.dwell_estimate_note))
    }
}

@Composable
private fun busVehicleName(vehicle: BusOperatingVehicle): String = stringResource(
    when (vehicle) {
        is BusOperatingVehicle.Existing -> when (vehicle.kind) {
            BusVehicleKind.MINIBUS -> R.string.bus_vehicle_minibus
            BusVehicleKind.STANDARD -> R.string.bus_vehicle_standard
            BusVehicleKind.ELECTRIC -> R.string.bus_vehicle_electric
            BusVehicleKind.ARTICULATED -> R.string.bus_vehicle_articulated
            BusVehicleKind.COACH -> R.string.bus_vehicle_coach
        }
        is BusOperatingVehicle.Planned -> when (vehicle.kind) {
            PlannedDoubleDeckerKind.DOUBLE_DECKER -> R.string.bus_vehicle_double_decker
            PlannedDoubleDeckerKind.DOUBLE_DECKER_ELECTRIC -> R.string.bus_vehicle_double_decker_electric
            PlannedDoubleDeckerKind.OPEN_TOP_SIGHTSEEING -> R.string.bus_vehicle_open_top
        }
    },
)

/**
 * Decision 1734 (iOS decision 1409): a bus body's height against the map's
 * legal limit, a full stop and an example route's day; the player steps
 * through the bodies, kept across rotation.
 */
@Composable
fun BusOperatingCard(region: AdvisorRailRegion?, modifier: Modifier = Modifier) {
    var vehicleIndex by rememberSaveable { mutableIntStateOf(BusOperatingPresenter.wrap(1)) }
    // Decision 1741: the world's busiest bus route when it runs one.
    val route = LiveAdvisorInputs.primaryBusRoute(liveAdvisorTelemetry()?.busRoutes)
    val state = remember(vehicleIndex, region, route) { BusOperatingPresenter.present(vehicleIndex, region, route) }
    BusOperatingCardContent(
        state = state,
        onPrevious = { vehicleIndex = BusOperatingPresenter.wrap(vehicleIndex - 1) },
        onNext = { vehicleIndex = BusOperatingPresenter.wrap(vehicleIndex + 1) },
        modifier = modifier,
    )
}

@Composable
private fun BusOperatingCardContent(
    state: BusOperatingCardState,
    onPrevious: () -> Unit,
    onNext: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val clearance = state.clearance
    val (badge, tone, accent) = when (clearance?.outcome) {
        null, ClearanceCheck.Outcome.CLEAR ->
            Triple(stringResource(R.string.bus_ops_clearance_ok), StatusTone.ON_TIME, c.accentTeal)
        ClearanceCheck.Outcome.TIGHT_MARGIN ->
            Triple(stringResource(R.string.bus_ops_clearance_tight), StatusTone.WARNING, c.accentAmberText)
        ClearanceCheck.Outcome.EXCEEDS_STATUTORY_LIMIT, ClearanceCheck.Outcome.EXCEEDS_STRUCTURE_CLEARANCE ->
            Triple(stringResource(R.string.bus_ops_clearance_over), StatusTone.DELAY, c.statusRed)
    }
    AdvisorCardSurface(accent = accent, modifier = modifier) {
        AdvisorHeading(stringResource(R.string.bus_ops_heading)) {
            if (clearance != null) AlongStatusBadge(text = badge, tone = tone)
        }
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            SpecialStepButton(forward = false, description = stringResource(R.string.bus_ops_previous), onClick = onPrevious)
            val name = busVehicleName(state.vehicle)
            val planned = if (state.isPlanned) " · " + stringResource(R.string.bus_ops_planned_tag) else ""
            Text(
                text = name + planned,
                color = c.textPrimary,
                style = AlongTheme.typography.chipLabel.copy(fontWeight = FontWeight.Bold),
                maxLines = policy.titleMaxLines,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f).semantics {
                    contentDescription = "$name$planned, ${state.vehicleIndex + 1}/${state.vehicleCount}"
                },
            )
            SpecialStepButton(forward = true, description = stringResource(R.string.bus_ops_next), onClick = onNext)
        }
        if (clearance != null) {
            AdvisorCaption(
                stringResource(
                    R.string.bus_ops_height_fmt,
                    clearance.vehicleHeightCentimetres.toInt(),
                    clearance.region.statutoryLimitCentimetres.toInt(),
                ),
                if (clearance.isPermitted) c.textSecondary else c.statusRed,
            )
        } else {
            AdvisorCaption(stringResource(R.string.bus_ops_no_limit))
        }
        AdvisorCaption(
            stringResource(
                R.string.bus_ops_dwell_fmt,
                state.boarding.toInt(),
                state.alighting.toInt(),
                state.dwell.totalSeconds.toInt(),
            ),
            c.textSecondary,
        )
        if (state.dwell.crowded) AdvisorCaption(stringResource(R.string.bus_ops_crowded), c.statusOrange)
        AdvisorCaption(
            stringResource(
                R.string.bus_ops_daily_fmt,
                pluralStringResource(R.plurals.bus_ops_departures_fmt, state.departures.toInt(), state.departures.toInt()),
                (state.routeMetres / 1_000).toInt(),
                pluralStringResource(R.plurals.bus_ops_buses_fmt, state.buses.toInt(), state.buses.toInt()),
            ),
        )
        if (state.liveRoute) AdvisorCaption(stringResource(R.string.live_bus_route_note))
        AdvisorKeyValue(stringResource(R.string.bus_ops_daily_total), AdvisorText.moneyText(state.daily.total), c.textPrimary)
        AdvisorKeyValue(stringResource(R.string.bus_ops_energy), AdvisorText.moneyText(state.daily.energy), c.textSecondary)
        AdvisorKeyValue(stringResource(R.string.bus_ops_maintenance), AdvisorText.moneyText(state.daily.maintenance), c.textSecondary)
        AdvisorKeyValue(stringResource(R.string.bus_ops_driver), AdvisorText.moneyText(state.daily.driver), c.textSecondary)
        if (state.profile.depreciationInRunningCost) {
            AdvisorKeyValue(
                stringResource(R.string.bus_ops_depreciation),
                AdvisorText.moneyText(state.daily.depreciation),
                c.textSecondary,
            )
        }
        AdvisorCaption(stringResource(R.string.bus_ops_estimate_note))
    }
}

@Composable
internal fun aircraftName(size: ApronAircraftSize): String = stringResource(
    when (size) {
        ApronAircraftSize.COMMUTER -> R.string.air_size_commuter
        ApronAircraftSize.REGIONAL -> R.string.air_size_regional
        ApronAircraftSize.NARROW_BODY -> R.string.air_size_narrow_body
        ApronAircraftSize.WIDE_BODY -> R.string.air_size_wide_body
    },
)

@Composable
private fun issueText(issue: AirRotationIssueRow): String = when (issue.kind) {
    AirRotationIssueKind.INFEASIBLE_TURN -> stringResource(
        R.string.air_issue_infeasible_fmt, issue.legNumber, issue.minutes.toInt(), issue.requiredMinutes.toInt(),
    )
    AirRotationIssueKind.NO_BUFFER -> stringResource(R.string.air_issue_no_buffer_fmt, issue.legNumber)
    AirRotationIssueKind.CURFEW -> stringResource(R.string.air_issue_curfew_fmt, issue.legNumber, issue.airport, issue.timeText)
    AirRotationIssueKind.QUIET_HOURS -> stringResource(R.string.air_issue_quiet_fmt, issue.legNumber, issue.airport, issue.timeText)
    AirRotationIssueKind.THIN_CURFEW_MARGIN ->
        stringResource(R.string.air_issue_thin_margin_fmt, issue.minutes.toInt(), issue.airport)
    AirRotationIssueKind.OTHER -> stringResource(R.string.air_issue_other_fmt, issue.legNumber)
}

/**
 * Decision 1734 (iOS decision 1407): one aircraft's example day for the
 * map's region, flown by the size and ground service the player picks.
 * Nothing shows where there is no example (Rovaniemi).
 */
@Composable
fun AirRotationCard(region: AdvisorRailRegion?, modifier: Modifier = Modifier) {
    var sizeName by rememberSaveable { mutableStateOf<String?>(null) }
    var fullService by rememberSaveable { mutableStateOf(false) }
    val size = sizeName?.let { name -> ApronAircraftSize.entries.firstOrNull { it.name == name } }
    val service = if (fullService) AirRotationAdvisory.ServiceLevel.FULL else AirRotationAdvisory.ServiceLevel.QUICK
    // Decision 1741: the world's busiest air route when it flies one.
    val air = liveAdvisorTelemetry()?.airFreight
    val route = LiveAdvisorInputs.primaryAirRoute(air)
    val airport = route?.let { r -> air?.airports?.firstOrNull { it.id == r.airport } }
    val state = remember(region, size, service, route, airport) {
        AirRotationPresenter.present(region, size, service, route, airport)
    } ?: return
    AirRotationCardContent(
        state = state,
        onSize = { sizeName = it.name },
        onService = { fullService = it == AirRotationAdvisory.ServiceLevel.FULL },
        modifier = modifier,
    )
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun AirRotationCardContent(
    state: AirRotationCardState,
    onSize: (ApronAircraftSize) -> Unit,
    onService: (AirRotationAdvisory.ServiceLevel) -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    val accent = if (state.feasible) c.accentTeal else c.statusRed
    AdvisorCardSurface(accent = accent, modifier = modifier) {
        AdvisorHeading(stringResource(R.string.air_rotation_heading)) {
            AlongStatusBadge(
                text = stringResource(if (state.feasible) R.string.air_rotation_ok else R.string.air_rotation_blocked),
                tone = if (state.feasible) StatusTone.ON_TIME else StatusTone.DELAY,
            )
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            ApronAircraftSize.entries.forEach { size ->
                SpecialChoiceChip(label = aircraftName(size), selected = size == state.size, onClick = { onSize(size) })
            }
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            SpecialChoiceChip(
                label = stringResource(R.string.air_service_quick),
                selected = state.service == AirRotationAdvisory.ServiceLevel.QUICK,
                onClick = { onService(AirRotationAdvisory.ServiceLevel.QUICK) },
            )
            SpecialChoiceChip(
                label = stringResource(R.string.air_service_full),
                selected = state.service == AirRotationAdvisory.ServiceLevel.FULL,
                onClick = { onService(AirRotationAdvisory.ServiceLevel.FULL) },
            )
        }
        state.legs.forEach { leg ->
            val turn = leg.turnMinutes
            AdvisorKeyValue(
                label = "${leg.origin} ${leg.departureText} → ${leg.destination} ${leg.arrivalText}",
                value = if (turn == null) "" else stringResource(R.string.air_turn_fmt, turn.toInt(), leg.minimumTurnMinutes.toInt()),
                valueColor = if (turn != null && turn < leg.minimumTurnMinutes) c.statusRed else c.textSecondary,
            )
        }
        state.issues.forEach { issue ->
            AdvisorCaption(issueText(issue), if (issue.blocks) c.statusRed else c.statusOrange)
        }
        if (state.feasible) {
            AdvisorCaption(
                stringResource(R.string.air_late_fmt, state.lateStartMinutes.toInt(), state.lateFinalDelayMinutes.toInt()),
                c.textSecondary,
            )
        }
        AdvisorCaption(stringResource(if (state.live) R.string.live_air_route_note else R.string.air_estimate_note))
    }
}
