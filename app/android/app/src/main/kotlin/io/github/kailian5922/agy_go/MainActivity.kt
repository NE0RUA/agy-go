package io.github.kailian5922.agy_go

import android.content.Context
import android.content.res.Configuration
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.Display
import android.view.Surface
import android.view.SurfaceView
import android.view.View
import android.view.ViewGroup
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.github.kailian5922.agy_go.notify.LiveActivity
import io.github.kailian5922.agy_go.performance.PerformancePlugin
import io.github.kailian5922.agy_go.pet.PetPlugin
import io.github.kailian5922.agy_go.phone.PhoneController
import io.github.kailian5922.agy_go.phone.PhonePlugin
import io.github.kailian5922.agy_go.phone.VirtualDisplayViewFactory
import io.github.kailian5922.agy_go.runtime.RuntimePlugin
import io.github.kailian5922.agy_go.system.SystemPlugin
import io.github.kailian5922.agy_go.text.CachedTextActions
import io.github.kailian5922.agy_go.voice.VoicePlugin

class MainActivity : FlutterActivity() {
    private var runtimePlugin: RuntimePlugin? = null
    private var phonePlugin: PhonePlugin? = null
    private var voicePlugin: VoicePlugin? = null
    private var petPlugin: PetPlugin? = null
    private var systemPlugin: SystemPlugin? = null
    private var performancePlugin: PerformancePlugin? = null
    private var cachedTextActions: CachedTextActions? = null
    private var appChannel: MethodChannel? = null
    private var hideStatusBar: Boolean = false
    private var keepScreenOn: Boolean = false
    private var refreshRateMode: String = "auto"
    private var frameActive: Boolean = false
    private var isDarkBars: Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val prefs = getSharedPreferences(UI_PREFS, Context.MODE_PRIVATE)
        hideStatusBar = prefs.getBoolean(KEY_HIDE_STATUS_BAR_V2, false)
        configureEdgeToEdge()
        applyStatusBarVisibility()
    }

    override fun onResume() {
        super.onResume()
        performancePlugin?.setForeground(true)
        cachedTextActions?.forget()
        applyStatusBarVisibility()
        applyKeepScreenOn()
        applyRefreshRate()
        // Re-check storage, AccessibilityService, Shizuku, Restricted Settings, overlay permissions, and Live Activity after returning from Settings.
        runtimePlugin?.onResume()
        phonePlugin?.onResume()
        petPlugin?.onResume()
        LiveActivity.refresh(applicationContext, invalidateFocusCache = true)
        deliverAuthorizedPrefill(intent)
    }

    override fun onPause() {
        performancePlugin?.setForeground(false)
        frameActive = false
        applyRefreshRate()
        petPlugin?.onPause()
        super.onPause()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        cachedTextActions?.forget()
        applyRefreshRate()
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (level >= TRIM_MEMORY_RUNNING_LOW) {
            cachedTextActions?.forget()
        }
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        deliverAuthorizedPrefill(intent)
    }

    private fun deliverAuthorizedPrefill(intent: android.content.Intent?) {
        if (intent == null) return
        val nonce = intent.getStringExtra(EXTRA_INTERNAL_NONCE)
        val text = intent.getStringExtra(EXTRA_PREFILL_TEXT)
        intent.removeExtra(EXTRA_PREFILL_TEXT)
        intent.removeExtra(EXTRA_INTERNAL_NONCE)
        if (nonce == INTERNAL_INTENT_NONCE && !text.isNullOrBlank()) {
            petPlugin?.deliverPrefillText(text)
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            applyStatusBarVisibility()
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        disposePlugins()
        cachedTextActions = CachedTextActions.install(flutterEngine)
        performancePlugin = PerformancePlugin(applicationContext, messenger)
        appChannel = MethodChannel(messenger, APP_CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "setRefreshRateMode" -> {
                        refreshRateMode = call.argument<String>("mode") ?: "auto"
                        applyRefreshRate()
                        result.success(true)
                    }
                    "setFrameActive" -> {
                        frameActive = call.argument<Boolean>("active") == true
                        applyRefreshRate()
                        result.success(true)
                    }
                    "setSystemBarBrightness" -> {
                        isDarkBars = call.argument<Boolean>("dark") == true
                        applyStatusBarVisibility()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        runtimePlugin = RuntimePlugin(applicationContext, { this }, messenger)
        phonePlugin = PhonePlugin(applicationContext, messenger, flutterEngine.renderer)
        flutterEngine.platformViewsController.registry.registerViewFactory(
            VirtualDisplayViewFactory.VIEW_TYPE,
            VirtualDisplayViewFactory { PhoneController.get(applicationContext).shizuku },
        )
        voicePlugin = VoicePlugin(applicationContext, { this }, messenger)
        petPlugin = PetPlugin(applicationContext, messenger)
        deliverAuthorizedPrefill(intent)
        systemPlugin = SystemPlugin(
            context = applicationContext,
            activityProvider = { this },
            messenger = messenger,
            onSetHideStatusBar = { enabled ->
                hideStatusBar = enabled
                getSharedPreferences(UI_PREFS, Context.MODE_PRIVATE)
                    .edit()
                    .putBoolean(KEY_HIDE_STATUS_BAR_V2, enabled)
                    .apply()
                applyStatusBarVisibility()
            },
            onSetKeepScreenOn = { enabled ->
                keepScreenOn = enabled
                applyKeepScreenOn()
            },
        )
    }

    private fun applyKeepScreenOn() {
        if (keepScreenOn) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        if (runtimePlugin?.onActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        if (systemPlugin?.onActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (runtimePlugin?.onRequestPermissionsResult(requestCode) == true) {
            return
        }
        if (voicePlugin?.onRequestPermissionsResult(requestCode, grantResults) == true) {
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        disposePlugins()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun configureEdgeToEdge() {
        @Suppress("DEPRECATION")
        window.statusBarColor = Color.TRANSPARENT
        @Suppress("DEPRECATION")
        window.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isNavigationBarContrastEnforced = false
            window.isStatusBarContrastEnforced = false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
            }
            window.setDecorFitsSystemWindows(false)
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
        if (Build.VERSION.SDK_INT >= 35) {
            runCatching { window.setFrameRateBoostOnTouchEnabled(true) }
        }
    }

    private fun applyStatusBarVisibility() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val controller = window.insetsController ?: return
            val lightMask = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS or
                WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS
            val appearance = if (isDarkBars) 0 else lightMask
            controller.setSystemBarsAppearance(appearance, lightMask)
            if (hideStatusBar) {
                controller.systemBarsBehavior =
                    WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                controller.hide(WindowInsets.Type.statusBars())
            } else {
                controller.show(WindowInsets.Type.statusBars())
            }
        } else {
            @Suppress("DEPRECATION")
            var flags = View.SYSTEM_UI_FLAG_LAYOUT_STABLE or
                View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or
                View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
            if (hideStatusBar) {
                @Suppress("DEPRECATION")
                flags = flags or
                    View.SYSTEM_UI_FLAG_FULLSCREEN or
                    View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
            }
            if (!isDarkBars) {
                @Suppress("DEPRECATION")
                flags = flags or View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    @Suppress("DEPRECATION")
                    flags = flags or View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR
                }
            }
            @Suppress("DEPRECATION")
            window.decorView.systemUiVisibility = flags
        }
    }

    private fun applyRefreshRate() {
        runCatching {
            val targetDisplay = activeDisplay() ?: return
            val wantHigh = refreshRateMode == "max" || (refreshRateMode == "auto" && frameActive)
            val bestMode = if (wantHigh) pickHighestRefreshMode(targetDisplay) else null
            val desiredModeId = bestMode?.modeId ?: 0
            val attrs = window.attributes
            if (attrs.preferredDisplayModeId != desiredModeId) {
                attrs.preferredDisplayModeId = desiredModeId
                window.attributes = attrs
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val surface = findFlutterSurfaceView(window.decorView)?.holder?.surface
                if (surface != null && surface.isValid) {
                    val targetHz = if (wantHigh) (bestMode?.refreshRate ?: 0f) else 0f
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        surface.setFrameRate(
                            targetHz,
                            Surface.FRAME_RATE_COMPATIBILITY_DEFAULT,
                            Surface.CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS,
                        )
                    } else {
                        surface.setFrameRate(
                            targetHz,
                            Surface.FRAME_RATE_COMPATIBILITY_DEFAULT,
                        )
                    }
                }
            }
        }
    }

    private fun activeDisplay(): Display? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            return display
        }
        @Suppress("DEPRECATION")
        return windowManager.defaultDisplay
    }

    private fun pickHighestRefreshMode(d: Display): Display.Mode? {
        val modes = d.supportedModes ?: return null
        if (modes.isEmpty()) return null
        val cur = d.mode
        val sameRes = if (cur != null) {
            modes.filter {
                it.physicalWidth == cur.physicalWidth &&
                    it.physicalHeight == cur.physicalHeight
            }
        } else {
            emptyList()
        }
        val pool = if (sameRes.isNotEmpty()) sameRes else modes.toList()
        return pool.maxByOrNull { it.refreshRate }
    }

    private fun findFlutterSurfaceView(root: View?): SurfaceView? {
        if (root is SurfaceView) return root
        if (root is ViewGroup) {
            for (i in 0 until root.childCount) {
                findFlutterSurfaceView(root.getChildAt(i))?.let { return it }
            }
        }
        return null
    }

    private fun disposePlugins() {
        performancePlugin?.dispose()
        appChannel?.setMethodCallHandler(null)
        cachedTextActions = null
        performancePlugin = null
        appChannel = null
        runtimePlugin?.dispose()
        phonePlugin?.dispose()
        voicePlugin?.dispose()
        petPlugin?.dispose()
        systemPlugin?.dispose()
        runtimePlugin = null
        phonePlugin = null
        voicePlugin = null
        petPlugin = null
        systemPlugin = null
    }

    companion object {
        const val EXTRA_PREFILL_TEXT = "agy_prefill_text"
        const val EXTRA_INTERNAL_NONCE = "agy_internal_nonce"
        val INTERNAL_INTENT_NONCE: String = java.util.UUID.randomUUID().toString()
        private const val APP_CHANNEL = "agy/app"
        private const val UI_PREFS = "agy_ui_prefs"
        private const val KEY_HIDE_STATUS_BAR_V2 = "hide_status_bar_v2"
    }
}
