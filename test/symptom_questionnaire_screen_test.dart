import 'package:DengueLens/Screens/symptom_questionnaire_screen.dart';
import 'package:DengueLens/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('renders questionnaire labels using the selected locale', (
    tester,
  ) async {
    final loc = await AppLocalizations.delegate.load(const Locale('tl'));

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('tl'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: const SymptomQuestionnaireScreen(skipBittenQuestion: true),
      ),
    );

    expect(find.text(loc.symptomHighFever), findsOneWidget);
    expect(find.text(loc.symptomHighFeverSub), findsOneWidget);
  });
}
