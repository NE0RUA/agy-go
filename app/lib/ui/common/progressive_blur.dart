// Adapted from DSH Go (AGPL-3.0) and compose-miuix-ui/miuix — see THIRD_PARTY_NOTICES.md.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';

import '../theme/liquid_glass.dart';
import '../theme/motion.dart';
import '../theme/surfaces.dart';

/// MIUIX-inspired continuous edge progressive blur:
/// - Impeller (Android device): single-pass variable-radius fragment shader
///   (`shaders/progressive_blur.frag` via `ui.ImageFilter.shader`), smoothly
///   ramping `t^2.2` from 0 at the clear boundary to [maxSigma] at the screen edge.
/// - Skia / test fallback: stepped clipped [BackdropFilter] strips.
///
/// Performance contract:
/// - Never wrap in `Opacity`; pass scroll/visibility ratio via [intensity].
/// - Unmounts cleanly (`SizedBox.shrink()`) when `intensity * maxSigma <= 0.12`,
///   blur is disabled, thermal lightweight is active, or motion suspends shaders.
class ProgressiveBlur extends StatelessWidget {
  const ProgressiveBlur({
    super.key,
    required this.direction,
    required this.height,
    this.maxSigma = 9,
    this.layers = 6,
    this.intensity = 1,
    this.enabled = true,
    this.child,
  });

  final AxisDirection direction;
  final double height;
  final double maxSigma;
  final int layers;
  final double intensity;
  final bool enabled;
  final Widget? child;

  static const _shaderAsset = 'shaders/progressive_blur.frag';
  static const _rampExponent = 2.2;
  static final Map<int, ui.ImageFilter> _filterCache = <int, ui.ImageFilter>{};
  static final ValueNotifier<ui.FragmentProgram?> _shaderProgram =
      ValueNotifier<ui.FragmentProgram?>(null);
  static bool _shaderRequested = false;
  static bool _shaderFailed = false;

  /// Preloads the compiled progressive blur shader once at startup.
  static Future<void> warmUp() {
    if (_shaderProgram.value != null ||
        _shaderRequested ||
        _shaderFailed ||
        !ui.ImageFilter.isShaderFilterSupported) {
      return Future<void>.value();
    }
    _shaderRequested = true;
    return ui.FragmentProgram.fromAsset(_shaderAsset).then<void>(
      (program) => _shaderProgram.value = program,
      onError: (Object _, StackTrace _) {
        _shaderFailed = true;
        _shaderRequested = false;
      },
    );
  }

  static ui.ImageFilter _filterFor(double sigma) {
    final key = (sigma * 100).round();
    final cached = _filterCache[key];
    if (cached != null) return cached;
    if (_filterCache.length >= 64) _filterCache.clear();
    return _filterCache[key] = ui.ImageFilter.blur(
      sigmaX: sigma,
      sigmaY: sigma,
      tileMode: ui.TileMode.clamp,
    );
  }

  @visibleForTesting
  static double layerSigma(int index, int count, double maxSigma) {
    final prevTarget = index == 0
        ? 0.0
        : maxSigma * math.pow(index / count, _rampExponent).toDouble();
    final nextTarget =
        maxSigma * math.pow((index + 1) / count, _rampExponent).toDouble();
    return math.sqrt(
      math.max(0.0, nextTarget * nextTarget - prevTarget * prevTarget),
    );
  }

  @visibleForTesting
  static double layerFraction(int index, int count) => 1.0 - (index / count);

  @override
  Widget build(BuildContext context) {
    final blurEnabled =
        Theme.of(context).extension<DshSurfaces>()?.blurEnabled ?? true;
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final suspended = LiquidGlassMotionScope.isShaderSuspendedOf(context);
    final clampedIntensity = intensity.clamp(0.0, 1.0);
    final effectiveSigma = maxSigma * clampedIntensity;
    final active =
        enabled &&
        height > 0 &&
        effectiveSigma > 0.12 &&
        layers > 0 &&
        blurEnabled &&
        !highContrast &&
        !suspended &&
        !AppMotion.reduced(context) &&
        AppMotion.progressiveBlur(context);
    final inner = child;
    if (!active) {
      if (inner == null) return const SizedBox.shrink();
      return Stack(fit: StackFit.passthrough, children: [inner]);
    }

    final Widget strip;
    if (ui.ImageFilter.isShaderFilterSupported && !_shaderFailed) {
      unawaited(warmUp());
      final dpr = MediaQuery.devicePixelRatioOf(context);
      strip = ValueListenableBuilder<ui.FragmentProgram?>(
        valueListenable: _shaderProgram,
        builder: (context, program, _) {
          if (program == null) return _buildSteppedStrip(effectiveSigma);
          return _ShaderProgressiveStrip(
            program: program,
            direction: direction,
            maxRadiusPx: effectiveSigma * 2.0 * dpr,
            dpr: dpr,
          );
        },
      );
    } else {
      strip = _buildSteppedStrip(effectiveSigma);
    }

    if (inner == null) {
      final vertical =
          direction == AxisDirection.up || direction == AxisDirection.down;
      return IgnorePointer(
        child: SizedBox(
          width: vertical ? double.infinity : height,
          height: vertical ? height : double.infinity,
          child: strip,
        ),
      );
    }

    return Stack(
      fit: StackFit.passthrough,
      children: [
        inner,
        _positionLayer(
          extent: height,
          child: IgnorePointer(child: strip),
        ),
      ],
    );
  }

