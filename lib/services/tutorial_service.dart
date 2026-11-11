import 'package:hive/hive.dart';

/// Manages the onboarding tutorial state using Hive for persistence.
///
/// Tracks whether the user has completed the initial tutorial walkthrough
/// and provides methods to mark it as seen or reset it for replay.
class TutorialService {
  static const String _boxName = 'tutorial_prefs';
  static const String _hasSeenKey = 'has_seen_tutorial';
  static const String _hasSeenDisclaimerKey = 'has_seen_disclaimer';
  static const String _hasSeenCameraTipsKey = 'has_seen_camera_tips';

  // Singleton pattern
  static final TutorialService _instance = TutorialService._internal();
  factory TutorialService() => _instance;
  TutorialService._internal();

  Box? _box;

  Future<Box> _ensureBox() async {
    _box ??= await Hive.openBox(_boxName);
    return _box!;
  }

  /// Opens the Hive box for tutorial preferences.
  /// Must be called after [Hive.initFlutter()].
  Future<void> init() async {
    await _ensureBox();
  }

  /// Whether the user has already seen the onboarding tutorial.
  bool get hasSeenTutorial =>
      _box?.get(_hasSeenKey, defaultValue: false) ?? false;

  /// Marks the tutorial as completed so it won't auto-show again.
  Future<void> markTutorialSeen() async {
    final box = await _ensureBox();
    await box.put(_hasSeenKey, true);
  }

  /// Resets the flag so the tutorial can be replayed.
  Future<void> resetTutorial() async {
    final box = await _ensureBox();
    await box.put(_hasSeenKey, false);
  }

  /// Whether the user has dismissed the accuracy disclaimer.
  bool get hasSeenDisclaimer =>
      _box?.get(_hasSeenDisclaimerKey, defaultValue: false) ?? false;

  /// Marks the disclaimer as dismissed so it won't show again.
  Future<void> markDisclaimerSeen() async {
    final box = await _ensureBox();
    await box.put(_hasSeenDisclaimerKey, true);
  }

  /// Whether the user has seen (and dismissed) the camera tips notice.
  bool get hasSeenCameraTips =>
      _box?.get(_hasSeenCameraTipsKey, defaultValue: false) ?? false;

  /// Marks the camera tips as seen so the notice won't auto-show again.
  Future<void> markCameraTipsSeen() async {
    final box = await _ensureBox();
    await box.put(_hasSeenCameraTipsKey, true);
  }
}
