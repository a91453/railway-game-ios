package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.a91453.railwaygame.Map3DTrafficDensity
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.ui.theme.AlongTheme

/** Decision 2330: the choice's name in Settings. */
internal fun trafficDensityLabel(density: Map3DTrafficDensity): Int = when (density) {
    Map3DTrafficDensity.NONE -> R.string.traffic_density_none
    Map3DTrafficDensity.SPARSE -> R.string.traffic_density_sparse
    Map3DTrafficDensity.NORMAL -> R.string.traffic_density_normal
    Map3DTrafficDensity.BUSY -> R.string.traffic_density_busy
}

/** Decision 2330: the 3D map's street traffic, one of four, in Settings' display tab. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun TrafficDensitySettingsSection(
    density: Map3DTrafficDensity,
    onChange: (Map3DTrafficDensity) -> Unit,
) {
    val c = AlongTheme.colors
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(
            text = stringResource(R.string.settings_traffic_density_heading),
            color = c.textSecondary,
            style = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp),
        )
        FlowRow(
            modifier = Modifier.fillMaxWidth().selectableGroup(),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            for (choice in Map3DTrafficDensity.entries) {
                InteractiveFilterChip(
                    label = stringResource(trafficDensityLabel(choice)),
                    selected = choice == density,
                    onClick = { onChange(choice) },
                )
            }
        }
        Text(
            text = stringResource(R.string.settings_traffic_density_sub),
            color = c.textTertiary,
            style = AlongTheme.typography.microLabel,
        )
    }
}
