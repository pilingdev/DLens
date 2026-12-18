import 'dart:async';
import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'connectivity_service.dart';
import '../utils/constants.dart';

/// Outcome of an [UploadQueueService.enqueue] call.
enum EnqueueResult {
  /// Item was accepted into the queue.
  success,

  /// Item was already in the queue (same key).
  duplicate,

  /// The device has reached its daily upload cap.
  rateLimited,

  /// The sighting could not be added to the queue.
  failure,
}

class UploadQueueService {
  static final UploadQueueService _instance = UploadQueueService._internal();
  factory UploadQueueService() => _instance;
  UploadQueueService._internal()
    : _hasInternetAccess = ConnectivityService().hasInternetAccess;

  UploadQueueService.forTesting({
    required Box queueBox,
    required Box deadLetterBox,
    required Box rateLimitBox,
    required Future<bool> Function() hasInternetAccess,
  }) : _queueBox = queueBox,
       _deadLetterBox = deadLetterBox,
       _rateLimitBox = rateLimitBox,
       _hasInternetAccess = hasInternetAccess {
    _initialized = true;
    _deadLetterCount.value = _deadLetterBox.length;
  }

  static const String _boxName = 'upload_queue';
  static const String _deadLetterBoxName = 'dead_letter_queue';
  static const String _rateLimitBoxName = 'upload_rate_limit';
  static const Duration _maxSightingAge = Duration(
    hours: AppConstants.sightingMaxAgeHours,
  );

  late Box _queueBox;
  late Box _deadLetterBox;
  late Box _rateLimitBox;
  Timer? _drainTimer;
  StreamSubscription? _connectivitySubscription;
  bool _isDraining = false;
  bool _initialized = false;
  final Future<bool> Function() _hasInternetAccess;

  final ValueNotifier<int> _deadLetterCount = ValueNotifier<int>(0);

