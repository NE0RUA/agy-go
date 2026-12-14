// Adapted from DSH Go (AGPL-3.0) and compose-miuix-ui/miuix — see THIRD_PARTY_NOTICES.md.

import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../common/side_insets.dart';
import '../theme/theme.dart';

/// Standard frame for every secondary page in AGY Go (DSH Go AppPage + MIUIX top/bottom
/// scroll-driven progressive blur under visible edge-to-edge system bars).
class AppPage extends StatefulWidget {
  const AppPage({
    super.key,
    required this.title,
    this.subtitle,
    this.hero,
    this.slivers = const [],
    this.actions = const [],
    this.showLargeTitle = true,
    this.padBottom = true,
    this.solidBar = true,
    this.leading,
    this.controller,
    this.selectableBody = false,
  });

  final String title;
  final Widget? subtitle;
  final Widget? hero;
  final List<Widget> slivers;
  final List<Widget> actions;
  final bool showLargeTitle;
  final bool padBottom;
  final bool solidBar;
  final Widget? leading;
  final ScrollController? controller;
  final bool selectableBody;

  static const contentWidth = AppSpace.readingWidth;

  static double sideFor(double width, {double inset = 0}) =>
      math.max(inset, (width - contentWidth) / 2).floorToDouble();

  static Widget list({
    Key? key,
    required String title,
    Widget? subtitle,
    Widget? hero,
    required List<Widget> children,
    List<Widget> actions = const [],
    bool solidBar = true,
    bool padBottom = true,
    ScrollController? controller,
    bool selectableBody = false,
  }) => AppPage(
    key: key,
    title: title,
    subtitle: subtitle,
    hero: hero,
    actions: actions,
    solidBar: solidBar,
    padBottom: padBottom,
    controller: controller,
    selectableBody: selectableBody,
    slivers: [SliverList.list(children: children)],
  );

  @override
  State<AppPage> createState() => _AppPageState();
}

class _AppPageState extends State<AppPage> {
  static const _maxHeaderHeight = 400.0;
  ScrollController? _ownedController;
  ScrollController get _controller =>
      widget.controller ?? (_ownedController ??= ScrollController());
  final _offset = ValueNotifier(0.0);
  final _bottomOverflow = ValueNotifier(0.0);
  final _headerKey = GlobalKey();
  double _headerHeight = 56;
  bool _pendingMetricsSync = false;

  void _syncScrollOffset() {
    if (!_controller.hasClients) {
      _applyScrollValues(0.0, 0.0);
      return;
    }
    _syncScrollMetrics(_controller.position);
  }

  void _applyScrollValues(double topNext, double bottomNext) {
    if (_offset.value != topNext) {
      _offset.value = topNext;
    }
    if ((_bottomOverflow.value - bottomNext).abs() > 0.01) {
      _bottomOverflow.value = bottomNext;
    }
  }

