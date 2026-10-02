package me.fwahl.domus

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

// FlutterFragmentActivity (e não FlutterActivity): o BiometricPrompt do
// local_auth exige uma FragmentActivity.
class MainActivity : FlutterFragmentActivity() {
    private var screenOffReceiver: BroadcastReceiver? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Avisa o Dart quando a tela apaga/trava (ACTION_SCREEN_OFF). O ciclo
        // de vida do Flutter não distingue "tela travou" de "troquei de app",
        // e o bloqueio por digital só deve valer no primeiro caso.
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, SCREEN_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    unregisterScreenOffReceiver()
                    val receiver = object : BroadcastReceiver() {
                        override fun onReceive(context: Context?, intent: Intent?) {
                            if (intent?.action == Intent.ACTION_SCREEN_OFF) {
                                events?.success("screen_off")
                            }
                        }
                    }
                    ContextCompat.registerReceiver(
                        this@MainActivity,
                        receiver,
                        IntentFilter(Intent.ACTION_SCREEN_OFF),
                        ContextCompat.RECEIVER_NOT_EXPORTED,
                    )
                    screenOffReceiver = receiver
                }

                override fun onCancel(arguments: Any?) {
                    unregisterScreenOffReceiver()
                }
            })
    }

    override fun onDestroy() {
        unregisterScreenOffReceiver()
        super.onDestroy()
    }

    private fun unregisterScreenOffReceiver() {
        screenOffReceiver?.let {
            try {
                unregisterReceiver(it)
            } catch (_: IllegalArgumentException) {
                // já desregistrado
            }
        }
        screenOffReceiver = null
    }

    companion object {
        private const val SCREEN_CHANNEL = "me.fwahl.domus/screen"
    }
}
