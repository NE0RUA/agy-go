// Adapted from DSH Go (AGPL-3.0) — see THIRD_PARTY_NOTICES.md.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'performance/performance_state.dart';
import 'runtime/runtime_models.dart';
import 'state/chat_state.dart';
import 'state/connection_state.dart';
import 'state/live_activity_state.dart';
import 'state/pet_state.dart';
import 'state/phone_state.dart';
import 'state/runtime_state.dart';
import 'state/settings_state.dart';
import 'state/system_state.dart';
import 'ui/common/side_insets.dart';
import 'ui/shell/home_shell.dart';
import 'ui/theme/theme.dart';

const _appSystemChannel = MethodChannel('agy/system');

/// Headless Riverpod bridge syncing active-turn / background keep-alive options
/// to native `AgyService` via `ref.listen`, so background transitions and turns
/// triggered from the floating pet fire immediately without waiting for UI VSync.
final backgroundKeepAliveBridgeProvider = Provider<void>((ref) {
  ({
    bool active,
    bool keepEngineAwake,
    bool silentAudioAntiFreeze,
    bool inBackground,
  })? lastSent;

  void push(
    ({
      bool active,
      bool keepEngineAwake,
      bool silentAudioAntiFreeze,
      bool inBackground,
    }) next,
  ) {
    if (lastSent == next) return;
    lastSent = next;
    unawaited(
      _appSystemChannel
          .invokeMethod<bool>('setBackgroundKeepAlive', {
            'active': next.active,
            'keepEngineAwake': next.keepEngineAwake,
            'silentAudioAntiFreeze': next.silentAudioAntiFreeze,
            'inBackground': next.inBackground,
          })
          .catchError((_) => false),
    );
  }

  ({
    bool active,
    bool keepEngineAwake,
    bool silentAudioAntiFreeze,
    bool inBackground,
  }) snapshot() {
    final chatBusy = ref.read(
      chatProvider.select((c) => c.hasAnyRunningSession),
    );
    final vdisp = ref.read(
      phoneControlProvider.select(
        (p) => p.enabled && p.virtualDisplays.isNotEmpty,
      ),
    );
    final fg = ref.read(appForegroundProvider);
    final s = ref.read(settingsProvider);
    return (
      active: chatBusy || vdisp,
      keepEngineAwake: s.keepCpuAwakeWhileEngineRunning,
      silentAudioAntiFreeze: s.silentAudioAntiFreeze,
      inBackground: !fg,
    );
  }

  ref.listen<bool>(
    chatProvider.select((c) => c.hasAnyRunningSession),
    (_, _) => push(snapshot()),
  );
  ref.listen<bool>(
    phoneControlProvider.select(
      (p) => p.enabled && p.virtualDisplays.isNotEmpty,
    ),
    (_, _) => push(snapshot()),
  );
  ref.listen<bool>(appForegroundProvider, (_, _) => push(snapshot()));
  ref.listen<(bool, bool)>(
    settingsProvider.select(
      (s) => (s.keepCpuAwakeWhileEngineRunning, s.silentAudioAntiFreeze),
    ),
    (_, _) => push(snapshot()),
  );

  push(snapshot());

  ref.onDispose(() {
    if (lastSent?.active == true || lastSent?.silentAudioAntiFreeze == true) {
      unawaited(
        _appSystemChannel
            .invokeMethod<bool>('setBackgroundKeepAlive', {
              'active': false,
              'silentAudioAntiFreeze': false,
              'inBackground': false,
            })
            .catchError((_) => false),
      );
    }
  });
});

/// Automatically reapplies Shizuku deep keep-alive once per app run when the user
/// opted into auto-renewal and Shizuku becomes ready (e.g. after a device reboot).
final autoShizukuKeepAliveBridgeProvider = Provider<void>((ref) {
  var appliedThisSession = false;

  void maybeApply() {
    if (appliedThisSession) return;
    final settings = ref.read(settingsProvider);
    if (!settings.loaded || !settings.autoShizukuKeepAlive) return;
    final phone = ref.read(phoneControlProvider);
    if (!phone.shizukuRunning || !phone.shizukuPermissionGranted) return;
    appliedThisSession = true;
    unawaited(
      ref
          .read(systemToolsProvider.notifier)
          .applyShizukuKeepAlive(disablePhantomProcKiller: true),
    );
  }

  ref.listen<(bool, bool)>(
    settingsProvider.select((s) => (s.loaded, s.autoShizukuKeepAlive)),
    (_, _) => maybeApply(),
  );
  ref.listen<(bool, bool)>(
    phoneControlProvider.select(
      (p) => (p.shizukuRunning, p.shizukuPermissionGranted),
    ),
    (_, _) => maybeApply(),
  );
  maybeApply();
});

class AgyGoApp extends ConsumerStatefulWidget {
  const AgyGoApp({super.key, this.home});

  /// Replaces [HomeShell] in widget tests.
  final Widget? home;

  @override
  ConsumerState<AgyGoApp> createState() => _AgyGoAppState();
}

