package site.agrkushal.tabula

import android.annotation.SuppressLint
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/** Quick Settings tile "Add to Tabula": opens quick add and collapses the shade. */
class QuickAddTileService : TileService() {
    override fun onStartListening() {
        super.onStartListening()
        qsTile?.apply {
            label = "Add to Tabula"
            state = Tile.STATE_INACTIVE
            updateTile()
        }
    }

    override fun onClick() {
        super.onClick()
        if (isLocked) unlockAndRun { launch() } else launch()
    }

    @SuppressLint("StartActivityAndCollapseDeprecated")
    private fun launch() {
        if (Build.VERSION.SDK_INT >= 34) {
            startActivityAndCollapse(Launch.pending(this, 3, Launch.QUICK_ADD))
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(Launch.intent(this, Launch.QUICK_ADD))
        }
    }
}
