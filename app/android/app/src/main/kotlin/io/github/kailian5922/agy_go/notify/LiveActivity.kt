// Adapted from DSH Go (AGPL-3.0) — see THIRD_PARTY_NOTICES.md.

package io.github.kailian5922.agy_go.notify

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.RemoteInput
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import io.flutter.plugin.common.EventChannel
import io.github.kailian5922.agy_go.MainActivity
import io.github.kailian5922.agy_go.R

/**
 * Native Android Live Activity / capsule notification controller (channel [CHANNEL], id [ID]).
 *
 * Mirrors DSH Go's LiveActivity:
 * - Requests Android 16+ Live Update promotion ([EXTRA_REQUEST_PROMOTED_ONGOING],
 *   `Notification.ProgressStyle`, `setShortCriticalText`, `setUsesChronometer`).
 * - HyperOS 3.1+ (超级岛), ColorOS 16 / OPPO / OnePlus / realme (流体云), MagicOS 10 (灵动胶囊),
 *   and Pixel Android 16 QPR1+ draw promoted ongoing notifications as status-bar capsules / islands.
 * - Attaches Xiaomi HyperOS Focus template ([XiaomiFocus]) where SystemUI permits it.
 * - Runs all updates off the main thread on a dedicated [HandlerThread], rate-limited to
 *   [MIN_GAP_MS] so `NotificationManager` never drops rapid streaming bursts, refreshed every
 *   [REFRESH_MS], and guarded by [TIMEOUT_MS] / [ENDING_TIMEOUT_MS] so a killed process never
 *   leaves stale status behind.
 */
object LiveActivity {
    const val CHANNEL = "agy-live"
    const val ID = 3083

    /** `Notification.EXTRA_REQUEST_PROMOTED_ONGOING` (Android 16 / SDK 36.1). */
    const val EXTRA_REQUEST_PROMOTED_ONGOING = "android.requestPromotedOngoing"

    private const val PREFS = "agy_live"
    private const val K_ENABLED = "enabled"
    private const val DEFAULT_ACCENT = 0xFF3E63DD.toInt()
    private const val MIN_GAP_MS = 600L
    private const val REFRESH_MS = 4 * 60_000L
    private const val TIMEOUT_MS = 10 * 60_000L
    private const val ENDING_TIMEOUT_MS = 15_000L
    private const val REQ_APPROVE = 3084
    private const val REQ_DENY = 3085
    private const val REQ_STOP = 3086
    private const val REQ_REPLY = 3087
    private const val MAX_PENDING_ACTIONS = 16

    private val handler: Handler by lazy {
        Handler(HandlerThread("agy-live").apply { start() }.looper)
    }
    private val mainHandler = Handler(Looper.getMainLooper())
    private val actionLock = Any()
    private val pendingActions = ArrayDeque<Map<String, Any?>>()
    private var actionSink: EventChannel.EventSink? = null

    @Volatile private var app: Context? = null
    @Volatile private var current: LiveContent? = null
    @Volatile private var enabledCache: Boolean? = null

    // Accessed on live handler thread only.
    private var shown: LiveContent? = null
    private var lastAlertSignature: String? = null
    /** True at startup so any stale capsule left by an earlier process is cancelled cleanly. */
    private var posted = true
    private var postedAt = 0L

    private val applyNow = Runnable { apply() }
    private val repost = Runnable {
        shown = null
        apply()
    }

    /** Updates the active capsule state from Flutter (null clears the capsule). */
    fun update(context: Context, enabled: Boolean, content: LiveContent?) {
        val ctx = attach(context)
        val prevEnabled = enabledCache
        enabledCache = enabled
        current = content
        if (prevEnabled != enabled) {
            handler.post {
                val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                if (prefs.getBoolean(K_ENABLED, true) != enabled) {
                    prefs.edit().putBoolean(K_ENABLED, enabled).apply()
                }
            }
        }
        refresh(ctx)
    }

