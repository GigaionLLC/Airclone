package app.airclone.airclone

import android.app.Activity

/// Where an older rclone engine comes from when it is not inside the app.
/// Only the Google Play bundle has a real one (src/play); every other build has
/// the empty one (src/noplay) and no Play library.
interface EngineStore {
    /// Whether engines can be downloaded here.
    val delivers: Boolean

    /// Downloads and installs the module of [series] ("175"). [progress] is
    /// bytes so far and in all. [done] gets null on success, otherwise one of
    /// "network", "space", "cancelled", "unavailable" or "failed", and the
    /// store's own number. All calls on the main thread.
    fun install(
        series: String,
        activity: Activity?,
        progress: (Long, Long) -> Unit,
        done: (String?, Int) -> Unit,
    )

    /// Lets the store remove every engine module except [keep]'s.
    fun removeOthers(keep: String?)
}
