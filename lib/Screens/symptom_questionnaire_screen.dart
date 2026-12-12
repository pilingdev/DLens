import 'package:DengueLens/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import '../services/symptom_assessor.dart';
import 'educational_library_screen.dart';
import 'symptom_result_screen.dart';

/// Symptom questionnaire screen with weighted scoring — unified 8 symptom checklist.
class SymptomQuestionnaireScreen extends StatefulWidget {
  /// The mosquitoType label from the scan result (e.g. Aedes aegypti).
  /// Pass null when opening from the bottom nav without a prior scan.
  final String? mosquitoType;
  final bool skipBittenQuestion;

  const SymptomQuestionnaireScreen({
    super.key,
    this.mosquitoType,
    this.skipBittenQuestion = false,
  });

  @override
  State<SymptomQuestionnaireScreen> createState() =>
      _SymptomQuestionnaireScreenState();
}

// ── Per-tile display metadata ─────────────────────────────────────────────────

class _SymptomTile {
  final Symptom symptom;
  final IconData icon;

  /// If true, this symptom absorbs a former WHO warning sign and gets
  /// a subtle danger accent in the UI.
  final bool isDanger;

  const _SymptomTile({
    required this.symptom,
    required this.icon,
    this.isDanger = false,
  });

  String title(AppLocalizations loc) => switch (symptom) {
    Symptom.highFever => loc.symptomHighFever,
    Symptom.severeHeadache => loc.symptomSevereHeadache,
    Symptom.retroOrbitalPain => loc.symptomEyePain,
    Symptom.severeJointMusclePain => loc.symptomJointPain,
    Symptom.skinRashBleeding => loc.symptomSkinRash,
    Symptom.vomitingNausea => loc.symptomNausea,
    Symptom.fatigueLethargic => loc.symptomFatigue,
    Symptom.abdominalPain => loc.symptomAbdominalPain,
  };

  String subtitle(AppLocalizations loc) => switch (symptom) {
    Symptom.highFever => loc.symptomHighFeverSub,
    Symptom.severeHeadache => loc.symptomSevereHeadacheSub,
    Symptom.retroOrbitalPain => loc.symptomEyePainSub,
    Symptom.severeJointMusclePain => loc.symptomJointPainSub,
    Symptom.skinRashBleeding => loc.symptomSkinRashSub,
    Symptom.vomitingNausea => loc.symptomNauseaSub,
    Symptom.fatigueLethargic => loc.symptomFatigueSub,
    Symptom.abdominalPain => loc.symptomAbdominalPainSub,
  };
}

