package app.usedomus.domus

import android.content.Context
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Envia a fila de notificações para a edge function bank-notification-intake,
 * um aviso por vez e em ordem. Sucesso (ou erro definitivo do aviso) tira da
 * fila; erro de rede, 429 e 5xx param e deixam para a próxima tentativa; 401
 * (aparelho revogado) para e marca o estado para o app desligar o recurso.
 * Nunca registra o conteúdo dos avisos no log.
 */
object NotificationSender {
    private val executor = Executors.newSingleThreadExecutor()
    private val running = AtomicBoolean(false)

    fun flushAsync(context: Context) {
        val appContext = context.applicationContext
        if (!running.compareAndSet(false, true)) return
        executor.execute {
            try {
                flush(appContext)
            } finally {
                running.set(false)
            }
        }
    }

    private fun flush(context: Context) {
        val config = NotificationStore.config(context) ?: return
        while (true) {
            val item = NotificationStore.peek(context) ?: return
            when (post(config, item.toString())) {
                Outcome.DONE -> NotificationStore.pop(context)
                Outcome.RETRY_LATER -> return
                Outcome.UNAUTHORIZED -> {
                    NotificationStore.markUnauthorized(context)
                    return
                }
            }
        }
    }

    private enum class Outcome { DONE, RETRY_LATER, UNAUTHORIZED }

    private fun post(config: NotificationStore.Config, body: String): Outcome {
        val connection = try {
            URL(config.url).openConnection() as HttpURLConnection
        } catch (_: Exception) {
            return Outcome.RETRY_LATER
        }
        return try {
            connection.requestMethod = "POST"
            connection.connectTimeout = 10_000
            connection.readTimeout = 15_000
            connection.doOutput = true
            connection.setRequestProperty("Content-Type", "application/json; charset=utf-8")
            connection.setRequestProperty("Authorization", "Bearer ${config.token}")
            connection.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            when (val code = connection.responseCode) {
                in 200..299 -> Outcome.DONE
                401 -> Outcome.UNAUTHORIZED
                // 400/413: aviso malformado ou grande demais — reenviar não adianta.
                400, 413 -> Outcome.DONE
                else -> if (code == 429 || code >= 500) Outcome.RETRY_LATER else Outcome.DONE
            }
        } catch (_: IOException) {
            Outcome.RETRY_LATER
        } finally {
            connection.disconnect()
        }
    }
}
