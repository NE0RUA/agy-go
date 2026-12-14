import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../performance/performance_state.dart';
import '../../state/settings_state.dart';
import '../common/brief_notice.dart';
import '../common/settings_widgets.dart';
import '../shell/page_frame.dart';
import '../theme/theme.dart';
import 'settings_screen.dart';

class PerformancePage extends ConsumerWidget {
  const PerformancePage({super.key});

  String _tierLabel(DeviceTier tier) => switch (tier) {
    DeviceTier.high => '高性能旗舰',
    DeviceTier.medium => '均衡性能',
    DeviceTier.low => '轻量设备',
  };

  String _thermalLabel(PerformanceSnapshot snap, PerformanceDefaults defaults) {
    final status = snap.thermalStatus;
    final statusText = switch (status) {
      null => '等待采样',
      0 => '温度正常',
      1 => '轻度温升',
      2 => '中度温升（触发自动降载）',
      3 => '严重温升（限制高耗特效）',
      4 => '高温临界',
      5 => '紧急温控',
      6 => '过热关机预警',
      _ => '状态 #$status',
    };
    final parts = <String>[statusText];
    if (snap.thermalHeadroom case final headroom?) {
      parts.add('余量 ${(headroom * 100).round()}%');
    }
    if (snap.powerSave) {
      parts.add('系统省电');
    } else if (defaults.lightweight && (status ?? 0) < 2) {
      parts.add('轻快策略已激活');
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(performanceProvider);
    final prefs = ref.watch(performancePrefsProvider);
    final prefsNotifier = ref.read(performancePrefsProvider.notifier);
    final defaults = ref.watch(performanceDefaultsProvider);

    final glassStyle = ref.watch(settingsProvider.select((s) => s.glassStyle));
    final prismAnimated = ref.watch(
      settingsProvider.select((s) => s.prismAuroraAnimated),
    );
    final settingsNotifier = ref.read(settingsProvider.notifier);

    final maxHz = snap.maxRefreshRateHz?.round();
    final tierValue = maxHz != null && maxHz > 0
        ? '${_tierLabel(snap.tier)} · 最高 ${maxHz}Hz'
        : _tierLabel(snap.tier);

    final dsh = DshColors.of(context);
    final theme = Theme.of(context);

    return AppPage.list(
      title: '性能与温控',
      subtitle: const Text('骁龙 / HyperOS 帧率调度、系统热管理感知与玻璃特效负载控制'),
      children: [
        SettingsSection(
          title: '硬件与温控状态',
          footer: Text(
            defaults.lightweight
                ? '当前已自动进入轻快保护：暂停非必要实时模糊与复杂动效以快速降温降耗。'
                : '当系统热余量接近上限或温控达到 Moderate 时会自动退避高负载模糊，冷却 30 秒后平滑恢复。',
            style: theme.textTheme.bodySmall?.copyWith(color: dsh.textTertiary),
          ),
          children: [
            InfoRow(label: '设备分级', value: tierValue),
            InfoRow(label: '系统温控', value: _thermalLabel(snap, defaults)),
            InfoRow(
              label: '当前策略',
              value:
                  '${defaults.blur ? '开启模糊' : '纯色'} · '
                  '${defaults.progressiveBlur ? '渐进模糊' : '纯渐变'} · '
                  '${defaults.fluidMotion ? '灵动动效' : '标准动效'}',
            ),
          ],
        ),
        SettingsSection(
          title: '性能档位与高刷',
          footer: const Text(
            '「智能高刷」在滑动、展开或流式输出时通过系统 Surface.setFrameRate 请求最高刷新率，静止 700ms 后自动归零以让 LTPO 屏幕降频省电。',
          ),
          children: [
            SettingsSegmentTile<PerformanceMode>(
              icon: AppIcons.engine,
              tint: SettingsHues.appearance,
              title: '性能模式',
              segments: const [
                PillSegment(PerformanceMode.auto, '自动'),
                PillSegment(PerformanceMode.full, '全效'),
                PillSegment(PerformanceMode.light, '轻快'),
              ],
              selected: prefs.mode,
              onChanged: (mode) => unawaited(prefsNotifier.setMode(mode)),
            ),
            SettingsSegmentTile<RefreshRateMode>(
              icon: AppIcons.running,
              tint: SettingsHues.appearance,
              title: '屏幕刷新率',
              segments: const [
                PillSegment(RefreshRateMode.auto, '智能高刷'),
                PillSegment(RefreshRateMode.max, '始终高刷'),
                PillSegment(RefreshRateMode.system, '跟随系统'),
              ],
              selected: prefs.refreshRate,
              onChanged: (mode) => unawaited(prefsNotifier.setRefreshRate(mode)),
            ),
          ],
        ),
        SettingsSection(
          title: '玻璃与边缘模糊（MIUIX 风格）',
          footer: Text(glassStyle.description),
          children: [
            SettingsSegmentTile<GlassMaterialStyle>(
              icon: AppIcons.edgeGlow,
              tint: SettingsHues.appearance,
              title: '玻璃材质',
              segments: const [
                PillSegment(GlassMaterialStyle.frosted, '柔雾磨砂'),
                PillSegment(GlassMaterialStyle.liquid, '液态玻璃'),
                PillSegment(GlassMaterialStyle.solid, '纯色省电'),
              ],
              selected: glassStyle,
              onChanged: (style) =>
                  unawaited(settingsNotifier.setGlassStyle(style)),
            ),
            SettingsSwitchTile(
              icon: AppIcons.edgeGlow,
              tint: SettingsHues.appearance,
              title: '顶部与底部渐进模糊',
              subtitle: '页面滚动到顶/底边缘时以单 Pass 着色器呈现 MIUIX 式渐进高斯模糊',
              value: prefs.progressiveBlur ?? defaults.progressiveBlur,
              onChanged: (v) => unawaited(prefsNotifier.setProgressiveBlur(v)),
            ),
            SettingsSwitchTile(
              icon: AppIcons.preview,
              tint: SettingsHues.appearance,
              title: '背景高斯模糊',
              subtitle: '为浮层、顶栏、输入框底座提供实时磨砂模糊；高温时建议关闭',
              value: prefs.blur ?? defaults.blur,
              onChanged: (v) => unawaited(prefsNotifier.setBlur(v)),
            ),
          ],
        ),
        SettingsSection(
          title: '动效与背景极光',
          children: [
            SettingsSwitchTile(
              icon: AppIcons.featured,
              tint: SettingsHues.appearance,
              title: '界面交互动效',
              subtitle: '关闭后立即切换为零时长静态过渡，最省电',
              value: prefs.animations ?? !defaults.reduceMotion,
              onChanged: (v) => unawaited(prefsNotifier.setAnimations(v)),
            ),
            SettingsSwitchTile(
              icon: AppIcons.running,
              tint: SettingsHues.appearance,
              title: '流式灵动动效',
              subtitle: '回弹滚动、抽屉视差与按压弹簧反馈（启用 34ms 帧跃变防护）',
              value: prefs.fluid ?? defaults.fluidMotion,
              onChanged: (v) {
                unawaited(prefsNotifier.setFluid(v));
                unawaited(settingsNotifier.setFluidMotion(v));
              },
            ),
            SettingsSwitchTile(
              icon: AppIcons.theme,
              tint: SettingsHues.appearance,
              title: '主页极光慢速流动',
              subtitle: '开启后以 10 fps 缓慢流动；默认静态首帧 0 fps，最适合 LTPO 息耗控制',
              value: prismAnimated,
              onChanged: (v) =>
                  unawaited(settingsNotifier.setPrismAuroraAnimated(v)),
            ),
            if (prefs.hasEffectOverrides)
              SettingsTile(
                icon: AppIcons.restart,
                tint: SettingsHues.general,
                title: '恢复自动温控默认项',
                subtitle: '清除对渐进模糊、模糊与动效的手动覆盖，交回系统自动调度',
                onTap: () {
                  unawaited(prefsNotifier.resetEffects());
                  showBriefNotice(context, '已恢复为性能与温控自动调度');
                },
              ),
          ],
        ),
      ],
    );
  }
}
