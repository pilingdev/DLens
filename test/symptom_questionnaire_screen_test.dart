import 'package:DengueLens/Screens/symptom_questionnaire_screen.dart';
import 'package:DengueLens/Screens/symptom_result_screen.dart';
import 'package:DengueLens/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _buildTestApp(
  Widget home, {
  Locale locale = const Locale('en'),
}) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  );
}

void main() {
  testWidgets('renders questionnaire labels using the selected locale', (
    tester,
  ) async {
    final loc = await AppLocalizations.delegate.load(const Locale('tl'));

    await tester.pumpWidget(
      _buildTestApp(
        const SymptomQuestionnaireScreen(skipBittenQuestion: true),
        locale: const Locale('tl'),
      ),
    );

    expect(find.text(loc.symptomHighFever), findsOneWidget);
    expect(find.text(loc.symptomHighFeverSub), findsOneWidget);
  });

  testWidgets(
    'direct visit asks bite question and Yes adds +2 bonus when symptoms selected',
    (tester) async {
      final loc = await AppLocalizations.delegate.load(const Locale('en'));

      await tester.pumpWidget(
        _buildTestApp(const SymptomQuestionnaireScreen()),
      );

      // Bite question appears first
      expect(find.text(loc.bittenByVectorQuestion), findsOneWidget);
      await tester.tap(find.text(loc.yesBitten));
      await tester.pumpAndSettle();

      // Status banner reflects Yes (+2)
      expect(find.text(loc.biteStatusYes), findsOneWidget);

      // Select High Fever (weight 3) + bite bonus (2) = 5 -> MODERATE RISK
      await tester.tap(find.text(loc.symptomHighFever));
      await tester.pump();
      await tester.tap(find.text(loc.submitAssessment));
      await tester.pumpAndSettle();

      expect(find.byType(SymptomResultScreen), findsOneWidget);
      expect(find.text('MODERATE RISK'), findsOneWidget);
      expect(find.text(loc.reportedVectorBiteBonusNote(2)), findsOneWidget);
    },
  );

  testWidgets(
    'direct visit No answer proceeds to checklist with 0 bonus and does not pop',
    (tester) async {
      final loc = await AppLocalizations.delegate.load(const Locale('en'));

      await tester.pumpWidget(
        _buildTestApp(const SymptomQuestionnaireScreen()),
      );

      await tester.tap(find.text(loc.noNotBitten));
      await tester.pumpAndSettle();

      // Still on questionnaire, now showing checklist with No banner
      expect(find.text(loc.biteStatusNo), findsOneWidget);

      // Select High Fever (weight 3) + 0 bonus = 3 -> LOW RISK
      await tester.tap(find.text(loc.symptomHighFever));
      await tester.pump();
      await tester.tap(find.text(loc.submitAssessment));
      await tester.pumpAndSettle();

      expect(find.byType(SymptomResultScreen), findsOneWidget);
      expect(find.text('LOW RISK'), findsOneWidget);
      expect(find.text(loc.reportedVectorBiteBonusNote(2)), findsNothing);
    },
  );

  testWidgets(
    'direct visit Yes with No Symptoms selected keeps bonus at 0',
    (tester) async {
      final loc = await AppLocalizations.delegate.load(const Locale('en'));

      await tester.pumpWidget(
        _buildTestApp(const SymptomQuestionnaireScreen()),
      );

      await tester.tap(find.text(loc.yesBitten));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text(loc.noSymptomsTitle),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text(loc.noSymptomsTitle));
      await tester.pump();
      await tester.tap(find.text(loc.submitAssessment));
      await tester.pumpAndSettle();

      expect(find.byType(SymptomResultScreen), findsOneWidget);
      expect(find.text('LOW RISK'), findsNothing);
      expect(find.text('MODERATE RISK'), findsNothing);
      expect(find.text(loc.reportedVectorBiteBonusNote(2)), findsNothing);
    },
  );

  testWidgets(
    'scan-origin albopictus visit skips bite question and adds +2 bonus',
    (tester) async {
      final loc = await AppLocalizations.delegate.load(const Locale('en'));

      await tester.pumpWidget(
        _buildTestApp(
          const SymptomQuestionnaireScreen(
            mosquitoType: 'Aedes albopictus',
            skipBittenQuestion: true,
          ),
        ),
      );

      expect(find.text(loc.bittenByVectorQuestion), findsNothing);

      // Select High Fever (weight 3) + albopictus (+2) = 5 -> MODERATE RISK
      await tester.tap(find.text(loc.symptomHighFever));
      await tester.pump();
      await tester.tap(find.text(loc.submitAssessment));
      await tester.pumpAndSettle();

      expect(find.byType(SymptomResultScreen), findsOneWidget);
      expect(find.text('MODERATE RISK'), findsOneWidget);
      expect(
        find.text(loc.vectorBonusNote('Aedes albopictus', 2)),
        findsOneWidget,
      );
    },
  );
}
