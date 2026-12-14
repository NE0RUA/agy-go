package io.github.kailian5922.agy_go.performance

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.Process
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Monitors native Android thermal status (`PowerManager.OnThermalStatusChangedListener`),
 * proactive `getThermalHeadroom(10)` (API 30+ while foregrounded), and battery-saver state,
 * publishing updates to Flutter on `agy/performance` and `agy/performance/events`.
 */
class PerformancePlugin(
    private val context: Context,
    messenger: BinaryMessenger,
) : EventChannel.StreamHandler {
    private val app = context.applicationContext ?: context
    private val main = Handler(Looper.getMainLooper())
    private val methods = MethodChannel(messenger, METHOD_CHANNEL)
    private val events = EventChannel(messenger, EVENT_CHANNEL)
    private var sink: EventChannel.EventSink? = null
    private var power: PowerManager? = null
    private var thermalListener: PowerManager.OnThermalStatusChangedListener? = null
    private var powerSaveReceiver: BroadcastReceiver? = null
    private var listenerError: String? = null
    private var attached = true
    private var inForeground = true
    private var profile: DeviceProfile? = null
    private var sequence = 0L
    private val thermal = ThermalPolicy()
    private val pending = ArrayList<MethodChannel.Result>()
    private val worker: ExecutorService = Executors.newSingleThreadExecutor { r ->
        Thread({
            runCatching { Process.setThreadPriority(Process.THREAD_PRIORITY_BACKGROUND) }
            r.run()
        }, "agy-performance").apply { isDaemon = true }
    }

    private val recovery = Runnable {
        if (attached && thermal.advance(SystemClock.uptimeMillis())) {
            publish()
        }
    }

    private val headroomPoll = object : Runnable {
        override fun run() {
            if (!attached || !inForeground || Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
            val pm = power ?: return
            worker.execute {
                val headroom = runCatching { pm.getThermalHeadroom(10) }.getOrNull()
                main.post {
                    if (!attached) return@post
                    if (thermal.updateHeadroom(headroom, SystemClock.uptimeMillis())) {
                        scheduleRecovery()
                        publish()
                    }
                }
            }
            main.postDelayed(this, HEADROOM_POLL_MS)
        }
    }

    init {
        methods.setMethodCallHandler { call, result ->
            if (!attached) {
                result.error("detached", "Performance channel detached", null)
            } else if (call.method != "snapshot") {
                result.notImplemented()
            } else if (profile != null) {
                result.success(snapshot())
            } else {
                pending.add(result)
            }
        }
        events.setStreamHandler(this)

        power = app.getSystemService(Context.POWER_SERVICE) as? PowerManager
        power?.let { pm ->
            thermal.updatePowerSave(runCatching { pm.isPowerSaveMode }.getOrDefault(false), SystemClock.uptimeMillis())
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val callback = PowerManager.OnThermalStatusChangedListener { status ->
                    if (attached && thermal.update(status, SystemClock.uptimeMillis())) {
                        scheduleRecovery()
                        publish()
                    }
                }
                runCatching {
                    pm.addThermalStatusListener({ cmd -> main.post(cmd) }, callback)
                    thermalListener = callback
                    runCatching { thermal.update(pm.currentThermalStatus, SystemClock.uptimeMillis()) }
                        .onFailure { err -> listenerError = err.javaClass.simpleName }
                    scheduleRecovery()
                }.onFailure { err -> listenerError = err.javaClass.simpleName }
            }
        } ?: run {
            listenerError = "power_manager_unavailable"
        }

        val receiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context, intent: Intent?) {
                val pm = power ?: return
                val save = runCatching { pm.isPowerSaveMode }.getOrDefault(false)
                if (attached && thermal.updatePowerSave(save, SystemClock.uptimeMillis())) {
                    scheduleRecovery()
                    publish()
                }
            }
        }
        powerSaveReceiver = receiver
        val filter = IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED)
        if (Build.VERSION.SDK_INT >= 33) {
            app.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            app.registerReceiver(receiver, filter)
        }

        ThermalRuntime.lightweight = if (thermalListener != null) thermal.lightweight else null
        worker.execute {
            val facts = runCatching { DevicePerformance.read(app) }
                .getOrElse { DeviceProfile(sdkInt = Build.VERSION.SDK_INT) }
            main.post {
                if (!attached) return@post
                profile = facts
                publish()
                pending.toList().also { pending.clear() }.forEach { it.success(snapshot()) }
            }
        }
        scheduleHeadroomPoll()
    }

    fun setForeground(foreground: Boolean) {
        inForeground = foreground
        if (foreground) {
            power?.let { pm ->
                val now = SystemClock.uptimeMillis()
                var dirty = thermal.updatePowerSave(runCatching { pm.isPowerSaveMode }.getOrDefault(false), now)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val cur = runCatching { pm.currentThermalStatus }.getOrNull()
                    if (cur != null && thermal.update(cur, now)) dirty = true
                }
                if (dirty) {
                    scheduleRecovery()
                    publish()
                }
            }
            scheduleHeadroomPoll()
        } else {
            main.removeCallbacks(headroomPoll)
        }
    }

    private fun scheduleHeadroomPoll() {
        main.removeCallbacks(headroomPoll)
        if (attached && inForeground && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            main.postDelayed(headroomPoll, 2_000L)
        }
    }

    private fun scheduleRecovery() {
        main.removeCallbacks(recovery)
        thermal.recoveryAt?.let {
            main.postDelayed(recovery, (it - SystemClock.uptimeMillis()).coerceAtLeast(0L))
        }
    }

    private fun snapshot(): Map<String, Any?> = mapOf(
        "sequence" to sequence,
        "device" to profile?.toMap(),
        "thermal" to (thermal.toMap(Build.VERSION.SDK_INT >= 29, thermalListener != null) +
            ("listenerError" to listenerError)),
    )

    private fun publish() {
        ThermalRuntime.lightweight = if (thermalListener != null) thermal.lightweight else null
        sequence++
        sink?.success(snapshot())
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        if (profile != null) events?.success(snapshot())
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    fun dispose() {
        attached = false
        main.removeCallbacks(recovery)
        main.removeCallbacks(headroomPoll)
        if (Build.VERSION.SDK_INT >= 29) {
            thermalListener?.let { runCatching { power?.removeThermalStatusListener(it) } }
        }
        powerSaveReceiver?.let { runCatching { app.unregisterReceiver(it) } }
        thermalListener = null
        powerSaveReceiver = null
        power = null
        ThermalRuntime.lightweight = null
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        sink = null
        pending.forEach { it.error("detached", "Performance channel detached", null) }
        pending.clear()
        worker.shutdownNow()
    }

    companion object {
        const val METHOD_CHANNEL = "agy/performance"
        const val EVENT_CHANNEL = "agy/performance/events"
        private const val HEADROOM_POLL_MS = 12_000L
    }
}

internal object ThermalRuntime {
    @Volatile
    var lightweight: Boolean? = null
}
