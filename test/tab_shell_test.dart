import 'dart:io';

import 'package:DengueLens/Screens/dengue_lens_history.dart';
import 'package:DengueLens/Screens/dengue_lens_home.dart';
import 'package:DengueLens/Screens/educational_library_screen.dart';
import 'package:DengueLens/l10n/app_localizations.dart';
import 'package:DengueLens/services/tutorial_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  late Directory hiveDirectory;

  setUpAll(() async {
    hiveDirectory = await Directory.systemTemp.createTemp('dengue_tab_test');
    Hive.init(hiveDirectory.path);
    await TutorialService().init();
    await TutorialService().markTutorialSeen();
    await TutorialService().markDisclaimerSeen();
  });

  tearDownAll(() async {
    await Hive.close();
    await hiveDirectory.delete(recursive: true);
  });

  testWidgets('navigation bar switches tabs without pushing routes', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const DengueLensHome(modelReady: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(DengueLensHistory), findsNothing);

    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();

    expect(find.byType(DengueLensHistory), findsOneWidget);
    expect(find.text('Scan History'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    expect(navigator.canPop(), isFalse);
  });

  testWidgets('opens a later tab directly without building earlier tabs', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const DengueLensHome(modelReady: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();

    expect(find.byType(EducationalLibraryScreen), findsOneWidget);
    expect(find.byType(DengueLensHistory), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);

    // The omitted Home/History/Map/Assessment tabs must still be represented
    // in the stack so the selected index is valid.
    final stack = tester.widget<IndexedStack>(find.byType(IndexedStack));
    expect(stack.index, 4);
    expect(stack.children, hasLength(5));

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    expect(navigator.canPop(), isFalse);
  });
}
