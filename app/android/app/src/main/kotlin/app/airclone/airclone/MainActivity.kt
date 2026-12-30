package app.airclone.airclone

import android.content.Context
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.View
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        /// The engine of an Activity that Android took down while the app was not
        /// done, waiting for the next one: the transfers and the open tabs live
        /// in it. Main thread only, like everything here.
        private var kept: FlutterEngine? = null
        private var keptNative: NativeChannel? = null

        /// Whether the clock and icons in the status bar, and the navigation
        /// bar, were dark. A kept engine told the old window and will not say
        /// it again, so the next window would have white icons on a light bar.
        private var keptDarkIcons: Pair<Boolean, Boolean>? = null

        /// Whether the app took Back itself (a sheet or a folder was open). A
        /// kept engine told the old Activity and says it again only when it
        /// changes, so Back would leave the app from the next one.
        private var keptHandlesBack = false
        private var alive = 0

        /// The transfers are over. Without an Activity nobody needs the engine.
        fun transfersEnded() {
            // Never from inside a call that is still executing on this engine.
            Handler(Looper.getMainLooper()).post {
                if (TransferService.wanted) return@post
                val engine = kept ?: return@post
                kept = null
                keptNative?.dispose()
                keptNative = null
                engine.destroy()
                endLeftoverEngines()
            }
        }

        private val ENGINE = Regex("/librclone(_[0-9]+)?\\.so$")

        /// End rclone processes whose app engine is gone. Nothing can list or
        /// stop what they still do. A background run has one of its own, which
        /// is left alone.
        private fun endLeftoverEngines() {
            if (alive > 0 || DueTasksWorker.running) return
            val own = android.os.Process.myPid()
            for (dir in File("/proc").listFiles() ?: return) {
                val pid = dir.name.toIntOrNull() ?: continue
                if (pid == own) continue
                try {
                    val args = File(dir, "cmdline").readText().split('\u0000')
                    // librclone.so, or an older one as librclone_175.so.
                    if (ENGINE.containsMatchIn(args[0]) && args.getOrNull(1) == "rcd") {
                        android.os.Process.killProcess(pid)
                    }
                } catch (_: Exception) {
                    // Gone by now, or not ours to read.
                }
            }
        }
    }

    private var native: NativeChannel? = null
    private var keeping = false

    /// Whether the engine is one an earlier Activity configured.
    private var reused = false
    private var handlesBack = false

    override fun onCreate(savedInstanceState: Bundle?) {
        if (kept == null) endLeftoverEngines()
        alive++
        super.onCreate(savedInstanceState)
        // Android draws a frame around whatever has the keyboard, which here
        // is the whole window. The app shows the focus itself.
        findViewById<View>(FLUTTER_VIEW_ID)?.defaultFocusHighlightEnabled = false
        keptDarkIcons?.let { (status, navigation) ->
            val bars = WindowInsetsControllerCompat(window, window.decorView)
            bars.isAppearanceLightStatusBars = status
            bars.isAppearanceLightNavigationBars = navigation
        }
        keptDarkIcons = null
        if (reused && keptHandlesBack) setFrameworkHandlesBack(true)
    }

    override fun setFrameworkHandlesBack(frameworkHandlesBack: Boolean) {
        handlesBack = frameworkHandlesBack
        super.setFrameworkHandlesBack(frameworkHandlesBack)
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine? {
        val engine = kept
        kept = null
        keptNative?.dispose()
        keptNative = null
        reused = engine != null
        return engine
    }

    override fun onDestroy() {
        alive--
        val engine = flutterEngine
        // Swiped away while files are on their way, or only restarted by the
        // system for a change it does not let an app handle.
        keeping = engine != null && alive == 0 &&
            (isChangingConfigurations || TransferService.wanted)
        native?.dispose()
        native = null
        if (keeping) {
            keptHandlesBack = handlesBack
            val bars = WindowInsetsControllerCompat(window, window.decorView)
            keptDarkIcons =
                bars.isAppearanceLightStatusBars to bars.isAppearanceLightNavigationBars
        }
        super.onDestroy()
        if (keeping && engine != null) {
            kept = engine
            // The old handler would hold on to this Activity.
            keptNative = NativeChannel.register(
                engine.dartExecutor.binaryMessenger,
                applicationContext,
            )
        }
    }

    override fun shouldDestroyEngineWithHost(): Boolean = !keeping

    /// Leaving the app with Back. That would end this Activity, and with it the
    /// only place that can show and stop the transfers.
    override fun popSystemNavigator(): Boolean =
        TransferService.wanted && moveTaskToBack(true)

    // The `airclone/native` handler lives in NativeChannel.kt and is built on
    // the APPLICATION context, not this Activity: a WorkManager worker registers
    // the same handler on its own headless engine (DueTasksWorker.kt), where
    // there is no Activity at all. This Activity only lends itself for the few
    // calls that genuinely need one (permission prompts, choosers), and adds the
    // WorkManager channel, which only a foreground engine should ever hold.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        native = NativeChannel.register(messenger, applicationContext) { this }
        // Once for each engine: a second handler would not get the `listen`
        // Dart has already sent, nor could its `cancel` reach the first.
        if (!reused) DisplayRotation.register(flutterEngine, applicationContext)
        WorkChannel.register(messenger, applicationContext)
    }
}
