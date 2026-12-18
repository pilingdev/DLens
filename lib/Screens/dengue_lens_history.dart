import 'dart:io';
import 'package:DengueLens/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../providers/history_provider.dart';
import '../services/scan_service.dart';
import '../utils/constants.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/scan_record.dart';
import 'result_screen.dart';
import 'camera_tips_sheet.dart';

class DengueLensHistory extends ConsumerStatefulWidget {
  /// Mirrors the root model readiness flag so scans from this tab fail fast.
  final bool modelReady;

  const DengueLensHistory({super.key, this.modelReady = true});

  @override
  ConsumerState<DengueLensHistory> createState() => _DengueLensHistoryState();
}

class _DengueLensHistoryState extends ConsumerState<DengueLensHistory> {
  bool _scanning = false;

  Future<void> _captureImageFromCamera() async {
    if (_scanning) return;
    final loc = AppLocalizations.of(context)!;
    if (!widget.modelReady) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(loc.modelNotReady)));
      return;
    }
    if (mounted) await CameraTipsSheet.showIfNeeded(context);
    if (!mounted) return;

    try {
      final ImagePicker picker = ImagePicker();
      final XFile? photo = await picker.pickImage(
        source: ImageSource.camera,
        maxWidth: AppConstants.maxPickedImageDimension,
        maxHeight: AppConstants.maxPickedImageDimension,
        imageQuality: AppConstants.pickedImageQuality,
      );
      if (photo == null) return;

      final file = File(photo.path);
      bool shouldRetry = false;
      setState(() => _scanning = true);
      try {
        final outcome = await runScan(file);
        if (mounted) {
          shouldRetry =
              (await openScanResult(
                context,
                imageFile: file,
                outcome: outcome,
                sampleType: loc.mosquitoImage,
                source: ScanSource.camera,
                allowSharing: true,
              )) ==
              true;
        }
      } catch (e) {
        if (mounted) {
          final l = AppLocalizations.of(context)!;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l.predictionFailed(e.toString()))),
          );
        }
      } finally {
        if (mounted) setState(() => _scanning = false);
      }
      if (shouldRetry && mounted) {
        await _captureImageFromCamera();
      }
    } catch (e) {
      if (mounted) {
        final l = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l.failedCaptureImage(e.toString()))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final records = ref.watch(historyProvider);
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9F8),
      body: SafeArea(
        child: Column(
          children: [
            const HistoryHeader(),
            const SizedBox(height: 16),
            Expanded(child: ScanList(records: records)),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'camera_history',
        onPressed: _captureImageFromCamera,
        backgroundColor: const Color(0xFF2ECC71),
        elevation: 4,
        shape: const CircleBorder(),
        tooltip: AppLocalizations.of(context)!.newScan,
        child: _scanning
            ? const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2.5,
                ),
              )
            : const Icon(Icons.camera_alt, color: Colors.white),
      ),
    );
  }
}

class HistoryHeader extends StatelessWidget {
  const HistoryHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Center(
        child: Text(
          loc.scanHistory,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: Colors.black87,
          ),
        ),
      ),
    );
  }
}

class ScanList extends StatefulWidget {
  final List<ScanRecord> records;

  const ScanList({super.key, required this.records});

  @override
  State<ScanList> createState() => _ScanListState();
}