  Future<void> init() async {
    _queueBox = await Hive.openBox(_boxName);
    _deadLetterBox = await Hive.openBox(_deadLetterBoxName);
    _rateLimitBox = await Hive.openBox(_rateLimitBoxName);
    _initialized = true;
    _deadLetterCount.value = _deadLetterBox.length;

    // Start background drain timer (every 30 seconds)
    _drainTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _drainQueue();
    });

    // Listen to connectivity changes to trigger immediate drain
    _connectivitySubscription = ConnectivityService().connectivityStream.listen(
      (hasInternet) {
        if (hasInternet) {
          _drainQueue();
        }
      },
    );

    // Initial drain attempt on startup
    _drainQueue();
  }

  void dispose() {
    _drainTimer?.cancel();
    _connectivitySubscription?.cancel();
  }

  /// Snaps coordinates onto a grid of roughly [gridMeters] (default ~50 m) so
  /// exact residential coordinates are never stored in the queue or uploaded
  /// publicly, while keeping sightings well inside the 100 m community ring.
  @visibleForTesting
  static ({double lat, double lng}) fuzzCoordinates(
    double lat,
    double lng, {
    double gridMeters = AppConstants.sightingFuzzGridMeters,
  }) {
    final double safeLat = lat.clamp(-90.0, 90.0);
    final double safeLng = lng.clamp(-180.0, 180.0);
    if (gridMeters <= 0) return (lat: safeLat, lng: safeLng);

    const double metersPerDegreeLat = 111320.0;
    final double latStep = gridMeters / metersPerDegreeLat;
    final double snappedLat = ((safeLat / latStep).round() * latStep).clamp(
      -90.0,
      90.0,
    );
    final double cosLat = math
        .cos(snappedLat * math.pi / 180.0)
        .abs()
        .clamp(0.01, 1.0);
    final double lngStep = gridMeters / (metersPerDegreeLat * cosLat);
    final double snappedLng = ((safeLng / lngStep).round() * lngStep).clamp(
      -180.0,
      180.0,
    );
    return (lat: snappedLat, lng: snappedLng);
  }

  /// Generates a deduplication key based on sighting data.
  String _generateKey({
    required String species,
    required double lat,
    required double lng,
    required DateTime timestamp,
  }) {
    // Round lat/lng to ~100m precision (3 decimal places)
    final latRounded = lat.toStringAsFixed(3);
    final lngRounded = lng.toStringAsFixed(3);
    // Round time to minute to catch rapid multi-clicks
    final timeMinute = DateTime(
      timestamp.year,
      timestamp.month,
      timestamp.day,
      timestamp.hour,
      timestamp.minute,
    ).toIso8601String();

    return '$species-$latRounded-$lngRounded-$timeMinute';
  }

  Future<EnqueueResult> enqueue({
    required String species,
    required double lat,
    required double lng,
    required double confidence,
    required DateTime timestamp,
  }) async {
    final fuzzed = fuzzCoordinates(lat, lng);
    final key = _generateKey(
      species: species,
      lat: fuzzed.lat,
      lng: fuzzed.lng,
      timestamp: timestamp,
    );

    // Deduplication: Check if this item is already in the queue
    if (_queueBox.containsKey(key)) {
      debugPrint('Sighting already in queue (deduplicated): $key');
      return EnqueueResult.duplicate;
    }

    // Per-device daily rate limit. This only counts successful uploads, so
    // queued-but-not-yet-uploaded sightings do not consume the cap.
    if (_isDailyLimitReached()) {
      debugPrint(
        'Daily upload limit reached (${AppConstants.maxDailySightingUploads}/day). Rejecting enqueue.',
      );
      return EnqueueResult.rateLimited;
    }

    final item = {
      'species': species,
      'lat': fuzzed.lat,
      'lng': fuzzed.lng,
      'isFuzzed': true,
      'confidence': confidence,
      'timestamp': timestamp.toIso8601String(),
      'retryCount': 0,
      'nextRetryTime': DateTime.now().toIso8601String(),
    };

    await _queueBox.put(key, item);
    debugPrint('Sighting enqueued successfully: $key');

    // Trigger immediate drain
    _drainQueue();
    return EnqueueResult.success;
  }

  // ── Per-device daily rate limiting ──────────────────────────────────────

  /// Returns true when the device has already hit its daily upload cap.
  bool _isDailyLimitReached() {
    final String today = DateTime.now().toIso8601String().substring(0, 10);
    final String? storedDate = _rateLimitBox.get('date') as String?;

    // New day → count is effectively 0.
    if (storedDate != today) return false;

    final int count = (_rateLimitBox.get('count') as int?) ?? 0;
    return count >= AppConstants.maxDailySightingUploads;
  }

  /// Bumps today's upload counter after successful uploads only,
  /// resetting if the calendar day changed.
  Future<void> _incrementDailyCount({int by = 1}) async {
    final String today = DateTime.now().toIso8601String().substring(0, 10);
    final String? storedDate = _rateLimitBox.get('date') as String?;

    int count = 0;
    if (storedDate == today) {
      count = (_rateLimitBox.get('count') as int?) ?? 0;
    }
    await _rateLimitBox.put('date', today);
    await _rateLimitBox.put('count', count + by);
  }

  /// How many uploads remain for today.
  int get remainingDailyUploads {
    final String today = DateTime.now().toIso8601String().substring(0, 10);
    final String? storedDate = _rateLimitBox.get('date') as String?;
    if (storedDate != today) return AppConstants.maxDailySightingUploads;
    final int count = (_rateLimitBox.get('count') as int?) ?? 0;
    return (AppConstants.maxDailySightingUploads - count).clamp(
      0,
      AppConstants.maxDailySightingUploads,
    );
  }

  Future<void> _drainQueue() async {
    if (_isDraining || _queueBox.isEmpty) return;
    _isDraining = true;

    try {
      final now = DateTime.now();
      final cutoff = now.subtract(_maxSightingAge);

      // Get up to 10 items that are ready to be retried.
      final itemsToProcess = <String, Map<String, dynamic>>{};
      for (final rawKey in _queueBox.keys) {
        final raw = _queueBox.get(rawKey);
        if (raw is! Map) continue;

        final item = Map<String, dynamic>.from(raw);
        final rawNextRetry = item['nextRetryTime'];
        final nextRetryTime = rawNextRetry is String
            ? DateTime.tryParse(rawNextRetry)
            : null;
        if (nextRetryTime != null && now.isBefore(nextRetryTime)) {
          continue;
        }

        itemsToProcess[rawKey.toString()] = item;
        if (itemsToProcess.length >= 10) break;
      }

      if (itemsToProcess.isEmpty) return;

      // ── 1. Quarantine expired items BEFORE batch.commit() ───────────────
      // Firestore rejects timestamps older than 12h. Because a WriteBatch is
      // atomic, one expired item would otherwise fail the whole batch and
      // dead-letter up to 9 fresh sightings with it.
      for (final entry in itemsToProcess.entries.toList()) {
        final rawTimestamp = entry.value['timestamp'];
        final timestamp = rawTimestamp is String
            ? DateTime.tryParse(rawTimestamp)
            : null;
        if (timestamp == null || timestamp.isBefore(cutoff)) {
          await _quarantine(entry.key, entry.value, 'expired');
          itemsToProcess.remove(entry.key);
        }
      }
      if (itemsToProcess.isEmpty) return;

      // ── 2. Respect the remaining daily allowance ─────────────────────────
      // Only successful uploads count toward the cap, so never send more than
      // the remaining allowance in a single drain.
      final remaining = remainingDailyUploads;
      if (remaining <= 0) {
        debugPrint('Daily upload cap reached; leaving queue for tomorrow.');
        return;
      }

      final batchItems = <String, Map<String, dynamic>>{};
      for (final entry in itemsToProcess.entries) {
        if (batchItems.length >= remaining) break;
        batchItems[entry.key] = entry.value;
      }

      // Check internet before attempting Firestore write
      final hasInternet = await _hasInternetAccess();
      if (!hasInternet) {
        debugPrint('No internet access. Delaying queue drain.');
        return;
      }

      // ── Auth guard ────────────────────────────────────────────────────────
      // Always ensure a valid Firebase user exists before writing to Firestore.
      // The current user token may have expired, so we re-authenticate if needed.
      User? user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        try {
          final authResult = await FirebaseAuth.instance
              .signInAnonymously()
              .timeout(const Duration(seconds: 10));
          user = authResult.user;
        } catch (authErr) {
          debugPrint(
            'Auth failed during queue drain (will retry later): $authErr',
          );
          return;
        }
      }
      if (user == null) {
        debugPrint('No authenticated user – skipping drain.');
        return;
      }

      final db = FirebaseFirestore.instance;
      final batch = db.batch();

      for (final entry in batchItems.entries) {
        final docRef = db.collection('sightings').doc(); // Auto-ID
        batch.set(docRef, _buildPayload(entry.value, user.uid));
      }

      try {
        await batch.commit();

        // Success: remove processed items and count them toward the daily cap.
        for (final key in batchItems.keys) {
          await _queueBox.delete(key);
        }
        await _incrementDailyCount(by: batchItems.length);
        debugPrint('Successfully batched uploaded ${batchItems.length} items.');
      } on FirebaseException catch (e) {
        debugPrint('Firestore Batch Error: ${e.code} - ${e.message}');
        if (_isPermanentFirestoreError(e)) {
          // Isolate the bad item instead of dead-lettering every fresh item.
          await _handlePermanentBatchFailure(batchItems);
        } else {
          await _scheduleBatchRetry(batchItems);
        }
      } catch (e) {
        debugPrint('Unknown Batch Error: $e');
        await _scheduleBatchRetry(batchItems);
      }
    } finally {
      _isDraining = false;
    }
  }

  Map<String, dynamic> _buildPayload(Map<String, dynamic> item, String userId) {
    double lat = (item['lat'] as num).toDouble();
    double lng = (item['lng'] as num).toDouble();
    if (item['isFuzzed'] != true) {
      final fuzzed = fuzzCoordinates(lat, lng);
      lat = fuzzed.lat;
      lng = fuzzed.lng;
    }
    return {
      'species': item['species'],
      'lat': lat,
      'lng': lng,
      'confidence': item['confidence'],
      'timestamp': Timestamp.fromDate(
        DateTime.parse(item['timestamp'] as String),
      ),
      'userId': userId,
    };
  }

  bool _isPermanentFirestoreError(FirebaseException error) {
    // 'unauthenticated' is usually a stale/expired ID token rather than a bad
    // sighting, so it is treated as retryable instead of being dead-lettered.
    return error.code == 'permission-denied' ||
        error.code == 'invalid-argument';
  }

  /// When an atomic batch fails permanently, retry one document at a time so
  /// a single rejected sighting cannot take fresh items down with it.
  Future<void> _handlePermanentBatchFailure(
    Map<String, Map<String, dynamic>> items,
  ) async {
    final db = FirebaseFirestore.instance;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      await _scheduleBatchRetry(items);
      return;
    }

    final cutoff = DateTime.now().subtract(_maxSightingAge);

    for (final entry in items.entries) {
      final rawTimestamp = entry.value['timestamp'];
      final timestamp = rawTimestamp is String
          ? DateTime.tryParse(rawTimestamp)
          : null;
      if (timestamp == null || timestamp.isBefore(cutoff)) {
        await _quarantine(entry.key, entry.value, 'expired');
        continue;
      }

      try {
        final docRef = db.collection('sightings').doc();
        await docRef.set(_buildPayload(entry.value, user.uid));
        await _queueBox.delete(entry.key);
        await _incrementDailyCount();
      } on FirebaseException catch (e) {
        if (_isPermanentFirestoreError(e)) {
          await _quarantine(entry.key, entry.value, 'rejected:${e.code}');
        } else {
          await _scheduleRetry(entry.key, entry.value);
        }
      } catch (e) {
        debugPrint('Per-item upload failed for ${entry.key}: $e');
        await _scheduleRetry(entry.key, entry.value);
      }
    }
  }

  Future<void> _scheduleBatchRetry(
    Map<String, Map<String, dynamic>> items,
  ) async {
    for (final entry in items.entries) {
      await _scheduleRetry(entry.key, entry.value);
    }
  }

  Future<void> _scheduleRetry(String key, Map<String, dynamic> item) async {
    final int retryCount = ((item['retryCount'] as num?)?.toInt() ?? 0) + 1;

    // Max retry cap: after 5 failures move to dead-letter queue to prevent
    // unbounded Hive storage growth on persistently-failing uploads.
    const int maxRetries = 5;
    if (retryCount >= maxRetries) {
      await _quarantine(key, item, 'max-retries');
      return;
    }

    int backoffSeconds = (1 << retryCount);
    if (backoffSeconds > 60) backoffSeconds = 60;

    item['retryCount'] = retryCount;
    item['nextRetryTime'] = DateTime.now()
        .add(Duration(seconds: backoffSeconds))
        .toIso8601String();

    await _queueBox.put(key, item);
  }

  /// Moves a queue item into the dead-letter box with a reason for diagnostics.
  Future<void> _quarantine(
    String key,
    Map<String, dynamic> item,
    String reason,
  ) async {
    debugPrint('Quarantining item $key ($reason).');
    item['deadLetterReason'] = reason;
    item['deadLetteredAt'] = DateTime.now().toIso8601String();
    await _deadLetterBox.put(key, item);
    await _queueBox.delete(key);
    _deadLetterCount.value = _deadLetterBox.length;
  }

  /// Runs a drain immediately instead of waiting for the periodic timer.
  @visibleForTesting
  Future<void> drainNow() => _drainQueue();

  /// Number of sightings that permanently failed to upload and are sitting
  /// in the dead letter queue. Check this to surface a warning to the user.
  int get deadLetterCount => _deadLetterBox.length;

  /// Clears all quarantined sightings from the dead-letter queue and resets
  /// [deadLetterCountListenable] to `0`.
  Future<void> clearDeadLetters() async {
    if (!_initialized) return;
    await _deadLetterBox.clear();
    _deadLetterCount.value = 0;
  }

  /// Listenable so the UI can show a warning as soon as an item is quarantined.
  ValueListenable<int> get deadLetterCountListenable => _deadLetterCount;
}
