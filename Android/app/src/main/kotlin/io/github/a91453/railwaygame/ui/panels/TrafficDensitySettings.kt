package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.a91453.railwaygame.Map3DTrafficDensity
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.ui.components.AlongSegmentedControl
import io.github.a91453.railwaygame.ui.theme.AlongTheme

/** Decision 2330: the choice's name in Settings. */
internal fun trafficDensityLabel(density: Map3DTrafficDensity): Int = when (density) {
    Map3DTrafficDensity.NONE -> R.string.traffic_density_none
    Map3DTrafficDensity.SPARSE -> R.string.traffic_density_sparse
    Map3DTrafficDensity.NORMAL -> R.string.traffic_density_normal
    Map3DTrafficDensity.BUSY -> R.string.traffic_density_busy
}

/** Decision 2330: the 3D map's street traffic, one of four, in Settings' display tab. */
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
        AlongSegmentedControl(
            labels = Map3DTrafficDensity.entries.map { stringResource(trafficDensityLabel(it)) },
            selectedIndex = density.ordinal,
            onSelect = { onChange(Map3DTrafficDensity.entries[it]) },
        )
        Text(
            text = stringResource(R.string.settings_traffic_density_sub),
            color = c.textTertiary,
            style = AlongTheme.typography.microLabel,
        )
    }
}
