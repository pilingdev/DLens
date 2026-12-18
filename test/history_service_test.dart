import 'dart:io';

import 'package:DengueLens/models/scan_record.dart';
import 'package:DengueLens/services/history_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  late Directory testDirectory;
  late Directory documentsDirectory;
  late Box historyBox;
  late HistoryService service;

  setUpAll(() async {
    testDirectory = await Directory.systemTemp.createTemp(
      'dengue_history_test',
    );
    documentsDirectory = Directory('${testDirectory.path}/documents');
    await documentsDirectory.create();
    Hive.init('${testDirectory.path}/hive');
    historyBox = await Hive.openBox('test_history');
  });

  setUp(() async {
    await historyBox.clear();
    service = HistoryService.forTesting(
      historyBox: historyBox,
      getDocumentsDirectory: () async => documentsDirectory,
    );
  });

  tearDownAll(() async {
    await Hive.close();
    await testDirectory.delete(recursive: true);
  });

  test('copies the scan image and deletes the copy with its record', () async {
    final source = File('${testDirectory.path}/scan.png');
    await source.writeAsBytes([1, 2, 3]);

    await service.addRecord(_record('delete-image', source));

    final savedImage = service.records.single.imageFile!;
    expect(await source.exists(), isTrue);
    expect(await savedImage.exists(), isTrue);
    expect(savedImage.path, '${documentsDirectory.path}/scan_delete-image.png');

    await service.deleteRecord('delete-image');

    expect(await savedImage.exists(), isFalse);
    expect(historyBox.containsKey('delete-image'), isFalse);
    expect(service.records, isEmpty);
  });

  test('clearHistory deletes persisted scan images', () async {
    final source = File('${testDirectory.path}/clear.png');
    await source.writeAsBytes([4, 5, 6]);
    await service.addRecord(_record('clear-image', source));
    final savedImage = service.records.single.imageFile!;
    expect(await savedImage.exists(), isTrue);

    await service.clearHistory();

    expect(await savedImage.exists(), isFalse);
    expect(historyBox.isEmpty, isTrue);
    expect(service.records, isEmpty);
  });

  test('persists the isPositive flag with the record', () async {
    await service.addRecord(
      ScanRecord(
        id: 'flag-record',
        mosquitoType: 'Aedes aegypti',
        result: 'Dengue vector',
        isPositive: true,
        confidence: 0.9,
        date: DateTime(2026, 11, 11),
      ),
    );

    expect(service.records.single.isPositive, isTrue);
    expect(historyBox.get('flag-record')['isPositive'], isTrue);
  });

  test(
    'persists uncertain outcome, gallery source, and copies extensionless image',
    () async {
      final original = File('${testDirectory.path}/picked_gallery_cache');
      await original.writeAsBytes([9, 8, 7, 6]);

      await service.addRecord(
        ScanRecord(
          id: 'uncertain-gallery',
          mosquitoType: 'Aedes aegypti',
          result: 'Uncertain - choose a closer photo',
          isPositive: false,
          confidence: 0.33,
          date: DateTime(2026, 10, 5, 14, 20),
          imageFile: original,
          location: null,
          detectionCount: 0,
          outcome: ScanOutcome.uncertain,
          source: ScanSource.gallery,
        ),
      );

      // Delete the original gallery/cache file to prove the copy is independent.
      await original.delete();

      final saved = service.records.single;
      expect(saved.outcome, ScanOutcome.uncertain);
      expect(saved.source, ScanSource.gallery);
      expect(saved.confidence, 0.33);
      expect(saved.mosquitoType, 'Aedes aegypti');
      expect(saved.location, isNull);
      expect(
        saved.imageFile!.path,
        '${documentsDirectory.path}/scan_uncertain-gallery.jpg',
      );
      expect(await saved.imageFile!.exists(), isTrue);

      final raw = historyBox.get('uncertain-gallery') as Map;
      final reloaded = ScanRecord.fromJson(raw);
      expect(reloaded.outcome, ScanOutcome.uncertain);
      expect(reloaded.source, ScanSource.gallery);
      expect(reloaded.confidence, 0.33);
    },
  );
}

ScanRecord _record(String id, File image) => ScanRecord(
  id: id,
  mosquitoType: 'Aedes aegypti',
  result: 'positive',
  confidence: 0.9,
  date: DateTime(2026, 11, 10),
  imageFile: image,
);
