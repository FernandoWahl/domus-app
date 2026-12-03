package app.usedomus.domus

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/**
 * Estado do leitor de notificações, em SharedPreferences (o serviço roda com o
 * app fechado, sem Dart): endereço da função + token do aparelho, apps
 * bloqueados e a fila de avisos ainda não enviados.
 */
object NotificationStore {
    private const val PREFS = "bank_notification_listener"
    private const val KEY_URL = "url"
    private const val KEY_TOKEN = "token"
    private const val KEY_BLOCKED = "blocked"
    private const val KEY_QUEUE = "queue"
    private const val KEY_RECENT = "recent"
    private const val KEY_UNAUTHORIZED = "unauthorized"

    const val MAX_QUEUE = 200
    private const val MAX_RECENT = 50

    private val lock = Any()

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    data class Config(val url: String, val token: String)

    fun config(context: Context): Config? {
        val p = prefs(context)
        val url = p.getString(KEY_URL, null)
        val token = p.getString(KEY_TOKEN, null)
        return if (url.isNullOrBlank() || token.isNullOrBlank()) null else Config(url, token)
    }

    fun configure(context: Context, url: String, token: String, blocked: List<String>) {
        synchronized(lock) {
            prefs(context).edit()
                .putString(KEY_URL, url)
                .putString(KEY_TOKEN, token)
                .putStringSet(KEY_BLOCKED, blocked.toSet())
                .putBoolean(KEY_UNAUTHORIZED, false)
                .apply()
        }
    }

    fun setBlocked(context: Context, blocked: List<String>) {
        prefs(context).edit().putStringSet(KEY_BLOCKED, blocked.toSet()).apply()
    }

    fun isBlocked(context: Context, packageName: String): Boolean =
        prefs(context).getStringSet(KEY_BLOCKED, emptySet())?.contains(packageName) == true

    /** Desliga tudo: token, bloqueados e fila (logout / revogação). */
    fun clear(context: Context) {
        synchronized(lock) { prefs(context).edit().clear().apply() }
    }

    fun markUnauthorized(context: Context) {
        prefs(context).edit().putBoolean(KEY_UNAUTHORIZED, true).apply()
    }

    fun isUnauthorized(context: Context): Boolean = prefs(context).getBoolean(KEY_UNAUTHORIZED, false)

    fun queueSize(context: Context): Int = synchronized(lock) { readQueue(context).length() }

    /** Entra na fila, a menos que o mesmo aviso (app+hora+texto) já tenha entrado há pouco. */
    fun enqueue(context: Context, item: JSONObject, dedupeKey: String): Boolean = synchronized(lock) {
        val p = prefs(context)
        val recent = JSONArray(p.getString(KEY_RECENT, "[]"))
        for (i in 0 until recent.length()) if (recent.getString(i) == dedupeKey) return false
        recent.put(dedupeKey)
        val trimmedRecent = JSONArray()
        for (i in maxOf(0, recent.length() - MAX_RECENT) until recent.length()) trimmedRecent.put(recent.getString(i))

        val queue = readQueue(context)
        queue.put(item)
        val trimmed = JSONArray()
        // Fila cheia: descarta os mais antigos.
        for (i in maxOf(0, queue.length() - MAX_QUEUE) until queue.length()) trimmed.put(queue.getJSONObject(i))
        p.edit().putString(KEY_QUEUE, trimmed.toString()).putString(KEY_RECENT, trimmedRecent.toString()).apply()
        true
    }

    fun peek(context: Context): JSONObject? = synchronized(lock) {
        val queue = readQueue(context)
        if (queue.length() == 0) null else queue.getJSONObject(0)
    }

    fun pop(context: Context) {
        synchronized(lock) {
            val queue = readQueue(context)
            val rest = JSONArray()
            for (i in 1 until queue.length()) rest.put(queue.getJSONObject(i))
            prefs(context).edit().putString(KEY_QUEUE, rest.toString()).apply()
        }
    }

    private fun readQueue(context: Context): JSONArray =
        try {
            JSONArray(prefs(context).getString(KEY_QUEUE, "[]"))
        } catch (_: Exception) {
            JSONArray()
        }
}