  Widget _buildSteppedStrip(double effectiveSigma) => ClipRect(
    child: Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < layers; i++)
          _positionLayer(
            extent: height * layerFraction(i, layers),
            child: ClipRect(
              child: BackdropFilter(
                filter: _filterFor(layerSigma(i, layers, effectiveSigma)),
                child: const SizedBox.expand(),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _positionLayer({required double extent, required Widget child}) =>
      switch (direction) {
        AxisDirection.up => Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: extent,
          child: child,
        ),
        AxisDirection.down => Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          height: extent,
          child: child,
        ),
        AxisDirection.left => Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: extent,
          child: child,
        ),
        AxisDirection.right => Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: extent,
          child: child,
        ),
      };
}

class _ShaderProgressiveStrip extends SingleChildRenderObjectWidget {
  const _ShaderProgressiveStrip({
    required this.program,
    required this.direction,
    required this.maxRadiusPx,
    required this.dpr,
  }) : super(child: const SizedBox.expand());

  final ui.FragmentProgram program;
  final AxisDirection direction;
  final double maxRadiusPx;
  final double dpr;

  @override
  _RenderShaderProgressiveStrip createRenderObject(BuildContext context) =>
      _RenderShaderProgressiveStrip(program, direction, maxRadiusPx, dpr);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderShaderProgressiveStrip renderObject,
  ) {
    renderObject
      ..program = program
      ..direction = direction
      ..maxRadiusPx = maxRadiusPx
      ..dpr = dpr;
  }
}

class _RenderShaderProgressiveStrip extends RenderProxyBox {
  _RenderShaderProgressiveStrip(
    this._program,
    this._direction,
    this._maxRadiusPx,
    this._dpr,
  );

  ui.FragmentProgram _program;
  set program(ui.FragmentProgram value) {
    if (identical(_program, value)) return;
    _program = value;
    _invalidateFilter();
    markNeedsPaint();
  }

  AxisDirection _direction;
  set direction(AxisDirection value) {
    if (_direction == value) return;
    _direction = value;
    markNeedsPaint();
  }

  double _maxRadiusPx;
  set maxRadiusPx(double value) {
    if ((_maxRadiusPx - value).abs() < 0.05) return;
    _maxRadiusPx = value;
    markNeedsPaint();
  }

  double _dpr;
  set dpr(double value) {
    if (_dpr == value) return;
    _dpr = value;
    markNeedsPaint();
  }

  final LayerHandle<ClipRectLayer> _clipHandle = LayerHandle<ClipRectLayer>();
  final LayerHandle<BackdropFilterLayer> _filterHandle =
      LayerHandle<BackdropFilterLayer>();

  ui.FragmentShader? _shader;
  ui.ImageFilter? _cachedFilter;
  double? _lastStart;
  double? _lastEnd;
  double? _lastAxis;
  double? _lastRadius;

  void _invalidateFilter() {
    _shader?.dispose();
    _shader = null;
    _cachedFilter = null;
    _lastStart = null;
    _lastEnd = null;
    _lastAxis = null;
    _lastRadius = null;
  }

  ui.ImageFilter _resolveFilter(
    double startPx,
    double endPx,
    double axis,
    double radiusPx,
  ) {
    final existing = _cachedFilter;
    if (existing != null &&
        _lastStart != null &&
        (startPx - _lastStart!).abs() < 0.25 &&
        (endPx - _lastEnd!).abs() < 0.25 &&
        axis == _lastAxis &&
        (radiusPx - _lastRadius!).abs() < 0.08) {
      return existing;
    }
    final shader = (_shader ??= _program.fragmentShader())
      ..setFloat(2, startPx)
      ..setFloat(3, endPx)
      ..setFloat(4, axis)
      ..setFloat(5, radiusPx);
    _lastStart = startPx;
    _lastEnd = endPx;
    _lastAxis = axis;
    _lastRadius = radiusPx;
    return _cachedFilter = ui.ImageFilter.shader(shader);
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty || _maxRadiusPx <= 0.15) {
      _clipHandle.layer = null;
      _filterHandle.layer = null;
      return;
    }
    final rect = MatrixUtils.transformRect(
      getTransformTo(null),
      Offset.zero & size,
    );
    final topLeft = rect.topLeft * _dpr;
    final bottomRight = rect.bottomRight * _dpr;
    final double startPx;
    final double endPx;
    final double axis;
    switch (_direction) {
      case AxisDirection.up:
        axis = 0.0;
        startPx = bottomRight.dy;
        endPx = topLeft.dy;
      case AxisDirection.down:
        axis = 0.0;
        startPx = topLeft.dy;
        endPx = bottomRight.dy;
      case AxisDirection.left:
        axis = 1.0;
        startPx = bottomRight.dx;
        endPx = topLeft.dx;
      case AxisDirection.right:
        axis = 1.0;
        startPx = topLeft.dx;
        endPx = bottomRight.dx;
    }

    final localClipRect = Offset.zero & size;
    _clipHandle.layer = context.pushClipRect(
      needsCompositing,
      offset,
      localClipRect,
      (innerContext, innerOffset) {
        final filterLayer = (_filterHandle.layer ??= BackdropFilterLayer())
          ..filter = _resolveFilter(startPx, endPx, axis, _maxRadiusPx);
        innerContext.pushLayer(
          filterLayer,
          (_, _) {},
          innerOffset,
          childPaintBounds: innerOffset & size,
        );
      },
      oldLayer: _clipHandle.layer,
    );
  }

  @override
  void dispose() {
    _clipHandle.layer = null;
    _filterHandle.layer = null;
    _invalidateFilter();
    super.dispose();
  }
}
