import 'dart:io';

import 'package:DengueLens/Screens/dengue_lens_home.dart';
import 'package:DengueLens/l10n/app_localizations.dart';
import 'package:DengueLens/services/tutorial_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  late Directory hiveDirectory;

  setUpAll(() async {
    hiveDirectory = await Directory.systemTemp.createTemp('dengue_home_test');
    Hive.init(hiveDirectory.path);
    await TutorialService().init();
    await TutorialService().markTutorialSeen();
    await TutorialService().markDisclaimerSeen();
  });

  tearDownAll(() async {
    await Hive.close();
    await hiveDirectory.delete(recursive: true);
  });

  testWidgets('shows an error and does not start a scan without the model', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: const DengueLensHome(modelReady: false),
      ),
    );
    await tester.pumpAndSettle();

    final loc = AppLocalizations.of(
      tester.element(find.byType(DengueLensHome)),
    )!;
    await tester.tap(find.text(loc.scanMosquito));
    await tester.pump();

    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text(loc.modelNotReady), findsWidgets);
  });
}
