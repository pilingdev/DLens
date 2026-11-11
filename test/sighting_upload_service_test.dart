import 'dart:io';

import 'package:DengueLens/services/sighting_upload_service.dart';
import 'package:DengueLens/services/upload_queue_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  late Directory hiveDirectory;
  late Box queueBox;
  late Box deadLetterBox;
  late Box rateLimitBox;

  setUpAll(() async {
    hiveDirectory = await Directory.systemTemp.createTemp('dengue_queue_test');
    Hive.init(hiveDirectory.path);
    queueBox = await Hive.openBox('test_upload_queue');
    deadLetterBox = await Hive.openBox('test_dead_letter_queue');
    rateLimitBox = await Hive.openBox('test_upload_rate_limit');
  });

  setUp(() async {
    await queueBox.clear();
    await deadLetterBox.clear();
    await rateLimitBox.clear();
  });

  tearDownAll(() async {
    await Hive.close();
    await hiveDirectory.delete(recursive: true);
  });

  group('SightingUploadService', () {
    for (final outcome in [
      EnqueueResult.success,
      EnqueueResult.duplicate,
      EnqueueResult.rateLimited,
    ]) {
      test('preserves the queue outcome $outcome', () async {
        final service = SightingUploadService.forTesting(
          ({
            required String species,
            required double lat,
            required double lng,
            required double confidence,
            required DateTime timestamp,
          }) async => outcome,
        );

        expect(await _upload(service), outcome);
      });
    }

    test('reports queue exceptions as failure', () async {
      final service = SightingUploadService.forTesting(
        ({
          required String species,
          required double lat,
          required double lng,
          required double confidence,
          required DateTime timestamp,
        }) async => throw StateError('queue unavailable'),
      );

      expect(await _upload(service), EnqueueResult.failure);
    });
  });

  test('keeps an accepted sighting queued while offline', () async {
    final service = UploadQueueService.forTesting(
      queueBox: queueBox,
      deadLetterBox: deadLetterBox,
      rateLimitBox: rateLimitBox,
      hasInternetAccess: () async => false,
    );

    expect(
      await service.enqueue(
        species: 'aegypti',
        lat: 14.6,
        lng: 121.0,
        confidence: 0.9,
        timestamp: DateTime(2026, 11, 10),
      ),
      EnqueueResult.success,
    );
    await Future<void>.delayed(Duration.zero);

    expect(queueBox.length, 1);
    expect((queueBox.values.single as Map)['species'], 'aegypti');
  });
}

Future<EnqueueResult> _upload(SightingUploadService service) {
  return service.upload(
    species: 'aegypti',
    lat: 14.6,
    lng: 121.0,
    confidence: 0.9,
    timestamp: DateTime(2026, 11, 10),
  );
}
