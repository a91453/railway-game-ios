package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import io.github.a91453.railwaygame.AdvisorRailRegion
import io.github.a91453.railwaygame.AirRouteRowState
import io.github.a91453.railwaygame.AirRouteYesterday
import io.github.a91453.railwaygame.AirRoutesState
import io.github.a91453.railwaygame.AirportRowState
import io.github.a91453.railwaygame.LineTimetableState
import io.github.a91453.railwaygame.MIN_TOUCH_TARGET_DP
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.ServiceLevelKind
import io.github.a91453.railwaygame.formatCompactMoney
import io.github.a91453.railwaygame.formatIntegerCount
import io.github.a91453.railwaygame.ui.components.AlongAdaptiveRow
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.AlongGlyphIcon
import io.github.a91453.railwaygame.ui.components.AlongStatusBadge
import io.github.a91453.railwaygame.ui.components.StatusTone
import io.github.a91453.railwaygame.ui.components.alongPointerHover
import io.github.a91453.railwaygame.ui.components.rememberPanelLayoutPolicy
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import java.util.Locale

/*
 * Decision 1862: the lines panel's air section and a line's timetable card.
 * Everything here wraps instead of being cut, and from a 1.3 font scale each
 * value goes under its label whatever the panel's width.
 */

@Composable
private fun SectionHeading(text: String) {
    Text(
        text = text,
        color = AlongTheme.colors.textSecondary,
        style = AlongTheme.typography.cardTitle,
        modifier = Modifier.semantics { heading() },
    )
}

@Composable
private fun SectionCaption(text: String, color: Color = AlongTheme.colors.textTertiary) {
    Text(text = text, color = color, style = AlongTheme.typography.microLabel)
}

@Composable
private fun SectionTitleRow(title: String, badge: String?, tone: StatusTone) {
    val policy = rememberPanelLayoutPolicy()
    AlongAdaptiveRow(
        stacked = policy.stackTrailingContent || policy.isLargeFont,
        spacing = 4.dp,
        leading = { leadingModifier ->
            Text(
                text = title,
                color = AlongTheme.colors.textPrimary,
                style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
                modifier = leadingModifier,
            )
        },
    ) {
        if (badge != null) AlongStatusBadge(text = badge, tone = tone)
    }
}

@Composable
private fun SectionValueRow(label: String, value: String) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    AlongAdaptiveRow(
        stacked = policy.stackTrailingContent || policy.isLargeFont,
        modifier = Modifier.semantics(mergeDescendants = true) {},
        spacing = 1.dp,
        leading = { leadingModifier ->
            Text(text = label, color = c.textTertiary, style = AlongTheme.typography.microLabel, modifier = leadingModifier)
        },
    ) {
        Text(text = value, color = c.textPrimary, style = AlongTheme.typography.chipLabel)
    }
}

/** The bottom of the lines list: the way to the company's air routes, one 48 dp row. */
@Composable
internal fun AirRoutesSection(state: AirRoutesState, onOpen: () -> Unit) {
    val c = AlongTheme.colors
    val interactionSource = remember { MutableInteractionSource() }
    val hovered by interactionSource.collectIsHoveredAsState()
    val shape = RoundedCornerShape(10.dp)
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        SectionHeading(stringResource(R.string.air_routes_heading))
        Surface(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = MIN_TOUCH_TARGET_DP)
                .clip(shape)
                .alongPointerHover(interactionSource)
                .clickable(interactionSource = interactionSource, indication = null, role = Role.Button, onClick = onOpen),
            shape = shape,
            color = if (hovered) c.accentTeal.copy(alpha = 0.08f).compositeOver(c.surfaceInset) else c.surfaceInset,
            border = BorderStroke(1.dp, if (hovered) c.accentTeal.copy(alpha = 0.65f) else c.divider),
        ) {
            Row(
                modifier = Modifier.padding(horizontal = 10.dp, vertical = 9.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(
                        text = stringResource(R.string.air_routes_open),
                        color = c.textPrimary,
                        style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
                    )
                    SectionCaption(stringResource(R.string.air_routes_count_fmt, state.routes.size, state.airports.size), c.textSecondary)
                }
                AlongGlyphIcon(glyph = AlongGlyph.ChevronRight, tint = c.textTertiary, size = 14.dp)
            }
        }
    }
}

