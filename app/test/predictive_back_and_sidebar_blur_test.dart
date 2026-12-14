import 'dart:async';

import 'package:agy_go/state/settings_state.dart';
import 'package:agy_go/ui/theme/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('Predictive back setting and transition guard', () {
    test('SettingsController defaults predictiveBack to true and persists updates', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(settingsProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(container.read(settingsProvider).predictiveBack, isTrue);

      await container.read(settingsProvider.notifier).setPredictiveBack(false);
      expect(container.read(settingsProvider).predictiveBack, isFalse);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('agy.predictiveBack'), isFalse);

      await container.read(settingsProvider.notifier).setPredictiveBack(true);
      expect(container.read(settingsProvider).predictiveBack, isTrue);
      expect(prefs.getBool('agy.predictiveBack'), isTrue);
    });

    testWidgets(
      'AppPageTransitionsBuilder mounts edge back strip only when predictiveBack is enabled and still pops when disabled',
      (tester) async {
        Future<void> pumpRoute({required bool predictiveBack}) async {
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey<bool>(predictiveBack),
              theme: buildLightTheme(accent: AppAccent.mist),
              builder: (context, child) => AppMotionScope(
                fluid: true,
                predictiveBack: predictiveBack,
                child: child!,
              ),
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => unawaited(
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const Scaffold(
                            body: Center(child: Text('secondary-page')),
                          ),
                        ),
                      ),
                    ),
                    child: const Text('open-secondary'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('open-secondary'));
          await tester.pumpAndSettle();
          expect(find.text('secondary-page'), findsOneWidget);
        }

        final edgeStripFinder = find.byWidgetPredicate(
          (w) => w is PositionedDirectional && w.start == 0 && w.width == 20.0,
        );

        await pumpRoute(predictiveBack: true);
        expect(edgeStripFinder, findsOneWidget);

        await pumpRoute(predictiveBack: false);
        expect(edgeStripFinder, findsNothing);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('secondary-page'), findsNothing);
        expect(find.text('open-secondary'), findsOneWidget);
      },
    );
  });

  group('Sidebar live Gaussian blur', () {
    testWidgets(
      'SlidingGlass with liveBlur enables BackdropFilter immediately while sliding and unmounts when closed',
      (tester) async {
        final motion = ValueNotifier<double>(0.0);
        addTearDown(motion.dispose);
        final anim = Animation.fromValueListenable(motion);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildLightTheme(
              accent: AppAccent.mist,
              glassStyle: GlassMaterialStyle.frosted,
              glassTransparency: 0.85,
            ),
            home: Scaffold(
              body: SlidingGlass(
                motion: anim,
                tier: GlassTier.sheet,
                borderRadius: AppShape.radiusXl,
                liveBlur: true,
                child: const Text('sidebar-body'),
              ),
            ),
          ),
        );

        // Closed (motion == 0): backdrop blur is unmounted to save GPU.
        expect(find.byType(BackdropFilter), findsNothing);

        // Starting to slide out (motion == 0.05): blur activates immediately.
        motion.value = 0.05;
        await tester.pump();
        expect(find.byType(BackdropFilter), findsOneWidget);
        expect(
          tester.widget<BackdropFilter>(find.byType(BackdropFilter)).enabled,
          isTrue,
        );
        expect(
          tester.widget<GlassSurface>(find.byType(GlassSurface)).settled,
          equals(1.0),
        );

        // Mid-slide (motion == 0.35): blur stays active in real time.
        motion.value = 0.35;
        await tester.pump();
        expect(find.byType(BackdropFilter), findsOneWidget);
        expect(
          tester.widget<GlassSurface>(find.byType(GlassSurface)).settled,
          equals(1.0),
        );

        // Fully closed again: blur unmounts cleanly.
        motion.value = 0.0;
        await tester.pump();
        expect(find.byType(BackdropFilter), findsNothing);
      },
    );
  });
}
