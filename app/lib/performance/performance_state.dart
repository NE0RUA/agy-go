// Adapted from DSH Go (AGPL-3.0) — see THIRD_PARTY_NOTICES.md.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'performance_policy.dart';
import 'refresh_rate.dart';

export 'performance_policy.dart';

class PerformanceChannel {
  PerformanceChannel();

  @visibleForTesting
  static PerformanceChannel Function() create = PerformanceChannel.new;

  static const _methods = MethodChannel('agy/performance');
  static const _events = EventChannel('agy/performance/events');
  Future<PerformanceSnapshot>? _initial;

  Future<PerformanceSnapshot> snapshot() => _initial ??= _read();

  Future<PerformanceSnapshot> _read() async {
    try {
      final map = await _methods.invokeMapMethod<Object?, Object?>('snapshot');
      return map == null
          ? const PerformanceSnapshot(loaded: true)
          : PerformanceSnapshot.fromMap(map);
    } on MissingPluginException {
      return const PerformanceSnapshot(loaded: true);
    } catch (_) {
      return const PerformanceSnapshot(loaded: true);
    }
  }

  Stream<PerformanceSnapshot> get changes async* {
    if (!(await snapshot()).available) return;
    yield* _events
        .receiveBroadcastStream()
        .where((value) => value is Map)
        .map(
          (value) => PerformanceSnapshot.fromMap(
            Map<Object?, Object?>.from(value as Map),
          ),
        );
  }
}

final performanceChannelProvider = Provider<PerformanceChannel>(
  (ref) => PerformanceChannel.create(),
);

class PerformanceController extends Notifier<PerformanceSnapshot> {
  late Future<void> ready;

  @override
  PerformanceSnapshot build() {
    final channel = ref.watch(performanceChannelProvider);
    final subscription = channel.changes.listen(_accept, onError: (Object _) {});
    ref.onDispose(() => unawaited(subscription.cancel()));
    ready = _load(channel);
    return const PerformanceSnapshot();
  }

  Future<void> _load(PerformanceChannel channel) async {
    final reply = Completer<PerformanceSnapshot>();
    final deadline = Timer(const Duration(seconds: 5), () {
      if (!reply.isCompleted) {
        reply.complete(const PerformanceSnapshot(loaded: true));
      }
    });
    ref.onDispose(() {
      deadline.cancel();
      if (!reply.isCompleted) {
        reply.complete(const PerformanceSnapshot(loaded: true));
      }
    });
    try {
      unawaited(
        channel.snapshot().then(
          (value) {
            if (!reply.isCompleted) reply.complete(value);
          },
          onError: (Object error, StackTrace stack) {
            if (!reply.isCompleted) reply.completeError(error, stack);
          },
        ),
      );
      _accept(await reply.future);
    } catch (_) {
    } finally {
      deadline.cancel();
      if (ref.mounted && !state.loaded) {
        state = PerformanceSnapshot(
          sequence: state.sequence,
          device: state.device,
          thermal: state.thermal,
          loaded: true,
          available: state.available,
        );
      }
    }
  }

  void _accept(PerformanceSnapshot next) {
    if (!ref.mounted || next.sequence < state.sequence) return;
    state = next;
  }
}

final performanceProvider =
    NotifierProvider<PerformanceController, PerformanceSnapshot>(
      PerformanceController.new,
    );

class PerformancePrefsController extends Notifier<PerformancePrefs> {
  static const modeKey = 'agy.performance.mode';
  static const blurKey = 'agy.performance.blur';
  static const animationsKey = 'agy.performance.animations';
  static const fluidKey = 'agy.performance.fluid';
  static const progressiveBlurKey = 'agy.performance.progressive_blur';
  static const refreshRateKey = 'agy.performance.refresh_rate';
  late Future<void> ready;

  @override
  PerformancePrefs build() {
    ready = _load();
    return const PerformancePrefs();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted) return;
      final loadedPrefs = PerformancePrefs(
        mode:
            PerformanceMode.values.asNameMap()[prefs.getString(modeKey)] ??
            PerformanceMode.auto,
        blur: prefs.getBool(blurKey),
        animations: prefs.getBool(animationsKey),
        fluid: prefs.getBool(fluidKey),
        progressiveBlur: prefs.getBool(progressiveBlurKey),
        refreshRate:
            RefreshRateMode.values.asNameMap()[prefs.getString(refreshRateKey)] ??
            RefreshRateMode.auto,
        loaded: true,
      );
      state = loadedPrefs;
      unawaited(RefreshRateService.instance.setMode(loadedPrefs.refreshRate));
    } catch (_) {
      if (ref.mounted) state = state.copyWith(loaded: true);
    }
  }

  Future<void> _save(
    PerformancePrefs Function(PerformancePrefs) change,
    Future<void> Function(SharedPreferences) write,
  ) async {
    await ready;
    if (!ref.mounted) return;
    state = change(state);
    try {
      await write(await SharedPreferences.getInstance());
    } catch (_) {}
  }

  Future<void> setMode(PerformanceMode mode) => _save(
    (s) => s.copyWith(mode: mode),
    (p) => p.setString(modeKey, mode.name),
  );

  Future<void> setBlur(bool value) =>
      _save((s) => s.copyWith(blur: value), (p) => p.setBool(blurKey, value));

  Future<void> setAnimations(bool value) => _save(
    (s) => s.copyWith(animations: value),
    (p) => p.setBool(animationsKey, value),
  );

  Future<void> setFluid(bool value) =>
      _save((s) => s.copyWith(fluid: value), (p) => p.setBool(fluidKey, value));

  Future<void> setProgressiveBlur(bool value) => _save(
    (s) => s.copyWith(progressiveBlur: value),
    (p) => p.setBool(progressiveBlurKey, value),
  );

  Future<void> setRefreshRate(RefreshRateMode mode) async {
    await _save(
      (s) => s.copyWith(refreshRate: mode),
      (p) => p.setString(refreshRateKey, mode.name),
    );
    unawaited(RefreshRateService.instance.setMode(mode));
  }

  Future<void> resetEffects() => _save((s) => s.copyWith(resetEffects: true), (
    p,
  ) async {
    await p.remove(blurKey);
    await p.remove(animationsKey);
    await p.remove(fluidKey);
    await p.remove(progressiveBlurKey);
  });
}

final performancePrefsProvider =
    NotifierProvider<PerformancePrefsController, PerformancePrefs>(
      PerformancePrefsController.new,
    );

final performanceDefaultsProvider = Provider<PerformanceDefaults>(
  (ref) => PerformanceDefaults.resolve(
    ref.watch(performanceProvider),
    ref.watch(performancePrefsProvider),
  ),
);
