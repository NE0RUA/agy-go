import 'dart:async';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'performance/refresh_rate.dart';
import 'ui/common/progressive_blur.dart';
import 'ui/theme/app_theme.dart';
import 'ui/theme/frame_clock.dart';
import 'ui/theme/liquid_glass.dart';
import 'ui/theme/prism_aurora.dart';

void main() {
  SteadyFrameBinding.ensureInitialized();
  unawaited(LiquidGlassShader.precache());
  unawaited(PrismAuroraShader.precache());
  unawaited(ProgressiveBlur.warmUp());
  unawaited(
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge),
  );
  SystemChrome.setSystemUIOverlayStyle(
    dshSystemOverlay(PlatformDispatcher.instance.platformBrightness),
  );
  RefreshRateService.instance.start();
  runApp(const ProviderScope(child: AgyGoApp()));
}
