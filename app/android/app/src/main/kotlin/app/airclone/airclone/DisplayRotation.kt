package app.airclone.airclone

import android.content.Context
import android.hardware.display.DisplayManager
import android.os.Handler
import android.os.Looper
import android.util.SparseIntArray
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

/// The `airclone/display_rotation` stream: one event each time a screen has
/// turned, while Dart listens.
///
/// The camera plugin reads the screen's rotation only when the motion sensor
/// reports a change, which can be before the screen has turned, and then keeps
/// the old one: the preview stands sideways or upside down. The QR scanner opens
/// its camera again on these events. Flutter itself cannot see a turn from one
/// landscape to the other, so this is asked natively.
///
/// Built on the APPLICATION context and registered once for an engine: the
/// engine, and a scanner listening in it, can outlive the Activity.
class DisplayRotation(context: Context) : EventChannel.StreamHandler {

    companion object {
        const val NAME = "airclone/display_rotation"

        fun register(engine: FlutterEngine, context: Context) {
            val rotation = DisplayRotation(context)
            EventChannel(engine.dartExecutor.binaryMessenger, NAME).setStreamHandler(rotation)
            // An engine destroyed with the scanner open never sends `cancel`.
            engine.addEngineLifecycleListener(object : FlutterEngine.EngineLifecycleListener {
                override fun onPreEngineRestart() = rotation.onCancel(null)
                override fun onEngineWillDestroy() = rotation.onCancel(null)
            })
        }
    }

    private val displays =
        context.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager

    private var listener: DisplayManager.DisplayListener? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        onCancel(null)
        // Every screen is watched: without an Activity there is no telling which
        // one the app is on, and it can move to another.
        val last = SparseIntArray()
        for (display in displays.displays) last.put(display.displayId, display.rotation)
        val added = object : DisplayManager.DisplayListener {
            override fun onDisplayAdded(displayId: Int) {
                displays.getDisplay(displayId)?.let { last.put(displayId, it.rotation) }
            }

            override fun onDisplayRemoved(displayId: Int) = last.delete(displayId)

            override fun onDisplayChanged(displayId: Int) {
                val now = displays.getDisplay(displayId)?.rotation ?: return
                if (now != last.get(displayId, -1)) {
                    last.put(displayId, now)
                    events.success(now)
                }
            }
        }
        listener = added
        displays.registerDisplayListener(added, Handler(Looper.getMainLooper()))
    }

    override fun onCancel(arguments: Any?) {
        listener?.let { displays.unregisterDisplayListener(it) }
        listener = null
    }
}