  void _syncScrollMetrics(ScrollMetrics metrics) {
    final topNext = math.min(math.max(0.0, metrics.pixels), _maxHeaderHeight);
    final remaining = metrics.maxScrollExtent - metrics.pixels;
    final bottomNext = (remaining / 24.0).clamp(0.0, 1.0);
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (!_pendingMetricsSync) {
        _pendingMetricsSync = true;
        SchedulerBinding.instance.addPostFrameCallback((_) {
          _pendingMetricsSync = false;
          if (!mounted) return;
          if (_controller.hasClients) {
            final pos = _controller.position;
            _applyScrollValues(
              math.min(math.max(0.0, pos.pixels), _maxHeaderHeight),
              ((pos.maxScrollExtent - pos.pixels) / 24.0).clamp(0.0, 1.0),
            );
          } else {
            _applyScrollValues(topNext, bottomNext);
          }
        });
      }
      return;
    }
    _applyScrollValues(topNext, bottomNext);
  }

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncScrollOffset);
  }

  @override
  void didUpdateWidget(covariant AppPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      (oldWidget.controller ?? _ownedController)?.removeListener(
        _syncScrollOffset,
      );
      if (widget.controller != null && _ownedController != null) {
        _ownedController!.dispose();
        _ownedController = null;
      }
      _controller.addListener(_syncScrollOffset);
      _syncScrollOffset();
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_syncScrollOffset);
    _ownedController?.dispose();
    _offset.dispose();
    _bottomOverflow.dispose();
    super.dispose();
  }

  bool get _hasHeader => widget.hero != null || widget.showLargeTitle;

  void _measureHeader() {
    final box = _headerKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      _headerHeight = box.size.height.clamp(40.0, _maxHeaderHeight);
    }
  }

  double _headerOpacity(double offset) =>
      (1 - offset / (_headerHeight * 0.6)).clamp(0.0, 1.0);

  double _barTitle(double offset) {
    if (!_hasHeader) return 1;
    return ((offset - _headerHeight * 0.4) / 20).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _measureHeader();
    });
    final theme = Theme.of(context);
    final padding = MediaQuery.paddingOf(context);
    final topInset = math.max(padding.top, 8.0);
    const barHeight = 56.0;
    final top = topInset + barHeight;
    final bottomBlurHeight = math.max(padding.bottom, 12.0) + 28.0;
    final inset = sideInsetFor(padding);
    final side = EdgeInsets.symmetric(
      horizontal: AppPage.sideFor(MediaQuery.sizeOf(context).width, inset: inset),
    );
    Widget? header;
    if (widget.hero case final hero?) {
      header = hero;
    } else if (widget.showLargeTitle) {
      header = Padding(
        padding: const EdgeInsets.fromLTRB(24, 6, 24, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              namesRoute: true,
              child: Text(widget.title, style: theme.textTheme.headlineLarge),
            ),
            if (widget.subtitle case final subtitle?) ...[
              const SizedBox(height: 4),
              DefaultTextStyle.merge(
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                child: subtitle,
              ),
            ],
          ],
        ),
      );
    }

    Widget scrollBody = NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) {
        if (n.depth == 0) _syncScrollMetrics(n.metrics);
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.depth == 0) _syncScrollMetrics(n.metrics);
          return false;
        },
        child: CustomScrollView(
          controller: _controller,
          physics: AppMotion.scrollPhysics(context),
          slivers: [
            SliverToBoxAdapter(child: SizedBox(height: top)),
            if (header != null)
              SliverPadding(
                padding: side,
                sliver: SliverToBoxAdapter(
                  child: ValueListenableBuilder<double>(
                    valueListenable: _offset,
                    builder: (context, offset, child) => Opacity(
                      opacity: _headerOpacity(offset),
                      alwaysIncludeSemantics: true,
                      child: TickerMode(
                        enabled: _headerOpacity(offset) > 0,
                        child: Transform.scale(
                          scale: 1 + (-offset / 900).clamp(0.0, 0.1),
                          alignment: AlignmentDirectional.topStart,
                          child: child,
                        ),
                      ),
                    ),
                    child: KeyedSubtree(key: _headerKey, child: header),
                  ),
                ),
              ),
            for (final sliver in widget.slivers)
              SliverPadding(padding: side, sliver: sliver),
            if (widget.padBottom)
              SliverToBoxAdapter(
                child: SizedBox(height: padding.bottom + 32),
              ),
          ],
        ),
      ),
    );
    if (widget.selectableBody) {
      scrollBody = SelectionArea(child: scrollBody);
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dshSystemOverlay(theme.brightness),
      child: AppBackdrop(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: [
              RepaintBoundary(child: scrollBody),
              // Top progressive blur + feathered scrim under status bar & top chrome.
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: ValueListenableBuilder<double>(
                  valueListenable: _offset,
                  builder: (context, offset, _) {
                    final t = (offset / 24).clamp(0.0, 1.0);
                    return widget.solidBar
                        ? BackdropVeil.top(
                            height: top,
                            feather: 14,
                            intensity: t,
                            progressiveBlur: true,
                            blurSigma: 10,
                          )
                        : TopFade(height: top + 16, intensity: t);
                  },
                ),
              ),
              // Bottom MIUIX-style progressive blur & fade above edge-to-edge gesture bar.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: ValueListenableBuilder<double>(
                  valueListenable: _bottomOverflow,
                  builder: (context, tBottom, _) => BottomFade(
                    height: bottomBlurHeight,
                    intensity: tBottom,
                    blurSigma: 8,
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: topInset,
                height: barHeight,
                child: BackdropGroup(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12 + inset),
                    child: NavigationToolbar(
                      centerMiddle: true,
                      middleSpacing: 8,
                      leading: Center(
                        widthFactor: 1,
                        child: widget.leading ??
                            GlassIconButton(
                              icon: AppIcons.back,
                              tooltip: '返回',
                              onPressed: () => Navigator.of(context).maybePop(),
                            ),
                      ),
                      middle: ValueListenableBuilder<double>(
                        valueListenable: _offset,
                        builder: (context, offset, child) {
                          final t = _barTitle(offset);
                          return Opacity(
                            opacity: t,
                            child: Transform.translate(
                              offset: Offset(0, 6 * (1 - t)),
                              child: child,
                            ),
                          );
                        },
                        child: Semantics(
                          header: !_hasHeader,
                          child: Text(
                            widget.title,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                      ),
                      trailing: widget.actions.isEmpty
                          ? const SizedBox(width: 44)
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 8,
                              children: widget.actions,
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 44dp round chrome-glass button used across top bars and drawers.
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.grouped = true,
    this.tier = GlassTier.chrome,
    this.size = 44,
    this.iconSize = 22,
    this.glyph,
    this.badge,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final bool grouped;
  final GlassTier tier;
  final double size;
  final double iconSize;
  final Widget? glyph;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final button = SizedBox.square(
      dimension: size,
      child: GlassSurface(
        tier: tier,
        circle: true,
        grouped: grouped,
        onTap: onPressed,
        child: Center(
          child:
              glyph ??
              Icon(
                icon,
                size: iconSize,
                color: onPressed == null
                    ? scheme.onSurface.withValues(alpha: 0.38)
                    : scheme.onSurface,
              ),
        ),
      ),
    );
    final withBadge = badge == null
        ? button
        : Stack(
            clipBehavior: Clip.none,
            children: [
              button,
              Positioned(right: -2, top: -2, child: badge!),
            ],
          );
    return tooltip == null
        ? withBadge
        : Tooltip(message: tooltip!, child: withBadge);
  }
}
