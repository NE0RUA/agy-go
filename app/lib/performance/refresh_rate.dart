// Adapted from DSH Go (AGPL-3.0) — see THIRD_PARTY_NOTICES.md.

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'performance_policy.dart';

/// Dynamically votes for 120Hz refresh rate only while Flutter is actively
/// producing animation/scroll/streaming frames, and releases preference back
/// to the system after 700ms idle so LTPO panels drop refresh rate to save power.
class RefreshRateService {
  RefreshRateService._();

  static final RefreshRateService instance = RefreshRateService._();

  @visibleForTesting
  static MethodChannel channel = const MethodChannel('agy/app');

  @visibleForTesting
  static String operatingSystem = Platform.operatingSystem;

  @visibleForTesting
  static DateTime Function() clockNow = DateTime.now;

  static const idleAfter = Duration(milliseconds: 700);
  static const motionGap = Duration(milliseconds: 45);
  static const motionFrames = 2;

  RefreshRateMode _mode = RefreshRateMode.auto;
  bool _active = false;
  bool _started = false;
  Timer? _idle;

  Duration _anchor = Duration.zero;
  DateTime _anchorAt = DateTime(0);
  Duration _heldAt = Duration.zero;
  Duration _lastFrame = Duration.zero;
  int _motionRun = 0;

  RefreshRateMode get mode => _mode;

  static bool get _testing => Platform.environment.containsKey('FLUTTER_TEST');
  static bool get _systemDecides => operatingSystem == 'ios';

  void start() {
    if (_started || _systemDecides) return;
    _started = true;
    if (!_testing) WidgetsBinding.instance.addPersistentFrameCallback(_onFrame);
    _sendMode();
  }

  Future<void> setMode(RefreshRateMode mode) async {
    if (_mode == mode || _systemDecides) return;
    _mode = mode;
    _idle?.cancel();
    _idle = null;
    if (mode != RefreshRateMode.auto) {
      _active = false;
      _motionRun = 0;
    }
    _sendMode();
  }

  void _onFrame(Duration timeStamp) {
    if (_mode != RefreshRateMode.auto) return;
    _motionRun = timeStamp - _lastFrame <= motionGap ? _motionRun + 1 : 0;
    _lastFrame = timeStamp;
    if (_motionRun < motionFrames) return;
    _hold(timeStamp);
    if (_active) return;
    _active = true;
    _sendActive(true);
  }

  void _hold(Duration timeStamp) {
    _heldAt = timeStamp;
    if (_idle != null) return;
    _anchor = timeStamp;
    _anchorAt = clockNow();
    _idle = Timer(idleAfter, _idleCheck);
  }

  void _idleCheck() {
    final lastAt = _anchorAt.add(_heldAt - _anchor);
    final left = idleAfter - clockNow().difference(lastAt);
    if (left > Duration.zero) {
      _anchor = _heldAt;
      _anchorAt = lastAt;
      _idle = Timer(left, _idleCheck);
      return;
    }
    _idle = null;
    _release();
  }

  void _release() {
    if (!_active) return;
    _active = false;
    _sendActive(false);
  }

  void _sendMode() => _send('setRefreshRateMode', {'mode': _mode.name});
  void _sendActive(bool active) => _send('setFrameActive', {'active': active});

  void _send(String method, Map<String, Object?> arguments) {
    unawaited(
      channel.invokeMethod<void>(method, arguments).catchError((Object _) {}),
    );
  }

  @visibleForTesting
  void frameForTest(Duration timeStamp) => _onFrame(timeStamp);

  @visibleForTesting
  void resetForTest() {
    _idle?.cancel();
    _idle = null;
    _mode = RefreshRateMode.auto;
    _active = false;
    _started = false;
    _anchor = Duration.zero;
    _anchorAt = DateTime(0);
    _heldAt = Duration.zero;
    _lastFrame = Duration.zero;
    _motionRun = 0;
  }
}
