import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/pet_state.dart';
import '../theme/theme.dart';

/// Shared decoded texture cache for the v13 dual-form 极其喵 pixel-art
/// sprite atlases (`504×864`, 7 columns × 12 rows of `72×72` frames).
class GeminiPetAtlasCache {
  GeminiPetAtlasCache._();

  static const String normalAsset = 'assets/pet/gemini_normal_atlas.png';
  static const String prismAsset = 'assets/pet/gemini_prism_atlas.png';
  static const double cellSize = 72.0;

  static ui.Image? _normalImage;
  static ui.Image? _prismImage;
  static Future<ui.Image?>? _normalFuture;
  static Future<ui.Image?>? _prismFuture;

  static ui.Image? peek({required bool isPrism}) =>
      isPrism ? _prismImage : _normalImage;

  static Future<ui.Image?> load({required bool isPrism}) {
    if (isPrism) {
      if (_prismImage != null) return Future<ui.Image?>.value(_prismImage);
      return _prismFuture ??= _decode(prismAsset).then((img) {
        _prismImage = img;
        if (img == null) _prismFuture = null;
        return img;
      });
    } else {
      if (_normalImage != null) return Future<ui.Image?>.value(_normalImage);
      return _normalFuture ??= _decode(normalAsset).then((img) {
        _normalImage = img;
        if (img == null) _normalFuture = null;
        return img;
      });
    }
  }

  static Future<ui.Image?> _decode(String assetPath) async {
    try {
      final data = await rootBundle.load(assetPath);
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      final codec = await ui.instantiateImageCodec(bytes);
      try {
        final frame = await codec.getNextFrame();
        return frame.image;
      } finally {
        codec.dispose();
      }
    } catch (_) {
      return null;
    }
  }
}

/// Crisp nearest-neighbor animated sprite widget rendering 极其喵 across
/// all 12 moods in Normal or Prism form.
class GeminiPixelSprite extends StatefulWidget {
  const GeminiPixelSprite({
    super.key,
    required this.mood,
    this.size = 68,
    this.isPrism = false,
    this.flipX = false,
    this.landSquash = 0,
    this.pokeBounce = 0,
    this.showShadow = true,
  });

  final PetMood mood;
  final double size;
  final bool isPrism;
  final bool flipX;
  final double landSquash;
  final double pokeBounce;
  final bool showShadow;

  @override
  State<GeminiPixelSprite> createState() => _GeminiPixelSpriteState();
}

