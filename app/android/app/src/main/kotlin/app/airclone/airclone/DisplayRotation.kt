package app.airclone.airclone

import android.app.Activity
import android.content.Context
import android.hardware.display.DisplayManager
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

/// The `airclone/display_rotation` stream: one event each time the screen of
/// [activity] has turned, while Dart listens.
///
/// The camera plugin reads the screen's rotation only when the motion sensor
/// reports a change, which can be before the screen has turned, and then keeps
/// the old one: the preview stands sideways or upside down. The QR scanner opens
/// its camera again on these events. Flutter itself cannot see a turn from one
/// landscape to the other, so this is asked natively.
class DisplayRotation(private val activity: Activity) : EventChannel.StreamHandler {

    companion object {
        const val NAME = "airclone/display_rotation"
    }

    private var listener: DisplayManager.DisplayListener? = null

    private fun displays() =
        activity.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager

    // The Activity's display. Context.display needs API 30; we support 26.
    @Suppress("DEPRECATION")
    private fun rotation() = activity.windowManager.defaultDisplay.rotation

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        onCancel(null)
        var last = rotation()
        val added = object : DisplayManager.DisplayListener {
            override fun onDisplayAdded(displayId: Int) {}
            override fun onDisplayRemoved(displayId: Int) {}
            override fun onDisplayChanged(displayId: Int) {
                val now = rotation()
                if (now != last) {
                    last = now
                    events.success(now)
                }
            }
        }
        listener = added
        displays().registerDisplayListener(added, Handler(Looper.getMainLooper()))
    }

    override fun onCancel(arguments: Any?) {
        listener?.let { displays().unregisterDisplayListener(it) }
        listener = null
    }
}
