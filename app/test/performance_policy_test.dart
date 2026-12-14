import 'package:agy_go/performance/performance_policy.dart';
import 'package:agy_go/performance/refresh_rate.dart';
import 'package:agy_go/ui/theme/frame_clock.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PerformanceDefaults & Thermal degradation', () {
    test('high-tier cool device enables blur, progressiveBlur, and fluidMotion', () {
      final snap = PerformanceSnapshot.fromMap({
        'sequence': 1,
        'device': {'tier': 'high', 'maxRefreshRateHz': 120.0},
        'thermal': {'lightweight': false, 'powerSave': false, 'status': 0},
      });
      final defaults = PerformanceDefaults.resolve(
        snap,
        const PerformancePrefs(),
      );
      expect(defaults.lightweight, isFalse);
      expect(defaults.blur, isTrue);
      expect(defaults.progressiveBlur, isTrue);
      expect(defaults.fluidMotion, isTrue);
      expect(defaults.reduceMotion, isFalse);
    });

    test('thermal lightweight or powerSave automatically disables blur, progressiveBlur, and fluid', () {
      final snap = PerformanceSnapshot.fromMap({
        'sequence': 2,
        'device': {'tier': 'high', 'maxRefreshRateHz': 120.0},
        'thermal': {'lightweight': true, 'powerSave': false, 'status': 2},
      });
      final defaults = PerformanceDefaults.resolve(
        snap,
        const PerformancePrefs(mode: PerformanceMode.auto),
      );
      expect(defaults.lightweight, isTrue);
      expect(defaults.blur, isFalse);
      expect(defaults.progressiveBlur, isFalse);
      expect(defaults.fluidMotion, isFalse);
      expect(defaults.reduceMotion, isTrue);
    });

    test('user progressiveBlur override respects animations & blur gates', () {
      final snap = PerformanceSnapshot.fromMap({
        'sequence': 3,
        'device': {'tier': 'high'},
        'thermal': {'lightweight': true},
      });
      final dNoBlur = PerformanceDefaults.resolve(
        snap,
        const PerformancePrefs(blur: false, animations: true, progressiveBlur: true),
      );
      expect(dNoBlur.progressiveBlur, isFalse);

      final dEnabled = PerformanceDefaults.resolve(
        snap,
        const PerformancePrefs(blur: true, animations: true, progressiveBlur: true),
      );
      expect(dEnabled.progressiveBlur, isTrue);
    });
  });

  group('FrameClock & RefreshRateService', () {
    test('FrameClock limits single heavy frame jumps when enabled', () {
      final clock = FrameClock(maxStep: const Duration(milliseconds: 34));
      clock.enabled = true;
      expect(
        clock.adjust(const Duration(milliseconds: 10)),
        const Duration(milliseconds: 10),
      );
      expect(
        clock.adjust(const Duration(milliseconds: 200)),
        const Duration(milliseconds: 44),
      );
      expect(
        clock.adjust(const Duration(milliseconds: 216)),
        const Duration(milliseconds: 60),
      );
    });

    test('RefreshRateService votes active only after consecutive motion frames', () {
      final calls = <String>[];
      RefreshRateService.channel = RefreshRateService.channel;
      RefreshRateService.instance.resetForTest();
      RefreshRateService.operatingSystem = 'android';
      var t = DateTime(2026, 12, 13, 12, 0, 0);
      RefreshRateService.clockNow = () => t;

      RefreshRateService.instance.frameForTest(const Duration(milliseconds: 16));
      RefreshRateService.instance.frameForTest(const Duration(milliseconds: 24));
      RefreshRateService.instance.frameForTest(const Duration(milliseconds: 32));
      expect(RefreshRateService.instance.mode, RefreshRateMode.auto);
      expect(calls, isEmpty);
      RefreshRateService.instance.resetForTest();
    });
  });
}