class _ScanListState extends State<ScanList> {
  /// Shows a confirmation dialog and deletes the record if confirmed.
  Future<void> _confirmDelete(BuildContext context, ScanRecord record) async {
    final loc = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.delete_outline, color: Color(0xFFE74C3C)),
            const SizedBox(width: 10),
            Text(
              loc.deleteRecord,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: Text(
          loc.deleteRecordDesc(record.mosquitoType),
          style: const TextStyle(fontSize: 14, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              loc.cancel,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: Colors.grey[500],
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFE74C3C),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              loc.delete,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      final container = ProviderScope.containerOf(context, listen: false);
      await container.read(historyProvider.notifier).deleteRecord(record.id);
      if (context.mounted) {
        final l = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l.scanRecordDeleted),
            backgroundColor: const Color(0xFFE74C3C),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final records = widget.records;
    final loc = AppLocalizations.of(context)!;
    if (records.isEmpty) {
      return Center(
        child: Text(
          loc.noScanHistoryYet,
          style: const TextStyle(color: Colors.grey, fontSize: 16),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: records.length,
      itemBuilder: (context, index) {
        final record = records[index];
        return Dismissible(
          key: ValueKey(record.id),
          direction: DismissDirection.endToStart,
          confirmDismiss: (_) async {
            await _confirmDelete(context, record);
            // Always return false — deletion is handled inside _confirmDelete
            // and the history provider rebuilds the list.
            return false;
          },
          background: Container(
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFE74C3C),
              borderRadius: BorderRadius.circular(16),
            ),
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.delete_outline, color: Colors.white, size: 28),
                const SizedBox(height: 4),
                Text(
                  loc.delete,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          child: ScanCard(
            record: record,
            onTap: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => ResultScreen(
                    result: record.outcome == ScanOutcome.uncertain
                        ? 'uncertain'
                        : (record.isPositive ? 'positive' : 'negative'),
                    confidence: record.confidence,
                    sampleType: record.source == ScanSource.gallery
                        ? loc.galleryImage
                        : loc.capturedImage,
                    mosquitoType: record.mosquitoType,
                    testDate: record.date,
                    imagePath: record.imageFile,
                    isFromHistory: true,
                    scanOutcome: record.outcome,
                    source: record.source,
                    hasUncertainDetection:
                        record.outcome == ScanOutcome.uncertain,
                    maxUncertainConfidence:
                        record.outcome == ScanOutcome.uncertain
                        ? record.confidence
                        : null,
                    uncertainLabel: record.outcome == ScanOutcome.uncertain
                        ? record.mosquitoType
                        : null,
                    allowSharing: false,
                    savedDetectionCount: record.outcome == ScanOutcome.uncertain
                        ? 0
                        : record.detectionCount,
                    detections: record.detections,
                    imageSize:
                        (record.imageWidth != null &&
                            record.imageHeight != null)
                        ? Size(record.imageWidth!, record.imageHeight!)
                        : null,
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class ScanCard extends StatelessWidget {
  final ScanRecord record;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  const ScanCard({
    super.key,
    required this.record,
    required this.onTap,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final isUncertain = record.outcome == ScanOutcome.uncertain;
    final isGallery = record.source == ScanSource.gallery;
    final mosquitoLower = record.mosquitoType.toLowerCase();
    final isAegypti = mosquitoLower.contains('aegypti');
    final isAlbopictus = mosquitoLower.contains('albopictus');
    final isHighRisk = !isUncertain && isAegypti; // Aedes aegypti = High Risk
    final isModerateRisk = !isUncertain && isAlbopictus;
    final badgeBg = isUncertain
        ? const Color(0xFFFFF8E1) // amber tint matching uncertain result screen
        : isHighRisk
        ? const Color(0xFFFFE5E5)
        : isModerateRisk
        ? const Color(0xFFFFF8E1) // amber tint for moderate risk
        : const Color(0xFFECEFF1); // neutral slate for non-dengue species
    final badgeFg = isUncertain
        ? const Color(0xFFB26A00)
        : isHighRisk
        ? const Color(0xFFC62828)
        : isModerateRisk
        ? const Color(0xFFF57F17) // amber/orange for moderate risk
        : const Color(0xFF455A64);
    final badgeText = isUncertain
        ? loc.uncertainBadge
        : isHighRisk
        ? loc.highRisk
        : isModerateRisk
        ? loc.moderateRisk
        : loc.notAVector;
    final String resultLabel;
    if (isUncertain) {
      final pct = (record.confidence * 100).toStringAsFixed(0);
      resultLabel = isGallery
          ? loc.uncertainHistorySubtitleGallery(pct)
          : loc.uncertainHistorySubtitleCamera(pct);
    } else {
      resultLabel = record.isPositive
          ? loc.dengueVectorLabel
          : loc.notADengueVector;
    }

    final dateLabel = DateFormat(
      'MMMM d, yyyy • h:mm a',
      loc.localeName,
    ).format(record.date);

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // Delete button (if provided)
            if (onDelete != null)
              Positioned(
                top: -8,
                right: -8,
                child: IconButton(
                  icon: const Icon(
                    Icons.delete_outline,
                    color: Color(0xFFE74C3C),
                  ),
                  onPressed: onDelete,
                  tooltip: loc.deleteTooltip,
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      width: 80,
                      height: 80,
                      color: const Color(0xFFE0E0E0),
                      child: record.imageFileIfExists != null
                          ? Image.file(
                              record.imageFileIfExists!,
                              fit: BoxFit.cover,
                              errorBuilder: (ctx, err, stack) => Icon(
                                Icons.broken_image,
                                color: Colors.grey[400],
                              ),
                            )
                          : Icon(
                              Icons.pest_control_outlined,
                              size: 40,
                              color: Colors.brown.withValues(alpha: 0.35),
                            ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 88),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            record.mosquitoType,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Colors.black87,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            resultLabel,
                            style: TextStyle(
                              color: isUncertain
                                  ? const Color(0xFFB26A00)
                                  : isHighRisk
                                  ? Colors.red[700]
                                  : isModerateRisk
                                  ? const Color(0xFFF57F17)
                                  : const Color(0xFF455A64),
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Tooltip(
                                message: isGallery
                                    ? loc.sourceGallery
                                    : loc.sourceCamera,
                                child: Icon(
                                  isGallery
                                      ? Icons.photo_library_outlined
                                      : Icons.camera_alt_outlined,
                                  size: 14,
                                  color: Colors.grey[600],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                Icons.schedule,
                                size: 15,
                                color: Colors.grey[600],
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  dateLabel,
                                  style: TextStyle(
                                    color: Colors.grey[600],
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              top: 10,
              right: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  badgeText,
                  style: TextStyle(
                    color: badgeFg,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
