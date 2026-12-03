package app.usedomus.domus

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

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
        registerNotificationListenerChannel(flutterEngine)
    }

    // Leitor de notificações (notificações bancárias -> A conferir): o Dart
    // configura token/URL, abre as configurações e consulta o estado.
    private fun registerNotificationListenerChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NOTIF_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "configure" -> {
                        val url = call.argument<String>("url")
                        val token = call.argument<String>("token")
                        if (url.isNullOrBlank() || token.isNullOrBlank()) {
                            result.error("invalid_args", "url e token são obrigatórios", null)
                        } else {
                            val blocked = call.argument<List<String>>("blocked") ?: emptyList()
                            NotificationStore.configure(this, url, token, blocked)
                            NotificationSender.flushAsync(this)
                            result.success(null)
                        }
                    }
                    "setBlocked" -> {
                        NotificationStore.setBlocked(this, call.argument<List<String>>("blocked") ?: emptyList())
                        result.success(null)
                    }
                    "status" -> result.success(
                        mapOf(
                            "accessGranted" to NotificationManagerCompat.getEnabledListenerPackages(this).contains(packageName),
                            "configured" to (NotificationStore.config(this) != null),
                            "queued" to NotificationStore.queueSize(this),
                            "unauthorized" to NotificationStore.isUnauthorized(this),
                        ),
                    )
                    "openSettings" -> {
                        startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(null)
                    }
                    "flush" -> {
                        NotificationSender.flushAsync(this)
                        result.success(null)
                    }
                    "clear" -> {
                        NotificationStore.clear(this)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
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
        private const val SCREEN_CHANNEL = "app.usedomus.domus/screen"
        private const val NOTIF_CHANNEL = "app.usedomus.domus/notif_listener"
    }
}