    /** Re-evaluates and posts/cancels on the background thread within [MIN_GAP_MS]. */
    fun refresh(context: Context, invalidateFocusCache: Boolean = false) {
        attach(context)
        if (invalidateFocusCache) {
            XiaomiFocus.invalidateCache()
        }
        handler.post {
            handler.removeCallbacks(applyNow)
            val wait = (postedAt + MIN_GAP_MS - SystemClock.elapsedRealtime()).coerceAtLeast(0L)
            if (wait == 0L) {
                apply()
            } else {
                handler.postDelayed(applyNow, wait)
            }
        }
    }

    fun setActionSink(sink: EventChannel.EventSink?) {
        val buffered: List<Map<String, Any?>>
        synchronized(actionLock) {
            actionSink = sink
            if (sink == null || pendingActions.isEmpty()) return
            buffered = pendingActions.toList()
            pendingActions.clear()
        }
        mainHandler.post {
            val active = synchronized(actionLock) { actionSink } ?: return@post
            for (item in buffered) {
                runCatching { active.success(item) }
            }
        }
    }

    fun dispatchAction(payload: Map<String, Any?>) {
        val sinkSnapshot: EventChannel.EventSink?
        synchronized(actionLock) {
            sinkSnapshot = actionSink
            if (sinkSnapshot == null) {
                while (pendingActions.size >= MAX_PENDING_ACTIONS) {
                    pendingActions.removeFirst()
                }
                pendingActions.addLast(payload)
                return
            }
        }
        mainHandler.post {
            val active = synchronized(actionLock) { actionSink }
            if (active != null) {
                runCatching { active.success(payload) }
            } else {
                synchronized(actionLock) {
                    if (pendingActions.size < MAX_PENDING_ACTIONS) {
                        pendingActions.addLast(payload)
                    }
                }
            }
        }
    }

    fun postActionReceipt(
        context: Context,
        title: String,
        text: String,
        chip: String,
        kind: LiveContent.Kind,
        timeoutMs: Long = 5_000L,
    ) {
        val ctx = attach(context)
        val receipt = LiveContent(
            kind = kind,
            title = title,
            text = text,
            chip = chip,
            publicText = "AGY Go $chip",
            timeoutMs = timeoutMs,
        )
        handler.post {
            handler.removeCallbacks(repost)
            runCatching {
                post(ctx, receipt)
                posted = true
                shown = receipt
                lastAlertSignature = null
                postedAt = SystemClock.elapsedRealtime()
            }
        }
    }

    /**
     * Posts a 10-second live capsule preview immediately so the user can verify status-bar
     * capsule / island rendering from Settings. Call off the main thread.
     */
    fun postPreview(context: Context, accentColor: Int?): Boolean {
        val ctx = attach(context)
        XiaomiFocus.invalidateCache()
        if (!canPromote(ctx) && !XiaomiFocus.allowed(ctx)) {
            return false
        }
        val preview = LiveContent(
            kind = LiveContent.Kind.RUNNING,
            title = "AGY Go 实时活动测试",
            text = "正在验证状态栏胶囊 / 灵动岛显示效果",
            chip = "测试中",
            publicText = "AGY Go 实时活动测试",
            sinceMs = System.currentTimeMillis(),
            accentColor = accentColor,
            timeoutMs = 10_000L,
            canStop = true,
            canReply = true,
            replyHint = "输入指令快速测试回复…",
        )
        val latch = java.util.concurrent.CountDownLatch(1)
        val result = java.util.concurrent.atomic.AtomicBoolean(false)
        handler.post {
            try {
                handler.removeCallbacks(repost)
                post(ctx, preview)
                posted = true
                shown = preview
                lastAlertSignature = null
                postedAt = SystemClock.elapsedRealtime()
                result.set(true)
            } catch (_: Throwable) {
                result.set(false)
            } finally {
                latch.countDown()
            }
        }
        latch.await(3, java.util.concurrent.TimeUnit.SECONDS)
        return result.get()
    }

