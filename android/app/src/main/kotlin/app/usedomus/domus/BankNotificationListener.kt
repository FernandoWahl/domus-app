package app.usedomus.domus

import android.app.Notification
import android.content.pm.PackageManager
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONObject

/**
 * Lê as notificações do aparelho e guarda na fila as que trazem valor em R$
 * (compra, Pix, boleto...). Quem interpreta é o servidor. Só funciona depois
 * que a pessoa libera "Acesso às notificações" para o Domus nas configurações
 * do Android e liga o recurso no app (token configurado).
 */
class BankNotificationListener : NotificationListenerService() {

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        sbn ?: return
        try {
            handle(sbn)
        } catch (_: Exception) {
            // Nunca derrubar o serviço por causa de uma notificação estranha.
        }
    }

    private fun handle(sbn: StatusBarNotification) {
        if (NotificationStore.config(this) == null) return
        if (sbn.packageName == packageName) return
        if (NotificationStore.isBlocked(this, sbn.packageName)) return

        val notification = sbn.notification ?: return
        if (notification.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
        if (notification.flags and Notification.FLAG_ONGOING_EVENT != 0) return

        val extras = notification.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()
        val text = (extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
            ?: extras.getCharSequence(Notification.EXTRA_TEXT))?.toString().orEmpty()
        val combined = "$title $text".replace(' ', ' ')
        if (!combined.contains("R$")) return

        val item = JSONObject()
            .put("package", sbn.packageName)
            .put("appLabel", appLabel(sbn.packageName))
            .put("title", title.replace(' ', ' '))
            .put("text", text.replace(' ', ' '))
            // Hora em que a notificação chegou ao aparelho (base das datas do lançamento).
            .put("postedAt", sbn.postTime)

        val key = "${sbn.packageName}|${sbn.postTime}|${combined.trim()}"
        if (NotificationStore.enqueue(this, item, key)) NotificationSender.flushAsync(this)
    }

    private fun appLabel(pkg: String): String =
        try {
            packageManager.getApplicationLabel(packageManager.getApplicationInfo(pkg, 0)).toString()
        } catch (_: PackageManager.NameNotFoundException) {
            pkg
        }

    // Ao conectar (ligar o recurso, reiniciar o serviço), também lê o que já está na
    // barra, com a hora original de cada aviso. Reenvio é inofensivo: o servidor
    // deduplica pelo mesmo app+hora+texto. Depois tenta esvaziar a fila.
    override fun onListenerConnected() {
        try {
            activeNotifications?.take(MAX_ACTIVE)?.forEach { onNotificationPosted(it) }
        } catch (_: Exception) {
            // Sem acesso às ativas, segue só com as novas.
        }
        NotificationSender.flushAsync(this)
    }

    private companion object {
        const val MAX_ACTIVE = 50
    }
}
