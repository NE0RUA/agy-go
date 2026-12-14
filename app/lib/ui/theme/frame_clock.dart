// Adapted from DSH Go (AGPL-3.0) — see THIRD_PARTY_NOTICES.md.

import 'package:flutter/widgets.dart';

/// Animation clock jump limiter (`maxStep = 34ms`).
/// Prevents single heavy frames (first route layout, shader compilation) from
/// swallowing opening spring/scroll animation curves while leaving Timers and
/// wall-clock timestamps untouched.
class FrameClock {
  FrameClock({this.maxStep = const Duration(milliseconds: 34)});

  static final instance = FrameClock();

  final Duration maxStep;
  bool enabled = false;

  Duration? _last;
  Duration _skipped = Duration.zero;

  Duration adjust(Duration raw) {
    final last = _last;
    _last = raw;
    if (enabled && last != null) {
      final step = raw - last;
      if (step > maxStep) _skipped += step - maxStep;
    }
    return raw - _skipped;
  }

  @visibleForTesting
  void reset() {
    _last = null;
    _skipped = Duration.zero;
    enabled = false;
  }
}

/// Attaches [FrameClock] to Flutter's frame scheduling before any other binding initializes.
class SteadyFrameBinding extends WidgetsFlutterBinding {
  static bool _bound = false;

  static WidgetsBinding ensureInitialized() {
    if (!_bound) {
      _bound = true;
      SteadyFrameBinding();
    }
    return WidgetsBinding.instance;
  }

  @override
  void handleBeginFrame(Duration? rawTimeStamp) {
    super.handleBeginFrame(
      rawTimeStamp == null ? null : FrameClock.instance.adjust(rawTimeStamp),
    );
  }
}
