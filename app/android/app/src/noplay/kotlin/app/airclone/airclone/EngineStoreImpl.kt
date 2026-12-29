package app.airclone.airclone

import android.app.Activity
import android.content.Context

/// A build from GitHub or F-Droid: nothing is downloaded.
class EngineStoreImpl(@Suppress("UNUSED_PARAMETER") context: Context) : EngineStore {
    override val delivers = false

    override fun install(
        series: String,
        activity: Activity?,
        progress: (Long, Long) -> Unit,
        done: (String?, Int) -> Unit,
    ) = done("unavailable", 0)

    override fun removeOthers(keep: String?) {}
}