class _GeminiPixelSpriteState extends State<GeminiPixelSprite>
    with WidgetsBindingObserver {
  Timer? _frameTimer;
  DateTime? _lastStepAt;
  double _frameAccumMs = 0;
  int _seqIndex = 0;
  double _elapsedSec = 0;
  double _morphFlash = 0;
  ui.Image? _atlas;

  bool _reducedMotion = false;
  bool _tickerEnabled = true;
  AppLifecycleState _lifecycle = AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _atlas = GeminiPetAtlasCache.peek(isPrism: widget.isPrism);
    unawaited(_ensureAtlasLoaded(widget.isPrism));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = AppMotion.reduced(context);
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant GeminiPixelSprite oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mood != widget.mood) {
      _seqIndex = 0;
      _frameAccumMs = 0;
    }
    if (oldWidget.isPrism != widget.isPrism) {
      _morphFlash = 1.0;
      final cached = GeminiPetAtlasCache.peek(isPrism: widget.isPrism);
      if (cached != null) {
        _atlas = cached;
      }
      unawaited(_ensureAtlasLoaded(widget.isPrism));
    }
    _syncTimer();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    _syncTimer();
  }

  Future<void> _ensureAtlasLoaded(bool isPrism) async {
    final img = await GeminiPetAtlasCache.load(isPrism: isPrism);
    if (!mounted || widget.isPrism != isPrism) return;
    if (_atlas != img) {
      setState(() => _atlas = img);
    }
  }

  Duration? get _desiredInterval {
    if (_reducedMotion ||
        !_tickerEnabled ||
        _lifecycle != AppLifecycleState.resumed) {
      return null;
    }
    if (_morphFlash > 0) {
      return const Duration(milliseconds: 40);
    }
    final seq = widget.mood.frameSequence;
    if (seq.length > 1) {
      final ms = widget.isPrism
          ? math.min(widget.mood.frameMs, 140)
          : math.max(90, widget.mood.frameMs);
      return Duration(milliseconds: ms);
    }
    if (widget.isPrism) {
      return const Duration(milliseconds: 180);
    }
    return null;
  }

  void _syncTimer([Duration? forceInterval]) {
    final next = forceInterval ?? _desiredInterval;
    if (next == null) {
      _frameTimer?.cancel();
      _frameTimer = null;
      _lastStepAt = null;
      return;
    }
    // Always re-schedule cleanly so mood/morph cadence switches take effect immediately.
    _frameTimer?.cancel();
    _lastStepAt = DateTime.now();
    _frameTimer = Timer.periodic(next, (_) => _onStep());
  }

  void _onStep() {
    if (!mounted || _desiredInterval == null) {
      _syncTimer();
      return;
    }
    final now = DateTime.now();
    final prev = _lastStepAt ?? now;
    _lastStepAt = now;
    final dtSec = (now.difference(prev).inMicroseconds / 1000000.0).clamp(
      0.0,
      0.25,
    );
    _elapsedSec = (_elapsedSec + dtSec) % 6283.185307;

    var dirty = widget.isPrism;
    final hadFlash = _morphFlash > 0;
    if (_morphFlash > 0) {
      _morphFlash = math.max(0.0, _morphFlash - dtSec * 2.4);
      dirty = true;
    }

    final seq = widget.mood.frameSequence;
    if (seq.length > 1) {
      _frameAccumMs += dtSec * 1000.0;
      final stepMs = widget.mood.frameMs.toDouble();
      if (_frameAccumMs >= stepMs) {
        final advance = (_frameAccumMs / stepMs).floor();
        _frameAccumMs -= advance * stepMs;
        _seqIndex = (_seqIndex + advance) % seq.length;
        dirty = true;
      }
    }

    if (hadFlash && _morphFlash <= 0) {
      _syncTimer();
    }
    if (dirty && mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _frameTimer?.cancel();
    _frameTimer = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final seq = widget.mood.frameSequence;
    final col = seq[_seqIndex % seq.length];
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _GeminiPixelPainter(
          atlas: _atlas,
          mood: widget.mood,
          col: col,
          isPrism: widget.isPrism,
          flipX: widget.flipX,
          elapsedSec: _elapsedSec,
          morphFlash: _morphFlash,
          landSquash: widget.landSquash,
          pokeBounce: widget.pokeBounce,
          showShadow: widget.showShadow,
        ),
      ),
    );
  }
}

class _GeminiPixelPainter extends CustomPainter {
  const _GeminiPixelPainter({
    required this.atlas,
    required this.mood,
    required this.col,
    required this.isPrism,
    required this.flipX,
    required this.elapsedSec,
    required this.morphFlash,
    required this.landSquash,
    required this.pokeBounce,
    required this.showShadow,
  });

  final ui.Image? atlas;
  final PetMood mood;
  final int col;
  final bool isPrism;
  final bool flipX;
  final double elapsedSec;
  final double morphFlash;
  final double landSquash;
  final double pokeBounce;
  final bool showShadow;

