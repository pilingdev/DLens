import 'package:flutter/foundation.dart';
import 'upload_queue_service.dart';

typedef EnqueueSighting =
    Future<EnqueueResult> Function({
      required String species,
      required double lat,
      required double lng,
      required double confidence,
      required DateTime timestamp,
    });

class SightingUploadService {
  static final SightingUploadService _instance =
      SightingUploadService._internal();
  factory SightingUploadService() => _instance;
  SightingUploadService._internal() : _enqueue = UploadQueueService().enqueue;

  @visibleForTesting
  SightingUploadService.forTesting(this._enqueue);

  final EnqueueSighting _enqueue;

  /// Adds a confirmed dengue vector sighting to the persistent upload queue.
  ///
  /// A [EnqueueResult.success] result means the item was queued, not that its
  /// Firestore upload has completed.
  Future<EnqueueResult> upload({
    required String species,
    required double lat,
    required double lng,
    required double confidence,
    required DateTime timestamp,
  }) async {
    try {
      return await _enqueue(
        species: species,
        lat: lat,
        lng: lng,
        confidence: confidence,
        timestamp: timestamp,
      );
    } catch (e) {
      debugPrint('Failed to enqueue sighting: $e');
      return EnqueueResult.failure;
    }
  }
}