class _SymptomQuestionnaireScreenState
    extends State<SymptomQuestionnaireScreen> {
  late bool _showChecklist;
  bool _bittenByVector = false;
  final Set<Symptom> _selected = {};
  bool _noSymptoms = false;

  // Unified 8-symptom tiles (danger items marked for accent dot)
  static const List<_SymptomTile> _symptomTiles = [
    _SymptomTile(symptom: Symptom.highFever, icon: Icons.thermostat),
    _SymptomTile(symptom: Symptom.severeHeadache, icon: Icons.psychology_alt),
    _SymptomTile(symptom: Symptom.retroOrbitalPain, icon: Icons.visibility),
    _SymptomTile(
      symptom: Symptom.severeJointMusclePain,
      icon: Icons.fitness_center,
    ),
    _SymptomTile(
      symptom: Symptom.skinRashBleeding,
      icon: Icons.bloodtype,
      isDanger: true,
    ),
    _SymptomTile(
      symptom: Symptom.vomitingNausea,
      icon: Icons.sick,
      isDanger: true,
    ),
    _SymptomTile(
      symptom: Symptom.fatigueLethargic,
      icon: Icons.battery_1_bar,
      isDanger: true,
    ),
    _SymptomTile(
      symptom: Symptom.abdominalPain,
      icon: Icons.warning_amber_rounded,
      isDanger: true,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _showChecklist = widget.skipBittenQuestion;
  }

  void _toggleSymptom(Symptom symptom) {
    setState(() {
      _noSymptoms = false;
      if (_selected.contains(symptom)) {
        _selected.remove(symptom);
      } else {
        _selected.add(symptom);
      }
    });
  }

  void _toggleNoSymptoms() {
    setState(() {
      _noSymptoms = !_noSymptoms;
      if (_noSymptoms) _selected.clear();
    });
  }

  void _submitSymptoms() {
    if (_selected.isEmpty && !_noSymptoms) {
      final loc = AppLocalizations.of(context)!;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(loc.pleaseSelectOneOption),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    final vector =
        VectorSpecies.fromLabel(widget.mosquitoType) ??
        (_bittenByVector ? VectorSpecies.dengueVector : null);
    final assessment = SymptomAssessor.assess(_selected, vector: vector);

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SymptomResultScreen(
          assessment: assessment,
          mosquitoType: widget.mosquitoType,
          isSelfReportedBite: widget.mosquitoType == null && _bittenByVector,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        title: Text(AppLocalizations.of(context)!.symptomCheck),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
        centerTitle: true,
      ),
      floatingActionButton: FloatingActionButton.small(
        heroTag: 'manual_symptoms',
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const EducationalLibraryScreen()),
          );
        },
        backgroundColor: Colors.white,
        child: const Icon(Icons.menu_book, color: Color(0xFF2ECC71)),
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: _showChecklist
            ? _ChecklistView(
                symptomTiles: _symptomTiles,
                selected: _selected,
                noSymptoms: _noSymptoms,
                showBiteBanner:
                    !widget.skipBittenQuestion && widget.mosquitoType == null,
                bittenByVector: _bittenByVector,
                onChangeBiteAnswer: () =>
                    setState(() => _showChecklist = false),
                onToggleNoSymptoms: _toggleNoSymptoms,
                onToggleSymptom: _toggleSymptom,
                onSubmit: _submitSymptoms,
              )
            : _BittenQuestionView(
                onYes: () => setState(() {
                  _bittenByVector = true;
                  _showChecklist = true;
                }),
                onNo: () => setState(() {
                  _bittenByVector = false;
                  _showChecklist = true;
                }),
              ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Presentational widgets
// ─────────────────────────────────────────────────────────────────────────────

class _BittenQuestionView extends StatelessWidget {
  final VoidCallback onYes;
  final VoidCallback onNo;

  const _BittenQuestionView({required this.onYes, required this.onNo});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.orange.shade50,
              ),
              child: Icon(
                Icons.pest_control,
                size: 56,
                color: Colors.orange.shade700,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              AppLocalizations.of(context)!.bittenByVectorQuestion,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Colors.grey.shade800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              AppLocalizations.of(context)!.bittenByVectorSubtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: Colors.grey.shade600,
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: onYes,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFE74C3C),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(AppLocalizations.of(context)!.yesBitten),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    onPressed: onNo,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(AppLocalizations.of(context)!.noNotBitten),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ChecklistView extends StatelessWidget {
  final List<_SymptomTile> symptomTiles;
  final Set<Symptom> selected;
  final bool noSymptoms;
  final bool showBiteBanner;
  final bool bittenByVector;
  final VoidCallback onChangeBiteAnswer;
  final VoidCallback onToggleNoSymptoms;
  final void Function(Symptom) onToggleSymptom;
  final VoidCallback onSubmit;

  const _ChecklistView({
    required this.symptomTiles,
    required this.selected,
    required this.noSymptoms,
    required this.showBiteBanner,
    required this.bittenByVector,
    required this.onChangeBiteAnswer,
    required this.onToggleNoSymptoms,
    required this.onToggleSymptom,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Header
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
          decoration: BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppLocalizations.of(context)!.interactiveAssessment,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.grey.shade800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                AppLocalizations.of(context)!.selectSymptomsPrompt,
                style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
              ),
            ],
          ),
        ),

        // Scrollable list — single unified section
        Expanded(
          child: Container(
            color: const Color(0xFFF8F9FA),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              children: [
                if (showBiteBanner) ...[
                  _BiteExposureBanner(
                    bittenByVector: bittenByVector,
                    onChange: onChangeBiteAnswer,
                  ),
                  const SizedBox(height: 12),
                ],
                // ── Symptom assessment section header ──────────────────────
                _SectionHeader(
                  label: AppLocalizations.of(context)!.regularSymptoms,
                  color: const Color(0xFF2ECC71),
                  icon: Icons.checklist,
                ),
                const SizedBox(height: 4),
                ...symptomTiles.map(
                  (tile) => _SymptomCard(
                    tile: tile,
                    isSelected: selected.contains(tile.symptom),
                    onTap: () => onToggleSymptom(tile.symptom),
                  ),
                ),

                // ── No symptoms tile ──────────────────────────────────────
                _NoSymptomsTile(
                  isSelected: noSymptoms,
                  onTap: onToggleNoSymptoms,
                ),
              ],
            ),
          ),
        ),

        // Submit footer
        Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          decoration: BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.06),
                blurRadius: 10,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: onSubmit,
              icon: const Icon(Icons.arrow_forward, size: 18),
              label: Text(AppLocalizations.of(context)!.submitAssessment),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2ECC71),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _BiteExposureBanner extends StatelessWidget {
  final bool bittenByVector;
  final VoidCallback onChange;

  const _BiteExposureBanner({
    required this.bittenByVector,
    required this.onChange,
  });

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final bgColor = bittenByVector
        ? Colors.orange.shade50
        : Colors.grey.shade100;
    final borderColor = bittenByVector
        ? Colors.orange.shade300
        : Colors.grey.shade300;
    final iconColor = bittenByVector
        ? Colors.orange.shade800
        : Colors.grey.shade600;
    final textColor = bittenByVector
        ? Colors.orange.shade900
        : Colors.grey.shade800;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Icon(Icons.pest_control, size: 18, color: iconColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              bittenByVector ? loc.biteStatusYes : loc.biteStatusNo,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
          ),
          TextButton(
            onPressed: onChange,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              loc.change,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.bold,
                color: bittenByVector
                    ? Colors.orange.shade900
                    : const Color(0xFF2ECC71),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String label;
  final Color color;
  final IconData icon;

  const _SectionHeader({
    required this.label,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _SymptomCard extends StatelessWidget {
  final _SymptomTile tile;
  final bool isSelected;
  final VoidCallback onTap;

  const _SymptomCard({
    required this.tile,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const Color accent = Color(0xFF2ECC71);
    const Color dangerAccent = Color(0xFFE74C3C);
    final loc = AppLocalizations.of(context)!;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isSelected
                    ? accent.withValues(alpha: 0.5)
                    : Colors.grey.shade100,
                width: 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 6,
                  height: 46,
                  margin: const EdgeInsets.only(right: 12),
                  decoration: BoxDecoration(
                    color: isSelected ? accent : Colors.grey.shade200,
                    borderRadius: const BorderRadius.horizontal(
                      left: Radius.circular(8),
                    ),
                  ),
                ),
                Icon(tile.icon, size: 20, color: Colors.grey.shade500),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            tile.title(loc),
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey.shade800,
                            ),
                          ),
                          if (tile.isDanger) ...[
                            const SizedBox(width: 6),
                            Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: dangerAccent,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        tile.subtitle(loc),
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade500,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isSelected ? accent : Colors.transparent,
                    border: Border.all(
                      color: isSelected ? accent : Colors.grey.shade300,
                      width: 2,
                    ),
                  ),
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Icons.check,
                    size: 14,
                    color: isSelected ? Colors.white : Colors.transparent,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NoSymptomsTile extends StatelessWidget {
  final bool isSelected;
  final VoidCallback onTap;

  const _NoSymptomsTile({required this.isSelected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                Container(
                  width: 6,
                  height: 46,
                  margin: const EdgeInsets.only(right: 12),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(0xFF2ECC71)
                        : Colors.grey.shade200,
                    borderRadius: const BorderRadius.horizontal(
                      left: Radius.circular(8),
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppLocalizations.of(context)!.noSymptomsTitle,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey.shade800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        AppLocalizations.of(context)!.noSymptomsSubtitle,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade500,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isSelected
                        ? const Color(0xFF2ECC71)
                        : Colors.transparent,
                    border: Border.all(
                      color: isSelected
                          ? const Color(0xFF2ECC71)
                          : Colors.grey.shade300,
                      width: 2,
                    ),
                  ),
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Icons.check,
                    size: 14,
                    color: isSelected ? Colors.white : Colors.transparent,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