/** The air routes page, under the lines panel's own header: the company's routes, then the airports. */
@Composable
internal fun AirRoutesPageContent(state: AirRoutesState, region: AdvisorRailRegion?, locale: Locale) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (state.routes.isEmpty()) SectionCaption(stringResource(R.string.air_routes_empty))
        state.routes.forEach { AirRouteCard(it, locale) }
        // Decision 1734's example day, moved here from the finance panel: it flies the busiest route above.
        AirRotationCard(region = region)
        if (state.airports.isNotEmpty()) {
            SectionHeading(stringResource(R.string.air_routes_airports))
            AirportsCard(state.airports, locale)
        }
    }
}

@Composable
private fun AirRouteCard(route: AirRouteRowState, locale: Locale) {
    val c = AlongTheme.colors
    val grounded = route.yesterday is AirRouteYesterday.Grounded
    AdvisorCardSurface(accent = if (grounded) c.statusOrange else c.accentTeal) {
        SectionTitleRow(
            title = stringResource(R.string.air_routes_title_fmt, route.origin, route.destination),
            badge = if (grounded) stringResource(R.string.air_routes_grounded) else null,
            tone = StatusTone.WARNING,
        )
        SectionValueRow(
            stringResource(R.string.air_routes_flights),
            stringResource(R.string.air_routes_flights_fmt, route.departures.toInt(), route.realDepartures.toInt()),
        )
        route.aircraftSize?.let { size ->
            SectionValueRow(
                stringResource(R.string.air_routes_aircraft),
                stringResource(R.string.air_routes_aircraft_fmt, aircraftName(size), route.aircraft.toInt()),
            )
        }
        SectionValueRow(
            stringResource(R.string.air_routes_distance),
            stringResource(R.string.air_routes_distance_fmt, formatIntegerCount(route.kilometres, locale), route.flightMinutes.toInt()),
        )
        SectionValueRow(stringResource(R.string.air_routes_fare), formatCompactMoney(route.fareCents, locale))
        SectionValueRow(stringResource(R.string.air_routes_seats), formatIntegerCount(route.dailySeats, locale))
        SectionCaption(
            when (val day = route.yesterday) {
                AirRouteYesterday.NotCountedYet -> stringResource(R.string.air_routes_first_day)
                is AirRouteYesterday.Flown -> stringResource(
                    R.string.air_routes_yesterday_fmt,
                    formatIntegerCount(day.passengers, locale),
                    formatCompactMoney(day.fareCents, locale),
                    formatCompactMoney(day.costCents, locale),
                )
                is AirRouteYesterday.Grounded ->
                    stringResource(R.string.air_routes_yesterday_grounded_fmt, formatCompactMoney(day.costCents, locale))
            },
            c.textSecondary,
        )
    }
}

@Composable
private fun AirportsCard(airports: List<AirportRowState>, locale: Locale) {
    AdvisorCardSurface(accent = AlongTheme.colors.divider) {
        airports.forEach { airport ->
            SectionValueRow(
                airport.name,
                stringResource(
                    R.string.air_routes_airport_fmt,
                    airport.firstHour,
                    airport.lastHour,
                    formatIntegerCount(airport.dailyFlights, locale),
                ),
            )
        }
    }
}

/** A line's timetable at a glance, right under the card that sets its interval. */
@Composable
internal fun LineTimetableCard(state: LineTimetableState, locale: Locale) {
    AdvisorCardSurface(accent = AlongTheme.colors.divider) {
        SectionTitleRow(
            title = stringResource(R.string.line_timetable_heading),
            badge = stringResource(if (state.isRealTimetable) R.string.line_timetable_real else R.string.line_timetable_interval),
            tone = StatusTone.ON_TIME,
        )
        SectionValueRow(
            stringResource(R.string.line_timetable_now),
            stringResource(
                when (state.serviceLevel) {
                    ServiceLevelKind.PEAK -> R.string.line_timetable_peak
                    ServiceLevelKind.OFF_PEAK -> R.string.line_timetable_off_peak
                    ServiceLevelKind.LOW -> R.string.line_timetable_low
                    ServiceLevelKind.CLOSED -> R.string.line_timetable_closed
                },
            ),
        )
        state.headwayMinutes?.let {
            SectionValueRow(stringResource(R.string.line_metric_headway), stringResource(R.string.line_headway_mins_fmt, it.toInt()))
        }
        state.runsPerDay?.let {
            SectionValueRow(stringResource(R.string.line_timetable_runs), formatIntegerCount(it.toLong(), locale))
        }
        state.roundTripMinutes?.let {
            SectionValueRow(stringResource(R.string.line_timetable_round_trip), stringResource(R.string.line_timetable_minutes_fmt, it.toInt()))
        }
    }
}
