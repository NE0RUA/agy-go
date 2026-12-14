// Adapted from DSH Go (AGPL-3.0) — see THIRD_PARTY_NOTICES.md.

package io.github.kailian5922.agy_go.notify

import android.app.Notification
import android.content.Context
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Bundle
import android.os.SystemClock
import android.provider.Settings
import org.json.JSONArray
import org.json.JSONObject

/**
 * Xiaomi HyperOS Focus Notification / 超级岛 (`miui.focus.param` + `miui.focus.pics` + `miui.focus.actions`).
 *
 * Attached only when HyperOS SystemUI explicitly permits focus notifications for this package
 * (`canShowFocus`). On HyperOS 3.1+/4, standard Android 16 Live Updates ([LiveActivity]) are also
 * promoted directly into the island even without store allowlisting.
 */
object XiaomiFocus {
    const val EXTRA_PARAM = "miui.focus.param"
    const val EXTRA_PICS = "miui.focus.pics"
    const val EXTRA_ACTIONS = "miui.focus.actions"
    const val PIC_ICON = "miui.focus.pic_icon"
    const val ACTION_ALLOW_KEY = "miui.focus.action_allow"
    const val ACTION_DENY_KEY = "miui.focus.action_deny"
    const val ACTION_STOP_KEY = "miui.focus.action_stop"

    private const val PROTOCOL_SETTING = "notification_focus_protocol"
    private const val PROVIDER = "content://miui.statusbar.notification.public"
    private const val CHECK_TTL_MS = 60_000L

    /** Xiaomi Focus JSON payload cap in UTF-8 bytes. */
    const val PARAM_MAX_BYTES = 3072

    /** Island text slot fits ~4-6 concise CJK characters cleanly. */
    private const val ISLAND_CHARS = 6

    @Volatile private var checked: Pair<Long, Boolean>? = null

    fun isXiaomiDevice(): Boolean {
        val m = "${android.os.Build.MANUFACTURER} ${android.os.Build.BRAND}".lowercase()
        return m.contains("xiaomi") || m.contains("redmi") || m.contains("poco")
    }

    /** Clears the 60s cached SystemUI permission check (e.g. on Activity resume). */
    fun invalidateCache() {
        checked = null
    }

    /** Builds the `miui.focus.param` JSON template capped within [PARAM_MAX_BYTES]. */
    fun param(c: LiveContent): String {
        val word = safeTake(c.chip ?: c.title, ISLAND_CHARS)
        var title = c.title
        var text = (c.detailText?.takeIf { it.isNotEmpty() } ?: c.text)
        var includeButtons = c.kind == LiveContent.Kind.WAITING ||
            (c.kind == LiveContent.Kind.RUNNING && c.canStop)
        while (true) {
            val json = templateJson(c, word, title, text, includeButtons).toString()
            if (json.toByteArray(Charsets.UTF_8).size <= PARAM_MAX_BYTES) {
                return json
            }
            if (text.isNotEmpty()) {
                text = if (text.length <= 12) "" else safeTake(text, text.length / 2)
            } else if (title.length > 8) {
                title = safeTake(title, title.length / 2)
            } else if (includeButtons) {
                includeButtons = false
            } else {
                return json
            }
        }
    }

    private fun safeTake(value: String, maxChars: Int): String {
        if (maxChars <= 0 || value.isEmpty()) return ""
        if (value.length <= maxChars) return value
        var end = maxChars
        if (end > 0 && Character.isHighSurrogate(value[end - 1])) {
            end -= 1
        }
        return value.substring(0, end)
    }

    private fun templateJson(
        c: LiveContent,
        word: String,
        title: String,
        text: String,
        includeButtons: Boolean,
    ): JSONObject {
        val pic = JSONObject()
            .put("type", 1)
            .put("pic", PIC_ICON)

        val imageTextLeft = JSONObject()
            .put("type", 1)
            .put("picInfo", pic)
            .put("textInfo", JSONObject().put("title", word))

        val isWaiting = c.kind == LiveContent.Kind.WAITING
        val paramIsland = JSONObject()
            .put("islandProperty", 2)
            .put("islandFirstFloat", isWaiting)
            .put("bigIslandArea", JSONObject().put("imageTextInfoLeft", imageTextLeft))
            .put("smallIslandArea", JSONObject().put("picInfo", pic))

        val baseInfo = JSONObject()
            .put("type", 2)
            .put("title", title)
            .put("content", text)

        val paramV2 = JSONObject()
            .put("protocol", 1)
            .put("business", "agy_live_${c.kind.wire}")
            .put("updatable", true)
            .put("enableFloat", isWaiting)
            .put("ticker", "$word · $title")
            .put("aodTitle", word)
            .put("param_island", paramIsland)
            .put("baseInfo", baseInfo)

        if (includeButtons) {
            val buttons = JSONArray()
            if (isWaiting) {
                buttons.put(
                    JSONObject()
                        .put("type", 0)
                        .put("actionTitle", "允许一次")
                        .put("action", ACTION_ALLOW_KEY),
                )
                buttons.put(
                    JSONObject()
                        .put("type", 0)
                        .put("actionTitle", "拒绝")
                        .put("action", ACTION_DENY_KEY),
                )
            } else if (c.kind == LiveContent.Kind.RUNNING && c.canStop) {
                buttons.put(
                    JSONObject()
                        .put("type", 0)
                        .put("actionTitle", "停止")
                        .put("action", ACTION_STOP_KEY),
                )
            }
            if (buttons.length() > 0) {
                paramV2.put("textButton", buttons)
            }
        }

        return JSONObject().put("param_v2", paramV2)
    }

    /** Attaches HyperOS Focus extras to [builder] when SystemUI allows it. Call off main thread. */
    fun apply(
        context: Context,
        builder: Notification.Builder,
        c: LiveContent,
        picture: Icon,
        actions: Map<String, Notification.Action> = emptyMap(),
    ) {
        if (!allowed(context)) return
        val focusBundle = Bundle().apply {
            putString(EXTRA_PARAM, param(c))
            putBundle(EXTRA_PICS, Bundle().apply { putParcelable(PIC_ICON, picture) })
            if (actions.isNotEmpty()) {
                val actionsBundle = Bundle().apply {
                    actions.forEach { (key, act) -> putParcelable(key, act) }
                }
                putBundle(EXTRA_ACTIONS, actionsBundle)
            }
        }
        builder.addExtras(focusBundle)
    }

    /** Whether HyperOS SystemUI accepts focus notifications from this package (60s cached). */
    fun allowed(context: Context): Boolean {
        val now = SystemClock.elapsedRealtime()
        checked?.let { (at, ok) -> if (now - at < CHECK_TTL_MS) return ok }
        val ok = protocol(context) >= 1 && canShowFocus(context)
        checked = now to ok
        return ok
    }

    /** 1: HyperOS 1, 2: HyperOS 2, 3: HyperOS 3 (超级岛); 0 elsewhere. */
    fun protocol(context: Context): Int {
        if (!isXiaomiDevice()) return 0
        return runCatching {
            Settings.System.getInt(context.contentResolver, PROTOCOL_SETTING, 0)
        }.getOrDefault(0)
    }

    private fun canShowFocus(context: Context): Boolean = runCatching {
        val extras = Bundle().apply { putString("package", context.packageName) }
        context.contentResolver
            .call(Uri.parse(PROVIDER), "canShowFocus", null, extras)
            ?.getBoolean("canShowFocus", false) == true
    }.getOrDefault(false)
}
