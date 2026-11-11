import 'dart:async';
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
       _hasInternetAccess = hasInternetAccess;

  static const String _boxName = 'upload_queue';
  static const String _deadLetterBoxName = 'dead_letter_queue';
  static const String _rateLimitBoxName = 'upload_rate_limit';

  late Box _queueBox;
  late Box _deadLetterBox;
  late Box _rateLimitBox;
  Timer? _drainTimer;
  StreamSubscription? _connectivitySubscription;
  bool _isDraining = false;
  final Future<bool> Function() _hasInternetAccess;

  Future<void> init() async {
    _queueBox = await Hive.openBox(_boxName);
    _deadLetterBox = await Hive.openBox(_deadLetterBoxName);
    _rateLimitBox = await Hive.openBox(_rateLimitBoxName);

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
    final key = _generateKey(
      species: species,
      lat: lat,
      lng: lng,
      timestamp: timestamp,
    );

    // Deduplication: Check if this item is already in the queue
    if (_queueBox.containsKey(key)) {
      debugPrint('Sighting already in queue (deduplicated): $key');
      return EnqueueResult.duplicate;
    }

    // Per-device daily rate limit
    if (_isDailyLimitReached()) {
      debugPrint(
        'Daily upload limit reached (${AppConstants.maxDailySightingUploads}/day). Rejecting enqueue.',
      );
      return EnqueueResult.rateLimited;
    }

    final item = {
      'species': species,
      'lat': lat,
      'lng': lng,
      'confidence': confidence,
      'timestamp': timestamp.toIso8601String(),
      'retryCount': 0,
      'nextRetryTime': DateTime.now().toIso8601String(),
    };

    await _queueBox.put(key, item);
    _incrementDailyCount();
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

  /// Bumps today's upload counter by one, resetting if the calendar day changed.
  void _incrementDailyCount() {
    final String today = DateTime.now().toIso8601String().substring(0, 10);
    final String? storedDate = _rateLimitBox.get('date') as String?;

    int count = 0;
    if (storedDate == today) {
      count = (_rateLimitBox.get('count') as int?) ?? 0;
    }
    _rateLimitBox.put('date', today);
    _rateLimitBox.put('count', count + 1);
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

      // Get up to 10 items that are ready to be retried
      final itemsToProcess = <String, Map<dynamic, dynamic>>{};
      for (var key in _queueBox.keys) {
        final item = _queueBox.get(key) as Map<dynamic, dynamic>;
        final nextRetryTime = DateTime.parse(item['nextRetryTime'] as String);

        if (now.isAfter(nextRetryTime) || now.isAtSameMomentAs(nextRetryTime)) {
          itemsToProcess[key as String] = item;
          if (itemsToProcess.length >= 10) break;
        }
      }

      if (itemsToProcess.isEmpty) {
        _isDraining = false;
        return;
      }

      // Check internet before attempting Firestore write
      final hasInternet = await _hasInternetAccess();
      if (!hasInternet) {
        debugPrint('No internet access. Delaying queue drain.');
        _isDraining = false;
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
          _isDraining = false;
          return;
        }
      }
      if (user == null) {
        debugPrint('No authenticated user – skipping drain.');
        _isDraining = false;
        return;
      }

      final db = FirebaseFirestore.instance;
      final batch = db.batch();

      for (var entry in itemsToProcess.entries) {
        final item = entry.value;
        final docRef = db.collection('sightings').doc(); // Auto-ID

        batch.set(docRef, {
          'species': item['species'],
          'lat': item['lat'],
          'lng': item['lng'],
          'confidence': item['confidence'],
          'timestamp': Timestamp.fromDate(
            DateTime.parse(item['timestamp'] as String),
          ),
          'userId': user.uid,
        });
      }

      try {
        await batch.commit();

        // Success: remove processed items from queue
        for (var key in itemsToProcess.keys) {
          await _queueBox.delete(key);
        }
        debugPrint(
          'Successfully batched uploaded ${itemsToProcess.length} items.',
        );
      } on FirebaseException catch (e) {
        debugPrint('Firestore Batch Error: ${e.code} - ${e.message}');
        await _handleDrainError(itemsToProcess, e);
      } catch (e) {
        debugPrint('Unknown Batch Error: $e');
        await _handleDrainError(itemsToProcess, Exception(e.toString()));
      }
    } finally {
      _isDraining = false;
    }
  }

  Future<void> _handleDrainError(
    Map<String, Map<dynamic, dynamic>> items,
    Exception error,
  ) async {
    bool isPermanent = false;

    if (error is FirebaseException) {
      // 429 Resource Exhausted, 503 Service Unavailable -> transient
      if (error.code == 'permission-denied' ||
          error.code == 'invalid-argument' ||
          error.code == 'unauthenticated') {
        isPermanent = true;
      }
    }

    for (var entry in items.entries) {
      final key = entry.key;
      final item = Map<String, dynamic>.from(entry.value);

      if (isPermanent) {
        // Move to dead letter queue
        debugPrint('Permanent error. Moving item $key to dead letter box.');
        await _deadLetterBox.put(key, item);
        await _queueBox.delete(key);
      } else {
        // Exponential backoff: 2s, 4s, 8s, 16s... cap at 60 s
        int retryCount = (item['retryCount'] as int? ?? 0) + 1;

        // Max retry cap: after 5 failures move to dead-letter queue to prevent
        // unbounded Hive storage growth on persistently-failing uploads.
        const int maxRetries = 5;
        if (retryCount >= maxRetries) {
          debugPrint(
            'Max retries reached. Moving item $key to dead letter box.',
          );
          await _deadLetterBox.put(key, item);
          await _queueBox.delete(key);
          continue;
        }

        int backoffSeconds = (1 << retryCount);
        if (backoffSeconds > 60) backoffSeconds = 60;

        item['retryCount'] = retryCount;
        item['nextRetryTime'] = DateTime.now()
            .add(Duration(seconds: backoffSeconds))
            .toIso8601String();

        await _queueBox.put(key, item);
      }
    }
  }

  /// Number of sightings that permanently failed to upload and are sitting
  /// in the dead letter queue. Check this to surface a warning to the user.
  int get deadLetterCount => _deadLetterBox.length;
}