    /**
     * Posts a 30-second interactive authorization card (`Kind.WAITING`) so the user can test
     * expanding HyperOS Super Island / Live Updates to inspect authorization details, tap
     * 「允许一次 / 拒绝」, or send a direct inline [RemoteInput] quick reply. Call off main thread.
     */
    fun postApprovalPreview(context: Context, accentColor: Int?): Boolean {
        val ctx = attach(context)
        XiaomiFocus.invalidateCache()
        val enabledNotifs = runCatching { nm(ctx).areNotificationsEnabled() }.getOrDefault(false)
        if (!enabledNotifs && !canPromote(ctx) && !XiaomiFocus.allowed(ctx)) {
            return false
        }
        val preview = LiveContent(
            kind = LiveContent.Kind.WAITING,
            title = "等待授权确认（测试）",
            text = "执行命令 · git status && ls -la",
            chip = "待授权",
            publicText = "AGY Go 等待你确认授权",
            accentColor = accentColor,
            timeoutMs = 30_000L,
            detailText = "工具请求：run_command\n命令：git status && ls -la\n工作区：/root/workspace/agy-go-opt\n\n可直接在超级岛 / 通知卡片点击「允许一次」或「拒绝」，或通过「回复」发送补充指令。",
            approvalKind = "preview_approval",
            requestId = "preview-1",
            canReply = true,
            replyHint = "输入测试回复或追加说明…",
        )
        val latch = java.util.concurrent.CountDownLatch(1)
        val result = java.util.concurrent.atomic.AtomicBoolean(false)
        handler.post {
            try {
                handler.removeCallbacks(repost)
                lastAlertSignature = null
                post(ctx, preview)
                posted = true
                shown = preview
                postedAt = SystemClock.elapsedRealtime()
                result.set(true)
            } catch (_: Throwable) {
                result.set(false)
            } finally {
                latch.countDown()
            }
        }
        latch.await(3, java.util.concurrent.TimeUnit.SECONDS)
        return result.get()
    }

    /**
     * Queries device Live Update & HyperOS Focus capability.
     * Call off the main thread (performs a binder call into SystemUI on HyperOS).
     */
    fun status(context: Context): Map<String, Any?> {
        val ctx = attach(context)
        XiaomiFocus.invalidateCache()
        val nm = nm(ctx)
        val canPost = canPromote(ctx)
        val page = Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA &&
            settingsIntent(ctx).resolveActivity(ctx.packageManager) != null
        val xiaomi = XiaomiFocus.allowed(ctx)
        val notificationsEnabled = runCatching { nm.areNotificationsEnabled() }.getOrDefault(true)
        val channelImportance = runCatching {
            nm.getNotificationChannel(CHANNEL)?.importance ?: NotificationManager.IMPORTANCE_DEFAULT
        }.getOrDefault(NotificationManager.IMPORTANCE_DEFAULT)
        return mapOf(
            "supported" to (canPost || page || xiaomi),
            "allowed" to (canPost || xiaomi),
            "settings" to page,
            "xiaomiFocus" to xiaomi,
            "notificationsEnabled" to notificationsEnabled,
            "channelOpen" to (channelImportance > NotificationManager.IMPORTANCE_MIN),
            "islandVendor" to isIslandVendor(),
            "sdk" to Build.VERSION.SDK_INT,
        )
    }