  void _drawPixelStar(
    Canvas canvas,
    double cx,
    double cy,
    double radius,
    Color color,
    double alpha,
  ) {
    final r = math.max(1.0, radius.roundToDouble());
    final x = cx.roundToDouble();
    final y = cy.roundToDouble();
    final paint = Paint()
      ..isAntiAlias = false
      ..color = color.withValues(alpha: alpha);
    canvas.drawRect(Rect.fromLTWH(x - r, y, r * 2 + 1, 1), paint);
    canvas.drawRect(Rect.fromLTWH(x, y - r, 1, r * 2 + 1), paint);
    canvas.drawRect(
      Rect.fromLTWH(x, y, 1, 1),
      Paint()
        ..isAntiAlias = false
        ..color = Colors.white.withValues(alpha: alpha),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final sz = size.shortestSide;
    final cx = size.width / 2;
    final bottomY = size.height - math.max(2.0, sz * 0.04);

    // Ground shadow
    if (showShadow) {
      final shadowRx = mood == PetMood.sleeping
          ? sz * 0.34
          : (mood == PetMood.drag ? sz * 0.16 : sz * 0.24);
      final shadowRy = math.max(2.0, sz * 0.052);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(cx, bottomY),
          width: shadowRx * 2,
          height: shadowRy * 2,
        ),
        Paint()
          ..color = isPrism
              ? const Color(0x3838BDF8)
              : const Color(0x284F46E5),
      );
    }

    // Orbiting 4-pt pixel Gemini stars in Prism form
    if (isPrism) {
      final orbitCy = size.height * 0.50;
      final orbitRx = sz * 0.45;
      final orbitRy = sz * 0.16;
      const starColors = <Color>[
        Color(0xFF67E8F9),
        Color(0xFFF472B6),
        Color(0xFFFDE047),
      ];
      final starR = sz >= 80 ? 3.0 : 2.0;
      for (var k = 0; k < 3; k++) {
        final ang = elapsedSec * 1.65 + (k * math.pi * 2 / 3);
        final ox = cx + math.cos(ang) * orbitRx;
        final oy = orbitCy + math.sin(ang) * orbitRy;
        _drawPixelStar(canvas, ox, oy, starR, starColors[k], 0.88);
      }
    }

    final img = atlas;
    if (img == null) {
      // Minimal pixel-star fallback during first-frame async image decode
      _drawPixelStar(
        canvas,
        cx,
        size.height * 0.52,
        math.max(4.0, sz * 0.16),
        isPrism ? const Color(0xFF38BDF8) : const Color(0xFF6366F1),
        0.9,
      );
      return;
    }

    // Squash / stretch & poke bounce anchored at bottom-center
    final sx = 1.0 + landSquash * 0.16 - pokeBounce * 0.08;
    final sy = 1.0 - landSquash * 0.14 + pokeBounce * 0.11;
    final pokeLift = pokeBounce * sz * 0.09;

    canvas.save();
    canvas.translate(cx, bottomY - pokeLift);
    canvas.scale(flipX ? -sx : sx, sy);

    final src = Rect.fromLTWH(
      col * GeminiPetAtlasCache.cellSize,
      mood.atlasRow * GeminiPetAtlasCache.cellSize,
      GeminiPetAtlasCache.cellSize,
      GeminiPetAtlasCache.cellSize,
    );
    final dst = Rect.fromLTWH(-sz / 2, -sz, sz, sz);
    final spritePaint = Paint()
      ..filterQuality = FilterQuality.none
      ..isAntiAlias = false;

    canvas.drawImageRect(img, src, dst, spritePaint);
    canvas.restore();

    // Morph flash ring when transitioning Normal <-> Prism
    if (morphFlash > 0) {
      final ringR = sz * (0.28 + (1.0 - morphFlash) * 0.28);
      canvas.drawCircle(
        Offset(cx, size.height * 0.52),
        ringR,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..color = (isPrism
                  ? const Color(0xFF67E8F9)
                  : const Color(0xFFA5B4FC))
              .withValues(alpha: (morphFlash * 0.75).clamp(0.0, 1.0)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GeminiPixelPainter oldDelegate) =>
      oldDelegate.atlas != atlas ||
      oldDelegate.mood != mood ||
      oldDelegate.col != col ||
      oldDelegate.isPrism != isPrism ||
      oldDelegate.flipX != flipX ||
      oldDelegate.morphFlash != morphFlash ||
      oldDelegate.landSquash != landSquash ||
      oldDelegate.pokeBounce != pokeBounce ||
      oldDelegate.showShadow != showShadow ||
      (isPrism && oldDelegate.elapsedSec != elapsedSec);
}
