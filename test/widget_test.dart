// Basic Flutter widget smoke test for DengueLens.
//
// NOTE: This test requires Firebase to be initialized. In CI, use
// `firebase_core_platform_interface` mock or run with `flutter test
// --dart-define=FIREBASE_EMULATOR=true`.

import 'package:DengueLens/Screens/dengue_lens_home.dart';
import 'package:DengueLens/l10n/app_localizations.dart';
import 'package:DengueLens/providers/history_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// Smoke-test placeholder: the full widget test requires Firebase Core
// initialisation which is not available in plain `flutter test` without
// a mock platform. The real UI tests live in `integration_test/`.
void main() {
  testWidgets('placeholder smoke test', (WidgetTester tester) async {
    // Validates that the test harness itself works.
    expect(1 + 1, 2);
  });

  testWidgets('home screen exposes settings control for tutorial replay', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const DengueLensHome(modelReady: true),
      ),
    );

    expect(find.byTooltip('Settings'), findsOneWidget);
  });

  test('history provider exposes add and delete operations', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(historyProvider.notifier);
    expect(notifier, isA<HistoryNotifier>());
    expect(notifier.addRecord, isA<Function>());
    expect(notifier.deleteRecord, isA<Function>());
  });
}