    /** System page hosting this app's 「实时活动 / 在流体云中显示」 switch (Android 16+). */
    @SuppressLint("InlinedApi")
    fun settingsIntent(context: Context): Intent =
        Intent(Settings.ACTION_APP_NOTIFICATION_PROMOTION_SETTINGS)
            .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)

    fun appNotificationSettingsIntent(context: Context): Intent =
        Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
            .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)

    private fun isIslandVendor(): Boolean {
        val v = "${Build.MANUFACTURER} ${Build.BRAND}".lowercase()
        return v.contains("xiaomi") || v.contains("redmi") || v.contains("poco") ||
            v.contains("oppo") || v.contains("oneplus") || v.contains("realme") ||
            v.contains("honor")
    }

    private fun attach(context: Context): Context = context.applicationContext.also { app = it }

    private fun enabled(ctx: Context): Boolean =
        enabledCache ?: ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getBoolean(K_ENABLED, true)
            .also { enabledCache = it }

    private fun canPromote(ctx: Context): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA &&
            runCatching { nm(ctx).canPostPromotedNotifications() }.getOrDefault(false)

    private fun nm(ctx: Context): NotificationManager =
        ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun apply() {
        val ctx = app ?: return
        val content = if (enabled(ctx) && (canPromote(ctx) || XiaomiFocus.allowed(ctx))) {
            current
        } else {
            null
        }
        if (content == null) {
            handler.removeCallbacks(repost)
            if (posted) {
                runCatching { nm(ctx).cancel(ID) }
            }
            posted = false
            shown = null
            lastAlertSignature = null
            return
        }
        if (content == shown) return
        runCatching { post(ctx, content) }.onFailure { return }
        posted = true
        shown = content
        postedAt = SystemClock.elapsedRealtime()
        handler.removeCallbacks(repost)
        if (!content.ending && content.timeoutMs == null) {
            handler.postDelayed(repost, REFRESH_MS)
        }
    }

    private fun post(ctx: Context, c: LiveContent) {
        val nm = nm(ctx)
        ensureChannel(nm)
        val color = c.accentColor ?: DEFAULT_ACCENT
        val timeout = c.timeoutMs ?: if (c.ending) ENDING_TIMEOUT_MS else TIMEOUT_MS

        val waitingSignature = if (c.kind == LiveContent.Kind.WAITING) {
            "${c.approvalKind.orEmpty()}|${c.requestId.orEmpty()}|${c.text}"
        } else {
            null
        }
        val isNewWaiting = waitingSignature != null && waitingSignature != lastAlertSignature
        lastAlertSignature = waitingSignature

        val expandedBody = c.detailText?.takeIf { it.isNotEmpty() } ?: c.text

        val builder = Notification.Builder(ctx, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_agy)
            .setColor(color)
            .setContentTitle(c.title)
            .setContentText(c.text.ifEmpty { null })
            .setOngoing(true)
            .setOnlyAlertOnce(!isNewWaiting)
            .setCategory(if (c.busy) Notification.CATEGORY_PROGRESS else Notification.CATEGORY_STATUS)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(publicVersion(ctx, c, color))
            .setContentIntent(openIntent(ctx, c.sessionId))
            .setTimeoutAfter(timeout)
            .addExtras(Bundle().apply { putBoolean(EXTRA_REQUEST_PROMOTED_ONGOING, true) })

        val since = c.sinceMs
        if (since != null && !c.ending) {
            builder.setWhen(since).setShowWhen(true).setUsesChronometer(true)
        } else {
            builder.setShowWhen(false)
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA) {
            builder.setStyle(
                if (c.busy) {
                    Notification.ProgressStyle()
                        .setProgressSegments(
                            listOf(Notification.ProgressStyle.Segment(1).setColor(color)),
                        )
                        .setProgressIndeterminate(true)
                } else {
                    Notification.BigTextStyle().bigText(expandedBody)
                },
            )
            c.chipWords?.let(builder::setShortCriticalText)
        } else if (c.busy) {
            builder.setProgress(0, 0, true)
        } else {
            builder.setStyle(Notification.BigTextStyle().bigText(expandedBody))
        }

        val focusActions = LinkedHashMap<String, Notification.Action>()
        if (c.kind == LiveContent.Kind.WAITING) {
            val allowAction = buildAction(
                ctx = ctx,
                c = c,
                actionName = LiveActionReceiver.ACTION_APPROVE,
                requestCode = REQ_APPROVE,
                label = "允许一次",
                requireAuth = true,
            )
            val denyAction = buildAction(
                ctx = ctx,
                c = c,
                actionName = LiveActionReceiver.ACTION_DENY,
                requestCode = REQ_DENY,
                label = "拒绝",
                requireAuth = true,
            )
            builder.addAction(allowAction)
            builder.addAction(denyAction)
            focusActions[XiaomiFocus.ACTION_ALLOW_KEY] = allowAction
            focusActions[XiaomiFocus.ACTION_DENY_KEY] = denyAction
            if (c.canReply) {
                builder.addAction(buildReplyAction(ctx, c))
            }
        } else if (c.kind == LiveContent.Kind.RUNNING) {
            if (c.canStop) {
                val stopAction = buildAction(
                    ctx = ctx,
                    c = c,
                    actionName = LiveActionReceiver.ACTION_STOP,
                    requestCode = REQ_STOP,
                    label = "停止",
                    requireAuth = false,
                )
                builder.addAction(stopAction)
                focusActions[XiaomiFocus.ACTION_STOP_KEY] = stopAction
            }
            if (c.canReply) {
                builder.addAction(buildReplyAction(ctx, c))
            }
        }

        val icon = Icon.createWithResource(ctx, R.mipmap.ic_launcher)
        XiaomiFocus.apply(ctx, builder, c, icon, focusActions)
        nm.notify(ID, builder.build())
    }

    private fun actionIntent(ctx: Context, c: LiveContent, actionName: String): Intent =
        Intent(ctx, LiveActionReceiver::class.java).apply {
            action = actionName
            putExtra(LiveActionReceiver.EXTRA_APPROVAL_KIND, c.approvalKind)
            putExtra(LiveActionReceiver.EXTRA_REQUEST_ID, c.requestId)
            putExtra(LiveActionReceiver.EXTRA_SESSION_ID, c.sessionId)
            putExtra(LiveActionReceiver.EXTRA_ALLOW_OPTION_ID, c.allowOptionId)
            putExtra(LiveActionReceiver.EXTRA_DENY_OPTION_ID, c.denyOptionId)
        }

    private fun buildAction(
        ctx: Context,
        c: LiveContent,
        actionName: String,
        requestCode: Int,
        label: String,
        requireAuth: Boolean,
    ): Notification.Action {
        val pi = PendingIntent.getBroadcast(
            ctx,
            requestCode,
            actionIntent(ctx, c, actionName),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val ab = Notification.Action.Builder(null, label, pi)
        if (requireAuth && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ab.setAuthenticationRequired(true)
        }
        return ab.build()
    }

    private fun buildReplyAction(ctx: Context, c: LiveContent): Notification.Action {
        val mutableFlag = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.FLAG_MUTABLE
        } else {
            0
        }
        val pi = PendingIntent.getBroadcast(
            ctx,
            REQ_REPLY,
            actionIntent(ctx, c, LiveActionReceiver.ACTION_REPLY),
            mutableFlag or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val remoteInput = RemoteInput.Builder(LiveActionReceiver.KEY_REPLY_TEXT)
            .setLabel(c.replyHint ?: "输入回复或补充指示…")
            .build()
        return Notification.Action.Builder(null, "回复", pi)
            .addRemoteInput(remoteInput)
            .setAllowGeneratedReplies(false)
            .build()
    }

    /** Lock-screen public fallback when sensitive content is hidden. */
    private fun publicVersion(ctx: Context, c: LiveContent, color: Int): Notification {
        val builder = Notification.Builder(ctx, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_agy)
            .setColor(color)
            .setContentTitle("AGY Go")
            .setContentText(c.publicText)
            .setOngoing(true)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA) {
            c.chipWords?.let(builder::setShortCriticalText)
        }
        return builder.build()
    }

    private fun openIntent(ctx: Context, sessionId: String? = null): PendingIntent {
        val intent = Intent(ctx, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            if (!sessionId.isNullOrBlank()) {
                putExtra("sessionId", sessionId)
            }
        }
        return PendingIntent.getActivity(
            ctx,
            ID,
            intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    private fun ensureChannel(nm: NotificationManager) {
        if (nm.getNotificationChannel(CHANNEL) != null) return
        // IMPORTANCE_DEFAULT is required for Live Update / island promotion; silent so updates
        // never chime or vibrate.
        nm.createNotificationChannel(
            NotificationChannel(
                CHANNEL,
                "实时活动（胶囊通知）",
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                description = "任务运行、等待审批与手机操控时，在状态栏胶囊 / 灵动岛 / 流体云中实时展示进度"
                setSound(null, null)
                enableVibration(false)
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_PRIVATE
            },
        )
    }
}
