package app.airclone.airclone

import android.app.Activity
import android.content.Context
import com.google.android.play.core.splitinstall.SplitInstallException
import com.google.android.play.core.splitinstall.SplitInstallManagerFactory
import com.google.android.play.core.splitinstall.SplitInstallRequest
import com.google.android.play.core.splitinstall.SplitInstallSessionState
import com.google.android.play.core.splitinstall.SplitInstallStateUpdatedListener
import com.google.android.play.core.splitinstall.model.SplitInstallErrorCode
import com.google.android.play.core.splitinstall.model.SplitInstallSessionStatus

/// Google Play: one on-demand module per older engine, named engine<series>.
class EngineStoreImpl(context: Context) : EngineStore {
    private val manager = SplitInstallManagerFactory.create(context)

    override val delivers = true

    override fun install(
        series: String,
        activity: Activity?,
        progress: (Long, Long) -> Unit,
        done: (String?, Int) -> Unit,
    ) {
        val module = "engine$series"
        if (module in manager.installedModules) return done(null, 0)
        var session = 0
        var over = false
        // The listener can hear of the session before the request has
        // returned its id, so it goes by the module's name.
        lateinit var listener: SplitInstallStateUpdatedListener
        fun end(why: String?, code: Int) {
            if (over) return
            over = true
            manager.unregisterListener(listener)
            done(why, code)
        }
        listener = SplitInstallStateUpdatedListener { state: SplitInstallSessionState ->
            if (module !in state.moduleNames()) return@SplitInstallStateUpdatedListener
            session = state.sessionId()
            when (state.status()) {
                SplitInstallSessionStatus.DOWNLOADING ->
                    progress(state.bytesDownloaded(), state.totalBytesToDownload())
                SplitInstallSessionStatus.INSTALLED -> end(null, 0)
                SplitInstallSessionStatus.FAILED ->
                    end(reason(state.errorCode()), state.errorCode())
                SplitInstallSessionStatus.CANCELED -> end("cancelled", 0)
                SplitInstallSessionStatus.REQUIRES_USER_CONFIRMATION -> {
                    if (activity == null ||
                        !manager.startConfirmationDialogForResult(state, activity, 4173)
                    ) {
                        manager.cancelInstall(session)
                        end("cancelled", 0)
                    }
                }
            }
        }
        manager.registerListener(listener)
        manager.startInstall(SplitInstallRequest.newBuilder().addModule(module).build())
            .addOnSuccessListener { id ->
                session = id
                // 0: the module was there already.
                if (id == 0) end(null, 0)
            }
            .addOnFailureListener { e ->
                val code = (e as? SplitInstallException)?.errorCode ?: 0
                end(reason(code), code)
            }
    }

    private fun reason(code: Int): String = when (code) {
        SplitInstallErrorCode.NETWORK_ERROR -> "network"
        SplitInstallErrorCode.INSUFFICIENT_STORAGE -> "space"
        SplitInstallErrorCode.API_NOT_AVAILABLE,
        SplitInstallErrorCode.MODULE_UNAVAILABLE,
        SplitInstallErrorCode.PLAY_STORE_NOT_FOUND,
        SplitInstallErrorCode.APP_NOT_OWNED -> "unavailable"
        else -> "failed"
    }

    override fun removeOthers(keep: String?) {
        val gone = manager.installedModules.filter {
            it.startsWith("engine") && it != "engine$keep"
        }
        // Removed later, when the app is not in use.
        if (gone.isNotEmpty()) manager.deferredUninstall(gone)
    }
}