class _AgyGoAppState extends ConsumerState<AgyGoApp>
    with WidgetsBindingObserver {
  static const _systemChannel = _appSystemChannel;
  static const _nativeAppChannel = MethodChannel('agy/app');

  AppAccent? _accent;
  GlassMaterialStyle? _glassStyle;
  double? _glassTransparency;
  bool? _liquidDispersion;
  double? _liquidIntensity;
  bool? _instantPages;
  bool? _fluid;
  bool? _hideStatusBar;
  bool? _keepScreenOn;
  bool? _isDarkBars;
  ThemeData? _light;
  ThemeData? _dark;
  bool _settled = false;
  final _layersKey = GlobalKey(debugLabel: 'agy app layers');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    if (_keepScreenOn == true) {
      unawaited(
        _systemChannel
            .invokeMethod<bool>('setKeepScreenOn', {'enabled': false})
            .catchError((_) => false),
      );
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final fg = state == AppLifecycleState.resumed;
    ref.read(appForegroundProvider.notifier).setForeground(fg);
    if (fg) {
      ref.invalidate(liveActivityStatusProvider);
      unawaited(ref.read(phoneControlProvider.notifier).refresh());
      unawaited(ref.read(petSettingsProvider.notifier).refreshPermission());
      unawaited(ref.read(systemToolsProvider.notifier).refreshDeviceInfo());
      // Recover cleanly if Android froze the loopback socket or killed the runtime while backgrounded.
      final rt = ref.read(localRuntimeProvider);
      final conn = ref.read(activeConnectionProvider);
      if (rt.status.isRunning && (conn.hasError || (!conn.isLoading && conn.value == null))) {
        ref.read(activeConnectionProvider.notifier).reconnect();
      } else if (rt.hydrated &&
          rt.status.phase == RuntimePhase.error &&
          ref.read(settingsProvider).autoStartLocalEngine) {
        unawaited(ref.read(localRuntimeProvider.notifier).start());
      }
    }
  }

  @override
  void didChangeAccessibilityFeatures() => setState(() {});

  @override
  void didChangePlatformBrightness() {
    if (mounted) setState(() {});
  }

  @override
  void didHaveMemoryPressure() {
    super.didHaveMemoryPressure();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    clearGlassGeometryCaches();
  }

  void _syncSystemBarBrightness(bool isDark) {
    if (_isDarkBars == isDark) return;
    _isDarkBars = isDark;
    unawaited(
      _nativeAppChannel
          .invokeMethod<bool>('setSystemBarBrightness', {'dark': isDark})
          .catchError((_) => false),
    );
  }

  void _syncStatusBar(bool hide) {
    if (_hideStatusBar == hide) return;
    _hideStatusBar = hide;
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        hide ? SystemUiMode.manual : SystemUiMode.edgeToEdge,
        overlays: hide ? const [SystemUiOverlay.bottom] : SystemUiOverlay.values,
      ),
    );
    unawaited(
      _systemChannel
          .invokeMethod<bool>('setHideStatusBar', {'enabled': hide})
          .catchError((_) => false),
    );
  }

  void _syncKeepScreenOn(bool enabled) {
    if (_keepScreenOn == enabled) return;
    _keepScreenOn = enabled;
    unawaited(
      _systemChannel
          .invokeMethod<bool>('setKeepScreenOn', {'enabled': enabled})
          .catchError((_) => false),
    );
  }

  bool _animateThemeChange = true;

  void _ensureThemes({
    required Brightness activeBrightness,
    required AppAccent accent,
    required GlassMaterialStyle glassStyle,
    required double glassTransparency,
    required bool liquidDispersion,
    required double liquidIntensity,
    required bool instantPages,
    required bool fluid,
  }) {
    final configChanged =
        accent != _accent ||
        glassStyle != _glassStyle ||
        glassTransparency != _glassTransparency ||
        liquidDispersion != _liquidDispersion ||
        liquidIntensity != _liquidIntensity ||
        instantPages != _instantPages ||
        fluid != _fluid;
    if (configChanged) {
      // Continuous slider tweaks (transparency / intensity) should apply immediately
      // in 1 frame instead of restarting a 240ms full-app ThemeData.lerp rebuild storm.
      final discreteChanged =
          _accent == null || accent != _accent || glassStyle != _glassStyle;
      _animateThemeChange = discreteChanged;
      _accent = accent;
      _glassStyle = glassStyle;
      _glassTransparency = glassTransparency;
      _liquidDispersion = liquidDispersion;
      _liquidIntensity = liquidIntensity;
      _instantPages = instantPages;
      _fluid = fluid;
      _light = null;
      _dark = null;
    }

    if (activeBrightness == Brightness.dark) {
      _dark ??= buildDarkTheme(
        accent: accent,
        glassStyle: glassStyle,
        glassTransparency: glassTransparency,
        liquidDispersion: liquidDispersion,
        liquidIntensity: liquidIntensity,
        glyphLocale: const Locale('zh', 'CN'),
        instantPages: instantPages,
        fluid: fluid,
      );
    } else {
      _light ??= buildLightTheme(
        accent: accent,
        glassStyle: glassStyle,
        glassTransparency: glassTransparency,
        liquidDispersion: liquidDispersion,
        liquidIntensity: liquidIntensity,
        glyphLocale: const Locale('zh', 'CN'),
        instantPages: instantPages,
        fluid: fluid,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(liveActivityBridgeProvider);
    ref.watch(petOverlayBridgeProvider);
    ref.watch(backgroundKeepAliveBridgeProvider);
    ref.watch(autoShizukuKeepAliveBridgeProvider);
    final themeMode = ref.watch(settingsProvider.select((s) => s.themeMode));
    final hideStatusBar = ref.watch(
      settingsProvider.select((s) => s.hideStatusBar),
    );
    final keepScreenOn = ref.watch(
      settingsProvider.select((s) => s.keepScreenOnWhileRunning),
    );
    final accentId = ref.watch(settingsProvider.select((s) => s.accent));
    final customAccentColor = ref.watch(
      settingsProvider.select((s) => s.customAccentColor),
    );
    final wallpaperDynamicColor = ref.watch(
      settingsProvider.select((s) => s.wallpaperDynamicColor),
    );
    final rawGlassStyle = ref.watch(
      settingsProvider.select((s) => s.glassStyle),
    );
    final glassTransparency = ref.watch(
      settingsProvider.select((s) => s.glassTransparency),
    );
    final liquidDispersion = ref.watch(
      settingsProvider.select((s) => s.liquidDispersion),
    );
    final liquidIntensity = ref.watch(
      settingsProvider.select((s) => s.liquidIntensity),
    );
    final settingFluidMotion = ref.watch(
      settingsProvider.select((s) => s.fluidMotion),
    );
    final predictiveBack = ref.watch(
      settingsProvider.select((s) => s.predictiveBack),
    );
    final loaded = ref.watch(settingsProvider.select((s) => s.loaded));
    final locale = ref.watch(settingsProvider.select((s) => s.locale));
    final wallpaperPath = ref.watch(
      settingsProvider.select((s) => s.wallpaperPath),
    );
    final wallpaperOpacity = ref.watch(
      settingsProvider.select((s) => s.wallpaperOpacity),
    );
    final perfDefaults = ref.watch(performanceDefaultsProvider);

    final foreground = ref.watch(appForegroundProvider);
    final chatBusy = ref.watch(
      chatProvider.select((c) => c.hasAnyRunningSession),
    );
    final platformDispatcher = WidgetsBinding.instance.platformDispatcher;
    final reduced =
        platformDispatcher.accessibilityFeatures.disableAnimations ||
        perfDefaults.reduceMotion;
    final fluid = !reduced && settingFluidMotion && perfDefaults.fluidMotion;
    FrameClock.instance.enabled = fluid;

    final effectiveGlassStyle =
        !perfDefaults.blur ? GlassMaterialStyle.solid : rawGlassStyle;
    final activeBrightness = switch (themeMode) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system => platformDispatcher.platformBrightness,
    };

    _syncStatusBar(hideStatusBar);
    _syncSystemBarBrightness(activeBrightness == Brightness.dark);
    _syncKeepScreenOn(keepScreenOn && foreground && chatBusy);
    _ensureThemes(
      activeBrightness: activeBrightness,
      accent: customAccentColor != null
          ? AppAccent.fromSeedColor(
              Color(customAccentColor),
              id: wallpaperDynamicColor ? 'wallpaper' : 'custom',
              label: wallpaperDynamicColor ? '壁纸取色' : '自定义',
              labelEn: wallpaperDynamicColor ? 'Wallpaper' : 'Custom',
            )
          : AppAccent.fromId(accentId),
      glassStyle: effectiveGlassStyle,
      glassTransparency: glassTransparency,
      liquidDispersion: liquidDispersion,
      liquidIntensity: liquidIntensity,
      instantPages: reduced,
      fluid: fluid,
    );

    if (loaded && !_settled) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _settled = true);
    }

    return MaterialApp(
      title: 'AGY Go',
      debugShowCheckedModeBanner: false,
      theme: _light ?? _dark!,
      darkTheme: _dark ?? _light!,
      themeMode: themeMode,
      themeAnimationStyle: _settled && !reduced && _animateThemeChange
          ? const AnimationStyle(
              duration: AppMotion.standard,
              curve: AppMotion.std,
            )
          : const AnimationStyle(duration: Duration.zero),
      locale: locale ?? const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => AppWallpaperScope(
        path: wallpaperPath,
        opacity: wallpaperOpacity,
        child: AppMotionScope(
          key: _layersKey,
          fluid: fluid,
          progressiveBlur: perfDefaults.progressiveBlur,
          predictiveBack: predictiveBack,
          child: MirroredSideInsets(child: child!),
        ),
      ),
      home: widget.home ?? const HomeShell(),
    );
  }
}
