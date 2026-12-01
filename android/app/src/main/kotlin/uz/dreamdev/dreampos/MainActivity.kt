package uz.dreamdev.dreampos

import android.content.Intent
import android.media.AudioManager
import android.media.ToneGenerator
import android.net.Uri
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * DreamPOS device channel `uz.dreamdev.dreampos/device` (Dart side:
 * lib/core/hardware/camera/device_channel.dart). App code, not a package
 * (docs/MOBILE.md).
 *
 * - `beep`: short confirmation tone after an accepted camera scan.
 * - `openAppSettings`: the app's system settings page (camera permission
 *   denied permanently).
 */
class MainActivity : FlutterActivity() {
    private var tone: ToneGenerator? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "beep" -> {
                        beep()
                        result.success(null)
                    }
                    "openAppSettings" -> {
                        val intent = Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.fromParts("package", packageName, null),
                        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        result.success(
                            try {
                                startActivity(intent)
                                true
                            } catch (e: Exception) {
                                false
                            },
                        )
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun beep() {
        try {
            val t = tone ?: ToneGenerator(AudioManager.STREAM_NOTIFICATION, 80).also { tone = it }
            t.startTone(ToneGenerator.TONE_PROP_BEEP, 120)
        } catch (e: RuntimeException) {
            // No audio route (or too many ToneGenerators): the haptic is enough.
            tone = null
        }
    }

    override fun onDestroy() {
        tone?.release()
        tone = null
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL = "uz.dreamdev.dreampos/device"
    }
}
