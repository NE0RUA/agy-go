import 'package:flutter/widgets.dart';

import '../common/progressive_blur.dart';
import 'backdrop.dart';
import 'surfaces.dart';

/// A feathered top fade: fully [color] down to [solidUntil], then eases out to
/// transparent at [height] along an ease-in-out curve.
LinearGradient featherFade({
  required Color color,
  required double height,
  required double solidUntil,
  int samples = 12,
}) {
  final solid = (solidUntil / height).clamp(0.0, 1.0);
  final colors = <Color>[color, color];
  final stops = <double>[0, solid];
  for (var i = 1; i <= samples; i++) {
    final t = i / samples;
    final keep = 1 - Curves.easeInOutCubic.transform(t);
    colors.add(color.withValues(alpha: color.a * keep));
    stops.add(solid + (1 - solid) * t);
  }
  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: colors,
    stops: stops,
  );
}

/// Top progressive blur + feathered page backdrop under edge-to-edge status bar
/// and floating top chrome. Uses [intensity] directly instead of wrapping in `Opacity`.
class TopFade extends StatelessWidget {
  const TopFade({
    super.key,
    required this.height,
    this.intensity = 1.0,
    this.progressiveBlur = true,
    this.blurSigma = 10,
  });

  final double height;
  final double intensity;
  final bool progressiveBlur;
  final double blurSigma;

  @override
  Widget build(BuildContext context) {
    final t = intensity.clamp(0.0, 1.0);
    if (t <= 0.005 || height <= 0) return const SizedBox.shrink();
    return SizedBox(
      height: height,
      width: double.infinity,
      child: BackdropVeil.top(
        height: (height - 16).clamp(0.0, height),
        feather: 16,
        intensity: t,
        progressiveBlur: progressiveBlur,
        blurSigma: blurSigma,
      ),
    );
  }
}

/// Bottom progressive blur + feathered page gradient behind the composer dock
/// or above the edge-to-edge navigation pill on secondary pages.
class BottomFade extends StatelessWidget {
  const BottomFade({
    super.key,
    required this.height,
    this.intensity = 1.0,
    this.blurIntensity,
    this.progressiveBlur = true,
    this.blurSigma = 8,
  });

  final double height;
  final double intensity;
  final double? blurIntensity;
  final bool progressiveBlur;
  final double blurSigma;

  @override
  Widget build(BuildContext context) {
    final t = intensity.clamp(0.0, 1.0);
    final tb = (blurIntensity ?? intensity).clamp(0.0, 1.0);
    if ((t <= 0.005 && tb <= 0.005) || height <= 0) {
      return const SizedBox.shrink();
    }
    final surfaces = DshSurfaces.of(context);
    final bottom = surfaces.backdropBottom;
    final liquid = surfaces.isLiquidGlass;
    final tint = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: liquid
              ? [
                  bottom.withValues(alpha: bottom.a * 0.62 * t),
                  bottom.withValues(alpha: bottom.a * 0.24 * t),
                  bottom.withValues(alpha: 0),
                ]
              : [
                  bottom.withValues(alpha: bottom.a * (progressiveBlur ? 0.86 : 1.0) * t),
                  bottom.withValues(alpha: bottom.a * (progressiveBlur ? 0.52 : 0.85) * t),
                  bottom.withValues(alpha: 0),
                ],
          stops: const [0.0, 0.55, 1.0],
        ),
      ),
    );
    return IgnorePointer(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: progressiveBlur && tb > 0.01
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    ProgressiveBlur(
                      direction: AxisDirection.down,
                      height: height,
                      maxSigma: blurSigma,
                      intensity: tb,
                    ),
                    tint,
                  ],
                )
              : tint,
        ),
      ),
    );
  }
}
